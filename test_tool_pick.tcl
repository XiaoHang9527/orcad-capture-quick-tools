# Real Tk controls, real action enablers, simulated Capture selections.
# No user preferences, database, network access, clipboard or global keys.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {error "Standalone only"}
package require Tk
wm withdraw .
proc check {condition why} {if {![uplevel 1 [list expr $condition]]} {error $why}}
proc bgerror {why} {puts stderr $::errorInfo; exit 1}
set root [file join $::env(TEMP) "Oqt pick [pid]-[clock clicks]"]
if {[file exists $root]} {error "Expected empty folder"}
file mkdir $root
foreach key {TEMP TMP LOCALAPPDATA} {set ::env($key) $root}
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
# A failed mock precondition must fail here instead of blocking on a native dialog.
proc ::QuickDialogs::Native args {lappend ::dialogs $args; incr ::warnings}
set dialogs {}; set warnings 0
set selection {}; set page A; set active 1; set calls {}; set notes {}
set bad 0; set copies 0; set nested 0; set fault 0
array set types {a 13 b 13 c 13 wire 20 line 20 label 23 conn 38 conn2 38}
proc a {method state} {return 101}
proc DboState {} {return status}
proc status {method} {return 1}
proc GetActivePage {} {return $::page}
proc IsSchematicViewActive {} {return $::active}
proc GetSelectedObjects {} {if {$::bad} {error "No selection"}; return $::selection}
proc DboBaseObject_GetObjectType {object} {return $::types($object)}
proc ::OrCADQuickTools::Log {msg} {lappend ::notes $msg}
proc ::QuickPalette::Attach args {}
proc ::ReferenceCopy::CopyText {value} {incr ::copies}
proc invoke {id} {$::w.$id invoke}
proc emit {cmd} {
    if {[::PartPreview::NeedsCallback $cmd]} {::PartPreview::OnCommand $cmd}
}
proc selectNow {objects {event OnLButtonUp}} {
    set ::selection $objects
    emit $event
    update idletasks
}
proc idle {} {
    expr {[::QuickPick::Active] eq "" && ![::QuickPick::Continuous] && !$::QuickPick::Busy &&
          $::QuickPick::Pending eq "" && $::QuickPick::Deadline eq "" && $::QuickPick::Pipe eq "" && $::QuickPick::Watch eq ""}
}
proc pause {ms} {
    after $ms {set ::waited 1}
    vwait ::waited
}
proc called {id args} {
    lappend ::calls [list $id $::selection]
    if {$::nested} {
        emit OnLButtonUp
        invoke navigate
        update
    }
    if {$::fault} {error "callback failed"}
}
set ::PartPreview::Enabled 0; set ::PartPreview::Registered 1
set w $::QuickPalette::Window
::QuickPalette::Show {0 0 1400 770}
update
rename ::QuickPick::StartEscape ::QuickPick::RealEscape
proc ::QuickPick::StartEscape {} {}
set ::QuickPick::Interval 85
foreach id {ncadd ncremove fix offpage navigate pins similar} {
    set cb [lindex $::QuickToolbar::Button($id) 3]
    rename $cb $cb.saved
    interp alias {} $cb {} called $id
}
foreach {id target} {ncadd a ncremove b offpage conn fix {a b} pins {a b wire} navigate wire similar a} {
    set selection {}; set calls {}
    invoke $id
    check {[::QuickPick::Active] eq $id && ![::QuickPick::Continuous] && [::QuickToolbar::IsChecked $id]} "Not armed $id"
    check {[$w.$id cget -bg] eq "#a8d4ff" && ![llength $calls]} "Visual state $id"
    selectNow label
    check {[::QuickPick::Active] eq $id && ![llength $calls]} "Wrong target accepted $id"
    emit OnLButtonDown
    set selection $target
    emit SelectBlock
    emit OnLButtonUp
    check {![llength $calls]} "Ran in native handler"
    update idletasks
    emit OnLButtonUp
    update idletasks
    check {[idle] && $calls eq [list [list $id $target]]} "Expected one execution for $id, got $calls"
}
puts "PASS: seven real Tk tools, non-target retry, down/box/up and one-shot cleanup with preview disabled"

