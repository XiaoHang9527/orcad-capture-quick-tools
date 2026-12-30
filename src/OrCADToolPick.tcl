# Tool-first gestures are scoped to one drawing. Only the normal action
# callbacks may edit the database. Saved tokens are compared, never dereferenced.
namespace eval ::QuickPick {
    variable Preference [::QuickPreferences::Path toolbar.double]
    variable Helper [file normalize [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]]
    foreach {name value} {
        Tool {} Repeat 0 DoubleEnabled 1 Interval 500 Serial 0 Owner {} Previous {}
        Deadline {} Awaiting 0 Direct {} Held 0 Down {} Tail {} TailTimer {} Pending {} Watch {} Pipe {} Busy 0 Initialized 0
    } {
        if {![info exists $name]} {variable $name $value}
    }
    unset name value
}
proc ::QuickPick::Supports {id} {
    return [expr {[lsearch -exact {ncadd ncremove offpage fix pins navigate similar} $id] >= 0}]
}
proc ::QuickPick::Active {} {variable Tool; return $Tool}
proc ::QuickPick::Continuous {} {variable Repeat; return $Repeat}
proc ::QuickPick::Initialize {} {
    variable Preference; variable DoubleEnabled; variable Initialized
    if {$Initialized} {Cancel; return}
    set Initialized 1
    if {[file isfile $Preference] && ![catch {::QuickPreferences::Read $Preference} value] &&
        [regexp {^[01]$} [string trim $value]]} {set DoubleEnabled [string trim $value]}
}
proc ::QuickPick::ToggleDouble {} {
    variable DoubleEnabled; variable Preference
    set requested [expr {!$DoubleEnabled}]
    if {[catch {::QuickPreferences::Write $Preference $requested} why]} {
        ::OrCADQuickTools::Log "\u8FDE\u7EED\u64CD\u4F5C\u8BBE\u7F6E\u672A\u4FDD\u5B58\u3002$why"
        return
    }
    Cancel
    set DoubleEnabled $requested
}
proc ::QuickPick::Guide {id} {
    switch -- $id {
        similar {return "\u8BF7\u5355\u51FB\u4E00\u4E2A\u5668\u4EF6\u4F5C\u4E3A\u5339\u914D\u6837\u672C\u3002"}
        navigate {return "\u8BF7\u5355\u51FB\u5BFC\u7EBF\u3001\u8DE8\u9875\u7B26\u672C\u4F53\u6216\u53EF\u8BC6\u522B\u7684\u5355\u7EBF\u5F15\u811A\u3002"}
        offpage {return "\u8BF7\u70B9\u9009\u6216\u6846\u9009\u8DE8\u9875\u7B26\u53F7\u672C\u4F53\uFF0C\u907F\u5F00\u6587\u5B57\u3002"}
        default {return "\u8BF7\u70B9\u9009\u6216\u6846\u9009\u5668\u4EF6\u3002"}
    }
}
proc ::QuickPick::Hint {id} {
    variable Tool; variable DoubleEnabled; variable Repeat
    if {$Tool eq $id} {
        if {$::QuickPick::Direct ne ""} {return "\u5373\u5C06\u5904\u7406\u6240\u9009\u76EE\u6807\u3002\u6309 Esc \u53D6\u6D88\uFF0C\u53CC\u51FB\u8F6C\u5165\u8FDE\u7EED\u6A21\u5F0F\u3002"}
        set mode [expr {$Repeat ? "\u8FDE\u7EED" : "\u5355\u6B21"}]
        return "$mode \u00B7 [Guide $id]\n\u518D\u70B9\u56FE\u6807\u6216\u6309 Esc \u9000\u51FA\u3002"
    }
    if {$Tool eq "" && [Eligible $id]} {
        set tip "\u5DF2\u6709\u7B26\u5408\u6761\u4EF6\u7684\u9009\u533A\uFF0C\u5355\u51FB\u5C06\u5904\u7406\u6240\u9009\u76EE\u6807\u3002"
    } else {
        set tip "\u5355\u51FB\u540E\u9009\u62E9\u76EE\u6807\u3002[Guide $id]"
    }
    if {$DoubleEnabled} {append tip "\n\u53CC\u51FB\u56FE\u6807\u53EF\u8FDE\u7EED\u64CD\u4F5C\u3002"}
    return $tip
}
proc ::QuickPick::Notify {} {
    variable Tool; variable Repeat
    catch {::QuickPalette::RefreshModes}
    if {$Tool eq ""} {return}
    foreach item [::OrCADQuickTools::Catalog] {
        if {[lindex $item 0] eq $Tool} {
            set mode [expr {$Repeat ? "\u8FDE\u7EED" : "\u5355\u6B21"}]
            ::OrCADQuickTools::Log "[lindex $item 2]\uFF08$mode\uFF09 [Guide $Tool] \u518D\u70B9\u56FE\u6807\u6216\u6309 Esc \u9000\u51FA\u3002"
            break
        }
    }
}

