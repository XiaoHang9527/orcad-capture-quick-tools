// Self-contained upgrade coordinator. No part of the downloaded archive is
// executed. Only an exact copy of this installed helper can host the dialog.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Failure = QuickUpdate.Failure;
using Release = QuickUpdate.Release;

internal static class QuickUpgrade
{
    const string Exe = "OrCADWheelZoom.exe", Tcl = "OrCADQuickTools.tcl", Profile = "OrCADQuickTools.profile.json";
    const string MutexName = @"Local\OrCADQuickTools.Upgrade.1";
    static readonly string Self = typeof(QuickUpgrade).Assembly.Location;
    static readonly string Root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OrCADQuickTools");
    static readonly string Downloads = Path.Combine(Root, "downloads");
    static readonly string Workers = Path.Combine(Root, "upgrade");
    static bool Same(string a, string b) { return String.Equals(a, b, StringComparison.OrdinalIgnoreCase); }
    static void Require(bool ok, string code) { if (!ok) throw new Failure(code); }

    // latest.txt stays readable by older clients. Sign a single canonical
    // line so that neither git autocrlf nor the selected mirror affects it.
    internal static bool Authentic(Release release, string signature)
    {
        if (signature == null || !Regex.IsMatch(signature, @"\A[A-Za-z0-9+/]{512}\z")) return false;
        var input = Encoding.ASCII.GetBytes("OQT1 " + release.Version + " " + release.Date + " " + release.Hash + "\n");
        var csp = new CspParameters(24) { Flags = CspProviderFlags.CreateEphemeralKey };
        using (var verifier = new RSACryptoServiceProvider(csp)) {
            verifier.FromXmlString(QuickBaselines.PublicKey);
            return verifier.VerifyData(input, CryptoConfig.MapNameToOID("SHA256"), Convert.FromBase64String(signature));
        }
    }

    internal static string Prepare(Release release, Func<string, int, byte[]> fetch, string downloads)
    {
        string signature = null;
        foreach (string source in new[] {release.Source, release.Source == "github" ? "gitee" : "github"}) {
            try {
                var bytes = fetch(QuickUpdate.Root(source) + "latest.sig?v=" + release.Version, 1024);
                if (bytes == null || bytes.Length > 1024) continue;
                var candidate = Encoding.ASCII.GetString(bytes).TrimEnd('\r', '\n');
                if (Authentic(release, candidate)) { signature = candidate; break; }
            } catch (Failure) { }
              catch (IOException) { }
              catch (WebException) { }
              catch (InvalidDataException) { }
        }
        Require(signature != null, "SIGNATURE");
        QuickUpdate.Save(release, fetch, downloads);
        return signature;
    }

    internal static byte[][] Load(Release release, string signature, string downloads)
    {
        Require(Authentic(release, signature), "SIGNATURE");
        byte[] bytes;
        using (var stream = File.OpenRead(QuickUpdate.ZipPath(release, downloads))) {
            Require(stream.Length <= QuickUpdate.MaxZip, "PACKAGE");
            bytes = QuickUpdate.Read(stream, QuickUpdate.MaxZip, null);
        }
        Require(QuickUpdate.Digest(bytes) == release.Hash, "HASH");
        QuickUpdate.Validate(bytes, release);
        // Use the very same bytes for the install. Never unpack relative paths
        // or reopen the archive after the user has confirmed.
        using (var zip = new ZipArchive(new MemoryStream(bytes, false), ZipArchiveMode.Read))
            return new[] {QuickUpdate.Entry(zip, Tcl), QuickUpdate.Entry(zip, Exe)};
    }

