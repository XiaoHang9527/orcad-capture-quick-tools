# Isolated Capture command mock for Tcl 8.4 and 8.6. Do not run in Capture.
if {[llength [info commands ::RegisterAction]]} {error "Run in tclsh only"}
proc check {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
set ::env(LOCALAPPDATA) [file join $::env(TEMP) "OQT-menu-[pid]-[clock clicks]"]
# This mock needs no log or installed user preferences.
foreach name {TEMP TMP USERPROFILE} {catch {unset ::env($name)}}
set menu {}; set removed {}; set fallback {}; set bound {}; set refreshes 0; set reject ""
proc RegisterAction {name enabler key callback scope} {
    if {$name eq "Open Native Wire Signals Menu"} {error "Mock reserved key"}
    check {![info exists ::registered($name)]} "Duplicate registration: $name"
    if {[string match OrCADQT_Menu_* $name]} {
        check {$scope eq "" && $key eq "" && [$enabler]} "Menu reserved a second accelerator"
    }
    if {$key ne ""} {lappend ::bound $key}
    set ::registered($name) $callback
}
proc AddAccessoryMenu args {lappend ::fallback $args}
proc InsertXMLMenu {record} {
    if {[encoding system] eq "cp936"} {
        set record [encoding convertfrom cp936 [encoding convertto identity $record]]
    }
    set path [lindex $record 0]
    if {[lindex $path end] eq $::reject} {return 0}
    check {[lindex $path 0] eq "OrCADQuickToolsMenu"} "Modified another menu"
    check {![info exists ::native($path)]} "Duplicate menu item"
    if {[llength $path] > 1} {
        set parent [lrange $path 0 end-1]
        check {[info exists ::native($parent)]} "Missing parent"
    }
    set ::native($path) [lindex $record 3]
    lappend ::menu $path
    return 1
}
proc FindXMLMenu {path} {
    if {[info exists ::native($path)]} {return $::native($path)}
    return NULL
}
proc DeleteXMLMenu {path} {
    check {$path eq "OrCADQuickToolsMenu"} "Deleted another menu"
    lappend ::removed $path
    array unset ::native OrCADQuickToolsMenu*
}
proc RefreshMenu {} {incr ::refreshes}
proc bgerror {message} {puts stderr $::errorInfo; exit 1}
namespace eval ::QuickKeys {
    variable Initialized 1
    variable Active [list "Navigate Schematic Net Connections" Ctrl+F2 \
        "Remove NC Prefix From Selected Part Values" ""]
}
source $entry
source $entry
update idletasks
check {[::QuickMenu::Active] && [::QuickMenu::Install]} "Menu not installed"
check {[llength $bound]==12 && [llength $menu]==32 && $refreshes==1} "Reload, binding or grouping error"
check {[lindex $native(OrCADQuickToolsMenu) 1] eq "\u5FEB\u6377\u5DE5\u5177"} "Wrong heading"
set groups {}; set ids {}
foreach path $menu {
    set fields $native($path)
    if {[lindex $fields 0] eq "popup" && [llength $path] > 1} {lappend groups [lindex $fields 1]}
    if {[lindex $fields 0] ne "action"} {continue}
    set id [string range [lindex $path end] 5 end]
    lappend ids $id
    set item($id) $fields
    set mode [expr {[lsearch -exact {replace accumulate toolbar wheel preview} $id]>=0}]
    check {[llength $fields]==9+$mode} "Unexpected check field: $id"
    foreach index {3 4} {check {[info exists registered([lindex $fields $index])]} "Missing action/update"}
}
check {$groups eq [list "\u5668\u4EF6\u64CD\u4F5C" "\u4F4D\u53F7\u7BA1\u7406" "\u9875\u9762\u7BA1\u7406" "\u6570\u636E\u5BFC\u51FA" "\u8BBE\u8BA1\u68C0\u67E5"]} "Wrong submenus"
check {$ids eq {navigate signals locate similar ncadd ncremove offpage fix page allpages refmap replace accumulate title numbers pins allpins inspect bom toolbar wheel preview help settings}} "Incorrect action order"
check {[lindex $item(locate) 5] eq "Ctrl+F" && [lindex $item(navigate) 5] eq "Ctrl+F2" && [lindex $item(signals) 5] eq "" &&
    [lindex $item(ncremove) 5] eq "" && [lindex $item(ncadd) 5] eq "Alt+F2" &&
    [lindex $item(replace) 5] eq "" && [lindex $item(accumulate) 5] eq ""} "Wrong effective shortcuts"
::QuickToolsHelp::AddAccessoryMenus
check {[llength $fallback] == 0} "Verified top-level menu must suppress the entire Accessories entry"
puts "PASS: one top-level native menu, five groups, 24 actions, effective keys and reload"
proc invoke {id field} {
    set tag [lindex $::item($id) $field]
    return [$::registered($tag) dummy]
}
set active 0; set selection {}; set clicked 0
proc IsSchematicViewActive {} {return $::active}
proc GetActivePMDesign {} {return mockDsn}
proc GetSelectedObjects {} {return $::selection}
proc DboBaseObject_GetObjectType {obj} {if {$obj eq "wire"} {return 20}; return 13}
proc ::NCValuePrefix::Remove {} {incr ::clicked}
check {![invoke page 4] && [invoke settings 4] && [invoke help 4] && [invoke allpins 4]} "View gating"
set active ""
check {![invoke page 4]} "Missing view notification should disable page changes"
set active 1
check {[invoke page 4] && ![invoke navigate 4] && ![invoke ncadd 4]} "Selection gating"
set selection {part}
check {[invoke ncremove 4]} "Unbound action inaccessible"
invoke ncremove 3
set selection {wire}
invoke ncremove 3
check {$clicked==1 && [invoke navigate 4] && [invoke signals 4]} "Selection not rechecked"
puts "PASS: native update and execute callbacks recheck selection, view and PM design"
proc clipboard args {error "No clipboard writes expected"}
invoke replace 3
check {[invoke replace 9] && ![invoke accumulate 9]} "Replace check"
invoke accumulate 3
check {![invoke replace 9] && [invoke accumulate 9]} "Accumulate check"
invoke accumulate 3
foreach {id flag} {toolbar QuickToolbar wheel OrCADWheel preview PartPreview} {
    set enabledFlag [join [list {} $flag Enabled] ::]
    set $enabledFlag 0
    check {![invoke $id 9]} "Stale check: $id"
    set $enabledFlag 1
    check {[invoke $id 9]} "Missing check: $id"
}
update idletasks
check {$refreshes==2 && ![invoke accumulate 9]} "Did not coalesce refreshes"
puts "PASS: five check callbacks reflect shared live state and coalesced refreshes"

array unset native
set fallback {}
::QuickToolsHelp::AddAccessoryMenus
check {![::QuickMenu::Active] && [llength $fallback]==24} "Disappearing menu suppressed fallback"
check {[string first "Accessories" [::QuickToolsHelp::MenuPath ::NCValuePrefix::Remove]]==0} "Stale fallback path"
puts "PASS: rebuilding host menus restores all Accessories commands and their help paths"

# Simulate different Capture builds without re-registering any shortcut.
proc resetHost {} {
    array unset ::native
    set ::QuickMenu::State idle
    set ::menu {}; set ::removed {}; set ::fallback {}; set ::reject ""
}
resetHost
set native(OrCADQuickToolsMenu) occupied
check {![::QuickMenu::Install] && ![llength $removed] && ![llength $menu]} "Existing menu modified"
resetHost
set reject Item_fix
check {![::QuickMenu::Install] && ![::QuickMenu::Active] && [llength $removed]==1 &&
    ![array size native]} "Partial menu not rolled back"
::QuickToolsHelp::AddAccessoryMenus
check {[llength $fallback]==24} "Missing full fallback"
puts "PASS: conflicting ID protected, silent insertion failure rolled back to Accessories"
resetHost
rename FindXMLMenu {}
check {[::QuickMenu::Install] && ![::QuickMenu::Active] && [llength $menu]==32} "No lookup support"
::QuickToolsHelp::AddAccessoryMenus
check {[llength $fallback]==24} "Unverified insertion suppressed fallback"
update idletasks
resetHost
rename InsertXMLMenu {}
check {![::QuickMenu::Install] && ![::QuickMenu::Active]} "Missing API claimed success"
puts "PASS: unverified host and missing native API keep fallback available"
