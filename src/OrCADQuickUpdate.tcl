# Keep the request independent of the settings window. Never start a download
# on load, on tab changes, or in response to an automatic check.
namespace eval ::QuickUpdate {
    variable Helper [file normalize [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]]
    variable Preference [::QuickPreferences::Path update.enabled]
    variable Last [::QuickPreferences::Path update.last]
    variable Notice .orcadQuickUpdateNotice
    foreach {name initial} {
        Channel {} Timer {} Bytes {} Operation {} Release {} Phase idle Message {}
        Initialized 0 Enabled 1 Startup {} NoticeTimer {}
        ProgressTimer {} ProgressStep 0 StartedAt 0
    } {
        if {![info exists $name]} {variable $name $initial}
    }
    unset name initial
}
proc ::QuickUpdate::CaptureHost {} {
    return [expr {[string equal -nocase [file tail [info nameofexecutable]] Capture.exe] &&
        [llength [info commands ::RegisterAction]] && ![info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]}]
}
proc ::QuickUpdate::ReadEnabled {} {
    variable Preference
    if {![file exists $Preference]} {return 1}
    return [expr {![catch {::QuickPreferences::Read $Preference} setting] && [string trim $setting] eq "1"}]
}
proc ::QuickUpdate::Initialize {} {
    variable Initialized; variable Enabled; variable Startup
    if {$Initialized} {return}
    set Initialized 1
    set Enabled [ReadEnabled]
    if {$Enabled && [CaptureHost]} {set Startup [after 15000 ::QuickUpdate::Daily]}
}
proc ::QuickUpdate::CancelStartup {} {
    variable Startup
    if {$Startup ne ""} {after cancel $Startup; set Startup ""}
}
proc ::QuickUpdate::Toggle {} {
    variable Enabled; variable Preference
    # The checkbutton has already changed Enabled. Restore it on write failure.
    if {[catch {::QuickPreferences::Write $Preference $Enabled}]} {
        set Enabled [expr {!$Enabled}]
        set p $::QuickKeys::Window.view.about.update
        $p.status configure -fg #a53621 -text "\u65E0\u6CD5\u4FDD\u5B58\u68C0\u67E5\u8BBE\u7F6E\uFF0C\u8BF7\u68C0\u67E5\u914D\u7F6E\u76EE\u5F55\u7684\u5199\u5165\u6743\u9650\u3002"
        return
    }
    if {!$Enabled} {CancelStartup; Dismiss}
    Render
}
# The date-specific lock also prevents simultaneous launches of the same
# Capture family from starting two checks. A stale lock expires the next day.
proc ::QuickUpdate::ClaimDay {} {
    variable Last
    if {$Last eq ""} {return 0}
    set today [clock format [clock seconds] -format %Y-%m-%d]
    set lock "$Last.$today.lock"
    if {[catch {
        file mkdir [file dirname $Last]
        close [open $lock {WRONLY CREAT EXCL}]
    }]} {return 0}
    set claimed 0
    catch {
        if {![file exists $Last] || [string trim [::QuickPreferences::Read $Last]] ne $today} {
            ::QuickPreferences::Write $Last $today
            set claimed 1
        }
    }
    catch {file delete -- $lock}
    return $claimed
}
proc ::QuickUpdate::Daily {} {
    variable Enabled; variable Channel
    CancelStartup
    if {![CaptureHost] || !$Enabled || $Channel ne "" || ![ReadEnabled] || ![ClaimDay]} {return}
    Start daily
}
proc ::QuickUpdate::Dismiss {} {
    variable Notice; variable NoticeTimer
    if {$NoticeTimer ne ""} {after cancel $NoticeTimer; set NoticeTimer ""}
    if {[llength [info commands ::winfo]] && [winfo exists $Notice]} {destroy $Notice}
}
proc ::QuickUpdate::View {} {
    Dismiss
    if {[catch {::QuickKeys::Open about} reason]} {
        ::OrCADQuickTools::Log "\u65E0\u6CD5\u6253\u5F00\u66F4\u65B0\u9875\u9762\u3002$reason"
    }
}
proc ::QuickUpdate::Notify {} {
    variable Notice; variable NoticeTimer; variable Enabled; variable Release
    if {!$Enabled || ![ReadEnabled]} {return}
    ::QuickPalette::EnsureTk
    set p $::QuickKeys::Window.view.about
    if {[winfo exists $p] && [winfo viewable $p]} {return}
    Dismiss
    set w $Notice
    set font $::QuickKeys::Font
    set pad [expr {[font metrics $font -linespace]/2}]
    toplevel $w -bg white -padx $pad -pady $pad
    wm withdraw $w
    wm title $w "OrCAD Quick Tools"
    wm resizable $w 0 0
    wm protocol $w WM_DELETE_WINDOW ::QuickUpdate::Dismiss
    bind $w <Escape> ::QuickUpdate::Dismiss
    label $w.title -font $::QuickKeys::Bold -fg #174e85 -bg white \
        -text "\u53D1\u73B0\u65B0\u7248 v[lindex $Release 0]"
    button $w.view -text "\u67E5\u770B\u66F4\u65B0" -command ::QuickUpdate::View -cursor hand2 \
        -font $font -bg #155ca2 -fg white -padx $pad -relief flat -bd 0
    button $w.later -text "\u7A0D\u540E" -command ::QuickUpdate::Dismiss -cursor hand2 \
        -font $font -bg white -fg #254661 -padx $pad -relief flat -bd 0
    pack $w.title $w.view $w.later -side left -padx $pad
    update idletasks
    foreach {l t r b} [::QuickDialogs::Area $w] break
    set x [::NetNavigator::Clamp [expr {$r-[winfo reqwidth $w]-4*$pad}] $l $r]
    set y [::NetNavigator::Clamp [expr {$b-[winfo reqheight $w]-8*$pad}] $t $b]
    wm geometry $w "+$x+$y"
    wm deiconify $w
    set NoticeTimer [after 30000 ::QuickUpdate::Dismiss]
}
proc ::QuickUpdate::Folder {} {
    if {![info exists ::env(LOCALAPPDATA)] || [file pathtype $::env(LOCALAPPDATA)] ne "absolute"} {return ""}
    return [file join $::env(LOCALAPPDATA) OrCADQuickTools downloads]
}
proc ::QuickUpdate::ZipPath {} {
    variable Release
    if {[Folder] eq "" || [llength $Release] != 4} {return ""}
    foreach {v date sum source} $Release break
    return [file join [Folder] "OrCADQuickTools-v$v-$date-runtime.zip"]
}
proc ::QuickUpdate::Reveal {} {
    variable Phase
    if {$Phase ne "saved"} {return}
    if {![file isfile [ZipPath]]} {Failure MISSING; return}
    if {[catch {exec [file join $::env(WINDIR) explorer.exe] [file nativename [Folder]] &}]} {
        variable Message
        set Message "\u8BF7\u624B\u52A8\u6253\u5F00\u76EE\u5F55  [file nativename [Folder]]"
        Render
    }
}
proc ::QuickUpdate::Changes {} {
    variable Release; variable Phase
    if {$Phase ne "available" && $Phase ne "saved"} {return}
    set root $::QuickToolsHelp::Repository
    if {[lindex $Release 3] eq "gitee"} {set root $::QuickToolsHelp::Mirror}
    set url "$root/blob/main/CHANGELOG.md"
    if {[catch {exec [file join $::env(WINDIR) System32 rundll32.exe] url.dll,FileProtocolHandler $url &}]} {
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u66F4\u65B0\u8BF4\u660E" \
            -message "\u8BF7\u5728\u6D4F\u89C8\u5668\u4E2D\u6253\u5F00\u4EE5\u4E0B\u5730\u5740\u3002\n$url"
    }
}
proc ::QuickUpdate::StatusText {} {
    variable Phase; variable Message; variable StartedAt
    if {[lsearch -exact {checking downloading preparing} $Phase] >= 0 && $StartedAt > 0} {
        set elapsed [expr {[clock seconds] - $StartedAt}]
        if {$elapsed >= 1} {return "$Message\uFF08\u5DF2\u8017\u65F6 $elapsed \u79D2\uFF09"}
    }
    return $Message
}
proc ::QuickUpdate::StopProgress {} {
    variable ProgressTimer; variable ProgressStep
    if {$ProgressTimer ne ""} {after cancel $ProgressTimer; set ProgressTimer ""}
    set ProgressStep 0
    if {![llength [info commands ::winfo]]} {return}
    set p $::QuickKeys::Window.view.about.update
    if {[winfo exists $p.progress]} {
        catch {$p.progress delete bar}
        catch {grid remove $p.progress}
    }
}
proc ::QuickUpdate::TickProgress {} {
    variable ProgressTimer; variable ProgressStep; variable Phase
    set ProgressTimer ""
    if {[lsearch -exact {checking downloading preparing} $Phase] < 0} {
        StopProgress
        return
    }
    if {![llength [info commands ::winfo]]} {return}
    set p $::QuickKeys::Window.view.about.update
    if {![winfo exists $p.progress] || ![winfo exists $p.status]} {return}
    set width [winfo width $p.progress]
    if {$width < 20} {set width [winfo reqwidth $p.progress]}
    if {$width < 20} {set width 240}
    set height [winfo height $p.progress]
    if {$height < 4} {set height 6}
    set bar [expr {$width / 3}]
    if {$bar < 48} {set bar 48}
    if {$bar > $width} {set bar $width}
    set travel [expr {$width + $bar}]
    set x [expr {($ProgressStep * 14) % $travel - $bar}]
    $p.progress delete bar
    $p.progress create rectangle $x 0 [expr {$x + $bar}] $height -fill #155ca2 -outline {} -tags bar
    incr ProgressStep
    $p.status configure -text [StatusText]
    set ProgressTimer [after 80 ::QuickUpdate::TickProgress]
}
proc ::QuickUpdate::Resize {u width pad} {
    set wrap [expr {$width - 2 * $pad}]
    if {$wrap >= 120 && [winfo exists $u.status]} {
        $u.status configure -wraplength $wrap
    }
}
proc ::QuickUpdate::Render {} {
    variable Phase; variable Message; variable ProgressTimer
    set busy [expr {[lsearch -exact {checking downloading preparing} $Phase] >= 0}]
    if {!$busy} {StopProgress}
    if {![llength [info commands ::winfo]]} {return}
    set p $::QuickKeys::Window.view.about.update
    if {![winfo exists $p.status]} {return}
    $p.check configure -state [expr {$busy ? "disabled" : "normal"}] -text "\u68C0\u67E5\u66F4\u65B0"
    grid remove $p.notes $p.download $p.folder $p.upgrade
    set color #354e6c
    set text [StatusText]
    switch -- $Phase {
        idle {set text "\u4F18\u5148\u4ECE Gitee \u68C0\u67E5\u66F4\u65B0\uFF0C\u65E0\u6CD5\u83B7\u53D6\u65F6\u81EA\u52A8\u5207\u6362\u5230 GitHub\u3002"}
        checking {$p.check configure -text "\u6B63\u5728\u68C0\u67E5\u2026"}
        available {grid $p.notes; grid $p.download; grid $p.upgrade; set color #135c9f}
        downloading {$p.check configure -text "\u6B63\u5728\u4E0B\u8F7D\u2026"}
        saved {grid $p.notes; grid $p.folder; grid $p.upgrade; set color #116549}
        preparing {$p.check configure -text "\u51C6\u5907\u5347\u7EA7\u2026"}
        queued {set color #135c9f}
        error {set color #a53621}
    }
    $p.status configure -text $text -fg $color
    if {$busy} {
        grid $p.progress
        if {$ProgressTimer eq ""} {TickProgress}
    }
}
proc ::QuickUpdate::Failure {code} {
    variable Phase; variable Message; variable Release; variable StartedAt
    set Phase error
    set Release {}
    set StartedAt 0
    switch -- $code {
        NETWORK {set Message "\u65E0\u6CD5\u8FDE\u63A5\u66F4\u65B0\u6E90\uFF0C\u8BF7\u68C0\u67E5\u7F51\u7EDC\u6216\u7A0D\u540E\u91CD\u8BD5\u3002"}
        TIMEOUT {set Message "\u8BF7\u6C42\u8D85\u65F6\uFF0C\u8BF7\u7A0D\u540E\u91CD\u65B0\u68C0\u67E5\u3002"}
        MANIFEST {set Message "\u672A\u83B7\u53D6\u5230\u6709\u6548\u7684\u7248\u672C\u6E05\u5355\uFF0C\u8BF7\u7A0D\u540E\u91CD\u8BD5\u3002"}
        CONFLICT {set Message "\u4E24\u4E2A\u4ED3\u5E93\u7684\u540C\u7248\u672C\u5B89\u88C5\u5305\u4E0D\u4E00\u81F4\uFF0C\u5DF2\u505C\u6B62\u4E0B\u8F7D\u3002"}
        NOTNEWER {set Message "\u4EC5\u652F\u6301\u4E0B\u8F7D\u6BD4\u5F53\u524D\u7248\u672C\u66F4\u65B0\u7684\u5B89\u88C5\u5305\u3002"}
        HASH {set Message "\u5B89\u88C5\u5305 SHA-256 \u6821\u9A8C\u4E0D\u7B26\uFF0C\u672A\u4FDD\u5B58\u3002\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
        PACKAGE {set Message "\u5B89\u88C5\u5305\u5185\u5BB9\u6216\u7248\u672C\u4E0D\u7B26\uFF0C\u672A\u4FDD\u5B58\u3002\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
        EXISTS {set Message "\u4E0B\u8F7D\u76EE\u5F55\u5DF2\u6709\u540C\u540D\u6587\u4EF6\u4E14\u5185\u5BB9\u4E0D\u540C\uFF0C\u672A\u8986\u76D6\u3002"}
        IO {set Message "\u65E0\u6CD5\u4FDD\u5B58\u5B89\u88C5\u5305\uFF0C\u8BF7\u68C0\u67E5\u4E0B\u8F7D\u76EE\u5F55\u6743\u9650\u548C\u53EF\u7528\u7A7A\u95F4\u3002"}
        MISSING {set Message "\u672A\u627E\u5230\u5DF2\u4E0B\u8F7D\u7684\u6587\u4EF6\uFF0C\u8BF7\u91CD\u65B0\u68C0\u67E5\u3002"}
        SIGNATURE {set Message "\u7248\u672C\u7B7E\u540D\u65E0\u6548\u6216\u7F3A\u5931\uFF0C\u5DF2\u505C\u6B62\u5347\u7EA7\u3002"}
        TARGET {set Message "\u672A\u627E\u5230\u53EF\u5B89\u5168\u5347\u7EA7\u7684 Capture \u5B89\u88C5\u76EE\u5F55\u3002"}
        START {set Message "\u65E0\u6CD5\u542F\u52A8\u5347\u7EA7\u7A0B\u5E8F\uFF0C\u8BF7\u68C0\u67E5\u5B89\u88C5\u76EE\u5F55\u548C\u7CFB\u7EDF\u6743\u9650\u3002"}
        BUSY {set Message "\u5DF2\u6709\u5347\u7EA7\u7A0B\u5E8F\u6B63\u5728\u8FD0\u884C\uFF0C\u8BF7\u5148\u5B8C\u6210\u6216\u53D6\u6D88\u8BE5\u4EFB\u52A1\u3002"}
        default {set Message "\u66F4\u65B0\u52A9\u624B\u4E0D\u53EF\u7528\uFF0C\u8BF7\u786E\u8BA4\u5DF2\u540C\u65F6\u66F4\u65B0 TCL \u548C EXE\u3002"}
    }
    Render
}
proc ::QuickUpdate::Reply {action line} {
    variable Phase; variable Message; variable Release; variable StartedAt
    set StartedAt 0
    if {[regexp {^ERROR ([A-Z]+)$} $line _ code]} {Failure $code; return}
    if {![regexp {^(OK|SAVED|QUEUED) ([0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}) ([0-9]{4}\.[0-9]{2}\.[0-9]{2}) ([0-9a-f]{64}) (github|gitee)$} \
            $line _ result version date checksum source]} {Failure REPLY; return}
    set info [list $version $date $checksum $source]
    if {($action eq "check" || $action eq "daily") && $result eq "OK"} {
        set Release {}
        set from [expr {$source eq "github" ? "GitHub" : "Gitee"}]
        set cmp [package vcompare $version $::QuickToolsHelp::ToolsVersion]
        if {$cmp > 0} {
            set Release $info
            set Phase available
            set Message "\u53D1\u73B0\u65B0\u7248 v$version   \u00B7   $date   \u00B7   $from"
        } elseif {$cmp == 0} {
            set Phase current
            set Message "$from \u516C\u5F00\u7248 v$version\uFF0C\u4E0E\u5F53\u524D\u7248\u672C\u4E00\u81F4\u3002"
        } else {
            set Phase ahead
            set Message "\u5F53\u524D\u7248\u672C\u8F83\u65B0\uFF0C$from \u516C\u5F00\u7248\u4E3A v$version\u3002"
        }
    } elseif {$action eq "download" && $result eq "SAVED" && $info eq $Release} {
        if {![file isfile [ZipPath]]} {Failure MISSING; return}
        set Phase saved
        set Message "v$version \u5DF2\u4E0B\u8F7D\u5E76\u901A\u8FC7 SHA-256 \u6821\u9A8C\uFF0C\u5C1A\u672A\u5B89\u88C5\u3002"
    } elseif {$action eq "upgrade" && $result eq "QUEUED" && $info eq $Release} {
        set Phase queued
        set Message "v$version \u5C1A\u672A\u5B89\u88C5\u3002\u72EC\u7ACB\u5347\u7EA7\u7A97\u53E3\u5DF2\u6253\u5F00\uFF0C\u8BF7\u5728\u5347\u7EA7\u7A97\u53E3\u70B9\u201C\u786E\u8BA4\u5347\u7EA7\u201D\u540E\uFF0C\u624B\u52A8\u4FDD\u5B58\u56FE\u7EB8\u5E76\u5173\u95ED Cadence / Capture\uFF0C\u9000\u51FA\u540E\u5C06\u81EA\u52A8\u5F00\u59CB\u5B89\u88C5\u3002"
    } else {
        Failure REPLY
        return
    }
    Render
    if {$action eq "daily" && $Phase eq "available" && [catch {Notify} reason]} {
        Dismiss
        ::OrCADQuickTools::Log "$Message\u3002\u8BF7\u5728\u201C\u5173\u4E8E\u4E0E\u66F4\u65B0\u201D\u4E2D\u67E5\u770B\u3002"
    }
}
proc ::QuickUpdate::Finish {pipe {errorCode ""}} {
    variable Channel; variable Timer; variable Bytes; variable Operation; variable StartedAt
    if {$Channel eq "" || $pipe ne $Channel} {return}
    if {$Timer ne ""} {after cancel $Timer}
    set Timer ""
    set Channel ""
    set StartedAt 0
    catch {fileevent $pipe readable {}}
    # Keep nonblocking mode at close, including timeout and helper failure.
    catch {close $pipe}
    if {$errorCode ne ""} {
        Failure $errorCode
    } else {
        Reply $Operation [string trimright $Bytes "\r\n"]
    }
    set Bytes ""
}
proc ::QuickUpdate::Read {pipe} {
    variable Channel; variable Bytes
    if {$Channel ne $pipe} {return}
    if {[catch {append Bytes [read $pipe 513]}] || [string length $Bytes] > 512} {
        Finish $pipe REPLY
    } elseif {[eof $pipe]} {
        Finish $pipe
    }
}
proc ::QuickUpdate::Connect {arguments} {
    variable Helper
    return [open [linsert $arguments 0 | $Helper] r]
}
proc ::QuickUpdate::Start {action} {
    variable Channel; variable Phase; variable Release
    variable Timer; variable Bytes; variable Message; variable Operation; variable StartedAt
    if {$Channel ne ""} {return}
    set version $::QuickToolsHelp::ToolsVersion
    set timeout 45000
    if {$action eq "check" || $action eq "daily"} {
        if {$action eq "check"} {
            CancelStartup
            if {[CaptureHost]} {ClaimDay}
        }
        set args [list --quick-check $version]
        set Release {}
        set Phase checking
        set Message "\u6B63\u5728\u68C0\u67E5\u516C\u5F00\u7248\u672C\uFF0C\u8BF7\u7A0D\u5019\u2026"
    } elseif {$action eq "download" && $Phase eq "available" && [llength $Release] == 4} {
        set args [linsert $Release 0 --quick-download $version]
        set Phase downloading
        set Message "\u6B63\u5728\u4E0B\u8F7D\u5E76\u6821\u9A8C v[lindex $Release 0]\uFF0C\u4E0D\u4F1A\u81EA\u52A8\u5B89\u88C5\u2026"
    } elseif {$action eq "upgrade" && ($Phase eq "available" || $Phase eq "saved") && [llength $Release] == 4} {
        set args [linsert $Release 0 --quick-upgrade $version]
        lappend args [pid]
        set Phase preparing
        set Message "\u6B63\u5728\u9A8C\u8BC1\u7B7E\u540D\u3001\u4E0B\u8F7D v[lindex $Release 0] \u5E76\u6253\u5F00\u72EC\u7ACB\u5347\u7EA7\u7A97\u53E3\uFF08\u7A0D\u540E\u9700\u624B\u52A8\u5173\u95ED Cadence / Capture\uFF09\u2026"
        set timeout 65000
    } else {return}
    set StartedAt [clock seconds]
    Dismiss
    set Operation $action
    set Bytes ""
    if {[catch {
        set Channel [Connect $args]
        fconfigure $Channel -blocking 0 -translation binary -encoding binary
        set Timer [after $timeout [list ::QuickUpdate::Finish $Channel TIMEOUT]]
        fileevent $Channel readable [list ::QuickUpdate::Read $Channel]
    }]} {
        if {$Channel ne ""} {Finish $Channel HELPER} else {Failure HELPER}
        return
    }
    Render
}
proc ::QuickUpdate::Panel {p pad gap} {
    set font $::QuickKeys::Font
    set bg #edf5ff
    set u $p.update
    frame $u -bg $bg -padx $pad -pady $pad
    label $p.version -font {{Segoe UI} 14 bold} -text "v$::QuickToolsHelp::ToolsVersion" \
        -fg #144c83 -bg $bg -anchor w
    label $u.date -font $::QuickKeys::Small -text "$::QuickToolsHelp::ReleaseVersion" -fg #446689 -bg $bg
    foreach {id label cmd} {
        notes "\u66F4\u65B0\u8BF4\u660E" ::QuickUpdate::Changes
        check "\u68C0\u67E5\u66F4\u65B0" {::QuickUpdate::Start check}
        download "\u4EC5\u4E0B\u8F7D" {::QuickUpdate::Start download}
        folder "\u6253\u5F00\u76EE\u5F55" ::QuickUpdate::Reveal
        upgrade "\u7ACB\u5373\u5347\u7EA7" {::QuickUpdate::Start upgrade}
    } {
        button $u.$id -text $label -command $cmd -cursor hand2 -font $font -padx $pad \
            -relief flat -bd 0 -pady [expr {2*$gap}] -bg #155ca2 -fg white \
            -activebackground #104e8d -activeforeground white -disabledforeground #c6def6
    }
    foreach id {notes download folder} {$u.$id configure -bg white -fg #155ca2}
    checkbutton $u.daily -text "\u542F\u52A8\u65F6\u81EA\u52A8\u68C0\u67E5\u66F4\u65B0\uFF08\u6BCF\u5929\u4E00\u6B21\uFF09" -variable ::QuickUpdate::Enabled \
        -command ::QuickUpdate::Toggle -font $::QuickKeys::Small -bg $bg -activebackground $bg \
        -fg #254661 -selectcolor white -cursor hand2 -bd 0 -anchor w
    label $u.status -bg $bg -font $font -anchor w -justify left -width 1
    canvas $u.progress -height 6 -bg #d7e4f2 -highlightthickness 0 -bd 0
    bind $u.progress <Destroy> ::QuickUpdate::StopProgress
    bind $u <Configure> [list ::QuickUpdate::Resize $u %w $pad]
    grid $p.version -in $u -row 0 -column 0 -sticky w
    grid $u.date -row 0 -column 1 -sticky w -padx $pad
    grid $u.notes -row 0 -column 2 -sticky e -padx $pad
    grid $u.check -row 0 -column 3 -sticky e
    grid $u.status -row 1 -column 0 -columnspan 4 -sticky we -pady $pad
    grid $u.progress -row 2 -column 0 -columnspan 4 -sticky we -pady [list 0 $pad]
    grid remove $u.progress
    grid $u.daily -row 3 -column 0 -columnspan 2 -sticky w
    foreach id {download folder} {grid $u.$id -row 3 -column 2 -sticky e -padx $pad}
    grid $u.upgrade -row 3 -column 3 -sticky e
    grid columnconfigure $u 2 -weight 1
    grid rowconfigure $u 3 -minsize [expr {[font metrics $font -linespace]+6*$gap}]
    pack $u -fill x -padx $pad
    Render
}
