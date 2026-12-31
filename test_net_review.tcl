source [file join [file dirname [info script]] mock_design.tcl]
set ::IterDefs_PRIMITIVES 19
set ::flats {n1 n2 n3 n4 n5 n6 n7 n8 n9 n10}
set ::refs(i) TP101
set badTable 0
array set netNames {n1 VDD_MAIN n2 SIGNAL n3 PGOOD n4 PGOOO n5 UART_RX n6 SIGNAL n7 RET n8 OPEN n9 NC_NET n10 IO_A}
array set members {n1 {oa ob} n2 {oc od} n3 {oe of} n4 og n5 oh n6 oi n7 oj n8 {} n9 ok n10 ol}
array set pins {oa {a 1 p1} ob {a 1 p1} oc {c 1 p1} od {h 1 p2} oe {b 1 p1} of {i 1 p2} og {m 2 p1} oh {g 3 p2} oi {b 2 p1} oj {m 4 p1} ok {a 2 p1} ol {a ? p1}}
array set pageOf {n1 p1 n2 p1 n3 p1 n4 p1 n5 p2 n6 p1 n7 p1 n8 p2 n9 p1 n10 p1 cx p1 cy p2 cz p2}
array set connectors {cx {911 RET} cy {912 OPEN} cz {913 FLOAT}}
set ::ids(cx) 911; set ::ids(cy) 912; set ::ids(cz) 913
foreach key {cx cy cz} {lappend ::parts($::pageOf($key)) $key}
rename ::DboBaseObject_GetObjectType objectType
proc DboBaseObject_GetObjectType {object} {
    if {[info exists ::asBus] && $object eq "xcy"} {return 42}
    if {[info exists ::connectors($object)]} {return 38}
    return [objectType $object]
}
rename ::host underlying
proc host {obj method args} {
    if {$method eq "GetOffPageConnectorFromID"} {
        foreach key {cx cy cz} {if {[lindex $args 0]==$::ids($key)} {return $key}}
        return NULL
    }
    return [underlying $obj $method]
}
array set groupName {oa n1 ob n1 oc n7 od n2 oe n3 of n3 og n4 oh n5 oi n6 oj n7 ok n9 ol n10 cx n7 cy n8}
proc occurrenceIterator {method state} {
    check {$method eq "NextNetOccurrence"} "Unexpected iterator"
    set oc $::lastOcc; set ::lastOcc NULL; return $oc
}
proc groupOccurrence {method state} {check {$method eq "GetNet"} "Not a group"; return $::lastFlat}
proc netObject {key method args} {
    switch -- $method {
        GetId {
            if {[info exists ::ids($key)]} {return $::ids($key)}
            return [string range $key 1 end]
        }
        GetIsGlobal {return [expr {$key eq "n1"}]}
        GetParent {return [lindex $::pins($key) 0]}
        GetPortInst {
            if {$key eq "oh"} {return NULL}
            return $key
        }
        GetOwner {
            if {[info exists ::pageOf($key)]} {return $::pageOf($key)}
            if {[string index $key 0] eq "x"} {return [lindex $::pins([string range $key 1 end]) 2]}
            return [lindex $::pins($key) 0]
        }
        GetIsNoConnect {return [expr {$key eq "ok"}]}
        NewNetOccurrencesIter {set ::lastOcc groupOccurrence; set ::lastFlat $key; return occurrenceIterator}
        GetSchematicNet {return $::groupName([string range $key 1 end])}
        GetNet {if {$key eq "cz"} {return NULL}; return x$key}
        default {error "Unexpected $method"}
    }
}
foreach obj [concat $flats [array names pins] {cx cy cz}] {interp alias {} $obj {} netObject $obj}
foreach pin [concat [array names pins] {cx cy}] {interp alias {} x$pin {} netObject x$pin}
rename ::QuickToolsDbo::Objects ::QuickToolsDbo::FixtureObjects
proc ::QuickToolsDbo::Objects {obj create next destroy args} {
    switch -- $create {
        NewFlatNetsIter {if {$::badTable} {error "Flat table not ready"}; return $::flats}
        NewPortOccurrencesIter {
            check {$args eq "19"} "Primitive mode missing"
            return $::members($obj)
        }
        NewNetsIter {return [list $obj]}
        NewOffPageConnectorsIter {
            if {[info exists ::more($obj)]} {return $::more($obj)}
            switch -- $obj {n7 - p1 {return cx} n8 {return cy} p2 {return {cy cz}} default {return {}}}
        }
        NewPortInstsIter {error "Unsafe flat proxy iterator"}
        NewPinsIter {
            set result {}
            foreach p [array names ::pins] {
                if {$p ne "oh" && [lindex $::pins($p) 0] eq $obj} {lappend result $p}
            }
            return $result
        }
        default {return [FixtureObjects $obj $create $next $destroy]}
    }
}
rename ::QuickToolsDbo::String ::QuickToolsDbo::FixtureString
proc ::QuickToolsDbo::String {obj method args} {
    if {$method eq "GetName" && [info exists ::netNames($obj)]} {return $::netNames($obj)}
    if {$method eq "GetName" && [info exists ::connectors($obj)]} {return [lindex $::connectors($obj) 1]}
    if {$method eq "GetPinNumber"} {return [lindex $::pins($obj) 1]}
    return [FixtureString $obj $method]
}
proc ::PartPreview::ReadString {object field args} {
    if {$field eq "Reference"} {return $::refs($object)}
    if {$field eq "Number"} {return [lindex $::pins($object) 1]}
    return ""
}

