# Isolated preferences, real Tk, mock clipboard and no active design.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {error "Use standalone tclsh only"}
package require Tk
wm withdraw .
proc check {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}
proc bgerror {msg} {puts stderr $::errorInfo; exit 1}
set root [file join $::env(TEMP) "oqt-ws-[pid]-[clock clicks]"]
if {[file exists $root]} {error "Expected new directory"}
file mkdir $root
foreach k {TMP TEMP LOCALAPPDATA} {set ::env($k) $root}
set ::env(ORCAD_CAPTCL_ADOPT_CHILD) 0
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
proc ::NetNavigator::WorkArea {w} {return {0 0 1366 730}}
proc ::clipboard {cmd args} {
    if {$cmd eq "clear"} {set ::clip ""; return}
    if {$cmd ne "append"} {error "unexpected clipboard operation"}
    append ::clip [lindex $args end]
}
proc ::tk_messageBox {args} {
    array set opts $args
    if {$opts(-icon) ne "info"} {error $opts(-message)}
    incr ::notices
    return ok
}
proc ::tk_getSaveFile {args} {return $::file}
proc ::tk_getOpenFile {args} {return $::file}
set file [file join $root scheme.oqtsettings]
set notices 0
set w $::QuickKeys::Window
set p $w.view.options.workspace
set d $::QuickWorkspace::Window
set t $::QuickPalette::Window
set baseline [::QuickWorkspace::Encode]
set defaults [::QuickWorkspace::Defaults]
check {[::QuickWorkspace::Decode $baseline] eq $baseline && [llength [::QuickWorkspace::Visible]]==17} "Defaults"
set bads [list [list] [list {pins 1} {pins 0}] [list {help 0}] [list {none 1}] [list {numbers 1x}]]
foreach rows $bads {check {[catch {::QuickWorkspace::Normalize $rows}]} "Bad layout accepted"}
check {[::QuickWorkspace::IDs [::QuickWorkspace::Normalize {{pins 1}}]] eq "pins"} "New buttons must start hidden"
set ran 0
foreach bad [list {1} {1 2} {} [string repeat f 65540] [lreplace $baseline 1 1 {{[set ::ran 1]} F1}] \
    [lreplace $baseline 1 1 [list [lindex $baseline 1 0] Alt+F2 [lindex $baseline 1 2] Alt+F2]] \
    [lreplace $baseline 2 2 {{help 1} {{[set ::ran 1]} 0}}] [lreplace $baseline 3 3 {toolbar 0 preview 1 wheel 1 updates 1 updates 0}]] {
    check {[catch {::QuickWorkspace::Decode $bad}]} "Untrusted preferences accepted"
}
check {!$ran} "Tcl evaluated in settings"
puts "PASS: strict layout, old layouts, untrusted values, duplicate actions and key conflicts"
::QuickKeys::Open options
update
set layoutY [expr {[winfo rooty $p.layout]-[winfo rooty $w.view]}]
check {$layoutY>=0 && $layoutY+[winfo height $p.layout]<=[winfo height $w.view]} "Layout opens below the visible settings area"
$p.layout invoke
update
check {[winfo viewable $d] && [winfo viewable $w] && [winfo height $d]<730 && [winfo width $d]<1366} "Layout dimensions"
$d.top.down invoke
$d.top.toggle invoke
check {[lindex $::QuickWorkspace::Draft 1] eq {help 0}} "Move/hide"
$d.bar.reset invoke
check {$::QuickWorkspace::Draft eq $defaults} "Reset"
set ::QuickToolbar::State palette
::QuickPalette::Show {0 0 965 725}
check {[winfo exists $t.help] && ![winfo exists $t.inspect]} "Initial visible set"

