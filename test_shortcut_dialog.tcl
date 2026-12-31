# Use real Tk controls inside an unmapped standalone window. No Capture sessions.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {
    error "Use standalone tclsh only"
}
package require Tk
wm withdraw .
set root [file join $::env(TEMP) "Oqt-Dialog-[pid]-[clock clicks]"]
if {[file exists $root]} {error "Expected a unique test folder"}
file mkdir $root
set ::env(LOCALAPPDATA) $root
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
proc check {condition reason} {if {![uplevel 1 [list expr $condition]]} {error $reason}}
proc ::tk_messageBox {args} {return no}
set w $::QuickKeys::Window
set b $w.view.rows
set pref $::QuickKeys::Preference
set base [::OrCADQuickTools::Defaults]
check {[string first [file normalize $root] [file normalize $pref]]==0} "Not isolated"
::QuickKeys::Build $w
check {[wm state $w] eq "withdrawn" && [winfo reqheight $w]<[winfo screenheight $w] &&
       [winfo reqwidth $w]<[winfo screenwidth $w]} "Dialog exceeds monitor"
check {[$b.k13 cget -text] eq "Alt+S" && [$b.k11 cget -text] eq "Alt+R" && [$b.k10 cget -text] eq "\u672A\u7ED1\u5B9A" && [$b.k12 cget -text] eq "\u672A\u7ED1\u5B9A"} "Missing bindings"
check {[llength [grid slaves $b]]==3*[llength $base]+4 && [winfo manager $b.guide13] eq "grid"} "Quick reference not shown"
$w.filters.edit invoke
check {[llength [grid slaves $b]]==5*[llength $base]+5 && [$b.reset13 cget -state] eq "disabled"} "Missing controls"
check {[string first "::QuickKeys::Press 13" [bind $b.k13 <KeyPress>]]>=0} "Capture handler missing"
check {[$b.k15 cget -text] eq "Ctrl+F"} "Locator default not shown"
$b.clear15 invoke
$b.k15 invoke
::QuickKeys::Press 15 f 4 70
check {[lindex $::QuickKeys::Draft 15 1] eq "Ctrl+F" && $::QuickKeys::Editing==-1} "Find key rejected in editor"
$b.clear15 invoke
$b.reset15 invoke
check {[lindex $::QuickKeys::Draft 15 1] eq "Ctrl+F"} "Reset Find failed"
puts "PASS: Tk [package provide Tk], requested [winfo reqwidth $w]x[winfo reqheight $w], display [winfo screenwidth .]x[winfo screenheight .], all [llength $base] rows"
$b.k13 invoke
::QuickKeys::Press 13 Control_L 0 17
::QuickKeys::Press 13 F2 4 113
check {[$b.k13 cget -text] eq "Ctrl+F2"} "Ctrl+F2 not assigned"
$b.k12 invoke
::QuickKeys::Press 12 F2 4 113
check {[$w.note.text cget -fg] eq "#ab2929" && $::QuickKeys::Editing==12} "Conflict not rejected"
::QuickKeys::Press 12 Escape 0 27
check {[$b.k12 cget -text] eq "\u672A\u7ED1\u5B9A" && $::QuickKeys::Editing==-1} "Escape did not cancel capture"
$b.k12 invoke
::QuickKeys::Press 12 exclam 131073 49
check {[$b.k12 cget -text] eq "Alt+Shift+1"} "Shifted digit capture"
$b.clear11 invoke
check {[$b.clear11 cget -state] eq "disabled" && [$b.reset11 cget -state] eq "normal"} "Clear binding state"
$b.reset11 invoke
check {[$b.k11 cget -text] eq "Alt+R"} "Restore single binding"
$b.clear11 invoke
set export [file join $root "key set.oqkeys"]
::QuickKeys::ExportFile $export
check {![file exists $pref] && [catch {::QuickKeys::ExportFile $pref}]} "Export changed live settings"
check {[catch {::QuickKeys::ExportFile [file join $root test.tcl]}]} "Unsafe export extension"
$w.bar.reset invoke
check {$::QuickKeys::Draft eq $base} "Restore all failed"
::QuickKeys::ImportFile $export
check {[$b.k13 cget -text] eq "Ctrl+F2" && [$b.k12 cget -text] eq "Alt+Shift+1"} "Round trip"
$w.bar.cancel invoke
check {![winfo exists $w] && ![file exists $pref]} "Cancel wrote settings"
puts "PASS: record key, conflict, Esc, clear, restore, export, import and cancel"
::QuickKeys::Build $w
::QuickKeys::ImportFile $export
$w.bar.save invoke
check {![winfo exists $w] && [file exists $pref] && [::OrCADQuickTools::EffectiveActions] eq $base} "Save altered live keys"
::QuickKeys::Build $w
check {[$b.k13 cget -text] eq "Alt+S" && !$::QuickKeys::EditMode} "Restart required for saved settings"
$w.filters.edit invoke
check {[$b.k13 cget -text] eq "Ctrl+F2" && [$b.clear11 cget -state] eq "disabled"} "Saved dialog settings lost"
::QuickKeys::Save {}
$w.bar.save invoke
check {[winfo exists $w] && [$w.note.text cget -fg] eq "#ab2929" && [::QuickKeys::Saved] eq {}} "Lost concurrent preferences"
destroy $w
file delete -force -- $root
puts "PASS: real controls for save/reopen, no live rebind, stale editor guard"
