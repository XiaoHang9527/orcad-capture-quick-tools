# Standalone Cadence DB smoke test. Only the temporary copy named MOCK.DSN
# is allowed. Simulate the UI selection, and disable every reference write.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]] ||
    ![info exists ::env(OQT_SAMPLE_ONLY)] || ![file isfile MOCK.DSN]} {error "Use test_cadence_sample.ps1, outside Capture"}
proc check {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}
load $::env(OQT_DATABASE_DLL) DboTclWriteBasic
set session [DboTclHelper_sCreateSession]
set c [DboTclHelper_sMakeCString [file normalize MOCK.DSN]]
set st [DboState]
set design [$session GetDesignAndSchematics $c $st]
check {[$st Succeeded] && $design ne "" && $design ne "NULL"} "Cannot load fixture"
source OrCADQuickTools.tcl
proc IsSchematicViewActive {} {return 1}
proc GetActivePage {} {return $::activePage}
proc GetSelectedObjects {} {return $::physical}
proc ::TitleBlockSync::GetActiveDesign {} {return $::design}
proc ::QuickRefPlan::Confirm {summary warning preview count msg} {
    set ::observed [llength $preview]; set ::changes $count; return cancel
}
proc ::QuickDialogs::Native {args} {set ::message [lindex $args end]; return cancel}
proc ::PageAutoAnnotate::ApplyReferenceToGroup {args} {incr ::attempted; error "write disabled"}
proc ::PageAutoAnnotate::SetReference {args} {incr ::attempted; error "write disabled"}
proc ::OrCADQuickTools::Log {msg} {}
set attempted 0
set pageList [::QuickToolsDbo::SchematicPages $design]
set activePage [lindex $pageList 0 1]
set owner [lindex [::QuickParts::Current] 0]
set kind $::env(OQT_SAMPLE_ONLY)
set expected(bench_allegro) {7 559 13}
set expected(TUTOR2) {1 40 0}
set expected(CMOSCPU) {3 36 0}
set expected(BCD) {1 23 0}
foreach {pages nets buses} $expected($kind) break
check {[llength $pageList]==$pages} "Unexpected sample pages"
foreach {total issues bad bus} [::NetReview::Collect $owner] break
check {$total==$nets && $bus==$buses && $bad==0} "Mismatch in physical nets, bus count or read coverage"
set singles {}
foreach item $issues {
    if {[lindex $item 0] eq "single"} {
        lappend singles [lrange [lindex $item 1] 1 5]
        ::NetReview::CheckProof $owner [lindex $item 3]
    }
}
if {$kind eq "BCD"} {
    check {[llength $singles]==1 && [lindex $singles 0 0] eq "RCO" &&
        [lindex $singles 0 3] eq "U48" && [lindex $singles 0 4] eq "3"} "RCO endpoint"
}
if {$kind eq "CMOSCPU"} {check {[llength $singles]==2} "Two unnumbered single-pin networks expected"}
if {$kind eq "TUTOR2"} {
    foreach scope {current all} {
        set observed 0; set changes 0
        ::PageAutoAnnotate::Reannotate $scope
        check {$observed==38 && $changes==30} "Multi-unit preview"
    }
}
if {$kind eq "bench_allegro"} {
    set physical ""
    foreach pair $pageList {
        foreach part [::QuickParts::Parts [lindex $pair 1]] {
            if {[::PageReferenceFix::GetReference $part] eq "C126"} {
                set physical $part; set activePage [lindex $pair 1]; break
            }
        }
        if {$physical ne ""} {break}
    }
    set seed [::QuickParts::Seed]
    check {[lindex $seed 2] eq "C126" && [lindex $seed 3 0 1] eq "10UF"} "Sample value"
    set criteria [list [lindex $seed 3 0]]
    set similar [lindex [::QuickParts::Collect $owner all {} $criteria] 0]
    check {[llength $similar]==22} "Same value"
    set wanted [::QuickParts::Parse "C126,c126\tR36 P3 NO_MATCH"]
    foreach {found miss skipped} [::QuickParts::Collect $owner all $wanted {}] break
    check {[::QuickParts::References $found] eq "C126 P3 R36" && $miss eq "NO_MATCH"} "Mixed-page lookup"
    foreach row $found {lappend byPage([lindex $row 0]) $row}
    check {[array size byPage]>=2} "Expected distinct pages"
    foreach pair [::QuickParts::Pages $activePage all] {
        foreach {key pg} $pair break
        if {[info exists byPage($key)]} {
            check {[llength [::QuickParts::Recheck $pg $byPage($key) {}]]==[llength $byPage($key)]} "Readback of target IDs"
        }
    }
    set data [::QuickBom::Delimited "RefDes,Value\nC126,10UF\nR36,test-difference\nNO_MATCH,1M"]
    set records [::QuickBom::Compare $owner $data 0 {ref 0 value 1}]
    foreach item $records {set statuses([lindex $item 0 1]) [lindex $item 0 0]}
    check {$statuses(C126) eq "\u4E00\u81F4" && $statuses(R36) eq "\u5DEE\u5F02" && $statuses(NO_MATCH) eq "\u4EC5 BOM"} "BOM cross-check"
    set pin [lindex [::QuickToolsDbo::Objects $physical NewPinsIter NextPin delete_DboPartInstPinsIter] 0]
    foreach {origin rows} [::NetNavigator::Query $pin pin] break
    check {[llength $rows]>1} "No pin navigation targets"
    ::NetNavigator::Resolve $origin [lindex $rows 0]
    set activePage [lindex [::QuickParts::Pages $activePage all] 0 1]
    set wires [::QuickToolsDbo::Objects $activePage NewWiresIter NextWire delete_DboPageWiresIter]
    set offs [::QuickToolsDbo::Objects $activePage NewOffPageConnectorsIter NextOffPageConnector delete_DboPageOffPageConnectorsIter]
    foreach type {wire off} objects [list $wires $offs] {
        set verified 0
        foreach obj $objects {
            if {[::NetNavigator::Kind $obj] ne $type} {continue}
            if {[catch {set entry [::NetNavigator::Query $obj $type]}]} {continue}
            if {[llength [lindex $entry 1]]<2} {continue}
            ::NetNavigator::Resolve [lindex $entry 0] [lindex $entry 1 0]
            set verified 1; break
        }
        check {$verified} "No $type targets"
    }
    set observed 0; set changes 0; set message ""
    ::PageAutoAnnotate::Reannotate current
    check {$observed==55 && $changes==19} "Expected 36 reserved numbers"
    set observed 0
    ::PageAutoAnnotate::Reannotate all
    check {$observed==0 && [string first "100" $message]>=0 && [string first "99" $message]>=0} "Page capacity not enforced"
    puts "Verified 3 references, 1 missing, 22 similar, BOM, navigation, occupied range and 99-item guard"
}
check {$attempted==0} "A reference write was attempted"
puts "PASS: $kind Tcl [info patchlevel], $pages pages, $total scalar nets, [llength $singles] single, $bus bus connectors, preview only"
