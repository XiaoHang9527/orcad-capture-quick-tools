# Pure Tcl 8.4-compatible Open XML workbook writer for Capture 16.6 and 17.4.
# No Excel, WPS automation, PowerShell, external process, or Tcl package is required.

# Legacy standalone scripts can redefine both WriteWorkbook and BuildSheet
# in ::OrCADPinNetXlsx at any point during autoload. Keep the entire writer
# private to Quick Tools, including ZIP, XML and CRC helpers.
namespace eval ::OrCADQuickTools::PinNetXlsx {}

proc ::OrCADQuickTools::PinNetXlsx::Byte {pValue} {
    set lByte [expr {$pValue & 0xff}]
    if {$lByte > 127} {
        set lByte [expr {$lByte - 256}]
    }
    return [binary format c $lByte]
}

proc ::OrCADQuickTools::PinNetXlsx::LE16 {pValue} {
    return "[::OrCADQuickTools::PinNetXlsx::Byte $pValue][::OrCADQuickTools::PinNetXlsx::Byte [expr {$pValue >> 8}]]"
}

proc ::OrCADQuickTools::PinNetXlsx::LE32 {pValue} {
    return "[::OrCADQuickTools::PinNetXlsx::Byte $pValue][::OrCADQuickTools::PinNetXlsx::Byte [expr {$pValue >> 8}]][::OrCADQuickTools::PinNetXlsx::Byte [expr {$pValue >> 16}]][::OrCADQuickTools::PinNetXlsx::Byte [expr {$pValue >> 24}]]"
}

proc ::OrCADQuickTools::PinNetXlsx::CRC32 {pData} {
    if {[llength [info commands ::zlib]]} {
        return [expr {[::zlib crc32 $pData] & 0xffffffff}]
    }
    variable CrcTable
    if {![info exists CrcTable]} {
        set lTable {}
        for {set lIndex 0} {$lIndex < 256} {incr lIndex} {
            set lEntry $lIndex
            for {set lBit 0} {$lBit < 8} {incr lBit} {
                set lEntry [expr {($lEntry >> 1) ^ (($lEntry & 1) ? 0xedb88320 : 0)}]
            }
            lappend lTable $lEntry
        }
        set CrcTable $lTable
    }
    set lCrc 0xffffffff
    set lLength [string length $pData]
    for {set lOffset 0} {$lOffset < $lLength} {incr lOffset 65536} {
        binary scan [string range $pData $lOffset [expr {$lOffset + 65535}]] c* lBytes
        foreach lByte $lBytes {
            set lCrc [expr {($lCrc >> 8) ^ [lindex $CrcTable [expr {($lCrc ^ $lByte) & 0xff}]]}]
        }
    }
    return [expr {($lCrc ^ 0xffffffff) & 0xffffffff}]
}

proc ::OrCADQuickTools::PinNetXlsx::DosDateTime {} {
    set lNow [clock seconds]
    scan [clock format $lNow -format "%Y %m %d %H %M %S"] \
        "%d %d %d %d %d %d" lYear lMonth lDay lHour lMinute lSecond
    if {$lYear < 1980} {
        set lYear 1980
    }
    set lDosDate [expr {(($lYear - 1980) << 9) | ($lMonth << 5) | $lDay}]
    set lDosTime [expr {($lHour << 11) | ($lMinute << 5) | ($lSecond / 2)}]
    return [list $lDosDate $lDosTime]
}

