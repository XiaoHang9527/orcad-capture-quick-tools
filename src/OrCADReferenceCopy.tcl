# Session-only selection tools for Capture 16.6 / 17.4, Tcl 8.4.
# The PartPreview command listener dispatches to us. No polling or design writes.
namespace eval ::ReferenceCopy {
    foreach {name value} {Mode off Press {} Pending {} Box 0 Busy 0 Owner {} Collected {}
                          LastEvent {} Expire {}} {
        if {![info exists $name]} {variable $name $value}
    }
    unset name value
}

proc ::ReferenceCopy::CancelPending {} {
    variable Pending; variable Press; variable Box
    if {$Pending ne ""} {after cancel $Pending; set Pending ""}
    set Press {}; set Box 0
    ForgetEvent
}

proc ::ReferenceCopy::ForgetEvent {} {
    variable LastEvent; variable Expire
    if {$Expire ne ""} {after cancel $Expire; set Expire ""}
    set LastEvent {}
}

proc ::ReferenceCopy::ToggleReplace {args} {Toggle replace}
proc ::ReferenceCopy::ToggleAdd {args} {Toggle add}

proc ::ReferenceCopy::Toggle {requested} {
    if {[llength [info commands ::QuickPick::Interrupt]]} {::QuickPick::Interrupt}
    variable Mode; variable Owner; variable Collected
    CancelPending
    if {$Mode eq $requested} {
        set Mode off; set Owner {}; set Collected {}
        ::OrCADQuickTools::Log "\u5DF2\u5173\u95ED\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF0C\u526A\u8D34\u677F\u5185\u5BB9\u4FDD\u7559\u3002"
        return
    }
    if {![info exists ::PartPreview::Registered] || !$::PartPreview::Registered} {
        ::OrCADQuickTools::Log "\u65E0\u6CD5\u5F00\u542F\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF0CCapture \u9F20\u6807\u4E8B\u4EF6\u672A\u6CE8\u518C\u3002"
        return
    }
    if {![llength [info commands ::clipboard]]} {
        if {[catch {package require Tk} reason]} {
            ::OrCADQuickTools::Log "\u65E0\u6CD5\u5F00\u542F\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF0C\u65E0\u6CD5\u52A0\u8F7D Tk \u526A\u8D34\u677F\u3002\n$reason"
            return
        }
        catch {wm withdraw .}
    }
    set Mode $requested; set Owner {}; set Collected {}
    if {$Mode eq "add"} {
        ::OrCADQuickTools::Log "\u4F4D\u53F7\u63D0\u53D6\u5DF2\u5F00\u542F\uFF08\u7D2F\u52A0\uFF09\u3002\u540C\u4E00\u8BBE\u8BA1\u5185\u53EF\u8DE8\u9875\u6846\u9009\uFF0C\u6BCF\u6B21\u590D\u5236\u5168\u90E8\u7ED3\u679C\u3002\u518D\u6309\u540C\u4E00\u5FEB\u6377\u952E\u5173\u95ED\u5E76\u6E05\u7A7A\u7D2F\u8BA1\u5217\u8868\u3002"
    } else {
        ::OrCADQuickTools::Log "\u4F4D\u53F7\u63D0\u53D6\u5DF2\u5F00\u542F\uFF08\u8986\u76D6\uFF09\u3002\u6BCF\u6B21\u6846\u9009\u540E\u590D\u5236\u672C\u6B21\u4F4D\u53F7\uFF0C\u518D\u6309\u540C\u4E00\u5FEB\u6377\u952E\u5173\u95ED\u3002"
    }
}

proc ::ReferenceCopy::Pointer {} {
    if {[catch {winfo pointerxy .} point] || [llength $point] != 2} {return {}}
    foreach {x y} $point break
    if {![string is integer -strict $x] || ![string is integer -strict $y] ||
        ($x == -1 && $y == -1)} {return {}}
    return $point
}

# Only keep a page token for comparison, never dereference an old handle.
# Coalesce SelectBlock and OnLButtonUp when Capture reports both for one drag.
proc ::ReferenceCopy::OnCommand {command} {
    variable Press; variable Pending; variable Box; variable LastEvent
    if {[catch {IsSchematicViewActive} active] || !$active ||
        [catch {GetActivePage} page] || [::QuickToolsDbo::Null $page]} {
        CancelPending
        return 0
    }
    if {$command eq "OnLButtonDown"} {
        CancelPending
        set Press [list $page [Pointer]]
        return 0
    }
    if {[llength $Press] && [lindex $Press 0] ne $page} {
        CancelPending
        return 0
    }
    if {$command eq "SelectBlock"} {
        set Box 1
    } elseif {[llength $Press] && !$Box} {
        set start [lindex $Press 1]; set end [Pointer]
        if {[llength $start] && [llength $end]} {
            foreach {x y} $start break
            foreach {u v} $end break
            if {abs($u-$x) < 4 && abs($v-$y) < 4} {
                CancelPending
                return 0
            }
            set Box 1
        }
    }
    # Keep the original page until idle, even if a second event arrives.
    set Press [list $page {}]
    if {$Pending ne ""} {after cancel $Pending}
    set Pending [after idle [list ::ReferenceCopy::Flush $page $Box $command]]
    return [expr {$Box || [lindex $LastEvent 0] eq "SelectBlock"}]
}

