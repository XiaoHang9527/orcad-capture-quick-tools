# Real two-file entry and cleanup worker, isolated from installed Capture.
if {[llength [info commands RegisterAction]] || [llength [info commands GetActivePage]] ||
    ![string match -nocase "tclsh*.exe" [file tail [info nameofexecutable]]]} {error "Run in standalone Tcl only"}
proc check {condition reason} {if {![uplevel 1 [list expr $condition]]} {error $reason}}
proc putFile {name value} {
    set path [file join $::dir $name]
    set ch [open $path w]; fconfigure $ch -translation binary
    puts -nonewline $ch $value; close $ch
    return $path
}
set dir [file normalize [file join $::env(TEMP) "OQT logs [pid]-[clock clicks]"]]
if {[file exists $dir]} {error "Test collision"}
file mkdir $dir
foreach key {TMP TEMP LOCALAPPDATA} {set ::env($key) $dir}
# Abort before invoking any cleanup worker if a child cannot see the sandbox.
set probe [exec [info nameofexecutable] << {
    puts [expr {[file tail $::env(TMP)] eq [file tail $::env(TEMP)] &&
        [file tail $::env(TMP)] eq [file tail $::env(LOCALAPPDATA)]}]
    puts [file tail $::env(TMP)]
}]
check {[string trim $probe] eq "1\n[file tail $dir]"} "temp environment not isolated"
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
source $entry
check {!$::QuickLog::Scheduled && ![::QuickLog::Debug]} "opt-in must start disabled"
check {[file exists $::QuickLog::Helper]} "Build both runtime files before testing"
set secret PRIVATE_TEST_NET_142
::QuickToolbar::Trace $secret
::OrCADWheel::Log $secret
::SignalsNavigation::Log $secret
check {[glob -nocomplain -directory $dir *.log] eq ""} "normal traffic wrote logs"
::QuickToolbar::Trace $secret {WARN toolbar test}
::OrCADWheel::Log $secret {ERROR controller test}
::SignalsNavigation::Log $secret {WARN signals test}
proc ::SelectedPinNetExport::Execute {} {error $::secret}
proc ::QuickDialogs::Native args {set ::dialog $args}
::SelectedPinNetExport::Run
check {[string first $secret $::dialog]>=0} "normal on-screen error lost"
set logs [glob -directory $dir *.log]
check {[llength $logs]==4} "expected four warning/error logs"
foreach path $logs {
    set text [::QuickPreferences::Read $path]
    check {[regexp {(WARN|ERROR) } $text] && [string first $secret $text]<0} "privacy or severity"
}
puts "PASS: quiet success and redacted warnings, native error dialog retained"
set signal $::SignalsNavigation::LogFile
check {[::QuickLog::Toggle] && [::QuickLog::Debug]} "could not enable debug"
source $entry
check {[::QuickLog::Debug]} "preference lost on reload"
::SignalsNavigation::Log "debug $secret"
check {[string first $secret [::QuickPreferences::Read $signal]]>=0} "missing debug detail"
set before [file size $signal]
check {![::QuickLog::Toggle]} "could not disable debug"
::SignalsNavigation::Log $secret
check {[file size $signal]==$before} "detail persisted after switch off"
::QuickPreferences::Write [::QuickLog::Preference] "true"
check {![::QuickLog::Debug]} "corrupt preference enabled debug"
set foreign [putFile OrCADWheelZoom-user.log "unrelated"]
check {![::QuickLog::Write $foreign $secret {ERROR unknown}]} "wrote outside allow-list"
::QuickLog::Toggle
set large [string repeat "\u4E2D\u6587" 12000]
for {set n 0} {$n < 9} {incr n} {
    check {[::QuickLog::Write $signal "row$n $large"] && [file size $signal]<=524288} "UTF-8 rollover failed"
}
set f [open $signal r]; fconfigure $f -encoding utf-8
set text [read $f]; close $f
check {[string first row0 $text]<0 && [string first "row8 $large" $text]>=0} "rollover split a record"
putFile OrCADSignalsNavigation.log "# OQT 1000000000\nold"
::SignalsNavigation::Log "new"
check {[string first "old" [::QuickPreferences::Read $signal]]<0} "active file did not expire"
puts "PASS: debug opt-in, persistence, opt-out, age and UTF-8 size limits"
set live [putFile OrCADWheelZoom-[pid]--88.state "hover 1"]
set stale [putFile OrCADWheelZoom-2147483647--88.state "hover 0"]
set status [putFile OrCADWheelZoom-2147483647--88.state.status "stopped"]
set old [putFile OrCADQuickTools-Toolbar-2147483647.log "old"]
file mtime $old [expr {[clock seconds]-8*86400}]
proc ::QuickUpdate::CaptureHost {} {return 1}
::QuickLog::Initialize
::QuickLog::Initialize
set starts 0
foreach id [after info] {if {[lindex [after info $id] 0] eq "::QuickLog::Maintain"} {incr starts}}
check {$starts == 1} "maintenance not scheduled once"
update idletasks
for {set n 0} {$n<125 && ([file exists $stale] || [file exists $old] || [file exists $status])} {incr n} {after 40}
check {![file exists $old] && ![file exists $stale] && ![file exists $status] && [file exists $live]} "maintenance missed stale files or removed a live state"
set result [::QuickLog::Clear]
check {[string first " 4 " $result]>=0 && [llength [glob -directory $dir *.log]]==1 && [file exists $foreign]} "unexpected cleanup result $result"
check {[::QuickLog::Debug] && [file exists $live]} "clear removed settings or controller"
check {[string first "\u6682\u65E0" [::QuickLog::Clear]]>=0} "empty clear not reported"
set ::QuickLog::Helper [file join $dir missing.exe]
check {[catch {::QuickLog::Clear}]} "missing EXE incorrectly reported success"
puts "PASS: real helper startup and manual cleanup, disabled navigation, live PID, empty result and missing EXE"
file delete -- $live $foreign [::QuickLog::Preference]
file delete -- [file dirname [::QuickLog::Preference]]
file delete -- $dir
