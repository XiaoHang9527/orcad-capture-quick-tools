# Standalone test with real Tk, an isolated design, and a fake clipboard.
source [file join [file dirname [info script]] mock_design.tcl]
set ::QuickBom::Helper [file normalize [file join [file dirname [info script]] OrCADWheelZoom.exe]]
set owner [lindex [::QuickParts::Current] 0]
set before [list [array get refs] [array get values] [array get fp] [array get makers]]
set input "Sample report\n\n\u4F4D\u53F7,Value,\u5C01\u88C5,Manufacturer P/N,Manufacturer,Comment\n\"R2, R10\",1M,0402,00123,,\"quoted,\"\"value\"\"\nand more\"\r\nr1,1M,0402,00123\nR01,1M,0402,00123\nR21,1M,0603,\nR50,2M,0805,00256\nU1,CHIP,IC,11\nC8,1uF,0201,=1+2\nR11,2M,0402,20000\nR11,1K,0603,00000\nR100-R109,1K,0603,0123\n"
set rows [::QuickBom::Delimited $input]
set heading [::QuickBom::FindHeading $rows]
set mapping [::QuickBom::Guess [lindex $rows $heading 1]]
check {$heading==1 && [lindex $rows $heading 0]==3 && [lindex $rows 2 1 5] eq "quoted,\"value\"\nand more" && [lindex $rows 3 0]==6} "Quoted CSV line handling"
check {$mapping eq "ref 0 value 1 footprint 2 mpn 3 maker 4"} "Header mapping $mapping"
check {[catch {::QuickBom::Validate {ref 1 mpn 1} 2}] && [catch {::QuickBom::Validate {ref -1 footprint 0} 2}] &&
    [catch {::QuickBom::Validate {ref 0} 2}] && [catch {::QuickBom::Delimited "\"R12,R13"}]} "Bad columns or malformed CSV accepted"
check {[lindex [::QuickBom::Guess {Reference RefDes Value}] 1]==-1} "Ambiguous headings must be explicit"
check {[lindex [::QuickBom::Delimited "\u4F4D\u53F7;\u5382\u5BB6\u578B\u53F7\nR1;0001"] 1 1 1] eq "0001"} "Semicolon CSV"
check {[lindex [::QuickBom::Delimited "Reference\t\u5206\u7EC4\tMPN\nR1,R2\t\u4E2D\u6587\t00123"] 1 1 0] eq "R1,R2"} "TSV split a reference group early"
check {[lindex [::QuickBom::Delimited "RefDes;Value\nR1,R2,R3,R4,R5;10K"] 1 1 0] eq "R1,R2,R3,R4,R5"} "Grouped refs confused CSV separator"
puts "PASS: preamble, quoted CSV, TSV, Chinese/English headings, repeated headers and column validation"
set pairs [lrange $mapping 0 7]
set result [::QuickBom::Compare $owner $rows $heading $pairs]
proc Hits {records status ref {field {}}} {
    set matches {}
    foreach item $records {
        set row [lindex $item 0]
        if {[lindex $row 0] eq $status && [lindex $row 1] eq $ref &&
            ($field eq "" || [lindex $row 3] eq $field)} {lappend matches $item}
    }
    return $matches
}
check {[llength [Hits $result "\u4E00\u81F4" R2]]==3 && [llength [Hits $result "\u4E00\u81F4" R10]]==3} "Grouped BOM positions"
set diff [Hits $result "\u5DEE\u5F02" R1 "\u5382\u5BB6\u578B\u53F7"]
check {[llength $diff]==1 && [lindex $diff 0 0 4] eq "123" && [lindex $diff 0 0 5] eq "00123"} "MPN leading zeroes $diff"
check {[llength [Hits $result "\u5DEE\u5F02" R01 Value]]==1 && [llength [Hits $result "\u5DEE\u5F02" R21 "\u5C01\u88C5"]]==1} "Case or footprint"
check {[llength [Hits $result "\u4EC5 BOM" R50]]==1 && [llength [Hits $result "\u4EC5\u539F\u7406\u56FE" C10]]==1} "Missing design / BOM"
check {[llength [Hits $result "\u5F85\u6838\u5B9E" U1]]==2 && [llength [Hits $result "\u5F85\u6838\u5B9E" C8 "\u5382\u5BB6\u578B\u53F7"]]==1 &&
    [llength [Hits $result "\u5F85\u6838\u5B9E" R100-R109]]==1 && [llength [Hits $result "\u91CD\u590D" R11]]==1 &&
    [llength [Hits $result "\u7F3A\u9879" R21 "\u5382\u5BB6\u578B\u53F7"]]==1} "Duplicates, ranges, formulas or multi-unit"