# The companion observes only Escape while this Capture process is in front.
# Closing the pipe stops it. Never take over Capture's native Escape binding.
proc ::QuickPick::EndEscape {} {
    variable Pipe
    if {$Pipe eq ""} {return}
    set p $Pipe; set Pipe ""
    catch {fileevent $p readable {}}
    catch {puts $p stop; flush $p}
    catch {close $p}
}
proc ::QuickPick::ReadEscape {p serial} {
    variable Pipe; variable Serial; variable Interval
    if {$serial != $Serial || $p ne $Pipe} {return}
    if {[catch {gets $p line} n] || ($n < 0 && [eof $p])} {
        EndEscape
        Cancel
        ::OrCADQuickTools::Log "Esc \u76D1\u542C\u4E2D\u65AD\uFF0C\u64CD\u4F5C\u5DF2\u53D6\u6D88\u3002\u8BF7\u68C0\u67E5\u914D\u5957\u7684 EXE\u3002"
    } elseif {$n >= 0} {
        if {$line eq "escape"} {
            Cancel
        } elseif {[regexp {^ready ([1-9][0-9]{0,3})$} $line _ ms]} {
            set Interval $ms
            # First invocation learns the actual Windows setting asynchronously.
            # Never commit a preselection while that reply is outstanding.
            variable Deadline
            if {$Deadline ne "" && $::QuickPick::Awaiting} {
                StopTimer Deadline
                set Deadline [after $Interval [list ::QuickPick::Expire $serial]]
            }
            set ::QuickPick::Awaiting 0
        } else {
            Cancel
            ::OrCADQuickTools::Log "\u8F85\u52A9\u7A0B\u5E8F\u54CD\u5E94\u5F02\u5E38\uFF0C\u5DF2\u53D6\u6D88\u5DE5\u5177\u64CD\u4F5C\u3002"
        }
    }
}
proc ::QuickPick::StartEscape {} {
    variable Pipe; variable Serial; variable Helper
    if {[catch {
        if {![file isfile $Helper]} {error "\u627E\u4E0D\u5230\u8F85\u52A9\u7A0B\u5E8F\u3002"}
        set Pipe [open [list | $Helper --pick-escape [pid]] r+]
        fconfigure $Pipe -blocking 0 -buffering line -translation auto -encoding ascii
        fileevent $Pipe readable [list ::QuickPick::ReadEscape $Pipe $Serial]
    } message]} {
        EndEscape
        ::OrCADQuickTools::Log "Esc \u76D1\u542C\u4E0D\u53EF\u7528\uFF0C\u8BF7\u518D\u70B9\u5DE5\u5177\u56FE\u6807\u9000\u51FA\u3002$message"
    }
}
proc ::QuickPick::StopTimer {name} {
    upvar #0 ::QuickPick::$name timer
    if {$timer ne ""} {after cancel $timer; set timer ""}
}
proc ::QuickPick::Cancel {} {
    variable Tool; variable Repeat; variable Serial; variable Owner
    variable Previous; variable Direct
    if {$Tool eq ""} {return}
    incr Serial
    foreach timer {Pending Deadline Watch} {StopTimer $timer}
    EndEscape
    set ::QuickPick::Awaiting 0
    set ::QuickPick::Held 0; set ::QuickPick::Down {}
    set Tool ""; set Repeat 0; set Owner ""; set Previous {}; set Direct {}
    catch {::QuickPalette::RefreshModes}
}
proc ::QuickPick::Interrupt {} {
    variable Busy
    if {!$Busy} {Cancel}
}
proc ::QuickPick::Page {} {
    if {[catch {IsSchematicViewActive} active] || !$active ||
        [catch {GetActivePage} page] || $page eq "" || $page eq "NULL"} {return ""}
    return $page
}
proc ::QuickPick::Validate {serial} {
    variable Serial; variable Owner; variable Tool
    if {$serial != $Serial || $Tool eq ""} {return 0}
    if {[Page] ne $Owner || !$::QuickToolbar::Enabled} {Cancel; return 0}
    return 1
}
proc ::QuickPick::WatchPage {serial} {
    variable Watch
    if {[Validate $serial]} {set Watch [after 160 [list ::QuickPick::WatchPage $serial]]}
}
proc ::QuickPick::Eligible {id} {
    set check [lindex $::QuickToolbar::Button($id) 2]
    return [expr {![catch {$check} ok] && $ok}]
}
proc ::QuickPick::Selection {} {return [lsort -unique [GetSelectedObjects]]}

