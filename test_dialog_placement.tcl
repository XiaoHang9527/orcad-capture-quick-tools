# Real Tk, synthetic monitor layouts and intercepted native dialogs. No designs.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {
    error "Use standalone tclsh only"
}
package require Tk
wm withdraw .
proc check {condition reason} {if {![uplevel 1 [list expr $condition]]} {error $reason}}
proc bgerror {message} {puts stderr $::errorInfo; exit 1}
set root [file join $::env(TEMP) "Oqt-Placement-[pid]-[clock clicks]"]
if {[file exists $root]} {error "Expected a unique test directory"}
file mkdir $root
foreach key {LOCALAPPDATA TEMP TMP} {set ::env($key) $root}
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
set area {945 -1082 2865 -50}
set queries 0
proc ::NetNavigator::WorkArea {w} {incr ::queries; return $::area}
check {[::QuickDialogs::Center $area 600 600] eq "+1605+-866"} "Above primary"
check {[::QuickDialogs::Center {-2560 0 0 1440} 600 600] eq "+-1580+420"} "Left of primary"
check {[::QuickDialogs::Center {1920 20 3840 1060} 600 600] eq "+2580+240"} "Right of primary"
check {[::QuickDialogs::Center {-280 900 1000 1620} 1600 800] eq "+-280+900"} "Small work area"
puts "PASS: signed monitor origins, taskbar and oversize placement"
# Keep Tk's real window manager for sizing. Check absolute requests even when
# this test machine does not actually have a second display at that location.
rename ::wm ::tkRealWm
proc ::wm {op w args} {
    if {$op eq "geometry" && [llength $args]} {set ::requests($w) [lindex $args 0]}
    return [uplevel 1 [linsert $args 0 ::tkRealWm $op $w]]
}
proc inspectPosition {w} {
    check {[winfo exists $w] && [winfo ismapped $w]} "Dialog did not map"
    check {$::requests($w) eq [::QuickDialogs::Center $::area [winfo reqwidth $w] [winfo reqheight $w]]} "Unexpected geometry"
}
set nativeCalls 0
proc fakeNative {args} {
    array set opts $args
    incr ::nativeCalls
    set ::lastOwner $opts(-parent)
    set ::lastArgs $args
    check {[winfo ismapped $::lastOwner]} "Unmapped owner"
    if {[string match .oqtOwner* $::lastOwner]} {
        check {$::requests($::lastOwner) eq "1x1[::QuickDialogs::Center $::area 1 1]"} "Wrong owner monitor"
    }
    if {[info exists opts(-message)] && $opts(-message) eq "fail"} {error "simulated dialog error"}
    return cancel
}
proc ::tk_messageBox args {return [eval [linsert $args 0 fakeNative]]}
proc ::tk_getSaveFile args {eval [linsert $args 0 fakeNative]; return ""}
proc ::tk_dialog args {error "Unexpected help fallback"}
set h $::QuickKeys::Window
set k $::QuickKeys::Window
::QuickToolsHelp::Show
update idletasks
inspectPosition $h
set helpId [winfo id $h]
check {[string first "+-" $requests($h)]>=0 && $nativeCalls==0} "Help not on upper screen"
::QuickKeys::Show
update idletasks
inspectPosition $k
set settingsId [winfo id $k]
check {$helpId eq $settingsId && $::QuickKeys::Page eq "options"} "Settings not in help window"
::QuickKeys::Change 13 Ctrl+F2
set draft $::QuickKeys::Draft
set area {-1920 0 0 550}
::QuickToolsHelp::Show
::QuickKeys::Show
update idletasks
foreach w [list $h $k] {
    inspectPosition $w
    check {[string match "+-*" $requests($w)] && [winfo ismapped $w.y]} "No left-screen placement or vertical scroll"
    check {[winfo reqheight $w]<550} "Dialog taller than screen"
}
check {$draft eq $::QuickKeys::Draft && [winfo id $h] eq $helpId && [winfo id $k] eq $settingsId && $queries==4} "Reuse lost unsaved shortcut or cached old display"
set area {0 0 3000 2400}
::QuickToolsHelp::Show
::QuickKeys::Show
update idletasks
check {![winfo ismapped $h.y] && ![winfo ismapped $k.y]} "Stale scrollbars"
puts "PASS: actual help and settings controls, reopen on new monitor, draft and scrollbars"
set area {-1920 -30 0 1020}
proc ::TitleBlockSync::GetCurrentDoc {} {return "Read only"}
proc closePrompt {} {
    set w .orcadTitleBlockSync
    inspectPosition $w
    set ::promptSeen 1
    $w.buttons.cancel invoke
}
set promptSeen 0
after 60 closePrompt
check {[::TitleBlockSync::PromptDialog] eq "" && $promptSeen && ![winfo exists .orcadTitleBlockSync]} "Cancel changed a project"
puts "PASS: title block entry positioned before modal wait and cancelled"
set literal {net with spaces [error bad] $x}
set response [::QuickDialogs::Native tk_messageBox -type okcancel -default cancel -message $literal]
array set replay $lastArgs
check {$response eq "cancel" && $replay(-default) eq "cancel" && $replay(-message) eq $literal} "Confirmation semantics"
check {![winfo exists $lastOwner] && [wm state .] eq "withdrawn"} "Temporary owner remains"
check {[::SelectedPinNetExport::ChooseOutputFile] eq "" && ![winfo exists $lastOwner]} "File dialog owner"
check {[catch {::QuickDialogs::Native tk_messageBox -message fail} err] && $err eq "simulated dialog error" &&
    $nativeCalls==3 && ![winfo exists $lastOwner]} "Retried or swallowed dialog error"
::QuickDialogs::Native tk_messageBox -parent $k -message "existing owner"
check {$lastOwner eq $k && [winfo exists $k] && [wm state .] eq "withdrawn"} "Lost existing parent"
puts "PASS: native parent selection, cancellation, cleanup and safe argument forwarding"
destroy $h
file delete -force -- $root