check {![llength $calls] && $selected eq "a"} "Read changed selection"
set reused 1
check {[catch {::QuickBom::Compare $owner $rows $heading $pairs}]} "Allowed reused hierarchy"
set reused 0
puts "PASS: grouped refs, case-sensitive values, exact MPN, duplicates, missing, formula, multi-unit and reuse guard"

set temp [file join $::env(TEMP) "oqt-bom-[pid]-[clock clicks]"]
if {[file exists $temp]} {error "New directory expected"}
file mkdir $temp
set in [file join $temp "\u8868 \u683C 001.xlsx"]
set out [file join $temp "\u7ED3\u679C.xlsx"]
proc tk_getOpenFile args {return $::in}
proc tk_getSaveFile args {return $::out}
set csv [file join $temp "bom.csv"]
::QuickPreferences::Write $csv $input
check {[lindex [::QuickBom::ReadFile $csv 0] 1] eq $rows} "Helper UTF-8 read"
::QuickReports::Workbook $in "Mock input" [list "\u4F4D\u53F7" Value "PCB Footprint" MPN] \
    [list [list "R2, R10" 1M 0402 00123] [list R1 1M 0402 00123] [list R01 1M 0402 00123] [list C8 1uF 0201 SPECIAL]]
set original [file size $in]
set book [::QuickBom::ReadFile $in 0]
check {[lindex $book 0] eq "Report" && [lindex $book 1 2 1 0] eq "R2, R10" && [lindex $book 1 2 1 3] eq "00123"} "XLSX reader"
check {[catch {::QuickBom::ReadFile $in 9}]} "Invalid worksheet"
puts "PASS: helper CSV and XLSX, Unicode paths, preserved string identifiers and sheet validation"
::QuickBom::Build
set w $::QuickBom::w
update
proc confirmMapping {} {
    check {[winfo viewable .oqtBomMap] && [winfo width .oqtBomMap]<1366 && [winfo height .oqtBomMap]<730} "Mapping dialog dimensions"
    .oqtBomMap.bar.ok invoke
}
after 140 confirmMapping
$w.top.actions.file invoke
update
check {[llength $::QuickBom::shown]>0 && [winfo width $w]<1366 && [winfo height $w]<730} "Missing report [$w.status cget -text]"
set snapshot $::QuickBom::records
after 140 {.oqtBomMap.bar.cancel invoke}
$w.top.actions.map invoke
check {$snapshot eq $::QuickBom::records} "Cancelled input changed results"
set ::QuickBom::mode "\u5DEE\u5F02"
set ::QuickBom::query 00123
check {[llength $::QuickBom::shown]==1 && [lindex $::QuickBom::shown 0 0 1] eq "R1"} "Filter or leading zeros"
$w.bar.copy invoke
check {$testClipboard eq "R1"} "Copy visible refs"
$w.bar.jump invoke
update
check {$nativePage eq "p2" && $selected eq "f"} "Cross-page target [$w.status cget -text]"
set calls {}
set makers(f) CHANGED
$w.bar.jump invoke
check {$calls eq "" && [string first "\u6539\u53D8" [$w.status cget -text]]>=0} "Stale value"
set makers(f) 123
set nativeDesign other
$w.bar.jump invoke
check {$calls eq "" && [string first "\u5207\u6362" [$w.status cget -text]]>=0} "Stale design"
set nativeDesign d
set ::QuickBom::mode "\u7F3A\u9879"
set ::QuickBom::query "C8"
set makers(h) X
$w.bar.jump invoke
check {$calls eq "" && [string first "\u6539\u53D8" [$w.status cget -text]]>=0} "Stale empty attribute"
unset makers(h)
puts "PASS: import UI, cancel, filter, copy, select and stale design/changed properties"
set ::QuickBom::mode "\u5DEE\u5F02"
set ::QuickBom::query 00123
set outfile $out; set out $in
$w.bar.export invoke
check {[file size $in]==$original && [string first "\u8986\u76D6" [$w.status cget -text]]>=0} "Overwrote input BOM"
set out $outfile
$w.bar.export invoke
set verify [lindex [::QuickBom::ReadFile $out 0] 1]
check {[llength $verify]==3 && [lindex $verify 2 1 4] eq "123" && [lindex $verify 2 1 5] eq "00123"} "Report not filtered"
if {[info exists ::env(OQT_BOM_TEST)]} {file copy -- $out $::env(OQT_BOM_TEST)}
set testClipboard "\u4F4D\u53F7\tValue\t\u5C01\u88C5\nR2,R10\t1M\t0402\nR1\t2M\t0402"
after 140 confirmMapping
$w.top.actions.paste invoke
check {[llength [Hits $::QuickBom::records "\u5DEE\u5F02" R1]]==1} "Paste"
set values(f) 2M
$w.top.actions.refresh invoke
check {[llength [Hits $::QuickBom::records "\u4E00\u81F4" R1]]==2} "Refresh"
set values(f) 1M
proc same {now then} {
    array set a $now; array set b $then
    if {[array size a]!=[array size b]} {return 0}
    foreach id [array names a] {if {![info exists b($id)] || $b($id) ne $a($id)} {return 0}}
    return 1
}
foreach name {refs values fp makers} prev $before {check {[same [array get $name] $prev]} "Changed design data"}

