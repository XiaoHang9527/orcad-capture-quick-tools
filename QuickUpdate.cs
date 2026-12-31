// Probe and download only. No downloaded code is loaded or executed here.
// QuickUpgrade separately authenticates the release before installation.
using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

internal static class QuickUpdate
{
    internal const string GitHub = "https://raw.githubusercontent.com/XiaoHang9527/orcad-capture-quick-tools/main/downloads/";
    internal const string Gitee = "https://gitee.com/xiaohang_hw/orcad-capture-quick-tools/raw/main/downloads/";
    internal const int MaxZip = 4 * 1024 * 1024, MaxEntry = 8 * 1024 * 1024;
    internal const int ProbeBudgetMs = 8000, DownloadBudgetMs = 30000;
    const string Number = @"(?:0|[1-9][0-9]{0,5})";
    const string VersionPattern = Number + @"\." + Number + @"\." + Number;
    const string DatePattern = @"[0-9]{4}\.[0-9]{2}\.[0-9]{2}";
    const string HashPattern = "[0-9a-fA-F]{64}";
    static readonly Encoding Utf8 = new UTF8Encoding(false, true);

    internal sealed class Failure : Exception
    {
        internal Failure(string code) : base(code) {}
    }

    internal sealed class Release
    {
        internal readonly Version Version;
        internal readonly string Date, Hash, Source;
        internal Release(string version, string date, string hash, string source)
        {
            DateTime parsed;
            Version = ParseVersion(version);
            if (!Regex.IsMatch(date, @"\A" + DatePattern + @"\z") ||
                !DateTime.TryParseExact(date, "yyyy.MM.dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out parsed) ||
                !Regex.IsMatch(hash, @"\A" + HashPattern + @"\z") || (source != "github" && source != "gitee"))
                throw new Failure("ARGS");
            Date = date;
            Hash = hash.ToLowerInvariant();
            Source = source;
        }
        internal string Fields { get { return Version + " " + Date + " " + Hash + " " + Source; } }
    }

    internal static Version ParseVersion(string s)
    {
        if (!Regex.IsMatch(s, @"\A" + VersionPattern + @"\z")) throw new Failure("ARGS");
        return new Version(s);
    }
    internal static string Root(string source) { return source == "github" ? GitHub : Gitee; }
    static string ZipName(string date) { return "OrCADQuickTools-" + date + "-runtime.zip"; }

    internal static int RequestBudgetMs(int limit) { return limit > 65536 ? DownloadBudgetMs : ProbeBudgetMs; }

    // Read the actual stream under a hard size cap even without Content-Length.
    internal static byte[] Read(Stream stream, int limit, Stopwatch elapsed, int budgetMs = ProbeBudgetMs)
    {
        using (var body = new MemoryStream()) {
            byte[] buffer = new byte[16384];
            int n;
            while ((n = stream.Read(buffer, 0, buffer.Length)) != 0) {
                if (elapsed != null && elapsed.ElapsedMilliseconds > budgetMs) throw new Failure("NETWORK");
                if (body.Length + n > limit) throw new InvalidDataException();
                body.Write(buffer, 0, n);
            }
            return body.ToArray();
        }
    }

    // Gitee raw files use a single signed redirect. A metadata file cannot
    // supply a host, change the requested file or start a redirect chain.
    internal static Uri GiteeLocation(string url, string location)
    {
        Uri target;
        if (!url.StartsWith(Gitee, StringComparison.Ordinal) ||
            !Uri.TryCreate(location, UriKind.Absolute, out target) ||
            target.Scheme != Uri.UriSchemeHttps || !target.IsDefaultPort ||
            !String.Equals(target.Host, "raw.giteeusercontent.com", StringComparison.OrdinalIgnoreCase) ||
            target.UserInfo.Length != 0 || target.Fragment.Length != 0)
            throw new Failure("NETWORK");
        var original = new Uri(url);
        string version = original.Query.TrimStart('?');
        string[] parts = target.Query.TrimStart('?').Split('&');
        if (target.AbsolutePath != original.AbsolutePath || parts.Length != (version.Length == 0 ? 1 : 2) ||
            (version.Length != 0 && Array.IndexOf(parts, version) < 0) ||
            !Array.Exists(parts, part => part.StartsWith("signature=", StringComparison.Ordinal) && part.Length > 10))
            throw new Failure("NETWORK");
        return target;
    }

