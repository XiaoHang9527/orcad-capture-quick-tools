# Tcl 8.4. Follow DboSchematicNet membership, never a design-wide name match.
namespace eval ::NetNavigator {
    variable window .orcadNetNavigator
    variable owned 0
    variable current
    variable results
    variable filter all
    variable lastGeometry ""
    variable currentArea ""
    variable index
}

proc ::NetNavigator::PageNumber {page} {
    set state [DboState]
    set failed [catch {::PageReferenceFix::GetCurrentPageNumber $page $state} number]
    catch {$state -delete}
    if {$failed || $number == 0} {return "-"}
    return $number
}

# Keep only printable fields, object IDs and identity strings between UI events.
# Row: sheet number, page name, reference/type, pin number, label, target ID, filter group.
proc ::NetNavigator::Rows {net} {
    set page [$net GetOwner]
    set pageName [::QuickToolsDbo::String $page GetName]
    set number [PageNumber $page]
    set rows {}
    foreach pin [::QuickToolsDbo::Objects $net NewPortInstsIter NextPortInst delete_DboNetPortInstsIter] {
        set part [$pin GetOwner]
        set ref [::PageReferenceFix::GetReference $part]
        if {$ref eq ""} {set ref "\u672A\u6807\u6CE8"}
        set pinNo [::QuickToolsDbo::String $pin GetPinNumber]
        set pinName [::QuickToolsDbo::String $pin GetPinName]
        lappend rows [list $number $pageName $ref $pinNo $pinName [::QuickToolsDbo::Read $part GetId] pins]
    }
    set connectors [::QuickToolsDbo::Objects $net NewOffPageConnectorsIter NextOffPageConnector delete_DboNetOffPageConnectorsIter]
    foreach connector $connectors {
        set name [::QuickToolsDbo::String $connector GetName]
        lappend rows [list $number $pageName "\u8DE8\u9875\u7B26" "-" $name [::QuickToolsDbo::Read $connector GetId] network]
    }
    if {![llength $connectors]} {
        # A local net has no off-page symbol. Offer one wire on that sheet.
        set wires [::QuickToolsDbo::Objects $net NewWiresIter NextWire delete_DboNetWiresIter]
        if {[llength $wires]} {
            set id [::QuickToolsDbo::Read [lindex $wires 0] GetId]
            lappend rows [list $number $pageName "\u5BFC\u7EBF" "-" [::QuickToolsDbo::String $net GetNetName] $id network]
        }
    }
    return $rows
}

proc ::NetNavigator::Query {wire} {
    set source [::QuickToolsDbo::Read $wire GetNet]
    if {[::QuickToolsDbo::Null $source]} {error "\u6240\u9009\u5BFC\u7EBF\u6CA1\u6709\u53EF\u8BFB\u53D6\u7684\u7F51\u7EDC\u3002"}
    set group [$source GetSchematicNet]
    if {[::QuickToolsDbo::Null $group]} {error "\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BFC\u7EBF\u7684\u539F\u7406\u56FE\u7F51\u7EDC\u3002"}
    set name [::QuickToolsDbo::String $source GetNetName]
    set page [$source GetOwner]
    set schematic [::QuickToolsDbo::String [$page GetOwner] GetName]
    set pageName [::QuickToolsDbo::String $page GetName]
    set wireId [::QuickToolsDbo::Read $wire GetId]
    set origin [list [$page GetContainingLib] $schematic $pageName $wireId $name]
    set rows {}
    foreach net [::QuickToolsDbo::Objects $group NewNetsIter NextNet delete_DboSchematicNetNetsIter] {
        foreach row [Rows $net] {lappend rows $row}
    }
    if {![llength $rows]} {error "\u5F53\u524D\u539F\u7406\u56FE\u4E2D\u672A\u627E\u5230\u53EF\u5B9A\u4F4D\u7684\u8FDE\u63A5\u70B9\u3002"}
    # Stable dictionary sort: page number, page name, R2 before R10, pin 2 before 10.
    foreach field {3 2 1 0} {set rows [lsort -dictionary -index $field $rows]}
    return [list $origin $rows]
}

