# Tcl 8.4 compatible; optional companion for OrCADWheelZoom.exe.
# Native view identity is checked here, never inferred from page/title text.
namespace eval ::OrCADWheel {
    variable Directory [file dirname [info script]]
    if {![info exists Enabled]} { variable Enabled 0 }
    if {![info exists Timer]} { variable Timer "" }
    if {![info exists CheckTimer]} {variable CheckTimer ""}
    if {![info exists Running]} {variable Running 0}
    foreach {name initial} {WriteFailures 0 HealthFailures 0 Recovering 0 Recoveries 0 RecoveryWindow 0 NextRecovery 0 StopChannel {} StartNotify 0} {
        if {![info exists $name]} {variable $name $initial}
    }
    unset name initial
    if {![info exists StateFile]} {variable StateFile ""}
    variable LogFile [::OrCADQuickTools::TempPath OrCADWheelZoom.log]
    variable ControllerLogFile [::OrCADQuickTools::TempPath OrCADWheelZoom-controller.log]
    variable Preference [::OrCADQuickTools::PreferencePath wheel-zoom.enabled]
}

proc ::OrCADWheel::Log {message {safe ""}} {
    variable ControllerLogFile
    catch {::QuickLog::Write $ControllerLogFile $message $safe}
}

# Enabled is the user's intent. Transient runtime faults must not silently turn
# it off. Recovery is single-instance and limited to three attempts per minute.
proc ::OrCADWheel::Recover {reason} {
    variable Enabled; variable Running; variable Recovering
    variable Recoveries; variable RecoveryWindow; variable NextRecovery
    variable CheckTimer; variable HealthFailures; variable StopChannel
    if {!$Enabled || $CheckTimer ne "" || $StopChannel ne ""} {return}
    set now [clock seconds]
    if {$now < $NextRecovery} {return}
    if {$now - $RecoveryWindow >= 60} {set RecoveryWindow $now; set Recoveries 0}
    if {$Recoveries >= 3} {
        set NextRecovery [expr {$RecoveryWindow + 60}]
        Log "\u5DF2\u8FBE\u5230\u6BCF\u5206\u949F\u91CD\u8BD5\u4E0A\u9650\uFF0C\u4E0B\u6B21\u6062\u590D\u65F6\u95F4\u6233\u4E3A $NextRecovery\u3002\u539F\u56E0\uFF1A$reason" {WARN wheel recovery limit reached}
        return
    }
    incr Recoveries
    set NextRecovery [expr {$now + 10}]
    set Running 0; set Recovering 1; set HealthFailures 0
    Log "\u7B2C $Recoveries \u6B21\u5C1D\u8BD5\u6062\u590D\u9F20\u6807\u5BFC\u822A\u3002\u539F\u56E0\uFF1A$reason" {WARN wheel recovery requested}
    if {[catch {RequestStop} err]} {
        set Recovering 0
        Log "\u65E0\u6CD5\u8BF7\u6C42\u505C\u6B62\u8F85\u52A9\u7A0B\u5E8F\uFF0C\u5C06\u7EE7\u7EED\u91CD\u8BD5\u3002$err" {ERROR wheel stop request failed}
    }
}

# The worker waits for the native mutex. Capture reads its result only after
# pipe EOF, so a stuck helper never blocks the Capture event loop.
proc ::OrCADWheel::RequestStop {} {
    variable Directory; variable StopChannel; variable StateFile
    if {$StopChannel ne ""} {return}
    if {$StateFile ne ""} {catch {WriteText $StateFile 0}}
    set helper [file join $Directory OrCADWheelZoom.exe]
    set channel [open [linsert [list $helper --stop [pid]] 0 |] r]
    fconfigure $channel -blocking 0
    fileevent $channel readable [list ::OrCADWheel::ReadStopResult $channel]
    set StopChannel $channel
}

proc ::OrCADWheel::ReadStopResult {channel} {
    catch {read $channel}
    if {![eof $channel]} {return}
    fileevent $channel readable {}
    # This worker emits no stdout and only closes the pipe on process exit.
    # Blocking close at EOF gives Tcl the actual child exit status.
    fconfigure $channel -blocking 1
    set failed [catch {close $channel} message]
    StopFinished $failed $message
}

