# Shared standalone fixture. It shadows only the host adapter in tclsh.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {error "Use standalone tclsh only"}
package require Tk
wm withdraw .
proc check {condition reason} {if {![uplevel 1 [list expr $condition]]} {error $reason}}
proc bgerror {reason} {puts stderr $::errorInfo; exit 1}
set ::env(ORCAD_CAPTCL_ADOPT_CHILD) 0
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
proc ::NetNavigator::WorkArea {w} {return {0 0 1366 730}}
proc ::clipboard {op args} {
    switch -- $op {
        clear {set ::testClipboard ""}
        append {append ::testClipboard [lindex $args end]}
        get {return $::testClipboard}
        default {error "Unexpected clipboard command"}
    }
}
proc tk_messageBox {args} {error "Unexpected message $args"}
set nativePage p1; set nativeDesign d; set selected a
set skippedId ""; set calls {}; set reused 0; set wrongOpen 0
array set ids {a 10 b 11 c 12 e 13 m 14 note 15 f 10 g 19 h 20 i 21 j 22 z 31}
array set names {p1 {P02. Power} p2 {P10. Signals} p3 {P02. Power} sch Main sch2 Sub d Example}
array set parts {p1 {note m a b c e} p2 {f g h i j} p3 z}
array set refs {a R2 b R10 c R01 e R3 m U1 f R1 g U1 h C8 i R21 j R11 z C10}
array set values {a 1M b 1M c 1m e 1M m CHIP f 1M g CHIP h 1uF i 1M j 2M z 1uF}
array set fp {a 0402 b 0402 c 0402 e 0603 m IC f 0402 g IC h 0201 i 0402 j 0402 z 0201}
array set makers {a 00123 b 00123 c 00123 e 02000 f 123 i 00123 j 20000}
proc IsSchematicViewActive {} {return 1}
proc GetActivePage {} {return $::nativePage}
proc GetSelectedObjects {} {return $::selected}
proc DboBaseObject_GetObjectType {object} {if {$object eq "note"} {return 44}; return 13}
proc DboState {} {return state}
proc state {method} {return 1}
proc host {obj method args} {
    switch -- $method {
        GetContainingLib {return $::nativeDesign}
        GetOwner {if {$obj eq "p3"} {return sch2}; return sch}
        DesignHasReusedSchematics {return $::reused}
        GetId {return $::ids($obj)}
        default {error "Unknown host call $obj $method $args"}
    }
}
foreach obj [concat [array names ids] {p1 p2 p3 d}] {interp alias {} $obj {} host $obj}
proc ::QuickToolsDbo::String {obj method args} {if {$method eq "GetName"} {return $::names($obj)}; error $method}
proc ::QuickToolsDbo::SchematicPages {d} {return {{sch p2} {sch2 p3} {sch p1}}}
proc ::QuickToolsDbo::Objects {obj create next destroy args} {
    if {$create eq "NewPartInstsIter"} {return $::parts($obj)}
    error "Unexpected $create"
}
proc ::PageReferenceFix::GetReference {part} {return $::refs($part)}
proc ::PartPreview::ReadString {part alias {getter ""}} {
    global values fp makers
    if {$getter eq "GetPartValue" || $alias eq "Value"} {return $values($part)}
    if {$alias eq "PCB Footprint"} {return $fp($part)}
    if {($alias eq "MPN" || $alias eq "Manufacturer P/N") && [info exists makers($part)]} {return $makers($part)}
    if {$getter eq "GetSourceLibName"} {return "Sample Library.olb"}
    return ""
}
proc OPage {sch page} {
    lappend ::calls [list open $sch $page]
    if {$::wrongOpen} {return}
    foreach p {p1 p2 p3} {
        if {[::QuickParts::PageKey $p] eq [list $sch $page]} {set ::nativePage $p; set ::selected {}; return}
    }
    error "Unknown page"
}
proc UnSelectAll {} {set ::selected {}; lappend ::calls clear}
proc SelectObjectById {id} {
    lappend ::calls [list select $id]
    if {$::skippedId eq $id} {return}
    foreach object $::parts($::nativePage) {
        if {$::ids($object) eq $id} {lappend ::selected $object; return}
    }
    error "No such id"
}
proc ZoomSelection {} {lappend ::calls zoom}
proc closesafe {w} {destroy $w; update}
