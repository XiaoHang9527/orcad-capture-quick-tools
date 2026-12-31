# Real classic Tk + isolated preferences. Never run this test in Capture.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {error "Use standalone tclsh only"}
package require Tk
wm withdraw .
proc check {condition reason} {if {![uplevel 1 [list expr $condition]]} {error $reason}}
proc bgerror {reason} {puts stderr $::errorInfo; exit 1}
set dir [file join $::env(TEMP) "oqt-unified-[pid]-[clock clicks]"]
if {[file exists $dir]} {error "Test directory already exists"}
file mkdir $dir
foreach key {TEMP TMP LOCALAPPDATA} {set ::env($key) $dir}
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
set w $::QuickKeys::Window
set b $w.view.rows
proc ::NetNavigator::WorkArea {w} {return {0 0 1366 730}}
set dialogs 0
set choice cancel
proc ::tk_messageBox {args} {
    array set opts $args
    check {$opts(-type) eq "yesnocancel" && $opts(-parent) eq $::w} "Unexpected dialog"
    incr ::dialogs
    return $::choice
}
proc shown {widget} {return [expr {[winfo exists $widget] && [winfo ismapped $widget]}]}
proc visibleRows {} {
    set rows {}
    for {set i 0} {$i<[llength $::QuickKeys::Base]} {incr i} {if {[shown $::b.k$i]} {lappend rows $i}}
    return $rows
}
::QuickToolsHelp::Show
update
check {[shown $w] && [shown $b] && [llength [visibleRows]]==20 && ![winfo exists .orcadQuickToolsHelp]} "Help is not the shortcut editor"
check {[winfo reqheight $w]<730 && [winfo reqwidth $w]<1366 && [shown $w.bar.cancel]} "Dialog dimensions"
check {[shown $b.guide13] && ![shown $b.d13] && ![shown $b.reset13] && ![shown $w.bar.imp] &&
       [string first "\u5BFC\u7EBF" [$b.guide13 cget -text]]>=0} "Read mode should show a single key and guidance"
set owner [winfo id $w]
set normalSize [list [winfo width $w] [winfo height $w]]
check {[string first Alt+F10 [$b.order cget -text]]>=0 && [string first Alt+F9 [$b.order cget -text]]>=0} "Lost annotation order"
check {[llength [trace vinfo ::QuickKeys::Query]]==1} "Missing search"
puts "PASS: help opens the live editor on a bounded screen"
check {[string first "\u5DE5\u5177\u680F" [$w.note.text cget -text]]>=0} "Toolbar usage is not discoverable"
$w.filters.query insert 0 "\u5DE5\u5177\u680F"
update
check {[visibleRows] eq {1 2 3 4 11 13 16}} "Toolbar search should show exactly the seven target tools"
$w.filters.clear invoke
$w.filters.query insert 0 "alt + shift + f6"
update
check {[visibleRows] eq "5"} "Key filter failed"
$w.filters.clear invoke
$w.filters.query insert 0 "\u4F4D\u53F7"
update
check {[llength [visibleRows]]==7} "Chinese filter failed"
set m $w.filters.group.list
for {set j 0} {$j<=[$m index end]} {incr j} {
    if {[$m entrycget $j -label] eq "\u6570\u636E\u5BFC\u51FA"} {$m invoke $j; break}
}
update
check {[shown $b.empty] && ![llength [visibleRows]]} "Search and category not intersected"
$w.filters.query delete 0 end
update
check {[visibleRows] eq {4 5}} "Category-only filter failed"
$w.filters.query insert 0 {[error unexpected]*}
update
check {![llength [visibleRows]] && [shown $b.empty]} "Search interpreted data"
$w.filters.clear invoke
update
check {[llength [visibleRows]]==20 && [list [winfo width $w] [winfo height $w]] eq $normalSize} "Filtering moved controls"
puts "PASS: live key search, Chinese, combined filtering, empty results and clear"
$b.k13 invoke
update
check {$::QuickKeys::Editing==13 && [shown $b.d13] && [shown $b.reset13] && ![shown $b.guide13]} "Single click did not open the editor"
::QuickKeys::Press 13 F2 4 113
check {[$b.d13 cget -text] eq "Alt+S" && [$b.k13 cget -text] eq "Ctrl+F2" &&
       [$b.k13 cget -bg] ne [$b.k14 cget -bg]} "Live and next binding not distinguished"
$w.filters.edit invoke
update
check {![shown $b.d13] && [shown $b.guide13] && [$b.k13 cget -text] eq "Alt+S" &&
       [::QuickKeys::Changed] && [shown $w.bar.save] && [list [winfo width $w] [winfo height $w]] eq $normalSize} "Guide lost the live key or draft"