proc ::NetNavigator::Resolve {origin row} {
    foreach {lib schematic sourceName wireId name} $origin break
    set active [GetActivePage]
    if {[::QuickToolsDbo::Null $active] || [$active GetContainingLib] ne $lib} {
        error "\u8BF7\u8FD4\u56DE\u539F\u8BBE\u8BA1\uFF0C\u6216\u91CD\u65B0\u9009\u62E9\u5BFC\u7EBF\u6253\u5F00\u7F51\u7EDC\u5BFC\u822A\u3002"
    }
    # Tk can have focus while Project Manager points to another open design.
    set design [$active GetContainingLib]
    if {[llength [info commands DboLibToDboDesign]]} {set design [DboLibToDboDesign $design]}
    set source ""
    foreach pair [::QuickToolsDbo::SchematicPages $design] {
        foreach {sch page} $pair break
        if {[::QuickToolsDbo::String $page GetName] eq $sourceName &&
            [::QuickToolsDbo::String $sch GetName] eq $schematic} {
            set source $page
            break
        }
    }
    if {$source eq ""} {error "\u539F\u9875\u9762\u5DF2\u66F4\u6539\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u5BFC\u7EBF\u3002"}
    set state [DboState]
    set failed [catch {
        set wire [$source GetWire $wireId $state]
        ::QuickToolsDbo::Check $state GetWire
    } reason]
    catch {$state -delete}
    if {$failed || [::QuickToolsDbo::Null $wire]} {error "\u539F\u5BFC\u7EBF\u5DF2\u66F4\u6539\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u5BFC\u7EBF\u3002"}
    foreach {latest rows} [Query $wire] break
    if {$latest ne $origin || [lsearch -exact $rows $row] < 0} {
        error "\u8FDE\u63A5\u4FE1\u606F\u5DF2\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u5BFC\u7EBF\u5237\u65B0\u3002"
    }
}

proc ::NetNavigator::Navigate {origin row} {
    Resolve $origin $row
    set schematic [lindex $origin 1]
    set pageName [lindex $row 1]
    set id [lindex $row 5]
    set active [GetActivePage]
    if {[::QuickToolsDbo::String $active GetName] ne $pageName ||
        [::QuickToolsDbo::String [$active GetOwner] GetName] ne $schematic} {
        OPage $schematic $pageName
    }
    set active [GetActivePage]
    if {[::QuickToolsDbo::Null $active] || [$active GetContainingLib] ne [lindex $origin 0] ||
        [::QuickToolsDbo::String $active GetName] ne $pageName ||
        [::QuickToolsDbo::String [$active GetOwner] GetName] ne $schematic} {
        error "\u672A\u80FD\u6FC0\u6D3B\u76EE\u6807\u9875\u9762 $pageName\u3002"
    }
    UnSelectAll
    SelectObjectById $id
    foreach selected [GetSelectedObjects] {
        if {[::QuickToolsDbo::Read $selected GetId] eq $id} {
            if {[catch {ZoomSelection}]} {return "\u5DF2\u9009\u4E2D\u76EE\u6807\uFF0C\u81EA\u52A8\u7F29\u653E\u4E0D\u53EF\u7528\u3002"}
            return "\u5DF2\u5B9A\u4F4D\u5230 $pageName  [lindex $row 2]"
        }
    }
    error "\u5DF2\u6253\u5F00 $pageName\uFF0C\u672A\u80FD\u9009\u4E2D\u76EE\u6807\uFF0C\u8BF7\u91CD\u65B0\u67E5\u8BE2\u3002"
}

proc ::NetNavigator::Select {number} {
    variable current
    variable index
    variable window
    set count [llength [lindex $current 1]]
    if {$number < 0 || $number >= $count} {return}
    set index $number
    set line [expr {$index+1}]
    set table $window.rows
    $table tag remove chosen 1.0 end
    $table tag add chosen $line.0 "$line.end + 1 chars"
    $table see $line.0
    focus $table
}

