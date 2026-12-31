using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

// Local diagnostics only. The worker accepts no path, glob, or retention
// argument. Never traverse a directory or delete files by prefix alone.
internal static class QuickDiagnostics
{
    internal const int Limit = 512 * 1024;
    const int Total = 5 * 1024 * 1024;
    const int Lifetime = 7 * 86400;
    static readonly DateTime Epoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);
    static readonly HashSet<string> Current = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "OrCADWheelZoom.log", "OrCADSignalsNavigation-native.log", "OrCADQuickWindows.log",
        "OrCADWheelZoom-controller.log", "OrCADQuickTools-Toolbar.log", "OrCADOffPageToggle.log",
        "OrCADSignalsNavigation.log", "OrCADPinNetExport.log"
    };
    const RegexOptions Options = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
    static readonly Regex OldLog = new Regex(
        @"\AOrCAD(?:(?:WheelZoom-([1-9][0-9]{0,9})(?:-controller)?|QuickTools-Toolbar-([1-9][0-9]{0,9}))|QuickToolbar|NetNavigator|PartFinder|NetReview)\.log\z", Options);
    static readonly Regex State = new Regex(
        @"\AOrCADWheelZoom-([1-9][0-9]{0,9})--?[0-9]{1,20}\.state(?:\.status)?\z", Options);

    static long lastRead;
    static volatile bool debug;
    static bool ReadDebug()
    {
        try {
            string local = Environment.GetEnvironmentVariable("LOCALAPPDATA");
            if (String.IsNullOrEmpty(local) || !Path.IsPathRooted(local)) return false;
            var file = new FileInfo(Path.Combine(local, "OrCADQuickTools", "debug-logging.enabled"));
            return file.Exists && file.Length == 1 && (file.Attributes & FileAttributes.ReparsePoint) == 0
                && File.ReadAllText(file.FullName) == "1";
        } catch { return false; }
    }

    // Called from a timer, never by the mouse hook. Use a fresh check before
    // writing any detailed text even if the timer has not seen a switch yet.
    internal static bool DebugEnabled {
        get {
            long now = Stopwatch.GetTimestamp(), then = Interlocked.Read(ref lastRead);
            if (then == 0 || now - then >= Stopwatch.Frequency) {
                debug = ReadDebug();
                Interlocked.Exchange(ref lastRead, now);
            }
            return debug;
        }
    }

    // A file's modification date keeps moving on append. The UTC creation
    // stamp in its first line also expires continuously active debug logs.
    static bool Expired(Stream stream, long now, bool renewing)
    {
        var prefix = new byte[17];
        // Pre-0.43 files have no header. Keep them through normal startup
        // until expiry, but start a dated log before writing new content.
        if (stream.Read(prefix, 0, prefix.Length) < prefix.Length) return renewing;
        string line = Encoding.ASCII.GetString(prefix);
        long stamp;
        if (!line.StartsWith("# OQT ", StringComparison.Ordinal)
            || !Int64.TryParse(line.Substring(6).TrimEnd('\n', '\r'), NumberStyles.None, CultureInfo.InvariantCulture, out stamp))
            return renewing;
        return stamp <= now - Lifetime || stamp > now + 60;
    }

    internal static void Write(string path, string detail, string safeWarningOrError)
    {
        try {
            bool verbose = ReadDebug();
            if (!verbose && String.IsNullOrEmpty(safeWarningOrError)) return;
            string name = Path.GetFileName(path);
            if (!Current.Contains(name) || !String.Equals(Path.GetFullPath(path),
                Path.Combine(Path.GetTempPath(), name), StringComparison.OrdinalIgnoreCase)) return;
            var file = new FileInfo(path);
            if (file.Exists && (file.Attributes & FileAttributes.ReparsePoint) != 0) return;
            string message = verbose ? detail : safeWarningOrError;
            if (message.Length > 32768) message = message.Substring(0, 32768) + " ...";
            byte[] data = Encoding.UTF8.GetBytes(DateTime.Now.ToString("s", CultureInfo.InvariantCulture)
                + " " + message + "\r\n");
            var utc = DateTime.UtcNow;
            long now = (long)(utc - Epoch).TotalSeconds;
            using (var stream = new FileStream(path, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.Read)) {
                if (stream.Length + data.Length > Limit || file.LastWriteTimeUtc <= utc.AddSeconds(-Lifetime) || Expired(stream, now, true))
                    stream.SetLength(0);
                stream.Seek(0, SeekOrigin.End);
                if (stream.Length == 0) {
                    byte[] header = Encoding.ASCII.GetBytes("# OQT " + now.ToString(CultureInfo.InvariantCulture) + "\n");
                    stream.Write(header, 0, header.Length);
                }
                stream.Write(data, 0, data.Length);
            }
        } catch { } // Diagnostics must never interrupt an operation.
    }

    internal sealed class Result
    {
        internal int Logs, States, Skipped;
        internal void Remove(FileInfo file, bool state)
        {
            try {
                file.Refresh();
                if (!file.Exists) return;
                if ((file.Attributes & (FileAttributes.ReparsePoint | FileAttributes.ReadOnly)) != 0) {
                    Skipped++; return;
                }
                // Leave open files alone, including another running version's log.
                using (file.Open(FileMode.Open, FileAccess.Read, FileShare.None)) { }
                file.Delete();
                if (state) States++; else Logs++;
            } catch { Skipped++; }
        }
    }

    static bool InUse(string digits, Dictionary<int, bool> active)
    {
        if (digits.Length == 0) return false;
        int pid;
        if (!Int32.TryParse(digits, out pid)) return true;
        bool running;
        if (active.TryGetValue(pid, out running)) return running;
        try {
            using (Process.GetProcessById(pid)) { running = true; }
        } catch (ArgumentException) { running = false; }
        catch { running = true; }
        active[pid] = running;
        return running;
    }

    internal static Result Sweep(bool clear)
    {
        var result = new Result();
        var legacy = new List<FileInfo>();
        var active = new Dictionary<int, bool>();
        string dir = Path.GetTempPath();
        var utc = DateTime.UtcNow;
        var cutoff = utc.AddSeconds(-Lifetime);
        long now = (long)(utc - Epoch).TotalSeconds;
        foreach (var file in new DirectoryInfo(dir).EnumerateFiles("OrCAD*", SearchOption.TopDirectoryOnly)) {
            try {
                bool current = Current.Contains(file.Name);
                Match old = OldLog.Match(file.Name), state = State.Match(file.Name);
                if (!current && !old.Success && (!state.Success || clear)) continue;
                if ((file.Attributes & FileAttributes.ReparsePoint) != 0) { result.Skipped++; continue; }
                if (state.Success) {
                    // Only startup reclaims stale control files. No age based
                    // guess: Capture can be paused or open for many days.
                    if (!InUse(state.Groups[1].Value, active)) result.Remove(file, true);
                    continue;
                }
                if (old.Success && InUse(old.Groups[1].Value + old.Groups[2].Value, active)) {
                    result.Skipped++; continue;
                }
                bool remove = clear || file.LastWriteTimeUtc <= cutoff || file.Length > Limit;
                if (!remove && current) {
                    using (var stream = file.OpenRead()) { remove = Expired(stream, now, false); }
                }
                if (remove) result.Remove(file, false);
                else if (old.Success) legacy.Add(file);
            } catch { result.Skipped++; }
        }
        // Reserve space for every possible active log. This keeps the total
        // bounded without scanning TEMP or keeping a counter on every write.
        long remaining = Total - Current.Count * Limit;
        legacy.Sort((a,b) => b.LastWriteTimeUtc.CompareTo(a.LastWriteTimeUtc));
        foreach (var file in legacy) {
            if (file.Length > remaining) result.Remove(file, false);
            else remaining -= file.Length;
        }
        return result;
    }

    internal static int Clean(bool clear)
    {
        try {
            Result result = Sweep(clear);
            if (clear) Console.WriteLine("OQT-LOGS " + result.Logs + " " + result.Skipped);
            return 0;
        } catch { return 1; }
    }
}