set owner [lindex [::QuickParts::Current] 0]
foreach {cnt issues incomplete} [::NetReview::Collect $owner] break
check {$cnt==10 && $incomplete==3 && $calls eq ""} "Read-only coverage $cnt $incomplete $calls $issues"
foreach issue $issues {
    set kind [lindex $issue 0]
    set name [lindex $issue 1 1]
    set by($kind,$name) $issue
    lappend kinds($kind) $name
}
check {[lsort $kinds(single)] eq {PGOOO SIGNAL UART_RX VDD_MAIN}} "Same-name nets merged or hidden pin lost"
check {[lindex $by(single,VDD_MAIN) 1 2]==1 && [string first "\u5168\u5C40" [lindex $by(single,VDD_MAIN) 1 0]]==0} "Power endpoint"
check {$kinds(test) eq "PGOOD" && [lindex $by(test,PGOOD) 1 2]==2} "TP is still a physical pin"
check {$kinds(nc) eq "NC_NET"} "NC flag"
check {[info exists by(orphan,FLOAT)] && [info exists by(empty,OPEN)] && [info exists by(cross,OPEN)]} "Missing connector"
check {[info exists by(incomplete,IO_A)] && [info exists by(incomplete,RET)] && ![info exists by(single,RET)]} "Unverified shown as single"
check {[info exists by(name,PGOOO)]} "Letter typo"
set faux {}
foreach n {DATA1 DATA2 CLK_A CLK-A} {lappend faux [list 123 $n 0 [list [list U1 1 {} 0]] {} {}]}
check {[llength [::NetReview::Spelling $faux]]==1} "Numeric change or separator spelling"
puts "PASS: primitive ports, power, duplicates, hidden pins, test points, explicit NC, same-name separation, unassigned symbols and spelling"
::NetReview::Locate $owner $by(single,VDD_MAIN)
check {$selected eq "a"} "Pin target"
set pins(og) {m {} p1}
set unnumbered [::NetReview::ReadFlat n4]
check {[::NetReview::Single $unnumbered] && [lindex $unnumbered 3 0 1] eq "\u672A\u7F16\u53F7"} "Missing pin label treated as a number"
set pins(og) {m 2 p1}
set before $calls
set members(n1) {oa oc}
check {[catch {::NetReview::Locate $owner $by(single,VDD_MAIN)}] && $before eq $calls} "Changed endpoint selected"
set members(n1) {oa ob}
::NetReview::Locate $owner $by(orphan,FLOAT)
check {$selected eq "cz" && $nativePage eq "p2"} "Cross page symbol"
set before $calls
check {[catch {::NetReview::Locate $owner $by(single,UART_RX)}] && $calls eq $before} "Hidden pin selection guessed"
set nativeDesign another
check {[catch {::NetReview::Locate $owner $by(single,VDD_MAIN)}] && $before eq $calls} "Switched design"
set nativeDesign d; set nativePage p1
set badTable 1
check {[catch {::NetReview::Collect $owner}]} "Missing flat table accepted"
set badTable 0
unset ::IterDefs_PRIMITIVES
check {[catch {::NetReview::Collect $owner}]} "Missing primitive enumeration"
set ::IterDefs_PRIMITIVES 19
puts "PASS: re-read before jump, connector placement, hidden targets and unavailable views"
# Two placements on one page can coexist with a valid endpoint on another.
# Use actual symbol text, not the flat net name. Do not merge separators,
# duplicate iterator hits, blank names or identical page names in other sheets.
set ca [list off {Main A} 101 {D[0]} ""]
set cb [list off {Main A} 102 { d[0] } ""]
set cc [list off {Main B} 103 {D[0]} ""]
set cd [list off {Sub A} 104 {D[0]} ""]
set other [list [list off {Main A} 105 {} ""] [list off {Main A} 106 " " ""] \
    [list off {Main A} 107 CLK_A ""] [list off {Main A} 108 CLK-A ""]]