proc ::ReferenceCopy::Flush {expectedPage box command} {
    variable Mode; variable Pending; variable Press; variable Box; variable Busy
    set Pending ""; set Press {}; set Box 0
    if {$Mode eq "off" || $Busy} {return}
    set Busy 1
    set failed [catch {Collect $expectedPage $box $command} reason]
    set Busy 0
    if {$failed} {::OrCADQuickTools::Log "\u63D0\u53D6\u4F4D\u53F7\u5931\u8D25\u3002\n$reason"}
}

proc ::ReferenceCopy::Collect {expectedPage box command} {
    variable Mode; variable Owner; variable Collected
    variable LastEvent; variable Expire
    if {![IsSchematicViewActive]} {return}
    set page [GetActivePage]
    if {[::QuickToolsDbo::Null $page] || $page ne $expectedPage} {return}
    set selection [GetSelectedObjects]
    # Some builds dispatch the other half of the same gesture after idle.
    # Compare tokens only; never invoke any handle from an earlier event.
    if {[llength $LastEvent] && [lindex $LastEvent 0] ne $command &&
        [lindex $LastEvent 1] eq $page && [lindex $LastEvent 2] eq $selection} {
        ForgetEvent
        return
    }
    # Some Capture builds report release only. Never treat a lone click as a
    # box without a drag or SelectBlock, but still handle a multi-selection.
    if {!$box && [llength $selection] < 2} {return}
    set modeAtStart $Mode
    if {$Mode eq "add"} {
        # Identity comes from the drawing, not a stale project-tree selection.
        set design [$page GetContainingLib]
        if {[::QuickToolsDbo::Null $design]} {
            error "\u65E0\u6CD5\u786E\u8BA4\u5F53\u524D\u8BBE\u8BA1\uFF0C\u672C\u6B21\u672A\u7D2F\u52A0\uFF0C\u526A\u8D34\u677F\u672A\u53D8\u3002"
        }
    }
    array set seen {}
    array set refs {}
    set unnumbered 0; set invalid 0
    foreach object $selection {
        if {[info exists seen($object)] || ![::OrCADQuickTools::IsPlacedPart $object]} {continue}
        set seen($object) 1
        set ref [string trim [::PageReferenceFix::GetReference $object]]
        if {$ref eq "" || [regexp {[,\x00-\x1f\x7f]} $ref]} {incr invalid; continue}
        if {[string first ? $ref] >= 0} {incr unnumbered; continue}
        set key [string toupper $ref]
        if {![info exists refs($key)]} {set refs($key) $ref}
    }
    if {!$box && [array size seen] < 2} {return}
    if {$Mode ne $modeAtStart || ![IsSchematicViewActive] || [GetActivePage] ne $page ||
        [GetSelectedObjects] ne $selection} {return}
    set note ""
    if {$unnumbered} {append note " \u5DF2\u8DF3\u8FC7 $unnumbered \u4E2A\u672A\u7F16\u53F7\u5668\u4EF6\u3002"}
    if {$invalid} {append note " \u6709 $invalid \u4E2A\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u6216\u683C\u5F0F\u65E0\u6548\u3002"}
    if {![array size refs]} {
        if {$box || $note ne ""} {::OrCADQuickTools::Log "\u6CA1\u6709\u53EF\u590D\u5236\u7684\u4F4D\u53F7\uFF0C\u526A\u8D34\u677F\u672A\u53D8\u3002$note"}
        return
    }
    set count [array size refs]
    if {$Mode eq "add"} {
        if {[$page GetContainingLib] ne $design} {return}
        if {$Owner ne $design} {
            if {$Owner ne ""} {append note " \u5DF2\u5207\u6362\u8BBE\u8BA1\uFF0C\u91CD\u65B0\u7D2F\u52A0\u3002"}
            set Owner $design; set Collected {}
        }
        # Persist only plain text. Whole designators are keys, including suffixes.
        set previous [expr {[llength $Collected] / 2}]
        array set refs $Collected
        set Collected [array get refs]
        set total [array size refs]
        set summary "\u4F4D\u53F7\u63D0\u53D6\uFF08\u7D2F\u52A0\uFF09 \u672C\u6B21 $count \u4E2A\uFF0C\u65B0\u589E [expr {$total - $previous}] \u4E2A\uFF0C\u7D2F\u8BA1 $total \u4E2A\u4F4D\u53F7\u3002$note"
    } else {
        set summary "\u4F4D\u53F7\u63D0\u53D6\uFF08\u8986\u76D6\uFF09 \u672C\u6B21 $count \u4E2A\u4F4D\u53F7\u3002$note"
    }
    set values {}
    foreach key [lsort -dictionary [array names refs]] {lappend values $refs($key)}
    set text [join $values ,]
    ForgetEvent
    set LastEvent [list $command $page $selection]
    set Expire [after 150 ::ReferenceCopy::ForgetEvent]
    if {[catch {CopyText $text} reason]} {
        ::OrCADQuickTools::Log "$summary\n$text\n\u590D\u5236\u5230\u526A\u8D34\u677F\u5931\u8D25\uFF0C\u8BF7\u4ECE\u65E5\u5FD7\u590D\u5236\u3002$reason"
    } else {
        ::OrCADQuickTools::Log "$summary\n$text\n\u5DF2\u590D\u5236\u5230\u526A\u8D34\u677F\u3002"
    }
}

proc ::ReferenceCopy::CopyText {text} {
    ::clipboard clear
    ::clipboard append -- $text
    if {[::clipboard get] ne $text} {error "\u526A\u8D34\u677F\u56DE\u8BFB\u5185\u5BB9\u4E0E\u4F4D\u53F7\u5217\u8868\u4E0D\u4E00\u81F4\u3002"}
}