# Delay the preselected path only. A second release on the same button
# changes the mode without running the first action on the old selection.
proc ::QuickPick::Expire {serial} {
    variable Deadline; variable Direct
    if {![Validate $serial]} {return}
    set Deadline ""
    if {$Direct ne ""} {
        set expected $Direct
        set Direct {}
        if {[catch {Selection} now] || $now ne $expected} {Cancel; return}
        Dispatch $serial $expected
    }
}
proc ::QuickPick::Timeout {serial} {
    if {[Validate $serial]} {Cancel}
}
# Freeze the first release while a second button is held down. Dragging
# outside the palette never commits the first command later.
proc ::QuickPick::Press {id} {
    variable Deadline; variable Serial; variable Direct; variable Awaiting
    if {$Deadline eq ""} {return}
    set ::QuickPick::Held 1
    set Awaiting 0; set Direct {}
    StopTimer Deadline
    set Deadline [after 2500 [list ::QuickPick::Timeout $Serial]]
}
proc ::QuickPick::Click {id} {
    variable Tool; variable Repeat; variable Busy; variable Owner; variable Serial
    variable Deadline; variable Direct; variable Previous; variable DoubleEnabled; variable Interval
    if {$Busy || ![Supports $id]} {return}
    set ::QuickPick::Held 0
    if {$Tool eq $id} {
        if {!$DoubleEnabled || !$::PartPreview::Registered || $Deadline eq "" || ![Validate $Serial]} {Cancel; return}
        StopTimer Deadline; StopTimer Pending
        set ::QuickPick::Awaiting 0
        set Direct {}; set Repeat 1
        if {[catch {Selection} Previous]} {Cancel; return}
        Notify
        return
    }
    set switching [expr {$Tool ne ""}]
    Cancel
    set page [Page]
    if {$page eq "" || [catch {Selection} selection]} {return}
    set immediate [expr {!$switching && [llength $selection] && [Eligible $id]}]
    if {!$immediate && !$::PartPreview::Registered} {
        ::OrCADQuickTools::Log "\u672A\u6536\u5230\u7ED8\u56FE\u533A\u4E8B\u4EF6\uFF0C\u8BF7\u5148\u9009\u4E2D\u76EE\u6807\u518D\u70B9\u5DE5\u5177\u56FE\u6807\u3002"
        return
    }
    # A pending reference copy must not consume this gesture. Its accumulated
    # list stays intact. Picking has priority until it exits.
    ClearTail
    ::ReferenceCopy::CancelPending
    if {$::PartPreview::Pending ne ""} {after cancel $::PartPreview::Pending; set ::PartPreview::Pending ""}
    incr Serial
    set Owner $page; set Tool $id; set Previous $selection; set Repeat 0
    if {$immediate} {
        if {!$DoubleEnabled} {Dispatch $Serial $selection; return}
        set Direct $selection
    }
    if {!$immediate} {Notify} else {catch {::QuickPalette::RefreshModes}}
    WatchPage $Serial
    if {$Tool eq ""} {return}
    StartEscape
    if {$DoubleEnabled} {
        if {$::QuickPick::Pipe ne ""} {
            set ::QuickPick::Awaiting 1
            set Deadline [after 2500 [list ::QuickPick::Timeout $Serial]]
        } else {
            set Deadline [after $Interval [list ::QuickPick::Expire $Serial]]
        }
    }
}