check {[::NetReview::DuplicateGroups [concat [list $ca $cc $cd $ca] $other]] eq {}} "False duplicate across pages or iterators"
check {[::NetReview::DuplicateGroups [list $cb $ca $ca $cd $cc]] eq [list [list $ca $cb]]} "Case or bus notation lost"
set connectors(cx) {911 OPEN}
set connectors(cz) {913 { open }}
set groupName(cx) n8
set more(p2) {cy cz cy}
foreach {n all unresolved} [::NetReview::Collect $owner] break
set duplicates {}
foreach item $all {
    if {[lindex $item 0] eq "duplicate"} {lappend duplicates $item}
    check {[lindex $item 0] ne "cross" || [lindex $item 1 1] ne "OPEN"} "Two pages incorrectly marked as one"
}
check {$n==10 && [llength $duplicates]==2} "Expected two targets on page 2 even with a peer on page 1"
foreach item $duplicates {
    check {[lindex $item 1 2] eq "\u2014" && [lindex $item 1 3] eq "P10. Signals" && [llength [lindex $item 3]]==2} "Misleading count or page"
    set name [lindex $item 2 2]
    set duplicate($name) $item
}
::NetReview::Locate $owner $duplicate(912)
check {$selected eq "cy" && $nativePage eq "p2"} "First duplicate"
::NetReview::Locate $owner $duplicate(913)
check {$selected eq "cz" && $nativePage eq "p2"} "Unassigned duplicate"
set before $calls; set nativePage p1
set connectors(cz) {913 RENAME}
check {[catch {::NetReview::Locate $owner $duplicate(912)}] && $calls eq $before && $nativePage eq "p1"} "Changed sibling selected"
set connectors(cz) {913 OPEN}
set more(p2) cy
check {[catch {::NetReview::Locate $owner $duplicate(912)}] && $calls eq $before} "Removed sibling selected"
unset more(p2)
# A bus symbol still has a displayed name, but is excluded from physical pin counts.
set ::DboBaseObject_NET_BUS 42
set ::asBus 1
foreach {n all unresolved bus} [::NetReview::Collect $owner] break
set dupCount 0
foreach item $all {if {[lindex $item 0] eq "duplicate"} {incr dupCount}}
check {$bus==1 && $dupCount==2 && $n==10} "Bus and unassigned symbol"
unset ::DboBaseObject_NET_BUS ::asBus
set connectors(cx) {911 RET}; set groupName(cx) n7; set connectors(cz) {913 FLOAT}
set nativePage p1
puts "PASS: page-local name groups, physical and orphan targets, case, buses, sibling recheck"
::NetReview::Build
set w $::NetReview::w
update
$w.top.kinds.k5 invoke
check {[llength $::NetReview::visible]==3} "Incomplete count"
$w.top.kinds.k1 invoke
check {[llength $::NetReview::visible]==4} "Single filter"
$w.top.head.query insert end vdd
check {[llength $::NetReview::visible]==1} "Search"
$w.bar.hide invoke
check {![llength $::NetReview::visible] && [$w.bar.export cget -state] eq "disabled"} "Temporary ignore"
$w.bar.restore invoke
check {[llength $::NetReview::visible]==1} "Restore issues"
set ::out [file join $::env(TEMP) net-review-[pid].xlsx]
if {[info exists ::env(OQT_XLSX_TEST)]} {set ::out $::env(OQT_XLSX_TEST)}
proc tk_getSaveFile {args} {return $::out}
$w.bar.export invoke
check {[file size $::out]>800} "No report"
if {![info exists ::env(OQT_XLSX_TEST)]} {file delete $::out}
set safe [::QuickReports::Xml Title {Name Code} [list [list {=1+1} 0012]]]
check {[string first "<f>" $safe]<0 && [string first {>0012</t>} $safe]>=0} "Excel changed input data"
check {[catch {::QuickReports::Xml Title {Test} {{a b}}}]} "Ragged row"
set badTable 1; $w.top.head.scan invoke
check {[$w.status cget -fg] eq "#ab391b" && ![llength $::NetReview::issues]} "Failed scan kept stale data"
closesafe $w
check {![llength [trace vinfo ::NetReview::text]]} "Trace cleanup"
puts "PASS: UI search, ignore, re-enable, failed scan, safe XLSX and teardown"