proc ::OrCADWheel::StopFinished {failed message} {
    variable StopChannel; variable StateFile; variable Enabled
    variable Recovering; variable StartNotify
    set StopChannel ""
    if {$failed} {
        set Recovering 0
        Log "\u672A\u80FD\u786E\u8BA4\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u9000\u51FA\u3002$message" {ERROR wheel stop not confirmed}
        catch {puts "\u672A\u80FD\u786E\u8BA4\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u9000\u51FA\u3002$message"}
        if {!$Enabled || $StartNotify} {
            catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u9F20\u6807\u5BFC\u822A" \
                -message "\u672A\u80FD\u786E\u8BA4\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u9000\u51FA\u3002\n$message"}
        }
        return
    }
    if {$StateFile ne ""} {
        catch {file delete -- $StateFile "$StateFile.status"}
        set StateFile ""
    }
    if {$Enabled} {
        if {[catch {StartHelper $StartNotify} message]} {
            if {$Recovering} {
                set Recovering 0
                Log "\u65E0\u6CD5\u91CD\u65B0\u542F\u52A8\u9F20\u6807\u5BFC\u822A\u8F85\u52A9\u7A0B\u5E8F\u3002$message" {ERROR wheel restart failed}
            } else {Fail $message $StartNotify}
        }
    } else {
        catch {puts "\u9F20\u6807\u5BFC\u822A\u5DF2\u5173\u95ED\u3002"}
    }
}

proc ::OrCADWheel::ReadText {path} {
    set f [open $path r]
    if {[catch {fconfigure $f -encoding utf-8; set result [read $f]; close $f} err]} {catch {close $f}; error $err}
    return [string trim $result]
}

proc ::OrCADWheel::WriteText {path text} {
    set f [open $path w]
    if {[catch {fconfigure $f -encoding utf-8; puts $f $text; close $f} err]} {catch {close $f}; error $err}
}

proc ::OrCADWheel::Remember {value} {
    variable Preference
    if {$Preference eq ""} {error "\u6CA1\u6709\u53EF\u5199\u76EE\u5F55\uFF0C\u65E0\u6CD5\u4FDD\u5B58\u9F20\u6807\u5BFC\u822A\u8BBE\u7F6E\u3002"}
    file mkdir [file dirname $Preference]
    ::OrCADWheel::WriteText $Preference $value
}

proc ::OrCADWheel::Fail {message notify} {
    variable LogFile; variable ControllerLogFile
    Log "\u9F20\u6807\u5BFC\u822A\u542F\u52A8\u5931\u8D25\u3002$message" {ERROR wheel startup failed}
    catch {::OrCADWheel::Disable}
    puts "\u9F20\u6807\u5BFC\u822A\u672A\u542F\u52A8\u3002$message\n\u65E5\u5FD7\uFF1A$ControllerLogFile"
    if {$notify} {
        catch {::QuickDialogs::Native tk_messageBox -icon error -type ok -title "\u9F20\u6807\u5BFC\u822A" \
            -message "\u9F20\u6807\u5BFC\u822A\u542F\u52A8\u5931\u8D25\u3002\n$message\n\n\u8BCA\u65AD\u65E5\u5FD7\uFF1A\n$ControllerLogFile\n$LogFile"}
    }
}

proc ::OrCADWheel::CheckStarted {attempt notify} {
    variable Enabled
    variable Running
    variable CheckTimer
    variable StateFile
    variable Recovering
    variable HealthFailures
    set CheckTimer ""
    if {!$Enabled} {return}
    set status ""
    catch {
        if {[clock seconds] - [file mtime "$StateFile.status"] <= 5} {
            set status [ReadText "$StateFile.status"]
        }
    }
    if {[string match "running*" $status]} {
        if {$Recovering} {Log "\u9F20\u6807\u5BFC\u822A\u5DF2\u6062\u590D\u8FD0\u884C\u3002"}
        set Recovering 0; set HealthFailures 0
        set Running 1
        puts "\u9F20\u6807\u5BFC\u822A\u5DF2\u5F00\u542F\u3002\u6EDA\u8F6E\u7F29\u653E\uFF0C\u6309\u4F4F\u53F3\u952E\u62D6\u52A8\u753B\u5E03\u3002"
        if {$notify} {
            if {[catch {Remember 1} message]} {Log "\u65E0\u6CD5\u4FDD\u5B58\u9F20\u6807\u5BFC\u822A\u8BBE\u7F6E\u3002$message" {WARN wheel preference write failed}}
        }
        set ::OrCADWheel::StartNotify 0
        return
    }
    if {[string match "error:*" $status] || $status == "stopped" || $attempt >= 25} {
        if {$status == "" || $status == "starting"} {set status "\u8F85\u52A9\u7A0B\u5E8F\u542F\u52A8\u8D85\u65F6\u3002"}
        if {$status == "stopped"} {set status "\u8F85\u52A9\u7A0B\u5E8F\u5DF2\u505C\u6B62\uFF08stopped\uFF09\u3002"}
        if {$Recovering} {
            set Recovering 0; set Running 0
            Log "\u6062\u590D\u9F20\u6807\u5BFC\u822A\u5931\u8D25\uFF0C\u7A0D\u540E\u91CD\u8BD5\u3002$status" {ERROR wheel recovery failed}
            return
        }
        ::OrCADWheel::Fail $status $notify
        return
    }
    set CheckTimer [after 200 [list ::OrCADWheel::CheckStarted [expr {$attempt+1}] $notify]]
}

