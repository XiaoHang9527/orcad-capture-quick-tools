# Run only with standalone Tcl. Register mocks first; no live Capture or clipboard.
if {[llength [info commands RegisterAction]]} {error "Do not load tests into Capture"}
proc check {cond why} {if {![uplevel 1 [list expr $cond]]} {error $why}}
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
set cache [file join $::env(TEMP) "OrCAD Native Toolbar [pid]-[clock clicks]"]
if {[file exists $cache]} {error "Unsafe test folder"}
file mkdir $cache
set ::env(LOCALAPPDATA) $cache
set loads 0; set records {}; set shortcuts {}; set menus {}; set routed {}
proc RegisterAction {id enabler key command scope} {
    if {[info exists ::commands($id)]} {error "Duplicate registration $id"}
    if {$key ne ""} {lappend ::shortcuts $key}
    set ::commands($id) $command
    if {[string match OrCADQT_* $id]} {
        check {$key eq "" && $scope eq "" && [$enabler]} "Button reserved a shortcut or context"
    }
}
proc InsertXMLToolbar {row} {lappend ::records $row; return 1}
proc GetToolbarId {title} {
    if {$title ne "OrCAD Quick Tools"} {error "Wrong native toolbar name"}
    return 59408
}
proc LoadCustomToolBar {} {incr ::loads}
proc Menu {name} {lappend ::routed $name}
proc AddAccessoryMenu args {lappend ::menus $args}
proc clipboard args {error "Clipboard was not expected"}
proc bgerror {msg} {puts stderr $::errorInfo; exit 1}
source $entry
source $entry
set previous $::OrCADQuickTools::ScriptDirectory
foreach version {16.6 17.4} {
    set ::OrCADQuickTools::ScriptDirectory [file join . Cadence_SPB_$version tools capture tclscripts capAutoLoad]
    check {[file tail [file dirname [::QuickPreferences::Path toolbar.enabled]]] eq $version} "Relative path lost Capture version"
}
set ::OrCADQuickTools::ScriptDirectory $previous
check {$loads==0 && [llength $shortcuts]==14 && [lindex $shortcuts end] eq "Ctrl+F"} "Load before startup or missing actions"
update idletasks
check {$loads==1 && $::QuickToolbar::State eq "loaded"} "Native toolbar load failed"
set count 17
check {[llength $records]==$count+1} "Wrong number of native buttons"
set header [lindex $records 0]
check {[llength $header]==8 && [lrange $header 0 4] eq {ToolBar {OrCAD Quick Tools} {} {} RIGHT}} "Incorrect header"
set neighbor [expr {[info tclversion] eq "8.4" ? "Draw" : "Draw Electrical"}]
check {[lindex $header 5] eq $neighbor} "Wrong docking neighbor"
foreach button [lrange $records 1 end] {
    check {[lrange $button 0 1] eq {ToolBarItem {OrCAD Quick Tools}}} "Wrong target"
    set id [string range [lindex $button 2] 8 end]
    check {![info exists buttonSeen($id)]} "Duplicate button"
    set buttonSeen($id) 1
    set mode [expr {[lsearch -exact {replace accumulate offpage fix navigate similar ncadd ncremove pins} $id]>=0}]
    check {[llength $button] == 22+$mode} "Capture argument order"
    foreach {pos size} {10 16 12 24} {
        set path [lindex $button $pos]
        check {[file isfile $path] && [file size $path]==54+$size*$size*3} "Invalid bitmap"
    }
    foreach pos {16 17} {check {[info exists commands([lindex $button $pos])]} "Missing action"}
    if {$mode} {check {[info exists commands([lindex $button 22])]} "Missing check callback"}
    check {[string first "Alt+Shift+S" [lindex $button 18]]<0} "Native Signals cannot run from toolbar"
}
check {[string first "Alt+R" [lindex $::QuickToolbar::Button(fix) 1]]>=0 && [string first "Alt+Shift+R" [lindex $::QuickToolbar::Button(replace) 1]]<0} "Tooltip binding mismatch"
source $entry
update idletasks
check {$loads==1 && [llength $records]==$count+1} "Reload duplicated the toolbar"
puts "PASS: native records, registration, icon paths, docking, tooltips and single initialization"
set active 1; set selection {}; set clicked 0
proc IsSchematicViewActive {} {return $::active}
proc GetActivePage {} {return page1}
proc ::QuickPick::StartEscape {} {}
set ::QuickPick::DoubleEnabled 0
proc GetSelectedObjects {} {return $::selection}
proc DboBaseObject_GetObjectType {obj} {if {$obj eq "wire"} {return 20}; return 13}
proc ::NCValuePrefix::Run {} {incr ::clicked}
# Retrieve actual bound callbacks. Pass the optional argument supplied by Capture.
proc invoke {kind item} {set id [join [list OrCADQT $kind $item] _]; return [$::commands($id) dummy]}
invoke Run ncadd
check {$clicked==0 && [invoke CanRun ncadd] && [invoke IsChecked ncadd]} "Empty selection must arm, not edit"
invoke Run ncadd
check {![invoke IsChecked ncadd]} "Second press did not cancel"
set selection {part}
check {[invoke CanRun ncadd] && [invoke CanRun navigate] && ![::SignalsNavigation::Enabler]} "Part checks"
invoke Run ncadd
set selection {wire}
check {$clicked==1 && [invoke CanRun ncadd] && [invoke CanRun navigate] && ![::NCValuePrefix::Enabler]} "Wire checks"
set active 0
check {![invoke CanRun page] && [invoke CanRun help]} "Wrong window"
set active 1
invoke Run replace
check {[invoke IsChecked replace] && ![invoke IsChecked accumulate]} "No replace check"
invoke Run accumulate
check {![invoke IsChecked replace] && [invoke IsChecked accumulate]} "Stale replace check"
invoke Run accumulate
check {![invoke IsChecked accumulate] && $::ReferenceCopy::Mode eq "off"} "Did not stop"
puts "PASS: toolbar executes registered callback, observes selection and shares mode state"
::QuickToolsHelp::AddAccessoryMenus
set toggle [lindex $menus end-3 2]
check {$toggle eq "::QuickToolsHelp::Invoke ::QuickToolbar::Toggle"} "Missing visibility menu"
eval $toggle
set pref $::QuickToolbar::Preference
check {[::QuickPreferences::Read $pref] eq "0" && $routed eq {{View::Toolbar::OrCAD Quick Tools}}} "Wrong hide scope or preference"
set ::QuickToolbar::Ready 0; set ::QuickToolbar::State idle; set ::QuickToolbar::Enabled 1
::QuickToolbar::Initialize
update idletasks
check {!$::QuickToolbar::Enabled && $loads==1} "Disabled toolbar appeared at startup"
eval $toggle
update idletasks
check {$loads==2 && [::QuickPreferences::Read $pref] eq "1"} "Enable failed"
set ::QuickToolbar::Preference $cache
eval $toggle
check {$::QuickToolbar::Enabled && [llength $routed]==1} "Write failure toggled toolbar"
set ::QuickToolbar::Preference $pref
puts "PASS: menu targets only Quick Tools, persisted startup state and write failure"
proc InsertXMLToolbar {record} {incr ::bad; error unsupported}
proc ::QuickPalette::EnsureTk {} {error "Tk not available"}
set ::QuickToolbar::State idle; set bad 0
::QuickToolbar::Load
::QuickToolbar::Load
check {$::QuickToolbar::State eq "waiting" && $::QuickToolbar::Pending ne ""} "No Tk retry scheduled"
after cancel $::QuickToolbar::Pending
::QuickToolbar::ShowPalette 3
check {$::QuickToolbar::Pending eq ""} "Tk retry not bounded"
check {$bad==1 && $::QuickToolbar::State eq "failed" && $loads==2 && [llength $shortcuts]==14} "Partial insertion not isolated"
file delete -force -- $cache
puts "PASS: insertion failure leaves keyboard actions alone and never duplicates partial records"
