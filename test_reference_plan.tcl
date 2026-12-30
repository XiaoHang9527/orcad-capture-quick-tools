source [file join [file dirname [info script]] mock_design.tcl]
set allplan {{a U4 U301 U 3 {P03. A}} {b R302 R302 R 3 {P03. A}} {c R20 R303 R 3 {P03. A}}}
array set groups {
    a {{unitA 3 {P03. A} 0 0 p1 occ1 U4A U4A {package 2 A}}
       {unitB 4 {P04. B} 5 0 p2 occ2 U4B U4B {package 2 B}}}
    b {{unitC 3 {P03. A} 2 0 p1 {} R302 {} {}}}
    c {{unitD 3 {P03. A} 4 0 p1 occ3 R19 R20 {}}}
}
set reserved {{3 R301 {{P05. IO}}}}
set retained {{3 {P03. A} TP20A Suffix}}
foreach {review changed count} [::QuickRefPlan::Describe $allplan groups $reserved $retained] break

check {[llength $changed]==2 && $count==3 && [llength $review]==6} "Incorrect group/unit totals"
set multi [::QuickRefPlan::Filter $review multi ""]
check {[llength $multi]==2 && [lindex $multi 0 4] eq "U301A" && [lindex $multi 1 4] eq "U301B"} "Suffix mapping"
check {[llength [::QuickRefPlan::Filter $review change p04]]==1 && [llength [::QuickRefPlan::Filter $review skip ""]]==2} "Filters"
check {[string first "R19" [lindex $review 3 2 end]]>=0 && [lindex $review 3 2 3] eq "R20"} "Instance vs occurrence"
check {[string first "unitA" $review]<0 && [string first "occ2" $review]<0} "Native handles in report"
puts "PASS: group/instance mapping, cross-page suffixes, retention, skips and filters"
set w $::QuickRefPlan::w
proc inspectDialog {} {
    set w $::w
    check {[grab current $w] eq $w} "Missing local grab"
    $w.top.options.skip invoke
    check {[llength $::QuickTable::data($w.table,rows)]==2} "Wrong skipped count"
    $w.top.options.input insert 0 R301
    check {[llength $::QuickTable::data($w.table,rows)]==1} "Wrong filtered count"
    $w.bar.export invoke
    check {[file exists $::fileOut]} "Mapping not exported"
    $w.bar.cancel invoke
}
set fileOut [file join $::env(TEMP) mapping-[pid].xlsx]
if {[info exists ::env(OQT_MAP_TEST)]} {set fileOut $::env(OQT_MAP_TEST)}
proc tk_getSaveFile {args} {return $::fileOut}
after 180 inspectDialog
check {[::QuickRefPlan::Confirm Preview Warning $review 2 Summary] eq "cancel"} "Cancel ignored"
if {![info exists ::env(OQT_MAP_TEST)]} {file delete $fileOut}
check {![winfo exists $w] && ![llength [trace vinfo ::QuickRefPlan::query]] && [grab current .] eq ""} "Leaked modal state"
after 180 [list $w.bar.apply invoke]
check {[::QuickRefPlan::Confirm Preview Warning $review 2 Summary] eq "ok"} "Confirmation failed"
after 180 {
    check {[$::w.bar.apply cget -state] eq "disabled"} "Zero-change plan enabled"
    ::QuickRefPlan::Dismiss 1
}
check {[::QuickRefPlan::Confirm NoChanges Warning $review 0 Summary] eq "cancel"} "Empty plan accepted"
after 180 [list destroy $w]
check {[::QuickRefPlan::Confirm Preview Warning $review 2 Summary] eq "cancel"} "Window close confirmed"
puts "PASS: real modal controls, all-row export despite filters, disabled no-op, dismissal and cleanup"
proc ::TitleBlockSync::GetActiveDesign {} {return d}
::QuickRefPlan::Remember d summary $review
after 150 {
    check {![winfo exists $::w.bar.apply]} "Receipt is executable"
    $::w.bar.cancel invoke
}
::QuickRefPlan::OpenLast
check {![winfo exists $w] && ![llength $::calls]} "Read-only receipt"
puts "PASS: read-only most recent success"
