// Read-only, bounded transport for the Capture Tcl/Tk 8.4 client.
// Only the user-selected workbook/text file is opened. Never automate Excel,
// resolve an external relationship, extract an archive or evaluate a formula.
using System;
using System.IO;
using System.IO.Compression;
using System.Globalization;
using System.Collections.Generic;
using System.Text;
using System.Xml;

internal static class QuickBomReader
{
    const int MiB = 1048576;
    const int MaxColumns = 256, MaxRows = 30000, MaxCells = 220000;
    static readonly CultureInfo Invariant = CultureInfo.InvariantCulture;
    static readonly Encoding Utf8 = new UTF8Encoding(false, true);
    const string Hex = "0123456789abcdef";
    static void Check(bool ok) { if (!ok) throw new InvalidDataException(); }
    static void Limit(bool ok) { if (!ok) throw new LimitError(); }
    sealed class LimitError : Exception { }
    static string Encode(string text)
    {
        byte[] bytes = Utf8.GetBytes(text);
        Limit(bytes.Length <= 4 * MiB);
        char[] result = new char[2 * bytes.Length];
        int n = 0;
        foreach (byte b in bytes) { result[n++] = Hex[b >> 4]; result[n++] = Hex[b & 15]; }
        return new string(result);
    }
    static int Number(string str)
    {
        int n;
        Check(Int32.TryParse(str, NumberStyles.None, Invariant, out n));
        return n;
    }
    static byte[] Read(Stream source, long length, int max)
    {
        Limit(length >= 0 && length <= max);
        byte[] buf = new byte[(int)length];
        for (int p = 0; p < buf.Length; )
        {
            int n = source.Read(buf, p, buf.Length - p);
            Check(n > 0); p += n;
        }
        Check(source.ReadByte() == -1);
        return buf;
    }
    static XmlDocument Xml(ZipArchive zip, string name, int mb)
    {
        ZipArchiveEntry item = zip.GetEntry(name);
        Check(item != null);
        byte[] content;
        using (Stream source = item.Open()) { content = Read(source, item.Length, mb * MiB); }
        var opts = new XmlReaderSettings { XmlResolver = null, DtdProcessing = DtdProcessing.Prohibit,
            MaxCharactersInDocument = mb * MiB, MaxCharactersFromEntities = 4096 };
        var doc = new XmlDocument { XmlResolver = null, PreserveWhitespace = true };
        using (XmlReader reader = XmlReader.Create(new MemoryStream(content, false), opts)) doc.Load(reader);
        Check(doc.DocumentElement != null);
        return doc;
    }
    static IEnumerable<XmlElement> Children(XmlNode parent, string local)
    {
        if (parent == null) yield break;
        foreach (XmlNode n in parent.ChildNodes)
            if (n.NodeType == XmlNodeType.Element && n.LocalName == local && n.NamespaceURI == parent.NamespaceURI)
                yield return (XmlElement)n;
    }
    static XmlElement Child(XmlNode parent, string local)
    {
        foreach (XmlElement e in Children(parent, local)) return e;
        return null;
    }
    static string RichText(XmlElement elem)
    {
        if (elem == null) return "";
        var s = new StringBuilder();
        foreach (XmlNode n in elem.ChildNodes)
        {
            if (n.NamespaceURI != elem.NamespaceURI) continue;
            if (n.LocalName == "t") s.Append(n.InnerText);
            else if (n.LocalName == "r") foreach (var t in Children(n, "t")) s.Append(t.InnerText);
        }
        Limit(s.Length <= 32767);
        return s.ToString();
    }
    sealed class Sheet
    {
        internal string Name, Target;
    }
    static List<Sheet> Sheets(ZipArchive zip)
    {
        var book = Xml(zip, "xl/workbook.xml", 1).DocumentElement;
        var relationships = Xml(zip, "xl/_rels/workbook.xml.rels", 1).DocumentElement;
        Check(book.LocalName == "workbook" && relationships.LocalName == "Relationships");
        var links = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var r in Children(relationships, "Relationship"))
        {
            if (!r.GetAttribute("Type").EndsWith("/worksheet", StringComparison.Ordinal)) continue;
            string id = r.GetAttribute("Id");
            string path = r.GetAttribute("Target");
            Check(!links.ContainsKey(id) && id != "" && (r.GetAttribute("TargetMode") == "" ||
                r.GetAttribute("TargetMode") == "Internal"));
            if (path.StartsWith("/", StringComparison.Ordinal)) path = path.Substring(1);
            else path = "xl/" + path;
            Check(path.StartsWith("xl/worksheets/", StringComparison.Ordinal) &&
                path.EndsWith(".xml", StringComparison.Ordinal) && !path.Contains("..") &&
                path.IndexOfAny(new char[] { ':', '\\', '?', '#' }) < 0);
            links.Add(id, path);
        }
        var result = new List<Sheet>();
        foreach (var s in Children(Child(book, "sheets"), "sheet"))
        {
            if (s.GetAttribute("state") != "" && s.GetAttribute("state") != "visible") continue;
            string id = "";
            foreach (XmlAttribute a in s.Attributes)
                if (a.LocalName == "id" && a.NamespaceURI.EndsWith("/relationships", StringComparison.Ordinal)) id = a.Value;
            string path;
            if (!links.TryGetValue(id, out path)) continue; // e.g. chart sheets
            string label = s.GetAttribute("name");
            Check(label.Length > 0 && label.Length <= 100);
            result.Add(new Sheet { Name = label, Target = path });
            Limit(result.Count <= 128);
        }
        Check(result.Count > 0);
        return result;
    }
    static List<string> Strings(ZipArchive zip)
    {
        var shared = new List<string>();
        if (zip.GetEntry("xl/sharedStrings.xml") != null)
        {
            var root = Xml(zip, "xl/sharedStrings.xml", 12).DocumentElement;
            Check(root.LocalName == "sst");
            foreach (var e in Children(root, "si")) { Limit(shared.Count < MaxCells); shared.Add(RichText(e)); }
        }
        return shared;
    }
    // A numeric 123 in format "00000" means displayed part number 00123.
    // Complex formats may hide units or dates. Flag them for review instead.
    static List<int> Formats(ZipArchive zip)
    {
        var result = new List<int>();
        if (zip.GetEntry("xl/styles.xml") == null) return result;
        var styles = Xml(zip, "xl/styles.xml", 3).DocumentElement;
        var widths = new Dictionary<int, int>();
        foreach (var fmt in Children(Child(styles, "numFmts"), "numFmt"))
        {
            int id = Number(fmt.GetAttribute("numFmtId"));
            string mask = fmt.GetAttribute("formatCode");
            if (mask.Length > 0 && mask.Length <= 32 && mask.Trim('0') == "") widths[id] = mask.Length;
        }
        foreach (var xf in Children(Child(styles, "cellXfs"), "xf"))
        {
            int id = xf.HasAttribute("numFmtId") ? Number(xf.GetAttribute("numFmtId")) : 0;
            int width;
            if (!widths.TryGetValue(id, out width)) width = id == 0 || id == 1 || id == 49 ? 0 : -1;
            result.Add(width);
        }
        return result;
    }
    static string Value(XmlElement cell, List<string> shared, List<int> formats)
    {
        if (Child(cell, "f") != null) return "!formula";
        string type = cell.GetAttribute("t");
        if (type == "e") return "!error";
        if (type == "inlineStr") return Encode(RichText(Child(cell, "is")));
        XmlElement v = Child(cell, "v");
        if (v == null || v.InnerText.Length == 0) return "";
        string raw = v.InnerText;
        Limit(raw.Length <= 32767);
        if (type == "s")
        {
            int index = Number(raw);
            Check(index < shared.Count);
            return Encode(shared[index]);
        }
        if (type == "str") return Encode(raw);
        if (type != "" && type != "n") return "!format";
        if (cell.HasAttribute("s"))
        {
            int index = Number(cell.GetAttribute("s"));
            if (index >= formats.Count) return "!format";
            int width = formats[index];
            if (width < 0) return "!format";
            if (width > 0)
            {
                if (raw.EndsWith(".0", StringComparison.Ordinal)) raw = raw.Substring(0, raw.Length-2);
                foreach (char ch in raw) if (ch < '0' || ch > '9') return "!format";
                raw = raw.PadLeft(width, '0');
            }
        }
        return Encode(raw);
    }
    static int Column(string address, int row)
    {
        int col = 0, i = 0;
        while (i < address.Length && address[i] >= 'A' && address[i] <= 'Z')
        {
            col = col * 26 + address[i++] - 'A' + 1;
            Check(col <= 16384);
        }
        Check(col > 0 && i < address.Length && Number(address.Substring(i)) == row);
        return col;
    }
    static string Workbook(Stream f, int selected)
    {
        using (var zip = new ZipArchive(f, ZipArchiveMode.Read, true))
        {
            Limit(zip.Entries.Count <= 4096);
            var unique = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (ZipArchiveEntry e in zip.Entries) Check(unique.Add(e.FullName));
            var tabs = Sheets(zip);
            Check(selected >= -1 && selected < tabs.Count);
            var output = new StringBuilder("S");
            foreach (Sheet s in tabs) output.Append('\t').Append(Encode(s.Name));
            if (selected < 0) return output.ToString();
            var shared = Strings(zip);
            var formats = Formats(zip);
            var root = Xml(zip, tabs[selected].Target, 16).DocumentElement;
            XmlElement grid = Child(root, "sheetData");
            Check(root.LocalName == "worksheet" && grid != null);
            int last = 0, count = 0, total = 0;
            foreach (var r in Children(grid, "row"))
            {
                int n = r.HasAttribute("r") ? Number(r.GetAttribute("r")) : last + 1;
                Check(n > last && n <= 1048576); last = n;
                int prev = 0, written = 0;
                foreach (var c in Children(r, "c"))
                {
                    int col = c.HasAttribute("r") ? Column(c.GetAttribute("r"), n) : prev + 1;
                    Check(col > prev); prev = col;
                    string data = Value(c, shared, formats);
                    if (data == "") continue;
                    Limit(col <= MaxColumns);
                    if (written == 0)
                    {
                        Limit(++count <= MaxRows);
                        output.Append("\nR\t").Append(n.ToString(Invariant));
                    }
                    total += col - written;
                    Limit(total <= MaxCells && output.Length + col + data.Length <= 10 * MiB);
                    output.Append('\t', col - written).Append(data);
                    written = col;
                }
            }
            return output.ToString();
        }
    }
    static string Text(Stream f)
    {
        byte[] b = Read(f, f.Length, 3 * MiB);
        Encoding e = Utf8;
        int start = 0;
        if (b.Length >= 3 && b[0] == 239 && b[1] == 187 && b[2] == 191) start = 3;
        else if (b.Length >= 2 && ((b[0] == 255 && b[1] == 254) || (b[0] == 254 && b[1] == 255)))
        {
            start = 2; e = new UnicodeEncoding(b[0] == 254, false, true);
        }
        string text;
        try { text = e.GetString(b, start, b.Length - start); }
        catch (DecoderFallbackException)
        {
            if (start != 0) throw;
            text = Encoding.GetEncoding(936, EncoderFallback.ExceptionFallback,
                DecoderFallback.ExceptionFallback).GetString(b);
        }
        Check(text.IndexOf('\0') < 0);
        return "T\t" + Encode(text);
    }
    internal static string ReadFile(string path, int selected)
    {
        string ext = Path.GetExtension(path).ToLowerInvariant();
        if (ext != ".xlsx" && ext != ".csv" && ext != ".tsv" && ext != ".txt") return "E\tEXT";
        using (var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        {
            Limit(f.Length <= 32 * MiB);
            return ext == ".xlsx" ? Workbook(f, selected) : Text(f);
        }
    }
    internal static int Run(string[] args)
    {
        string output;
        try
        {
            int sheet;
            if (args.Length != 3 || !Int32.TryParse(args[2], NumberStyles.Integer, Invariant, out sheet)) return 2;
            output = ReadFile(args[1], sheet);
        }
        catch (LimitError) { output = "E\tLIMIT"; }
        catch (InvalidDataException) { output = "E\tDATA"; }
        catch (UnauthorizedAccessException) { output = "E\tFILE"; }
        catch (IOException) { output = "E\tFILE"; }
        catch (Exception) { output = "E\tDATA"; }
        Console.WriteLine("OQTBOM1\n" + output + "\nEND");
        return 0;
    }
}
