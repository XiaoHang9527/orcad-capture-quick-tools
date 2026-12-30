// Local-only integration checks. Installed folders, if supplied, are read
// once and copied to a unique temporary directory; only copies are modified.
using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Threading;
using Release = QuickUpdate.Release;

internal static class OnlineUpgradeTests
{
    static int count;
    static readonly string Root = Path.Combine(Path.GetTempPath(), "OQT-Upgrade-" + Guid.NewGuid().ToString("N"));
    const string Tcl = "OrCADQuickTools.tcl", Exe = "OrCADWheelZoom.exe", Profile = "OrCADQuickTools.profile.json";
    static void Check(bool ok, string what)
    {
        if (!ok) throw new Exception("FAILED: " + what);
        count++;
    }
    static void Rejected(Action action, string message)
    {
        try { action(); }
        catch (QuickUpdate.Failure ex) { Check(ex.Message == message, ex.Message + " instead of " + message); return; }
        throw new Exception("Expected rejection: " + message);
    }
    static string Digest(string file) { return QuickUpdate.Digest(File.ReadAllBytes(file)); }

    static void Copies(string[] sources, Release release, byte[][] pair)
    {
        Check(sources.Length <= 2, "only two versions");
        string[] dirs = new string[sources.Length];
        string[] stamps = new string[sources.Length];
        for (int i = 0; i < dirs.Length; i++) {
            string d = Path.Combine(Root, "version" + i, "capAutoLoad");
            dirs[i] = d;
            Directory.CreateDirectory(d);
            foreach (string file in new[] { Tcl, Exe, Profile }) {
                string original = Path.Combine(sources[i], file);
                if (file != Profile || File.Exists(original)) File.Copy(original, Path.Combine(d, file));
            }
            stamps[i] = QuickUpgrade.Snapshot(d);
            Check(stamps[i] == QuickUpgrade.Snapshot(sources[i]), "copy");
            File.WriteAllText(Path.Combine(d, "other.tcl"), "foreign");
            QuickInstall.Check(d, release.Version.ToString());
        }
        int polls = 0;
        try {
            QuickInstall.Install(dirs, pair[0], pair[1], release.Version.ToString(), Path.Combine(Root, "backups"),
                delegate { return ++polls < dirs.Length * 2 + 2; });
            throw new Exception("Interrupted install must fail");
        } catch (InvalidDataException) { Check(polls == dirs.Length * 2 + 2, "interruption after last replacement"); }
        for (int i = 0; i < dirs.Length; i++) Check(QuickUpgrade.Snapshot(dirs[i]) == stamps[i], "rollback both");
        string backup = QuickInstall.Install(dirs, pair[0], pair[1], release.Version.ToString(), Path.Combine(Root, "backups"),
            delegate { return true; });
        Check(File.Exists(Path.Combine(backup, "completed.txt")), "commit marker");
        for (int i = 0; i < dirs.Length; i++) {
            var d = dirs[i];
            Check(QuickUpgrade.Snapshot(Path.Combine(backup, (i+1).ToString(), "capAutoLoad")) == stamps[i], "backup");
            Check(QuickUpgrade.CurrentVersion(d) == release.Version.ToString(), "new version");
            Check(Digest(Path.Combine(d, Exe)) == QuickUpdate.Digest(pair[1]), "EXE bytes");
            Check(File.ReadAllText(Path.Combine(d, "other.tcl")) == "foreign", "third-party file");
            string old = File.ReadAllText(Path.Combine(sources[i], Tcl));
            string expected = Encoding.ASCII.GetString(pair[0]);
            if (File.Exists(Path.Combine(sources[i], Profile))) {
                Check(Digest(Path.Combine(d, Profile)) == Digest(Path.Combine(sources[i], Profile)), "profile bytes");
                int from = old.IndexOf("# Cadence Toolbox profile adapter v1.", StringComparison.Ordinal);
                const string init = "::OrCADQuickTools::Initialize";
                var patch = old.Substring(from, old.LastIndexOf(init, StringComparison.Ordinal) - from);
                expected = expected.Insert(expected.LastIndexOf(init, StringComparison.Ordinal), patch);
            }
            Check(QuickUpdate.Digest(Encoding.UTF8.GetBytes(expected)) == Digest(Path.Combine(d, Tcl)), "exact rendered script");
            Check(QuickUpgrade.Snapshot(sources[i]) == stamps[i], "source unchanged");
        }
    }
    static void Signed(string file, string[] sources)
    {
        string prefix = file.Substring(0, file.Length - "-runtime.zip".Length);
        string[] line = File.ReadAllText(prefix + "-latest.txt").TrimEnd().Split(' ');
        var r = new Release(line[1], line[2], line[3], "gitee");
        var sig = File.ReadAllText(prefix + "-latest.sig").TrimEnd();
        var zip = File.ReadAllBytes(file);
        Check(QuickUpgrade.Authentic(r, sig), "signed manifest");
        Check(!QuickUpgrade.Authentic(new Release("9.9.9", r.Date, r.Hash, "github"), sig), "changed version");
        Check(!QuickUpgrade.Authentic(new Release(line[1], "2000.01.01", r.Hash, "github"), sig), "changed date");
        Check(!QuickUpgrade.Authentic(new Release(line[1], r.Date, new string('b', 64), "github"), sig), "changed hash");
        string bad = (sig[0] == 'B' ? "A" : "B") + sig.Substring(1);
        Check(!QuickUpgrade.Authentic(r, bad), "changed signature");
        Check(!QuickUpgrade.Authentic(r, sig + "\nextra"), "bad signature format");
        Rejected(delegate { QuickUpgrade.Prepare(r, (url, n) => null, Root); }, "SIGNATURE");
        Rejected(delegate { QuickUpgrade.Prepare(r, (url, n) => Encoding.ASCII.GetBytes(bad), Root); }, "SIGNATURE");
        int mirrors = 0, primary = 0;
        Func<string, int, byte[]> mirror = delegate(string url, int size) {
            if (url.StartsWith(QuickUpdate.Gitee)) { primary++; return null; }
            mirrors++;
            Check(primary == mirrors, "Gitee before GitHub on each file");
            if (url == QuickUpdate.GitHub + "latest.sig?v=" + r.Version) return Encoding.ASCII.GetBytes(sig + "\r\n");
            if (url == QuickUpdate.GitHub + "OrCADQuickTools-" + r.Date + "-runtime.zip?v=" + r.Version) return zip;
            throw new Exception("Unexpected download URL");
        };
        Check(QuickUpgrade.Prepare(r, mirror, Root) == sig && mirrors == 2, "both mirror fallbacks");
        string path = QuickUpdate.ZipPath(r, Root);
        Rejected(delegate { QuickUpgrade.Load(r, bad, Root); }, "SIGNATURE");
        byte[][] pair = QuickUpgrade.Load(r, sig, Root);
        Check(pair[0].Length > 1024 && pair[1].Length > 1024, "validated payload");
        var corrupt = (byte[])zip.Clone();
        corrupt[8] ^= 1;
        File.WriteAllBytes(path, corrupt);
        Rejected(delegate { QuickUpgrade.Load(r, sig, Root); }, "HASH");
        Rejected(delegate { QuickUpgrade.Prepare(r, mirror, Root); }, "EXISTS");
        Check(Digest(path) == QuickUpdate.Digest(corrupt), "do not overwrite unrelated file");
        if (sources.Length > 0) Copies(sources, r, pair);
    }
    static readonly string Self = typeof(OnlineUpgradeTests).Assembly.Location;
    static readonly string Ready = QuickUpgrade.ReadyName(Path.GetDirectoryName(Self));
    static int WaitForParent()
    {
        using (var stop = EventWaitHandle.OpenExisting(Ready + ".stop"))
        using (var shown = EventWaitHandle.OpenExisting(Ready)) {
            shown.Set();
            return stop.WaitOne(8000) ? 0 : 2;
        }
    }
    static void HandOff()
    {
        string marker = Path.Combine(Root, "inheritable");
        using (var stopped = new EventWaitHandle(false, EventResetMode.ManualReset, Ready + ".stop")) {
            try {
                using (File.Open(marker, FileMode.CreateNew, FileAccess.ReadWrite, FileShare.Inheritable)) {
                    QuickUpgrade.StartIsolated(Self, "--simulate-window");
                }
                // The worker must be alive but must not keep an inherited
                // copy of the original process's handles (including stdout).
                using (var stream = File.Open(marker, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
                    Check(stream.Length == 0, "worker did not inherit parent handles");
            } finally { stopped.Set(); }
        }
        Rejected(delegate { QuickUpgrade.StartIsolated(Self, "--simulate-busy"); }, "BUSY");
    }
    public static int Main(string[] args)
    {
        try {
            if (args.Length == 1 && args[0] == "--simulate-window") return WaitForParent();
            if (args.Length == 1 && args[0] == "--simulate-busy") return 11;
            Directory.CreateDirectory(Root);
            HandOff();
            var release = new Release("1.2.3", "2026.12.29", new string('a', 64), "gitee");
            Check(!QuickUpgrade.Authentic(release, null), "no signature");
            Check(!QuickUpgrade.Authentic(release, new string('a', 512)), "untrusted signature");
            Rejected(delegate { QuickUpgrade.Prepare(release, (u, n) => new byte[2048], Root); }, "SIGNATURE");
            Rejected(delegate { new QuickUpgrade.Target(typeof(OnlineUpgradeTests).Assembly.Location); }, "TARGET");
            if (args.Length > 0) Signed(args[0], new System.Collections.Generic.List<string>(args).GetRange(1, args.Length - 1).ToArray());
            Console.WriteLine("OnlineUpgrade PASS " + count + " assertions, " + Math.Max(0, args.Length - 1) + " isolated install copies");
            return 0;
        } catch (Exception ex) { Console.Error.WriteLine(ex); return 1; }
        finally { if (Directory.Exists(Root)) Directory.Delete(Root, true); }
    }
}