# Use actual click bindings in Tk and a stand-in for the async native helper.
set ::env(ORCAD_CAPTCL_ADOPT_CHILD) 1
set ownerCalls {}; set raiseCount 0; set remapped 0
proc ::NetNavigator::open {command mode} {
    set w $::NetReview::w
    lappend ::ownerCalls [list [lindex $command 2] [lindex $command 3] [lindex $command 4] [wm state $w] [wm title $w]]
    return [::open [list | [info nameofexecutable] << {exit 0}] r]
}
proc ::NetNavigator::RaiseAfterJump {w id} {incr ::raiseCount}
set badTable 0
set nativePage p1
set connectors(cz) {913 OPEN}
::NetReview::Build
set until [expr {[clock clicks -milliseconds]+3000}]
while {!$::QuickTable::data($w,owned) && [clock clicks -milliseconds]<$until} {update; after 5}
update
set label "\u5168\u8BBE\u8BA1\u7F51\u7EDC\u68C0\u67E5 \u00B7 \u53EA\u8BFB"
check {$::QuickTable::data($w,owned) && $ownerCalls eq [list [list --own-net-review [pid] [expr {wide([winfo id $w])}] normal $label]]} "Window ownership request: $ownerCalls"
bind $w <Unmap> {if {"%W" eq $::NetReview::w} {incr ::remapped}}
set table $w.table
set line $::QuickTable::data($table,line)
check {[winfo width $w] <= 86*$::QuickTable::data($table,em) && ![winfo ismapped $table.x] &&
       [::QuickTable::Page $table] >= 5 && [winfo height $w] < 24*[font metrics $::QuickTable::face -linespace]} "Compact geometry"
foreach button [list $w.bar.export $w.top.kinds.k7] {
    check {[winfo ismapped $button] && [winfo x $button]+[winfo width $button] <= [winfo width [winfo parent $button]]} "Clipped controls"
}
proc doubleClickReview {body y time} {
    foreach offset {0 90} {
        set press [expr {$time + $offset}]
        event generate $body <ButtonPress-1> -x 8 -y $y -time $press
        event generate $body <ButtonRelease-1> -x 8 -y $y -time [expr {$press + 40}]
        update
    }
}
$w.top.kinds.k3 invoke
set crossCount [llength $::NetReview::visible]
$w.top.kinds.k7 invoke
update
check {$crossCount>2 && [llength $::NetReview::visible]==2} "Duplicate and combined cross-page filters"
set initial [$table.body find all]
doubleClickReview $table.body 5 2000
check {$nativePage eq "p2" && $selected eq "cy" && [$table.body find all] eq $initial && !$raiseCount && !$remapped} "Owned review flicker or wrong target"
doubleClickReview $table.body [expr {$line+5}] 4000
check {$selected eq "cz" && !$raiseCount && !$remapped} "Second target"
set before $calls
doubleClickReview $table.body [expr {2*$line+5}] 6000
check {$before eq $calls} "Blank area activated a target"
$w.bar.hide invoke
check {[llength $::NetReview::visible]==1 && [lindex [::NetReview::At 0] 2 2] eq "912"} "Ignore should hide one occurrence"
$w.bar.restore invoke
$w.top.kinds.k0 invoke
update
# Leave a sliver of the next row visible, then exercise the real second press.
set newHeight [expr {[winfo height $w]-[winfo height $table.body]+4*$line+12}]
wm geometry $w "[winfo width $w]x$newHeight"
update
set i [::QuickTable::Page $table]
set y [expr {$i*$line+4}]
check {$y < [winfo height $table.body] && $i+1 < [llength $::NetReview::visible]} "Fixture did not create a partial row"
set ::clicked -1
set ::QuickTable::data($table,open) {set ::clicked}
doubleClickReview $table.body $y 8000
check {$::clicked==$i} "Revealing the partial row activated its neighbor"
set ::QuickTable::data($w,owned) 0
::QuickTable::KeepVisible $w
set ::QuickTable::data($w,owned) 1
update
check {!$raiseCount} "Late owner confirmation raised the window"
set ::QuickTable::data($w,owned) 0
::QuickTable::KeepVisible $w
update
check {$raiseCount==1} "Missing fallback for unavailable owner"
closesafe $w
check {![info exists ::QuickTable::data($w,owned)]} "Owner state leaked"
puts "PASS: compact review, owned double-click, no remap, no repaint, partial row, filters, restore and fallback"