# Exercise the actual Tk default button class, not only $widget invoke.
proc clickButton {b} {
    event generate $b <Enter> -x 5 -y 5
    event generate $b <ButtonPress-1> -x 5 -y 5
    event generate $b <ButtonRelease-1> -x 5 -y 5
}
set selection a;set calls {}
clickButton $w.fix
clickButton $w.fix
check {[::QuickPick::Continuous] && [::QuickPick::Active] eq "fix" && $calls eq {}} "Real double click"
clickButton $w.fix
check {[idle] && $calls eq {}} "Real click to stop"
puts "PASS: Tk press and release bindings arm continuous and cancel on a third click"

set selection {}; set calls {}
invoke navigate
selectNow {wire line}
check {[::QuickPick::Active] eq "navigate" && $calls eq {}} "Multiple wires accepted"
selectNow {}
selectNow wire
check {[idle] && $calls eq {{navigate wire}}} "Release-only wire failed"
set selection {}; set calls {}
invoke pins
selectNow {a b} SelectBlock
check {[idle] && $calls eq {{pins {a b}}}} "Box-only selection failed"
puts "PASS: selection rules, blank, wire, release-only and box-only builds"

set selection {a b}; set calls {}
invoke ncadd
check {![llength $calls]} "Preselection committed before double-click"
pause 130
check {[idle] && $calls eq {{ncadd {a b}}}} "Preselection failed"
set calls {}; invoke ncadd
set selection b
pause 130
check {[idle] && ![llength $calls]} "Stale preselection ran"
set selection a; invoke fix
selectNow c
pause 130
check {[idle] && ![llength $calls]} "A changed target inherited a pending write"
invoke fix
::QuickPick::Press fix
pause 130
check {![llength $calls]} "Mouse held on second press executed first click"
invoke fix
check {[::QuickPick::Continuous]} "Held double click"
::QuickPick::Cancel
puts "PASS: direct path revalidates preselection, drops changes during double-click window"

set selection a; set calls {}; set nested 1
invoke ncadd; invoke ncadd
check {[::QuickPick::Continuous] && [$w.ncadd cget -bg] eq "#a7ebd7"} "Double did not arm"
pause 130
selectNow a
check {$calls eq {}} "Double touched the previous selection"
selectNow b SelectBlock
selectNow b
selectNow {b c}
check {$calls eq {{ncadd b}}} "Late release or retained target ran again"
selectNow {}
selectNow c
check {$calls eq {{ncadd b} {ncadd c}} && [::QuickPick::Continuous]} "Continuous mode lost"
invoke ncadd
check {[idle]} "Click to exit"
set nested 0
puts "PASS: double-click, repeated operations, overlapping selections, nested callbacks, late release and stop"

set selection {}; set calls {}
invoke offpage
set selection conn
emit OnLButtonUp
set page B
update idletasks
check {[idle] && $calls eq {}} "Queued write crossed page"
invoke fix; set page C
pause 230
check {[idle]} "Page watcher did not release"
set selection {}; invoke pins
set old $::QuickPick::Serial
invoke fix
::QuickPick::Flush $old a
check {[::QuickPick::Active] eq "fix" && $calls eq {}} "Stale event reached next tool"
set active 0; emit OnLButtonUp; set active 1
check {[idle]} "Lost drawing"
invoke fix; set bad 1; emit OnLButtonUp; set bad 0
check {[idle] && $calls eq {}} "Invalid selection"
set selection {}; invoke offpage; set selection conn; emit OnLButtonUp; set selection conn2
update idletasks
check {[idle] && $calls eq {}} "Replaced selection processed after idle"
set selection {a b}
invoke ncadd
::QuickPick::Press ncadd
selectNow c
check {[idle] && $calls eq {}} "Held button sent write to drawing"
invoke fix
::QuickPick::Press fix
::QuickPalette::Release $w.fix -1 10
check {[idle] && $calls eq {}} "Release outside retained timer"
set selection {}
invoke ncadd
set selection {a b c}
emit OnLButtonDown
selectNow {a b}
check {$calls eq {} && [::QuickPick::Active] eq "ncadd"} "Ctrl deselection caused a write"
::QuickPick::Cancel
puts "PASS: stale callbacks, page/view changes, unavailable and replaced selections"