    // Only a real 404 permits the legacy README fallback. A raw file and
    // its optional Gitee redirect share a single request time budget.
    internal static byte[] Fetch(string url, int limit)
    {
        int budgetMs = RequestBudgetMs(limit);
        var elapsed = Stopwatch.StartNew();
        var address = new Uri(url);
        for (int hop = 0; hop < 2; hop++) {
            Uri next;
            byte[] body = FetchOnce(address, limit, elapsed, budgetMs, out next);
            if (next == null) return body;
            address = next;
        }
        throw new Failure("NETWORK");
    }
    static byte[] FetchOnce(Uri address, int limit, Stopwatch elapsed, int budgetMs, out Uri next)
    {
        next = null;
        var request = (HttpWebRequest)WebRequest.Create(address);
        request.AllowAutoRedirect = false;
        int remaining = budgetMs - (int)elapsed.ElapsedMilliseconds;
        if (remaining <= 0) throw new Failure("NETWORK");
        request.Timeout = Math.Min(limit > 65536 ? 10000 : 5500, remaining);
        request.ReadWriteTimeout = Math.Min(limit > 65536 ? 15000 : 4000, remaining);
        request.UserAgent = "OrCADQuickTools-Updater";
        request.CachePolicy = new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
        try {
            using (var response = (HttpWebResponse)request.GetResponse()) {
                if (response.StatusCode == HttpStatusCode.Found) {
                    next = GiteeLocation(address.AbsoluteUri, response.Headers[HttpResponseHeader.Location]);
                    return null;
                }
                if (response.StatusCode != HttpStatusCode.OK) throw new Failure("NETWORK");
                if (response.ContentLength > limit) throw new InvalidDataException();
                using (var stream = response.GetResponseStream()) return Read(stream, limit, elapsed, budgetMs);
            }
        } catch (WebException ex) {
            using (var response = ex.Response as HttpWebResponse) {
                if (response != null && response.StatusCode == HttpStatusCode.NotFound) return null;
            }
            throw new Failure("NETWORK");
        }
    }

    // The injected reader is used only by the offline test executable.
    static byte[] Get(Func<string, int, byte[]> fetch, string url, int limit)
    {
        byte[] data = fetch(url, limit);
        if (data != null && data.Length > limit) throw new InvalidDataException();
        return data;
    }
    static string Text(byte[] data)
    {
        if (data == null) throw new Failure("MANIFEST");
        return Utf8.GetString(data);
    }
    static Release Probe(string source, Func<string, int, byte[]> fetch)
    {
        string root = Root(source);
        byte[] manifest = Get(fetch, root + "latest.txt", 256);
        if (manifest != null) {
            Match m = Regex.Match(Text(manifest), @"\AOQT1 (" + VersionPattern + ") (" + DatePattern +
                ") (" + HashPattern + @")(?:\r?\n)?\z");
            if (!m.Success) throw new Failure("MANIFEST");
            return new Release(m.Groups[1].Value, m.Groups[2].Value, m.Groups[3].Value, source);
        }
        string doc = Text(Get(fetch, root + "README.md", 65536)).TrimStart('\uFEFF');
        if (!doc.StartsWith("# ", StringComparison.Ordinal) || Regex.IsMatch(doc, @"(?i)<(!doctype|html|script)\b"))
            throw new Failure("MANIFEST");
        MatchCollection links = Regex.Matches(doc, @"\[[^\]\r\n]{1,100}\]\(" + Regex.Escape(root) +
            @"OrCADQuickTools-(" + DatePattern + @")-runtime\.zip\?v=(" + VersionPattern + @")\)");
        if (links.Count != 1) throw new Failure("MANIFEST");
        string date = links[0].Groups[1].Value, version = links[0].Groups[2].Value;
        string name = ZipName(date);
        string sum = Text(Get(fetch, root + name + ".sha256", 256));
        Match row = Regex.Match(sum, @"\A(" + HashPattern + ")  " + Regex.Escape(name) + @"(?:\r?\n)?\z");
        if (!row.Success) throw new Failure("MANIFEST");
        return new Release(version, date, row.Groups[1].Value, source);
    }

    static Release Latest(Func<string, int, byte[]> fetch)
    {
        // A valid Gitee record is authoritative, including an older or equal
        // version. Only contact the backup if the entire primary probe fails.
        bool invalid = false;
        foreach (string source in new[] { "gitee", "github" }) {
            try { return Probe(source, fetch); }
            catch (WebException) { }
            catch (IOException) { }
            catch (Failure ex) { if (ex.Message != "NETWORK") invalid = true; }
            catch (InvalidDataException) { invalid = true; }
            catch (DecoderFallbackException) { invalid = true; }
        }
        throw new Failure(invalid ? "MANIFEST" : "NETWORK");
    }

