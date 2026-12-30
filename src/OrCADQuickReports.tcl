# Tabular reports use the same deterministic ZIP writer, without interpreting
# cell values as numbers, formulae or hyperlinks. Limit reports to A..Z.
namespace eval ::QuickReports {}
proc ::QuickReports::Xml {title headings rows} {
    set n [llength $headings]
    if {$n < 1 || $n>26 || [llength $rows] > 1048574} {error "\u62A5\u8868\u5C3A\u5BF8\u8D85\u51FA\u652F\u6301\u8303\u56F4\u3002"}
    set letters ABCDEFGHIJKLMNOPQRSTUVWXYZ
    set right [string index $letters [expr {$n-1}]]
    set bottom [expr {2+[llength $rows]}]
    set cell ::OrCADQuickTools::PinNetXlsx::InlineCell
    set xml {<?xml version="1.0" encoding="UTF-8" standalone="yes"?>}
    append xml {<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">}
    append xml "<dimension ref=\"A1:$right$bottom\"/>"
    append xml {<sheetViews><sheetView showGridLines="0" workbookViewId="0"><pane ySplit="2" topLeftCell="A3" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>}
    set col 0
    foreach heading $headings {
        incr col
        set width [expr {$col==$n ? 54 : ($col==2 ? 30 : 21)}]
        append xml "<col min=\"$col\" max=\"$col\" width=\"$width\" customWidth=\"1\"/>"
    }
    append xml {</cols><sheetData><row r="1" ht="24" customHeight="1">} [$cell A1 $title 1] {</row>}
    set i 1
    foreach row [linsert $rows 0 $headings] {
        incr i
        if {[llength $row]!=$n} {error "\u62A5\u8868\u7B2C $i \u884C\u5217\u6570\u4E0D\u5339\u914D\u3002"}
        set style [expr {$i==2 ? 4 : ($i%2 ? 5 : 7)}]
        append xml "<row r=\"$i\" ht=\"19\" customHeight=\"1\">"
        set col 0
        foreach v $row {
            if {[string length $v] > 32767} {error "\u7B2C $i \u884C\u6587\u672C\u8FC7\u957F\uFF0C\u8BF7\u68C0\u67E5\u6570\u636E\u3002"}
            append xml [$cell [string index $letters $col]$i [::QuickTable::Clean $v] $style]
            incr col
        }
        append xml "</row>"
    }
    append xml "</sheetData><autoFilter ref=\"A2:$right$bottom\"/>"
    if {$n>1} {append xml "<mergeCells count=\"1\"><mergeCell ref=\"A1:[set right]1\"/></mergeCells>"}
    append xml "</worksheet>"
    return $xml
}
proc ::QuickReports::Workbook {path title headings rows} {
    if {![string equal -nocase [file extension $path] ".xlsx"]} {error "\u62A5\u8868\u6587\u4EF6\u540D\u987B\u4EE5 .xlsx \u7ED3\u5C3E\u3002"}
    return [::OrCADQuickTools::PinNetXlsx::WriteSheet $path [Xml $title $headings $rows] $title Report]
}
proc ::QuickReports::Save {w prefix title headings rows {protected ""}} {
    set path [tk_getSaveFile -parent $w -title "\u5BFC\u51FA $title" -defaultextension .xlsx \
        -filetypes {{{Excel Workbook} {.xlsx}}} -initialfile "$prefix-[clock format [clock seconds] -format %Y%m%d-%H%M%S].xlsx"]
    if {$path eq ""} {return ""}
    if {$protected ne "" && [string equal -nocase [file normalize $path] [file normalize $protected]]} {
        error "\u4E0D\u5141\u8BB8\u7528\u62A5\u8868\u8986\u76D6\u8F93\u5165\u6587\u4EF6\u3002\u8BF7\u4F7F\u7528\u5176\u4ED6\u6587\u4EF6\u540D\u3002"
    }
    return [Workbook $path $title $headings $rows]
}
