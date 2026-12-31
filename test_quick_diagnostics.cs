using System;
using System.IO;
using System.Diagnostics;
using System.Text;
using System.Globalization;

internal static class DiagnosticTests
{
    static int count;
    static string dir;
    static void Check(bool ok, string message)
    {
        if (!ok) throw new Exception(message);
        count++;
    }
    static string FileAt(string name, int bytes, int days)
    {
        string path = Path.Combine(dir, name);
        File.WriteAllBytes(path, new byte[bytes]);
        File.SetLastWriteTimeUtc(path, DateTime.UtcNow.AddDays(-days));
        return path;
    }
    static int Main()
    {
        string parent = Path.GetFullPath(Path.GetTempPath());
        dir = Path.Combine(parent, "OQT log test " + Guid.NewGuid().ToString("N"));
        if (Directory.Exists(dir)) throw new Exception("Unexpected test collision");
        Directory.CreateDirectory(dir);
        foreach (var key in new [] {"TEMP","TMP","LOCALAPPDATA"}) Environment.SetEnvironmentVariable(key, dir);
        Check(Path.GetFullPath(Path.GetTempPath()).TrimEnd('\\') == dir, "not isolated");
        string settings = Path.Combine(dir, "OrCADQuickTools");
        Directory.CreateDirectory(settings);
        string pref = Path.Combine(settings, "debug-logging.enabled");
        string target = Path.Combine(dir, "OrCADWheelZoom.log");
        string secret = "NET_PRIVATE_934";
        QuickDiagnostics.Write(target, secret, null);
        Check(!File.Exists(target) && !QuickDiagnostics.DebugEnabled, "normal events must stay silent");
        QuickDiagnostics.Write(target, secret, "ERROR no-window");
        Check(!File.ReadAllText(target).Contains(secret) && File.ReadAllText(target).Contains("ERROR no-window"), "unsafe default");
        File.WriteAllText(pref, "1");
        QuickDiagnostics.Write(target, secret, null);
        Check(File.ReadAllText(target).Contains(secret), "debug did not record");
        File.WriteAllText(pref, "0");
        QuickDiagnostics.Write(target, "AFTER_OFF", "WARN disabled");
        Check(!File.ReadAllText(target).Contains("AFTER_OFF") && File.ReadAllText(target).Contains("WARN disabled"), "stale preference");
        File.WriteAllText(pref, "true");
        QuickDiagnostics.Write(target, "INVALID_PREF", null);
        Check(!File.ReadAllText(target).Contains("INVALID_PREF"), "malformed preference enabled debug");
        File.WriteAllText(pref, "1");
        FileAt("OrCADWheelZoom.log", 524287, 0);
        QuickDiagnostics.Write(target, new String('\u7f51', 600000), null);
        Check(new FileInfo(target).Length < 524288 && File.ReadAllText(target).Contains("\u7f51"), "whole-record rollover");
        string old = "# OQT 1000000000\nOLDER-DETAIL";
        File.WriteAllText(target, old);
        QuickDiagnostics.Write(target, "NEW", null);
        Check(!File.ReadAllText(target).Contains("OLDER-DETAIL") && File.ReadAllText(target).Contains("NEW"), "old header survived append");
        var foreign = FileAt("OrCADWheelZoom-99999-user.log", 10, 21);
        var child = FileAt("OrCADQuickTools\\OrCADQuickWindows.log", 10, 15);
        QuickDiagnostics.Write(foreign, "test", null);
        QuickDiagnostics.Write(child, "test", null);
        Check(new FileInfo(foreign).Length == 10 && new FileInfo(child).Length == 10, "wrote outside list");
        var staleLog = FileAt("OrCADSignalsNavigation-native.log", 30, 8);
        var expired = FileAt("OrCADSignalsNavigation.log", 1, 0);
        File.WriteAllText(expired, old);
        var oversized = FileAt("OrCADQuickTools-Toolbar.log", 524289, 0);
        var activePid = Process.GetCurrentProcess().Id;
        var live = FileAt("OrCADWheelZoom-" + activePid + "--23.state", 9, 35);
        var status = FileAt(Path.GetFileName(live) + ".status", 7, 35);
        var liveLog = FileAt("OrCADWheelZoom-" + activePid + "-controller.log", 7, 35);
        var stale = FileAt("OrCADWheelZoom-2147483647-12.state", 9, 0);
        var staleStatus = FileAt(Path.GetFileName(stale) + ".status", 7, 0);
        var other = FileAt("OrCADWheelZoom-2147483647-12.state.bak", 2, 35);
        var unrelated = FileAt("OrCADQuickTools-Toolbar-1.log.bak", 22, 31);
        var a = FileAt("OrCADWheelZoom-2147483646.log", 524288, 1);
        var b = FileAt("OrCADQuickTools-Toolbar-2147483645.log", 524288, 2);
        var c = FileAt("OrCADNetReview.log", 200, 3);
        var locked = FileAt("OrCADPartFinder.log", 300, 12);
        using (File.Open(locked, FileMode.Open, FileAccess.Read, FileShare.None)) {
            var result = QuickDiagnostics.Sweep(false);
            Check(result.Logs == 4 && result.States == 2 && result.Skipped == 2, "automatic counts");
            Check(!File.Exists(expired) && !File.Exists(staleLog) && !File.Exists(oversized), "expiry, age and size");
            Check(File.Exists(a) && File.Exists(b) && !File.Exists(c), "oldest legacy files should go first");
            Check(File.Exists(live) && File.Exists(status) && File.Exists(liveLog), "active Capture files");
            Check(!File.Exists(stale) && !File.Exists(staleStatus), "dead controller files");
            Check(File.Exists(target) && File.Exists(locked), "active and locked files");
            var manualState = FileAt(Path.GetFileName(stale), 9, 2);
            var cleared = QuickDiagnostics.Sweep(true);
            Check(cleared.Logs == 3 && cleared.States == 0 && cleared.Skipped == 2, "manual counts");
            Check(!File.Exists(target) && File.Exists(live) && File.Exists(liveLog) && File.Exists(manualState), "manual scope");
            Check(File.Exists(child) && File.Exists(other) && File.Exists(unrelated) && File.Exists(foreign)
                && File.ReadAllText(pref) == "1", "unrelated files and preference");
        }
        Check(QuickDiagnostics.Sweep(true).Logs == 1 && QuickDiagnostics.Sweep(true).Logs == 0, "retry or empty cleanup");
        Console.WriteLine("PASS: {0} diagnostic retention and privacy checks ({1} bit)", count, IntPtr.Size * 8);
        // Only files created by this test remain in this fresh, flat sandbox.
        File.Delete(pref); File.Delete(child); Directory.Delete(settings);
        foreach (var f in new [] { live, status, liveLog, other, unrelated, foreign, stale }) File.Delete(f);
        Directory.Delete(dir);
        return 0;
    }
}