# Tk synthesizes a double-click from two timestamped presses. Separate
# gestures by more than the double-click interval even on a busy desktop.
proc layoutClick {body x y time} {
    event generate $body <ButtonPress-1> -x $x -y $y -time $time
    event generate $body <ButtonRelease-1> -x $x -y $y -time [expr {$time+30}]
    update
}
set table $d.table
set body $table.body
set line $::QuickTable::data($table,line)
set col [expr {[lindex $::QuickTable::data($table,cols) 0 1] * $::QuickTable::data($table,em)}]
set boxX [expr {$col/2}]
set textX [expr {$col+20}]
# Make the last row partially visible on both Tk versions, regardless of DPI.
set height [expr {[winfo height $d]-[winfo height $body]+7*$line+$line/2}]
wm geometry $d [format "%dx%d" [winfo width $d] $height]
update
set page [::QuickTable::Page $table]
set partial [expr {[winfo height $body]%$line}]
check {$partial>0 && $page>=3 && $page+1<[llength $defaults]} "Missing partial-row fixture"
set bottom [expr {$page*$line+$partial/2}]
check {[llength [$body find withtag checkbox]]==$page+1} "Missing checkboxes in the visible rows"
set expected $defaults
lset expected $page 1 0
layoutClick $body $textX $bottom 10000
check {$::QuickWorkspace::Draft eq $defaults && [::QuickTable::Index $table]==$page} "Text click should only select"
layoutClick $body $textX $bottom 10090
check {$::QuickWorkspace::Draft eq $expected} "Double-click on a partial row changed the wrong tool"
$d.bar.reset invoke
::QuickTable::Scroll $table moveto 0
layoutClick $body $boxX $bottom 12000
check {$::QuickWorkspace::Draft eq $expected} "Single checkbox click missed partial row"
check {[llength [$body find withtag checkmark]]==$page && $::QuickTable::data($table,top)==0} "Checkmark or viewport mismatch"
layoutClick $body $boxX $bottom 12090
check {$::QuickWorkspace::Draft eq $expected} "Checkbox double-click toggled twice or changed a neighbor"
$d.bar.reset invoke
::QuickTable::Scroll $table scroll 4 units
set top $::QuickTable::data($table,top)
set mid [expr {$page/2}]
set index [expr {$top+$mid}]
set expected $defaults
lset expected $index 1 0
layoutClick $body $boxX [expr {$mid*$line+$line/2}] 14000
check {$top>0 && $::QuickWorkspace::Draft eq $expected && $::QuickTable::data($table,top)==$top &&
       [::QuickTable::Index $table]==$index} "Checkbox click lost the scrolled position or selection"
focus $body
event generate $body <FocusIn>
update
event generate $body <space>
update
check {$::QuickWorkspace::Draft eq $defaults && $::QuickTable::data($table,top)==$top} "Space lost position or toggled wrong item"
check {[::QuickWorkspace::Encode] eq $baseline} "Unsaved checkbox changes leaked"
puts "PASS: single and double clicks, partial row targets, scrolling, selection and Space"

# The column is defined in canvas coordinates. After horizontal scrolling,
# text under the former checkbox position must still be a plain selection.
set initialWidth [winfo width $d]
set initialHeight [winfo height $d]
set minimum [wm minsize $d]
wm minsize $d 120 120
wm geometry $d [format "%dx%d" [expr {3*$col}] $initialHeight]
update
::QuickTable::Side $table moveto 0.4
check {[$body canvasx $boxX]>$col} "Horizontal test did not scroll"
layoutClick $body $boxX [expr {$line/2}] 15000
check {$::QuickWorkspace::Draft eq $defaults} "A scrolled label toggled a checkbox"
::QuickTable::Side $table moveto 0
wm minsize $d [lindex $minimum 0] [lindex $minimum 1]
wm geometry $d [format "%dx%d" $initialWidth $initialHeight]
update
set expected $defaults
for {set i 0} {$i<[llength $defaults]} {incr i} {
    ::QuickTable::Select $table $i
    set y [expr {($i-$::QuickTable::data($table,top))*$line+$line/2}]
    layoutClick $body $boxX $y [expr {20000+2000*$i}]
    lset expected $i 1 [expr {![lindex $defaults $i 1]}]
    check {$::QuickWorkspace::Draft eq $expected} "Wrong tool toggled at $i"
}
$d.bar.cancel invoke
update
check {[::QuickWorkspace::Encode] eq $baseline && [winfo exists $t.help] && ![winfo exists $t.inspect]} "Cancel changed toolbar or saved settings"
$p.layout invoke
update
check {$::QuickWorkspace::Draft eq $defaults} "Cancelled layout leaked"
puts "PASS: horizontal hit testing, all 20 checkboxes and cancellation"

set actions [::OrCADQuickTools::EffectiveActions]
set f9 [lsearch -exact $defaults {allpages 1}]
check {$f9>=0 && [winfo exists $t.allpages]} "Missing all-pages button"
set hotkey ""
foreach action $actions {
    if {[lindex $action 4] eq "::PageAutoAnnotate::RunAll"} {set hotkey [lindex $action 1]}
}
check {$hotkey eq "Alt+F9"} "Unexpected all-pages shortcut"
::QuickTable::Select $table $f9
layoutClick $body $boxX [expr {($f9-$::QuickTable::data($table,top))*$line+$line/2}] 65000
check {[winfo exists $t.allpages] && [lindex $::QuickWorkspace::Draft $f9] eq {allpages 0}} "Early palette change"
::QuickWorkspace::Flip 0
::QuickWorkspace::Flip 17
$d.top.up invoke
$d.bar.save invoke
update
check {[winfo viewable $t] && [winfo viewable $w] && ![winfo exists $d] && [winfo exists $t.inspect] && ![winfo exists $t.help] &&
       [lindex [::QuickWorkspace::Visible] end-1] eq "inspect"} "Palette refresh and focus"
