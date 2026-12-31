# Real Tk, isolated preferences, no live Cadence or helper. The 16.6 failure
# returns 0 with no exception even after startup; never reload unrelated bars.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {
    error "Standalone Tcl only"
}
set cold [expr {![llength [info commands ::toplevel]]}]
proc check {condition reason} {if {![uplevel 1 [list expr $condition]]} {error $reason}}
proc bgerror {msg} {puts stderr $::errorInfo; exit 1}
set root [file join $::env(TEMP) "Oqt-Toolbar-[pid]-[clock clicks]"]
if {[file exists $root]} {error "Expected isolated test folder"}
file mkdir $root
set ::env(LOCALAPPDATA) $root
set ::env(TEMP) $root
set ::env(TMP) $root
set ::env(ORCAD_CAPTCL_ADOPT_CHILD) 0
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
set inserted 0; set loads 0; set menu 0; set active 0; set ids 0; set accepted 0
proc RegisterAction args {}
proc InsertXMLToolbar {row} {incr ::inserted; return $::accepted}
proc FindXMLToolbar {name} {return $::accepted}
proc GetToolbarId {name} {return $::ids}
proc LoadCustomToolBar {} {incr ::loads}
proc Menu args {incr ::menu}
proc IsSchematicViewActive {} {return $::active}
proc ::QuickPalette::Bounds {} {return $::area}
proc ::QuickToolsHelp::Show {} {incr ::helped}
set area {0 0 850 720}
set helped 0
set w $::QuickPalette::Window
set pref $::QuickToolbar::Preference
check {[string first [file normalize $root] [file normalize $pref]]==0} "Preference path escaped"
::QuickToolbar::Initialize
update idletasks
check {[llength [info commands ::toplevel]] && (!$cold || [wm state .] eq "withdrawn")} "Tk did not initialize cleanly"
puts "PASS: toolbar initializes Tk on demand, cold=$cold"
check {$::QuickToolbar::State eq "palette" && [winfo ismapped $w] && $inserted==1 && !$loads} "Silent native failure did not fall back"
check {[llength [grid slaves $w]]==18 && [image width [$w.help cget -image]]==24} "Missing control or icon"
check {[winfo width $w]<80 && [winfo height $w]<610 && [winfo rootx $w]>680} "Not vertical right-hand bar"
check {![wm attributes $w -topmost]} "Palette global topmost"
puts "PASS: zero result skips native reload and maps real Tk [package provide Tk] toolbar [winfo width $w]x[winfo height $w]"
$w.help invoke
check {$helped==1} "Help action failed"
::QuickPalette::Hover navigate
after 400 {set ::done 1}
vwait done
check {[winfo exists $w.tip] && [string first "Alt+S" [$w.tip.label cget -text]]>=0} "No binding in tip"
::QuickPalette::CancelTip
set ::ReferenceCopy::Mode replace
check {[$w.replace cget -bg] ne [$w.accumulate cget -bg]} "No replace highlight"
set ::ReferenceCopy::Mode add
check {[$w.accumulate cget -bg] eq "#b8dbff" && [$w.replace cget -bg] eq "#f5f8fc"} "No add highlight"
set ::ReferenceCopy::Mode off
check {[$w.accumulate cget -bg] eq [$w.replace cget -bg]} "Highlight stuck"
puts "PASS: action, hover, shortcut and keyboard mode changes"

# Drive real Tk controls with deterministic controller responses. Recognition
# of which two button releases constitute a double-click is shared with the
# native toolbar. The palette must not collapse or multiply those releases.
set pick ""; set repeat 0; set clicks {}
set stubs {::QuickPick::Active ::QuickPick::Continuous ::QuickPick::Hint ::QuickPick::Cancel
           ::QuickToolbar::CanRun ::QuickToolbar::Run}
foreach name $stubs {rename $name $name.saved}
proc ::QuickPick::Active {} {return $::pick}
proc ::QuickPick::Continuous {} {return $::repeat}
proc ::QuickPick::Hint {id} {return "pick:$id"}
proc ::QuickPick::Cancel {} {
    set ::pick ""; set ::repeat 0
    ::QuickPalette::RefreshModes
}
proc ::QuickToolbar::CanRun {id args} {return 1}
proc ::QuickToolbar::Run {id args} {
    lappend ::clicks $id
    set ::repeat [expr {$::pick eq $id}]
    set ::pick $id
    ::QuickPalette::RefreshModes
}
set geometry [wm geometry $w]
::QuickPalette::Hover navigate
after 400 {set ::done 4}
vwait done
check {[string first "pick:navigate" [$w.tip.label cget -text]]>=0 &&
       [string first "Alt+S" [$w.tip.label cget -text]]>=0} "Lost usage or custom binding"