proc ::NetNavigator::Click {x y} {
    variable window
    variable index
    if {$index < 0} {return 0}
    set table $window.rows
    $table tag remove sel 1.0 end
    set location [$table index @$x,$y]
    set bounds [$table dlineinfo $location]
    if {![llength $bounds] || $y >= [lindex $bounds 1]+[lindex $bounds 3]} {return 0}
    # The second press of a double-click hits the already highlighted row.
    set number [expr {int([lindex [split $location .] 0])-1}]
    if {$number != $index} {Select $number}
    return 1
}

# Follow Capture's capForms window ownership convention. A hidden Tk root
# cannot keep a modeless navigator above the schematic's native MDI frame.
proc ::NetNavigator::AdoptionEnabled {} {
    if {[info exists ::env(ORCAD_CAPTCL_ADOPT_CHILD)] &&
        [lsearch -exact {false 0} [string tolower $::env(ORCAD_CAPTCL_ADOPT_CHILD)]] >= 0} {return 0}
    return 1
}

proc ::NetNavigator::OwnerResult {channel w id} {
    variable owned
    catch {read $channel}
    if {![eof $channel]} {return}
    fileevent $channel readable {}
    fconfigure $channel -blocking 1
    set failed [catch {close $channel} message]
    if {![winfo exists $w] || [winfo id $w] ne $id} {return}
    set owned [expr {!$failed}]
    if {$failed} {puts "\u7F51\u7EDC\u5BFC\u822A\u672A\u80FD\u786E\u8BA4\u7A97\u53E3\u5DF2\u5173\u8054\u5230 Capture\u3002$message"}
}

proc ::NetNavigator::Attach {w} {
    variable owned
    set owned 0
    if {![AdoptionEnabled]} {return}
    if {[llength [info commands ::SetAppWindowAsParent]] && [llength [info commands ::GetParent]]} {
        if {[catch {
            set frame [::GetParent [winfo id $w]]
            if {$frame == 0} {error "\u627E\u4E0D\u5230\u5BFC\u822A\u7A97\u53E3\u7684\u5916\u6846\u3002"}
            ::SetAppWindowAsParent $frame
            set owner [::GetParent $frame]
            set owned [expr {$owner ne "" && $owner != 0}]
        } message]} {puts "\u7F51\u7EDC\u5BFC\u822A\u65E0\u6CD5\u901A\u8FC7 Capture \u5173\u8054\u7A97\u53E3\uFF0C\u5C06\u5C1D\u8BD5\u4F7F\u7528\u8F85\u52A9\u7A0B\u5E8F\u3002$message"}
    }
    if {$owned} {return}
    # Let the UI pump messages while Windows establishes the owner relationship.
    set helper [file join $::OrCADWheel::Directory OrCADWheelZoom.exe]
    set id [winfo id $w]
    if {[catch {
        set channel [open [linsert [list $helper --own-navigator [pid] [expr {wide($id)}]] 0 |] r]
        fconfigure $channel -blocking 0
        fileevent $channel readable [list ::NetNavigator::OwnerResult $channel $w $id]
    } message]} {
        puts "\u7F51\u7EDC\u5BFC\u822A\u65E0\u6CD5\u5C06\u7A97\u53E3\u5173\u8054\u5230 Capture\u3002$message"
    }
}

proc ::NetNavigator::RaiseAfterJump {w id} {
    if {[winfo exists $w] && [winfo id $w] eq $id && [wm state $w] eq "normal"} {
        raise $w
    }
}

