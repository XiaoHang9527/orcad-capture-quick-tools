# Only run via test_edit_persistence.ps1. Each phase opens the same disposable
# vendor sample in a new process. Only seed prepares a saved fixture.
# No test code marks, stages or repairs edits during the actual tests.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]] ||
    ![info exists ::env(OQT_EDIT_DIR)] || ![info exists ::env(OQT_EDIT_SAMPLE)] ||
    ![regexp {^OqtEdit-[0-9a-f]{32}$} [file tail [pwd]]] ||
    [file normalize $::env(OQT_EDIT_DIR)] ne [file normalize [pwd]] ||
    ![file isfile MOCK.DSN] || [file type MOCK.DSN] ne "file" || [llength $argv] != 2} {
    error "Use test_edit_persistence.ps1 outside Capture"
}
foreach {action step} $argv break
if {[lsearch -exact {seed discard save verify} $step] < 0} {error "Unknown test step"}
set sample $::env(OQT_EDIT_SAMPLE)
# Active page, all pages, placed units, changed units, changed package count.
switch -exact -- "$action/$sample" {
    R/TUTOR2       {set fixture {TUTOR2 TUTOR2 38 1 1}}
    R/bench_allegro {set fixture {A {A B BENCH C D E F} 328 1 1}}
    F8/TUTOR2 -
    F9/TUTOR2      {set fixture {TUTOR2 TUTOR2 38 38 30}}
    F8/bench_allegro {set fixture {A {A B BENCH C D E F} 328 19 19}}
    F9/CMOSCPU     {set fixture {CMOSCPU.SCH {CMOSCPU.SCH MEMORY.SCH POWER.SCH} 25 25 25}}
    default {error "Unknown reference test case"}
}
foreach {active names total changed packages} $fixture break
load $::env(OQT_DATABASE_DLL) DboTclWriteBasic
set session [DboTclHelper_sCreateSession]
set st [DboState]
set design [$session GetDesignAndSchematics [DboTclHelper_sMakeCString [file normalize MOCK.DSN]] $st]
if {![$st Succeeded] || $design eq "" || $design eq "NULL"} {error "Cannot open sample copy"}
source OrCADQuickTools.tcl

# Replace only the editor context and dialogs. Capture the approved changes
# per unit so a partial update cannot become the baseline for the next phase.
proc GetActivePage {} {return $::sheet($::active)}
proc GetSelectedObjects {} {return [list $::selected]}
proc IsSchematicViewActive {} {return 1}
source verify_edit_view.tcl
proc ::TitleBlockSync::GetActiveDesign {} {return $::design}
set failure ""
proc ::QuickDialogs::Native {cmd args} {
    array set options $args
    if {$options(-icon) ne "info"} {set ::failure $options(-message)}
    return ok
}
set preview {}
proc ::QuickRefPlan::Confirm {summary warning rows canApply nativeSummary} {
    if {$canApply != $::packages} {error "Unexpected number of packages: $canApply"}
    foreach row $rows {
        if {[lindex $row 0] eq "change"} {lappend ::preview [lrange [lindex $row 2] 2 4]}
    }
    return ok
}
foreach pair [::QuickToolsDbo::SchematicPages $design] {
    set page [lindex $pair 1]
    set name [::QuickToolsDbo::String $page GetName]
    if {[info exists sheet($name)]} {error "Duplicate page $name"}
    set sheet($name) $page
}
if {[lsort [array names sheet]] ne $names} {error "Unexpected pages in $sample"}

proc checkDirty {phase pending} {
    global design names sheet active action
    if {[::QuickToolsDbo::Read $design IsModified] != $pending} {error "$phase design dirty flag should be $pending"}
    foreach name $names {
        set expected [expr {$pending && ($action eq "F9" || $name eq $active)}]
        if {[::QuickToolsDbo::Read $sheet($name) IsModified] != $expected} {
            error "$phase page $name dirty flag should be $expected"
        }
    }
}
# GetId identifies the database object. The custom field named ID is separate.
# Keep a missing optional property distinct from a readable empty value.
proc protectedFields {object} {
    set fields {}
    foreach field {ID Value {PCB Footprint}} {
        if {[catch {::QuickToolsDbo::String $object GetEffectivePropStringValue $field} value]} {
            if {![regexp {([0-9]{4,})} $value -> code]} {error "Cannot read $field: $value"}
            lappend fields [list $field unavailable $code]
        } else {
            lappend fields [list $field value $value]
        }
    }
    return $fields
}
proc readUnits {} {
    global design st names sheet total
    set problem [::PageAutoAnnotate::CollectPartOccurrences $design $st occurrences]
    if {$problem ne ""} {error $problem}
    set units {}
    foreach name $names {
        foreach part [::QuickParts::Parts $sheet($name)] {
            set id [::QuickToolsDbo::Read $part GetId]
            set placed [DboPartInstToDboPlacedInst $part]
            set occ $occurrences($part)
            set ref [::QuickToolsDbo::String $part GetEffectivePropStringValue Reference]
            set visible [::QuickToolsDbo::String $occ GetEffectivePropStringValue Reference]
            set unit [::QuickToolsDbo::String $placed GetDeviceDesignator]
            if {$ref eq "" || $visible ne $ref || [::QuickToolsDbo::String $occ GetDesignator] ne $unit} {
                error "Instance/occurrence mismatch on $name id=$id ref=$ref visible=$visible unit=$unit"
            }
            lappend units [list $name $id $unit $ref [protectedFields $part] [protectedFields $occ]]
        }
    }
    if {[llength $units] != $total || [array size occurrences] != $total} {
        error "Expected $total instances and occurrences in sample"
    }
    return [lsort $units]
}
proc checkChanges {before after} {
    global preview action active changed sample
    set changes {}
    foreach old $before new $after {
        if {[lrange $old 0 2] ne [lrange $new 0 2]} {error "Page, ID or unit changed: $old -> $new"}
        if {[lrange $old 4 end] ne [lrange $new 4 end]} {error "Non-reference property changed: $old -> $new"}
        if {$old eq $new} {continue}
        set name [lindex $old 0]
        if {$action ne "F9" && $name ne $active} {error "Unexpected edit on $name"}
        lappend changes [list $name [lindex $old 3] [lindex $new 3]]
    }
    if {[llength $changes] != $changed || [lsort $changes] ne [lsort $preview]} {
        error "Expected $changed approved unit changes, got $changes"
    }
    if {$sample eq "TUTOR2" && [lsearch -exact $changes {TUTOR2 BT1 BT101}] < 0} {error "BT1 was not corrected"}
    if {$sample eq "bench_allegro" && [lsearch -exact $changes {A C1 C137}] < 0} {error "Expected C101-C136 to be reserved"}
}

