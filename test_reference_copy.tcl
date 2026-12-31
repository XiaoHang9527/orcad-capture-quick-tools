# Standalone mock. Never source in Capture. Never access the desktop clipboard.
if {[llength [info commands RegisterAction]] || [llength [info commands clipboard]]} {
    error "Run the selection mock in a new tclsh without Capture or Tk"
}
proc assert {condition reason} {if {![uplevel 1 [list expr $condition]]} {error $reason}}
set registrations 0
proc RegisterAction {id enabler key command scope} {
    if {$id eq "_cdnOrSchViewCmdComplete"} {
        incr ::registrations
        set ::gate $enabler; set ::listener $command
    }
    if {$key ne ""} {set ::keys($key) $command}
}
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
source $entry
assert {$registrations==1 && $::ReferenceCopy::Mode eq "off"} "Expected a single listener and opt-in copying"
assert {![info exists ::keys(Alt+Shift+R)] && ![info exists ::keys(Alt+Shift+A)]} "Reference copy should be unbound by default"
set ::PartPreview::Enabled 0
set ::active 1; set ::page pageOne; set ::point {-450 200}
set ::selection {}; set ::reads 0; set ::writes 0; set ::logs {}; set ::clipboardText untouched
set ::fail {}; set ::sequence 0
array set ::refs {r1 R1 r2 R2 r10 R10 c C2 unit1 U301 unit2 U301 tpA TP1A tpB TP1B
    duplicate r1 bad R? invalid {C3,C4} empty {} fallback FB2 literal {X$[3]} }
set ::DboBaseObject_PLACED_INSTANCE 33
proc IsSchematicViewActive {} {return $::active}
proc GetActivePage {} {return $::page}
proc GetSelectedObjects {} {
    if {$::fail eq "selection"} {error "selection error"}
    return $::selection
}
proc winfo {what target} {assert {$what eq "pointerxy"} "Wrong pointer call"; return $::point}
proc DboBaseObject_GetObjectType {obj} {expr {[info exists ::refs($obj)] ? 33 : 8}}
proc DboTclHelper_sMakeCString {{text ""}} {
    set ptr s[incr ::sequence]; set ::buffers($ptr) $text; return $ptr
}
proc DboTclHelper_sGetConstCharPtr {ptr} {return $::buffers($ptr)}
proc DboTclHelper_sDeleteCString {ptr} {unset ::buffers($ptr)}
proc DboState_WriteToSessionLog {ptr} {lappend ::logs $::buffers($ptr)}
proc ReadPart {obj method args} {
    incr ::reads
    if {$method eq "GetId"} {return 123}
    if {$method eq "GetPartValue"} {return}
    if {$::fail eq "change"} {set ::selection {}}
    if {$method eq "GetEffectivePropStringValue"} {
        if {$::buffers([lindex $args 0]) ne "Reference" || $obj eq "fallback"} {return}
    } elseif {$method ne "GetReference"} {error "Unexpected method $method"}
    set ::buffers([lindex $args end]) $::refs($obj)
    return
}
foreach obj [array names ::refs] {interp alias {} $obj {} ReadPart $obj}
proc clipboard {op args} {
    if {$::fail eq $op} {error "clipboard busy"}
    switch -- $op {
        clear {set ::clipboardText ""; incr ::writes}
        append {
            assert {[llength $args]==2 && [lindex $args 0] eq "--"} "Clipboard argument quoting"
            append ::clipboardText [lindex $args 1]
        }
        get {if {$::fail eq "mismatch"} {return overwritten}; return $::clipboardText}
        default {error "Unknown clipboard operation $op"}
    }
}
proc fire {event} {if {[$::gate $event]} {$::listener $event}}
proc drag {items} {
    set ::point {-400 120}; fire OnLButtonDown
    set ::selection $items; set ::point {-60 90}; fire OnLButtonUp
}
proc selectBox {items} {drag $items; update idletasks}
proc logged {phrase} {expr {[string first $phrase [lindex $::logs end]]>=0}}