proc ::OrCADQuickTools::PinNetXlsx::WriteZip {pOutputFile pEntries} {
    foreach {lDosDate lDosTime} [::OrCADQuickTools::PinNetXlsx::DosDateTime] break
    set lLocalData ""
    set lCentralData ""
    set lOffset 0
    set lEntryCount 0

    foreach lEntry $pEntries {
        set lPath [lindex $lEntry 0]
        set lText [lindex $lEntry 1]
        set lNameBytes [encoding convertto utf-8 $lPath]
        set lDataBytes [encoding convertto utf-8 $lText]
        set lNameLength [string length $lNameBytes]
        set lDataLength [string length $lDataBytes]
        set lCrc [::OrCADQuickTools::PinNetXlsx::CRC32 $lDataBytes]
        set lMethod 0
        set lPayload $lDataBytes
        if {$lDataLength >= 1024 && [llength [info commands ::zlib]]} {
            set lDeflated [::zlib deflate $lDataBytes 3]
            if {[string length $lDeflated] < $lDataLength} {
                set lMethod 8
                set lPayload $lDeflated
            }
        }
        set lPayloadLength [string length $lPayload]

        set lLocalHeader ""
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE32 0x04034b50]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 20]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 0x0800]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lMethod]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lDosTime]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lDosDate]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lCrc]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lPayloadLength]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lDataLength]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lNameLength]
        append lLocalHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lLocalHeader $lNameBytes

        set lCentralHeader ""
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 0x02014b50]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 20]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 20]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0x0800]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lMethod]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lDosTime]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lDosDate]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lCrc]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lPayloadLength]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lDataLength]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 $lNameLength]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE16 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 0]
        append lCentralHeader [::OrCADQuickTools::PinNetXlsx::LE32 $lOffset]
        append lCentralHeader $lNameBytes

        append lLocalData $lLocalHeader $lPayload
        append lCentralData $lCentralHeader
        incr lOffset [expr {[string length $lLocalHeader] + $lPayloadLength}]
        incr lEntryCount
    }

    set lEndRecord ""
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE32 0x06054b50]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 0]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 0]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 $lEntryCount]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 $lEntryCount]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE32 [string length $lCentralData]]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE32 $lOffset]
    append lEndRecord [::OrCADQuickTools::PinNetXlsx::LE16 0]

    set lChannel ""
    set lResult [catch {
        set lChannel [open $pOutputFile "w"]
        fconfigure $lChannel -translation binary -encoding binary
        puts -nonewline $lChannel $lLocalData
        puts -nonewline $lChannel $lCentralData
        puts -nonewline $lChannel $lEndRecord
        close $lChannel
        set lChannel ""
    } lMessage]
    if {$lChannel != ""} {
        catch {close $lChannel}
    }
    if {$lResult != 0} {
        error $lMessage
    }
}

