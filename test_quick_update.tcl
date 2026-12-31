# Use real nonblocking Tk channels with an isolated local Tcl child as a
# deterministic substitute for the network. Never run this script in Capture.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]]} {error "Standalone only"}
package require Tk
wm withdraw .
proc check {cond why} {if {![uplevel 1 [list expr $cond]]} {error $why}}
proc bgerror {msg} {puts stderr $::errorInfo; exit 1}
set dir [file join $::env(TEMP) "Oqt update [pid]-[clock clicks]"]
if {[file exists $dir]} {error "Test directory already exists"}
file mkdir $dir
foreach name {TEMP TMP LOCALAPPDATA} {set ::env($name) $dir}
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
proc ::NetNavigator::WorkArea {w} {return {0 0 1366 768}}
set ::QuickToolsHelp::ToolsVersion 0.9.0
set worker [file join $dir responder.tcl]
set ch [open $worker w]
puts $ch {
    after 120
    puts -nonewline [string range [lindex $argv 0] 0 5]
    flush stdout
    after 35
    puts [string range [lindex $argv 0] 6 end]
}
close $ch
set calls {}
set checksum [string repeat a 64]
set meta "0.10.0 2026.12.29 $checksum github"
set mock "OK $meta"
proc ::QuickUpdate::Connect {arguments} {
    lappend ::calls $arguments
    return [open [list | [info nameofexecutable] $::worker $::mock] r]
}
proc waitForReply {} {
    set t [after 5500 {set ::QuickUpdate::Phase failed}]
    while {$::QuickUpdate::Channel ne "" && $::QuickUpdate::Phase ne "failed"} {vwait ::QuickUpdate::Phase}
    after cancel $t
    update
    check {$::QuickUpdate::Channel eq "" && $::QuickUpdate::Timer eq ""} "Leaked request"
}
set w $::QuickKeys::Window
set u $w.view.about.update
::QuickKeys::Open about
update
check {![llength $calls] && ![winfo ismapped $u.download] && ![winfo ismapped $u.folder]} "Contacted network or offered unchecked release"
set tick 0
$u.check invoke
after 10 {set ::tick 1}
$u.check invoke
::QuickUpdate::Start download
check {$::QuickUpdate::Phase eq "checking" && [$u.check cget -state] eq "disabled"} "Not asynchronous"
update
check {[winfo ismapped $u.progress] && $::QuickUpdate::ProgressTimer ne ""} "Missing check progress bar"
::QuickKeys::Tab options
waitForReply
check {$tick && $calls eq {{--quick-check 0.9.0}} && $::QuickUpdate::Phase eq "available" && $::QuickKeys::Page eq "options" && $::QuickUpdate::ProgressTimer eq ""} "Duplicate request or wrong version comparison"
::QuickKeys::Tab about
update
check {[winfo ismapped $u.download] && ![winfo ismapped $u.folder] && ![winfo ismapped $u.progress]} "Missing download button"
puts "PASS: manual check, nonblocking split reply, no duplicate or automatic request, numeric versions"
set path [::QuickUpdate::ZipPath]
check {[file tail $path] eq "OrCADQuickTools-v0.10.0-2026.12.29-runtime.zip" && [string first $dir $path]==0} "Unexpected download path"
file mkdir [file dirname $path]
close [open $path w]
set mock "SAVED $meta"
$u.download invoke
update
check {[winfo ismapped $u.progress] && $::QuickUpdate::ProgressTimer ne ""} "Missing download progress bar"
::QuickKeys::Close
waitForReply
check {![winfo exists $w] && [lindex $calls end] eq "--quick-download 0.9.0 $meta" && $::QuickUpdate::Phase eq "saved" && $::QuickUpdate::ProgressTimer eq ""} "Closed dialog resurrected or metadata changed"
::QuickKeys::Open about
update
check {[winfo ismapped $u.folder] && ![winfo ismapped $u.download] && [llength $calls]==2} "Lost verified result"
file delete -- $path
$u.folder invoke
check {$::QuickUpdate::Phase eq "error" && $::QuickUpdate::Release eq ""} "Missing file accepted"
puts "PASS: pinned metadata, close in flight, verified folder only, vanished ZIP"
foreach {version phase} {0.8.9 ahead 0.9.0 current 0.10.0 available} {
    ::QuickUpdate::Reply check "OK $version 2026.12.29 $checksum gitee"
    update
    check {$::QuickUpdate::Phase eq $phase && [winfo ismapped $u.download]==($phase eq "available")} "Comparison failed"
}
foreach reply [list "ERROR NETWORK" "ERROR HASH" "ERROR CONFLICT" "SAVED $meta" "OK $meta extra" "OK $meta\nignored" {OK [error injected]} {}] {
    ::QuickUpdate::Reply check $reply
    ::QuickUpdate::Start download
    check {$::QuickUpdate::Phase eq "error" && $::QuickUpdate::Release eq "" && [llength $calls]==2} "Invalid response enabled download"
}
::QuickUpdate::Reply check "OK $meta"
::QuickUpdate::Reply download "SAVED 0.11.0 2026.12.29 $checksum github"
check {$::QuickUpdate::Phase eq "error"} "Download reply changed version"
puts "PASS: older, equal, new, malformed, conflicting, stale and mismatched replies"
# Upgrade is opt-in and needs the exact metadata from check, including the
# source. Even after download, the installer must validate the package again.
set mock "QUEUED $meta"
$u.upgrade invoke
check {![llength [info commands ::RegisterAction]] && [llength $calls]==2} "Unchecked upgrade started"
::QuickUpdate::Reply check "OK $meta"
update
check {[winfo ismapped $u.notes] && [winfo ismapped $u.upgrade] &&
       [winfo x $u.daily]+[winfo width $u.daily]<=[winfo x $u.download] &&
       [winfo x $u.download]+[winfo width $u.download]<=[winfo x $u.upgrade]} "Actions missing or overlapping"