$w.filters.edit invoke
update
check {[$b.k13 cget -text] eq "Ctrl+F2" && [shown $b.d13]} "Edit mode lost draft"
puts "PASS: guide, direct key editing, return and draft preservation"
$w.filters.query insert 0 Ctrl+F2
update
check {[visibleRows] eq "13"} "Draft key not searchable"
$b.k13 invoke
::QuickKeys::Press 13 F3 4 114
update
check {[shown $b.empty] && ![llength [visibleRows]]} "Stale search after changing draft"
$w.filters.clear invoke
$b.k13 invoke
::QuickKeys::Press 13 F2 4 113
$w.filters.query insert 0 Ctrl+F2
update
::QuickKeys::Show
update
check {[winfo id $w]==$owner && [shown $w.view.options] && ![shown $b] &&
    ![shown $w.bar.imp] && [shown $w.bar.save] && ![shown $w.filters.query]} "Toolbar gear or tab selection"
set flips 0
proc ::PartPreview::Toggle {} {incr ::flips; set ::PartPreview::Enabled [expr {!$::PartPreview::Enabled}]}
set switch $w.view.options.preview.switch
$switch invoke
update
check {!$::PartPreview::Enabled && $flips==1 && [$switch cget -text] eq "\u5DF2\u5173\u95ED"} "Options handler"
set ::PartPreview::Enabled 1
check {[$switch cget -text] eq "\u5DF2\u5F00\u542F"} "External state lost"
set pick $w.view.options.continuous.switch
set guide $w.view.options.pickGuide
set originalDraft $::QuickKeys::Draft
check {[shown $pick] && [shown $guide] && [string first Esc [$w.view.options.continuous.detail cget -text]]>=0 &&
       [string first "\u6846\u9009" [$guide cget -text]]>=0 && $::QuickPick::DoubleEnabled &&
       [$pick cget -text] eq "\u5DF2\u5F00\u542F"} "Missing default preference or toolbar guide"
check {[winfo reqwidth $guide]<=[winfo width $guide] && [winfo reqwidth $w.view.options.continuous.detail]<=[winfo width $w.view.options.continuous.detail]} "Toolbar guide clipped"
$pick invoke
update
check {!$::QuickPick::DoubleEnabled && [$pick cget -text] eq "\u5DF2\u5173\u95ED" &&
       ![::QuickPick::Continuous] && [winfo id $w]==$owner && [shown $pick]} "Continuous click preference not disabled in place"
$pick invoke
update
check {$::QuickPick::DoubleEnabled && [$pick cget -text] eq "\u5DF2\u5F00\u542F" &&
       ![::QuickPick::Continuous] && $::QuickKeys::Draft eq $originalDraft &&
       [list [winfo width $w] [winfo height $w]] eq $normalSize} "Preference activated a tool, moved the dialog or lost the draft"
puts "PASS: target tool search, double-click preference and in-place toolbar instructions"
set logs $w.view.options.debug
check {[shown $logs.switch] && [shown $logs.clear] && ![::QuickLog::Debug] &&
       [$logs.switch cget -text] eq "\u5DF2\u5173\u95ED" &&
       [string first "\u7F51\u7EDC\u540D" [$logs.detail cget -text]]>=0 &&
       [string first "7 \u5929" [$logs.detail cget -text]]>=0 &&
       [string first "5 MB" [$logs.detail cget -text]]>=0} "Default diagnostic state or privacy note missing"
set viewport [winfo height $w.view]
if {[winfo y $logs]+[winfo height $logs]>$viewport} {
    check {[shown $w.y]} "No scrollbar for diagnostic controls"
    set offset [expr {[winfo y $logs]+([winfo height $logs]-$viewport)/2.0}]
    $w.view yview moveto [expr {$offset/[lindex [$w.view cget -scrollregion] 3]}]
    update
}
foreach child [list $logs.detail $logs.switch $logs.clear] {
    set y [expr {[winfo rooty $child]-[winfo rooty $w.view]}]
    check {[winfo reqwidth $child]<=[winfo width $child] && $y>=0 &&
           $y+[winfo height $child]<=$viewport} "Diagnostic control clipped"
}
::QuickLog::Toggle
event generate $w <Activate>
update
check {[$logs.switch cget -text] eq "\u5DF2\u5F00\u542F"} "External debug change not reflected on activation"
::QuickLog::Toggle
event generate $w <Activate>
update
check {[$logs.switch cget -text] eq "\u5DF2\u5173\u95ED"} "External opt-out not reflected on activation"
$logs.switch invoke
update
check {[::QuickLog::Debug] && [$logs.switch cget -text] eq "\u5DF2\u5F00\u542F" &&
       [string first "\u5206\u4EAB" [$w.note.info cget -text]]>=0} "Debug toggle or reminder failed"
