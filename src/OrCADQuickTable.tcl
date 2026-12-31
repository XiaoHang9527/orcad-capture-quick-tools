# Shared classic Tk controls. Only visible rows are painted; no native object
# pointers or event scripts from a spreadsheet are attached to the widgets.
namespace eval ::QuickTable {
    variable data
    variable face {{Microsoft YaHei UI} 10}
    variable bold {{Microsoft YaHei UI} 10 bold}
}
proc ::QuickTable::Min {a b} {expr {$a < $b ? $a : $b}}
proc ::QuickTable::Max {a b} {expr {$a > $b ? $a : $b}}
proc ::QuickTable::Button {w text command {primary 0}} {
    variable face
    set bg #eaf1fa; set fg #144575
    if {$primary} {set bg #155ea6; set fg white}
    button $w -text $text -font $face -command $command -fg $fg -bg $bg -activebackground #196ab9 \
        -activeforeground white -disabledforeground #8496a8 -padx 10 -pady 5 -bd 0 -relief flat \
        -highlightthickness 1 -highlightbackground $bg -highlightcolor #f09c32 -cursor hand2
    return $w
}
proc ::QuickTable::Label {w text {boldText 0}} {
    variable face; variable bold
    set font $face
    if {$boldText} {set font $bold}
    label $w -text $text -anchor w -background white -foreground #17334f -font $font
    return $w
}
proc ::QuickTable::Clean {value} {
    regsub -all {[\x00-\x1f\x7f]+} $value { } value
    return [string trim $value]
}
proc ::QuickTable::Window {w title} {
    ::QuickPalette::EnsureTk
    if {[winfo exists $w]} {destroy $w}
    toplevel $w -bg white
    wm withdraw $w
    bind $w <Destroy> [list ::QuickTable::Forget %W $w]
    wm title $w $title
    wm protocol $w WM_DELETE_WINDOW [list destroy $w]
    bind $w <Escape> [list destroy $w]
    frame $w.top -bg white -padx 14 -pady 9
    frame $w.bar -bg #eff4f9 -padx 10 -pady 8
    label $w.status -text "" -anchor w -justify left -bg white -fg #185480 -font $::QuickTable::face \
        -padx 12 -pady 5 -width 1
    pack $w.top -side top -fill x
    pack $w.bar -side bottom -fill x
    pack $w.status -side bottom -fill x
    bind $w.status <Configure> {if {%w > 60} {%W configure -wraplength [expr {%w-28}]}}
}
proc ::QuickTable::Show {w width height {where right} {modal 0} {kind navigator}} {
    set area [::QuickDialogs::Area $w]
    foreach {l t r b} $area break
    set line [font metrics $::QuickTable::face -linespace]
    set em [font measure $::QuickTable::face 0]
    update idletasks
    set sx [expr {$r-$l-30}]
    set sy [expr {$b-$t-3*$line-10}]
    set minx [Min $sx [expr {[Max [winfo reqwidth $w.top] [winfo reqwidth $w.bar]]+12}]]
    set miny [Min $sy [expr {[winfo reqheight $w.top]+[winfo reqheight $w.bar]+8*$line}]]
    set dx [Min $sx [Max $minx [expr {$width*$em}]]]
    if {$height eq "requested"} {
        set dy [winfo reqheight $w]
    } else {
        set dy [expr {$height*$line}]
    }
    set dy [Min $sy [Max $miny $dy]]
    set x [expr {$l+($r-$l-$dx)/2}]
    set y [expr {$t+($b-$t-$dy)/2-$line}]
    if {$where eq "right"} {
        set x [Max $l [expr {$r-$dx-3*$em}]]
        set y [Max $t [expr {$b-$dy-4*$line}]]
    }
    wm minsize $w $minx $miny
    wm geometry $w [format "%dx%d+%d+%d" $dx $dy $x $y]
    Reveal $w $modal $kind
}
proc ::QuickTable::Reveal {w modal {kind navigator}} {
    # The native helper validates the final Tk frame and its mapped title.
    wm deiconify $w
    if {!$modal && [llength [info commands ::GetActivePage]]} {
        catch {::NetNavigator::Attach $w ::QuickTable::data($w,owned) $kind}
    }
    raise $w
}
proc ::QuickTable::KeepVisible {w} {
    variable data
    if {[llength [info commands ::winfo]] && [winfo exists $w] &&
        (![info exists data($w,owned)] || !$data($w,owned))} {
        after idle [list ::QuickTable::RaiseIfUnowned $w [winfo id $w]]
    }
}
proc ::QuickTable::RaiseIfUnowned {w id} {
    variable data
    # The asynchronous owner check may have finished since the jump.
    if {![info exists data($w,owned)] || !$data($w,owned)} {
        ::NetNavigator::RaiseAfterJump $w $id
    }
}
proc ::QuickTable::Status {w message {failed 0}} {
    if {[winfo exists $w.status]} {
        $w.status configure -text [Clean $message] -fg [expr {$failed ? "#ab391b" : "#185480"}]
    }
}
proc ::QuickTable::Forget {path w} {
    variable data
    if {$path eq $w} {array unset data "$w,*"}
}
# Columns are {heading minimumWidthInDigits [stretchWeight]}.
proc ::QuickTable::Create {w columns activate {select ""}} {
    variable data; variable face
    frame $w -bg white
    set data($w,cols) $columns
    set data($w,rows) {}; set data($w,at) -1; set data($w,top) 0
    set data($w,open) $activate; set data($w,select) $select
    set data($w,line) [expr {[font metrics $face -linespace]+10}]
    set data($w,em) [font measure $face 0]
    canvas $w.head -height $data($w,line) -highlightthickness 0 -bd 0 -bg #eaf1f8
    canvas $w.body -width 1 -height 1 -highlightthickness 0 -bd 0 -takefocus 1 -bg white \
        -xscrollcommand [list $w.x set]
    scrollbar $w.y -command [list ::QuickTable::Scroll $w]
    scrollbar $w.x -orient horizontal -command [list ::QuickTable::Side $w]
    grid $w.head -row 0 -column 0 -sticky ew
    grid $w.body -row 1 -column 0 -sticky news
    grid $w.y -row 1 -column 1 -sticky ns
    grid $w.x -row 2 -column 0 -sticky ew
    grid rowconfigure $w 1 -weight 1
    grid columnconfigure $w 0 -weight 1
    bind $w <Destroy> [list ::QuickTable::Forget %W $w]
    bind $w.body <Configure> [list ::QuickTable::Draw $w]
    bind $w.body <Button-1> [list ::QuickTable::Click $w %y 0]
    bind $w.body <Double-Button-1> [list ::QuickTable::Click $w %y 1]
    bind $w.body <MouseWheel> [list ::QuickTable::Wheel $w %D]
    foreach {key step} {Down 1 Up -1 Next +page Prior -page Home first End last} {
        bind $w.body <$key> [list ::QuickTable::Move $w $step]
    }
    bind $w.body <Return> [list ::QuickTable::Activate $w]
    bind $w.body <KP_Enter> [list ::QuickTable::Activate $w]
    bind $w.body <Control-c> [list ::QuickTable::Copy $w]
    return $w
}
proc ::QuickTable::Tints {w pairs} {
    variable data
    set data($w,tints) $pairs
}
# Opt in only for the layout editor. The first cell retains its text for
# keyboard copy. Draw the checkmark ourselves so classic Tk needs no icon font.
proc ::QuickTable::CheckColumn {w checked} {
    variable data
    set data($w,checked) $checked
    set data($w,checkWidth) 0
    bind $w.body <Button-1> [list ::QuickTable::CheckClick $w %x %y 0]
    bind $w.body <Double-Button-1> [list ::QuickTable::CheckClick $w %x %y 1]
    bind $w.body <Motion> [list ::QuickTable::CheckCursor $w %x %y]
}
proc ::QuickTable::InCheckColumn {w x} {
    variable data
    set left [$w.body canvasx $x]
    expr {$left >= 0 && $left < $data($w,checkWidth)}
}
proc ::QuickTable::CheckCursor {w x y} {
    variable data
    set i [expr {$data($w,top)+$y/$data($w,line)}]
    set cursor ""
    if {$y >= 0 && $i < [llength $data($w,rows)] && [InCheckColumn $w $x]} {set cursor hand2}
    if {[$w.body cget -cursor] ne $cursor} {$w.body configure -cursor $cursor}
}
proc ::QuickTable::CheckClick {w x y double} {
    variable data
    set i [expr {$data($w,top)+$y/$data($w,line)}]
    if {$y < 0 || $i >= [llength $data($w,rows)]} {return}
    focus $w.body
    set box [InCheckColumn $w $x]
    if {$double} {
        # Tk sends the first press before the double-click. Never toggle a
        # checkbox twice or activate a different row if the viewport moved.
        if {!$box && $i == $data($w,at) && [info exists data($w,textPress)] && $data($w,textPress) == $i} {
            Activate $w
        }
        set data($w,textPress) -1
        return
    }
    set data($w,textPress) [expr {$box ? -1 : $i}]
    # The last row may be clipped. Revealing it on the first mouse press
    # would put the next row under the pointer before the second press.
    set data($w,at) $i
    if {$box} {Activate $w} else {Draw $w}
}
proc ::QuickTable::SetCheckRows {w rows at} {
    variable data
    set data($w,rows) $rows
    set offset [expr {($at-$data($w,top))*$data($w,line)}]
    if {$at == $data($w,at) && $offset >= 0 && $offset < [winfo height $w.body]} {
        Draw $w
    } else {
        # Keyboard moves and reordering still reveal the destination row.
        Select $w $at
    }
}
proc ::QuickTable::DrawCheck {c x y line checked} {
    set r [Max 5 [expr {$line/4}]]
    if {$checked} {
        set bg #1565ad; set edge #1565ad
    } else {
        set bg white; set edge #71859c
    }
    $c create rectangle [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] \
        -fill $bg -outline $edge -width [Max 1 [expr {$r/6}]] -tags checkbox
    if {$checked} {
        $c create line [expr {$x-2*$r/3}] $y [expr {$x-$r/5}] [expr {$y+$r/2}] \
            [expr {$x+2*$r/3}] [expr {$y-$r/2}] -width [Max 2 [expr {$r/4}]] \
            -fill white -capstyle round -joinstyle round -tags checkmark
    }
}
proc ::QuickTable::Page {w} {
    variable data
    return [Max 1 [expr {[winfo height $w.body]/$data($w,line)}]]
}
proc ::QuickTable::Index {w} {variable data; return $data($w,at)}
proc ::QuickTable::SetRows {w rows {start 0}} {
    variable data
    set data($w,rows) $rows
    set data($w,top) 0; set data($w,at) -1
    if {[llength $rows]} {Select $w $start} else {Draw $w}
}
proc ::QuickTable::Select {w i} {
    variable data
    set n [llength $data($w,rows)]
    if {!$n} {return}
    set i [Max 0 [Min $i [expr {$n-1}]]]
    set data($w,at) $i
    set data($w,top) [Min $i [Max $data($w,top) [expr {$i-[Page $w]+1}]]]
    Draw $w
    if {$data($w,select) ne ""} {uplevel #0 [linsert $data($w,select) end $i]}
}
proc ::QuickTable::Activate {w} {
    variable data
    if {$data($w,at) >= 0 && $data($w,open) ne ""} {uplevel #0 [linsert $data($w,open) end $data($w,at)]}
}
proc ::QuickTable::Click {w y open} {
    variable data
    focus $w.body
    set i [expr {$data($w,top)+$y/$data($w,line)}]
    if {$y < 0 || $i >= [llength $data($w,rows)]} {return}
    # The first click already painted the row. Avoid clearing both canvases
    # again on activation, but preserve existing selection callbacks.
    if {$i != $data($w,at) || $data($w,select) ne ""} {Select $w $i}
    if {$open} {Activate $w}
}
proc ::QuickTable::Move {w step {open 0}} {
    variable data
    set i $data($w,at)
    switch -- $step {
        first {set i 0}
        last {set i [llength $data($w,rows)]}
        +page {incr i [Page $w]}
        -page {incr i -[Page $w]}
        default {incr i $step}
    }
    Select $w $i
    if {$open} {Activate $w}
}
proc ::QuickTable::Wheel {w delta} {Scroll $w scroll [expr {$delta>0 ? -3 : 3}] units}
proc ::QuickTable::Scroll {w how amount {units units}} {
    variable data
    if {$how eq "moveto"} {
        set data($w,top) [expr {int(round([llength $data($w,rows)]*$amount))}]
    } else {
        incr data($w,top) [expr {$amount * ($units eq "pages" ? [Page $w] : 1)}]
    }
    Draw $w
}
proc ::QuickTable::Side {w args} {
    foreach c [list $w.head $w.body] {eval [linsert $args 0 $c xview]}
}
proc ::QuickTable::Copy {w} {
    variable data
    if {$data($w,at) < 0} {return}
    set line {}
    foreach v [lindex $data($w,rows) $data($w,at)] {lappend line [Clean $v]}
    set owner [winfo toplevel $w]
    if {[catch {::ReferenceCopy::CopyText [join $line "\t"]} reason]} {
        Status $owner $reason 1
    } else {Status $owner "\u5DF2\u590D\u5236\u5F53\u524D\u884C\u3002"}
}
proc ::QuickTable::Fit {text pixels} {
    variable face
    set text [Clean $text]
    if {[font measure $face $text] <= $pixels} {return $text}
    set lo 0; set hi [string length $text]
    while {$lo < $hi} {
        set mid [expr {($lo+$hi)/2}]
        if {[font measure $face "[string range $text 0 $mid]\u2026"] <= $pixels} {
            set lo [expr {$mid+1}]
        } else {set hi $mid}
    }
    return "[string range $text 0 [expr {$lo-1}]]\u2026"
}
proc ::QuickTable::Draw {w} {
    variable data; variable face; variable bold
    if {![winfo exists $w.body] || ![info exists data($w,rows)]} {return}
    set n [llength $data($w,rows)]; set line $data($w,line)
    if {[info exists data($w,tints)]} {array set tints $data($w,tints)}
    set page [Page $w]; set width [winfo width $w.body]
    set checks [info exists data($w,checked)]
    set top [Max 0 [Min [expr {$n-$page}] $data($w,top)]]
    set data($w,top) $top
    $w.head delete all; $w.body delete all
    if {$n} {
        $w.y set [expr {double($top)/$n}] [Min 1.0 [expr {double($top+$page)/$n}]]
    } else {$w.y set 0 1}
    set used 0; set total 0
    foreach col $data($w,cols) {
        incr used [expr {[lindex $col 1]*$data($w,em)}]
        if {[llength $col]>2} {incr total [lindex $col 2]}
    }
    set left 0; set spans {}
    foreach col $data($w,cols) {
        set span [expr {[lindex $col 1]*$data($w,em)}]
        if {$total && [llength $col]>2} {incr span [expr {[Max 0 [expr {$width-$used}]]*[lindex $col 2]/$total}]}
        lappend spans $span
        if {$checks && !$left} {
            set data($w,checkWidth) $span
            $w.head create text [expr {$span/2}] [expr {$line/2}] -text [lindex $col 0] -font $bold -fill #34506c
        } else {
            $w.head create text [expr {$left+9}] [expr {$line/2}] -anchor w -text [Fit [lindex $col 0] [expr {$span-16}]] -font $bold -fill #34506c
        }
        incr left $span
    }
    foreach c [list $w.head $w.body] {$c configure -scrollregion [list 0 0 [expr {[Max $width $left]}] 1]}
    if {$left > $width} {grid $w.x} else {grid remove $w.x}
    if {!$n} {
        $w.body create text [expr {$width/2}] [expr {[Max $line [expr {[winfo height $w.body]/2}]]}] \
            -anchor center -text "\u6682\u65E0\u7ED3\u679C" -font $face -fill #657e98
    }
    for {set i $top} {$i<$n && $i<=$top+$page} {incr i} {
        set y [expr {($i-$top)*$line}]; set x 0
        set selected [expr {$i == $data($w,at)}]
        set color [expr {$selected ? "#dbeeff" : ($i%2 ? "#f6f9fc" : "#ffffff")}]
        $w.body create rectangle 0 $y [expr {[Max $width $left]}] [expr {$y+$line}] -outline "" -fill $color
        if {$selected} {$w.body create rectangle 0 $y 3 [expr {$y+$line}] -outline "" -fill #1565ad}
        foreach span $spans v [lindex $data($w,rows) $i] {
            if {$span eq ""} {break}
            if {$checks && !$x} {
                DrawCheck $w.body [expr {$span/2}] [expr {$y+$line/2}] $line [expr {$v eq $data($w,checked)}]
                incr x $span
                continue
            }
            set color [expr {$selected ? "#0a477c" : "#153451"}]
            if {!$x && [info exists tints($v)]} {set color $tints($v)}
            $w.body create text [expr {$x+9}] [expr {$y+$line/2}] -anchor w -text [Fit $v [expr {$span-16}]] \
                -font $face -fill $color
            incr x $span
        }
    }
}
