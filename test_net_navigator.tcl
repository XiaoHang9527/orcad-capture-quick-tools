# Standalone Tcl only. Model two connected pages and a disjoint same-name net.
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
proc assert {test message} {if {![uplevel 1 [list expr $test]]} {error $message}}
set ::active page3
set ::selection wire
set ::library design
set ::calls {}
set ::IterDefs_SCHEMATICS 1
proc GetSelectedObjects {} {return $::selection}
proc IsSchematicViewActive {} {return 1}
proc GetActivePage {} {return $::active}
proc DboBaseObject_GetObjectType {object} {if {[string match part* $object]} {return 13}; return 20}
proc DboViewToDboSchematic {view} {return $view}
proc DboState {} {return status}
proc status {method} {return 1}
proc DboTclHelper_sMakeCString {args} {return buffer}
proc DboTclHelper_sGetConstCharPtr {value} {return $::buffer}
array set ::values {
    design,DesignHasReusedSchematics 0
    design,NewViewsIter sch
    sch,NewPagesIter {page3 page19 other}
    sch,GetName {Main schematic}
    page3,GetName {P03. VP}
    page19,GetName {P19. IO}
    other,GetName P20
    page3,GetPageNumber 3
    page19,GetPageNumber 19
    page3,GetWire wire
    wire,GetNet n3
    wire,GetId 123
    n3,GetSchematicNet group
    n3,GetNetName {DATA[0]}
    unrelated,GetNetName {DATA[0]}
    group,NewNetsIter {n19 n3}
    n3,GetOwner page3
    n19,GetOwner page19
    page3,NewPartInstsIter part3
    page19,NewPartInstsIter part19
    part3,NewPinsIter {pin10 pin2}
    part19,NewPinsIter pin1
    pin1,GetNet n19
    pin2,GetNet n3
    pin10,GetNet n3
    n19,NewOffPageConnectorsIter connector
    n3,NewOffPageConnectorsIter {}
    n3,NewWiresIter wire
    pin10,GetOwner part3
    pin10,GetPinNumber 10
    pin10,GetPinName TX
    pin2,GetOwner part3
    pin2,GetPinNumber 2
    pin2,GetPinName RX
    pin1,GetOwner part19
    pin1,GetPinNumber 1
    pin1,GetPinName IN
    part3,GetEffectivePropStringValue U301
    part19,GetEffectivePropStringValue R1901
    part3,GetId 301
    part19,GetId 1901
    connector,GetName {DATA[0]}
    connector,GetId 1902
}
proc mockObject {object method args} {
    if {$method eq "GetContainingLib"} {return $::library}
    if {$method eq "GetOwner" && [string match page* $object]} {return sch}
    if {$method eq "NewTitleBlocksIter"} {set ::values($object,$method) {}}
    set value $::values($object,$method)
    if {[string match New*Iter $method]} {
        set ::remaining $value
        return iterator
    }
    if {[lindex $args end] eq "buffer"} {set ::buffer $value; return NULL}
    return $value
}
foreach key [array names ::values] {
    set object [lindex [split $key ,] 0]
    interp alias {} $object {} mockObject $object
}
proc iterator {method state} {
    if {![llength $::remaining]} {return NULL}
    set first [lindex $::remaining 0]
    set ::remaining [lrange $::remaining 1 end]
    return $first
}
proc OPage {sch page} {
    assert {$sch eq "Main schematic" && $page eq "P19. IO"} "Wrong target"
    set ::active page19
    lappend ::calls open
}
proc UnSelectAll {} {set ::selection {}; lappend ::calls clear}
proc SelectObjectById {id} {
    set ::selection part19
    lappend ::calls $id
}
proc ZoomSelection {} {lappend ::calls zoom}
if {[info exists ::navigationFixture]} {return}
set data [::NetNavigator::Query [::SignalsNavigation::SelectedWire]]
foreach {origin rows} $data break
assert {[llength $rows] == 5 && [lindex $origin 4] eq {DATA[0]}} "Incorrect scope or name"
set network [::NetNavigator::FilterRows $rows network]
assert {[llength $network] == 2 && [lindex $network 0 5] == 123 && [lindex $network 1 5] == 1902} "Missing wire or connector"
set rows [::NetNavigator::FilterRows $rows pins]
assert {[lindex $rows 0 3] == 2 && [lindex $rows 1 3] == 10} "Pin order"
assert {[llength $rows] == 3 && [lindex $rows 2 2] eq "R1901"} "Wrong pin filter"
::NetNavigator::Navigate $origin [lindex $rows 2]
assert {$::calls eq {open clear 1901 zoom}} "Jump must select on the requested page"
set ::calls {}
set ::library anotherDesign
assert {[catch {::NetNavigator::Navigate $origin [lindex $rows 2]}]} "Switched design accepted"
set ::library design
set ::values(part19,NewPinsIter) {}
assert {[catch {::NetNavigator::Navigate $origin [lindex $rows 2]}]} "Stale pin accepted"
assert {![llength $::calls]} "Stale navigation changed selection"
puts "PASS: direct schematic membership, ordering, selection, zoom and stale-result checks"

set upper {945 -1082 2865 -50}
set lower {0 0 1440 852}
set custom [list $upper 680 385 1100 -800]
assert {[lindex [::NetNavigator::Layout $upper {} 8 27 178] 2] eq "640x340+2193+-454"} "Wrong negative Y"
assert {[lindex [::NetNavigator::Layout $upper $custom 8 27 178] 2] eq "680x385+1100+-800"} "Lost manual placement"
assert {[lindex [::NetNavigator::Layout $lower $custom 8 27 178] 2] eq "640x340+768+448"} "Old monitor reused"
assert {[lindex [::NetNavigator::Layout {-1920 0 0 1040} {} 8 27 178] 2] eq "640x340+-672+636"} "Wrong negative X"
assert {[lindex [::NetNavigator::Layout $upper [list $upper 680 385 50 40] 8 27 178] 2] eq "680x385+2153+-499"} "Wrong-screen geometry restored"
assert {[lindex [::NetNavigator::Layout {1890 -2164 5730 -100} {} 16 54 356] 2] eq "1280x680+4386+-908"} "Double-scaled coordinates"
puts "PASS: monitor work area, negative coordinates, DPI and saved placement"

# Wrap a native diagnostic without translating away its original text.
proc GetSelectedObjects {} {error "Native selection error (status 123)"}
proc tk_messageBox {args} {set ::netDialog [lindex $args [expr {[lsearch -exact $args -message] + 1}]]}
::NetNavigator::Run
assert {[string first "\u65E0\u6CD5\u6253\u5F00\u7F51\u7EDC\u5BFC\u822A" $::netDialog] >= 0 &&
        [string first "Native selection error (status 123)" $::netDialog] >= 0} "Navigation dialog lost localization or native detail"
puts "PASS: navigation error has a Chinese explanation and native diagnostic"