$w.navigate invoke
check {![winfo exists $w.tip] && [$w.grip itemcget mode -text] eq "\u5355\u6B21" &&
       [$w.grip itemcget mode -state] eq "normal" && [$w.grip itemcget dots -state] eq "hidden"} "Missing single mode"
set single [$w.navigate cget -bg]
check {$single ne [$w.help cget -bg] && $single eq [$w.navigate cget -activebackground]} "Single mode invisible under pointer"
$w.navigate invoke
check {$clicks eq "navigate navigate" && [$w.grip itemcget mode -text] eq "\u8FDE\u7EED" &&
       [$w.navigate cget -bg] ne $single && [$w.navigate cget -bg] eq [$w.navigate cget -activebackground]} "Repeat mode"
$w.ncadd invoke
update idletasks
check {[$w.navigate cget -bg] eq [$w.help cget -bg] && [$w.ncadd cget -bg] eq $single &&
       [wm geometry $w] eq $geometry} "Pick switch kept stale highlight or moved controls"
::QuickPalette::Hover ncadd
[bind $w <Escape>]
check {$pick eq "" && $::QuickPalette::TipTimer eq "" && [$w.grip itemcget mode -state] eq "hidden" &&
       [$w.grip itemcget dots -state] eq "normal" && [$w.ncadd cget -bg] eq [$w.help cget -bg]} "Escape left a tool active"
$w.pins invoke
::QuickPalette::Hide
check {$pick eq "" && ![::QuickPalette::Visible]} "Hidden palette left an armed pick"
::QuickPalette::Show $area
foreach name $stubs {
    rename $name {}
    rename $name.saved $name
}
puts "PASS: tool hints, one dispatch per click, single/repeat styles, switch and cancellation"
set id [winfo id $w]
::QuickPalette::Hover page
::QuickToolbar::Toggle
update idletasks
check {![winfo ismapped $w] && [::QuickPreferences::Read $pref] eq "0" && $::QuickPalette::TipTimer eq ""} "Hide failed"
::QuickToolbar::Toggle
update idletasks
check {[winfo ismapped $w] && [winfo id $w] eq $id && [::QuickPreferences::Read $pref] eq "1" && !$menu && $inserted==1} "Menu recreated a bar or used View"
destroy $w
::QuickToolbar::Toggle
check {[winfo ismapped $w] && $::QuickToolbar::Enabled} "Did not repair a lost window"
puts "PASS: immediate menu, preference, no native toggle, missing window recovered"
::QuickToolbar::Toggle
set area {0 0 600 360}
::QuickToolbar::Toggle
check {[winfo height $w]<360 && [llength [grid slaves $w -column 1]]>0} "Small window overflow"
check {[::QuickPalette::Geometry {-1920 -200 0 880} 34 495] eq "+-124+92"} "Negative monitor offset"
::QuickPalette::StartDrag [winfo rootx $w] [winfo rooty $w]
::QuickPalette::Move -10 50
set ::QuickPalette::Drag {}
update idletasks
check {[winfo rootx $w]==0 && [winfo rooty $w]==50} "Dragging escaped"
puts "PASS: compact layout, negative monitor and drag"
::QuickPalette::Hide
set accepted 1
set ::QuickToolbar::State idle
::QuickToolbar::Load
check {$loads==1 && !$ids && [::QuickPalette::Visible]} "No native ID must also fall back"
::QuickPalette::Hide
rename InsertXMLToolbar {}
set ::QuickToolbar::State idle
::QuickToolbar::Load
check {[::QuickPalette::Visible] && !$menu} "Missing API not handled"
puts "PASS: missing ID after submission and missing native API"
::QuickPalette::Hide
set ::QuickPalette::Helper $entry
set area {}
set ::QuickToolbar::State idle
::QuickToolbar::Load
check {$::QuickToolbar::State eq "waiting" && $::QuickToolbar::Pending ne ""} "Did not wait for host window"
::QuickToolbar::Toggle
check {$::QuickToolbar::Pending eq "" && !$::QuickToolbar::Enabled} "Hide during startup must cancel retry"
::QuickToolbar::Toggle
set area {0 0 900 700}
after 550 {set ::done 2}
vwait done
check {[::QuickPalette::Visible] && $::QuickPalette::Area eq $area && $loads==1} "Retry missed visible frame"
puts "PASS: late Capture frame and cancellation during startup"
::QuickPalette::Hide
rename ::QuickPalette::EnsureTk ::QuickPalette::RealEnsureTk
set attempts 0
proc ::QuickPalette::EnsureTk {} {
    if {[incr ::attempts]==1} {error "Tk pending"}
    ::QuickPalette::RealEnsureTk
}
::QuickToolbar::ShowPalette
check {$::QuickToolbar::State eq "waiting" && ![::QuickPalette::Visible]} "Skipped waiting for Tk"
after 550 {set ::done 3}
vwait done
check {$attempts==2 && [::QuickPalette::Visible] && $loads==1} "Delayed Tk startup failed"
puts "PASS: transient Tk initialization error recovers without repeated registration"

