# Only test_edit_persistence.ps1 creates this disposable copy of bench_allegro.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]] ||
    ![info exists ::env(OQT_EDIT_DIR)] || ![regexp {^OqtEdit-[0-9a-f]{32}$} [file tail [pwd]]] ||
    [file normalize $::env(OQT_EDIT_DIR)] ne [file normalize [pwd]] ||
    ![file isfile MOCK.DSN] || [file type MOCK.DSN] ne "file" || [llength $argv] != 2} {
    error "Use test_edit_persistence.ps1 outside Capture"
}
foreach {action step} $argv break
if {[lsearch -exact {F5 F7 F10} $action] < 0 || [lsearch -exact {seed discard save verify} $step] < 0 ||
    ($step eq "seed" && $action ne "F10")} {error "Unexpected test case"}
load $::env(OQT_DATABASE_DLL) DboTclWriteBasic
set session [DboTclHelper_sCreateSession]
set st [DboState]
set design [$session GetDesignAndSchematics [DboTclHelper_sMakeCString [file normalize MOCK.DSN]] $st]
if {![$st Succeeded] || $design eq "" || $design eq "NULL"} {error "Cannot open sample copy"}
source OrCADQuickTools.tcl

# Supply editor selections and confirmations, never substitute the DB writes.
proc GetActivePage {} {return $::sheet(E)}
proc GetSelectedObjects {} {return [list $::selected]}
proc UnSelectAll {} {set ::selected ""}
proc IsSchematicViewActive {} {return 1}
source verify_edit_view.tcl
proc ::TitleBlockSync::GetActiveDesign {} {return $::design}
proc ::TitleBlockSync::PromptProjectName {} {return OQT_TITLE_TEST}
proc ::QuickDialogs::Native {cmd args} {
    array set options $args
    if {$options(-type) eq "okcancel" && $::action ne "F5"} {return ok}
    if {$options(-icon) ne "info"} {set ::failure $options(-message)}
    return ok
}
set failure ""
set names {A B BENCH C D E F}
foreach pair [::QuickToolsDbo::SchematicPages $design] {
    foreach {schematic page} $pair break
    set name [::QuickToolsDbo::String $page GetName]
    if {[info exists sheet($name)]} {error "Duplicate page $name"}
    set sheet($name) $page
    set blocks [::QuickToolsDbo::Objects $page NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter]
    if {[llength $blocks]!=1} {error "Expected one title block on $name"}
    set block($name) [lindex $blocks 0]
}
if {[lsort [array names sheet]] ne $names} {error "Unexpected seven-page fixture"}

proc findConnector {} {
    set hits {}
    foreach obj [::OffPageDirection::Connectors [GetActivePage]] {
        if {[::OffPageDirection::Text $obj GetName] eq "DSP_SPI_CLK"} {lappend hits $obj}
    }
    if {[llength $hits] != 1} {error "Missing or duplicated DSP_SPI_CLK on E"}
    return [lindex $hits 0]
}
proc checkEdit {phase changed dirty} {
    global design names sheet block action failure
    if {$failure ne ""} {error "$phase reported failure: $failure"}
    if {[::QuickToolsDbo::Read $design IsModified] != $dirty} {error "$phase unexpected design dirty flag"}
    set i 0
    foreach name $names {
        incr i
        set p $sheet($name)
        set pending [expr {$dirty && ($action ne "F5" || $name eq "E")}]
        if {[::QuickToolsDbo::Read $p IsModified] != $pending} {error "$phase page $name dirty flag should be $pending"}
        set num $i; set count 7
        set doc ""; set title "BENCHMARK '93 Schematic $name"
        if {$action eq "F10" && !$changed} {incr num 70; set count 90}
        if {$action eq "F7" && $changed} {set doc OQT_TITLE_TEST; set title $name}
        if {[::QuickToolsDbo::Read $p GetPageNumber] != $num} {error "$phase $name internal page number should be $num"}
        foreach {field expected} [list Doc $doc Title $title "Page Number" $num "Page Count" $count] {
            set actual [::QuickToolsDbo::String $block($name) GetEffectivePropStringValue $field]
            if {$actual ne $expected} {error "$phase page $name $field expected '$expected', got '$actual'"}
        }
    }
    if {$action eq "F5"} {
        # Replacement can change the native object ID. Always look up the new instance.
        array set s [::OffPageDirection::Snapshot [findConnector]]
        set source OFFPAGELEFT-L; set basis {{10 0} {0 10}}
        if {$changed} {set source OFFPAGELEFT-R; set basis {{-10 0} {0 10}}}
        if {$s(name) ne "DSP_SPI_CLK" || $s(hotspot) ne {1550 130} || $s(wire) ne "1543" ||
            $s(source) ne $source || $s(basis) ne $basis} {
            error "$phase connector $s(source) name=$s(name) hotspot=$s(hotspot) wire=$s(wire) basis=$s(basis)"
        }
    }
}
if {$step eq "seed"} {
    # The stock sample is already correctly numbered. Prepare a saved test
    # fixture in a separate process, then verify it before exercising F10.
    checkEdit original 1 0
    set n 70
    foreach name $names {
        set p $sheet($name)
        set sch [$p GetOwner]
        ::QuickToolsDbo::WriteStrings $block($name) SetEffectivePropStringValue 1 "Page Number" [incr n]
        ::QuickToolsDbo::WriteStrings $block($name) SetEffectivePropStringValue 1 "Page Count" 90
        ::QuickToolsDbo::Check [$p MarkModified] MarkModified
        ::QuickToolsDbo::Check [$sch SavePage $p] SavePage
        set owners($sch) 1
    }
    foreach sch [array names owners] {::QuickToolsDbo::Check [$design SaveSchematic $sch] SaveSchematic}
    ::QuickToolsDbo::Check [$session SaveDesign $design] SaveFixture
} elseif {$step eq "verify"} {
    checkEdit reopened 1 0
} else {
    checkEdit before 0 0
    switch -- $action {
        F5  {set selected [findConnector]; ::OrCADQuickTools::ToggleOffPage}
        F7  {::TitleBlockSync::Run}
        F10 {::PageAutoAnnotate::RunPageNumbers}
    }
    checkEdit after 1 1
    checkEditView $action 1
    # No supplemental staging here. Only the simulated user save may write.
    if {$step eq "save"} {::QuickToolsDbo::Check [$session SaveDesign $design] SaveDesign}
}
$session RemoveDesign $design
DboTclHelper_sDeleteSession $session
puts "PASS: $action $step bench_allegro Tcl [info patchlevel]"
