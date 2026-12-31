# Right-hand floating palette for hosts which silently reject InsertXMLToolbar.
# No grabs, topmost flag, global bindings or shortcut registration. Follows
# the Capture frame via an out-of-process WinEvent helper channel when active.
namespace eval ::QuickPalette {
    variable Window .orcadQuickPalette
    variable Helper [file join $::OrCADWheel::Directory OrCADWheelZoom.exe]
    variable OffsetPreference [::QuickPreferences::Path toolbar.offset]
    foreach {key value} {TipTimer {} Area {} Drag {} Watch 0 Offset {} OffsetLoaded 0 Layout {} WatchPipe {} WatchSerial 0 Rebuilding 0} {
        if {![info exists $key]} {variable $key $value}
    }
    unset key value
}
proc ::QuickPalette::EnsureTk {} {
    # Capture 17.4 may defer Tk until the first dialog. Leave an existing
    # host root alone; only withdraw the root created by this request.
    if {[llength [info commands ::toplevel]]} {return}
    set version [package require Tk]
    if {![llength [info commands ::toplevel]]} {error "Tk $version \u672A\u63D0\u4F9B\u7A97\u53E3\u63A5\u53E3\u3002"}
    wm withdraw .
    ::QuickToolbar::Trace "loaded Tk $version"
}
proc ::QuickPalette::Visible {} {
    variable Window
    return [expr {[llength [info commands ::winfo]] && [winfo exists $Window] &&
        [wm state $Window] eq "normal" && [winfo ismapped $Window]}]
}
proc ::QuickPalette::Bounds {} {
    variable Helper
    if {![catch {exec $Helper --toolbar-area [pid]} rect] &&
        [regexp {^(-?[0-9]+) (-?[0-9]+) (-?[0-9]+) (-?[0-9]+)$} $rect _ l t r b] &&
        $r-$l >= 200 && $b-$t >= 260} {return [list $l $t $r $b]}
    return {}
}
proc ::QuickPalette::LayoutSpec {area {count -1}} {
    set height [expr {[lindex $area 3]-[lindex $area 1]}]
    set size [expr {$height >= 560 ? 24 : 16}]
    if {$count < 0} {set count [llength [::QuickToolbar::Items]]}
    set capacity [expr {($height-34)/($size+8)}]
    if {$capacity < 1} {set capacity 1}
    set columns [expr {($count+$capacity-1)/$capacity}]
    if {$columns < 1} {set columns 1}
    set rows [expr {($count+$columns-1)/$columns}]
    return [list $size $columns $rows $count]
}
proc ::QuickPalette::Geometry {area width height {offset {}}} {
    foreach {l t r b} $area break
    set maxX [expr {$r-$width}]
    if {$maxX < $l} {set maxX $l}
    set maxY [expr {$b-$height}]
    if {$maxY < $t} {set maxY $t}
    if {[llength $offset] == 3} {
        foreach {anchor dx dy} $offset break
        if {$anchor eq "left"} {
            set rawX [expr {$l+$dx}]
        } else {
            set rawX [expr {$r-$width-$dx}]
        }
        set rawY [expr {$t+$dy}]
    } else {
        set rawX [expr {$r-90-$width}]
        set rawY [expr {$t+($b-$t-$height)/2}]
    }
    set x [::NetNavigator::Clamp $rawX $l $maxX]
    set y [::NetNavigator::Clamp $rawY $t $maxY]
    return "+$x+$y"
}
proc ::QuickPalette::RememberOffset {x y width height area} {
    variable Offset
    if {[llength $area] != 4} {return}
    foreach {l t r b} $area break
    if {$x + $width/2.0 <= ($l + $r)/2.0} {
        set Offset [list left [expr {$x-$l}] [expr {$y-$t}]]
    } else {
        set Offset [list right [expr {$r-$width-$x}] [expr {$y-$t}]]
    }
}
proc ::QuickPalette::LoadOffset {} {
    variable Offset; variable OffsetPreference; variable OffsetLoaded
    if {$OffsetLoaded} {return}
    set OffsetLoaded 1
    if {$OffsetPreference eq "" || ![file isfile $OffsetPreference]} {return}
    if {[catch {set data [string trim [::QuickPreferences::Read $OffsetPreference]]}]} {return}
    if {[regexp {^(left|right) (-?(?:0|[1-9][0-9]{0,4})) (-?(?:0|[1-9][0-9]{0,4}))$} $data _ anchor dx dy] &&
        $dx >= -10000 && $dx <= 10000 && $dy >= -10000 && $dy <= 10000} {
        set Offset [list $anchor $dx $dy]
    }
}
proc ::QuickPalette::SaveOffset {} {
    variable Offset; variable OffsetPreference
    if {$OffsetPreference eq "" || [llength $Offset] != 3} {return}
    if {[catch {::QuickPreferences::Write $OffsetPreference $Offset} reason]} {
        ::QuickToolbar::Trace "offset save failed: $reason" {WARN toolbar offset save failed}
    }
}
proc ::QuickPalette::ResetOffset {} {
    variable Offset; variable OffsetPreference; variable OffsetLoaded
    set Offset {}
    set OffsetLoaded 1
    if {$OffsetPreference ne "" && [file exists $OffsetPreference]} {
        catch {file delete -- $OffsetPreference}
    }
}
proc ::QuickPalette::EndDrag {} {
    variable Drag
    if {$Drag eq ""} {return}
    set Drag {}
    SaveOffset
}
proc ::QuickPalette::Photo {id size} {
    return [::QuickToolbarIcons::Photo ::QuickPalette::img_$id $id $size]
}
proc ::QuickPalette::CancelTip {} {
    variable Window; variable TipTimer
    if {$TipTimer ne ""} {after cancel $TipTimer; set TipTimer ""}
    catch {destroy $Window.tip}
}
proc ::QuickPalette::Tip {button hint} {
    variable Window; variable Area; variable TipTimer
    set TipTimer ""
    if {![Visible] || ![winfo exists $button] || ![winfo ismapped $button]} {return}
    foreach {l t r b} $Area break
    set tip $Window.tip
    toplevel $tip -bg #486383
    wm withdraw $tip
    wm overrideredirect $tip 1
    wm transient $tip $Window
    label $tip.label -text $hint -bg #fffde8 -fg #132b45 -padx 7 -pady 4 -justify left \
        -font {{Microsoft YaHei UI} 9} -wraplength 330
    pack $tip.label -padx 1 -pady 1
    update idletasks
    if {![winfo exists $tip] || ![Visible]} {return}
    set x [expr {[winfo rootx $Window]-[winfo reqwidth $tip]-6}]
    if {$x < $l} {set x [expr {[winfo rootx $Window]+[winfo width $Window]+6}]}
    set y [::NetNavigator::Clamp [winfo rooty $button] $t [expr {$b-[winfo reqheight $tip]}]]
    wm geometry $tip "+$x+$y"
    wm deiconify $tip
    raise $tip
}
proc ::QuickPalette::Hover {id} {
    variable Window; variable TipTimer
    CancelTip
    set hint [lindex $::QuickToolbar::Button($id) 1]
    if {![::QuickToolbar::CanRun $id]} {
        append hint "\n\u5F53\u524D\u7A97\u53E3\u6216\u9009\u62E9\u4E0D\u9002\u7528"
    } elseif {[::QuickPick::Supports $id]} {
        append hint "\n[::QuickPick::Hint $id]"
    }
    set TipTimer [after 360 [list ::QuickPalette::Tip $Window.$id $hint]]
}
proc ::QuickPalette::RefreshModes {args} {
    variable Window
    if {![llength [info commands ::winfo]] || ![winfo exists $Window.grip]} {return}
    # A delayed tip might describe the last gesture after Esc or a page change.
    CancelTip
    set active [::QuickPick::Active]
    set repeat [::QuickPick::Continuous]
    # Reuse the drag handle for a readable indicator without adding another
    # window, taking focus, moving buttons, or obscuring the next target.
    set grip $Window.grip
    if {$active ne ""} {
        $grip configure -bg [expr {$repeat ? "#007460" : "#165ca6"}]
        $grip itemconfigure dots -state hidden
        $grip itemconfigure mode -state normal -text [expr {$repeat ? "\u8FDE\u7EED" : "\u5355\u6B21"}]
    } else {
        $grip configure -bg #e2ebf6
        $grip itemconfigure mode -state hidden
        $grip itemconfigure dots -state normal
    }
    foreach id [array names ::QuickToolbar::Button] {
        if {![winfo exists $Window.$id]} {continue}
        set bg #f5f8fc
        set hover #deedff
        if {$id eq $active} {
            set bg [expr {$repeat ? "#a7ebd7" : "#a8d4ff"}]
            set hover $bg
        } elseif {($id eq "replace" || $id eq "accumulate") && [::QuickToolbar::IsChecked $id]} {
            set bg #b8dbff
            set hover $bg
        }
        $Window.$id configure -bg $bg -activebackground $hover
    }
}
proc ::QuickPalette::Press {id} {
    CancelTip
    ::QuickPick::Press $id
}
proc ::QuickPalette::Release {widget x y} {
    if {$::QuickPick::Held &&
        ($x < 0 || $y < 0 || $x >= [winfo width $widget] || $y >= [winfo height $widget])} {
        ::QuickPick::Cancel
    }
}
proc ::QuickPalette::Click {id} {
    CancelTip
    if {![::QuickToolbar::CanRun $id]} {
        Tip $::QuickPalette::Window.$id "\u8BF7\u5148\u6253\u5F00\u9002\u7528\u7684\u539F\u7406\u56FE\u6216\u8BBE\u8BA1\u3002"
        return
    }
    # One command per release, even on double-click. Native and floating
    # buttons must share one timer and one preselection snapshot.
    ::QuickToolbar::Run $id
}
proc ::QuickPalette::StartDrag {x y} {
    variable Window; variable Drag; variable Area; variable WatchPipe
    if {$WatchPipe eq ""} {
        set fresh [Bounds]
        if {$fresh ne ""} {set Area $fresh}
    }
    set Drag [list [expr {$x-[winfo rootx $Window]}] [expr {$y-[winfo rooty $Window]}]]
}
proc ::QuickPalette::Move {x y} {
    variable Window; variable Drag; variable Area
    if {$Drag eq "" || [llength $Area] != 4} {return}
    foreach {l t r b} $Area break
    set width [winfo width $Window]
    set height [winfo height $Window]
    set maxX [expr {$r-$width}]
    if {$maxX < $l} {set maxX $l}
    set maxY [expr {$b-$height}]
    if {$maxY < $t} {set maxY $t}
    set nx [::NetNavigator::Clamp [expr {$x-[lindex $Drag 0]}] $l $maxX]
    set ny [::NetNavigator::Clamp [expr {$y-[lindex $Drag 1]}] $t $maxY]
    wm geometry $Window "+$nx+$ny"
    RememberOffset $nx $ny $width $height $Area
}
proc ::QuickPalette::Destroyed {widget} {
    variable Window; variable Rebuilding
    if {$widget eq $Window && !$Rebuilding} {StopWatch}
}
proc ::QuickPalette::Build {area} {
    variable Window; variable Watch; variable Offset; variable Layout
    LoadOffset
    set w $Window
    set items [::QuickToolbar::Items]
    set count [llength $items]
    foreach {size columns rows _} [LayoutSpec $area $count] break
    set Layout [list $size $columns $rows $count]
    toplevel $w -bg #abbccc -borderwidth 1
    wm withdraw $w
    wm title $w "OrCAD Quick Tools"
    wm overrideredirect $w 1
    wm protocol $w WM_DELETE_WINDOW ::QuickToolbar::Toggle
    set gripWidth [expr {($size+8)*$columns}]
    canvas $w.grip -width $gripWidth -height 18 -highlightthickness 0 -bg #e2ebf6 -cursor fleur
    foreach offset {-7 -3 1 5} {
        set x [expr {$gripWidth/2+$offset}]
        foreach y {6 10} {$w.grip create rectangle $x $y [expr {$x+2}] [expr {$y+2}] -fill #6485a8 -outline {} -tags dots}
    }
    $w.grip create text [expr {$gripWidth/2}] 9 -font {{Microsoft YaHei UI} -11} \
        -fill white -tags mode -state hidden
    grid $w.grip -row 0 -column 0 -columnspan $columns -sticky ew
    bind $w.grip <ButtonPress-1> {::QuickPalette::StartDrag %X %Y}
    bind $w.grip <B1-Motion> {::QuickPalette::Move %X %Y}
    bind $w.grip <ButtonRelease-1> ::QuickPalette::EndDrag
    bind $w <Escape> ::QuickPick::Cancel
    bind $w <Destroy> {::QuickPalette::Destroyed %W}
    set i 0
    foreach item $items {
        set id [lindex $item 0]
        set ::QuickToolbar::Button($id) $item
        set button $w.$id
        button $button -image [Photo $id $size] -borderwidth 0 -highlightthickness 0 \
            -relief flat -takefocus 0 -bg #f5f8fc -activebackground #deedff \
            -width [expr {$size+8}] -height [expr {$size+8}] -cursor hand2 \
            -command [list ::QuickPalette::Click $id]
        grid $button -row [expr {1+$i%$rows}] -column [expr {$i/$rows}] -sticky news
        bind $button <Enter> [list ::QuickPalette::Hover $id]
        bind $button <Leave> ::QuickPalette::CancelTip
        bind $button <ButtonPress-1> [list ::QuickPalette::Press $id]
        bind $button <ButtonRelease-1> {::QuickPalette::Release %W %x %y}
        incr i
    }
    if {!$Watch} {
        trace add variable ::ReferenceCopy::Mode write ::QuickPalette::RefreshModes
        set Watch 1
    }
    RefreshModes
    update idletasks
    wm geometry $w [Geometry $area [winfo reqwidth $w] [winfo reqheight $w] $Offset]
}
# Reuse the invoking window. Reopening it would also reposition it, reset
# the scroll position and risk reviving a dialog the user already closed.
proc ::QuickPalette::SettingsActive {ticket {deferred 0}} {
    variable Window
    if {$ticket eq ""} {return 0}
    foreach {w id serial} $ticket break
    if {$serial != $::QuickToolbar::ToggleSerial || ![winfo exists $w] ||
        [winfo id $w] ne $id || $::QuickKeys::Page ne "options" ||
        [wm state $w] ne "normal" || ![winfo viewable $w]} {return 0}
    set grab [grab current $w]
    if {$grab ne "" && [winfo toplevel $grab] ne $w} {return 0}
    set active [focus -displayof $w]
    # No Tk focus on a later tick can mean a switch back to the drawing
    # or another application. Do not pull the dialog over that window.
    if {$active eq ""} {return [expr {!$deferred}]}
    set top [winfo toplevel $active]
    if {$deferred && $top eq $w && $active ne $w && $active ne "$w.view.options.toolbar.switch"} {return 0}
    return [expr {$top eq $w || $top eq $Window}]
}
proc ::QuickPalette::RestoreSettings {ticket {deferred 1}} {
    if {![SettingsActive $ticket $deferred]} {return}
    set w [lindex $ticket 0]
    raise $w
    set button $w.view.options.toolbar.switch
    if {[winfo exists $button] && [winfo viewable $button]} {focus $button}
}
proc ::QuickPalette::KeepSettings {ticket} {
    # Cover both palette mapping and Capture's deferred menu refresh.
    RestoreSettings $ticket 0
    after idle [list ::QuickPalette::RestoreSettings $ticket]
}
proc ::QuickPalette::OwnerDone {channel {ticket {}}} {
    if {[catch {read $channel}] || [eof $channel]} {
        fileevent $channel readable {}
        fconfigure $channel -blocking 1
        if {[catch {close $channel} reason]} {
            ::QuickToolbar::Trace "owner failed: $reason" {WARN toolbar owner failed}
        } else {
            ::QuickToolbar::Trace "owner verified by helper"
        }
        if {$ticket ne ""} {after idle [list ::QuickPalette::RestoreSettings $ticket]}
    }
}
proc ::QuickPalette::Attach {{ticket {}}} {
    variable Window; variable Helper
    if {![::NetNavigator::AdoptionEnabled]} {return}
    set id [winfo id $Window]
    if {![catch {
        set frame [::GetParent $id]
        if {$frame == 0} {error "no frame"}
        ::SetAppWindowAsParent $frame
        set parent [::GetParent $frame]
    }] && $parent ne "" && $parent != 0} {
        ::QuickToolbar::Trace "owner set by Capture"
        return
    }
    # Run asynchronously so Windows can process owner messages on the GUI thread.
    if {[catch {
        set channel [open [linsert [list $Helper --own-toolbar [pid] [expr {wide($id)}]] 0 |] r]
        fconfigure $channel -blocking 0
        fileevent $channel readable [list ::QuickPalette::OwnerDone $channel $ticket]
    } reason]} {::QuickToolbar::Trace "owner unavailable: $reason"}
}
proc ::QuickPalette::CanWatch {} {
    variable Helper
    return [expr {[::NetNavigator::AdoptionEnabled] &&
        ![info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)] &&
        [llength [info commands ::IsSchematicViewActive]] &&
        [file isfile $Helper]}]
}
proc ::QuickPalette::StopWatch {} {
    variable WatchPipe; variable WatchSerial
    incr WatchSerial
    if {$WatchPipe eq ""} {return}
    set p $WatchPipe
    set WatchPipe ""
    catch {fileevent $p readable {}}
    catch {puts $p stop; flush $p}
    catch {close $p}
}
proc ::QuickPalette::RelayDesired {} {
    return [expr {[CanWatch] && $::QuickToolbar::State ne "loaded" && $::QuickToolbar::Enabled}]
}
proc ::QuickPalette::StartWatch {} {
    variable Helper; variable WatchPipe; variable WatchSerial
    if {$WatchPipe ne "" || ![CanWatch]} {return 0}
    if {[llength [info commands ::QuickFindKey::ToolbarActive]] && [::QuickFindKey::ToolbarActive]} {return 1}
    set generation [incr WatchSerial]
    if {[catch {
        set p [open [list | $Helper --watch-toolbar [pid]] r+]
        fconfigure $p -blocking 0 -translation auto -encoding ascii -buffering line
        fileevent $p readable [list ::QuickPalette::WatchRead $p $generation]
        set WatchPipe $p
    } reason]} {
        StopWatch
        ::QuickToolbar::Trace "toolbar watch unavailable: $reason" {WARN toolbar watch unavailable}
        return 0
    }
    return 1
}
proc ::QuickPalette::WatchRead {p generation} {
    variable WatchPipe; variable WatchSerial
    if {$p ne $WatchPipe || $generation != $WatchSerial} {return}
    set latest {}
    set closed 0
    while {1} {
        if {[catch {gets $p line} n]} {
            set closed 1
            break
        }
        if {$n < 0} {
            if {[eof $p]} {set closed 1}
            break
        }
        if {$line eq "toolbar-watch-ready"} {
            ::QuickToolbar::Trace "toolbar watch ready"
        } elseif {[regexp {^area (-?[0-9]+) (-?[0-9]+) (-?[0-9]+) (-?[0-9]+)$} $line _ l t r b]} {
            set latest [list $l $t $r $b]
        }
    }
    if {[llength $latest]} {Relocate $latest}
    if {$closed} {
        StopWatch
        ::QuickToolbar::Trace "toolbar watch closed"
    }
}
proc ::QuickPalette::Relocate {area} {
    variable Window; variable Area; variable Drag; variable Layout; variable Offset; variable Rebuilding
    if {![Visible] || [llength $area] != 4} {return}
    foreach {l t r b} $area break
    if {$r-$l < 200 || $b-$t < 260 || $area eq $Area} {return}
    set Area $area
    if {$Drag ne ""} {return}
    CancelTip
    if {[LayoutSpec $area] eq $Layout} {
        set width [winfo width $Window]
        set height [winfo height $Window]
        if {$width <= 1} {set width [winfo reqwidth $Window]}
        if {$height <= 1} {set height [winfo reqheight $Window]}
        wm geometry $Window [Geometry $area $width $height $Offset]
        return
    }
    set Rebuilding 1
    set failed [catch {
        destroy $Window
        Build $area
        wm deiconify $Window
        update idletasks
        if {[Visible]} {Attach}
    } reason]
    set Rebuilding 0
    if {$failed} {
        ::QuickToolbar::Trace "relocate failed: $reason" {WARN toolbar relocate failed}
    }
}
proc ::QuickPalette::Hide {} {
    variable Window; variable Drag
    set Drag {}
    StopWatch
    ::QuickPick::Cancel
    CancelTip
    if {[llength [info commands ::winfo]] && [winfo exists $Window]} {wm withdraw $Window}
}
proc ::QuickPalette::Show {area {ticket {}}} {
    variable Window; variable Area; variable Layout; variable Offset; variable Rebuilding
    if {![llength [info commands ::toplevel]]} {error "\u5F53\u524D\u7A0B\u5E8F\u6CA1\u6709\u52A0\u8F7D Tk\u3002"}
    LoadOffset
    set spec [LayoutSpec $area]
    if {![winfo exists $Window] || $Area eq "" || $Layout ne $spec} {
        set Area {}
        set Rebuilding 1
        set failed [catch {
            if {[winfo exists $Window]} {destroy $Window}
            Build $area
        } reason]
        set Rebuilding 0
        if {$failed} {error $reason}
        set Area $area
    } elseif {$area ne $Area} {
        set width [winfo width $Window]
        set height [winfo height $Window]
        if {$width <= 1} {set width [winfo reqwidth $Window]}
        if {$height <= 1} {set height [winfo reqheight $Window]}
        wm geometry $Window [Geometry $area $width $height $Offset]
        set Area $area
    }
    # Check before mapping: a delayed retry must not mistake the focus
    # change caused by deiconify itself for the user's original intent.
    set preserve [SettingsActive $ticket 1]
    wm deiconify $Window
    if {$ticket eq ""} {raise $Window}
    update idletasks
    if {![Visible]} {error "\u672A\u80FD\u663E\u793A\u53F3\u4FA7\u6D6E\u52A8\u680F\u3002"}
    if {!$preserve} {set ticket {}}
    Attach $ticket
    if {$preserve} {RestoreSettings $ticket 0}
    StartWatch
}