selectBox {r2 c}
assert {$::writes==0 && $::reads==0} "Copy ran while off"
::ReferenceCopy::ToggleReplace
assert {$::ReferenceCopy::Mode eq "replace" && $::writes==0} "Enabling changed clipboard"
drag {wire r10 unit1 r1 duplicate unit2 power r2 label r2 tpB tpA bad empty invalid}
assert {$::reads==0 && $::writes==0} "Selection read inside native callback"
update idletasks
assert {$::clipboardText eq "R1,R2,R10,TP1A,TP1B,U301" && $::writes==1} "Wrong filtering, ordering, suffix or grouping"
assert {[logged $::clipboardText] && [logged "\u672A\u7F16\u53F7"] && [logged "\u5DF2\u590D\u5236"] && [logged "6 \u4E2A\u4F4D\u53F7"]} "Missing Chinese selection summary"
selectBox {c}
assert {$::clipboardText eq "C2" && $::writes==2} "Single-part drag or replacement failed"
puts "PASS: registered replacement shortcut, deferred reads, mixed selection, natural sort and whole-reference dedup"
selectBox {wire text power}
selectBox {}
selectBox {bad invalid}
assert {$::writes==2 && $::clipboardText eq "C2"} "Empty or invalid selection touched clipboard"
set ::selection r1; fire OnLButtonDown; fire OnLButtonUp; update idletasks
set ::selection r2; fire OnLButtonUp; update idletasks
assert {$::writes==2} "Click without drag overwrote clipboard"
set ::selection {r10 r2}; fire OnLButtonUp; update idletasks
assert {$::clipboardText eq "R2,R10"} "Missing release-only compatibility"
set ::selection fallback; fire SelectBlock; fire OnLButtonUp; update idletasks
assert {$::writes==4 && $::clipboardText eq "FB2"} "Block event duplicated or fallback getter lost"
selectBox literal
assert {$::clipboardText eq {X$[3]}} "Reference evaluated as a script"
puts "PASS: empty boxes, clicks, block and release-only events, getter fallback and literal clipboard data"
set before $::writes
set ::active 0; selectBox {r1 r2}; set ::active 1
drag {r1 r2}; set ::page pageTwo; update idletasks
set ::fail change; selectBox {r1 r2}
set ::fail selection; selectBox {r1 r2}
assert {[logged "\u63D0\u53D6\u4F4D\u53F7\u5931\u8D25"] && !$::ReferenceCopy::Busy} "Selection error leaked busy flag"
set ::fail {}; drag {r2}; ::ReferenceCopy::ToggleReplace; update idletasks
assert {$::writes==$before && $::ReferenceCopy::Mode eq "off"} "Stale or disabled selection written"
puts "PASS: stale page, changed selection, non-schematic, selection failure and cancellation"
::ReferenceCopy::ToggleReplace
foreach ::fail {clear append mismatch get} {
    selectBox {r10 r1}
    assert {[logged "\u590D\u5236\u5230\u526A\u8D34\u677F\u5931\u8D25"] && [logged "R1,R10"] && ![logged "\u5DF2\u590D\u5236"]} "False clipboard success"
}
set ::fail {}; selectBox {r10 r1}
assert {$::clipboardText eq "R1,R10" && [logged "\u5DF2\u590D\u5236"]} "No recovery on next gesture"
::ReferenceCopy::ToggleReplace
assert {![array size ::buffers]} "CString leaked"
puts "PASS: clipboard failure, mismatched readback, retry on next gesture and pointer cleanup"