proc ::NetNavigator::Jump {} {
    variable owned
    variable current
    variable index
    variable window
    if {$index < 0} {return}
    set id [winfo id $window]
    foreach {origin rows} $current break
    set failed [catch {Navigate $origin [lindex $rows $index]} result]
    if {$failed} {
        set result "\u5B9A\u4F4D\u5931\u8D25\u3002$result"
        puts "\u7F51\u7EDC\u5BFC\u822A\uFF1A$result"
    }
    if {[winfo exists $window] && [winfo id $window] eq $id} {
        $window.status configure -text $result -fg [expr {$failed ? "#a22b20" : "#225b44"}]
        # An owned window already stays above Capture. Raising and focusing
        # it again after OPage makes the active window switch twice.
        if {!$owned} {after idle [list ::NetNavigator::RaiseAfterJump $window $id]}
    }
}

proc ::NetNavigator::Scroll {first last} {
    variable window
    if {![winfo exists $window.horizontal]} {return}
    $window.horizontal set $first $last
    $window.header xview moveto $first
    if {$first == 0 && $last == 1} {
        grid remove $window.horizontal
    } else {
        grid $window.horizontal
    }
}

proc ::NetNavigator::FilterRows {rows mode} {
    if {$mode eq "all"} {return $rows}
    set matches {}
    foreach row $rows {
        if {[lindex $row 6] eq $mode} {lappend matches $row}
    }
    return $matches
}

proc ::NetNavigator::Refresh {} {
    variable window
    variable current
    variable results
    variable filter
    variable index
    set w $window
    foreach {origin allRows} $results break
    set rows [FilterRows $allRows $filter]
    set current [list $origin $rows]
    set index -1
    foreach {lib schematic page wireId net} $origin break
    set font [$w.rows cget -font]
    set titles {\u9875\u7801 \u9875\u9762 \u4F4D\u53F7/\u7C7B\u578B \u5F15\u811A \u5F15\u811A\u540D/\u7F51\u7EDC}
    set lines {}
    # Minimum column widths in font units keep short results readable.
    set unit [font measure $font 0]
    set col 0
    foreach minimum {6 15 11 7 0} {
        set widths($col) [expr {$minimum*$unit}]
        incr col
    }
    foreach row [linsert $rows 0 $titles] {
        set fields {}
        for {set col 0} {$col < 5} {incr col} {
            set value [string map [list "\n" " " "\t" " " "\r" " "] [lindex $row $col]]
            lappend fields $value
            set pixels [font measure $font $value]
            if {$pixels > $widths($col)} {set widths($col) $pixels}
        }
        lappend lines [join $fields "\t"]
    }
    set offset 0
    set tabs {}
    for {set col 0} {$col < 5} {incr col} {
        incr offset [expr {$widths($col) + [font measure $font "    "]}]
        lappend tabs $offset
    }
    $w.net configure -text "$net    \u00B7    [llength $rows] / [llength $allRows]"
    foreach section {header rows} {
        $w.$section configure -state normal -tabs $tabs
        $w.$section delete 1.0 end
    }
    $w.header insert end "[lindex $lines 0]\t"
    if {[llength $rows]} {
        $w.rows insert end "[join [lrange $lines 1 end] "\t\n"]\t"
        set hint "\u53CC\u51FB\u6216\u6309 Enter \u5B9A\u4F4D\uFF0C\u6309 Esc \u5173\u95ED"
    } else {
        set hint "\u5F53\u524D\u7F51\u7EDC\u6CA1\u6709\u6B64\u7C7B\u8FDE\u63A5\u70B9\uFF0C\u8BF7\u5207\u6362\u5230\u201C\u5168\u90E8\u201D\u3002"
    }
    $w.status configure -text $hint -fg #526175
    foreach section {header rows} {
        $w.$section configure -state disabled
        $w.$section xview moveto 0
    }
    $w.rows yview moveto 0
    if {[llength $rows]} {Select 0} else {focus $w.rows}
}

proc ::NetNavigator::Close {} {
    variable window
    variable lastGeometry
    variable currentArea
    if {[wm state $window] eq "normal"} {
        set lastGeometry [list $currentArea [winfo width $window] [winfo height $window] \
            [winfo x $window] [winfo y $window]]
    }
    destroy $window
}