# Some releases deliver the other half of a box gesture after idle.
# Keep it out of preview and the clipboard even when a one-shot just ended.
proc ::QuickPick::ClearTail {} {
    variable Tail
    StopTimer TailTimer
    set Tail {}
}
proc ::QuickPick::ConsumeTail {command} {
    variable Tail
    if {![llength $Tail]} {return 0}
    if {$command eq "OnLButtonDown"} {ClearTail; return 0}
    if {$command ne "OnLButtonUp" && $command ne "SelectBlock"} {return 0}
    foreach {page objects} $Tail break
    if {[Page] ne $page || [catch {Selection} now] || $now ne $objects} {ClearTail; return 0}
    return 1
}

# Observe the existing Capture command-completion stream. Never write inside
# the native mouse callback. Some hosts only send the release, others send
# both SelectBlock and OnLButtonUp. Both describe one final selection.
proc ::QuickPick::OnCommand {command} {
    variable Tool; variable Busy; variable Serial; variable Pending; variable Direct
    if {$Tool eq "" || $Busy} {return}
    if {![Validate $Serial]} {return}
    switch -- $command {
        Escape - OnEscape - OnCancel - Cancel - OnCancelMode {Cancel; return}
        OnLButtonDown - OnLButtonUp - SelectBlock {
            if {$Direct ne "" || $::QuickPick::Held} {Cancel; return}
            StopTimer Deadline
            set ::QuickPick::Awaiting 0
            StopTimer Pending
            if {[catch {Selection} now]} {Cancel; return}
            if {$command eq "OnLButtonDown"} {set ::QuickPick::Down $now; return}
            set Pending [after idle [list ::QuickPick::Flush $Serial $now]]
        }
    }
}
proc ::QuickPick::Flush {serial expected} {
    variable Pending; variable Previous; variable Tool
    if {![Validate $serial]} {return}
    set Pending ""
    if {[catch {Selection} now]} {Cancel; return}
    if {$expected ne $now} {Cancel; return}
    set pressed $::QuickPick::Down
    set ::QuickPick::Down {}
    if {$now eq $Previous} {return}
    set old $Previous
    set Previous $now
    if {![llength $now]} {return}
    if {![Eligible $Tool]} {::OrCADQuickTools::Log [Guide $Tool]; return}
    # A retained or partially deselected group is not a new target. In
    # particular a Ctrl-click must not toggle earlier connectors a second time.
    # Some Capture builds select a single object on button-down. Retained
    # multi-selection, however, may be a Ctrl-click or a deselection.
    if {[llength $pressed] > 1 || $pressed ne $now} {set old [concat $old $pressed]}
    foreach o $old {set held($o) 1}
    foreach o $now {
        if {[info exists held($o)]} {
            ::OrCADQuickTools::Log "\u9009\u533A\u4E2D\u8FD8\u6709\u4E0A\u6B21\u7684\u5BF9\u8C61\uFF0C\u8BF7\u5148\u70B9\u7A7A\u767D\u5904\uFF0C\u518D\u91CD\u65B0\u9009\u62E9\u3002"
            return
        }
    }
    ClearTail
    set ::QuickPick::Tail [list [Page] $now]
    set ::QuickPick::TailTimer [after 200 ::QuickPick::ClearTail]
    Dispatch $serial $now
}
proc ::QuickPick::Dispatch {serial expected} {
    variable Tool; variable Repeat; variable Busy; variable Previous; variable Serial
    if {$Busy || ![Validate $serial]} {return}
    if {![llength $expected] || [catch {Selection} now] || $now ne $expected || ![Eligible $Tool]} {
        Cancel
        return
    }
    set callback [lindex $::QuickToolbar::Button($Tool) 3]
    if {!$Repeat} {Cancel}
    # Block nested commands (export dialog, redraw, connector replacement)
    # until the current native action has unwound.
    set Busy 1
    set failed [catch {::QuickToolsHelp::Invoke $callback} reason]
    set Busy 0
    if {$failed} {
        Cancel
        ::OrCADQuickTools::Log "\u5DE5\u5177\u680F\u64CD\u4F5C\u5931\u8D25\u3002$reason"
    } elseif {$Serial == $serial && [Validate $serial]} {
        if {[catch {Selection} Previous]} {Cancel}
    }
}