set selection {};set calls {}
invoke fix; emit Escape; selectNow a
check {[idle] && $calls eq {}} "Escape cancellation"
set selection {}; invoke fix; pause 130; invoke fix
check {[idle]} "Repeat click did not cancel"
set selection {}; invoke pins; ::QuickPalette::Hide
check {[idle]} "Hidden toolbar armed"
::QuickPalette::Show {0 0 1400 770}
set selection {}; invoke ncadd; ::QuickToolsHelp::Invoke ::QuickToolsHelp::Enabler
check {[idle]} "Menu dispatch"
set selection {}; invoke ncadd; set selection a
proc ::QuickToolsDbo::String {obj method args} {return $::val($obj)}
proc ::QuickToolsDbo::WriteStrings {obj method flag value} {set ::val($obj) $value}
proc DboTclHelper_sMakeCString {name} {return $name}
proc DboLibToDboDesign {lib} {return toolDesign}
proc toolDesign {method args} {
    if {$method eq "SaveSchematic"} {lappend ::ncEvents schematic;return status}
    if {$method eq "IsModified"} {return 1}
    error $method
}
proc toolSch {method page} {
    if {$method eq "SavePage" && $page eq $::page} {lappend ::ncEvents page; return status}
    error $method
}
proc C {method args} {
    switch -- $method {
        GetOwner {return toolSch}
        GetContainingLib {return toolLib}
        MarkModified {lappend ::ncEvents pageMark; return status}
        IsModified {return 1}
        default {error $method}
    }
}
proc selectedPart {id method args} {
    switch -- $method {
        GetOwner {return $::page}
        IsObjLocked - IsPropertyLockedForEditing {return 0}
        MarkModified {lappend ::ncEvents $id; return status}
        GetId {return 101}
        default {error $method}
    }
}
rename a {}
foreach obj {a b c} {interp alias {} $obj {} selectedPart $obj}
set ncEvents {}
set val(a) "10K"
set switches {}; set redraws 0
namespace eval ::ui {}
proc ::ui::PMActivate args {lappend ::switches pm}
proc OPage args {lappend ::switches open}
proc Menu name {
    if {$name eq "View::Zoom::Redraw"} {incr ::redraws} else {lappend ::switches $name}
}
::NCValuePrefix::Update 1
check {[idle] && $calls eq {} && $val(a) eq "NC,10K"} "Shortcut did not supersede toolbar"
check {!$warnings && $ncEvents eq {a pageMark page schematic} && $redraws == 1} "NC staging: $ncEvents $dialogs"
puts "PASS: Escape, second click, hidden palette, menu and keyboard override"

set selection {}; set calls {}; set fault 1
invoke offpage;invoke offpage;selectNow conn
set fault 0
check {[idle] && $calls eq {{offpage conn}}} "Failure left armed"
set selection {};set calls {}
set ::ReferenceCopy::Mode add
set ::ReferenceCopy::Collected {A A}
invoke pins
check {![::QuickToolbar::IsChecked accumulate]} "Mixed highlights"
selectNow {a b} SelectBlock
check {[::QuickPick::ConsumeTail OnLButtonUp]} "Late event got through to copy"
set savedNotes $notes
emit OnLButtonUp; update idletasks
check {$savedNotes eq $notes && !$copies} "Late event reached copy"
emit OnLButtonDown
check {![llength $::QuickPick::Tail]} "Tail ignored a fresh gesture"
check {[idle] && [::QuickToolbar::IsChecked accumulate] &&
    $::ReferenceCopy::Collected eq {A A} && !$copies && $calls eq {{pins {a b}}}} "Cross-tool consumption"