array set ::owner {pageOne designA pageTwo designA pageThree designB lost NULL}
proc PageCall {page method} {
    assert {$method eq "GetContainingLib"} "Unexpected page method"
    return $::owner($page)
}
foreach p [array names ::owner] {interp alias {} $p {} PageCall $p}
set ::page pageOne
set before $::writes
::ReferenceCopy::ToggleAdd
assert {$::ReferenceCopy::Mode eq "add" && $::writes==$before} "Accumulation should start empty"
selectBox {r10 unit1 wire r1}
assert {$::clipboardText eq "R1,R10,U301" && [logged "\u65B0\u589E 3 \u4E2A"]} "First group was not isolated"
set ::page pageTwo
selectBox {unit2 r2 duplicate bad}
assert {$::clipboardText eq "R1,R2,R10,U301" && [logged "\u65B0\u589E 1 \u4E2A"] && [logged "\u7D2F\u8BA1 4 \u4E2A"]} "Cross-page duplicates/order"
selectBox {unit2 r2}
assert {[logged "\u65B0\u589E 0 \u4E2A"] && [logged $::clipboardText]} "Repeated selection should report no additions"
selectBox {}
selectBox {empty invalid bad}
set ::page lost; set before $::writes
selectBox {c}
assert {$::writes==$before && [logged "\u65E0\u6CD5\u786E\u8BA4\u5F53\u524D\u8BBE\u8BA1"]} "Unknown owner must not mix projects"
set ::page pageOne; selectBox tpA
assert {$::clipboardText eq "R1,R2,R10,TP1A,U301"} "Blank selection or invalid owner erased collection"
set ::page pageThree; selectBox {r2 c}
assert {$::clipboardText eq "C2,R2" && [logged "\u5DF2\u5207\u6362\u8BBE\u8BA1"]} "Cross-design collection leaked"
puts "PASS: accumulation across pages, case-insensitive duplicates, empty selection, missing and different designs"
set ::fail clear; selectBox {tpA}
assert {[logged "C2,R2,TP1A"] && [logged "\u590D\u5236\u5230\u526A\u8D34\u677F\u5931\u8D25"]} "Failed clipboard attempt lost log"
set ::fail {}; selectBox {tpB}
assert {$::clipboardText eq "C2,R2,TP1A,TP1B"} "Failed clipboard attempt dropped a valid selection"
drag {r10}; ::ReferenceCopy::ToggleReplace; update idletasks
assert {$::clipboardText eq "C2,R2,TP1A,TP1B" && ![llength $::ReferenceCopy::Collected]} "Changing modes must cancel pending work and forget the list"
selectBox {r10}; selectBox {c}
assert {$::clipboardText eq "C2"} "Replace after add"
::ReferenceCopy::ToggleAdd; selectBox {unit1}
assert {$::clipboardText eq "U301"} "Fresh accumulation mixed other mode values"
::ReferenceCopy::ToggleAdd
assert {$::ReferenceCopy::Mode eq "off" && $::clipboardText eq "U301" && ![llength $::ReferenceCopy::Collected]} "Toggle off must preserve clipboard only"
::ReferenceCopy::ToggleAdd; selectBox r2
assert {$::clipboardText eq "R2"} "Restart collection"
::ReferenceCopy::ToggleAdd
assert {![array size ::buffers]} "Leaked selection strings"
puts "PASS: failed copy retained in list, switching modes, cancelling queued work and starting fresh"

::ReferenceCopy::ToggleReplace
set before $::writes
set ::page pageOne; set ::selection {r1 c}
fire OnLButtonDown; fire SelectBlock
set ::page pageTwo; set ::selection {r2}; fire OnLButtonUp; update idletasks
assert {$::writes==$before} "Block on previous page was misdirected by a delayed release"
set ::selection {wire r1}; fire OnLButtonUp; update idletasks
assert {$::writes==$before} "Release without a drag treated wire plus part as multiple components"
set ::selection {r1 r2}
fire OnLButtonDown; fire SelectBlock; update idletasks; fire OnLButtonUp; update idletasks
assert {$::writes==$before+1} "Block notification duplicated by subsequent release"
drag {r1 r2}; update idletasks; fire SelectBlock; update idletasks
assert {$::writes==$before+2} "Release duplicated by subsequent block notification"
selectBox {r1 r2}
assert {$::writes==$before+3} "A fresh gesture repeating the same selection must copy again"
puts "PASS: split notifications, cross-page stale events and multi-part fallback"

# The preview and reference copy share the same native action.
proc DboState {} {return dummyState}
proc dummyState {method args} {return 1}
set ::PartPreview::Enabled 1
set ::selection {r1}
set before $::writes
fire OnLButtonDown; fire OnLButtonUp; update idletasks
assert {$::writes==$before && [logged "\u5668\u4EF6\u53C2\u6570"] && [logged "R1"]} "Click preview was lost while copy was active"
selectBox {r1}
assert {$::clipboardText eq "R1" && [logged "\u5DF2\u590D\u5236"] && ![logged "\u5668\u4EF6\u53C2\u6570"]} "Single-part box also emitted preview"
::ReferenceCopy::ToggleReplace
set ::selection {r2}; fire OnLButtonUp; update idletasks
assert {[logged "\u5668\u4EF6\u53C2\u6570"] && [logged "R2"] && $::clipboardText eq "R1"} "Disabling copy altered click preview"
assert {![$::gate OnLButtonDown] && ![$::gate SelectBlock] && ![$::gate OnMouseWheel]} "Copy kept listening after toggle off"
assert {![array size ::buffers] && $::ReferenceCopy::Expire eq "" && $::ReferenceCopy::Pending eq ""} "Unexpected timer or CString after exit"
puts "PASS: click previews coexist with box copying and remain enabled after leaving the mode"
