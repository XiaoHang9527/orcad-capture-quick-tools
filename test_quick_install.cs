// Offline only. Compile with QuickInstall.cs (not the production baselines),
// /r:System.Runtime.Serialization.dll /r:System.Xml.dll /main:QuickInstallTests.
using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;

internal static class QuickBaselines
{
    internal static string Script, Helper;
    internal static string Hash(byte[] bytes)
    {
        using (var sha = SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
    }
    internal static bool Known(string version, string script, string exe)
    {
        return version == "0.32.0" && Script == script && Helper == exe;
    }
}

internal static class QuickInstallTests
{
    const string Tcl = "OrCADQuickTools.tcl", Exe = "OrCADWheelZoom.exe", Profile = "OrCADQuickTools.profile.json";
    const string NewVersion = "0.33.0";
    const string Old = "namespace eval ::QuickToolsHelp { variable ToolsVersion 0.32.0 }\r\n" +
        "proc ::OrCADQuickTools::ActionDefinitions {} {\r\n    return [list [list \"Test Action\" \"Alt+R\"]]\r\n}\r\n" +
        "::OrCADQuickTools::Initialize\r\n";
    const string Json = "{\"schema_version\":1,\"id\":\"default\",\"name\":\"demo\",\"fields\":[" +
        "{\"label\":\"ID\",\"aliases\":[\"Code\"],\"getter\":\"\",\"enabled\":true}]," +
        "\"hotkeys\":{\"Test Action\":\"Ctrl+F2\"}}";
    static readonly string Overlay = String.Join("\r\n", new[] {
        "# Cadence Toolbox profile adapter v1. User values are UTF-8 hex data.",
        "namespace eval ::CadenceToolboxProfile {}",
        "proc ::CadenceToolboxProfile::Decode {value} {return [encoding convertfrom utf-8 [binary format H* $value]]}",
        "set ::CadenceToolboxProfile::Name [::CadenceToolboxProfile::Decode 64656d6f]",
        "set ::CadenceToolboxProfile::Bindings [list [::CadenceToolboxProfile::Decode 5465737420416374696f6e] [::CadenceToolboxProfile::Decode 4374726c2b4632]]",
        "set ::CadenceToolboxProfile::Fields [list [list [::CadenceToolboxProfile::Decode 4944] [list [::CadenceToolboxProfile::Decode 436f6465]] {}]]",
        "if {[llength [info commands ::OrCADQuickTools::ToolboxDefaultActionDefinitions]]} {rename ::OrCADQuickTools::ToolboxDefaultActionDefinitions {}}",
        "rename ::OrCADQuickTools::ActionDefinitions ::OrCADQuickTools::ToolboxDefaultActionDefinitions",
        "proc ::OrCADQuickTools::ActionDefinitions {} {",
        "    array set bindings $::CadenceToolboxProfile::Bindings",
        "    set definitions {}",
        "    foreach definition [::OrCADQuickTools::ToolboxDefaultActionDefinitions] {",
        "        set name [lindex $definition 0]",
        "        if {[info exists bindings($name)]} {lset definition 1 $bindings($name)}",
        "        lappend definitions $definition",
        "    }",
        "    return $definitions",
        "}",
        "proc ::PartPreview::Fields {} {return $::CadenceToolboxProfile::Fields}", ""
    });
    static readonly string Base = Path.Combine(Path.GetTempPath(), "OQT-test-" + Guid.NewGuid().ToString("N"));
    static readonly string A = Path.Combine(Base, "16.6", "capAutoLoad"), B = Path.Combine(Base, "17.4", "capAutoLoad");
    static readonly string Backups = Path.Combine(Base, "backups");
    static readonly string Next = Old.Replace("0.32.0", NewVersion), Local = Old.Replace("::OrCADQuickTools::Initialize", Overlay + "::OrCADQuickTools::Initialize");
    static readonly string[] Both = { A, B };
    static int checks;

