# Test actual classic Tk widgets, read-only host adapters and clipboard stand-in.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {error "Standalone tclsh only"}
package require Tk
wm withdraw .
proc bgerror {reason} {puts stderr $::errorInfo; exit 1}
set ::env(ORCAD_CAPTCL_ADOPT_CHILD) 0
set ::navigationFixture 1
source [file join [file dirname [info script]] test_net_navigator.tcl]
proc ::NetNavigator::WorkArea {w} {return {-1920 0 0 1080}}
proc clipboard {op args} {
    switch -- $op {
        clear {set ::copied ""}
        append {append ::copied [lindex $args end]}
        get {return $::copied}
    }
}
proc tk_messageBox {args} {error "Unexpected dialog: $args"}
set ::DboBaseObject_PORT_INSTANCE_SCALAR 501
set ::DboBaseObject_OFF_PAGE_CONNECTOR 38
proc DboBaseObject_GetObjectType {object} {
    switch -glob -- $object {
        wire {return 20}
        connector {return 38}
        pin* {return 501}
        part* {return 13}
        default {return 23}
    }
}
set ::values(n19,GetSchematicNet) group
set ::values(n19,GetNetName) {DATA[0]}
set ::values(group,GetId) 1998
set ::values(page19,GetOffPageConnectorFromID) connector
set ::values(page19,GetPartInst) part19
set ::values(part19,NewPinsIter) pin1
set ::values(pin1,GetId) 551
set ::values(pin10,GetId) 551
set ::values(pin2,GetId) 552
set ::values(pin1,GetNet) n19
set ::values(connector,GetNet) n19
set ::pinMode exact
proc SelectObjectById {id} {
    if {$id==551 && $::pinMode eq "wrong"} {set ::selection pin10; return}
    if {$id==551 && $::pinMode eq "none"} {set ::selection {}; return}
    switch -- $id {
        551 {set ::selection pin1}
        552 {set ::selection pin2}
        1901 {set ::selection part19}
        1902 {set ::selection connector}
        123 {set ::selection wire}
        default {error "Unexpected selection $id"}
    }
}

foreach {selected okay} {wire 1 connector 1 pin1 1 part19 0 label 0 {wire pin1} 0 {} 0} {
    set ::selection $selected
    assert {[::NetNavigator::Enabler] == $okay} "Wrong enabler: $selected"
    assert {[::SignalsNavigation::Enabler] == ($selected eq "wire")} "Native Signals changed"
}
set ::selection wire
foreach {origin rows} [::NetNavigator::Query wire] break
foreach {pg pins refs} [::NetNavigator::Stats $rows] break
assert {$pg==2 && $pins==3 && $refs eq {R1901 U301}} "Statistics"
set filtered [::NetNavigator::FilterRows $rows pins "u301 Tx"]
assert {[llength $filtered]==1 && [lindex $filtered 0 3] eq "10"} "Multiple search terms"
assert {[llength [::NetNavigator::FilterRows $rows network {[0]}]]==2} "Literal search"
assert {[llength [::NetNavigator::FilterRows $rows pins "P19. IN 1901"]]==1} "Page filter"
assert {![llength [::NetNavigator::FilterRows $rows all *]]} "Input interpreted as glob"
puts "PASS: multiple input types, native Signals isolation, counts, typed and literal search"
set row [lindex [::NetNavigator::FilterRows $rows pins R1901] 0]
foreach {m expect} {exact pin1 wrong part19 none part19} {
    set pinMode $m
    set outcome [::NetNavigator::Navigate $origin $row]
    assert {$selection eq $expect} "Exact pin/fallback $m $selection"
    if {$m ne "exact"} {assert {[string first "\u5DF2\u9009\u5668\u4EF6" $outcome]>=0} "Fallback hidden"}
}
set pinMode exact
foreach {anchor kind} {pin1 pin connector off} {
    set a [::NetNavigator::Query $anchor $kind]
    assert {[::NetNavigator::Reload [lindex $a 0]] eq $a} "Cannot reopen $kind"
}
set ::values(connector,GetId) 2002
assert {[catch {::NetNavigator::Reload [lindex $a 0]}]} "Changed connector"
set ::values(connector,GetId) 1902
puts "PASS: pin identity, duplicate pin IDs, missing pin fallback and live non-wire anchors"
set selection connector
::NetNavigator::Run
set w $::NetNavigator::window
update
set handle [winfo id $w]
set query $w.top.find.query
$query insert end "p19"
::NetNavigator::Refresh
update
assert {[llength [lindex $::NetNavigator::current 1]]==2} "Search bar"
$w.top.filters.pins invoke
assert {[llength [lindex $::NetNavigator::current 1]]==1} "Compound filters"
$w.bar.refs invoke
assert {$::copied eq "R1901, U301"} "Filtered full net copy"
$w.bar.net invoke
assert {$::copied eq {DATA[0]}} "Name copy"
$w.top.find.clear invoke
$w.top.filters.all invoke
$query insert end "r1901"
::NetNavigator::Enter
assert {$selection eq "pin1" && $::NetNavigator::index==0} "Enter must flush pending search"
$w.top.find.clear invoke
$w.top.filters.pins invoke
::QuickTable::Select $w.list 1
$w.bar.next invoke
assert {$selection eq "pin1"} "Next should navigate"
set selection pin1
::NetNavigator::Run
update
assert {[winfo id $w] eq $handle && [llength $::NetNavigator::recent]==1} "History deduplication or owner"
assert {$::NetNavigator::filter eq "all" && $::NetNavigator::search eq ""} "Old filters carried over"
set initial $::NetNavigator::results
set library other
::NetNavigator::Recall [lindex $initial 0]
assert {$::NetNavigator::results eq $initial && [$w.status cget -fg] eq "#ab391b"} "Stale history opened"
set library design
for {set i 0} {$i<14} {incr i} {
    set rec $origin
    lset rec 9 $i
    ::NetNavigator::Remember $rec
}
assert {[llength $::NetNavigator::recent]==10} "History unbounded"
lset rec 0 switched
::NetNavigator::Remember $rec
assert {[llength $::NetNavigator::recent]==1} "History leaked across designs"
::NetNavigator::Forget
assert {![llength $::NetNavigator::recent]} "History not cleared"
$query insert end "x"
::NetNavigator::Close
update
assert {$::NetNavigator::timer eq "" && ![llength [trace vinfo ::NetNavigator::search]]} "Cleanup"
puts "PASS: live Tk, keyboard, clipboard stand-in, bounded history, monitor, reuse and cleanup"