# Query the owning frame, not the pointer (which may be on another display).
# The helper returns work-area edges in Capture's own DPI coordinate space.
proc ::NetNavigator::WorkArea {w} {
    set helper [file join $::OrCADWheel::Directory OrCADWheelZoom.exe]
    if {![catch {exec $helper --navigator-area [pid]} area] &&
        [regexp {^(-?[0-9]+) (-?[0-9]+) (-?[0-9]+) (-?[0-9]+)$} $area _ l t r b] &&
        $r-$l >= 240 && $b-$t >= 180} {
        return [list $l $t $r $b]
    }
    # Keep navigation usable with an older or unavailable helper.
    return [list 0 0 [winfo screenwidth $w] [winfo screenheight $w]]
}

proc ::NetNavigator::Clamp {n lo hi} {
    # Tcl 8.4 does not provide expr min/max.
    return [expr {$n < $lo ? $lo : ($n > $hi ? $hi : $n)}]
}

proc ::NetNavigator::Layout {area saved unit line base} {
    foreach {left top right bottom} $area break
    # Reserve non-client borders and the title bar in the same logical units.
    set maxW [expr {$right-$left-4*$unit}]
    set maxH [expr {$bottom-$top-8*$unit}]
    set minW [Clamp [expr {46*$unit}] 1 $maxW]
    set minH [Clamp [expr {$base+$line}] 1 $maxH]
    set width [Clamp [expr {80*$unit}] 1 [expr {($right-$left)*46/100}]]
    set height [Clamp [expr {$base+6*$line}] 1 [expr {($bottom-$top)*44/100}]]
    set reuse [expr {[lindex $saved 0] eq $area}]
    if {$reuse} {foreach {old width height x y} $saved break}
    set width [Clamp $width $minW $maxW]
    set height [Clamp $height $minH $maxH]
    set endX [expr {$left+$maxW-$width}]
    set endY [expr {$top+$maxH-$height}]
    if {!$reuse || $x < $left || $x > $endX+2*$unit || $y < $top || $y > $endY+4*$unit} {
        set x $endX
        set y $endY
    }
    # A bare minus is a Tk right/bottom offset. "+-700" is absolute -700.
    return [list $minW $minH ${width}x${height}+${x}+${y}]
}

proc ::NetNavigator::Place {w area} {
    variable currentArea
    variable lastGeometry
    set font [$w.rows cget -font]
    set unit [font measure $font 0]
    set line [expr {[font metrics $font -linespace]+8}]
    foreach {minW minH geometry} [Layout $area $lastGeometry $unit $line [winfo reqheight $w]] break
    wm minsize $w $minW $minH
    wm geometry $w $geometry
    set currentArea $area
}