    internal static string Digest(byte[] bytes)
    {
        using (var algorithm = SHA256.Create())
            return BitConverter.ToString(algorithm.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
    }
    internal static byte[] Entry(ZipArchive zip, string name)
    {
        ZipArchiveEntry item = zip.GetEntry(name);
        if (item == null || item.Length <= 0 || item.Length > MaxEntry) throw new InvalidDataException();
        using (Stream input = item.Open()) {
            byte[] bytes = Read(input, MaxEntry, null);
            if (bytes.Length != item.Length) throw new InvalidDataException();
            return bytes;
        }
    }
    internal static void Validate(byte[] bytes, Release release)
    {
        try {
            using (var zip = new ZipArchive(new MemoryStream(bytes, false), ZipArchiveMode.Read)) {
                if (zip.Entries.Count != 2) throw new InvalidDataException();
                byte[] tcl = Entry(zip, "OrCADQuickTools.tcl"), exe = Entry(zip, "OrCADWheelZoom.exe");
                string header = Encoding.ASCII.GetString(tcl, 0, Math.Min(tcl.Length, 16384));
                string version = "namespace eval ::QuickToolsHelp { variable ToolsVersion " + release.Version + " }";
                string date = "namespace eval ::QuickToolsHelp { variable ReleaseVersion " + release.Date + " }";
                string[] lines = header.Replace("\r\n", "\n").Split('\n');
                if (Array.IndexOf(lines, version) < 0 || Array.IndexOf(lines, date) < 0 ||
                    exe.Length < 2 || exe[0] != 'M' || exe[1] != 'Z') throw new InvalidDataException();
            }
        } catch (Exception) { throw new Failure("PACKAGE"); }
    }

    internal static string ZipPath(Release release, string folder)
    {
        return Path.Combine(folder, "OrCADQuickTools-v" + release.Version + "-" + release.Date + "-runtime.zip");
    }

    internal static void Save(Release release, Func<string, int, byte[]> fetch, string folder)
    {
        string path = ZipPath(release, folder);
        if (File.Exists(path)) {
            byte[] existing;
            using (var file = File.OpenRead(path)) {
                if (file.Length > MaxZip) throw new Failure("EXISTS");
                existing = Read(file, MaxZip, null);
            }
            if (Digest(existing) != release.Hash) throw new Failure("EXISTS");
            Validate(existing, release);
            return;
        }
        string error = "NETWORK";
        byte[] data = null;
        foreach (string source in new[] { release.Source, release.Source == "github" ? "gitee" : "github" }) {
            try {
                byte[] candidate = Get(fetch, Root(source) + ZipName(release.Date) + "?v=" + release.Version, MaxZip);
                if (candidate == null) continue;
                if (Digest(candidate) != release.Hash) { error = "HASH"; continue; }
                data = candidate;
                break;
            } catch (InvalidDataException) { error = "PACKAGE"; }
              catch (WebException) { }
              catch (IOException) { }
              catch (Failure) { }
        }
        if (data == null) throw new Failure(error);
        Validate(data, release);
        Directory.CreateDirectory(folder);
        string temp = Path.Combine(folder, Guid.NewGuid().ToString("N") + ".part");
        bool created = false;
        try {
            using (var file = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                created = true;
                file.Write(data, 0, data.Length);
            }
            File.Move(temp, path);
            created = false;
        } finally { if (created) File.Delete(temp); }
    }

    internal static string Execute(string[] args, Func<string, int, byte[]> fetch, string folder)
    {
        try {
            if (args.Length == 2 && args[0] == "--quick-check") {
                ParseVersion(args[1]);
                return "OK " + Latest(fetch).Fields;
            }
            if (args.Length != 6 || args[0] != "--quick-download") throw new Failure("ARGS");
            var release = new Release(args[2], args[3], args[4], args[5]);
            if (release.Version <= ParseVersion(args[1])) throw new Failure("NOTNEWER");
            if (String.IsNullOrEmpty(folder)) throw new Failure("IO");
            Save(release, fetch, folder);
            return "SAVED " + release.Fields;
        } catch (Failure ex) { return "ERROR " + ex.Message; }
          catch (Exception) { return "ERROR IO"; }
    }

    internal static int Run(string[] args)
    {
        string reply;
        try {
            // Framework v4 hosts may default to TLS 1.0. This process is
            // dedicated to this request and uses normal certificate checks.
            ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;
            string root = Environment.GetEnvironmentVariable("LOCALAPPDATA");
            string folder = String.IsNullOrEmpty(root) || !Path.IsPathRooted(root)
                ? null : Path.Combine(root, "OrCADQuickTools", "downloads");
            reply = Execute(args, Fetch, folder);
        } catch (Exception) { reply = "ERROR NETWORK"; }
        Console.WriteLine(reply);
        return 0;
    }
}