# Multi-monitor and frame-move following: preserve window identity when layout
# spec matches, preserve user drag offset (right and left anchors), rebuild on
# height threshold crossing, respect active drag, refresh stale Bounds on drag,
# and coalesce queued watcher channel updates cleanly.
set ::QuickPalette::Offset {}
set ::QuickPalette::WatchPipe ""
set area {0 0 1000 720}
::QuickPalette::Hide
::QuickPalette::Show $area
update idletasks
set beforeId [winfo id $w]
set width [winfo width $w]
set height [winfo height $w]
::QuickPalette::Hover navigate
after 400 {set ::done 5}
vwait done
check {[winfo exists $w.tip]} "Tooltip missing before relocate"
::QuickPalette::Relocate {1200 100 2200 820}
update idletasks
check {[winfo id $w] eq $beforeId && ![winfo exists $w.tip] && $::QuickPalette::Area eq {1200 100 2200 820}} "Relocate recreated window or kept tip"
check {[winfo rootx $w]==[expr {2200-90-$width}] && [winfo rooty $w]==[expr {100+(720-$height)/2}]} "Default right offset not followed"
::QuickPalette::Relocate {-1920 0 -920 720}
update idletasks
check {[winfo id $w] eq $beforeId && [winfo rootx $w]==[expr {-920-90-$width}]} "Negative monitor relocate failed"
check {[::QuickPalette::Geometry {-1920 0 -920 720} $width $height {right 30 80}] eq "+[expr {-920-$width-30}]+80"} "Right anchor geometry"
check {[::QuickPalette::Geometry {-1920 0 -920 720} $width $height {left 25 60}] eq "+-1895+60"} "Left anchor geometry"
check {[::QuickPalette::Geometry {0 0 120 120} 200 400 {right 30 80}] eq "+0+0"} "Oversized clamp failed"

# Drag to right side and verify right-anchored offset follows resized frame.
set area {0 0 1000 720}
::QuickPalette::Relocate $area
update idletasks
set sx [winfo rootx $w]
set sy [winfo rooty $w]
::QuickPalette::StartDrag $sx $sy
::QuickPalette::Move [expr {1000-$width-24}] 96
set ::QuickPalette::Drag {}
update idletasks
check {[lindex $::QuickPalette::Offset 0] eq "right" && [lindex $::QuickPalette::Offset 1]==24 && [lindex $::QuickPalette::Offset 2]==96} "Right drag offset not saved"
set area {200 50 1400 770}
::QuickPalette::Relocate $area
update idletasks
check {[winfo id $w] eq $beforeId && [winfo rootx $w]==[expr {1400-$width-24}] && [winfo rooty $w]==146} "Right anchor did not follow resize"

# Drag to left side and verify left-anchored offset follows to another screen.
::QuickPalette::StartDrag [winfo rootx $w] [winfo rooty $w]
::QuickPalette::Move 232 130
set ::QuickPalette::Drag {}
update idletasks
check {[lindex $::QuickPalette::Offset 0] eq "left" && [lindex $::QuickPalette::Offset 1]==32 && [lindex $::QuickPalette::Offset 2]==80} "Left drag offset not saved"
set area {100 40 1300 760}
::QuickPalette::Relocate $area
update idletasks
check {[winfo id $w] eq $beforeId && [winfo rootx $w]==132 && [winfo rooty $w]==120} "Left anchor did not follow"