proc ::NetNavigator::Build {w} {
    set font {{Microsoft YaHei UI} 10}
    toplevel $w -bg white
    wm withdraw $w
    if {[AdoptionEnabled] && [llength [info commands ::GetParent]] &&
        [llength [info commands ::SetAppWindowAsParent]]} {wm attributes $w -toolwindow 1}
    label $w.net -font {{Microsoft YaHei UI} 11 bold} -anchor w -pady 8 -padx 12 \
        -fg #1659a3 -bg white -width 1
    grid $w.net -row 0 -columnspan 2 -sticky ew
    frame $w.filters -bg white
    grid $w.filters -row 1 -columnspan 2 -sticky w -padx 10 -pady {0 6}
    foreach {mode caption} {all \u5168\u90E8 pins \u5668\u4EF6\u5F15\u811A network \u7F51\u7EDC} {
        radiobutton $w.filters.$mode -text $caption -value $mode -variable ::NetNavigator::filter \
            -indicatoron 0 -relief flat -borderwidth 0 -font $font -padx 12 -pady 3 \
            -bg #f3f5f8 -fg #193554 -selectcolor #cee4ff -activebackground #e0efff \
            -cursor hand2 -command ::NetNavigator::Refresh
        pack $w.filters.$mode -side left -padx 2
    }
    foreach {section line color} {header 2 #edf3fb rows 3 white} {
        text $w.$section -width 1 -height 1 -wrap none -font $font -bg $color -fg #202936 \
            -padx 12 -pady 4 -spacing1 4 -spacing3 4 -borderwidth 0 -highlightthickness 0 \
            -cursor arrow -exportselection 0
        # Disabled Text widgets still select characters on B1-Motion. Keep
        # only table, window and global bindings, plus Tk's native scrolling.
        bindtags $w.$section [list $w.$section $w all]
        grid $w.$section -row $line -column 0 -sticky nsew
    }
    $w.header configure -takefocus 0
    $w.rows tag configure chosen -background #dbeaff -foreground #093c79
    scrollbar $w.vertical -command [list $w.rows yview]
    scrollbar $w.horizontal -orient horizontal -command [list $w.rows xview]
    $w.rows configure -yscrollcommand [list $w.vertical set] -xscrollcommand ::NetNavigator::Scroll
    grid $w.vertical -row 3 -column 1 -sticky ns
    grid $w.horizontal -row 4 -column 0 -sticky ew
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 3 -weight 1
    label $w.status -anchor w -font $font -padx 12 -pady 6 -bg white -width 1
    grid $w.status -row 5 -columnspan 2 -sticky ew
    foreach event {<MouseWheel> <Shift-MouseWheel>} {
        bind $w.rows $event [bind Text $event]
    }
    bind $w.rows <Prior> {%W yview scroll -1 pages; break}
    bind $w.rows <Next> {%W yview scroll 1 pages; break}
    bind $w.rows <Button-1> {::NetNavigator::Click %x %y; break}
    bind $w.rows <Double-Button-1> {if {[::NetNavigator::Click %x %y]} {::NetNavigator::Jump}; break}
    bind $w.rows <Up> {::NetNavigator::Select [expr {$::NetNavigator::index-1}]; break}
    bind $w.rows <Down> {::NetNavigator::Select [expr {$::NetNavigator::index+1}]; break}
    bind $w.rows <Return> {::NetNavigator::Jump; break}
    bind $w <Escape> ::NetNavigator::Close
    wm protocol $w WM_DELETE_WINDOW ::NetNavigator::Close
    Refresh
    update idletasks
}

proc ::NetNavigator::Display {data} {
    variable results
    variable window
    variable filter
    variable currentArea
    set results $data
    set w $window
    set newWindow [expr {![winfo exists $w]}]
    if {$newWindow} {
        set filter all
        Build $w
    } else {
        Refresh
    }
    wm title $w "\u7F51\u7EDC\u5BFC\u822A  \u00B7  [lindex $data 0 1]"
    set area [WorkArea $w]
    if {$newWindow || $area ne $currentArea} {Place $w $area}
    if {[wm state $w] ne "normal"} {wm deiconify $w}
    if {$newWindow} {Attach $w}
    raise $w
    focus $w.rows
}

proc ::NetNavigator::Run {args} {
    variable window
    if {[catch {
        set wire [::SignalsNavigation::SelectedWire]
        set design [::DesignPinNetExport::Design]
        if {[$design DesignHasReusedSchematics]} {
            error "\u8BE5\u8BBE\u8BA1\u5305\u542B\u91CD\u590D\u4F7F\u7528\u7684\u5C42\u6B21\u539F\u7406\u56FE\uFF0C\u8BF7\u4F7F\u7528\u539F\u751F Signals \u5BFC\u822A\u3002"
        }
        set data [Query $wire]
        Display $data
    } message]} {
        puts "\u7F51\u7EDC\u5BFC\u822A\u6253\u5F00\u5931\u8D25\u3002$::errorInfo"
        catch {destroy $window}
        tk_messageBox -icon warning -type ok -title "\u7F51\u7EDC\u5BFC\u822A" -message "\u65E0\u6CD5\u6253\u5F00\u7F51\u7EDC\u5BFC\u822A\u3002\n$message"
    }
}