    internal static string CurrentVersion(string directory)
    {
        using (var file = File.OpenRead(Path.Combine(directory, Tcl))) {
            byte[] header = new byte[16384];
            int n = file.Read(header, 0, header.Length);
            var m = Regex.Match(Encoding.ASCII.GetString(header, 0, n),
                @"(?m)^namespace eval ::QuickToolsHelp \{ variable ToolsVersion ([0-9]+\.[0-9]+\.[0-9]+) \}\r?$");
            Require(m.Success, "TARGET");
            return QuickUpdate.ParseVersion(m.Groups[1].Value).ToString();
        }
    }

    internal sealed class Target
    {
        internal readonly string Host, DirectoryName, Series;
        internal string Label, Problem, Stamp;
        internal Target(string host)
        {
            Host = Path.GetFullPath(host);
            var tools = Directory.GetParent(Host).Parent;
            Require(tools != null && Same(tools.Name, "tools"), "TARGET");
            string product = FileVersionInfo.GetVersionInfo(Host).ProductVersion ?? "";
            if (Regex.IsMatch(product, @"^16\.6\b")) Series = "16.6";
            else if (Regex.IsMatch(product, @"^17\.4\b")) Series = "17.4";
            else throw new Failure("TARGET");
            Require(Same(Host, CapturePath(tools.FullName, Series)), "TARGET");
            DirectoryName = Path.Combine(tools.FullName, @"capture\tclscripts\capAutoLoad");
        }

        internal void Inspect(string version, bool current, byte[] nextTcl)
        {
            Label = "Capture " + Series + (current ? "  （当前）" : "");
            try {
                QuickInstall.Check(DirectoryName, version, nextTcl);
                Stamp = Snapshot(DirectoryName);
                Label += "  ·  v" + CurrentVersion(DirectoryName);
            } catch (InvalidDataException ex) { Problem = ex.Message; }
              catch (Exception) { Problem = "无法读取当前安装文件，请检查权限。"; }
        }
    }

    internal static string Snapshot(string directory)
    {
        var stamp = new StringBuilder();
        foreach (string file in new[] { Tcl, Exe, Profile }) {
            var path = Path.Combine(directory, file);
            if (file == Profile && !File.Exists(path)) { stamp.Append("-"); continue; }
            using (var stream = File.OpenRead(path)) {
                Require(stream.Length <= QuickUpdate.MaxEntry, "TARGET");
                stamp.Append(QuickUpdate.Digest(QuickUpdate.Read(stream, QuickUpdate.MaxEntry, null)));
            }
        }
        return stamp.ToString();
    }

