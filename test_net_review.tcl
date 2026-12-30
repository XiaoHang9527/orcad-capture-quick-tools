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
proc DboBaseObject_GetObjectType {object} {if {[info exists ::connectors($object)]} {return 38}; return [objectType $object]}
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
