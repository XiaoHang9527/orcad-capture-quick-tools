# Standalone Tk test. Never execute in Capture or bind to its real frame.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {
    error "Standalone Tcl only"
}
package require Tk
wm withdraw .
proc check {condition reason} {if {![uplevel 1 [list expr $condition]]} {error $reason}}
proc bgerror {reason} {puts stderr $::errorInfo; exit 1}
set root [file join $::env(TEMP) "oqt-switch-[pid]-[clock clicks]"]
if {[file exists $root]} {error "Expected an isolated test folder"}
file mkdir $root
foreach name {LOCALAPPDATA TEMP TMP} {set ::env($name) $root}
set ::env(ORCAD_CAPTCL_ADOPT_CHILD) 0
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
proc ::NetNavigator::WorkArea {w} {return {0 0 1366 760}}
set area {0 0 1100 740}
proc ::QuickPalette::Bounds {} {return $::area}
set ::QuickPalette::Helper $entry
set w $::QuickKeys::Window
set bar $::QuickPalette::Window
set button $w.view.options.toolbar.switch
::QuickKeys::Open keys
update
::QuickKeys::Change 0 Ctrl+F2
set ::QuickKeys::Query Ctrl+F2
set draft $::QuickKeys::Draft
check {[::QuickKeys::Changed]} "Missing edit"
::QuickKeys::Tab options
update
set original [winfo id $w]

# Deterministic focus observations even under a non-interactive test runner.
# Actual mapping, stacking, dialog controls and host refresh timing use Tk.
rename ::focus ::testRealFocus
set active $w
proc ::focus {args} {
    if {[lindex $args 0] eq "-displayof"} {return $::active}
    if {[lindex $args 0] eq "-force"} {error "Forced focus"}
    if {[llength $args]==1} {set ::active [lindex $args 0]}
    return [uplevel 1 [linsert $args 0 ::testRealFocus]]
}
set ::QuickMenu::State verified
proc ::RefreshMenu {} {
    # Reproduce a host raising the floating bar after the button command.
    if {[::QuickPalette::Visible]} {raise $::bar; set ::active $::bar}
}
set ::QuickToolbar::Enabled 0
foreach expected {1 0 1 0} {
    $button invoke
    update
    check {[::QuickPalette::Visible] == $expected && $::QuickToolbar::Enabled == $expected} "Visibility"
    check {[winfo id $w] eq $original && [winfo viewable $button] && $::QuickKeys::Page eq "options"} "Options lost"
    check {$::QuickKeys::Draft eq $draft && $::QuickKeys::Query eq "Ctrl+F2"} "Lost edits or filter"
    check {!$expected || [wm stackorder $w isabove $bar]} "Toolbar covered options"
    check {$active eq $button && ![wm attributes $w -topmost] && [grab current $w] eq ""} "Bad focus or modal state"
}
puts "PASS: toolbar on/off from settings preserves window, z-order, focus, edits and search"

set area {}
$button invoke
update
check {$::QuickToolbar::State eq "waiting" && ![::QuickPalette::Visible]} "Expected a deferred show"
set area {0 0 1100 740}
after 550 {set ::ready 1}
vwait ::ready
update
check {[::QuickPalette::Visible] && [wm stackorder $w isabove $bar] && $active eq $button} "Retry covered settings"
set ticket [list $w $original $::QuickToolbar::ToggleSerial]
raise $bar
set active $bar
set channel [open $entry r]
::QuickPalette::OwnerDone $channel $ticket
update
check {[wm stackorder $w isabove $bar] && $active eq $button} "Late owner completion covered settings"
puts "PASS: late frame and owner completion preserve the settings dialog"

set active ""
::QuickPalette::RestoreSettings $ticket
check {$active eq ""} "Stole focus after switching out of Tk"
set active $w.view.options.wheel.switch
::QuickPalette::RestoreSettings $ticket
check {$active eq "$w.view.options.wheel.switch"} "Stole focus from another control"
::QuickKeys::Tab keys
::QuickPalette::RestoreSettings $ticket
check {$active eq $w && $::QuickKeys::Page eq "keys"} "Reopened options after changing tabs"
::QuickKeys::Tab options
::QuickToolbar::Toggle
check {![::QuickPalette::SettingsActive $ticket]} "Menu toggle did not invalidate delayed owner callbacks"
set area {}
$button invoke
destroy $w
set area {0 0 1100 740}
after 550 {set ::ready 2}
vwait ::ready
update
check {![winfo exists $w] && [::QuickPalette::Visible]} "Delayed show reopened a closed dialog"
puts "PASS: newer actions, tab changes, focus changes and close invalidate late raises"
rename ::focus {}
rename ::testRealFocus ::focus
destroy $bar
file delete -force -- $root