set cache [::QuickToolbarIcons::Ensure [file join $root icons]]
proc ::RegisterAction {args} {}
set records [::QuickToolbar::MakeRecords $cache]
check {[lindex $records end-1 2] eq "OrCADQT_inspect"} "Native record order"
check {![winfo exists $t.allpages] && [winfo exists $t.page] && [string first OrCADQT_allpages $records]<0 &&
       [::OrCADQuickTools::EffectiveActions] eq $actions} "Hiding an icon affected another tool or the Alt+F9 binding"
$p.layout invoke
check {[lsearch -exact $::QuickWorkspace::Draft {allpages 0}]>=0} "Hidden item lost when reopening layout"
puts "PASS: hiding the icon in native and floating toolbars preserves Alt+F9 and persists on reopen"
::QuickPreferences::Write $::QuickWorkspace::Preference [list OrCADQuickTools-Layout-1 $defaults]
$d.bar.save invoke
check {[winfo exists $d]} "Stale layout saved"
$d.bar.cancel invoke
puts "PASS: actual settings and layout UI, reorder, hide, reset, native and floating buttons, stale save"
set profile [file join $root Private.profile]
::QuickPreferences::Write $profile PRIVATE_SENTINEL
set ::OrCADWheel::LogFile [file join $root PRIVATE_SENTINEL]
$p.diagnostic invoke
check {[string first $::QuickToolsHelp::ToolsVersion $clip]>=0 && [string first PRIVATE_SENTINEL $clip]<0 && [string first $root $clip]<0} "Unsafe diagnostic"
$p.export invoke
check {[::QuickPreferences::Read $file] eq $baseline && [string first PRIVATE_SENTINEL $baseline]<0} "Bad export"
set target $baseline
lset target 1 1 Ctrl+F12
lset target 2 [::QuickWorkspace::Normalize {{pins 1} {allpins 1}}]
lset target 3 {toolbar 0 continuous 0 wheel 0 preview 0 updates 0}
::QuickPreferences::Write $file $target
set delta [::QuickWorkspace::Diff $baseline $target]
check {[lindex $delta end 1] eq "\u5F00\u542F" && [lindex $delta end 2] eq "\u5173\u95ED"} "Reversed preview"
after 130 {.oqtSettingsPreview.bar.cancel invoke}
$p.import invoke
check {[::QuickWorkspace::Encode] eq $baseline} "Cancel wrote settings"
::QuickKeys::Change 0 Alt+F12
check {[catch {::QuickWorkspace::CheckDraft}]} "Draft allowed"
set ::QuickKeys::Draft $::QuickKeys::Original
puts "PASS: sanitized diagnostic and export, accurate diff, explicit cancellation, unsaved edit guard"
set before [::QuickWorkspace::SnapshotAll]
::QuickPreferences::Write $::QuickUpdate::Preference 1
check {[catch {::QuickWorkspace::Apply $before $target}]} "Stale preview committed"
set before [::QuickWorkspace::SnapshotAll]
rename ::QuickPreferences::Write ::QuickPreferences::OriginalWrite
proc ::QuickPreferences::Write {path data} {
    if {$path eq $::PartPreview::Preference} {incr ::blocked; error "injected write failure"}
    OriginalWrite $path $data
}
set blocked 0
check {[catch {::QuickWorkspace::Apply $before $target}] && $blocked==1 && [::QuickWorkspace::SnapshotAll] eq $before} "Rollback"
rename ::QuickPreferences::Write {}
rename ::QuickPreferences::OriginalWrite ::QuickPreferences::Write
after 130 {.oqtSettingsPreview.bar.ok invoke}
$p.import invoke
check {![winfo exists $w] && [::QuickWorkspace::Encode] eq $target && $notices==1 && [::QuickPreferences::Read $profile] eq "PRIVATE_SENTINEL"} "Round trip"
check {[::QuickWorkspace::Apply [::QuickWorkspace::SnapshotAll] $target]==0} "No-op migration"
check {[::QuickWorkspace::Visible] eq "pins allpins" && [::QuickWorkspace::Apply [::QuickWorkspace::SnapshotAll] $baseline]==7} "Revert"
check {[::QuickWorkspace::Encode] eq $baseline} "Restore defaults"
puts "PASS: stale import, late write failure, rollback, confirmed import, no-op, preserved private data"
destroy $t
file delete -force -- $root