proc ::OrCADWheel::Heartbeat {} {
    variable Enabled
    variable Timer
    variable StateFile
    variable Running
    variable WriteFailures
    variable HealthFailures
    variable CheckTimer
    variable StopChannel
    set Timer ""
    if {!$Enabled} {return}
    if {$StopChannel ne "" || $StateFile eq ""} {
        if {$StopChannel eq ""} {Recover "\u8F85\u52A9\u7A0B\u5E8F\u672A\u8FD0\u884C\u3002"}
        set Timer [after 400 ::OrCADWheel::Heartbeat]
        return
    }
    set active 0
    catch {set active [expr {[IsSchematicViewActive] == 1}]}
    if {[catch {
        # Fresh controller state enables hover routing. Native window class and
        # active MDI page determine scope even when an edit field owns focus.
        ::OrCADWheel::WriteText $StateFile "hover $active"
    } err]} {
        incr WriteFailures
        if {$WriteFailures == 1 || $WriteFailures % 25 == 0} {
            Log "\u5199\u5165\u9F20\u6807\u5BFC\u822A\u72B6\u6001\u5931\u8D25 $WriteFailures \u6B21\uFF0C\u5C06\u7EE7\u7EED\u91CD\u8BD5\u3002$err" {WARN wheel state write failed}
        }
        set Timer [after 400 ::OrCADWheel::Heartbeat]
        return
    }
    if {$WriteFailures > 0} {Log "\u8FDE\u7EED\u5931\u8D25 $WriteFailures \u6B21\u540E\uFF0C\u72B6\u6001\u5199\u5165\u5DF2\u6062\u590D\u3002"; set WriteFailures 0}
    if {$Running && [catch {
        if {[clock seconds] - [file mtime "$StateFile.status"] > 5} {error "\u8F85\u52A9\u7A0B\u5E8F\u5FC3\u8DF3\u8D85\u65F6\u3002"}
        set status ""
        set status [::OrCADWheel::ReadText "$StateFile.status"]
        # An empty read may overlap the helper's small status write.
        if {$status == "stopped" || [string match "error:*" $status]} {error "\u8F85\u52A9\u7A0B\u5E8F\u672A\u8FD0\u884C\u3002\u72B6\u6001\uFF1A$status"}
    } err]} {
        incr HealthFailures
        if {$HealthFailures == 1} {Log "\u8F85\u52A9\u7A0B\u5E8F\u72B6\u6001\u5F02\u5E38\uFF0C\u6B63\u5728\u590D\u67E5\u3002$err" {WARN wheel health check failed}}
        if {$HealthFailures >= 3} {::OrCADWheel::Recover $err}
    } else {
        set HealthFailures 0
    }
    if {!$Running && $CheckTimer eq ""} {::OrCADWheel::Recover "\u8F85\u52A9\u7A0B\u5E8F\u672A\u8FD0\u884C\u3002"}
    set Timer [after 400 ::OrCADWheel::Heartbeat]
}