proc ::OrCADQuickTools::PinNetXlsx::XmlEscape {pValue} {
    set lValue $pValue
    regsub -all {[\x00-\x08\x0b\x0c\x0e-\x1f]} $lValue {} lValue
    return [string map [list & &amp\; < &lt\; > &gt\; \" &quot\; ' &apos\;] $lValue]
}

proc ::OrCADQuickTools::PinNetXlsx::InlineCell {pReference pValue pStyle} {
    if {[string length $pValue] > 32767} {
        error "\u5355\u5143\u683C $pReference \u7684\u6587\u672C\u8D85\u8FC7 XLSX \u7684 32767 \u4E2A\u5B57\u7B26\u4E0A\u9650\u3002"
    }
    # Escape the leading underscore of literal SpreadsheetML escape sequences.
    # Numeric XML entities and SpreadsheetML escapes are separate layers.
    regsub -all {_(?=x[0-9A-Fa-f]{4}_)} $pValue {_x005F_} lValue
    set lValue [::OrCADQuickTools::PinNetXlsx::XmlEscape $lValue]
    return "<c r=\"$pReference\" s=\"$pStyle\" t=\"inlineStr\"><is><t xml:space=\"preserve\">$lValue</t></is></c>"
}

proc ::OrCADQuickTools::PinNetXlsx::BuildSheet {pRows {pTitle {Selected Part Pin-Net Table}}} {
    array set lGroupIndex {}
    array set lGroupRows {}
    array set lGroupInfo {}
    set lGroupCount 0

    foreach lRow $pRows {
        if {[llength $lRow] < 7 || [llength $lRow] > 8} {
            error "\u5F15\u811A\u6570\u636E\u683C\u5F0F\u9519\u8BEF\u3002\u6BCF\u884C\u9700\u8981 7 \u5217\uFF0C\u7B2C 8 \u5217\u53EF\u586B\u5199\u5668\u4EF6\u5355\u5143\u6807\u8BC6\u3002"
        }
        set lInfo [lrange $lRow 0 2]
        set lKey [list $lInfo [lindex $lRow 7]]
        if {![info exists lGroupIndex($lKey)]} {
            set lIndex $lGroupCount
            set lGroupIndex($lKey) $lIndex
            set lGroupRows($lIndex) {}
            set lGroupInfo($lIndex) $lInfo
            incr lGroupCount
        } else {
            set lIndex $lGroupIndex($lKey)
        }
        lappend lGroupRows($lIndex) $lRow
    }

    set lPinCount [llength $pRows]
    set lLastRow [expr {$lPinCount + (3 * $lGroupCount) + 2}]
    if {$lLastRow > 1048576} {error "\u5BFC\u51FA\u6570\u636E\u8D85\u8FC7 XLSX \u5DE5\u4F5C\u8868\u7684 1048576 \u884C\u4E0A\u9650\uFF0C\u8BF7\u7F29\u5C0F\u5BFC\u51FA\u8303\u56F4\u3002"}
    set lExportedAt [clock format [clock seconds] -format "%Y-%m-%d %H:%M:%S"]
    set lHeaders [list "Pin Number" "Pin Name" "Net Name" "Connection"]
    set lColumns [list A B C D]

    set lSheet {<?xml version="1.0" encoding="UTF-8" standalone="yes"?>}
    append lSheet {<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">}
    append lSheet "<dimension ref=\"A1:F$lLastRow\"/>"
    set lFrozenRows 2
    if {$lGroupCount == 1} {set lFrozenRows 5}
    set lFirstScrollRow [expr {$lFrozenRows + 1}]
    append lSheet "<sheetViews><sheetView showGridLines=\"0\" workbookViewId=\"0\"><pane ySplit=\"$lFrozenRows\" topLeftCell=\"A$lFirstScrollRow\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A$lFirstScrollRow\" sqref=\"A$lFirstScrollRow\"/></sheetView></sheetViews>"
    append lSheet {<sheetFormatPr defaultRowHeight="15"/>}
    append lSheet {<cols><col min="1" max="1" width="14" customWidth="1"/><col min="2" max="2" width="58" customWidth="1"/><col min="3" max="3" width="38" customWidth="1"/><col min="4" max="4" width="15" customWidth="1"/><col min="5" max="5" width="12" customWidth="1"/><col min="6" max="6" width="28" customWidth="1"/></cols>}
    append lSheet {<sheetData>}
    append lSheet {<row r="1" ht="24" customHeight="1">}
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell A1 $pTitle 1]
    append lSheet {</row>}
    append lSheet {<row r="2">}
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell A2 Exported 2]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell B2 $lExportedAt 5]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell C2 Parts 2]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell D2 $lGroupCount 3]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell E2 Pins 2]
    append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell F2 $lPinCount 3]
    append lSheet {</row>}

    set lSectionRow 4
    for {set lGroup 0} {$lGroup < $lGroupCount} {incr lGroup} {
        set lInfo $lGroupInfo($lGroup)
        append lSheet "<row r=\"$lSectionRow\" ht=\"20\" customHeight=\"1\">"
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "A$lSectionRow" Page 9]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "B$lSectionRow" [lindex $lInfo 0] 10]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "C$lSectionRow" Reference 9]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "D$lSectionRow" [lindex $lInfo 1] 10]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "E$lSectionRow" Value 9]
        append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell "F$lSectionRow" [lindex $lInfo 2] 10]
        append lSheet {</row>}

        set lHeaderRow [expr {$lSectionRow + 1}]
        append lSheet "<row r=\"$lHeaderRow\" ht=\"20\" customHeight=\"1\">"
        for {set lColumn 0} {$lColumn < 4} {incr lColumn} {
            set lReference "[lindex $lColumns $lColumn]$lHeaderRow"
            append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell $lReference [lindex $lHeaders $lColumn] 4]
        }
        append lSheet {</row>}

        # Keep the selected-part order, but sort each part's pins naturally by
        # pin number (for example: 1, 2, 3, 10, 11 instead of 1, 10, 11, 2).
        set lPartRows [lsort -dictionary -index 3 $lGroupRows($lGroup)]
        for {set lRowIndex 0} {$lRowIndex < [llength $lPartRows]} {incr lRowIndex} {
            set lExcelRow [expr {$lHeaderRow + $lRowIndex + 1}]
            if {$lRowIndex % 2 == 0} {
                set lBodyStyle 6
                set lWarningStyle 8
            } else {
                set lBodyStyle 5
                set lWarningStyle 7
            }
            set lRow [lindex $lPartRows $lRowIndex]
            append lSheet "<row r=\"$lExcelRow\">"
            for {set lColumn 0} {$lColumn < 4} {incr lColumn} {
                set lValue [lindex $lRow [expr {$lColumn + 3}]]
                set lStyle $lBodyStyle
                if {$lColumn == 3 && [string equal $lValue "Unconnected"]} {
                    set lStyle $lWarningStyle
                }
                set lReference "[lindex $lColumns $lColumn]$lExcelRow"
                append lSheet [::OrCADQuickTools::PinNetXlsx::InlineCell $lReference $lValue $lStyle]
            }
            append lSheet {</row>}
        }
        set lSectionRow [expr {$lHeaderRow + [llength $lPartRows] + 2}]
    }

    append lSheet {</sheetData>}
    if {$lGroupCount == 1} {
        append lSheet "<autoFilter ref=\"A5:D$lLastRow\"/>"
    }
    append lSheet {<mergeCells count="1"><mergeCell ref="A1:F1"/></mergeCells>}
    append lSheet {<pageMargins left="0.3" right="0.3" top="0.5" bottom="0.5" header="0.2" footer="0.2"/>}
    append lSheet {</worksheet>}
    return $lSheet
}