# Optional case-insensitive and resistor/capacitor equivalence rules.
check {[::QuickBom::ParseRC 10k] eq [::QuickBom::ParseRC 10K] && [::QuickBom::ParseRC 10k] eq [::QuickBom::ParseRC "10k\u03A9"]} "Resistor k unit"
check {[::QuickBom::ParseRC 4.7k] eq [::QuickBom::ParseRC 4K7] && [::QuickBom::ParseRC 4K7] eq [::QuickBom::ParseRC 4700R]} "Resistor RKM"
check {[::QuickBom::ParseRC 0R] eq [::QuickBom::ParseRC 0Ohm] && [::QuickBom::ParseRC 10mR] eq [::QuickBom::ParseRC 0.01R]} "Resistor zero and milli"
check {[::QuickBom::ParseRC 0.1uF] eq [::QuickBom::ParseRC 100nF] && [::QuickBom::ParseRC 100nF] eq [::QuickBom::ParseRC 100000pF]} "Capacitor scale"
check {[::QuickBom::ParseRC 4u7] eq [::QuickBom::ParseRC "4.7\u00B5F"]} "Capacitor RKM and micro"
check {[::QuickBom::ParseRC 10mR] ne [::QuickBom::ParseRC 10M] && [::QuickBom::ParseRC 10mF] ne [::QuickBom::ParseRC 10M]} "Milli vs mega distinct"
check {[::QuickBom::ParseRC "100nF 50V"] eq "" && [::QuickBom::ParseRC 100] eq "" && [::QuickBom::ParseRC 0402] eq ""} "Voltage or bare numbers rejected"
set ::QuickBom::ignoreCase 0; set ::QuickBom::rcEquiv 0
check {[::QuickBom::EqualValues value 1m 1M] eq "" && [::QuickBom::EqualValues value 0.1uF 100nF] eq ""} "Strict default unchanged"
set ::QuickBom::ignoreCase 1
check {[::QuickBom::EqualValues value 10k 10K] eq "nocase" && [::QuickBom::EqualValues footprint sot-23 SOT-23] eq "nocase"} "Ignore case option"
set ::QuickBom::ignoreCase 0; set ::QuickBom::rcEquiv 1
check {[::QuickBom::EqualValues value 0.1uF 100nF] eq "rc" && [::QuickBom::EqualValues footprint 0.1uF 100nF] eq ""} "RC equivalence applies to value only"
check {[winfo exists $w.top.actions.nocase] && [winfo exists $w.top.actions.rcequiv]} "Rule checkbuttons visible"
set testClipboard "\u4F4D\u53F7\tValue\t\u5C01\u88C5\nR01\t1000k\t0402"
set values(c) 1M
after 140 confirmMapping
$w.top.actions.paste invoke
check {[llength [Hits $::QuickBom::records "\u4E00\u81F4" R01 Value]]==1} "RC equivalence matched 1000k and 1M"
set ::QuickBom::rcEquiv 0
::QuickBom::Reapply
check {[llength [Hits $::QuickBom::records "\u5DEE\u5F02" R01 Value]]==1} "Reapply restores strict comparison"
set values(c) 1m
puts "PASS: optional ignore-case and RC unit equivalence rules"

closesafe $w
check {![llength [trace vinfo ::QuickBom::query]] && $::QuickBom::path eq "" && $::QuickBom::records eq ""} "Leaked BOM state"
file delete -force -- $temp
puts "PASS: protected input, filtered report, clipboard paste, rescan, no design writes, close cleanup"