# Keep deletion out of the UI test. The cleanup implementation has its own fixtures.
rename ::QuickLog::Clear ::QuickLog::RealClear
proc ::QuickLog::Clear {} {return "\u5DF2\u6E05\u7406 3 \u4E2A\u6587\u4EF6\u3002"}
$logs.clear invoke
check {[$w.note.info cget -text] eq "\u5DF2\u6E05\u7406 3 \u4E2A\u6587\u4EF6\u3002" && [::QuickLog::Debug]} "Cleanup feedback or toggle state lost"
proc ::QuickLog::Clear {} {error "clear failed"}
$logs.clear invoke
check {[string first "clear failed" [$w.note.info cget -text]]>=0} "Cleanup failure hidden"
rename ::QuickLog::Clear {}
rename ::QuickLog::RealClear ::QuickLog::Clear
rename ::QuickLog::Toggle ::QuickLog::RealToggle
proc ::QuickLog::Toggle {} {error "write failed"}
$logs.switch invoke
check {[$logs.switch cget -text] eq "\u5DF2\u5F00\u542F" && [string first "write failed" [$w.note.info cget -text]]>=0} "Failed toggle changed the display"
rename ::QuickLog::Toggle {}
rename ::QuickLog::RealToggle ::QuickLog::Toggle
check {[winfo id $w]==$owner && $::QuickKeys::Draft eq $originalDraft &&
       [list [winfo width $w] [winfo height $w]] eq $normalSize} "Log actions changed the window or shortcut draft"
puts "PASS: private debug opt-in, cleanup feedback and failure handling in settings"
$w.tabs.about invoke
update
set u $w.view.about.update
check {[string first "\u5347\u7EA7" [$w.view.about.notes cget -text]]>=0 &&
       [string first "\u5DE5\u5177\u680F" [$w.view.about.manual cget -text]]>=0 &&
       [shown $u.daily] && ![shown $u.upgrade] && ![shown $u.notes]} "Missing update help or unexpected actions"
check {[winfo reqwidth $w.view.about.notes]<=[winfo width $w.view.about.notes] &&
       [winfo reqwidth $w.view.about.manual]<=[winfo width $w.view.about.manual]} "Upgrade instructions clipped"
$u.daily invoke
update
check {!$::QuickUpdate::Enabled && [winfo id $w]==$owner && $::QuickKeys::Draft eq $originalDraft &&
       [list [winfo width $w] [winfo height $w]] eq $normalSize} "Update option lost the draft or changed window"
$u.daily invoke
check {$::QuickUpdate::Enabled && [::QuickUpdate::ReadEnabled]} "Automatic update opt-in failed"
puts "PASS: daily update setting, upgrade guidance, stable dialog and shortcut draft"
check {[shown $w.view.about] && ![shown $w.view.options] && [shown $w.view.about.gitee.visit] &&
       [shown $w.view.about.github.visit] && [string first $::QuickToolsHelp::ToolsVersion [$w.view.about.version cget -text]]>=0} "About tab"
set oldFile $::QuickKeys::LastFile
set ::QuickKeys::LastFile changed-elsewhere
$w.bar.save invoke
update
check {[shown $w.note.text] && [shown $b] && [::QuickKeys::Changed]} "Save failure hidden on other tab"
set ::QuickKeys::LastFile $oldFile
puts "PASS: changing a filtered binding refreshes matches and save errors remain visible"
$w.tabs.keys invoke
update
check {[shown $b] && [visibleRows] eq "13" && [$b.k13 cget -text] eq "Ctrl+F2" && [winfo id $w]==$owner} "Draft or search lost"
puts "PASS: one window, three tabs, gear entry, option synchronization and draft continuity"
$w.bar.cancel invoke
check {[$w.bar.cancel cget -text] eq "\u5173\u95ED" && $dialogs==1 && ![file exists $::QuickKeys::Preference]} "Close cancellation"
set choice yes
::QuickKeys::Close
check {![winfo exists $w] && $dialogs==2 && [file exists $::QuickKeys::Preference] &&
    ![llength [trace vinfo ::QuickKeys::Query]] && ![llength [trace vinfo ::PartPreview::Enabled]]} "Save through close or cleanup failed"
check {![llength [trace vinfo ::QuickPick::DoubleEnabled]]} "Double-click observer survived help close"
::QuickToolsHelp::Show
update
check {[$b.k13 cget -text] eq "Alt+S" && [shown $b.guide13]} "Pending restart must show actual active binding"
$w.filters.edit invoke
update
check {[$b.d13 cget -text] eq "Alt+S" && [$b.k13 cget -text] eq "Ctrl+F2" &&
       ![::QuickKeys::Changed] && [llength [visibleRows]]==20} "Reopen saved pending shortcut"
$w.tabs.options invoke
update
check {[$logs.switch cget -text] eq "\u5DF2\u5F00\u542F"} "Debug state lost on reopen"
$logs.switch invoke
check {![::QuickLog::Debug] && [$logs.switch cget -text] eq "\u5DF2\u5173\u95ED" &&
       [string first "\u8B66\u544A" [$w.note.info cget -text]]>=0} "Failed to turn off debug logging"
$w.bar.cancel invoke
check {![winfo exists $w] && $dialogs==2} "Clean close should not prompt"
puts "PASS: guarded close, save, reopen and observer cleanup"
file delete -force -- $dir
