# Capture 16.6 / 17.4 share the explicit opt-in. Do not include it in profile
# import/export. Neither diagnostics nor maintenance may interrupt design work.
namespace eval ::QuickLog {
    variable Helper [file normalize [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]]
    if {![info exists Scheduled]} {variable Scheduled 0}
}
proc ::QuickLog::Preference {} {
    if {![info exists ::env(LOCALAPPDATA)] || [file pathtype $::env(LOCALAPPDATA)] ne "absolute"} {return ""}
    return [::OrCADQuickTools::PreferencePath debug-logging.enabled]
}
proc ::QuickLog::Debug {} {
    if {[catch {
        set file [Preference]
        expr {[file isfile $file] && [file size $file] == 1 && [::QuickPreferences::Read $file] eq "1"}
    } enabled]} {return 0}
    return $enabled
}
proc ::QuickLog::Toggle {} {
    set next [expr {![Debug]}]
    if {[catch {::QuickPreferences::Write [Preference] $next}] || [Debug] != $next} {
        error "\u65E0\u6CD5\u4FDD\u5B58\u8C03\u8BD5\u65E5\u5FD7\u8BBE\u7F6E\uFF0C\u8BF7\u68C0\u67E5\u672C\u673A\u914D\u7F6E\u76EE\u5F55\u7684\u5199\u5165\u6743\u9650\u3002"
    }
    return $next
}

# Keep this set in sync with QuickDiagnostics.Current. Five Tcl and three
# native files at 512 KiB leave 1 MiB for retained logs of earlier versions.
# The third argument is a fixed event code only, never the original error.
proc ::QuickLog::Write {path detail {safe ""}} {
    set channel ""
    set failed [catch {
        if {![Debug]} {
            if {![regexp {^(WARN|ERROR) [a-zA-Z0-9 ._-]+$} $safe]} {return 0}
            set detail $safe
        }
        set name [file tail $path]
        if {[lsearch -exact {OrCADWheelZoom-controller.log OrCADQuickTools-Toolbar.log OrCADOffPageToggle.log OrCADSignalsNavigation.log OrCADPinNetExport.log} $name] < 0 ||
            $path ne [::OrCADQuickTools::TempPath $name]} {return 0}
        if {[string length $detail] > 32768} {set detail "[string range $detail 0 32767] ..."}
        set now [clock seconds]
        set bytes [encoding convertto utf-8 "[clock format $now -format {%Y-%m-%dT%H:%M:%S}] $detail\r\n"]
        if {[file exists $path] && [file type $path] ne "file"} {return 0}
        # Check and write through the same handle. Never append to a new
        # file after a concurrent cleanup, or extend beyond the checked end.
        set channel [open $path {RDWR CREAT}]
        fconfigure $channel -translation binary
        set prefix [read $channel 17]
        seek $channel 0 end
        set size [tell $channel]
        if {$size && ($size + [string length $bytes] > 524288 || [file mtime $path] <= $now-604800 ||
            ![regexp {^# OQT ([1-9][0-9]{9})\n} $prefix -> created] ||
            $created <= $now-604800 || $created > $now+60)} {
            # Tcl 8.4 does not have chan truncate.
            close $channel
            set channel [open $path w]
            fconfigure $channel -translation binary
            set size 0
        }
        if {!$size} {puts -nonewline $channel "# OQT $now\n"}
        puts -nonewline $channel $bytes
        close $channel
        set channel ""
    }]
    if {$channel ne ""} {catch {close $channel}}
    return [expr {!$failed}]
}

# The EXE owns the exact allow-list, PID checks and size/age policy. No TEMP
# scan in Capture's UI thread, even when mouse navigation is disabled.
proc ::QuickLog::Initialize {} {
    variable Scheduled
    if {!$Scheduled && [::QuickUpdate::CaptureHost]} {
        set Scheduled 1
        after idle ::QuickLog::Maintain
    }
}
proc ::QuickLog::Maintain {} {
    variable Helper
    if {[catch {exec $Helper --logs-clean < NUL >& NUL &}]} {
        catch {puts "\u5FEB\u6377\u5DE5\u5177\u65E0\u6CD5\u542F\u52A8\u65E5\u5FD7\u6E05\u7406\uFF0C\u8BF7\u68C0\u67E5\u914D\u5957 EXE\u3002"}
    }
}
proc ::QuickLog::Clear {} {
    variable Helper
    if {[catch {exec $Helper --logs-clear} result] ||
        ![regexp {^OQT-LOGS ([0-9]+) ([0-9]+)$} [string trim $result] -> removed skipped]} {
        error "\u65E5\u5FD7\u6E05\u7406\u672A\u5B8C\u6210\uFF0C\u8BF7\u68C0\u67E5\u4E34\u65F6\u76EE\u5F55\u6743\u9650\u548C\u914D\u5957 EXE \u7248\u672C\u3002"
    }
    if {$skipped} {return "\u5DF2\u6E05\u7406 $removed \u4E2A\u65E5\u5FD7\u6587\u4EF6\uFF0C\u8DF3\u8FC7 $skipped \u4E2A\u5360\u7528\u6216\u53D7\u4FDD\u62A4\u7684\u6587\u4EF6\u3002"}
    if {!$removed} {return "\u6682\u65E0\u53EF\u6E05\u7406\u7684\u5FEB\u6377\u5DE5\u5177\u65E5\u5FD7\u3002"}
    return "\u5DF2\u6E05\u7406 $removed \u4E2A\u5FEB\u6377\u5DE5\u5177\u65E5\u5FD7\u6587\u4EF6\u3002"
}