set ::ReferenceCopy::Mode off
puts "PASS: errors disarm, copy suspended without losing accumulated data"
# Run the real NC update on fake property storage, including its own failure path.
rename ::NCValuePrefix::Run {}
rename ::NCValuePrefix::Run.saved ::NCValuePrefix::Run
set warnings 0;set selection {};set val(a) "20K";set val(b) "30K";set val(c) "40K"
set ncEvents {}; set redraws 0
invoke ncadd;invoke ncadd
selectNow {a b} SelectBlock
check {$val(a) eq "NC,20K" && $val(b) eq "NC,30K" && $val(c) eq "40K" && [::QuickPick::Continuous]} "NC selection"
check {$ncEvents eq {a b pageMark page schematic}} "Batch NC must stage the selected page once: $ncEvents"
check {!$warnings && $redraws == 1 && ![llength $switches] && $page eq "C"} "Batch NC changed the drawing or refreshed more than once"
selectNow {}
selectNow a
check {$ncEvents eq {a b pageMark page schematic} && $redraws == 1 && [::QuickPick::Continuous]} "Repeated NC wrote or refreshed again"
proc ::QuickToolsDbo::WriteStrings args {error "write denied"}
selectNow c
check {$warnings==1 && $val(c) eq "40K" && [idle]} "Handled failure did not disarm"
rename ::OrCADQuickTools::ToggleOffPage {}
rename ::OrCADQuickTools::ToggleOffPage.saved ::OrCADQuickTools::ToggleOffPage
proc ::OffPageDirection::Log args {}
proc ::OffPageDirection::Execute {} {error "replacement test failure"}
set selection {};invoke offpage;invoke offpage;selectNow conn
check {$warnings==2 && [idle]} "Connector replacement error kept repeat on"
puts "PASS: actual NC command with mock storage and handled mutation failures disarm"

set selection {}; set calls {}
invoke pins;invoke pins
::QuickPick::ToggleDouble
check {[idle] && !$::QuickPick::DoubleEnabled} "Switch did not disarm"
set ::QuickPick::Initialized 0;set ::QuickPick::DoubleEnabled 1
::QuickPick::Initialize
check {!$::QuickPick::DoubleEnabled} "Preference lost"
set selection a;invoke pins
check {[idle] && $calls eq {{pins a}}} "No immediate execution when doubles disabled"
set selection {};invoke pins;invoke pins
check {[idle] && [llength $calls]==1} "Disabled double"
::QuickPick::ToggleDouble
set ::PartPreview::Registered 0
check {![::QuickToolbar::CanRun navigate]} "No listener but still armed"
set ::PartPreview::Registered 1
puts "PASS: persisted preference, immediate preselected click and no-listener guard"

# Use a real asynchronous pipe without observing any keyboard input.
set responder [file join $root reply.tcl]
set out [open $responder w]
puts $out {puts "ready 400"; flush stdout; after 30; puts escape; flush stdout; exit}
close $out
set selection {}; set calls {}
invoke fix; invoke fix
set pipe [open [list | [info nameofexecutable] $responder] r+]
fconfigure $pipe -blocking 0 -buffering line -translation auto -encoding ascii
set ::QuickPick::Pipe $pipe
fileevent $pipe readable [list ::QuickPick::ReadEscape $pipe $::QuickPick::Serial]
pause 550
check {[idle] && $::QuickPick::Interval==400 && $calls eq {}} "Escape helper response"
puts "PASS: asynchronous ready and Escape use the live operation only"
# A slow Windows double-click setting must apply on the very first gesture.
set out [open $responder w]
puts $out {puts "ready 800"; flush stdout; gets stdin; exit}
close $out
proc ::QuickPick::StartEscape {} {
    variable Pipe; variable Serial
    set Pipe [open [list | [info nameofexecutable] $::responder] r+]
    fconfigure $Pipe -blocking 0 -buffering line -translation auto -encoding ascii
    fileevent $Pipe readable [list ::QuickPick::ReadEscape $Pipe $Serial]
}
set ::QuickPick::Interval 85
set selection a; set calls {};invoke fix
pause 320
check {$calls eq {} && $::QuickPick::Interval==800} "First click ignored system timing"
invoke fix;check {[::QuickPick::Continuous] && !$::QuickPick::Awaiting} "System double interval"
::QuickPick::Cancel
puts "PASS: first double-click honors helper time and never writes to the old selection"
destroy $w
file delete -force -- $root
