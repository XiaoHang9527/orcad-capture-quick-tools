// Offline fixtures, no COM or real workbooks.
using System;
using System.IO;
using System.IO.Compression;
using System.Text;

internal static class BomReaderTests
{
    static int checks;
    static void Check(bool passed, string label)
    {
        if (!passed) throw new Exception(label);
        ++checks;
    }
    static void Part(ZipArchive z, string name, string text)
    {
        using (var w = new StreamWriter(z.CreateEntry(name).Open(), new UTF8Encoding(false))) w.Write(text);
    }
    static void Workbook(string path, string body, string target, string prefix, bool duplicate)
    {
        const string link = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
        const string ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
        using (var f = new FileStream(path, FileMode.Create))
        using (var z = new ZipArchive(f, ZipArchiveMode.Create))
        {
            Part(z,"xl/workbook.xml","<workbook xmlns='" + ns + "' xmlns:r='" + link +
                "'><sheets><sheet name='BOM' r:id='rId1'/><sheet name='Ignored' r:id='rId2' state='hidden'/></sheets></workbook>");
            Part(z,"xl/_rels/workbook.xml.rels","<Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'>" +
                "<Relationship Id='rId1' Type='" + link + "/worksheet' Target='" + target + "'/></Relationships>");
            Part(z,"xl/sharedStrings.xml","<sst xmlns='" + ns + "'><si><r><t>R</t></r><r><t>001</t></r><rPh><t>ignored</t></rPh></si></sst>");
            Part(z,"xl/styles.xml","<styleSheet xmlns='" + ns + "'><numFmts><numFmt numFmtId='167' formatCode='00000'/></numFmts>" +
                "<cellXfs><xf numFmtId='0'/><xf numFmtId='167'/><xf numFmtId='14'/></cellXfs></styleSheet>");
            Part(z,"xl/worksheets/sheet1.xml",prefix + "<worksheet xmlns='" + ns + "'><sheetData>" + body + "</sheetData></worksheet>");
            if (duplicate) Part(z,"xl/worksheets/sheet1.xml","ignored");
        }
    }
    static bool Reject(string path, int id)
    {
        try { QuickBomReader.ReadFile(path, id); return false; }
        catch (Exception) { return true; }
    }
    public static int Main(string[] args)
    {
        string path = Path.Combine(args[0], "input.xlsx");
        const string target = "worksheets/sheet1.xml";
        const string body = "<row r='9'><c r='A9' t='s'><v>0</v></c><c r='C9' s='1'><v>42</v></c>" +
            "<c r='D9'><f>1+1</f><v>2</v></c><c r='E9' t='e'><v>#REF!</v></c><c r='F9' s='2'><v>90</v></c>" +
            "<c r='G9' t='inlineStr'><is><t>001A</t></is></c><c r='H9' t='str'><v>=2</v></c></row>";
        Workbook(path,body,target,"",false);
        byte[] before = File.ReadAllBytes(path);
        string response = QuickBomReader.ReadFile(path,0);
        Check(response=="S\t424f4d\nR\t9\t52303031\t\t3030303432\t!formula\t!error\t!format\t30303141\t3d32","Values / shared / sparse");
        Check(QuickBomReader.ReadFile(path,-1)=="S\t424f4d","Only visible sheets");
        Check(Reject(path,1) && Reject(path,-2),"Bad indexes");
        Check(Convert.ToBase64String(before)==Convert.ToBase64String(File.ReadAllBytes(path)),"Input changed");
        Workbook(path,body,"/xl/" + target,"",false);
        Check(QuickBomReader.ReadFile(path,0)==response,"Absolute OPC target");
        foreach (string value in new [] { "../outside.xml", "worksheets/../../other.xml", "https://example.invalid/test.xml", "not-a-sheet.xml" }) {
            Workbook(path,body,value,"",false);
            Check(Reject(path,0),"Unexpected relationship");
        }
        Workbook(path,body,target,"<!DOCTYPE worksheet>",false);
        Check(Reject(path,0),"DOCTYPE");
        Workbook(path,body,target,"",true);
        Check(Reject(path,0),"Duplicate entries");
        foreach (string bad in new [] { "<row><c t='s'><v>88</v></c></row>", "<row r='2'/><row r='1'/>",
            "<row><c r='A2'><v>1</v></c></row>", "<row><c r='C1'/><c r='C1'/></row>",
            "<row><c r='ZZ1'><v>10</v></c></row>", "<row><c t='str'><v>" + new string('X',32768) + "</v></c></row>" }) {
            Workbook(path,bad,target,"",false); Check(Reject(path,0),"Invalid cell accepted");
        }
        File.WriteAllText(path,"not xml");
        Check(Reject(path,0),"Not a zip");
        Check(QuickBomReader.ReadFile("example.xls",0)=="E\tEXT","Unsupported extension");
        string text = Path.Combine(args[0], "example.tsv");
        foreach (Encoding enc in new Encoding[] { Encoding.UTF8, Encoding.Unicode, Encoding.BigEndianUnicode, Encoding.GetEncoding(936) }) {
            File.WriteAllText(text,"\u4f4d\u53f7\t00123",enc);
            Check(QuickBomReader.ReadFile(text,0)=="T\te4bd8de58fb7093030313233","UTF8 / UTF16 / GBK");
        }
        File.WriteAllBytes(text,new byte[] {65,0,65});
        Check(Reject(text,0),"Binary text");
        using (var f = new FileStream(text, FileMode.Create)) f.SetLength(4*1024*1024);
        Check(Reject(text,0),"Large file");
        Console.WriteLine("BOM reader PASS: {0} assertions",checks);
        return 0;
    }
}