proc ::OrCADWheel::Enable {{notify 0}} {
    variable Directory; variable Enabled; variable Running; variable Timer
    variable StateFile; variable StopChannel; variable StartNotify
    variable Recovering; variable Recoveries; variable NextRecovery
    variable WriteFailures; variable HealthFailures
    if {$Enabled} {return}
    set Recovering 0; set Recoveries 0; set NextRecovery 0
    set WriteFailures 0; set HealthFailures 0
    Log "\u8BF7\u6C42\u5F00\u542F\u9F20\u6807\u5BFC\u822A\u3002notify=$notify"
    set helper [file join $Directory OrCADWheelZoom.exe]
    if {![file exists $helper]} {error "\u627E\u4E0D\u5230 OrCADWheelZoom.exe\u3002\u8BF7\u5C06\u5B83\u548C OrCADQuickTools.tcl \u653E\u5728\u540C\u4E00\u76EE\u5F55\u3002"}
    set Enabled 1
    set Running 0
    set StartNotify $notify
    if {[catch {
        if {$StopChannel eq ""} {
            if {$StateFile eq ""} {StartHelper $notify} else {RequestStop}
        }
    } err]} {
        catch {::OrCADWheel::Disable}
        error $err
    }
    if {$Timer eq ""} {set Timer [after 400 ::OrCADWheel::Heartbeat]}
}

proc ::OrCADWheel::StartHelper {notify} {
    variable Directory; variable StateFile; variable CheckTimer
    set path [::OrCADQuickTools::TempPath OrCADWheelZoom-[pid]-[clock clicks].state]
    if {$path eq ""} {error "\u627E\u4E0D\u5230\u53EF\u4F9B\u9F20\u6807\u5BFC\u822A\u5199\u5165\u7684\u4E34\u65F6\u76EE\u5F55\u3002"}
    set StateFile $path
    set active 0
    catch {set active [expr {[IsSchematicViewActive] == 1}]}
    WriteText $StateFile "hover $active"
    WriteText "$StateFile.status" starting
    if {![llength [info commands ::QuickFindKey::Start]] || ![::QuickFindKey::Start $StateFile]} {
        exec [file join $Directory OrCADWheelZoom.exe] --run [pid] $StateFile &
    }
    set CheckTimer [after 200 [list ::OrCADWheel::CheckStarted 0 $notify]]
}

proc ::OrCADWheel::Disable {} {
    variable Enabled
    variable Timer
    variable StateFile
    variable Running
    variable CheckTimer
    variable Recovering
    Log "\u8BF7\u6C42\u5173\u95ED\u9F20\u6807\u5BFC\u822A\u3002enabled=$Enabled running=$Running"
    set Enabled 0
    set Running 0
    set Recovering 0
    if {$Timer != ""} {after cancel $Timer; set Timer ""}
    if {$CheckTimer != ""} {after cancel $CheckTimer; set CheckTimer ""}
    if {$StateFile ne ""} {RequestStop}
    if {[llength [info commands ::QuickFindKey::Start]]} {::QuickFindKey::Start}
    if {[llength [info commands ::QuickPalette::Visible]] && [::QuickPalette::Visible] &&
        (![llength [info commands ::QuickFindKey::ToolbarActive]] || ![::QuickFindKey::ToolbarActive])} {
        ::QuickPalette::StartWatch
    }
}

proc ::OrCADWheel::Toggle {} {
    variable Enabled
    Log "\u901A\u8FC7\u83DC\u5355\u5207\u6362\u9F20\u6807\u5BFC\u822A\u3002enabled=$Enabled"
    if {[catch {
        if {$Enabled} {
            set failed [catch {::OrCADWheel::Remember 0} preferenceError]
            ::OrCADWheel::Disable
            if {$failed} {error $preferenceError}
        } else {::OrCADWheel::Enable 1}
    } err]} {
        Log $err {ERROR wheel toggle failed}
        ::QuickDialogs::Native tk_messageBox -icon error -type ok -title "\u9F20\u6807\u5BFC\u822A" -message "\u5207\u6362\u9F20\u6807\u5BFC\u822A\u65F6\u53D1\u751F\u9519\u8BEF\u3002\n$err"
        return
    }
    # Successful enable/disable is quiet; usage is available in Alt+F1.
}

proc ::OrCADWheel::AutoStart {} {
    variable Preference
    if {[file exists $Preference]} {
        if {[catch {set value [::OrCADWheel::ReadText $Preference]}] || $value == "0"} {
            if {[llength [info commands ::QuickFindKey::Start]]} {::QuickFindKey::Start}
            return
        }
    }
    if {[catch {::OrCADWheel::Enable} err]} {::OrCADWheel::Fail $err 0}
}

# Called by the merged entry only after every module has been defined.
# Only in Capture. No Windows startup task, no design modifications.
proc ::OrCADWheel::Initialize {} {
    if {[llength [info commands IsSchematicViewActive]] && ![info exists ::OrCADWheel::Initialized]} {
        set ::OrCADWheel::Initialized 1
        after idle ::OrCADWheel::AutoStart
    }
}