    static byte[] Data(string text) { return Encoding.UTF8.GetBytes(text); }
    static void Write(string dir, string file, string text) { File.WriteAllBytes(Path.Combine(dir, file), Data(text)); }
    static string Read(string dir, string file) { return File.ReadAllText(Path.Combine(dir, file)); }
    static void Expect(bool ok, string name)
    {
        if (!ok) throw new Exception("FAILED " + name);
        checks++;
    }
    static void Reject(Action action, string reason)
    {
        try { action(); }
        catch (InvalidDataException ex) {
            Expect(ex.Message.Contains(reason), "expected " + reason + ", got " + ex.Message);
            return;
        }
        throw new Exception("unexpected success: " + reason);
    }
    static void Reset()
    {
        Write(A, Tcl, Local); Write(A, Profile, Json);
        Write(B, Tcl, Old);
        foreach (string dir in Both) {
            Write(dir, Exe, "MZ-old");
            Write(dir, "other.tcl", "unrelated");
            Write(dir, "preferences.ini", "custom shortcuts");
        }
    }
    static bool Safe() { return true; }
    static string Run(Func<bool> safe)
    {
        return QuickInstall.Install(Both, Data(Next), Data("MZ-new"), NewVersion, Backups, safe);
    }
    static void Unchanged()
    {
        Expect(Read(A, Tcl) == Local && Read(B, Tcl) == Old && Read(A, Exe) == "MZ-old" &&
            Read(B, Exe) == "MZ-old" && Read(A, Profile) == Json, "original contents");
    }
    static void Preflight()
    {
        foreach (string dir in Both) QuickInstall.Check(dir, NewVersion);
        Expect(!Directory.Exists(Backups), "checks do not write");
        Reject(delegate { QuickInstall.Check(A, "0.31.0"); }, "更高版本");
        Reject(delegate { QuickInstall.Check(B, "0.32.0"); }, "更高版本");
        Reject(delegate { Run(delegate { return false; }); }, "Capture");
        Reject(delegate { QuickInstall.Install(new[] { A, A }, Data(Next), Data("MZ-new"), NewVersion, Backups, Safe); }, "目录重复");
        Reject(delegate { QuickInstall.Install(Both, Data(Next), Data("MZ-new"), "0.34.0", Backups, Safe); }, "升级包");
        Reject(delegate { QuickInstall.Install(Both, Data(Next.Replace("Test Action", "Other")), Data("MZ-new"),
            NewVersion, Backups, Safe); }, "缺少");
        Reject(delegate { QuickInstall.Install(Both, Data(Next.Replace("return [list", "return [list [list \"Added\" \"Ctrl+F2\"]")),
            Data("MZ-new"), NewVersion, Backups, Safe); }, "冲突");
        Unchanged();
        Write(B, Tcl, "# modified\r\n" + Old);
        Reject(delegate { Run(Safe); }, "已修改");
        Expect(Read(A, Tcl) == Local && !Directory.Exists(Backups), "all targets preflight first");
        Reset();
        Write(A, Exe, "MZ-custom");
        Reject(delegate { QuickInstall.Check(A, NewVersion); }, "已修改");
        Reset();
        File.Delete(Path.Combine(A, Profile));
        Reject(delegate { QuickInstall.Check(A, NewVersion); }, "不成对");
        Reset();
        Write(A, Tcl, Old);
        Reject(delegate { QuickInstall.Check(A, NewVersion); }, "不成对");
        Write(A, Tcl, Local.Replace("set definitions {}", "puts changed"));
        Reject(delegate { QuickInstall.Check(A, NewVersion); }, "不一致");
        Reset();
        Write(A, Profile, Json.Replace("demo", "beta"));
        Reject(delegate { QuickInstall.Check(A, NewVersion); }, "不一致");
        foreach (string bad in new[] { "{", Json.Replace("\"getter\":\"\"", "\"getter\":\"Run\""),
            Json.Replace("\"name\":", "\"name\":\"beta\",\"name\":"),
            Json.Replace("\"Test Action\":", "\"Test Action\":\"Alt+S\",\"Test Action\":") }) {
            Write(A, Profile, bad);
            Reject(delegate { QuickInstall.Check(A, NewVersion); }, "格式");
        }
        Reset();
    }
    static void Rollback()
    {
        // Reads are permitted. The final Windows replacement must fail,
        // after the preceding three files have been committed.
        using (File.Open(Path.Combine(B, Exe), FileMode.Open, FileAccess.Read, FileShare.Read))
            Reject(delegate { Run(Safe); }, "升级失败");
        Unchanged();
        foreach (string dir in Both)
            foreach (string name in new[] { Tcl, Exe }) {
                string original = Read(dir, name);
                Reject(delegate { Run(delegate { return Read(dir, name) == original; }); }, "Capture");
                Unchanged();
                Expect(Directory.GetFiles(dir, ".oqt-*").Length == 0, "remove staged files");
            }
        Reject(delegate { Run(delegate {
            if (Read(B, Tcl) != Old) Write(A, Profile, Json.Replace("demo", "edited"));
            return true;
        }); }, "方案发生变化");
        Expect(Read(A, Profile).Contains("edited") && Read(B, Tcl) == Old && Read(A, Tcl) == Local, "preserve profile edits");
        Reset();
        Reject(delegate { Run(delegate {
            if (Read(A, Tcl) != Local) Write(B, Exe, "MZ-external");
            return true;
        }); }, "文件发生变化");
        Expect(Read(B, Exe) == "MZ-external" && Read(A, Tcl) == Local, "external edit before replacement");
        Reset();
        Reject(delegate { Run(delegate {
            if (Read(B, Exe) == "MZ-new") Write(A, Tcl, "external");
            return true;
        }); }, "无法安全回退");
        Expect(Read(A, Tcl) == "external" && Read(A, Exe) == "MZ-old" && Read(B, Tcl) == Old, "preserve later external edit");
        Reset();
    }
    static void Commit()
    {
        string backup = Run(Safe);
        Expect(File.Exists(Path.Combine(backup, "completed.txt")), "committed");
        Expect(Read(A, Tcl) == Local.Replace("0.32.0", NewVersion) && Read(B, Tcl) == Next, "per-target profiles");
        Expect(Read(A, Profile) == Json && !File.Exists(Path.Combine(B, Profile)), "profile files preserved");
        foreach (string dir in Both) {
            Expect(Read(dir, Exe) == "MZ-new" && Read(dir, "other.tcl") == "unrelated" &&
                Read(dir, "preferences.ini") == "custom shortcuts", "helper and preferences");
            string old = Path.Combine(backup, dir == A ? "1" : "2", "capAutoLoad");
            Expect(Read(old, Tcl) == (dir == A ? Local : Old) && Read(old, Exe) == "MZ-old" &&
                Read(old, "backup.txt").Contains(dir), "recoverable originals");
        }
        Expect(Read(Path.Combine(backup, "1", "capAutoLoad"), Profile) == Json, "backup profile");
        Reset();
        QuickInstall.Install(new[] { A }, Data(Next), Data("MZ-new"), NewVersion, Backups, Safe);
        Expect(Read(A, Exe) == "MZ-new" && Read(B, Exe) == "MZ-old" && Read(B, Tcl) == Old,
            "only selected Capture instance");
    }
    // Optional independently generated fixtures from plugin_profiles.render_runtime.
    static void Golden(string path)
    {
        QuickBaselines.Script = QuickBaselines.Hash(File.ReadAllBytes(Path.Combine(path, "base.tcl")));
        byte[] next = File.ReadAllBytes(Path.Combine(path, "next.tcl"));
        Reset();
        foreach (string dir in Both) {
            string source = Path.Combine(path, dir == A ? "a" : "b");
            File.Copy(Path.Combine(source, Tcl), Path.Combine(dir, Tcl), true);
            File.Copy(Path.Combine(source, Profile), Path.Combine(dir, Profile), true);
            QuickInstall.Check(dir, NewVersion);
        }
        QuickInstall.Install(Both, next, Data("MZ-new"), NewVersion, Backups, Safe);
        foreach (string dir in Both) {
            string source = Path.Combine(path, dir == A ? "a" : "b");
            Expect(QuickBaselines.Hash(File.ReadAllBytes(Path.Combine(dir, Tcl))) ==
                QuickBaselines.Hash(File.ReadAllBytes(Path.Combine(source, "expected.tcl"))), "toolbox byte match");
        }
    }
    public static int Main(string[] args)
    {
        try {
            foreach (string dir in Both) Directory.CreateDirectory(dir);
            QuickBaselines.Script = QuickBaselines.Hash(Data(Old));
            QuickBaselines.Helper = QuickBaselines.Hash(Data("MZ-old"));
            Reset(); Preflight(); Rollback(); Commit();
            if (args.Length == 1) Golden(args[0]);
            Console.WriteLine("QuickInstall PASS: " + checks + " assertions");
            return 0;
        } catch (Exception ex) { Console.Error.WriteLine(ex); return 1; }
        finally { if (Directory.Exists(Base)) Directory.Delete(Base, true); }
    }
}
