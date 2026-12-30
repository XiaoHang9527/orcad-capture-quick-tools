# Run only via test_nc_persistence.ps1. Each invocation reads the last saved
# bytes with a new native Cadence DB session. Only the UI selection is simulated.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]] ||
    ![info exists ::env(OQT_NC_DIR)] || ![info exists ::env(OQT_NC_SAMPLE)] ||
    ![regexp {^OqtNC-[0-9a-f]{32}$} [file tail [pwd]]] ||
    [file normalize $::env(OQT_NC_DIR)] ne [file normalize [pwd]] ||
    ![file isfile MOCK.DSN] || [file type MOCK.DSN] ne "file" ||
    [llength $argv] != 1 || [lsearch -exact {discard-add add discard-remove remove verify} [lindex $argv 0]] < 0} {
    error "Use test_nc_persistence.ps1 outside Capture with a temporary vendor sample"
}
set stage [lindex $argv 0]
set sample $::env(OQT_NC_SAMPLE)
switch -exact -- $sample {
    TUTOR2 {set ref BT1; set original 9V}
    bench_allegro {set ref C126; set original 10UF}
    default {error "Unknown sample"}
}
load $::env(OQT_DATABASE_DLL) DboTclWriteBasic
set session [DboTclHelper_sCreateSession]
set st [DboState]
set path [file normalize MOCK.DSN]
set design [$session GetDesignAndSchematics [DboTclHelper_sMakeCString $path] $st]
if {![$st Succeeded] || $design eq "" || $design eq "NULL"} {error "Cannot load sample copy"}
source OrCADQuickTools.tcl
source verify_edit_view.tcl
proc GetActivePage {} {return $::activePage}
proc GetSelectedObjects {} {return [list $::physical]}
proc IsSchematicViewActive {} {return 1}
proc ::TitleBlockSync::GetActiveDesign {} {return $::design}
proc ::QuickDialogs::Native {args} {set ::dialog 1; return cancel}
set dialog 0
set physical ""
foreach pair [::QuickToolsDbo::SchematicPages $design] {
    set page [lindex $pair 1]
    foreach part [::QuickParts::Parts $page] {
        if {[::PageReferenceFix::GetReference $part] ne $ref} {continue}
        if {$physical ne ""} {error "Duplicate sample target $ref"}
        set physical [DboPartInstToDboPlacedInst $part]
        set activePage $page
    }
}
if {$physical eq "" || $physical eq "NULL"} {error "Missing sample target $ref"}
proc checkNC {phase expected dirty} {
    global activePage design physical ref dialog
    checkEditView $phase $dirty
    set value [::QuickToolsDbo::String $physical GetPartValue]
    set effective [::QuickToolsDbo::String $physical GetEffectivePropStringValue Value]
    set pageDirty [::QuickToolsDbo::Read $activePage IsModified]
    set designDirty [::QuickToolsDbo::Read $design IsModified]
    if {$value ne $expected || $effective ne $expected || $pageDirty != $dirty ||
        $designDirty != $dirty || $dialog || [::PageReferenceFix::GetReference $physical] ne $ref} {
        error "$phase $ref expected=$expected dirty=$dirty got=$value effective=$effective page=$pageDirty design=$designDirty dialog=$dialog"
    }
}
set prefixed "NC,$original"
if {$stage eq "remove" || $stage eq "discard-remove"} {
    checkNC reopen $prefixed 0
    ::NCValuePrefix::Run
    checkNC repeat-add $prefixed 0
    ::NCValuePrefix::Remove
    checkNC remove $original 1
} else {
    checkNC reopen $original 0
    ::NCValuePrefix::Remove
    checkNC repeat-remove $original 0
    if {$stage ne "verify"} {
        ::NCValuePrefix::Run
        checkNC add $prefixed 1
    }
}
if {$stage eq "add" || $stage eq "remove"} {
    # Exactly the normal save operation. The test never supplies dirty flags.
    ::QuickToolsDbo::Check [$session SaveDesign $design] SaveDesign
}
$session RemoveDesign $design
DboTclHelper_sDeleteSession $session
puts "PASS: $sample $stage $ref Tcl [info patchlevel]"