# Active drag suppresses jump while still updating Area; invalid/hidden ignored.
set savedX [winfo rootx $w]
set ::QuickPalette::Drag {0 0}
::QuickPalette::Relocate {300 80 1300 800}
update idletasks
check {$::QuickPalette::Area eq {300 80 1300 800} && [winfo rootx $w]==$savedX} "Relocate jumped during active drag"
set ::QuickPalette::Drag {}
::QuickPalette::Relocate {0 0 100 100}
check {$::QuickPalette::Area eq {300 80 1300 800}} "Undersized relocate accepted"

# Height threshold crossing rebuilds into compact multi-column layout.
::QuickPalette::Relocate {300 80 1100 440}
update idletasks
check {[::QuickPalette::Visible] && $::QuickPalette::Area eq {300 80 1100 440} && [llength [grid slaves $w -column 1]]>0 && [winfo height $w]<360} "Compact rebuild on shorter monitor failed"

# StartDrag refreshes stale Area from Bounds when no live watcher is running.
set area {500 100 1300 820}
::QuickPalette::StartDrag [winfo rootx $w] [winfo rooty $w]
check {$::QuickPalette::Area eq $area} "StartDrag did not refresh stale Area"
set ::QuickPalette::Drag {}

# Hidden palette ignores Relocate.
::QuickPalette::Hide
::QuickPalette::Relocate {0 0 1000 720}
check {![::QuickPalette::Visible] && $::QuickPalette::Area eq $area} "Hidden palette reacted to Relocate"

# WatchRead coalesces multiple queued area updates and stops cleanly on EOF.
::QuickPalette::Show {0 0 1000 720}
update idletasks
set ::QuickPalette::Offset {}
set watchFile [file join $root watch.out]
set wf [open $watchFile w]
puts $wf "toolbar-watch-ready"
puts $wf "area 100 100 1100 820"
puts $wf "area 400 120 1400 840"
close $wf
set ch [open $watchFile r]
set ::QuickPalette::WatchPipe $ch
set gen [incr ::QuickPalette::WatchSerial]
::QuickPalette::WatchRead $ch $gen
update idletasks
check {$::QuickPalette::WatchPipe eq "" && $::QuickPalette::Area eq {400 120 1400 840}} "WatchRead did not coalesce or close on EOF"

# Persisted relative offset survives restart; corrupt file ignored; ResetOffset clears.
::QuickPalette::EndDrag
set ::QuickPalette::Offset {right 28 110}
set ::QuickPalette::Drag {0 0}
::QuickPalette::EndDrag
check {[file isfile $::QuickPalette::OffsetPreference] && [string trim [::QuickPreferences::Read $::QuickPalette::OffsetPreference]] eq {right 28 110}} "Offset not persisted"
set ::QuickPalette::Offset {}
set ::QuickPalette::OffsetLoaded 0
::QuickPalette::LoadOffset
check {$::QuickPalette::Offset eq {right 28 110}} "Offset not reloaded"
::QuickPreferences::Write $::QuickPalette::OffsetPreference {bogus 10 20}
set ::QuickPalette::Offset {}
set ::QuickPalette::OffsetLoaded 0
::QuickPalette::LoadOffset
check {$::QuickPalette::Offset eq ""} "Corrupt offset accepted"
::QuickPalette::ResetOffset
check {![file exists $::QuickPalette::OffsetPreference] && $::QuickPalette::Offset eq ""} "ResetOffset failed"

# Skip spawning standalone watcher when merged helper relay is already active.
proc ::QuickPalette::CanWatch {} {return 1}
proc ::QuickFindKey::ToolbarActive {} {return 1}
check {[::QuickPalette::StartWatch]==1 && $::QuickPalette::WatchPipe eq ""} "StartWatch spawned duplicate helper"
puts "PASS: multi-monitor relocate, relative offsets, persistence, merged relay skip, compact rebuild, stale drag refresh and watch coalescing"
destroy $w
file delete -force -- $root
