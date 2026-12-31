// OrCAD Quick Tools: plain wheel zoom and right-button grab-and-drag viewport.
// Build with build_wheel_zoom.ps1. .NET Framework 4, no extra runtime package.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using System.Collections.Generic;
using Accessibility;

internal static class OrCADWheelZoom
{
    const int WM_MOUSEWHEEL = 0x020A, WH_MOUSE_LL = 14;
    const int WM_MOUSEMOVE = 0x0200, WM_RBUTTONDOWN = 0x0204, WM_RBUTTONUP = 0x0205;
    const int WM_HSCROLL = 0x0114, WM_VSCROLL = 0x0115;
    internal const int LiveScrollCommand = 5;
    static int capturePid;
    static string statePath, logPath;
    static bool active;
    static volatile int stateMode;
    static IntPtr hook;
    static HookProc callback = OnMouse;
    static Process capture;
    static EventWaitHandle stop;
    static int wheelCount;
    static readonly string Version = "wheel-" + Assembly.GetExecutingAssembly().GetName().Version.ToString(2);
    static readonly PanGesture pan = new PanGesture();
    static IntPtr panView;
    static IntPtr panForeground;
    static POINT panStartClient, panLatest;
    static IntPtr clickReplayView, clickReplayForeground;
    static POINT clickReplayPoint;
    static DateTime clickReplayQueuedAt;
    internal static readonly UIntPtr RightClickTag = new UIntPtr(0x4F435251u);
    static bool panMovePending;
    internal const int PanStartThreshold = 4;
    internal const uint PanScrollTimeoutMs = 80;
    internal const int PanReadbackLimitMs = 180;
    static PanViewport panViewport, panToFinish;
    static int panWorkerBusy;
    static int panCount;
    static readonly InputDiagnostics inputLog = new InputDiagnostics();
    static int receivedWheels;
    static int timerTicks;
    static int mouseCallbacks, rawWheels, rawRightDowns, hookRearms;
    static readonly InputWatchdog inputWatchdog = new InputWatchdog();
    static DateTime lastControllerRead = DateTime.MinValue;

    internal sealed class InputWatchdog
    {
        bool initialized;
        int x, y, callbacks, misses;
        internal bool Sample(int nextX, int nextY, int nextCallbacks, bool inScope)
        {
            bool movingWithoutHook = initialized && inScope && (nextX != x || nextY != y) && nextCallbacks == callbacks;
            misses = movingWithoutHook ? misses + 1 : 0;
            initialized = true; x = nextX; y = nextY; callbacks = nextCallbacks;
            if (misses < 2) return false;
            misses = 0; return true;
        }
    }
    static readonly int[] modifierKeys = { 0x10,0x11,0x12,0x5B,0x5C,1,2,4,5,6 };

    // The original right-down is deferred until release. Small movement still
    // produces a right click; crossing the threshold starts direct viewport drag.
    internal sealed class PanGesture
    {
        internal int Mode { get; private set; } // 0 idle, 1 pending, 2 dragging, 3 cancelled
        int x, y;
        internal void Begin(int startX, int startY) { x = startX; y = startY; Mode = 1; }
        internal bool Move(int nextX, int nextY, int threshold)
        {
            if (Mode != 1 || (Math.Abs((long)nextX-x) < threshold && Math.Abs((long)nextY-y) < threshold)) return false;
            Mode = 2; return true;
        }
        internal void Cancel() { if (Mode != 0) Mode = 3; }
        internal int Release() { int result = Mode; Mode = 0; return result; }
    }

    [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] internal struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct SCROLLINFO
    { public uint Size, Mask; public int Min, Max; public uint Page; public int Pos, TrackPos; }
    sealed class ScrollAxis
    {
        internal IntPtr Owner, ScrollWindow, Control;
        internal int Bar, Message, StartPosition, LastRequested, StartClient, ClientLength;
        internal SCROLLINFO Initial;
        internal ScrollRoute Route;
        internal ScrollRoute PendingRoute;
        internal int PendingPosition, PendingPrevious;
        internal long PendingAt;
        internal bool Blocked;
    }

    sealed class PanViewport
    {
        internal readonly IntPtr View, Foreground;
        internal readonly POINT Start;
        internal volatile bool Stopped, Failed, NeedsReadback;
        internal bool WasQueued; // helper message thread only
        internal bool Initialized; // pan worker only
        internal ScrollAxis Horizontal, Vertical;
        internal PanViewport(IntPtr view, IntPtr foreground, POINT start)
        { View = view; Foreground = foreground; Start = start; }
    }

    internal sealed class ScrollRoute
    {
        internal IntPtr Target, Control;
        internal ScrollRoute(IntPtr target, IntPtr control) { Target = target; Control = control; }
    }
    internal enum ScrollResult { Failed, Unchanged, Applied, UnexpectedPosition, Delayed }
    internal enum AxisResult { Idle, Applied, Unavailable, Unsafe }
    internal delegate ScrollResult ScrollTransport(ScrollRoute route, int position);

    internal static ScrollRoute[] ScrollRoutes(IntPtr drawing, IntPtr owner, IntPtr control)
    {
        // Capture's shared scrollbar is a child of AfxMDIFrame80. The frame
        // owning that control is not necessarily the handler moving OrRandomView.
        if (drawing == owner) return new ScrollRoute[] { new ScrollRoute(drawing, control) };
        return new ScrollRoute[] { new ScrollRoute(drawing, control), new ScrollRoute(owner, control) };
    }

    internal static bool FindScrollRoute(ScrollRoute[] routes, int position, ScrollTransport send, out ScrollRoute selected)
    {
        selected = null;
        foreach (ScrollRoute route in routes) {
            ScrollResult result = send(route, position);
            if (result == ScrollResult.Applied) { selected = route; return true; }
            // Retry a different route ONLY when the position did not change.
            // Do not issue extra commands after a timeout or an unexpected jump.
            if (result != ScrollResult.Unchanged) return false;
        }
        return false;
    }

    internal static bool ScrollbarUsable(bool enabled, bool visible) { return enabled && visible; }

    internal static bool WheelBlockedByPan(int mode) { return mode == 1 || mode == 2; }

    internal static bool MouseMessageRelevant(int message, int panMode)
    {
        // Input origin is intentionally NOT a filter: remote-control, accessibility
        // and mouse-driver inputs may carry LLMHF_INJECTED. Our own PostMessage
        // forwarding never returns through this low-level hook, so no loop guard
        // based on injected-input flags is needed. Scope is checked by Eligible.
        return message == WM_MOUSEWHEEL || message == WM_RBUTTONDOWN || message == WM_RBUTTONUP || panMode != 0;
    }