checkDirty reopen 0
if {$step eq "seed"} {
    # A missing ID both before and after an edit would not test data retention.
    if {$sample ne "TUTOR2"} {error "Unknown ID fixture"}
    set page [GetActivePage]
    set sch [$page GetOwner]
    set seeded 0
    foreach part [::QuickParts::Parts $page] {
        if {[::QuickToolsDbo::String $part GetEffectivePropStringValue Reference] ne "BT1"} {continue}
        ::QuickToolsDbo::WriteStrings $part SetEffectivePropStringValue 1 ID OQT-000017
        incr seeded
    }
    if {$seeded != 1} {error "Missing or duplicate ID target"}
    ::QuickToolsDbo::Check [$page MarkModified] MarkModified
    ::QuickToolsDbo::Check [$sch SavePage $page] SavePage
    ::QuickToolsDbo::Check [$design SaveSchematic $sch] SaveSchematic
    ::QuickToolsDbo::Check [$session SaveDesign $design] SaveFixture
    $session RemoveDesign $design
    DboTclHelper_sDeleteSession $session
    puts "PASS: $action seed $sample Tcl [info patchlevel] custom ID"
    exit 0
}
set before [readUnits]
if {$sample eq "TUTOR2"} {
    set idRef BT1
    if {$step eq "verify"} {set idRef BT101}
    set matches 0
    foreach row $before {
        if {[lindex $row 3] ne $idRef} {continue}
        if {[lindex $row 4 0] ne {ID value OQT-000017}} {error "Custom ID missing on $idRef"}
        incr matches
    }
    if {$matches != 1} {error "Expected exactly one $idRef"}
}
if {$sample eq "bench_allegro"} {
    # Verify the reserved range from actual units on other pages, independently
    # of the resolver and the preview. C137 must be free before editing.
    foreach row $before {
        if {[lindex $row 0] ne $active} {set reserved([lindex $row 3]) [lindex $row 0]}
    }
    for {set n 101} {$n <= 136} {incr n} {
        if {![info exists reserved(C$n)]} {error "Missing external C$n in fixture"}
    }
    if {[info exists reserved(C137)]} {error "C137 should be available on A"}
}
if {$step eq "verify"} {
    set fd [open expected.txt r]
    fconfigure $fd -encoding utf-8 -translation lf
    set expected [read $fd]
    close $fd
    if {$before ne $expected} {
        foreach actual $before wanted $expected {
            if {$actual ne $wanted} {error "Reopened unit should be '$wanted', got '$actual'"}
        }
        error "Reopened reference snapshot differs"
    }
} else {
    switch -exact -- $action {
        R {
            if {$sample eq "bench_allegro"} {
                set preview {{A C1 C137}}
            } else {
                set preview {{TUTOR2 BT1 BT101}}
            }
            set target [lindex [lindex $preview 0] 1]
            foreach part [::QuickParts::Parts [GetActivePage]] {
                if {[::PageReferenceFix::GetReference $part] eq $target} {
                    if {[info exists selected]} {error "Duplicate $target"}
                    set selected [DboPartInstToDboPlacedInst $part]
                }
            }
            if {![info exists selected]} {error "Missing $target"}
            ::PageReferenceFix::Run
        }
        F8 {::PageAutoAnnotate::RunCurrent}
        F9 {::PageAutoAnnotate::RunAll}
    }
    if {$failure ne ""} {error "Reference command reported failure: $failure"}
    checkDirty edited 1
    checkEditView $action 1
    set after [readUnits]
    if {$sample eq "bench_allegro"} {
        foreach row $after {
            set ref [lindex $row 3]
            if {[lindex $row 0] eq $active && [info exists reserved($ref)]} {
                error "Duplicate $ref on $active, already used on $reserved($ref)"
            }
        }
    }
    checkChanges $before $after
    if {$step eq "save"} {
        # The only write to disk is the user's regular SaveDesign.
        ::QuickToolsDbo::Check [$session SaveDesign $design] SaveDesign
        checkDirty saved 0
        if {[readUnits] ne $after} {error "Unit references changed during save"}
        set fd [open expected.txt {WRONLY CREAT EXCL}]
        fconfigure $fd -encoding utf-8 -translation lf
        puts -nonewline $fd $after
        close $fd
    }
}
$session RemoveDesign $design
DboTclHelper_sDeleteSession $session
puts "PASS: $action $step $sample Tcl [info patchlevel] packages=$packages units=$changed/$total"