set ::env(WINDIR) $dir
proc ::QuickUpdate::exec {args} {set ::link $args}
foreach site {github gitee} base [list $::QuickToolsHelp::Repository $::QuickToolsHelp::Mirror] {
    ::QuickUpdate::Reply check "OK 0.10.0 2026.12.29 $checksum $site"
    $u.notes invoke
    check {[lindex $::link end-1] eq "$base/blob/main/CHANGELOG.md" && [string first https:// $base]==0} "Unexpected changelog URL"
}
rename ::QuickUpdate::exec {}
::QuickUpdate::Reply check "OK $meta"
$u.upgrade invoke
$u.upgrade invoke
$u.check invoke
check {$::QuickUpdate::Phase eq "preparing" && [$u.check cget -state] eq "disabled" &&
       [lindex $calls end] eq "--quick-upgrade 0.9.0 $meta [pid]" && [llength $calls]==3} "Upgrade was not pinned or was requested twice"
update
check {[winfo ismapped $u.progress] && $::QuickUpdate::ProgressTimer ne "" &&
       [string first "\u624B\u52A8" [$u.status cget -text]]>=0 &&
       [string first "\u5173\u95ED" [$u.status cget -text]]>=0} "Missing preparing progress or manual close hint"
::QuickKeys::Close
waitForReply
check {![winfo exists $w] && $::QuickUpdate::Phase eq "queued" && $::QuickUpdate::ProgressTimer eq ""} "Closed window restored by upgrade"
::QuickKeys::Open about
update
check {![winfo ismapped $u.upgrade] && ![winfo ismapped $u.notes] && ![winfo ismapped $u.progress] && [$u.check cget -state] eq "normal" &&
       [string first "\u5C1A\u672A\u5B89\u88C5" [$u.status cget -text]]>=0 &&
       [string first "\u624B\u52A8" [$u.status cget -text]]>=0 &&
       [string first "\u5173\u95ED" [$u.status cget -text]]>=0} "Queued installer reported completed, missing close hint, or disabled retry"
set mock "OK $meta"
$u.check invoke
waitForReply
set mock "SAVED $meta"
close [open $path w]
$u.download invoke
waitForReply
check {$::QuickUpdate::Phase eq "saved" && [winfo ismapped $u.folder] && [winfo ismapped $u.upgrade]} "No upgrade after manual save"
set mock "QUEUED $meta"
$u.upgrade invoke
waitForReply
check {$::QuickUpdate::Phase eq "queued" && [lindex $calls end] eq "--quick-upgrade 0.9.0 $meta [pid]"} "Saved file bypassed upgrade verification"
puts "PASS: opt-in upgrade from available or saved, pinned arguments, queued state and retry, source-specific changelog"
foreach reply [list "QUEUED 0.11.0 2026.12.29 $checksum github" "QUEUED 0.10.0 2026.12.29 $checksum gitee" "SAVED $meta" \
                   "ERROR SIGNATURE" "ERROR START" "ERROR TARGET" "ERROR BUSY"] {
    ::QuickUpdate::Reply check "OK $meta"
    ::QuickUpdate::Reply upgrade $reply
    update
    check {$::QuickUpdate::Phase eq "error" && $::QuickUpdate::Release eq "" && ![winfo ismapped $u.upgrade] &&
           [$u.check cget -state] eq "normal"} "Unsafe upgrade reply accepted: $reply"
    if {[string match "ERROR *" $reply]} {check {[string first EXE [$u.status cget -text]]<0} "Unknown error $reply"}
}
puts "PASS: installer mismatch and signature, target, launch and busy errors"

# No startup traffic from tclsh even if a test has stubbed Capture commands.
set n $::QuickUpdate::Notice
set last $::QuickUpdate::Last
set pref $::QuickUpdate::Preference
proc ::RegisterAction {args} {}
::QuickUpdate::Initialize
check {![::QuickUpdate::CaptureHost] && $::QuickUpdate::Enabled && $::QuickUpdate::Startup eq "" &&
       ![file exists $last] && ![file exists $pref]} "Startup running in tclsh or wrote preferences"
rename ::RegisterAction {}
set calls {}
set mock "OK $meta"
proc ::QuickUpdate::CaptureHost {} {return 1}
proc simulateLaunch {} {
    set ::QuickUpdate::Initialized 0
    ::QuickUpdate::Initialize
}
simulateLaunch
set timer $::QuickUpdate::Startup
::QuickUpdate::Initialize
check {$timer ne "" && $timer eq $::QuickUpdate::Startup && ![llength $calls]} "No delay or duplicate startup timer"
$u.daily invoke
check {!$::QuickUpdate::Enabled && ![::QuickUpdate::ReadEnabled] && $::QuickUpdate::Startup eq "" &&
       [lsearch -exact [after info] $timer]<0} "Preference not persisted or timer not cancelled"
simulateLaunch
check {!$::QuickUpdate::Enabled && $::QuickUpdate::Startup eq ""} "Disabled check started"
$u.check invoke
waitForReply
check {$calls eq {{--quick-check 0.9.0}} && ![winfo exists $n]} "Disabled automatic check prevented manual check"
$u.daily invoke
check {[::QuickUpdate::ReadEnabled] && $::QuickUpdate::Startup eq "" && [llength $calls]==1} "Re-enabling started a download"
set ::QuickUpdate::Preference $dir
$u.daily invoke
set ::QuickUpdate::Preference $pref
check {$::QuickUpdate::Enabled && [::QuickUpdate::ReadEnabled] && [string first "\u65E0\u6CD5\u4FDD\u5B58" [$u.status cget -text]]>=0} "Failed write did not roll back"
::QuickKeys::Close
set today [clock format [clock seconds] -format %Y-%m-%d]
::QuickPreferences::Write $last 1999-12-31
set lock "$last.$today.lock"
close [open $lock w]
simulateLaunch
::QuickUpdate::Daily
check {[llength $calls]==1 && [file exists $lock]} "Overrode another instance's reservation"
file delete -- $lock
simulateLaunch
::QuickUpdate::Daily
waitForReply
check {![winfo exists $w] && [winfo ismapped $n] && [grab current] eq "" && [llength $calls]==2 &&
       [::QuickPreferences::Read $last] eq $today && ![file exists $lock]} "No notification, modal result or duplicate call"
$n.later invoke
check {![winfo exists $n] && $::QuickUpdate::NoticeTimer eq ""} "Notice not dismissible"
simulateLaunch
::QuickUpdate::Daily
check {![winfo exists $n] && [llength $calls]==2} "Second automatic check on same day"
puts "PASS: Capture-only startup, delayed single timer, preference persistence, daily lock, manual override and no unsolicited downloads"
::QuickPreferences::Write $last 1999-12-31
simulateLaunch
::QuickUpdate::Daily
waitForReply
$n.view invoke
update
check {![winfo exists $n] && [winfo ismapped $u.upgrade] && [llength $calls]==3} "Notice did not open cached update details"
::QuickPreferences::Write $last 1999-12-31
simulateLaunch
::QuickUpdate::Daily
$u.daily invoke
::QuickKeys::Close
waitForReply
check {![winfo exists $n] && ![winfo exists $w] && [llength $calls]==4} "Disabled in-flight notification appeared"
::QuickKeys::Open about
$u.daily invoke
set mock "ERROR NETWORK"
::QuickPreferences::Write $last 1999-12-31
simulateLaunch
::QuickUpdate::Daily
waitForReply
check {![winfo exists $n] && $::QuickUpdate::Phase eq "error" && [llength $calls]==5} "Network failure popup"
set mock "OK $meta"
::QuickPreferences::Write $last 1999-12-31
simulateLaunch
$u.check invoke
waitForReply
check {$::QuickUpdate::Startup eq "" && ![winfo exists $n] && [llength $calls]==6 &&
       [::QuickPreferences::Read $last] eq $today} "Manual check left an automatic check scheduled"
puts "PASS: clickable notification, no interruption on failure or opt-out, manual startup check cancels pending check"
::QuickUpdate::Start check
::QuickUpdate::Finish $::QuickUpdate::Channel TIMEOUT
check {$::QuickUpdate::Phase eq "error" && $::QuickUpdate::Channel eq "" && [$u.check cget -state] eq "normal"} "Timeout did not recover"
proc ::QuickUpdate::Connect {arguments} {error "No helper"}
$u.check invoke
check {$::QuickUpdate::Phase eq "error" && [string first "EXE" [$u.status cget -text]]>=0} "Missing EXE not reported"
after 350 {set ::done 1}
vwait ::done
puts "PASS: timeout and missing helper recover without reopening the window"
destroy $w
file delete -force -- $dir