    internal static bool MoveBothAxes(Func<AxisResult> horizontal, Func<AxisResult> vertical)
    {
        // A fitted/blocked horizontal axis must not stop vertical movement.
        // A pending readback can wait while the other axis moves. An unexpected
        // position or a failed read invalidates the gesture's scroll geometry.
        if (horizontal() == AxisResult.Unsafe) return false;
        return vertical() != AxisResult.Unsafe;
    }
    internal static ScrollResult DelayedScrollResult(int previous, int requested, int actual, double ageMs)
    {
        if (actual == requested) return ScrollResult.Applied;
        if (actual != previous) return ScrollResult.UnexpectedPosition;
        return ageMs < PanReadbackLimitMs ? ScrollResult.Delayed : ScrollResult.Unchanged;
    }
    [StructLayout(LayoutKind.Sequential)] struct MouseData
    { public POINT Point; public uint Data, Flags, Time; public UIntPtr Extra; }
    [StructLayout(LayoutKind.Sequential)] internal struct MouseInput
    { public int X, Y; public uint Data, Flags, Time; public UIntPtr Extra; }
    // MOUSEINPUT is the largest member of INPUT's native union on x86/x64.
    [StructLayout(LayoutKind.Sequential)] internal struct NativeInput
    { public uint Type; public MouseInput Mouse; }
    [StructLayout(LayoutKind.Sequential)] struct GuiInfo
    {
        public int Size; public uint Flags;
        public IntPtr Active, Focus, Capture, MenuOwner, MoveSize, Caret;
        public RECT CaretRect;
    }
    delegate IntPtr HookProc(int code, IntPtr message, IntPtr data);
    delegate bool EnumWindowProc(IntPtr window, IntPtr parameter);
    delegate void WinEventProc(IntPtr hook, uint eventType, IntPtr hwnd, int idObject, int idChild, uint thread, uint time);
    [StructLayout(LayoutKind.Sequential)] internal struct MenuBarInfo
    { public uint Size; public int L, T, R, B; public IntPtr Menu, MenuWindow; public uint Flags; }
    [StructLayout(LayoutKind.Sequential)] internal struct MenuItemInfo
    {
        public uint Size, Mask, Type, State, Id;
        public IntPtr SubMenu, CheckedBitmap, UncheckedBitmap, ItemData, Text;
        public uint TextLength; public IntPtr ItemBitmap;
    }
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowProc callback, IntPtr parameter);
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint eventMin, uint eventMax, IntPtr module, WinEventProc proc, uint processId, uint threadId, uint flags);
    [DllImport("user32.dll")] static extern bool UnhookWinEvent(IntPtr hook);
    [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr window, uint objectId, ref Guid interfaceId,
        [MarshalAs(UnmanagedType.Interface)] out IAccessible accessible);
    [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible accessible, int start, int count,
        [Out, MarshalAs(UnmanagedType.LPArray, ArraySubType=UnmanagedType.Struct, SizeParamIndex=2)] object[] children, out int obtained);
    [DllImport("user32.dll")] static extern bool GetMenuBarInfo(IntPtr window, int objectId, int item, ref MenuBarInfo info);
    [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr menu);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern bool GetMenuItemInfo(IntPtr menu, uint item, bool byPosition, ref MenuItemInfo info);
    [DllImport("user32.dll", SetLastError=true)] static extern IntPtr SetWindowsHookEx(int id, HookProc proc, IntPtr module, uint thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr value);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr value, int code, IntPtr message, IntPtr data);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] static extern IntPtr GetModuleHandle(string name);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread, ref GuiInfo info);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT pt);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPhysicalPoint(POINT pt);
    [DllImport("user32.dll")] static extern bool GetPhysicalCursorPos(out POINT pt);
    [DllImport("user32.dll")] static extern bool PhysicalToLogicalPointForPerMonitorDPI(IntPtr hwnd, ref POINT pt);
    [DllImport("user32.dll")] static extern bool PhysicalToLogicalPoint(IntPtr hwnd, ref POINT pt);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern IntPtr GetWindowDpiAwarenessContext(IntPtr hwnd);
    [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr hwnd);
    [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr hwnd);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder text, int count);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr hwnd, uint flag);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll", SetLastError=true)] static extern bool GetScrollInfo(IntPtr hwnd, int bar, ref SCROLLINFO info);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr hwnd, EnumWindowProc callback, IntPtr parameter);
    [DllImport("user32.dll", EntryPoint="GetWindowLongW")] static extern int GetWindowLong(IntPtr hwnd, int index);
    [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr hwnd, ref POINT pt);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] static extern uint GetDoubleClickTime();
    [DllImport("user32.dll")] static extern uint MsgWaitForMultipleObjects(uint count,
        IntPtr handles, bool waitAll, uint ms, uint mask);
    [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int stream);
    [DllImport("kernel32.dll")] static extern bool PeekNamedPipe(IntPtr pipe, IntPtr buffer,
        uint size, IntPtr read, out uint available, IntPtr left);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("kernel32.dll", EntryPoint="SetLastError")] static extern void ClearWin32Error(uint error);
    [DllImport("user32.dll", SetLastError=true)] static extern bool PostThreadMessage(uint thread, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll", SetLastError=true)] static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll", SetLastError=true)] static extern uint SendInput(uint count, NativeInput[] inputs, int size);
    [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW", SetLastError=true)]
    static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out UIntPtr result);
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

    static string ClassOf(IntPtr hwnd)
    { var b = new StringBuilder(256); GetClassName(hwnd, b, b.Capacity); return b.ToString(); }
    static void Log(string text, string safeWarningOrError = null)
    {
        if (!String.IsNullOrEmpty(logPath)) QuickDiagnostics.Write(logPath, text, safeWarningOrError);
    }
    static void Status(string text)
    { try { File.WriteAllText(statePath + ".status", text); } catch {} }

    // Hook and pan worker only touch memory. The message timer samples the
    // preference, drains the counters, then writes outside the input lock.
    internal sealed class InputDiagnostics
    {
        readonly object gate = new object();
        readonly Dictionary<string, int> counts = new Dictionary<string, int>();
        readonly Dictionary<string, string> details = new Dictionary<string, string>();
        volatile bool detailed;
        internal bool Detailed { get { return detailed; } }

        static string SafeFault(string reason)
        {
            switch (reason) {
                case "gui-query-failed": return "WARN gui-query-failed";
                case "pan-right-click-failed": return "WARN pan-right-click-failed";
                case "pan-unsupported-scroll-range": return "WARN pan-unsupported-scroll-range";
                case "pan-scroll-timeout": return "WARN pan-scroll-timeout";
                case "pan-end-scroll-timeout": return "WARN pan-end-scroll-timeout";
                case "pan-unsafe-scroll": return "WARN pan-unsafe-scroll";
                case "post-failed": return "WARN post-failed";
                case "pan-worker-error": return "ERROR pan-worker-error";
                case "pan-timer-error": return "ERROR pan-timer-error";
                case "exception": return "ERROR input-callback";
                default: return null;
            }
        }

        internal void Record(string reason, string detail)
        {
            if (!detailed && SafeFault(reason) == null) return;
            lock (gate) {
                int count;
                counts.TryGetValue(reason, out count);
                counts[reason] = count + 1;
                if (detailed) details[reason] = detail;
            }
        }

        internal void Flush(bool enabled, int posted, Action<string, string> write)
        {
            List<KeyValuePair<string, string>> lines;
            lock (gate) {
                detailed = enabled;
                if (counts.Count == 0) return;
                lines = new List<KeyValuePair<string, string>>(counts.Count);
                foreach (var reason in counts) {
                    string safe = SafeFault(reason.Key), detail;
                    if (enabled && details.TryGetValue(reason.Key, out detail))
                        detail = "reason=" + reason.Key + " count=" + reason.Value + "; " + detail + "; posted=" + posted;
                    else if (safe != null) detail = safe;
                    else continue;
                    lines.Add(new KeyValuePair<string, string>(detail, safe));
                }
                counts.Clear(); details.Clear();
            }
            foreach (var line in lines) write(line.Key, line.Value);
        }
    }

    static void Record(string reason, string detail) { inputLog.Record(reason, detail); }

    static void FlushReasons()
    {
        inputLog.Flush(QuickDiagnostics.DebugEnabled, wheelCount, Log);
    }

    static string ConfigureDpi()
    {
        try {
            if (SetThreadDpiAwarenessContext(new IntPtr(-4)) != IntPtr.Zero) return "per-monitor-v2";
            if (SetThreadDpiAwarenessContext(new IntPtr(-3)) != IntPtr.Zero) return "per-monitor";
        } catch (EntryPointNotFoundException) {}
        return SetProcessDPIAware() ? "system-aware-fallback" : "existing-context";
    }

    static string WindowInfo(IntPtr hwnd)
    {
        uint pid; GetWindowThreadProcessId(hwnd, out pid);
        return hwnd.ToInt64().ToString("X") + "/pid=" + pid + "/class=" + ClassOf(hwnd) + "/id=" + GetDlgCtrlID(hwnd);
    }

    static string Ancestors(IntPtr hwnd)
    {
        var result = new StringBuilder();
        for (int i = 0; hwnd != IntPtr.Zero && i < 8; i++, hwnd = GetParent(hwnd)) {
            if (i != 0) result.Append(" <- ");
            result.Append(WindowInfo(hwnd));
        }
        return result.ToString();
    }

    static bool TargetPoint(IntPtr hwnd, POINT physical, out POINT logical)
    {
        logical = physical;
        try { return PhysicalToLogicalPointForPerMonitorDPI(hwnd, ref logical); }
        catch (EntryPointNotFoundException) { return PhysicalToLogicalPoint(hwnd, ref logical); }
    }

    internal static int StateMode(string text, bool fresh)
    {
        if (!fresh) return 0;
        text = text.Trim();
        if (text == "hover 0" || text == "hover 1") return 2;
        // Older Tcl modules retain their original focus requirement.
        return text == "1" ? 1 : 0;
    }

    internal static int RetainedStateMode(string text, bool fresh, int previous)
    {
        // Tcl may be between truncating and writing the tiny control file.
        // Keep the previous intent only within the existing freshness lease.
        if (fresh && text.Trim().Length == 0) return previous;
        return StateMode(text, fresh);
    }

    static string ReadControllerState()
    {
        // The default File.ReadAllText sharing denies a concurrent Tcl write.
        // This is an interprocess control file, so permit writing/replacement.
        using (var stream = new FileStream(statePath, FileMode.Open, FileAccess.Read,
            FileShare.ReadWrite | FileShare.Delete))
        using (var reader = new StreamReader(stream)) return reader.ReadToEnd().Trim();
    }

    internal static string ScopeReason(bool controllerLive, bool modified, uint flags, bool captured,
        bool ownWindow, bool currentPage, string className, int controlId, bool mdi, bool inside)
    {
        if (!controllerLive) return "controller-disabled-or-stale";
        if ((flags & ~1u) != 0 || captured) return "menu-dialog-or-drag";
        if (modified) return "modifier-or-button-held";
        if (!ownWindow) return "hit-outside-capture";
        // Capture 16.6 diagnostic log 693308: the focused drawing canvas is
        // OrRandomView / AFX_IDW_PANE_FIRST, not an Afx: registered class.
        // Do not accept arbitrary Afx windows (property panes can also be MFC).
        if (controlId != 0xE900 || className != "OrRandomView") return "not-capture-drawing-view";
        if (!mdi) return "not-mdi-view";
        if (!currentPage) return "not-current-page-or-query-timeout";
        if (!inside) return "outside-client-area";
        return "eligible";
    }

    internal static bool ForegroundAllowsDrawing(bool sameProcess, bool enabled,
        IntPtr foregroundRoot, IntPtr drawingRoot, IntPtr foregroundOwnerRoot,
        IntPtr drawingOwnerRoot, string foregroundRootClass)
    {
        if (!sameProcess || !enabled || foregroundRoot == IntPtr.Zero || drawingRoot == IntPtr.Zero) return false;
        if (foregroundRoot == drawingRoot) return true;
        // GA_ROOT omits ownership. Capture's embedded/owned MFC drawing frame
        // may have a different root from OrCaptureFrame after reactivation.
        // Allow its owning main frame, NOT any same-process popup/dialog.
        return foregroundOwnerRoot != IntPtr.Zero && foregroundOwnerRoot == drawingOwnerRoot
            && foregroundRootClass == "OrCaptureFrame";
    }

    static bool DrawingBelongsToForeground(IntPtr foreground, IntPtr drawing)
    {
        uint foregroundPid, drawingPid;
        GetWindowThreadProcessId(foreground, out foregroundPid);
        GetWindowThreadProcessId(drawing, out drawingPid);
        IntPtr foregroundRoot = GetAncestor(foreground, 2), drawingRoot = GetAncestor(drawing, 2);
        IntPtr foregroundOwnerRoot = GetAncestor(foreground, 3), drawingOwnerRoot = GetAncestor(drawing, 3);
        return ForegroundAllowsDrawing(foregroundPid == capturePid && drawingPid == capturePid,
            IsWindowEnabled(foreground) && IsWindowEnabled(drawing) && IsWindowEnabled(drawingRoot)
                && IsWindowEnabled(drawingOwnerRoot),
            foregroundRoot, drawingRoot, foregroundOwnerRoot, drawingOwnerRoot, ClassOf(foregroundRoot));
    }

    internal static bool NavigationWindowAllowed(int controllerMode, bool foregroundIsCapture,
        bool belongsToForeground, bool drawingIsBoundCapture, bool enabledVisible, string ownerRootClass)
    {
        if (controllerMode == 0 || !drawingIsBoundCapture || !enabledVisible) return false;
        // A foreground Capture dialog still blocks navigation behind it.
        if (foregroundIsCapture) return belongsToForeground;
        // Hover mode only: a physically hit, visible drawing may be navigated
        // without activating Capture. Legacy focus-only controllers stay strict.
        return controllerMode == 2 && ownerRootClass == "OrCaptureFrame";
    }

    static bool DrawingNavigationAllowed(IntPtr foreground, IntPtr drawing)
    {
        uint foregroundPid, drawingPid;
        GetWindowThreadProcessId(foreground, out foregroundPid);
        GetWindowThreadProcessId(drawing, out drawingPid);
        IntPtr root = GetAncestor(drawing, 2), ownerRoot = GetAncestor(drawing, 3);
        bool available = IsWindow(drawing) && IsWindowEnabled(drawing) && IsWindowVisible(drawing)
            && IsWindowEnabled(root) && IsWindowEnabled(ownerRoot) && IsWindowVisible(ownerRoot);
        return NavigationWindowAllowed(stateMode, foregroundPid == capturePid,
            foregroundPid == capturePid && DrawingBelongsToForeground(foreground, drawing),
            drawingPid == capturePid, available, ClassOf(ownerRoot));
    }

    internal static int WheelParameter(uint data) { return unchecked((int)(data & 0xFFFF0000u)) | 0x0008; }
    internal static int PointParameter(int x, int y)
    {
        if (x < Int16.MinValue || x > Int16.MaxValue || y < Int16.MinValue || y > Int16.MaxValue)
            throw new ArgumentOutOfRangeException("point", "Mouse message coordinates exceed signed 16-bit range.");
        return (x & 0xFFFF) | ((y & 0xFFFF) << 16);
    }

    internal static int GrabPosition(int start, int min, int max, uint page, int clientLength, long delta)
    {
        if (clientLength <= 0 || max < min) throw new ArgumentOutOfRangeException("scroll geometry");
        long limit = Math.Max((long)min, (long)max - (page > 0 ? (long)page - 1 : 0));
        // Page is the visible viewport expressed in scrollbar units. Convert
        // logical client pixels to those units; subtract so the sheet follows
        // the pointer (not the opposite direction like scrolling a wheel).
        double scale = page > 0 ? (double)page / clientLength : 1.0;
        double position = start - delta * scale;
        return (int)Math.Max(min, Math.Min(limit, Math.Round(position, MidpointRounding.AwayFromZero)));
    }

    internal static int ScrollParameter(int position, int command)
    {
        // WM_*SCROLL packs only 16 position bits. Never silently wrap a large
        // position, or pre-set a thumb without moving Capture's actual view.
        if (position < 0 || position > UInt16.MaxValue) throw new ArgumentOutOfRangeException("scroll position");
        return unchecked((position << 16) | command);
    }

    // Hover mode: controller heartbeat + exact drawing class + active MDI page.
    // No titles, net names, page numbers or screen coordinates are hard-coded.
    internal static bool ScopeInputBlocks(int key, bool rightDown, bool signalsRequest)
    {
        if (rightDown && key == 2) return false;
        // Signals has its own gesture guard. A user-configurable shortcut may
        // still hold Ctrl/Shift/Alt/Win here; never loosen wheel/pan protection.
        return !signalsRequest || key == 1 || key == 2 || key == 4 || key == 5 || key == 6;
    }

    // During redraw Capture can miss WM_MDIGETACTIVE's deadline. For a
    // foreground right press, Windows already identifies the active drawing
    // when both the input focus and the front MDI child agree with the hit.
    internal static bool FocusedPanPage(bool rightDown, bool foregroundDrawing,
        IntPtr top, IntPtr activeWindow, IntPtr hit, IntPtr focus, IntPtr child, IntPtr frontChild)
    {
        return rightDown && foregroundDrawing && top != IntPtr.Zero && top == activeWindow
            && hit != IntPtr.Zero && hit == focus && child != IntPtr.Zero && child == frontChild;
    }

    static bool Eligible(POINT pt, out IntPtr view, out POINT messagePoint, bool rightDown = false, bool signalsRequest = false)
    {
        view = IntPtr.Zero;
        messagePoint = pt;
        IntPtr top = GetForegroundWindow();
        uint pid;
        uint thread = GetWindowThreadProcessId(top, out pid);
        // MSLLHOOKSTRUCT.pt uses per-monitor-aware screen coordinates.
        // Do not guess a scale, substitute the focus HWND, or search behind another app.
        IntPtr hit = WindowFromPhysicalPoint(pt);
        bool trace = inputLog.Detailed;
        IntPtr legacyHit = trace ? WindowFromPoint(pt) : IntPtr.Zero;
        uint hitPid; uint hitThread = GetWindowThreadProcessId(hit, out hitPid);
        bool background = pid != capturePid;
        bool ownWindow = hit != IntPtr.Zero && DrawingNavigationAllowed(top, hit);
        if (background && !ownWindow) {
            if (trace) Record("inactive-hover-rejected", "foreground=" + WindowInfo(top) + " hit=" + WindowInfo(hit)
                + " stateMode=" + stateMode);
            return false;
        }
        if (!background && !IsWindowEnabled(top)) { Record("disabled-frame", ""); return false; }
        // Query Capture's input queue when it is inactive, not the other app's
        // focus/menu flags. No focus changes or synthetic left clicks are needed.
        if (background) thread = hitThread;
        var gui = new GuiInfo(); gui.Size = Marshal.SizeOf(gui);
        if (!GetGUIThreadInfo(thread, ref gui)) { Record("gui-query-failed", ""); return false; }
        bool modified = false;
        foreach (int key in modifierKeys) {
            if (!ScopeInputBlocks(key, rightDown, signalsRequest)) continue;
            if (GetAsyncKeyState(key) < 0) { modified = true; break; }
        }
        bool mdi = false;
        IntPtr mdiClient = IntPtr.Zero, mdiChild = hit;
        IntPtr parent = GetParent(hit);
        for (int i = 0; parent != IntPtr.Zero && parent != top && i < 16; i++, parent = GetParent(parent))
        {
            if (ClassOf(parent) == "MDIClient") { mdi = true; mdiClient = parent; break; }
            mdiChild = parent;
        }
        bool currentPage = false;
        string mdiQuery = "not-queried";
        if (stateMode == 2 && mdi && hitPid == capturePid && ClassOf(hit) == "OrRandomView"
            && !modified && (gui.Flags & ~1u) == 0 && gui.Capture == IntPtr.Zero)
        {
            const uint FirstChild = 5; // GW_CHILD, highest child in Z order
            bool foregroundDrawing = !background && ownWindow && hitThread == thread;
            if (FocusedPanPage(rightDown && !signalsRequest, foregroundDrawing,
                top, gui.Active, hit, gui.Focus, mdiChild, rightDown ? GetWindow(mdiClient, FirstChild) : IntPtr.Zero)
                && IsWindowVisible(mdiChild) && IsWindowEnabled(mdiChild))
            {
                currentPage = true;
                if (trace) mdiQuery = "focused-pan/" + mdiChild.ToInt64().ToString("X");
            }
            else {
                // Background hover, other focus, wheels and Signals still need
                // an explicit matching reply. Never reuse a previous page.
                UIntPtr result;
                ClearWin32Error(0);
                if (SendMessageTimeout(mdiClient, 0x0229, IntPtr.Zero, IntPtr.Zero, 0x23, 30, out result) != IntPtr.Zero)
                {
                    ulong childValue = IntPtr.Size == 4 ? unchecked((uint)mdiChild.ToInt32()) : unchecked((ulong)mdiChild.ToInt64());
                    currentPage = result.ToUInt64() == childValue;
                    if (trace) mdiQuery = "active=" + result.ToUInt64().ToString("X") + "/hover=" + childValue.ToString("X");
                }
                else if (trace) { mdiQuery = "timeout-or-failed/" + Marshal.GetLastWin32Error(); }
            }
        }
        else if (stateMode == 1) { currentPage = active && hit == gui.Focus; }

        // Client rectangle and ScreenToClient must be queried in the target's DPI
        // context, not by mixing Capture logical units with hook physical units.
        bool converted = TargetPoint(hit, pt, out messagePoint);
        bool inside = false;
        IntPtr oldDpi = IntPtr.Zero;
        try {
            try { oldDpi = SetThreadDpiAwarenessContext(GetWindowDpiAwarenessContext(hit)); }
            catch (EntryPointNotFoundException) {}
            RECT r; POINT local = messagePoint;
            if (converted && GetClientRect(hit, out r) && ScreenToClient(hit, ref local))
                inside = local.X >= r.L && local.X < r.R && local.Y >= r.T && local.Y < r.B;
        } finally { if (oldDpi != IntPtr.Zero) SetThreadDpiAwarenessContext(oldDpi); }

        string reason = ScopeReason(stateMode != 0, modified, gui.Flags, gui.Capture != IntPtr.Zero,
            ownWindow,
            currentPage, ClassOf(hit), GetDlgCtrlID(hit), mdi, inside);
        if (trace) {
            POINT cursor; bool cursorKnown = GetPhysicalCursorPos(out cursor);
            string detail = "eventPhysical=" + pt.X + "," + pt.Y
                + " cursorPhysical=" + (cursorKnown ? cursor.X + "," + cursor.Y : "unknown")
                + " targetLogical=" + messagePoint.X + "," + messagePoint.Y
                + " converted=" + converted + " tclActive=" + active + " stateMode=" + stateMode + " flags=" + gui.Flags
                + " backgroundHover=" + background
                + " mdiQuery=" + mdiQuery
                + " foreground=" + WindowInfo(top) + " foregroundRoot=" + WindowInfo(GetAncestor(top, 2))
                + " foregroundOwnerRoot=" + WindowInfo(GetAncestor(top, 3))
                + " drawingRoot=" + WindowInfo(GetAncestor(hit, 2)) + " drawingOwnerRoot=" + WindowInfo(GetAncestor(hit, 3))
                + " capture=" + WindowInfo(gui.Capture)
                + " hit=" + WindowInfo(hit) + " legacyHit=" + WindowInfo(legacyHit)
                + " focus=" + WindowInfo(gui.Focus) + " ancestors=" + Ancestors(hit);
            Record(reason, detail);
            if (rightDown && ownWindow && mdi && ClassOf(hit) == "OrRandomView")
                Record(reason == "eligible" ? "pan-accepted" : "pan-rejected",
                    reason + " mdiQuery=" + mdiQuery + " target=" + hit.ToInt64().ToString("X"));
        }
        if (reason != "eligible") return false;
        view = hit; return true;
    }

    static bool ClientPoint(IntPtr view, POINT physical, bool clamp, out POINT client)
    {
        if (!TargetPoint(view, physical, out client)) return false;
        IntPtr oldDpi = IntPtr.Zero;
        try {
            try { oldDpi = SetThreadDpiAwarenessContext(GetWindowDpiAwarenessContext(view)); }
            catch (EntryPointNotFoundException) {}
            RECT r;
            if (!ScreenToClient(view, ref client) || !GetClientRect(view, out r) || r.R <= r.L || r.B <= r.T) return false;
            if (clamp) {
                client.X = Math.Max(r.L, Math.Min(r.R - 1, client.X));
                client.Y = Math.Max(r.T, Math.Min(r.B - 1, client.Y));
            }
            return client.X >= r.L && client.X < r.R && client.Y >= r.T && client.Y < r.B;
        } finally { if (oldDpi != IntPtr.Zero) SetThreadDpiAwarenessContext(oldDpi); }
    }

    internal static bool IsOwnRightClick(int message, UIntPtr extra)
    {
        // Only our specifically tagged right-button pair bypasses gesture
        // handling. Other injected/remote-control inputs remain supported.
        return extra == RightClickTag && (message == WM_RBUTTONDOWN || message == WM_RBUTTONUP);
    }

    internal static NativeInput[] RightClickInputs(bool releaseOnly)
    {
        var release = new NativeInput { Mouse = new MouseInput { Flags = 0x10, Extra = RightClickTag } };
        if (releaseOnly) return new NativeInput[] { release };
        var press = new NativeInput { Mouse = new MouseInput { Flags = 0x08, Extra = RightClickTag } };
        // No MOVE/ABSOLUTE flag or coordinates: Windows uses the real cursor
        // and supplies native message-position/DPI metadata to Capture.
        return new NativeInput[] { press, release };
    }

    internal static bool ReplayRightClick(Func<NativeInput[], uint> send, out uint inserted, out uint cleanup)
    {
        inserted = send(RightClickInputs(false)); cleanup = 0;
        // A partially inserted down must be paired with an up, never another
        // full click. A blocked call must not fall back to the shifted messages.
        if (inserted == 1) cleanup = send(RightClickInputs(true));
        return inserted == 2;
    }

    internal static bool ClickReplayStillCurrent(int x, int y, int currentX, int currentY, double ageMs, int gestureMode)
    {
        return gestureMode == 0 && ageMs >= 0 && ageMs <= 250
            && Math.Abs((long)currentX - x) < 6 && Math.Abs((long)currentY - y) < 6;
    }

    static void FlushRightClick()
    {
        IntPtr view = clickReplayView, foreground = clickReplayForeground;
        if (view == IntPtr.Zero) return;
        clickReplayView = IntPtr.Zero; // Consume once, including failures.
        POINT cursor;
        if (!GetPhysicalCursorPos(out cursor)
            || !ClickReplayStillCurrent(clickReplayPoint.X, clickReplayPoint.Y, cursor.X, cursor.Y,
                (DateTime.UtcNow - clickReplayQueuedAt).TotalMilliseconds, pan.Mode)
            || !PointerTargetValid(view, foreground, cursor, false)) {
            Record("pan-right-click-cancelled", "cursor/scope/gesture changed before replay"); return;
        }
        IntPtr currentView; POINT logical;
        if (!Eligible(cursor, out currentView, out logical) || currentView != view) {
            Record("pan-right-click-cancelled", "drawing is no longer the active eligible page"); return;
        }
        uint inserted, cleanup;
        bool ok = ReplayRightClick(delegate(NativeInput[] inputs) {
            return SendInput((uint)inputs.Length, inputs, Marshal.SizeOf(typeof(NativeInput)));
        }, out inserted, out cleanup);
        Record(ok ? "pan-right-click" : "pan-right-click-failed",
            "native-input target=" + view.ToInt64().ToString("X") + " cursorPhysical=" + cursor.X + "," + cursor.Y
            + " inserted=" + inserted + " cleanup=" + cleanup + (ok ? "" : " win32=" + Marshal.GetLastWin32Error()));
    }

    // Direct pan never injects buttons or enters Capture's native pan mode.
    // A stationary single click is replayed separately, outside the hook.
    static bool PanTargetValid(PanViewport viewport)
    {
        POINT cursor;
        return !viewport.Stopped && GetPhysicalCursorPos(out cursor) &&
            PointerTargetValid(viewport.View, viewport.Foreground, cursor, true);
    }

    static bool PointerTargetValid(IntPtr view, IntPtr foreground, POINT physical, bool allowRightButton)
    {
        if (stateMode == 0 || !IsWindow(view) || !IsWindowEnabled(view)) return false;
        IntPtr top = GetForegroundWindow();
        if (top != foreground || !DrawingNavigationAllowed(top, view)) return false;
        uint pid; uint thread = GetWindowThreadProcessId(view, out pid);
        var gui = new GuiInfo(); gui.Size = Marshal.SizeOf(gui);
        if (!GetGUIThreadInfo(thread, ref gui) || (gui.Flags & ~1u) != 0 ||
            gui.Capture != IntPtr.Zero) return false;
        if (WindowFromPhysicalPoint(physical) != view) return false;
        foreach (int key in modifierKeys)
            if ((!allowRightButton || key != 2) && GetAsyncKeyState(key) < 0) return false;
        if (GetAsyncKeyState(0x1B) < 0) return false; // Escape cancels, never injected.
        return true;
    }

    static bool ReadScroll(IntPtr window, int bar, out SCROLLINFO info)
    {
        info = new SCROLLINFO(); info.Size = (uint)Marshal.SizeOf(info); info.Mask = 7;
        return GetScrollInfo(window, bar, ref info);
    }

    static bool NativeScrollbarUsable(IntPtr window, int bar)
    {
        if (!IsWindow(window)) return false;
        bool enabled = IsWindowEnabled(window), visible = IsWindowVisible(window);
        bool usable = ScrollbarUsable(enabled, visible);
        if (!usable && inputLog.Detailed) Record("pan-axis-unavailable", "bar=" + bar + " window=" + WindowInfo(window)
            + " enabled=" + enabled + " visible=" + visible);
        return usable;
    }

    static ScrollAxis MakeAxis(IntPtr owner, IntPtr control, int bar, int length, int startClient)
    {
        IntPtr scrollWindow = control == IntPtr.Zero ? owner : control;
        int scrollBar = control == IntPtr.Zero ? bar : 2; // SB_CTL for a scrollbar control.
        if (!NativeScrollbarUsable(scrollWindow, scrollBar)) return null;
        SCROLLINFO info;
        if (!ReadScroll(scrollWindow, scrollBar, out info)) return null;
        long limit = (long)info.Max - (info.Page > 0 ? (long)info.Page - 1 : 0);
        if (limit <= info.Min) return null; // Whole sheet visible: no scrollable extent.
        if (info.Pos < 0 || info.Pos > UInt16.MaxValue || info.Min < 0) {
            Record("pan-unsupported-scroll-range", "owner=" + WindowInfo(owner) + " axis=" + bar + " pos=" + info.Pos);
            return null;
        }
        var axis = new ScrollAxis();
        axis.Owner = owner; axis.Control = control; axis.ScrollWindow = scrollWindow; axis.Bar = scrollBar;
        axis.Message = bar == 0 ? WM_HSCROLL : WM_VSCROLL;
        axis.Initial = info; axis.StartPosition = info.Pos; axis.LastRequested = info.Pos;
        axis.StartClient = startClient; axis.ClientLength = length;
        if (inputLog.Detailed) Record("pan-axis-" + bar, "axis=" + bar + " owner=" + WindowInfo(owner) + " control=" + control.ToInt64().ToString("X")
            + " range=" + info.Min + ".." + info.Max + " page=" + info.Page + " pos=" + info.Pos + " client=" + length);
        return axis;
    }

    static bool BeginGrab(PanViewport viewport)
    {
        RECT rect;
        IntPtr oldDpi = IntPtr.Zero;
        try {
            try { oldDpi = SetThreadDpiAwarenessContext(GetWindowDpiAwarenessContext(viewport.View)); }
            catch (EntryPointNotFoundException) {}
            if (!GetClientRect(viewport.View, out rect) || rect.R <= rect.L || rect.B <= rect.T) return false;
        } finally { if (oldDpi != IntPtr.Zero) SetThreadDpiAwarenessContext(oldDpi); }
        IntPtr childFrame = viewport.View;
        var owners = new List<IntPtr>();
        // Prefer the drawing's own bars, then bars on its enclosing MDI child.
        // Stop at MDIClient: never borrow scrollbars from the project/command panes.
        for (IntPtr owner = viewport.View; owner != IntPtr.Zero && ClassOf(owner) != "MDIClient"; owner = GetParent(owner)) {
            owners.Add(owner);
            if (viewport.Horizontal == null) viewport.Horizontal = MakeAxis(owner, IntPtr.Zero, 0, rect.R-rect.L, viewport.Start.X);
            if (viewport.Vertical == null) viewport.Vertical = MakeAxis(owner, IntPtr.Zero, 1, rect.B-rect.T, viewport.Start.Y);
            childFrame = owner;
            IntPtr parent = GetParent(owner);
            if (parent == IntPtr.Zero || ClassOf(parent) == "MDIClient") break;
        }
        if (viewport.Horizontal == null || viewport.Vertical == null) {
            EnumChildWindows(childFrame, delegate(IntPtr control, IntPtr unused) {
                if (ClassOf(control) != "ScrollBar" || !owners.Contains(GetParent(control))) return true;
                bool vertical = (GetWindowLong(control, -16) & 1) != 0; // SBS_VERT.
                if (vertical && viewport.Vertical == null)
                    viewport.Vertical = MakeAxis(GetParent(control), control, 1, rect.B-rect.T, viewport.Start.Y);
                if (!vertical && viewport.Horizontal == null)
                    viewport.Horizontal = MakeAxis(GetParent(control), control, 0, rect.R-rect.L, viewport.Start.X);
                return true;
            }, IntPtr.Zero);
        }
        return viewport.Horizontal != null || viewport.Vertical != null;
    }

    static AxisResult MoveAxis(PanViewport viewport, ScrollAxis axis, int client)
    {
        if (axis == null || axis.Blocked) return AxisResult.Unavailable;
        if (!NativeScrollbarUsable(axis.ScrollWindow, axis.Bar)) { axis.Blocked = true; return AxisResult.Unavailable; }
        if (axis.PendingRoute != null) {
            SCROLLINFO actual;
            if (!ReadScroll(axis.ScrollWindow, axis.Bar, out actual)) return AxisResult.Unsafe;
            double elapsed = (Stopwatch.GetTimestamp() - axis.PendingAt) * 1000d / Stopwatch.Frequency;
            ScrollResult readback = DelayedScrollResult(axis.PendingPrevious, axis.PendingPosition, actual.Pos, elapsed);
            if (readback == ScrollResult.Delayed) return AxisResult.Idle;
            if (inputLog.Detailed) Record("pan-scroll-readback", "axis=" + axis.Message.ToString("X") + " desired=" + axis.PendingPosition
                + " actual=" + actual.Pos + " result=" + readback);
            if (readback == ScrollResult.Applied) axis.Route = axis.PendingRoute;
            axis.PendingRoute = null;
            if (readback == ScrollResult.UnexpectedPosition) return AxisResult.Unsafe;
            if (readback == ScrollResult.Unchanged) {
                axis.Blocked = true;
                return AxisResult.Unavailable;
            }
        }
        int position = GrabPosition(axis.StartPosition, axis.Initial.Min, axis.Initial.Max,
            axis.Initial.Page, axis.ClientLength, (long)client - axis.StartClient);
        if (position == axis.LastRequested) return AxisResult.Idle;
        if (position < 0 || position > UInt16.MaxValue) {
            Record("pan-unsupported-scroll-range", "desired=" + position); axis.Blocked = true; return AxisResult.Unavailable;
        }
        ScrollResult lastResponse = ScrollResult.Failed;
        ScrollTransport send = delegate(ScrollRoute route, int desired) {
            SCROLLINFO before;
            if (!ReadScroll(axis.ScrollWindow, axis.Bar, out before)) return lastResponse = ScrollResult.Failed;
            if (!PanTargetValid(viewport)) return lastResponse = ScrollResult.Failed;
            UIntPtr result;
            // SB_THUMBTRACK (5) is the live-position notification; (4) is just
            // release notification and was ignored in the actual 16.6 log.
            // A notification is not a simulated middle button or an OS drag loop.
            ClearWin32Error(0);
            if (SendMessageTimeout(route.Target, (uint)axis.Message, new IntPtr(ScrollParameter(desired, LiveScrollCommand)),
                route.Control, 0x23, PanScrollTimeoutMs, out result) == IntPtr.Zero) {
                int error = Marshal.GetLastWin32Error();
                Record("pan-scroll-timeout", "axis=" + axis.Message.ToString("X") + " target=" + WindowInfo(route.Target)
                    + " win32=" + error);
                if (error != 0 && error != 1460) return lastResponse = ScrollResult.Failed;
                axis.PendingRoute = route; axis.PendingPosition = desired; axis.PendingPrevious = before.Pos;
                axis.PendingAt = Stopwatch.GetTimestamp();
                return lastResponse = ScrollResult.Delayed;
            }
            SCROLLINFO after;
            if (!ReadScroll(axis.ScrollWindow, axis.Bar, out after)) return lastResponse = ScrollResult.Failed;
            ScrollResult response = after.Pos == desired ? ScrollResult.Applied :
                after.Pos == before.Pos ? ScrollResult.Unchanged : ScrollResult.UnexpectedPosition;
            if (inputLog.Detailed) Record(response == ScrollResult.Applied ? "pan-scrolled" : "pan-scroll-not-applied",
                "axis=" + axis.Message.ToString("X") + " command=5 target=" + WindowInfo(route.Target)
                + " control=" + route.Control.ToInt64().ToString("X")
                + " from=" + before.Pos + " desired=" + desired + " actual=" + after.Pos + " result=" + response);
            return lastResponse = response;
        };
        bool applied;
        if (axis.Route != null) applied = send(axis.Route, position) == ScrollResult.Applied;
        else applied = FindScrollRoute(ScrollRoutes(viewport.View, axis.Owner, axis.Control), position, send, out axis.Route);
        axis.LastRequested = position;
        if (applied) return AxisResult.Applied;
        if (lastResponse == ScrollResult.Delayed) return AxisResult.Idle;
        if (lastResponse == ScrollResult.Unchanged) {
            // A verified no-op is an axis limitation, not an uncertain command.
            // Keep the other axis live; retry availability on the next gesture.
            axis.Blocked = true;
            Record("pan-axis-blocked", "axis=" + axis.Message.ToString("X") + " other axis remains active");
            return AxisResult.Unavailable;
        }
        return AxisResult.Unsafe;
    }

    static void EndGrab(string reason)
    {
        panMovePending = false;
        PanViewport viewport = panViewport;
        panViewport = null;
        if (viewport == null) return;
        viewport.Stopped = true;
        if (viewport.WasQueued) panToFinish = viewport;
        Record("pan-end", reason);
    }

    static void FinishGrab(PanViewport viewport)
    {
        if (GetForegroundWindow() != viewport.Foreground || !IsWindowVisible(viewport.View)) return;
        foreach (ScrollAxis axis in new ScrollAxis[] {viewport.Horizontal, viewport.Vertical}) {
            if (axis == null) continue;
            ScrollRoute route = axis.Route ?? axis.PendingRoute;
            if (route == null) continue;
            uint pid;
            GetWindowThreadProcessId(route.Target, out pid);
            if (pid != capturePid || (route.Control != IntPtr.Zero && !IsWindow(route.Control))) continue;
            // SB_ENDSCROLL terminates tracking without a new thumb position.
            UIntPtr result;
            if (SendMessageTimeout(route.Target, (uint)axis.Message, new IntPtr(8),
                route.Control, 0x23, PanScrollTimeoutMs, out result) == IntPtr.Zero)
                Record("pan-end-scroll-timeout", "axis=" + axis.Message.ToString("X"));
        }
    }

    static void CancelPan(string reason)
    {
        EndGrab(reason);
        pan.Cancel(); // Keep withholding this gesture's original right-up.
    }

    static void RunPanFrame(PanViewport viewport, POINT sample)
    {
        if (!PanTargetValid(viewport)) { viewport.Failed = true; return; }
        if (!viewport.Initialized) {
            if (!BeginGrab(viewport)) {
                if (inputLog.Detailed) Record("pan-no-scrollbars", "ancestors=" + Ancestors(viewport.View));
                viewport.Failed = true; return;
            }
            viewport.Initialized = true;
            Interlocked.Increment(ref panCount);
            Record("pan-start", "target=" + viewport.View.ToInt64().ToString("X"));
        }
        POINT client;
        if (!ClientPoint(viewport.View, sample, false, out client)) { viewport.Failed = true; return; }
        if (!MoveBothAxes(delegate { return MoveAxis(viewport, viewport.Horizontal, client.X); },
            delegate { return MoveAxis(viewport, viewport.Vertical, client.Y); })) {
            Record("pan-unsafe-scroll", "target=" + viewport.View.ToInt64().ToString("X"));
            viewport.Failed = true;
        }
        viewport.NeedsReadback = (viewport.Horizontal != null && viewport.Horizontal.PendingRoute != null) ||
            (viewport.Vertical != null && viewport.Vertical.PendingRoute != null);
    }

    static void QueuePanWork()
    {
        PanViewport finishing = panToFinish, current = panViewport;
        if (finishing == null && (current == null || current.Failed ||
            (!panMovePending && !current.NeedsReadback))) return;
        // Only the message thread writes the latest pointer. While Capture is
        // busy we keep that one sample rather than queueing each mouse move.
        if (Interlocked.CompareExchange(ref panWorkerBusy, 1, 0) != 0) return;
        POINT sample = panLatest;
        try {
            if (!ThreadPool.QueueUserWorkItem(delegate {
                try {
                    if (finishing != null) FinishGrab(finishing);
                    else if (!current.Stopped) RunPanFrame(current, sample);
                } catch (Exception ex) {
                    if (finishing == null) current.Failed = true;
                    Record("pan-worker-error", ex.GetType().Name + ": " + ex.Message);
                } finally { Interlocked.Exchange(ref panWorkerBusy, 0); }
            })) {
                Interlocked.Exchange(ref panWorkerBusy, 0);
                return;
            }
        } catch {
            Interlocked.Exchange(ref panWorkerBusy, 0);
            throw;
        }
        if (finishing != null) panToFinish = null;
        else { current.WasQueued = true; panMovePending = false; }
    }

    static bool HandlePan(int message, MouseData mouse)
    {
        if (message == WM_RBUTTONDOWN) {
            // A new physical down also resynchronizes after a missed up. Do not
            // consult the OS right-button state: the original down was withheld.
            if (pan.Mode != 0) { EndGrab("new-right-down"); pan.Release(); }
            IntPtr view; POINT screen, client;
            if (!Eligible(mouse.Point, out view, out screen, true) || !ClientPoint(view, mouse.Point, false, out client)) return false;
            panView = view; panForeground = GetForegroundWindow(); panStartClient = client; panLatest = mouse.Point;
            pan.Begin(mouse.Point.X, mouse.Point.Y);
            Record("pan-pending", "target=" + view.ToInt64().ToString("X"));
            return true;
        }
        if (pan.Mode == 0) return false;
        if (message == WM_MOUSEMOVE) {
            panLatest = mouse.Point;
            // Never block physical movement: the OS must move the cursor. Only
            // right button down/up are withheld, so no native right-drag begins.
            if (pan.Mode == 3) return false;
            // Physical pixels: minor hand shake must not consume a right click.
            if (pan.Move(mouse.Point.X, mouse.Point.Y, PanStartThreshold)) {
                panViewport = new PanViewport(panView, panForeground, panStartClient);
                panMovePending = true;
                Record("pan-start-request", "target=" + panView.ToInt64().ToString("X"));
                QueuePanWork();
            } else if (pan.Mode == 2) {
                panMovePending = true;
            }
            return false;
        }
        if (message == WM_RBUTTONUP) {
            panLatest = mouse.Point;
            if (pan.Mode == 1 && !pan.Move(mouse.Point.X, mouse.Point.Y, PanStartThreshold)) {
                clickReplayView = panView; clickReplayForeground = panForeground;
                clickReplayPoint = mouse.Point; clickReplayQueuedAt = DateTime.UtcNow;
                Record("pan-right-click-queued", "target=" + panView.ToInt64().ToString("X")
                    + " cursorPhysical=" + mouse.Point.X + "," + mouse.Point.Y);
            } else {
                EndGrab("right-released");
            }
            pan.Release(); panView = IntPtr.Zero;
            return true;
        }
        if (message == WM_MOUSEWHEEL) return WheelBlockedByPan(pan.Mode);
        // Additional buttons cancel pan, but retain their original operation.
        if (message == 0x0201 || message == 0x0207 || message == 0x020B)
            CancelPan("other-button");
        return false;
    }

    static IntPtr OnMouse(int code, IntPtr message, IntPtr data)
    {
        if (code >= 0)
        {
            mouseCallbacks++;
            try
            {
                if (!MouseMessageRelevant(message.ToInt32(), pan.Mode)) return CallNextHookEx(hook, code, message, data);
                var m = (MouseData)Marshal.PtrToStructure(data, typeof(MouseData));
                int kind = message.ToInt32();
                if (IsOwnRightClick(kind, m.Extra)) return CallNextHookEx(hook, code, message, data);
                if (kind == WM_MOUSEWHEEL || kind == WM_RBUTTONDOWN || kind == 0x0201 || kind == 0x0207 || kind == 0x020B)
                    clickReplayView = IntPtr.Zero; // A new user action cancels an older deferred click.
                if (kind == WM_MOUSEWHEEL) rawWheels++;
                if (kind == WM_RBUTTONDOWN) { rawRightDowns++; Record("right-down-received", "flags=" + m.Flags); }
                if ((m.Flags & 1u) != 0) {
                    if (kind == WM_MOUSEWHEEL || kind == WM_RBUTTONDOWN || kind == WM_RBUTTONUP)
                        Record("injected-mouse-input-accepted", "message=" + kind.ToString("X") + " flags=" + m.Flags + "; same drawing scope checks apply");
                }
                if (HandlePan(kind, m)) return new IntPtr(1);
                if (kind != WM_MOUSEWHEEL) return CallNextHookEx(hook, code, message, data);
                receivedWheels++;
                IntPtr view;
                POINT messagePoint;
                if (Eligible(m.Point, out view, out messagePoint))
                {
                    // PostMessage does not return through the low-level hook (no recursion).
                    // MK_CONTROL requests native zoom without pressing/releasing any keys.
                    int w = WheelParameter(m.Data);
                    int l = PointParameter(messagePoint.X, messagePoint.Y);
                    if (PostMessage(view, WM_MOUSEWHEEL, new IntPtr(w), new IntPtr(l)))
                    { wheelCount++; Record("posted", "target=" + view.ToInt64().ToString("X")); return new IntPtr(1); }
                    Record("post-failed", "win32=" + Marshal.GetLastWin32Error());
                }
            }
            catch (Exception ex) {
                Record("exception", ex.GetType().Name + ": " + ex.Message);
                if (pan.Mode != 0) {
                    try { CancelPan("exception"); } catch { pan.Cancel(); }
                    if (message.ToInt32() == WM_RBUTTONUP) pan.Release();
                    if (message.ToInt32() == WM_RBUTTONDOWN || message.ToInt32() == WM_RBUTTONUP) return new IntPtr(1);
                }
            }
        }
        return CallNextHookEx(hook, code, message, data);
    }

    static void CheckInputHook()
    {
        POINT cursor;
        if (!GetPhysicalCursorPos(out cursor)) return;
        IntPtr foreground = GetForegroundWindow();
        uint pid; GetWindowThreadProcessId(foreground, out pid);
        bool inScope = stateMode != 0 && pid == capturePid;
        if (!inScope && stateMode == 2) {
            IntPtr hit = WindowFromPhysicalPoint(cursor);
            inScope = ClassOf(hit) == "OrRandomView" && GetDlgCtrlID(hit) == 0xE900
                && DrawingNavigationAllowed(foreground, hit);
        }
        if (!inputWatchdog.Sample(cursor.X, cursor.Y, mouseCallbacks, inScope)) return;
        // Windows may remove a timed-out low-level hook without notifying its
        // owner. Rearm only when physical cursor motion repeatedly lacks any
        // hook callback, not merely because the user is idle or using a keyboard.
        EndGrab("input-hook-recovery"); pan.Release();
        if (hook != IntPtr.Zero) UnhookWindowsHookEx(hook);
        hook = SetWindowsHookEx(WH_MOUSE_LL, callback, GetModuleHandle(null), 0);
        if (hook == IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
        hookRearms++; Log("Input hook rearmed after cursor motion without callbacks; rearm=" + hookRearms, "WARN input-hook-rearmed");
    }

    // Separate one-shot process, no wheel preference changes. Capture's
    // custom MFC popup need not be #32768 / HMENU or set GUI_INMENUMODE.
    // Execute the enabled Signals MENUITEM in the newly opened Capture-owned
    // popup through MSAA. Never guess coordinates, send mnemonics, or blindly
    // dispatch the cached command 14844 after merely opening the popup.
    internal static bool SignalsMenuItemAllowed(uint id, uint state, IntPtr subMenu)
    { return id == 14844 && (state & 3u) == 0 && subMenu == IntPtr.Zero; }

    internal static bool SignalsAccessibleItemAllowed(string name, int role, int state)
    {
        if (name == null || role != 12) return false; // ROLE_SYSTEM_MENUITEM
        // UNAVAILABLE, INVISIBLE, OFFSCREEN, HASPOPUP.
        if ((state & (1 | 0x8000 | 0x10000 | 0x40000000)) != 0) return false;
        string label = name.Split('\t')[0].Replace("&", "").Trim();
        return label.Equals("Signals", StringComparison.OrdinalIgnoreCase);
    }

    internal static void WriteSignalsResult(string resultPath, string result)
    {
        // Publish only a complete UTF-8 acknowledgement, never a partial write.
        string staging = resultPath + ".writing";
        bool created = false;
        try {
            using (var stream = new FileStream(staging, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {created = true; using (var writer = new StreamWriter(stream, new UTF8Encoding(false))) {writer.Write(result);}}
            File.Move(staging, resultPath);
        } finally {if (created && File.Exists(staging)) File.Delete(staging);}
    }

    sealed class SignalsAccessibleItem
    {
        internal IAccessible Parent;
        internal object Child;
        internal IntPtr Window;
    }

    internal enum SignalsCleanupProbe { Gone, Safe, Unsafe }
    internal enum SignalsCleanupResult { Closed, Skipped, StillOpen }
    // https://learn.microsoft.com/en-us/windows/win32/winmsg/wm-cancelmode
    internal const uint SignalsCancelMessage = 0x001F; // WM_CANCELMODE
    internal const uint SignalsEscapeMessage = 0x0100; // WM_KEYDOWN, only to captured popup

    internal static bool SignalsGestureMessage(bool keyboard, int message, UIntPtr extra)
    {
        if (keyboard) return message == 0x0100 || message == 0x0101 || message == 0x0104 || message == 0x0105;
        // Hover is not a new gesture. Ignore only our tagged native right-click
        // pair; injected clicks from drivers/accessibility still count.
        if (IsOwnRightClick(message, extra)) return false;
        return message >= 0x0201 && message <= 0x020E;
    }

    internal sealed class SignalsGestureState
    {
        int generation;
        readonly bool[] initialKeys = new bool[256];
        internal int Generation { get { return Interlocked.CompareExchange(ref generation, 0, 0); } }
        // Called on the observer thread after installing hooks, before pumping
        // their callbacks. Transient held-state only; no key content or history.
        internal void SeedHeldKeys(Func<int, bool> down)
        { for (int key=8; key<initialKeys.Length; key++) initialKeys[key] = key != 0x1B && down(key); }
        internal void ObserveKeyboard(int message, int key)
        {
            if (!SignalsGestureMessage(true, message, UIntPtr.Zero)) return;
            bool up = message == 0x0101 || message == 0x0105;
            if (key >= 8 && key < initialKeys.Length && initialKeys[key]) {
                // Original shortcut autorepeat/release is not a new action.
                // Once released, pressing it again DOES cancel the request.
                if (up) initialKeys[key] = false;
                return;
            }
            Interlocked.Increment(ref generation);
        }
        internal void Observe(bool keyboard, int message, UIntPtr extra)
        { if (SignalsGestureMessage(keyboard, message, extra)) Interlocked.Increment(ref generation); }
        internal bool Unchanged(int checkpoint) { return Generation == checkpoint; }
    }

    // Short-lived, read-only observer for this single Alt+S request. A dedicated
    // message-pump thread keeps callbacks responsive while cross-process MSAA
    // runs. Never swallow/replay input, record key values, or log mouse motion.
    // https://learn.microsoft.com/en-us/windows/win32/winmsg/lowlevelmouseproc
    internal sealed class SignalsGestureObserver : IDisposable
    {
        internal readonly SignalsGestureState State = new SignalsGestureState();
        readonly ManualResetEvent ready = new ManualResetEvent(false);
        readonly Thread worker;
        readonly HookProc mouseCallback, keyboardCallback;
        IntPtr mouseHook, keyboardHook;
        uint threadId;
        volatile bool stopped, listening;
        internal bool Ready { get { return listening && !stopped; } }
        internal bool HasExited { get { return !worker.IsAlive; } }

        internal SignalsGestureObserver()
        {
            mouseCallback = delegate(int code, IntPtr message, IntPtr data) {
                if (code >= 0 && message.ToInt32() != WM_MOUSEMOVE) {
                    MouseData input = (MouseData)Marshal.PtrToStructure(data, typeof(MouseData));
                    State.Observe(false, message.ToInt32(), input.Extra);
                }
                return CallNextHookEx(mouseHook, code, message, data);
            };
            keyboardCallback = delegate(int code, IntPtr message, IntPtr data) {
                // KBDLLHOOKSTRUCT begins with DWORD vkCode. Do not retain/log it.
                if (code >= 0) State.ObserveKeyboard(message.ToInt32(), Marshal.ReadInt32(data));
                return CallNextHookEx(keyboardHook, code, message, data);
            };
            worker = new Thread(Run);
            worker.IsBackground = true;
            worker.Name = "Signals gesture guard";
            worker.Start();
            // Done BEFORE opening the popup, so setup does not extend its flash.
            if (!ready.WaitOne(200)) stopped = true;
        }

        void Run()
        {
            try {
                threadId = GetCurrentThreadId();
                using (var context = new ApplicationContext())
                using (var lifetime = new System.Windows.Forms.Timer()) {
                    mouseHook = SetWindowsHookEx(WH_MOUSE_LL, mouseCallback, GetModuleHandle(null), 0);
                    keyboardHook = SetWindowsHookEx(13, keyboardCallback, GetModuleHandle(null), 0);
                    if (mouseHook == IntPtr.Zero || keyboardHook == IntPtr.Zero) return;
                    State.SeedHeldKeys(delegate(int key) { return GetAsyncKeyState(key) < 0; });
                    // Timer creates the message queue before publishing readiness.
                    // Self-expire even if an accessibility call hangs in Capture.
                    lifetime.Interval = 10000;
                    lifetime.Tick += delegate { context.ExitThread(); };
                    lifetime.Start();
                    listening = true;
                    ready.Set();
                    if (!stopped) Application.Run(context);
                }
            } catch { /* Missing observer means cleanup is skipped, not retried. */ }
            finally {
                listening = false;
                if (mouseHook != IntPtr.Zero) UnhookWindowsHookEx(mouseHook);
                if (keyboardHook != IntPtr.Zero) UnhookWindowsHookEx(keyboardHook);
                ready.Set();
            }
        }

        public void Dispose()
        {
            stopped = true;
            if (threadId != 0) PostThreadMessage(threadId, 0x0012, IntPtr.Zero, IntPtr.Zero); // WM_QUIT
            if (worker.Join(200)) ready.Close();
        }
    }

    internal static bool SignalsPopupStyleAllowed(uint style)
    {
        // Standard/MFC menus may have WS_BORDER, but are not captioned/system
        // menu windows or child controls. Reject floating panes and dialogs.
        return (style & 0x80000000u) != 0 && (style & 0x40000000u) == 0
            && (style & 0x00080000u) == 0 && (style & 0x00C00000u) != 0x00C00000u;
    }

    internal static bool SignalsCleanupTargetAllowed(bool newlyCreated, bool inCaptureScope,
        bool popupStyle, bool applicationWindow, string className)
    {
        // A previously identified Signals MENUITEM is also required by the caller.
        // Never dismiss the drawing, main frame, a dialog or a floating result pane.
        return newlyCreated && inCaptureScope && popupStyle && !applicationWindow
            && (className == "#32768" || (className != null && className.StartsWith("Afx", StringComparison.Ordinal)));
    }

    internal static SignalsCleanupProbe SignalsCleanupEligibility(bool visible, bool sameIdentity,
        bool allowedTarget, bool sameContext, bool sameInput)
    {
        if (!visible) return SignalsCleanupProbe.Gone;
        return sameIdentity && allowedTarget && sameContext && sameInput
            ? SignalsCleanupProbe.Safe : SignalsCleanupProbe.Unsafe;
    }

    internal static SignalsCleanupResult FinishSignalsPopup(Func<SignalsCleanupProbe> probe,
        Action<uint> dismiss, Action<int> pause)
    {
        SignalsCleanupProbe state = probe();
        if (state == SignalsCleanupProbe.Gone) return SignalsCleanupResult.Closed;
        if (state == SignalsCleanupProbe.Unsafe) return SignalsCleanupResult.Skipped;
        // No grace delay: already-closed menus get no messages; an exact still-
        // visible popup is cancelled as soon as Signals returns.
        foreach (uint message in new uint[] {SignalsCancelMessage, SignalsEscapeMessage}) {
            state = probe();
            if (state == SignalsCleanupProbe.Gone) return SignalsCleanupResult.Closed;
            if (state == SignalsCleanupProbe.Unsafe) return SignalsCleanupResult.Skipped;
            dismiss(message);
            for (int attempt=0; attempt<3; attempt++) {
                pause(10);
                state = probe();
                if (state == SignalsCleanupProbe.Gone) return SignalsCleanupResult.Closed;
                if (state == SignalsCleanupProbe.Unsafe) return SignalsCleanupResult.Skipped;
            }
        }
        return SignalsCleanupResult.StillOpen;
    }

    sealed class SignalsPopupTicket
    {
        internal IntPtr Window, MatchedWindow, OwnerRoot;
        internal string ClassName;
        internal uint Thread;
        internal int GestureCheckpoint;
        internal bool Allowed;
        internal SignalsGestureObserver Input;
    }

    static SignalsPopupTicket CaptureSignalsPopup(SignalsAccessibleItem item,
        HashSet<IntPtr> baseline, IntPtr foreground, IntPtr view, SignalsGestureObserver input)
    {
        // Resolve an accessible child to its popup root BEFORE invoking Signals.
        var ticket = new SignalsPopupTicket();
        ticket.MatchedWindow = item.Window;
        ticket.Window = GetAncestor(item.Window, 2); // GA_ROOT, not ROOTOWNER
        ticket.ClassName = ClassOf(ticket.Window);
        ticket.OwnerRoot = GetAncestor(ticket.Window, 3);
        uint pid;
        ticket.Thread = GetWindowThreadProcessId(ticket.Window, out pid);
        ticket.Allowed = SignalsCleanupTargetAllowed(!baseline.Contains(ticket.Window),
            pid == capturePid && SignalsPopupInScope(ticket.Window, foreground, view),
            SignalsPopupStyleAllowed(unchecked((uint)GetWindowLong(ticket.Window, -16))),
            ticket.Window == foreground || ticket.Window == view || ticket.Window == GetAncestor(foreground, 2)
                || ticket.Window == GetAncestor(view, 2), ticket.ClassName);
        ticket.Input = input;
        ticket.GestureCheckpoint = input.State.Generation;
        Log("Signals cleanup ticket: window=" + ticket.Window.ToInt64().ToString("X")
            + " class=" + ticket.ClassName + " allowed=" + ticket.Allowed + " observerReady=" + input.Ready);
        return ticket;
    }

    static SignalsCleanupProbe ProbeSignalsPopup(SignalsPopupTicket ticket, IntPtr foreground, IntPtr view)
    {
        if (ticket.Window == IntPtr.Zero) {
            return !IsWindow(ticket.MatchedWindow) || !IsWindowVisible(ticket.MatchedWindow)
                ? SignalsCleanupProbe.Gone : SignalsCleanupProbe.Unsafe;
        }
        bool visible = IsWindow(ticket.Window) && IsWindowVisible(ticket.Window);
        if (!visible) return SignalsCleanupProbe.Gone;
        uint pid;
        bool identity = GetWindowThreadProcessId(ticket.Window, out pid) == ticket.Thread
            && pid == capturePid && ClassOf(ticket.Window) == ticket.ClassName
            && GetAncestor(ticket.Window, 3) == ticket.OwnerRoot
            && SignalsPopupStyleAllowed(unchecked((uint)GetWindowLong(ticket.Window, -16)));
        bool unchangedInput = ticket.Input.Ready && ticket.Input.State.Unchanged(ticket.GestureCheckpoint);
        foreach (int key in modifierKeys)
            if (ScopeInputBlocks(key, false, true) && GetAsyncKeyState(key) < 0) unchangedInput = false;
        if (GetAsyncKeyState(0x1B) < 0) unchangedInput = false;
        bool context = GetForegroundWindow() == foreground && IsWindow(view) && IsWindowEnabled(view)
            && SignalsPopupInScope(ticket.Window, foreground, view) && DrawingBelongsToForeground(foreground, view);
        SignalsCleanupProbe result = SignalsCleanupEligibility(visible, identity, ticket.Allowed, context, unchangedInput);
        if (result == SignalsCleanupProbe.Unsafe) Log("Signals cleanup guard: identity=" + identity
            + " allowed=" + ticket.Allowed + " context=" + context + " gestureUnchanged=" + unchangedInput
            + " foreground=" + GetForegroundWindow().ToInt64().ToString("X")
            + " expectedForeground=" + foreground.ToInt64().ToString("X"));
        return result;
    }

    static SignalsCleanupResult CompleteSignalsPopup(SignalsPopupTicket ticket, IntPtr foreground, IntPtr view)
    {
        try {
            SignalsCleanupResult result = FinishSignalsPopup(
                delegate { return ProbeSignalsPopup(ticket, foreground, view); },
                delegate(uint message) {
                    // Revalidate immediately before posting; never send Escape
                    // to Capture's frame/drawing or use global keyboard input.
                    if (ProbeSignalsPopup(ticket, foreground, view) != SignalsCleanupProbe.Safe) return;
                    IntPtr key = message == SignalsEscapeMessage ? new IntPtr(0x1B) : IntPtr.Zero;
                    IntPtr data = message == SignalsEscapeMessage ? new IntPtr(0x00010001) : IntPtr.Zero;
                    bool posted = PostMessage(ticket.Window, message, key, data);
                    Log("Signals popup cleanup message=" + message.ToString("X") + " posted=" + posted
                        + " window=" + ticket.Window.ToInt64().ToString("X"));
                }, Thread.Sleep);
            Log("Signals popup cleanup=" + result + "; Signals will not be invoked again",
                result == SignalsCleanupResult.StillOpen ? "WARN signals-popup-still-open" : null);
            return result;
        } catch (Exception ex) {
            // The Signals action has already returned; never turn a cleanup
            // exception into a failed-action acknowledgement or retry the action.
            Log("Signals popup cleanup skipped after action: " + ex.Message, "WARN signals-cleanup-failed");
            return SignalsCleanupResult.Skipped;
        }
    }

    internal static bool SignalsPopupScopeAllowed(bool captureProcess, bool visible, bool sameOwner, bool sameDrawingThread)
    { return captureProcess && visible && (sameOwner || sameDrawingThread); }

    static bool SignalsPopupInScope(IntPtr window, IntPtr foreground, IntPtr view)
    {
        uint pid, viewPid;
        uint thread = GetWindowThreadProcessId(window, out pid);
        uint viewThread = GetWindowThreadProcessId(view, out viewPid);
        return SignalsPopupScopeAllowed(pid == capturePid && viewPid == capturePid, IsWindowVisible(window),
            GetAncestor(window, 3) == GetAncestor(foreground, 3), thread != 0 && thread == viewThread);
    }

    static List<IntPtr> CaptureVisibleWindows(IntPtr foreground, IntPtr view, bool includeChildren = true)
    {
        var windows = new List<IntPtr>();
        EnumWindows(delegate(IntPtr window, IntPtr unused) {
            if (!SignalsPopupInScope(window, foreground, view)) return true;
            windows.Add(window);
            if (!includeChildren) return true;
            EnumChildWindows(window, delegate(IntPtr child, IntPtr arg) {
                uint childPid; GetWindowThreadProcessId(child, out childPid);
                if (childPid == capturePid && IsWindowVisible(child)) windows.Add(child);
                return true;
            }, IntPtr.Zero);
            return true;
        }, IntPtr.Zero);
        return windows;
    }

    static void ScanSignalsAccessible(IAccessible accessible, object child, IntPtr window,
        List<SignalsAccessibleItem> matches, int depth, ref int budget, Stopwatch request)
    {
        if (accessible == null || depth > 6 || --budget < 0 || request.ElapsedMilliseconds > 3000) return;
        try {
            int role = Convert.ToInt32(accessible.get_accRole(child));
            int state = Convert.ToInt32(accessible.get_accState(child));
            // Capture's unnamed popup root throws E_INVALIDARG for accName(0).
            // Only leaf MENUITEM names are relevant; still traverse the root.
            string name = role == 12 ? accessible.get_accName(child) : null;
            if (SignalsAccessibleItemAllowed(name, role, state)) {
                matches.Add(new SignalsAccessibleItem {Parent=accessible, Child=child, Window=window});
                return;
            }
            // Simple children have no descendants. Ignore hidden branches.
            if (!(child is int) || (int)child != 0 || (state & (0x8000 | 0x10000)) != 0) return;
            int count = Math.Min(accessible.accChildCount, 128);
            if (count <= 0) return;
            var children = new object[count]; int obtained;
            if (AccessibleChildren(accessible, 0, count, children, out obtained) < 0) return;
            for (int i=0; i < obtained && budget > 0 && request.ElapsedMilliseconds <= 3000; i++) {
                var nested = children[i] as IAccessible;
                if (nested != null) ScanSignalsAccessible(nested, 0, window, matches, depth+1, ref budget, request);
                else if (children[i] is int) ScanSignalsAccessible(accessible, children[i], window, matches, depth+1, ref budget, request);
            }
        } catch (ArgumentException) { }
        catch (COMException) {} catch (InvalidCastException) {} catch (FormatException) {}
    }

    // Cache the successful object category, NEVER an HWND, network or COM item.
    static readonly Dictionary<string, uint> signalsObjectKinds = new Dictionary<string, uint>();
    internal static uint[] SignalsObjectOrder(uint preferred)
    {
        var order = new List<uint>();
        foreach (uint id in new uint[] {preferred, unchecked((uint)-4), unchecked((uint)-3), 0})
            if ((id == unchecked((uint)-4) || id == unchecked((uint)-3) || id == 0) && !order.Contains(id)) order.Add(id);
        return order.ToArray();
    }
    internal static int SignalsLookupPause(long elapsed) { return elapsed < 50 ? 1 : elapsed < 150 ? 10 : 30; }

    // MSAA needs a visible popup. Cover its expected footprint with the
    // pre-click pixels on a separate UI thread, even if Capture stalls in COM.
    sealed class SignalsCover : Form
    {
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override CreateParams CreateParams {
            get {
                CreateParams parameters = base.CreateParams;
                // WS_EX_NOACTIVATE | TOOLWINDOW | TRANSPARENT | LAYERED
                parameters.ExStyle |= 0x080800A0;
                return parameters;
            }
        }
    }

    internal static System.Drawing.Rectangle SignalsCoverBounds(System.Drawing.Rectangle screen,
        int x, int y, int dpi)
    {
        int width = 360 * dpi / 96, height = 800 * dpi / 96;
        return System.Drawing.Rectangle.Intersect(screen,
            new System.Drawing.Rectangle(x-width, y-height, width*2, height*2));
    }

    sealed class SignalsPreview : IDisposable
    {
        volatile bool stopped, ready;
        readonly object startup = new object();

        internal bool Start(POINT point, IntPtr foreground)
        {
            var thread = new Thread(delegate() {
                try {
                    var location = new System.Drawing.Point(point.X, point.Y);
                    var screen = Screen.FromPoint(location).Bounds;
                    using (var cover = new SignalsCover()) {
                        cover.FormBorderStyle = FormBorderStyle.None;
                        cover.ShowInTaskbar = false;
                        cover.StartPosition = FormStartPosition.Manual;
                        cover.AutoScaleMode = AutoScaleMode.None;
                        cover.Location = location;
                        int dpi;
                        using (var graphics = cover.CreateGraphics()) dpi = (int)graphics.DpiX;
                        var bounds = SignalsCoverBounds(screen, point.X, point.Y, dpi);
                        if (stopped || GetForegroundWindow() != foreground) return;
                        using (var pixels = new System.Drawing.Bitmap(bounds.Width, bounds.Height))
                        using (var timer = new System.Windows.Forms.Timer()) {
                            using (var graphics = System.Drawing.Graphics.FromImage(pixels))
                                graphics.CopyFromScreen(bounds.Location, System.Drawing.Point.Empty, bounds.Size);
                            cover.Bounds = bounds;
                            cover.BackgroundImageLayout = ImageLayout.None;
                            cover.BackgroundImage = pixels;
                            cover.Opacity = 0.997;
                            cover.TopMost = true;
                            var lifetime = Stopwatch.StartNew();
                            timer.Interval = 10;
                            timer.Tick += delegate {
                                if (stopped || lifetime.ElapsedMilliseconds >= 350 || GetForegroundWindow() != foreground)
                                    cover.Close();
                            };
                            if (stopped || GetForegroundWindow() != foreground) return;
                            cover.Show();
                            cover.Update();
                            lock (startup) {
                                if (stopped) return;
                                ready = true;
                                Monitor.Pulse(startup);
                            }
                            timer.Start();
                            Application.Run(cover);
                        }
                    }
                } catch (Exception ex) { Log("Signals cover skipped: " + ex.Message, "WARN signals-cover-failed"); }
                finally { lock (startup) { Monitor.Pulse(startup); } }
            });
            thread.IsBackground = true;
            thread.SetApartmentState(ApartmentState.STA);
            lock (startup) {
                thread.Start();
                // Allow the first WinForms initialization on cold start.
                Monitor.Wait(startup, 250);
                if (!ready) stopped = true;
                return ready;
            }
        }

        public void Dispose() { stopped = true; }
    }

    static SignalsAccessibleItem FindSignalsAccessible(List<IntPtr> candidates, Stopwatch request)
    {
        var guid = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
        foreach (IntPtr window in candidates) {
            if (request.ElapsedMilliseconds > 3000) break;
            string windowClass = ClassOf(window);
            uint preferred;
            if (!signalsObjectKinds.TryGetValue(windowClass, out preferred)) preferred = unchecked((uint)-4);
            foreach (uint objectId in SignalsObjectOrder(preferred)) {
                IAccessible accessible;
                try {
                    if (AccessibleObjectFromWindow(window, objectId, ref guid, out accessible) < 0 || accessible == null) continue;
                } catch (ArgumentException ex) {Log("MSAA object rejected window=" + window + " object=" + objectId + ": " + ex); continue;}
                var matches = new List<SignalsAccessibleItem>(); int budget = 384;
                ScanSignalsAccessible(accessible, 0, window, matches, 0, ref budget, request);
                if (matches.Count > 1) throw new InvalidOperationException("Ambiguous Signals items; nothing invoked");
                if (matches.Count == 1) {
                    if (signalsObjectKinds.Count < 32 || signalsObjectKinds.ContainsKey(windowClass))
                        signalsObjectKinds[windowClass] = objectId;
                    return matches[0];
                }
            }
        }
        return null;
    }

    static int PrepareSignalsContext(string resultPath, Func<bool> requestValid = null)
    {
        logPath = Path.Combine(Path.GetTempPath(), "OrCADSignalsNavigation-native.log");
        IntPtr foreground = IntPtr.Zero, view = IntPtr.Zero;
        var discovered = new HashSet<IntPtr>();
        bool invoked = false;
        SignalsGestureObserver input = null;
        var preview = new SignalsPreview();
        var total = Stopwatch.StartNew();
        try {
            Log("Signals request started: " + Version + "; Capture pid=" + capturePid);
            using (var target = Process.GetProcessById(capturePid)) {
                if (!target.ProcessName.Equals("Capture", StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("Target is not Capture");
            }
            ConfigureDpi(); stateMode = 2;
            // No Alt/S-specific release wait. Tcl may remap the binding; the
            // observer below tolerates original held keys/release, not new input.
            var wait = Stopwatch.StartNew();
            if (GetAsyncKeyState(0x1B) < 0) throw new InvalidOperationException("Signals request cancelled by Escape");
            foreground = GetForegroundWindow();
            uint pid; GetWindowThreadProcessId(foreground, out pid);
            if (pid != capturePid) throw new InvalidOperationException("Capture lost foreground");
            POINT point, logical;
            if (!GetPhysicalCursorPos(out point) || !Eligible(point, out view, out logical, false, true))
                throw new InvalidOperationException("Keep pointer over the selected network wire in the current drawing");
            var baseline = new HashSet<IntPtr>(CaptureVisibleWindows(foreground, view));
            Log("Window discovery baseline=" + baseline.Count + " foreground=" + foreground + " view=" + view);
            foreach (int key in modifierKeys) if (ScopeInputBlocks(key, false, true) && GetAsyncKeyState(key) < 0)
                throw new InvalidOperationException("Release mouse buttons before running Signals");
            input = new SignalsGestureObserver();
            int openingCheckpoint = input.State.Generation;
            Log("Signals gesture observer ready=" + input.Ready, input.Ready ? null : "WARN signals-observer-unavailable");
            uint inserted, cleanup;
            bool covered = preview.Start(point, foreground);
            POINT beforeClick;
            if (GetForegroundWindow() != foreground || !GetPhysicalCursorPos(out beforeClick)
                || beforeClick.X != point.X || beforeClick.Y != point.Y || GetAsyncKeyState(0x1B) < 0
                || (input.Ready && !input.State.Unchanged(openingCheckpoint)))
                throw new InvalidOperationException("Pointer or input changed before Signals popup");
            if (requestValid != null && !requestValid()) throw new InvalidOperationException("Signals request expired or cancelled before popup");
            if (!ReplayRightClick(delegate(NativeInput[] inputs) {
                return SendInput((uint)inputs.Length, inputs, Marshal.SizeOf(typeof(NativeInput)));
            }, out inserted, out cleanup)) throw new InvalidOperationException("Native right click failed: " + inserted);
            Log("Timing: before-popup=" + total.ElapsedMilliseconds + " ms; cover=" + covered);
            wait.Restart(); SignalsAccessibleItem item = null;
            while (wait.ElapsedMilliseconds < 3000) {
                POINT current;
                if (GetForegroundWindow() != foreground || !GetPhysicalCursorPos(out current)
                    || Math.Abs((long)current.X-point.X) >= 6 || Math.Abs((long)current.Y-point.Y) >= 6)
                    throw new InvalidOperationException("Pointer or active window changed during Signals request");
                if (GetAsyncKeyState(0x1B) < 0) throw new InvalidOperationException("Signals request cancelled by Escape");
                var candidates = new List<IntPtr>();
                // Most Capture popups are top-level: avoid enumerating the entire
                // drawing tree while the menu flashes. Retain the full fallback
                // for versions exposing their custom popup as a child window.
                foreach (IntPtr window in CaptureVisibleWindows(foreground, view, false)) if (!baseline.Contains(window)) {
                    candidates.Add(window);
                    if (discovered.Add(window)) Log("New context window=" + window.ToInt64().ToString("X") + " class=" + ClassOf(window));
                }
                item = FindSignalsAccessible(candidates, wait);
                if (item != null) break;
                {
                    var triedTopLevel = new HashSet<IntPtr>(candidates);
                    candidates.Clear();
                    foreach (IntPtr window in CaptureVisibleWindows(foreground, view))
                        if (!baseline.Contains(window) && !triedTopLevel.Contains(window)) {
                            candidates.Add(window);
                            if (discovered.Add(window)) Log("New fallback context window=" + window.ToInt64().ToString("X") + " class=" + ClassOf(window));
                        }
                    item = FindSignalsAccessible(candidates, wait);
                    if (item != null) break;
                }
                if (requestValid != null && !requestValid()) throw new InvalidOperationException("Signals request expired or cancelled during lookup");
                Thread.Sleep(SignalsLookupPause(wait.ElapsedMilliseconds));
            }
            if (item == null) throw new InvalidOperationException("No accessible enabled Signals menu item; new windows=" + discovered.Count);
            POINT finalPoint;
            if (wait.ElapsedMilliseconds > 3000 || !SignalsPopupInScope(item.Window, foreground, view) || GetForegroundWindow() != foreground
                || !GetPhysicalCursorPos(out finalPoint) || Math.Abs((long)finalPoint.X-point.X) >= 6
                || Math.Abs((long)finalPoint.Y-point.Y) >= 6 || GetAsyncKeyState(0x1B) < 0)
                throw new InvalidOperationException("Signals menu changed or request expired; nothing invoked");
            foreach (int key in modifierKeys) if (ScopeInputBlocks(key, false, true) && GetAsyncKeyState(key) < 0)
                throw new InvalidOperationException("New mouse/key gesture cancelled Signals request");
            if (!SignalsAccessibleItemAllowed(item.Parent.get_accName(item.Child), Convert.ToInt32(item.Parent.get_accRole(item.Child)),
                Convert.ToInt32(item.Parent.get_accState(item.Child)))) throw new InvalidOperationException("Signals item became unavailable");
            // Cross-process accessibility reads may block. Check the deadline
            // again after the last read; an expired helper must never act later.
            if (wait.ElapsedMilliseconds > 3000 || GetForegroundWindow() != foreground || GetAsyncKeyState(0x1B) < 0)
                throw new InvalidOperationException("Signals request expired or cancelled during menu readback");
            if (input.Ready && !input.State.Unchanged(openingCheckpoint))
                throw new InvalidOperationException("New mouse/key gesture cancelled Signals request");
            if (requestValid != null && !requestValid()) throw new InvalidOperationException("Signals request expired or cancelled before action");
            // An uncertain action is never retried with 14844; it may have run.
            SignalsPopupTicket popupTicket = CaptureSignalsPopup(item, baseline, foreground, view, input);
            if ((requestValid != null && !requestValid()) || GetForegroundWindow() != foreground
                || GetAsyncKeyState(0x1B) < 0 || (input.Ready && !input.State.Unchanged(openingCheckpoint)))
                throw new InvalidOperationException("Signals request cancelled during popup identity check");
            Log("Invoking accessible Signals menu action: window=" + item.Window.ToInt64().ToString("X") + " class=" + ClassOf(item.Window));
            Log("Timing: menu-lookup=" + wait.ElapsedMilliseconds + " ms; before-action=" + total.ElapsedMilliseconds + " ms");
            invoked = true;
            item.Parent.accDoDefaultAction(item.Child);
            Log("Signals menu action returned; native pane result not verified");
            Log("Timing: action-return=" + total.ElapsedMilliseconds + " ms");
            SignalsCleanupResult cleanupResult = CompleteSignalsPopup(popupTicket, foreground, view);
            preview.Dispose();
            Log("Timing: helper-total=" + total.ElapsedMilliseconds + " ms");
            WriteSignalsResult(resultPath, cleanupResult == SignalsCleanupResult.StillOpen
                ? "signals-invoked-menu-open" : "signals-invoked"); return 0;
        } catch (Exception ex) {
            Log("Signals menu action failed: " + ex, "ERROR signals-action-failed");
            try {WriteSignalsResult(resultPath, "error: " + ex.Message);} catch {}
            return 1;
        } finally {
            preview.Dispose();
            // Dismiss only newly-created, Capture-owned visible windows, never
            // inject Escape into the user's drawing or another application's UI.
            if (!invoked && GetForegroundWindow() == foreground) foreach (IntPtr window in discovered) {
                if (SignalsPopupInScope(window, foreground, view))
                    PostMessage(window, 0x001F, IntPtr.Zero, IntPtr.Zero);
            }
            if (input != null) input.Dispose();
        }
    }

    // Small negative ages can result from filesystem/system-clock granularity.
    // A large future timestamp must never create an indefinitely live request.
    internal static bool SignalsRequestFresh(double ageMs) { return ageMs >= -100 && ageMs <= 3000; }
    internal static bool SignalsRequestName(string name)
    {
        const string suffix = ".result.request";
        if (!name.StartsWith("request-", StringComparison.Ordinal) || !name.EndsWith(suffix, StringComparison.Ordinal)) return false;
        string token = name.Substring(8, name.Length-8-suffix.Length);
        if (token.Length == 0 || token.Length > 64) return false;
        foreach (char c in token) if ((c < '0' || c > '9') && c != '-') return false;
        return true;
    }

    // FileSystemWatcher notifications can duplicate or arrive before/after a
    // rescan. Claim by rename; only the claimant may perform one native action.
    // Payload is a fixed marker, not a command or an arbitrary output path.
    internal sealed class SignalsMailbox
    {
        readonly string root;
        readonly Func<string, Func<bool>, int> execute;
        internal SignalsMailbox(string directory, Func<string, Func<bool>, int> action)
        { root = directory; execute = action; }

        internal void Drain()
        {
            foreach (string request in Directory.GetFiles(root, "*.request")) {
                if (!SignalsRequestName(Path.GetFileName(request))) continue;
                string working = request + ".working";
                string result = request.Substring(0, request.Length-8);
                try { File.Move(request, working); } catch (IOException) { continue; }
                try {
                    Func<bool> valid = delegate {
                        return File.Exists(working) && !File.Exists(result + ".cancel")
                            && SignalsRequestFresh((DateTime.UtcNow-File.GetLastWriteTimeUtc(working)).TotalMilliseconds);
                    };
                    if (File.Exists(result) || File.Exists(result + ".writing")) continue;
                    var info = new FileInfo(working);
                    if (info.Length != "capture-ready-v21".Length || File.ReadAllText(working) != "capture-ready-v21") {
                        WriteSignalsResult(result, "error: Invalid Signals request protocol"); continue;
                    }
                    if (!valid()) {
                        WriteSignalsResult(result, "error: Signals request expired or cancelled; nothing invoked"); continue;
                    }
                    execute(result, valid);
                } catch (Exception ex) {
                    Log("Signals mailbox error: " + ex.Message, "ERROR signals-mailbox");
                    if (!File.Exists(result)) try { WriteSignalsResult(result, "error: " + ex.Message); } catch {}
                } finally {
                    try { File.Delete(working); File.Delete(result + ".cancel"); } catch {}
                }
            }
        }
    }

    internal static bool SignalsServerRootAllowed(string root, int pid)
    {
        var directory = new DirectoryInfo(Path.GetFullPath(root));
        string temp = Path.GetFullPath(Path.GetTempPath()).TrimEnd(Path.DirectorySeparatorChar);
        return directory.Parent != null && directory.Parent.FullName.TrimEnd(Path.DirectorySeparatorChar).Equals(temp, StringComparison.OrdinalIgnoreCase)
            && directory.Name.StartsWith("OrCADSignalsServer-" + pid + "-", StringComparison.Ordinal)
            && (directory.Attributes & FileAttributes.ReparsePoint) == 0;
    }

    // Separate from wheel/pan: disabling mouse navigation must not disable
    // Signals, and menu COM calls must not delay the navigation hook thread.
    static int RunSignalsServer(string root)
    {
        if (!Directory.Exists(root) || !SignalsServerRootAllowed(root, capturePid)) return 2;
        logPath = Path.Combine(Path.GetTempPath(), "OrCADSignalsNavigation-native.log");
        bool created;
        using (var mutex = new Mutex(true, "Local\\OrCADQuickToolsSignals_" + capturePid, out created)) {
            if (!created) return 1; // never run a second server for this Capture
            try {
                using (var target = Process.GetProcessById(capturePid)) {
                    if (!target.ProcessName.Equals("Capture", StringComparison.OrdinalIgnoreCase)) return 2;
                    ConfigureDpi();
                    return RunSignalsMailboxLoop(root, delegate {return !target.HasExited;}, PrepareSignalsContext);
                }
            } catch (Exception ex) { Log("Signals server failed: " + ex.Message, "ERROR signals-server"); return 1; }
        }
    }

    // Exposed internally for a no-input lifecycle test with a fake action.
    internal static int RunSignalsMailboxLoop(string root, Func<bool> alive, Func<string, Func<bool>, int> action)
    {
        using (var context = new ApplicationContext())
        using (var dispatcher = new Control())
        using (var watcher = new FileSystemWatcher(root, "*.request"))
        using (var timer = new System.Windows.Forms.Timer()) {
            IntPtr handle = dispatcher.Handle; // creates queue/input-idle, no visible form
            int queued = 0;
            var mailbox = new SignalsMailbox(root, action);
            Action drain = delegate {
                Interlocked.Exchange(ref queued, 0);
                try { if (!alive()) { context.ExitThread(); return; } }
                catch (Exception ex) { Log("Signals lifetime check failed: " + ex.Message, "ERROR signals-lifetime"); context.ExitThread(); return; }
                try { mailbox.Drain(); } catch (Exception ex) { Log("Signals inbox read failed: " + ex.Message, "WARN signals-inbox-read"); }
            };
            Action wake = delegate {
                if (Interlocked.Exchange(ref queued, 1) != 0) return;
                try { dispatcher.BeginInvoke(drain); }
                catch (InvalidOperationException) { Interlocked.Exchange(ref queued, 0); }
            };
            watcher.NotifyFilter = NotifyFilters.FileName;
            watcher.Created += delegate {wake();};
            watcher.Renamed += delegate {wake();};
            watcher.Error += delegate {wake();};
            watcher.EnableRaisingEvents = true;
            // File events trigger normal requests immediately; a low-frequency
            // rescan handles missed notifications and watches Capture lifetime.
            timer.Interval = 1000;
            timer.Tick += delegate {drain();};
            timer.Start();
            Log("Reusable Signals server started: " + Version + "; Capture pid=" + capturePid);
            wake(); // catch requests published during process startup
            Application.Run(context);
            Log("Reusable Signals server stopped");
            return 0;
        }
    }

    internal static bool SignalsLaunchReady(string marker)
    { return marker == "capture-ready-v17"; }

    // Tcl 8.4's Windows process launcher waits for a GUI child's input-idle
    // state even with exec ... &. Start a message loop FIRST; do not inject
    // the right click until Capture confirms exec returned. No visible form,
    // hooks, focus changes or input before that handshake.
    static int RunSignalsContext(string resultPath)
    {
        ConfigureDpi();
        int result = 1;
        var elapsed = Stopwatch.StartNew();
        using (var context = new ApplicationContext())
        using (var timer = new System.Windows.Forms.Timer()) {
            timer.Interval = 30;
            timer.Tick += delegate {
                string marker = null;
                try { if (File.Exists(resultPath + ".ready")) marker = File.ReadAllText(resultPath + ".ready"); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
                if (!SignalsLaunchReady(marker) && elapsed.ElapsedMilliseconds < 6500) return;
                timer.Stop();
                try {
                    if (!SignalsLaunchReady(marker)) {
                        logPath = Path.Combine(Path.GetTempPath(), "OrCADSignalsNavigation-native.log");
                        Log("Capture launch handshake timed out; no input sent", "WARN signals-launch-timeout");
                        WriteSignalsResult(resultPath, "error: Capture launch handshake timed out; update both TCL and EXE");
                    } else {
                        result = PrepareSignalsContext(resultPath);
                    }
                } finally { context.ExitThread(); }
            };
            timer.Start();
            Application.Run(context);
        }
        return result;
    }

    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr window, uint command);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern int GetWindowText(IntPtr window, StringBuilder title, int size);
    [DllImport("user32.dll", EntryPoint="SetWindowLongPtrW", SetLastError=true)]
    static extern IntPtr SetOwner64(IntPtr window, int field, IntPtr owner);
    [DllImport("user32.dll", EntryPoint="SetWindowLongW", SetLastError=true)]
    static extern int SetOwner32(IntPtr window, int field, int owner);

    [StructLayout(LayoutKind.Sequential)]
    struct MonitorInfo { public int Size; public RECT Bounds, Work; public uint Flags; }
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);
    [DllImport("user32.dll", EntryPoint="GetMonitorInfoW")]
    static extern bool GetMonitorInfo(IntPtr monitor, ref MonitorInfo info);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out RECT bounds);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr window);

    static bool CaptureProcessMatches()
    {
        if (capturePid <= 0) return false;
        using (var target = Process.GetProcessById(capturePid))
            return target.ProcessName.Equals("Capture", StringComparison.OrdinalIgnoreCase);
    }

    internal static bool ClipToolbarArea(ref RECT work, RECT frame)
    {
        work.L = Math.Max(work.L, frame.L); work.T = Math.Max(work.T, frame.T);
        work.R = Math.Min(work.R, frame.R); work.B = Math.Min(work.B, frame.B);
        return work.L < work.R && work.T < work.B;
    }

    static IntPtr CaptureFrame(uint preferredThread)
    {
        IntPtr frame = IntPtr.Zero;
        EnumWindows(delegate(IntPtr candidate, IntPtr ignored) {
            uint pid;
            uint thread = GetWindowThreadProcessId(candidate, out pid);
            if (pid != capturePid || !IsWindowVisible(candidate) || ClassOf(candidate) != "OrCaptureFrame") return true;
            if (frame == IntPtr.Zero || thread == preferredThread) frame = candidate;
            return preferredThread != 0 && thread != preferredThread;
        }, IntPtr.Zero);
        return frame;
    }

    internal static bool ToolbarAreaValid(RECT r)
    {
        return r.R - r.L >= 200 && r.B - r.T >= 260;
    }

    internal static string FormatRect(RECT r)
    {
        return System.String.Format(System.Globalization.CultureInfo.InvariantCulture,
            "{0} {1} {2} {3}", r.L, r.T, r.R, r.B);
    }

    static bool TryPopupArea(bool toolbar, out RECT rect)
    {
        rect = new RECT();
        IntPtr previous = IntPtr.Zero;
        try {
            IntPtr frame = CaptureFrame(0);
            if (frame == IntPtr.Zero) return false;
            try {
                previous = SetThreadDpiAwarenessContext(GetWindowDpiAwarenessContext(frame));
                if (previous == IntPtr.Zero) return false;
            } catch (EntryPointNotFoundException) { /* Older Windows: shared desktop scale. */ }
            var info = new MonitorInfo { Size = Marshal.SizeOf(typeof(MonitorInfo)) };
            if (!GetMonitorInfo(MonitorFromWindow(frame, 2), ref info)) return false;
            RECT r = info.Work;
            if (toolbar) {
                RECT bounds;
                if (IsIconic(frame) || !GetWindowRect(frame, out bounds) || !ClipToolbarArea(ref r, bounds)) return false;
            }
            rect = r;
            return true;
        } catch (Exception) { return false; }
        finally { if (previous != IntPtr.Zero) SetThreadDpiAwarenessContext(previous); }
    }

    // Read-only query before Tk maps the popup. Do not message the Capture UI
    // thread: it is waiting for these coordinates. Its units may differ from
    // this helper's physical pixels, especially on mixed-DPI desktops.
    static int PopupArea(bool toolbar)
    {
        try {
            if (toolbar && !CaptureProcessMatches()) return 2;
            RECT r;
            if (!TryPopupArea(toolbar, out r)) return 1;
            Console.WriteLine(FormatRect(r));
            return 0;
        } catch (Exception) { return 1; }
    }

    internal delegate bool ToolbarAreaProbe(out RECT rect);

    internal sealed class ToolbarAreaTracker
    {
        bool hasLast;
        RECT last;

        internal bool Accept(bool available, RECT current, out RECT changed)
        {
            changed = current;
            if (!available || !ToolbarAreaValid(current)) return false;
            if (hasLast && last.L == current.L && last.T == current.T &&
                last.R == current.R && last.B == current.B) return false;
            last = current;
            hasLast = true;
            return true;
        }
    }

    sealed class WinEventSubscription : IDisposable
    {
        const uint EventMoveSizeEnd = 0x000Bu;
        const uint EventMinimizeEnd = 0x0017u;
        const uint EventObjectLocationChange = 0x800Bu;
        readonly WinEventProc callback;
        readonly IntPtr[] hooks = new IntPtr[3];

        internal WinEventSubscription(uint pid, Action onChange)
        {
            callback = delegate(IntPtr hook, uint eventType, IntPtr hwnd, int idObject, int idChild, uint thread, uint time) {
                try {
                    if (idObject != 0 || idChild != 0 || hwnd == IntPtr.Zero) return;
                    if (ClassOf(hwnd) == "OrCaptureFrame") onChange();
                } catch {}
            };
            System.Runtime.CompilerServices.RuntimeHelpers.PrepareDelegate(callback);
            uint[] events = new uint[] { EventMoveSizeEnd, EventMinimizeEnd, EventObjectLocationChange };
            for (int i = 0; i < events.Length; i++)
                hooks[i] = SetWinEventHook(events[i], events[i], IntPtr.Zero, callback, pid, 0, 0);
        }

        public void Dispose()
        {
            for (int i = 0; i < hooks.Length; i++) {
                if (hooks[i] != IntPtr.Zero) {
                    UnhookWinEvent(hooks[i]);
                    hooks[i] = IntPtr.Zero;
                }
            }
        }
    }

    internal sealed class ToolbarWatchRelay : IDisposable
    {
        readonly ToolbarAreaTracker tracker = new ToolbarAreaTracker();
        readonly ToolbarAreaProbe probe;
        readonly Action<string> emitLine;
        readonly IDisposable subscription;
        bool dirty;
        int idleTicks;

        internal ToolbarWatchRelay(ToolbarAreaProbe probe, Func<Action, IDisposable> subscribe, Action<string> emitLine)
        {
            this.probe = probe;
            this.emitLine = emitLine;
            this.subscription = subscribe != null ? subscribe(delegate { dirty = true; }) : null;
        }

        void Emit()
        {
            RECT current, changed;
            bool ok = probe(out current);
            if (tracker.Accept(ok, current, out changed))
                emitLine("area " + FormatRect(changed));
        }

        internal void EmitInitial()
        {
            emitLine("toolbar-watch-ready");
            Emit();
        }

        internal void Tick()
        {
            if (dirty || ++idleTicks >= 20) {
                dirty = false;
                idleTicks = 0;
                Emit();
            }
        }

        public void Dispose()
        {
            if (subscription != null) subscription.Dispose();
        }
    }

    internal static bool ParseRunFlags(string[] args, int startIndex, out bool relayFind, out bool relayToolbar)
    {
        relayFind = false;
        relayToolbar = false;
        for (int i = startIndex; i < args.Length; i++) {
            if (args[i] == "--find") {
                if (relayFind) return false;
                relayFind = true;
            } else if (args[i] == "--toolbar") {
                if (relayToolbar) return false;
                relayToolbar = true;
            } else return false;
        }
        return true;
    }

    internal static void WatchToolbar(Process owner, ToolbarAreaProbe probe, Func<Action, IDisposable> subscribe)
    {
        IntPtr input = GetStdHandle(-10);
        MsgWaitForMultipleObjects(0, IntPtr.Zero, false, 1, 0);
        using (var context = new ApplicationContext())
        using (var timer = new System.Windows.Forms.Timer())
        using (var relay = new ToolbarWatchRelay(probe, subscribe, delegate(string line) {
            Console.WriteLine(line);
            Console.Out.Flush();
        })) {
            timer.Interval = 50;
            timer.Tick += delegate {
                try {
                    if (owner.HasExited || !FindPipeOpen(input)) { context.ExitThread(); return; }
                    relay.Tick();
                } catch { context.ExitThread(); }
            };
            relay.EmitInitial();
            timer.Start();
            Application.Run(context);
        }
    }

    static int RunWatchToolbar()
    {
        logPath = Path.Combine(Path.GetTempPath(), "OrCADQuickWindows.log");
        try {
            if (capturePid <= 0) return 2;
            using (var owner = Process.GetProcessById(capturePid)) {
                if (!owner.ProcessName.Equals("Capture", StringComparison.OrdinalIgnoreCase) || owner.HasExited) return 2;
                WatchToolbar(owner,
                    delegate(out RECT r) { return TryPopupArea(true, out r); },
                    delegate(Action onChange) { return new WinEventSubscription((uint)capturePid, onChange); });
            }
            return 0;
        } catch (Exception ex) { Log("toolbar watch: " + ex.Message, "ERROR toolbar-watch"); return 1; }
    }

    internal enum PopupKind { Navigator, Toolbar, Finder, NetReview }

    internal static bool PopupTitleMatches(PopupKind kind, string title)
    {
        switch (kind) {
            case PopupKind.Toolbar: return title == "OrCAD Quick Tools";
            case PopupKind.NetReview: return title == "\u5168\u8BBE\u8BA1\u7F51\u7EDC\u68C0\u67E5 \u00B7 \u53EA\u8BFB";
            case PopupKind.Finder: return title == "\u6279\u91CF\u4F4D\u53F7\u5B9A\u4F4D \u00B7 OrCAD Quick Tools";
            case PopupKind.Navigator:
                return title != null && title.StartsWith("\u7F51\u7EDC\u5BFC\u822A  \u00B7  ", StringComparison.Ordinal);
            default: return false;
        }
    }

    // Verify both the original Tk handle and the actual toplevel before
    // changing its owner. Each command accepts only its own window type.
    static bool PopupMatches(IntPtr child, IntPtr popup, uint thread, PopupKind kind)
    {
        uint pid;
        if (thread == 0 || GetWindowThreadProcessId(child, out pid) != thread || pid != capturePid ||
            GetAncestor(child, 2) != popup || GetWindowThreadProcessId(popup, out pid) != thread ||
            pid != capturePid || ClassOf(popup) != "TkTopLevel") return false;
        var title = new StringBuilder(128);
        return GetWindowText(popup, title, title.Capacity) > 0 && PopupTitleMatches(kind, title.ToString());
    }

    // Windows keeps an owned popup above its owner without activation.
    static int OwnPopup(string handle, PopupKind kind)
    {
        const int OwnerField = -8; // GWLP_HWNDPARENT on a top-level window
        const uint Owner = 4; // GW_OWNER
        string label = kind.ToString();
        logPath = Path.Combine(Path.GetTempPath(), "OrCADQuickWindows.log");
        try {
            long value;
            if (!long.TryParse(handle, out value) || value == 0 || !CaptureProcessMatches()) return 2;
            IntPtr child = new IntPtr(value), popup = GetAncestor(child, 2);
            uint pid;
            uint thread = GetWindowThreadProcessId(popup, out pid);
            if (!PopupMatches(child, popup, thread, kind)) return 2;
            IntPtr frame = CaptureFrame(thread);
            if (frame == IntPtr.Zero || !PopupMatches(child, popup, thread, kind) ||
                GetWindowThreadProcessId(frame, out pid) == 0 || pid != capturePid || ClassOf(frame) != "OrCaptureFrame") return 1;
            IntPtr previous = GetWindow(popup, Owner);
            if (previous != IntPtr.Zero) return previous == frame ? 0 : 1;
            if (IntPtr.Size == 8) SetOwner64(popup, OwnerField, frame);
            else SetOwner32(popup, OwnerField, frame.ToInt32());
            int error = Marshal.GetLastWin32Error();
            bool attached = GetWindow(popup, Owner) == frame;
            Log(label + " pid=" + capturePid + " owner verified=" + attached + (attached ? "" : " error=" + error),
                attached ? null : "WARN popup-owner-unverified");
            return attached ? 0 : 1;
        } catch (Exception ex) { Log(label + " owner: " + ex.Message, "ERROR popup-owner"); return 1; }
    }

    // The first F-down decides the whole press. Never turn a held F into a
    // shortcut when Ctrl is pressed later or when focus changes mid-press.
    internal sealed class FindGesture
    {
        bool held, claimed, pending;
        internal bool Held { get { return held; } }
        internal bool Route(bool down, bool owner, bool ctrlOnly, bool drawing)
        {
            if (!down) {
                bool handled = claimed && owner;
                held = claimed = false;
                return handled;
            }
            if (held) return claimed && owner;
            held = true;
            claimed = owner && ctrlOnly && drawing;
            if (claimed) pending = true;
            return claimed;
        }
        internal bool Take()
        {
            bool send = pending;
            pending = false;
            return send;
        }
    }

    internal static bool FindScope(bool owned, uint flags, bool captured, string name, int id, bool mdi)
    {
        return owned && (flags & ~1u) == 0 && !captured && mdi
            && name == "OrRandomView" && id == 0xE900;
    }

    static bool FocusedDrawing(IntPtr frame, uint thread)
    {
        var gui = new GuiInfo(); gui.Size = Marshal.SizeOf(gui);
        if (!GetGUIThreadInfo(thread, ref gui) || gui.Focus == IntPtr.Zero ||
            gui.Active != frame || !IsWindowVisible(gui.Focus)) return false;
        IntPtr p = GetParent(gui.Focus);
        bool mdi = false;
        for (int i = 0; i < 16 && p != IntPtr.Zero && p != frame; i++, p = GetParent(p)) {
            if (ClassOf(p) == "MDIClient") { mdi = true; break; }
        }
        return FindScope(DrawingBelongsToForeground(frame, gui.Focus), gui.Flags,
            gui.Capture != IntPtr.Zero, ClassOf(gui.Focus), GetDlgCtrlID(gui.Focus), mdi)
            && GetForegroundWindow() == frame;
    }

    // Capture's own accelerator is dispatched before a timer can see Ctrl+F.
    // Filter synchronously, with no I/O or cross-process messages in the
    // callback. The helper's UI thread sends the notification after returning.
    // Never reserve a desktop hotkey or retain/log any keyboard input.
    internal sealed class FindShortcut : IDisposable
    {
        const int WH_KEYBOARD_LL = 13, VK_F = 0x46;
        readonly FindGesture gesture = new FindGesture();
        readonly HookProc filter;
        IntPtr handle;
        internal FindShortcut() { filter = Filter; }
        internal bool Start()
        {
            if (handle != IntPtr.Zero) return true;
            System.Runtime.CompilerServices.RuntimeHelpers.PrepareDelegate(filter);
            handle = SetWindowsHookEx(WH_KEYBOARD_LL, filter, GetModuleHandle(null), 0);
            if (handle == IntPtr.Zero) return false;
            if (GetAsyncKeyState(VK_F) < 0) gesture.Route(true, false, false, false);
            return true;
        }
        internal static bool ExactCtrl(bool control, bool shift, bool alt, bool leftWin, bool rightWin)
        { return control && !shift && !alt && !leftWin && !rightWin; }
        IntPtr Filter(int code, IntPtr message, IntPtr data)
        {
            try {
                if (code == 0 && handle != IntPtr.Zero && Marshal.ReadInt32(data) == VK_F) {
                    int msg = message.ToInt32();
                    bool down = msg == 0x100 || msg == 0x104;
                    if (down || msg == 0x101 || msg == 0x105) {
                        IntPtr frame = GetForegroundWindow();
                        uint pid;
                        uint thread = GetWindowThreadProcessId(frame, out pid);
                        bool owner = thread != 0 && pid == capturePid;
                        bool chord = down && !gesture.Held && owner &&
                            ExactCtrl(GetAsyncKeyState(0x11) < 0, GetAsyncKeyState(0x10) < 0,
                                GetAsyncKeyState(0x12) < 0, GetAsyncKeyState(0x5B) < 0, GetAsyncKeyState(0x5C) < 0);
                        if (gesture.Route(down, owner, chord, chord && FocusedDrawing(frame, thread)))
                            return new IntPtr(1);
                    }
                }
            } catch { /* On uncertainty, leave handling to the application. */ }
            return CallNextHookEx(handle, code, message, data);
        }
        internal bool Take() { return gesture.Take(); }
        public void Dispose()
        {
            if (handle != IntPtr.Zero) UnhookWindowsHookEx(handle);
            handle = IntPtr.Zero;
        }
    }

    internal static void SendFind()
    {
        long seconds = (DateTime.UtcNow.Ticks - 621355968000000000L) / TimeSpan.TicksPerSecond;
        Console.WriteLine("find-owned " + seconds.ToString(System.Globalization.CultureInfo.InvariantCulture));
        Console.Out.Flush();
        Log("Find routed from focused schematic");
    }

    static bool FindPipeOpen(IntPtr input)
    {
        uint bytes;
        return PeekNamedPipe(input, IntPtr.Zero, 0, IntPtr.Zero, out bytes, IntPtr.Zero) && bytes == 0;
    }

    // Only used when mouse navigation is disabled. The pipe closes when
    // navigation is enabled again or Capture exits.
    internal static void WatchFind(Process owner, Func<bool> pressed, ToolbarWatchRelay toolbarRelay = null)
    {
        IntPtr input = GetStdHandle(-10);
        MsgWaitForMultipleObjects(0, IntPtr.Zero, false, 1, 0);
        int toolbarTicks = 0;
        // The keyboard filter needs a message pump even with mouse navigation off.
        using (var context = new ApplicationContext())
        using (var timer = new System.Windows.Forms.Timer()) {
            timer.Interval = 15;
            timer.Tick += delegate {
                try {
                    if (owner.HasExited || !FindPipeOpen(input)) { context.ExitThread(); return; }
                    if (pressed()) SendFind();
                    if (toolbarRelay != null && ++toolbarTicks >= 3) {
                        toolbarTicks = 0;
                        toolbarRelay.Tick();
                    }
                } catch { context.ExitThread(); }
            };
            timer.Start();
            Console.WriteLine("find-priority-ready"); Console.Out.Flush();
            if (toolbarRelay != null) toolbarRelay.EmitInitial();
            Application.Run(context);
        }
    }

    static int RunFindOnly(bool relayToolbar)
    {
        try {
            using (var owner = Process.GetProcessById(capturePid)) {
                if (!owner.ProcessName.Equals("Capture", StringComparison.OrdinalIgnoreCase) || owner.HasExited) return 2;
                logPath = Path.Combine(Path.GetTempPath(), "OrCADWheelZoom.log");
                using (var shortcut = new FindShortcut())
                using (var toolbar = relayToolbar ? new ToolbarWatchRelay(
                    delegate(out RECT r) { return TryPopupArea(true, out r); },
                    delegate(Action onChange) { return new WinEventSubscription((uint)capturePid, onChange); },
                    delegate(string line) { Console.WriteLine(line); Console.Out.Flush(); }) : null) {
                    if (!shortcut.Start()) { Console.WriteLine("find-unavailable"); Console.Out.Flush(); Log("Find priority unavailable", "WARN find-unavailable"); return 1; }
                    WatchFind(owner, shortcut.Take, toolbar);
                }
            }
            return 0;
        } catch (Exception) { return 1; }
    }

    // One pick session, independent of wheel navigation. No hotkey reservation,
    // hook, keyboard injection or persistent state. Ignore the "since last call"
    // bit, which can refer to a keystroke outside the drawing.
    internal static bool PickEscapePressed(int owner, uint foreground, short state)
    {
        return owner > 0 && foreground == owner && state < 0;
    }

    static bool PickEscapeDown()
    {
        IntPtr window = GetForegroundWindow();
        uint pid;
        if (window == IntPtr.Zero || GetWindowThreadProcessId(window, out pid) == 0 ||
            pid != capturePid) return false;
        return PickEscapePressed(capturePid, pid, GetAsyncKeyState(0x1B)) &&
            window == GetForegroundWindow();
    }

    // Tcl opens the program with a duplex pipe. A closed pipe or any input
    // ends the session. Peeking avoids leaving a worker blocked in ReadLine.
    internal static void WatchPick(Process owner, Func<bool> escapeDown)
    {
        IntPtr input = GetStdHandle(-10); // STD_INPUT_HANDLE
        // Windows Tcl waits for input-idle when launching a GUI-subsystem exe.
        // Signal that state once without creating a window or reading messages.
        MsgWaitForMultipleObjects(0, IntPtr.Zero, false, 1, 0);
        bool ready = false;
        do {
            uint bytes;
            if (!PeekNamedPipe(input, IntPtr.Zero, 0, IntPtr.Zero, out bytes, IntPtr.Zero) ||
                bytes != 0) return;
            if (!ready) {
                Console.WriteLine("ready " + GetDoubleClickTime().ToString(System.Globalization.CultureInfo.InvariantCulture));
                Console.Out.Flush();
                ready = true;
            }
            if (escapeDown()) {
                Console.WriteLine("escape");
                Console.Out.Flush();
                return;
            }
        } while (!owner.WaitForExit(15));
    }

    static int RunPickEscape()
    {
        try {
            if (capturePid <= 0) return 2;
            using (var owner = Process.GetProcessById(capturePid)) {
                if (!owner.ProcessName.Equals("Capture", StringComparison.OrdinalIgnoreCase) ||
                    owner.HasExited) return 2;
                WatchPick(owner, PickEscapeDown);
            }
            return 0;
        } catch (Exception) { return 1; }
    }

    [STAThread] static int Main(string[] args)
    {
        if (args.Length == 1 && (args[0] == "--logs-clean" || args[0] == "--logs-clear"))
            return QuickDiagnostics.Clean(args[0] == "--logs-clear");
        if (args.Length > 0 && args[0] == "--bom-read") return QuickBomReader.Run(args);
        if (args.Length > 0 && (args[0] == "--quick-upgrade" || args[0] == "--quick-worker"))
            return QuickUpgrade.Run(args);
        if (args.Length > 0 && (args[0] == "--quick-check" || args[0] == "--quick-download"))
            return QuickUpdate.Run(args);
        if (args.Length < 2 || !Int32.TryParse(args[1], out capturePid)) return 2;
        if (args[0] == "--pick-escape" && args.Length == 2) return RunPickEscape();
        if (args[0] == "--find-only" && (args.Length == 2 || (args.Length == 3 && args[2] == "--toolbar")))
            return RunFindOnly(args.Length == 3);
        if (args[0] == "--navigator-area" && args.Length == 2) return PopupArea(false);
        if (args[0] == "--toolbar-area" && args.Length == 2) return PopupArea(true);
        if (args[0] == "--watch-toolbar" && args.Length == 2) return RunWatchToolbar();
        if (args[0] == "--own-navigator" && args.Length == 3) return OwnPopup(args[2], PopupKind.Navigator);
        if (args[0] == "--own-toolbar" && args.Length == 3) return OwnPopup(args[2], PopupKind.Toolbar);
        if (args[0] == "--own-finder" && args.Length == 3) return OwnPopup(args[2], PopupKind.Finder);
        if (args[0] == "--own-net-review" && args.Length == 3) return OwnPopup(args[2], PopupKind.NetReview);
        if (args[0] == "--signals-context" && args.Length == 3) return RunSignalsContext(Path.GetFullPath(args[2]));
        if (args[0] == "--signals-server" && args.Length == 3) return RunSignalsServer(Path.GetFullPath(args[2]));
        string name = "Local\\OrCADQuickToolsWheel_" + capturePid;
        if (args[0] == "--stop")
        {
            try {
                using (var e = EventWaitHandle.OpenExisting(name)) { e.Set(); }
                using (var m = Mutex.OpenExisting(name + "_single")) {
                    bool owned = false;
                    try { owned = m.WaitOne(2000); } catch (AbandonedMutexException) { owned = true; }
                    if (owned) m.ReleaseMutex(); else return 1;
                }
            } catch (WaitHandleCannotBeOpenedException) {} catch { return 1; }
            return 0;
        }
        bool relayFind, relayToolbar;
        if (args[0] != "--run" || args.Length < 3 || !ParseRunFlags(args, 3, out relayFind, out relayToolbar)) return 2;
        bool hasPipe = relayFind || relayToolbar;
        statePath = Path.GetFullPath(args[2]);
        logPath = Path.Combine(Path.GetTempPath(), "OrCADWheelZoom.log");
        bool created;
        using (var mutex = new Mutex(true, name + "_single", out created))
        using (var find = new FindShortcut())
        using (var toolbarRelay = relayToolbar ? new ToolbarWatchRelay(
            delegate(out RECT r) { return TryPopupArea(true, out r); },
            delegate(Action onChange) { return new WinEventSubscription((uint)capturePid, onChange); },
            delegate(string line) { Console.WriteLine(line); Console.Out.Flush(); }) : null)
        {
            if (!created) return 0;
            try
            {
                capture = Process.GetProcessById(capturePid);
                if (!capture.ProcessName.Equals("Capture", StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("Target process is not Capture.");
                string dpiMode = ConfigureDpi();
                stop = new EventWaitHandle(false, EventResetMode.ManualReset, name);
                // The controller may have disabled navigation before this
                // process acquired the mutex or created its stop event.
                if (!File.Exists(statePath) || ReadControllerState() == "0") return 0;
                FlushReasons(); // Sample the initial mode before installing the input hook.
                System.Runtime.CompilerServices.RuntimeHelpers.PrepareDelegate(callback);
                hook = SetWindowsHookEx(WH_MOUSE_LL, callback, GetModuleHandle(null), 0);
                if (hook == IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
                Log("Started " + Version + "; dpi=" + dpiMode + "; bitness=" + (IntPtr.Size * 8) + ". No keyboard injection.");
                Status("running");
                // Tcl can close its channels before the Capture process exits.
                // Never wait for that process while it is waiting on our pipe.
                IntPtr findPipe = hasPipe ? GetStdHandle(-10) : IntPtr.Zero;
                var timer = new System.Windows.Forms.Timer(); timer.Interval = 100;
                timer.Tick += delegate {
                    if (hasPipe && !FindPipeOpen(findPipe)) {
                        Log("Exit reason=controller-pipe-closed"); Application.ExitThread(); return;
                    }
                    if (capture.HasExited || stop.WaitOne(0)) {
                        Log("Exit reason=" + (capture.HasExited ? "capture-exited" : "stop-requested"));
                        Application.ExitThread(); return;
                    }
                    if (++timerTicks % 5 == 0) {
                        try { CheckInputHook(); } catch (Exception ex) {
                            Log("ERROR input hook recovery: " + ex.Message, "ERROR input-hook-recovery"); Status("error: " + ex.Message); Application.ExitThread(); return;
                        }
                        Status("running callbacks=" + mouseCallbacks + " rawWheels=" + rawWheels + " rightDowns=" + rawRightDowns
                            + " received=" + receivedWheels + " remapped=" + wheelCount + " pans=" + panCount + " rearmed=" + hookRearms);
                        FlushReasons();
                    }
                    try {
                        bool fresh = (DateTime.UtcNow - File.GetLastWriteTimeUtc(statePath)).TotalSeconds < 2;
                        string state = ReadControllerState();
                        if (fresh && state == "0") {
                            Application.ExitThread(); return;
                        }
                        int previous = stateMode;
                        stateMode = RetainedStateMode(state, fresh, previous);
                        if (state.Length != 0 && fresh) lastControllerRead = DateTime.UtcNow;
                        if (previous != stateMode) Log("Controller mode " + previous + " -> " + stateMode + "; fresh=" + fresh);
                        active = fresh && (state == "1" || state == "hover 1");
                    } catch (Exception ex) {
                        // A short sharing/read failure is retried next tick. A
                        // stale/missing controller still disables routing safely.
                        if ((DateTime.UtcNow - lastControllerRead).TotalSeconds >= 2) {
                            if (stateMode != 0) Log("Controller unavailable; navigation paused: " + ex.Message, "WARN controller-unavailable");
                            active = false; stateMode = 0;
                        }
                    }
                };
                if (relayFind) {
                    bool ready = find.Start();
                    Console.WriteLine(ready ? "find-priority-ready" : "find-unavailable");
                    Console.Out.Flush();
                    Log(ready ? "Find priority ready" : "Find priority unavailable", ready ? null : "WARN find-unavailable");
                }
                if (toolbarRelay != null) toolbarRelay.EmitInitial();
                int toolbarTicks = 0;
                var panTimer = new System.Windows.Forms.Timer(); panTimer.Interval = 16;
                panTimer.Tick += delegate {
                    if (relayFind && find.Take()) {
                        try { SendFind(); }
                        catch (Exception ex) { find.Dispose(); Log("Find relay stopped: " + ex.Message, "ERROR find-relay-stopped"); }
                    }
                    if (toolbarRelay != null && ++toolbarTicks >= 3) {
                        toolbarTicks = 0;
                        try { toolbarRelay.Tick(); }
                        catch (Exception ex) { Log("toolbar watch: " + ex.Message, "WARN toolbar-watch-tick"); }
                    }
                    try {
                        FlushRightClick();
                        if (pan.Mode == 1 || pan.Mode == 2) {
                            if (stateMode == 0 || GetForegroundWindow() != panForeground)
                                CancelPan("scope-changed");
                            else if (panViewport != null && panViewport.Failed)
                                CancelPan("worker-stopped");
                        }
                        QueuePanWork();
                    } catch (Exception ex) { Record("pan-timer-error", ex.Message); CancelPan("timer: " + ex.Message); }
                };
                timer.Start(); panTimer.Start(); Application.Run(); panTimer.Dispose(); timer.Dispose();
                FlushReasons();
                Log("Stopped. callbacks=" + mouseCallbacks + "; rawWheels=" + rawWheels + "; rightDowns=" + rawRightDowns
                    + "; received=" + receivedWheels + "; remapped=" + wheelCount + "; pans=" + panCount + "; rearmed=" + hookRearms);
                Status("stopped");
                return 0;
            }
            catch (Exception ex) { Log("ERROR: " + ex.Message, "ERROR navigation-helper"); Status("error: " + ex.Message); return 1; }
            finally { EndGrab("shutdown"); pan.Release(); if (hook != IntPtr.Zero) UnhookWindowsHookEx(hook); if (stop != null) stop.Dispose(); if (capture != null) capture.Dispose(); }
        }
    }
}
