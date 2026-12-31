// Offline only. Build with QuickUpdate.cs, System.IO.Compression.dll and /main:QuickUpdateTests.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using System.Text;

internal static class QuickUpdateTests
{
    const string Version = "0.31.0", Date = "2026.12.29", Local = "0.9.0";
    const string Name = "OrCADQuickTools-" + Date + "-runtime.zip";
    const string Link = Name + "?v=" + Version;
    const string Git = QuickUpdate.GitHub, Mirror = QuickUpdate.Gitee;
    static readonly string[] Check = { "--quick-check", Local };
    static readonly string Folder = Path.Combine(Path.GetTempPath(), "OqtCheck-" + Guid.NewGuid().ToString("N"));
    static readonly string Target = Path.Combine(Folder, "OrCADQuickTools-v" + Version + "-" + Date + "-runtime.zip");
    static readonly string Hash = new string('a', 64);
    static int checks;
    static byte[] Bytes(string s) { return Encoding.UTF8.GetBytes(s); }
    static string Digest(byte[] data) {
        using (var alg = SHA256.Create()) return BitConverter.ToString(alg.ComputeHash(data)).Replace("-", "").ToLowerInvariant();
    }
    static void Eq(string actual, string expected, string test) {
        if (actual != expected) throw new Exception(test + " expected " + expected + ", received " + actual);
        checks++;
    }
    static void Entry(ZipArchive zip, string name, string body) {
        byte[] data = Bytes(body);
        using (Stream s = zip.CreateEntry(name).Open()) s.Write(data, 0, data.Length);
    }
    static byte[] Zip(string version = Version, string date = Date, string exe = "OrCADWheelZoom.exe",
                      bool extra = false, string header = "MZfixture") {
        using (var stream = new MemoryStream()) {
            using (var zip = new ZipArchive(stream, ZipArchiveMode.Create, true)) {
                Entry(zip, "OrCADQuickTools.tcl", "namespace eval ::QuickToolsHelp { variable ReleaseVersion " +
                    date + " }\r\nnamespace eval ::QuickToolsHelp { variable ToolsVersion " + version + " }\r\n");
                Entry(zip, exe, header);
                if (extra) Entry(zip, "another.tcl", "no");
            }
            return stream.ToArray();
        }
    }
    static string[] Download(string hash, string local = Local, string source = "github") {
        return new[] { "--quick-download", local, Version, Date, hash, source };
    }
    static string Fields(string sha, string source) { return Version + " " + Date + " " + sha + " " + source; }
    static byte[] Meta(string version, string hash) { return Bytes("OQT1 " + version + " " + Date + " " + hash + "\r\n"); }
    static string Reply(string[] args, Dictionary<string, byte[]> replies, List<string> requests = null) {
        return QuickUpdate.Execute(args, delegate(string url, int limit) {
            if (requests != null) lock (requests) requests.Add(url);
            byte[] value;
            if (!replies.TryGetValue(url, out value)) throw new WebException("Offline");
            return value;
        }, Folder);
    }
    static void Feed() {
        var map = new Dictionary<string, byte[]>();
        var requests = new List<string>();
        string primary = Mirror + "latest.txt", backup = Git + "latest.txt";
        Eq(Reply(Check, map, requests), "ERROR NETWORK", "offline");
        Eq(String.Join("|", requests), primary + "|" + backup, "Gitee then GitHub");
        map[backup] = Meta("0.99.0", Hash);
        foreach (string version in new[] { "0.8.0", Local, Version }) {
            requests.Clear();
            map[primary] = Meta(version, Hash.ToUpperInvariant());
            Eq(Reply(Check, map, requests), "OK " + version + " " + Date + " " + Hash + " gitee", "primary authoritative");
            Eq(String.Join("|", requests), primary, "no second request on valid Gitee");
        }
        map[backup] = Meta(Version, Hash);
        foreach (byte[] bad in new[] { Bytes("<html>login</html>"), new byte[] { 0xff }, new byte[257],
            Bytes("OQT1 1.2.3 2026.02.29 " + Hash), Bytes("invalid") }) {
            requests.Clear();
            map[primary] = bad;
            Eq(Reply(Check, map, requests), "OK " + Fields(Hash,"github"), "invalid primary fallback");
            Eq(String.Join("|", requests), primary + "|" + backup, "invalid primary request order");
        }
        map.Remove(primary);
        requests.Clear();
        Eq(Reply(Check, map, requests), "OK " + Fields(Hash, "github"), "unreachable primary fallback");
        Eq(String.Join("|", requests), primary + "|" + backup, "unreachable primary request order");
        Eq(QuickUpdate.Execute(Check, delegate(string url, int limit) {
            if (url == primary) throw new QuickUpdate.Failure("NETWORK");
            return map[url];
        }, Folder), "OK " + Fields(Hash, "github"), "transport failure fallback");
        foreach (string bad in new[] { "<html>login</html>", "OQT1 1.0.01 " + Date + " " + Hash,
            "OQT1 1.2.3 2026.02.29 " + Hash, "OQT1 1.2.3 " + Date + " " + Hash + "\nsecond",
            "OQT1 1.2.3 " + Date + " " + Hash + "\n\n", new string('a',257) }) {
            map[Git+"latest.txt"] = Bytes(bad);
            Eq(Reply(Check, map), "ERROR MANIFEST", "malformed");
        }
        map[Mirror+"latest.txt"] = Meta(Version, Hash);
        Eq(Reply(Check, map), "OK " + Fields(Hash,"gitee"), "fallback");
        map.Clear();
        map[Git+"latest.txt"] = null;
        string readme = "# Downloads\r\n[GitHub](" + Git + Link + ") [Gitee](" + Mirror + Link + ")\n";
        map[Git+"README.md"] = Bytes(readme);
        map[Git+Name+".sha256"] = Bytes(Hash + "  " + Name + "\n");
        Eq(Reply(Check, map), "OK " + Fields(Hash,"github"), "legacy");
        map[primary] = null;
        map[Mirror+"README.md"] = Bytes(readme);
        map[Mirror+Name+".sha256"] = Bytes(Hash + "  " + Name + "\n");
        requests.Clear();
        Eq(Reply(Check, map, requests), "OK " + Fields(Hash,"gitee"), "legacy Gitee");
        Eq(String.Join("|", requests), primary + "|" + Mirror + "README.md|" + Mirror + Name + ".sha256", "legacy stays on primary");
        map[Mirror+Name+".sha256"] = Bytes("wrong checksum");
        Eq(Reply(Check, map), "OK " + Fields(Hash,"github"), "invalid legacy Gitee falls back");
        map.Remove(primary);
        map[Git+"README.md"] = Bytes("<html>\n" + readme + "</html>");
        Eq(Reply(Check, map), "ERROR MANIFEST", "HTML response");
        map[Git+"README.md"] = Bytes(readme.Replace(Git, "https://other.invalid/"));
        Eq(Reply(Check, map), "ERROR MANIFEST", "foreign URL");
        map[Git+"README.md"] = Bytes(readme);
        map[Git+Name+".sha256"] = Bytes(Hash + "  different.zip\n");
        Eq(Reply(Check, map), "ERROR MANIFEST", "misnamed checksum");
        Eq(QuickUpdate.RequestBudgetMs(256).ToString(), "8000", "manifest budget");
        Eq(QuickUpdate.RequestBudgetMs(65536).ToString(), "8000", "readme budget");
        Eq(QuickUpdate.RequestBudgetMs(QuickUpdate.MaxZip).ToString(), "30000", "zip download budget");
        Eq(Directory.Exists(Folder).ToString(), "False", "checks do not create files");
    }
    static void Redirects() {
        const string raw = "https://raw.giteeusercontent.com/xiaohang_hw/orcad-capture-quick-tools/raw/main/downloads/";
        string file = raw + "latest.txt?signature=fixture";
        Eq(QuickUpdate.GiteeLocation(Mirror+"latest.txt",file).AbsoluteUri, file, "Gitee raw record");
        string signed = raw + Name + "?signature=fixture&v=" + Version;
        Eq(QuickUpdate.GiteeLocation(Mirror+Link,signed).AbsoluteUri, signed, "Gitee versioned file");
        foreach (var bad in new[] { null, "", "../latest.txt", file.Replace("https:", "http:"),
            file.Replace("https://","https://user@"), file.Replace(".com/",".com:8080/"),
            file.Replace(".com/",".com.other.invalid/"), file.Replace("main/", "other/"),
            file.Replace("latest.txt", "README.md"), file + "#fragment", raw+"latest.txt", file+"&extra=data" }) {
            try { QuickUpdate.GiteeLocation(Mirror+"latest.txt",bad); throw new Exception("unsafe destination"); }
            catch (QuickUpdate.Failure ex) { Eq(ex.Message, "NETWORK", "reject redirect"); }
        }
        foreach (var origin in new[] { Git+"latest.txt", raw+"latest.txt", Mirror+"latest.txt?v=9.9.0" }) {
            try { QuickUpdate.GiteeLocation(origin,file); throw new Exception("unexpected redirect origin"); }
            catch (QuickUpdate.Failure ex) { Eq(ex.Message, "NETWORK", "reject other source or version"); }
        }
    }
    static void Downloads() {
        var map = new Dictionary<string, byte[]>();
        Eq(Reply(Download(Hash, Version), map), "ERROR NOTNEWER", "same version");
        Eq(Reply(Download(Hash, "0.32.0"), map), "ERROR NOTNEWER", "downgrade");
        Eq(Reply(Download(Hash, Local, "../other"), map), "ERROR ARGS", "source");
        Eq(Reply(Download("broken"), map), "ERROR ARGS", "hash syntax");
        Eq(Reply(Download(Hash), map), "ERROR NETWORK", "offline download");
        map[Git+Link] = new byte[4*1024*1024+1];
        Eq(Reply(Download(Hash), map), "ERROR PACKAGE", "over limit");
        map[Git+Link] = Bytes("Invalid");
        Eq(Reply(Download(Hash), map), "ERROR HASH", "wrong checksum");
        foreach (byte[] invalid in new[] { Bytes("Not a zip"), Zip("0.8.1"), Zip(Version,"2026.12.30"),
                Zip(exe:"../OrCADWheelZoom.exe"), Zip(extra:true), Zip(exe:"OrCADQuickTools.tcl"),
                Zip(header:"invalid"), Zip(header:"MZ"+new string('A',8*1024*1024)) }) {
            map[Git+Link] = invalid;
            Eq(Reply(Download(Digest(invalid)), map), "ERROR PACKAGE", "invalid payload");
        }
        Eq(Directory.Exists(Folder).ToString(), "False", "invalid packages not written");
        byte[] valid = Zip();
        map[Mirror+Link] = valid;
        string hash = Digest(valid);
        string expected = "SAVED " + Fields(hash,"github");
        var requests = new List<string>();
        Eq(Reply(Download(hash, Local, "gitee"), map, requests), "SAVED " + Fields(hash,"gitee"), "Gitee package");
        Eq(String.Join("|", requests), Mirror + Link, "no spare request for valid primary download");
        File.Delete(Target);
        Eq(Reply(Download(hash), map), expected, "alternate mirror");
        Eq(Digest(File.ReadAllBytes(Target)), hash, "disk readback");
        map.Clear();
        Eq(Reply(Download(hash), map), expected, "identical file reused offline");
        Eq(Reply(Download(Hash), map), "ERROR EXISTS", "different digest at same path");
        Eq(Digest(File.ReadAllBytes(Target)), hash, "different file preserved");
        Eq(Directory.GetFileSystemEntries(Folder).Length.ToString(), "1", "no extraction or stale parts");
    }
    public static int Main() {
        try {
            Feed();
            Redirects();
            Downloads();
            Console.WriteLine("PASS: " + checks + " offline updater checks");
            return 0;
        } catch (Exception e) { Console.Error.WriteLine("FAIL: " + e.Message); return 1; }
        finally {
            if (File.Exists(Target)) File.Delete(Target);
            if (Directory.Exists(Folder)) Directory.Delete(Folder);
        }
    }
}
