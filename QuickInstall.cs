// Local phase only. The caller authenticates the package and identifies the
// Capture instances. Never execute installed Tcl or deserialize CLR types.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Runtime.Serialization.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Xml;

internal static class QuickInstall
{
    const string Tcl = "OrCADQuickTools.tcl", Exe = "OrCADWheelZoom.exe", Profile = "OrCADQuickTools.profile.json";
    const string Init = "::OrCADQuickTools::Initialize";
    const string Banner = "# Cadence Toolbox profile adapter v1. User values are UTF-8 hex data.";
    const int MaxRuntime = 8 * 1024 * 1024, MaxProfile = 512 * 1024;
    static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);

    static void Require(bool ok, string message)
    {
        if (!ok) throw new InvalidDataException(message);
    }
    static string Hex(byte[] data) { return BitConverter.ToString(data).Replace("-", "").ToLowerInvariant(); }
    static string Hash(byte[] data)
    {
        using (var sha = SHA256.Create()) return Hex(sha.ComputeHash(data));
    }
    static bool Equal(byte[] a, byte[] b)
    {
        if (a == null || b == null) return a == b;
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }

    // Match cadence_tool/src/plugin_profiles.py render_runtime. Only insert a
    // locally generated, fixed adapter after a byte-exact match to the old one.
    // The JSON reader exposes duplicate properties as separate XML elements.
    const string BadProfile = "个性化方案格式异常或有冲突，请用 Cadence 工具箱核对方案。";
    static void Type(XmlElement e, string type)
    {
        Require(e != null && e.GetAttribute("type") == type && !e.HasAttribute("__type"), BadProfile);
    }
    static XmlElement Child(XmlElement obj, string name, string type)
    {
        XmlElement e = obj[name];
        Type(e, type);
        return e;
    }
    static string Value(XmlElement e, int max)
    {
        Type(e, "string");
        string s = e.InnerText;
        Require(s.Length > 0 && s == s.Trim() && !Regex.IsMatch(s, @"[\x00-\x1f]") &&
            s.Length - Regex.Matches(s, @"[\uD800-\uDBFF]").Count <= max, BadProfile);
        return s;
    }
    static string Decode(string value)
    {
        return "[::CadenceToolboxProfile::Decode " + Hex(Utf8.GetBytes(value)) + "]";
    }
    static string Adapter(byte[] json, string next)
    {
        var doc = new XmlDocument { PreserveWhitespace = true, XmlResolver = null };
        using (var reader = JsonReaderWriterFactory.CreateJsonReader(json, new XmlDictionaryReaderQuotas {
            MaxDepth = 12, MaxStringContentLength = 4096, MaxNameTableCharCount = 8192
        })) doc.Load(reader);
        XmlElement root = doc.DocumentElement;
        Type(root, "object");
        Require(root.ChildNodes.Count == 5 && Child(root, "schema_version", "number").InnerText == "1" &&
            Regex.IsMatch(Value(root["id"], 32), @"\A(default|[a-f0-9]{32})\z"), BadProfile);
        string name = Value(root["name"], 60);
        var bindings = new List<string>();
        var hotkeys = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (XmlElement key in Child(root, "hotkeys", "object").ChildNodes) {
            string command = key.GetAttribute("item"), shortcut = Value(key, 32);
            Require(!hotkeys.ContainsKey(command) && command.Length > 0 &&
                Regex.IsMatch(shortcut, @"\A(?:Ctrl\+(?:Alt\+)?|Alt\+)(?:Shift\+)?(?:[A-Z0-9]|F(?:[1-9]|1[0-2]))\z") &&
                !Regex.IsMatch(shortcut, @"\A(?:Alt\+F4|Ctrl\+[ACFNOPSVWXYZ])\z"), BadProfile);
            hotkeys.Add(command, shortcut);
            bindings.Add(Decode(command) + " " + Decode(shortcut));
        }
        Require(hotkeys.Count > 0, BadProfile);
        var fields = new List<string>();
        var labels = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (XmlElement row in Child(root, "fields", "array").ChildNodes) {
            Type(row, "object");
            string label = Value(row["label"], 60), getter = Child(row, "getter", "string").InnerText;
            Require(row.ChildNodes.Count == 4 && labels.Add(label) && labels.Count <= 40 &&
                (getter == "" || getter == "GetReference" || getter == "GetPartValue"), BadProfile);
            var aliases = new List<string>();
            foreach (XmlElement alias in Child(row, "aliases", "array").ChildNodes) {
                string code = Decode(Value(alias, 200));
                Require(aliases.Count < 12 && !aliases.Contains(code), BadProfile);
                aliases.Add(code);
            }
            Require(aliases.Count != 0 || getter != "", BadProfile);
            if (Child(row, "enabled", "boolean").InnerText == "true")
                fields.Add("[list " + Decode(label) + " [list " + String.Join(" ", aliases) + "] " +
                    (getter == "" ? "{}" : getter) + "]");
        }
        Require(fields.Count != 0, BadProfile);
        // A new action must not silently reuse a shortcut from this profile.
        int start = next.IndexOf("proc ::OrCADQuickTools::ActionDefinitions {} {", StringComparison.Ordinal);
        int end = start < 0 ? -1 : next.IndexOf("\n}", start, StringComparison.Ordinal);
        Require(end > start, BadProfile);
        var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (Match row in Regex.Matches(next.Substring(start, end - start), @"\[list ""([^""\r\n]+)"" ""([^""\r\n]+)""")) {
            string action = row.Groups[1].Value, key;
            if (!hotkeys.TryGetValue(action, out key)) key = row.Groups[2].Value;
            else hotkeys.Remove(action);
            Require(used.Add(key), "个性化方案与工具快捷键冲突，请先调整方案。");
        }
        Require(hotkeys.Count == 0, "新版缺少个性化方案中的操作，已停止升级。");
        return String.Join("\r\n", new[] {
            Banner,
            "namespace eval ::CadenceToolboxProfile {}",
            "proc ::CadenceToolboxProfile::Decode {value} {return [encoding convertfrom utf-8 [binary format H* $value]]}",
            "set ::CadenceToolboxProfile::Name " + Decode(name),
            "set ::CadenceToolboxProfile::Bindings [list " + String.Join(" ", bindings) + "]",
            "set ::CadenceToolboxProfile::Fields [list " + String.Join(" ", fields) + "]",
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
    }

    static string ScriptVersion(string script)
    {
        MatchCollection versions = Regex.Matches(script,
            @"(?m)^namespace eval ::QuickToolsHelp \{ variable ToolsVersion ([0-9]+\.[0-9]+\.[0-9]+) \}\r?$");
        Require(versions.Count == 1 && Regex.IsMatch(script, @"\n::OrCADQuickTools::Initialize\s*\z"),
            "脚本版本或初始化入口异常，已停止升级。");
        return versions[0].Groups[1].Value;
    }
    static string LocalPath(string path, bool target)
    {
        Require(!String.IsNullOrEmpty(path) && Regex.IsMatch(path, @"\A[A-Za-z]:[\\/]") &&
            path.IndexOf(':', 2) < 0, "请指定本地绝对路径。");
        string full = Path.GetFullPath(path).TrimEnd('\\');
        Require(full.Length > 2 && (!target || String.Equals(Path.GetFileName(full), "capAutoLoad",
            StringComparison.OrdinalIgnoreCase)), "安装目录应为 capAutoLoad。");
        for (var dir = new DirectoryInfo(full); dir != null; dir = dir.Parent) {
            try {
                FileAttributes attr = File.GetAttributes(dir.FullName);
                Require((attr & (FileAttributes.ReparsePoint | FileAttributes.Directory)) == FileAttributes.Directory,
                    "安装和备份目录不能是链接。");
            } catch (FileNotFoundException) { if (target) throw; }
              catch (DirectoryNotFoundException) { if (target) throw; }
        }
        return full;
    }
    static byte[] Read(string path, bool optionalProfile = false)
    {
        FileAttributes attr;
        try { attr = File.GetAttributes(path); }
        catch (FileNotFoundException) { if (optionalProfile) return null; throw; }
        Require((attr & (FileAttributes.ReparsePoint | FileAttributes.Directory)) == 0,
            "插件文件不能是目录或链接。");
        using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read)) {
            Require(stream.Length > 0 && stream.Length <= (optionalProfile ? MaxProfile : MaxRuntime),
                "插件文件大小异常，请核对安装目录。");
            using (var reader = new BinaryReader(stream)) return reader.ReadBytes((int)stream.Length);
        }
    }

    sealed class Target
    {
        internal readonly string Dir, OldVersion;
        internal readonly byte[] OldTcl, OldExe, Json, NewTcl;
        internal Target(string directory, string version, string next)
        {
            Dir = LocalPath(directory, true);
            OldTcl = Read(Path.Combine(Dir, Tcl));
            OldExe = Read(Path.Combine(Dir, Exe));
            Json = Read(Path.Combine(Dir, Profile), true);
            string current = Utf8.GetString(OldTcl);
            OldVersion = ScriptVersion(current);
            Require(new Version(OldVersion) < new Version(version),
                "当前已安装 v" + OldVersion + "，只允许升级到更高版本。");
            int marker = current.IndexOf(Banner, StringComparison.Ordinal);
            Require((marker >= 0) == (Json != null), "个性化方案与脚本不成对，请用 Cadence 工具箱核对后再升级。");
            if (Json != null) {
                string adapter;
                try { adapter = Adapter(Json, next ?? current); }
                catch (InvalidDataException) { throw; }
                catch (Exception ex) { throw new InvalidDataException(BadProfile, ex); }
                Require(marker + adapter.Length == current.LastIndexOf(Init, StringComparison.Ordinal) &&
                    current.IndexOf(adapter, StringComparison.Ordinal) == marker,
                    "个性化方案与脚本不一致或脚本已被修改，已停止升级。");
                current = current.Remove(marker, adapter.Length);
                if (next != null) next = next.Insert(next.LastIndexOf(Init, StringComparison.Ordinal), adapter);
            }
            Require(QuickBaselines.Known(OldVersion, Hash(Utf8.GetBytes(current)), Hash(OldExe)),
                "本地 Tcl 或 EXE 已修改，或版本未收录，请核对原文件。");
            if (next != null) NewTcl = Utf8.GetBytes(next);
        }
        internal void CheckProfile()
        {
            LocalPath(Dir, true);
            Require(Equal(Json, Read(Path.Combine(Dir, Profile), true)), "升级期间个性化方案发生变化。");
        }
    }

    static string Reason(Exception ex)
    {
        if (ex is InvalidDataException) return ex.Message;
        if (ex is FileNotFoundException || ex is DirectoryNotFoundException) return "缺少插件文件或目录。";
        if (ex is UnauthorizedAccessException) return "访问被拒绝，请核对目录权限。";
        return "升级失败，请检查插件文件是否被占用以及磁盘空间是否充足。";
    }
    internal static void Check(string directory, string version, byte[] nextTcl = null)
    {
        try { new Target(directory, version, nextTcl == null ? null : Utf8.GetString(nextTcl)); }
        catch (Exception ex) { throw new InvalidDataException(Reason(ex) + "\r\n" + directory, ex); }
    }

    static void WriteNew(string path, byte[] bytes)
    {
        using (var stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
            stream.Write(bytes, 0, bytes.Length);
            stream.Flush(true);
        }
        Require(Equal(bytes, Read(path)), "写入校验失败。");
    }
    // Each replacement is atomic on its own volume. Keep the displaced file
    // until every directory verifies, in addition to the permanent backup.
    sealed class Change
    {
        readonly string path, staged, displaced;
        readonly byte[] before, after;
        bool applied, stagedByUs;
        internal Change(string dir, string name, byte[] oldData, byte[] newData)
        {
            path = Path.Combine(dir, name);
            string prefix = Path.Combine(dir, ".oqt-" + Guid.NewGuid().ToString("N"));
            staged = prefix + ".tmp";
            displaced = prefix + ".old";
            before = oldData;
            after = newData;
        }
        internal void Stage()
        {
            WriteNew(staged, after);
            stagedByUs = true;
        }
        internal void Verify()
        {
            Require(Equal(Read(path), applied ? after : before), "升级期间文件发生变化，已停止覆盖。");
        }
        internal void Apply()
        {
            Verify();
            Require(Equal(Read(staged), after), "临时文件已变化，已停止升级。");
            try { File.Replace(staged, path, displaced); }
            catch {
                // ReplaceFile can fail after moving the original to its
                // backup name. Never leave that path silently unaccounted for.
                applied = File.Exists(displaced);
                throw;
            }
            stagedByUs = false;
            applied = true;
            Require(Equal(Read(displaced), before), "替换时检测到其他程序修改了文件。");
            Verify();
        }
        internal void Restore()
        {
            if (!applied) return;
            LocalPath(Path.GetDirectoryName(path), true);
            if (stagedByUs && !File.Exists(path)) {
                // No overwrite: a competing create makes Move fail safely.
                Require(Equal(Read(displaced), before), "回退备份已变化。");
                File.Move(displaced, path);
                applied = false;
                return;
            }
            // Do not undo a subsequent edit. If the change happened between
            // Verify and Replace, displaced is the actual latest prior file.
            Verify();
            byte[] prior = Read(displaced);
            Require(!File.Exists(staged), "回退临时文件已被占用。");
            File.Replace(displaced, path, staged);
            stagedByUs = true;
            applied = false;
            if (!Equal(Read(staged), after)) {
                Require(Equal(Read(path), prior), "回退时文件已变化。");
                File.Replace(staged, path, displaced);
                stagedByUs = false;
                throw new InvalidDataException("回退时文件已变化。");
            }
            Require(Equal(Read(path), prior), "回退校验失败。");
        }
        internal void Finish(bool success)
        {
            try {
                LocalPath(Path.GetDirectoryName(path), true);
                if (stagedByUs && Equal(Read(staged), after)) File.Delete(staged);
                if (success && applied && Equal(Read(displaced), before)) File.Delete(displaced);
            } catch (InvalidDataException) { }
              catch (IOException) { }
              catch (UnauthorizedAccessException) { }
        }
    }
    static void VerifyAll(List<Target> targets, List<Change> changes, Func<bool> stillSafe)
    {
        Require(stillSafe(), "检测到 Capture 正在运行或升级条件发生变化，请关闭相关程序后重试。");
        foreach (Target target in targets) target.CheckProfile();
        foreach (Change change in changes) change.Verify();
    }
    static void Backup(string root, Target target, byte[] exe, string version)
    {
        Directory.CreateDirectory(root);
        LocalPath(root, true);
        WriteNew(Path.Combine(root, Tcl), target.OldTcl);
        WriteNew(Path.Combine(root, Exe), target.OldExe);
        if (target.Json != null) WriteNew(Path.Combine(root, Profile), target.Json);
        WriteNew(Path.Combine(root, "backup.txt"), Utf8.GetBytes(
            target.Dir + "\r\nv" + target.OldVersion + " -> v" + version + "\r\n" +
            Tcl + " " + Hash(target.OldTcl) + " -> " + Hash(target.NewTcl) + "\r\n" +
            Exe + " " + Hash(target.OldExe) + " -> " + Hash(exe) + "\r\n" +
            Profile + " " + (target.Json == null ? "-" : Hash(target.Json)) + "\r\n"));
    }
    internal static string Install(string[] directories, byte[] newTcl, byte[] newExe, string version,
                                   string backupRoot, Func<bool> stillSafe, Action<int, string> report = null)
    {
        Action<int, string> notify = delegate(int pct, string msg) { if (report != null) report(pct, msg); };
        var targets = new List<Target>();
        var changes = new List<Change>();
        string backup = null;
        bool committed = false, acquired = false;
        using (var gate = new Mutex(false, @"Local\OrCADQuickTools-Install-v1")) {
            try {
                try { acquired = gate.WaitOne(0); } catch (AbandonedMutexException) { acquired = true; }
                Require(acquired, "已有升级任务正在执行。");
                Require(directories != null && directories.Length >= 1 && directories.Length <= 2 && stillSafe != null,
                    "请选择一个或两个 Capture 安装目录。");
                notify(10, "正在核对目标安装与个性化配置…");
                string next = Utf8.GetString(newTcl);
                Require(newTcl.Length <= MaxRuntime && newExe.Length > 0 && newExe.Length <= MaxRuntime &&
                    ScriptVersion(next) == version && !next.Contains(Banner), "升级包版本或脚本格式不正确。");
                var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                string root = LocalPath(backupRoot, false);
                foreach (string directory in directories) {
                    var target = new Target(directory, version, next);
                    Require(seen.Add(target.Dir) && !(root + "\\").StartsWith(target.Dir + "\\", StringComparison.OrdinalIgnoreCase),
                        "安装目录重复或与备份目录重叠。");
                    targets.Add(target);
                    changes.Add(new Change(target.Dir, Tcl, target.OldTcl, target.NewTcl));
                    changes.Add(new Change(target.Dir, Exe, target.OldExe, newExe));
                }
                VerifyAll(targets, changes, stillSafe);
                notify(25, "正在备份原有插件文件…");
                string folder = Path.Combine(root, DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture)
                    + "-" + Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(folder);
                backup = folder;
                for (int i = 0; i < targets.Count; i++)
                    Backup(Path.Combine(folder, (i + 1).ToString(), "capAutoLoad"), targets[i], newExe, version);
                notify(55, "正在写入新版本临时文件…");
                foreach (var change in changes) change.Stage();
                notify(80, "正在原子替换插件文件…");
                foreach (var change in changes) {
                    VerifyAll(targets, changes, stillSafe);
                    change.Apply();
                }
                notify(95, "正在进行完整性回读校验…");
                VerifyAll(targets, changes, stillSafe);
                WriteNew(Path.Combine(folder, "completed.txt"), Utf8.GetBytes("v" + version + "\r\n"));
                committed = true;
                notify(100, "升级完成。");
                return folder;
            } catch (Exception ex) {
                bool incomplete = false;
                for (int i = changes.Count - 1; i >= 0; i--) {
                    try { changes[i].Restore(); } catch (Exception) { incomplete = true; }
                }
                string message = Reason(ex);
                if (incomplete) message += "\r\n部分文件无法安全回退，请先核对备份和目标文件再启动 Capture。";
                if (backup != null) message += "\r\n备份目录：" + backup;
                throw new InvalidDataException(message, ex);
            } finally {
                foreach (var change in changes) change.Finish(committed);
                if (acquired) gate.ReleaseMutex();
            }
        }
    }
}