    static string CapturePath(string tools, string series)
    {
        return Path.Combine(tools, series == "16.6" ? @"capture\Capture.exe" : @"bin\Capture.exe");
    }
    internal static Target[] Discover(Target active)
    {
        string other = active.Series == "16.6" ? "17.4" : "16.6";
        var home = Directory.GetParent(active.Host).Parent.Parent;
        var parents = new List<string>();
        if (home.Parent != null) parents.Add(home.Parent.FullName);
        parents.Add(Path.Combine(Path.GetPathRoot(Environment.SystemDirectory), "Cadence"));
        foreach (string parent in parents)
            foreach (string prefix in new[] {"Cadence_SPB_", "SPB_"}) {
                string host = CapturePath(Path.Combine(parent, prefix + other, "tools"), other);
                if (!File.Exists(host)) continue;
                try {
                    var candidate = new Target(host);
                    if (candidate.Series == other && File.Exists(Path.Combine(candidate.DirectoryName, Tcl)) &&
                        File.Exists(Path.Combine(candidate.DirectoryName, Exe))) return new[] { active, candidate };
                } catch (Exception) { /* Unrecognised sibling: never offer it. */ }
            }
        return new[] { active };
    }

    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(int access, bool inherit, int pid);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool QueryFullProcessImageName(IntPtr process, uint flags, StringBuilder path, ref int size);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [StructLayout(LayoutKind.Sequential)]
    struct StartupInfo
    {
        internal int Size;
        internal IntPtr Reserved, Desktop, Title;
        internal int X, Y, Width, Height, Columns, Rows, Fill, Flags;
        internal short Show, ReservedSize;
        internal IntPtr ReservedData, Input, Output, Error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct ChildInfo
    {
        internal IntPtr Process, Thread;
        internal uint ProcessId, ThreadId;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcess(string application, StringBuilder command, IntPtr processSecurity, IntPtr threadSecurity,
        bool inheritHandles, uint flags, IntPtr environment, string cwd, ref StartupInfo startup, out ChildInfo child);
    [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr handle, out uint code);
    static readonly string[] WorkerErrors = { "START", "BUSY", "TARGET", "SIGNATURE", "HASH", "PACKAGE", "IO" };
    internal static string ReadyName(string folder)
    {
        return @"Local\OrCADQuickTools.Ready." + Path.GetFileName(folder);
    }
    [DllImport("user32.dll")] static extern uint MsgWaitForMultipleObjects(uint count, IntPtr handles, bool waitAll, uint ms, uint mask);
    static string Image(int pid)
    {
        IntPtr handle = OpenProcess(0x1000, false, pid); // QUERY_LIMITED_INFORMATION, including 32/64-bit cross-checks
        Require(handle != IntPtr.Zero, "TARGET");
        try {
            int length = 32768;
            var name = new StringBuilder(length);
            Require(QueryFullProcessImageName(handle, 0, name, ref length), "TARGET");
            return name.ToString();
        } finally { CloseHandle(handle); }
    }
    internal static string[] Blocking(Target[] targets, int[] selected)
    {
        var names = new List<string>();
        try {
            foreach (string name in new[] { "Capture", "OrCADWheelZoom" }) {
                Process[] list = Process.GetProcessesByName(name);
                try {
                    foreach (Process process in list) {
                        string image;
                        try { image = Image(process.Id); }
                        catch {
                            if (process.HasExited) continue;
                            string unknown = "未确认退出的 Capture / 辅助进程";
                            if (!names.Contains(unknown)) names.Add(unknown);
                            continue;
                        }
                        foreach (int index in selected) {
                            Target t = targets[index];
                            string label = null;
                            if (Same(image, t.Host)) label = "Capture " + t.Series;
                            else if (Same(image, Path.Combine(t.DirectoryName, Exe))) label = "OrCADWheelZoom.exe (Capture " + t.Series + ")";
                            if (label != null && !names.Contains(label)) names.Add(label);
                        }
                    }
                } finally { foreach (var process in list) process.Dispose(); }
            }
        } catch {
            if (names.Count == 0) names.Add("未确认退出的 Capture / 辅助进程");
        }
        return names.ToArray();
    }
    internal static bool Closed(Target[] targets, int[] selected)
    {
        return Blocking(targets, selected).Length == 0;
    }

    // The installed process reports QUEUED only after the new window is shown.
    static void Worker(Target active, int pid, string current, Release release, string signature)
    {
        bool fresh;
        using (var shown = EventWaitHandle.OpenExisting(ReadyName(Path.GetDirectoryName(Self))))
        using (var guard = new Mutex(true, MutexName, out fresh)) {
            Require(fresh, "BUSY");
            var payload = Load(release, signature, Downloads);
            Target[] targets = Discover(active);
            for (int i = 0; i < targets.Length; i++) targets[i].Inspect(release.Version.ToString(), i == 0, payload[0]);
            Rectangle area;
            using (var capture = Process.GetProcessById(pid)) {
                IntPtr hwnd = capture.MainWindowHandle;
                area = (hwnd == IntPtr.Zero ? Screen.FromPoint(Cursor.Position) : Screen.FromHandle(hwnd)).WorkingArea;
            }
            Func<int[], bool> closed = delegate(int[] choices) { return Closed(targets, choices); };
            Func<int[], string[]> describeRunning = delegate(int[] choices) { return Blocking(targets, choices); };
            Func<int[], string> install = delegate(int[] choices) {
                foreach (int index in choices) {
                    Target t = targets[index];
                    if (!String.IsNullOrEmpty(t.Problem) || Snapshot(t.DirectoryName) != t.Stamp)
                        throw new InvalidDataException("安装文件或个性化方案已变动，请重新检查更新。");
                }
                return QuickInstall.Install(Array.ConvertAll(choices, i => targets[i].DirectoryName),
                    payload[0], payload[1], release.Version.ToString(), Path.Combine(Root, "backups"),
                    delegate { return closed(choices); });
            };
            Func<int[], Action<int, string>, string> installWithProgress = delegate(int[] choices, Action<int, string> report) {
                foreach (int index in choices) {
                    Target t = targets[index];
                    if (!String.IsNullOrEmpty(t.Problem) || Snapshot(t.DirectoryName) != t.Stamp)
                        throw new InvalidDataException("安装文件或个性化方案已变动，请重新检查更新。");
                }
                return QuickInstall.Install(Array.ConvertAll(choices, i => targets[i].DirectoryName),
                    payload[0], payload[1], release.Version.ToString(), Path.Combine(Root, "backups"),
                    delegate { return closed(choices); }, report);
            };
            Action restart = delegate {
                var start = new ProcessStartInfo(active.Host) {
                    WorkingDirectory = Path.GetDirectoryName(active.Host), UseShellExecute = false
                };
                using (var started = Process.Start(start)) {
                    if (started == null) throw new InvalidOperationException();
                }
            };
            UpgradeDialog.Run(current, release.Version.ToString(), release.Date, Array.ConvertAll(targets, t => t.Label),
                Array.ConvertAll(targets, t => t.Problem), area, closed, install, restart, delegate {
                    shown.Set();
                }, describeRunning, installWithProgress);
        }
    }

    static void LocalFolder(string path)
    {
        Require(Regex.IsMatch(path, @"\A[a-zA-Z]:\\") && Path.IsPathRooted(path), "IO");
        for (DirectoryInfo dir = new DirectoryInfo(path); dir != null; dir = dir.Parent)
            if (dir.Exists) Require((dir.Attributes & FileAttributes.ReparsePoint) == 0, "IO");
        Directory.CreateDirectory(path);
    }

    static void CleanWorkers()
    {
        // Never recurse or touch the downloads, backup or preference folders.
        foreach (string dir in Directory.GetDirectories(Workers)) {
            if (!Regex.IsMatch(Path.GetFileName(dir), @"\A[a-f0-9]{32}\z")) continue;
            try {
                if ((File.GetAttributes(dir) & FileAttributes.ReparsePoint) != 0) continue;
                string file = Path.Combine(dir, Exe);
                if (File.Exists(file) && (File.GetAttributes(file) & FileAttributes.ReparsePoint) == 0 &&
                    File.GetCreationTimeUtc(file) < DateTime.UtcNow.AddMinutes(-5)) File.Delete(file);
                Directory.Delete(dir, false);
            } catch (IOException) { }
              catch (UnauthorizedAccessException) { }
        }
    }

    static void Launch(string current, Release release, int pid, string signature)
    {
        LocalFolder(Workers);
        CleanWorkers();
        string folder = Path.Combine(Workers, Guid.NewGuid().ToString("N"));
        LocalFolder(folder);
        string worker = Path.Combine(folder, Exe);
        File.Copy(Self, worker, false);
        using (var image = File.Open(worker, FileMode.Open, FileAccess.Read, FileShare.Read)) {
            Require(QuickUpdate.Digest(QuickUpdate.Read(image, QuickUpdate.MaxEntry, null)) ==
                QuickUpdate.Digest(File.ReadAllBytes(Self)), "START");
            string args = "--quick-worker " + current + " " + release.Fields + " " + pid + " " + signature;
            StartIsolated(worker, args);
        }
    }

    internal static void StartIsolated(string worker, string args)
    {
        var folder = Path.GetDirectoryName(worker);
        // A Framework child with redirected standard streams can retain
        // *other* inherited copies of Capture's pipe. Explicitly inherit
        // zero handles and use a one-time local event for the handshake.
        bool fresh;
        using (var shown = new EventWaitHandle(false, EventResetMode.ManualReset, ReadyName(folder), out fresh)) {
            Require(fresh, "START");
            var startup = new StartupInfo { Size = Marshal.SizeOf(typeof(StartupInfo)) };
            var command = new StringBuilder("\"" + worker + "\" " + args);
            ChildInfo child;
            Require(CreateProcess(worker, command, IntPtr.Zero, IntPtr.Zero, false, 0x08000000, IntPtr.Zero, folder,
                ref startup, out child), "START");
            CloseHandle(child.Thread);
            try {
                var elapsed = Stopwatch.StartNew();
                while (!shown.WaitOne(60)) {
                    uint code;
                    Require(GetExitCodeProcess(child.Process, out code), "START");
                    if (code != 259) {
                        if (shown.WaitOne(0)) return;
                        throw new Failure(code >= 10 && code < 10 + WorkerErrors.Length ? WorkerErrors[code-10] : "START");
                    }
                    Require(elapsed.ElapsedMilliseconds < 12000, "START");
                }
            } finally { CloseHandle(child.Process); }
        }
    }

    static string RunRequest(string[] args)
    {
        bool worker = args[0] == "--quick-worker";
        Require(args.Length == (worker ? 8 : 7), "ARGS");
        var current = QuickUpdate.ParseVersion(args[1]);
        var release = new Release(args[2], args[3], args[4], args[5]);
        Require(release.Version > current, "NOTNEWER");
        int pid;
        Require(Int32.TryParse(args[6], out pid) && pid > 0, "ARGS");
        Require(typeof(QuickUpgrade).Assembly.GetName().Version.ToString(3) == args[1], "TARGET");
        var active = new Target(Image(pid));
        string helper = Path.Combine(active.DirectoryName, Exe);
        Require(CurrentVersion(active.DirectoryName) == args[1], "TARGET");
        if (worker) {
            DirectoryInfo parent = Directory.GetParent(Self);
            Require(parent.Parent != null && Same(parent.Parent.FullName, Workers) &&
                Regex.IsMatch(parent.Name, @"\A[a-f0-9]{32}\z") && Same(Path.GetFileName(Self), Exe) &&
                QuickUpdate.Digest(File.ReadAllBytes(Self)) == QuickUpdate.Digest(File.ReadAllBytes(helper)), "TARGET");
            Worker(active, pid, args[1], release, args[7]);
            return null;
        }
        Require(Same(Self, helper), "TARGET");
        Mutex existing;
        if (Mutex.TryOpenExisting(MutexName, out existing)) { existing.Dispose(); throw new Failure("BUSY"); }
        LocalFolder(Downloads);
        ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;
        string signature = Prepare(release, QuickUpdate.Fetch, Downloads);
        Launch(args[1], release, pid, signature);
        return "QUEUED " + release.Fields;
    }

    internal static int Run(string[] args)
    {
        MsgWaitForMultipleObjects(0, IntPtr.Zero, false, 1, 0);
        string reply;
        try { reply = RunRequest(args); }
        catch (Failure ex) { reply = "ERROR " + ex.Message; }
        catch (CryptographicException) { reply = "ERROR SIGNATURE"; }
        catch (UnauthorizedAccessException) { reply = "ERROR IO"; }
        catch (IOException) { reply = "ERROR IO"; }
        catch (Exception) { reply = "ERROR START"; }
        if (reply != null && args[0] == "--quick-worker")
            return 10 + Math.Max(0, Array.IndexOf(WorkerErrors, reply.Substring(6)));
        if (reply != null) Console.WriteLine(reply);
        return 0;
    }
}