proc ::OrCADQuickTools::PinNetXlsx::WriteWorkbook {pOutputFile pRows {pTitle {Selected Part Pin-Net Table}}} {
    if {[llength $pRows] == 0} {
        error "\u6CA1\u6709\u53EF\u5BFC\u51FA\u7684\u5F15\u811A\u6570\u636E\u3002"
    }
    return [WriteSheet $pOutputFile [BuildSheet $pRows $pTitle] $pTitle "Pin Net"]
}

proc ::OrCADQuickTools::PinNetXlsx::WriteSheet {pOutputFile lSheetXml pTitle tab} {
    set lOutputDirectory [file dirname $pOutputFile]
    if {![file isdirectory $lOutputDirectory]} {
        error "\u4FDD\u5B58\u76EE\u5F55\u4E0D\u5B58\u5728\uFF1A$lOutputDirectory"
    }
    if {[file isdirectory $pOutputFile]} {error "\u6240\u9009\u8DEF\u5F84\u662F\u6587\u4EF6\u5939\uFF0C\u8BF7\u6307\u5B9A\u6587\u4EF6\u540D\u3002\n$pOutputFile"}

    set lCreatedUtc [clock format [clock seconds] -gmt true -format "%Y-%m-%dT%H:%M:%SZ"]

    set lContentTypes {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/><Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/></Types>}
    set lRootRels {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/></Relationships>}
    set lWorkbook {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><bookViews><workbookView xWindow="0" yWindow="0" windowWidth="24000" windowHeight="12000"/></bookViews><sheets><sheet name="Pin Net" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>}
    set lWorkbookRels {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>}
    set lStyles {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="6"><font><sz val="10"/><name val="Arial"/><family val="2"/></font><font><b/><sz val="14"/><name val="Arial"/><family val="2"/></font><font><color rgb="FF666666"/><sz val="10"/><name val="Arial"/><family val="2"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="10"/><name val="Arial"/><family val="2"/></font><font><b/><color rgb="FFC00000"/><sz val="10"/><name val="Arial"/><family val="2"/></font><font><b/><color rgb="FF1F4E78"/><sz val="10"/><name val="Arial"/><family val="2"/></font></fonts><fills count="4"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF4472C4"/><bgColor indexed="64"/></patternFill></fill><fill><patternFill patternType="solid"><fgColor rgb="FFD9E2F3"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border><border><left style="thin"><color rgb="FFD9E2F3"/></left><right style="thin"><color rgb="FFD9E2F3"/></right><top style="thin"><color rgb="FFD9E2F3"/></top><bottom style="thin"><color rgb="FFD9E2F3"/></bottom><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="11"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="49" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf><xf numFmtId="49" fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf><xf numFmtId="49" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="0" fillId="3" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="4" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="4" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="5" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf><xf numFmtId="49" fontId="0" fillId="3" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles><dxfs count="0"/></styleSheet>}
    set lApp {<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><Application>OrCAD Quick Tools</Application><DocSecurity>0</DocSecurity><ScaleCrop>false</ScaleCrop><HeadingPairs><vt:vector size="2" baseType="variant"><vt:variant><vt:lpstr>Worksheets</vt:lpstr></vt:variant><vt:variant><vt:i4>1</vt:i4></vt:variant></vt:vector></HeadingPairs><TitlesOfParts><vt:vector size="1" baseType="lpstr"><vt:lpstr>Pin Net</vt:lpstr></vt:vector></TitlesOfParts><Company></Company><LinksUpToDate>false</LinksUpToDate><SharedDoc>false</SharedDoc><HyperlinksChanged>false</HyperlinksChanged><AppVersion>1.0</AppVersion></Properties>}
    set lCore "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:dcmitype=\"http://purl.org/dc/dcmitype/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><dc:title>Selected Part Pin-Net Table</dc:title><dc:creator>OrCAD Quick Tools</dc:creator><cp:lastModifiedBy>OrCAD Quick Tools</cp:lastModifiedBy><dcterms:created xsi:type=\"dcterms:W3CDTF\">$lCreatedUtc</dcterms:created><dcterms:modified xsi:type=\"dcterms:W3CDTF\">$lCreatedUtc</dcterms:modified></cp:coreProperties>"

    # dc:title is an OPC metadata string, not SpreadsheetML ST_Xstring.
    set lCore [string map [list {Selected Part Pin-Net Table} [::OrCADQuickTools::PinNetXlsx::XmlEscape $pTitle]] $lCore]
    if {$tab ne "Pin Net"} {
        set lWorkbook [string map [list {Pin Net} [XmlEscape $tab]] $lWorkbook]
        set lApp [string map [list {Pin Net} [XmlEscape $tab]] $lApp]
    }
    set lEntries [list \
        [list {[Content_Types].xml} $lContentTypes] \
        [list {_rels/.rels} $lRootRels] \
        [list {docProps/app.xml} $lApp] \
        [list {docProps/core.xml} $lCore] \
        [list {xl/workbook.xml} $lWorkbook] \
        [list {xl/_rels/workbook.xml.rels} $lWorkbookRels] \
        [list {xl/styles.xml} $lStyles] \
        [list {xl/worksheets/sheet1.xml} $lSheetXml]]

    set lTemporaryFile "${pOutputFile}.tmp-[pid]-[clock clicks]"
    set lResult [catch {
        ::OrCADQuickTools::PinNetXlsx::WriteZip $lTemporaryFile $lEntries
        file rename -force $lTemporaryFile $pOutputFile
    } lMessage]
    if {[file exists $lTemporaryFile]} {
        catch {file delete -force $lTemporaryFile}
    }
    if {$lResult != 0} {
        error "\u65E0\u6CD5\u4FDD\u5B58\u5DE5\u4F5C\u7C3F\u3002\u8BF7\u68C0\u67E5\u6587\u4EF6\u662F\u5426\u5DF2\u5728 Excel \u4E2D\u6253\u5F00\uFF0C\u6216\u6362\u4E00\u4E2A\u53EF\u5199\u7684\u76EE\u5F55\u518D\u8BD5\u3002\n$pOutputFile\n\n$lMessage"
    }
    return $pOutputFile
}

# Preserve the old entry point for external callers on clean installations.
# Never replace an existing standalone writer or route our exports through it.
namespace eval ::OrCADPinNetXlsx {}
if {![llength [info commands ::OrCADPinNetXlsx::WriteWorkbook]]} {
    proc ::OrCADPinNetXlsx::WriteWorkbook {pOutputFile pRows {pTitle {Selected Part Pin-Net Table}}} {
        return [::OrCADQuickTools::PinNetXlsx::WriteWorkbook $pOutputFile $pRows $pTitle]
    }
}
