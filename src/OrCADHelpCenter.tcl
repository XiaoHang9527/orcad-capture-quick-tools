# One modeless window for the shortcut reference, preferences and project links.
# Use classic Tk only (8.4 in Capture 16.6). Do not change global Tk bindings.
namespace eval ::QuickKeys {
    variable Font {{Microsoft YaHei UI} 10}
    variable Small {{Microsoft YaHei UI} 9}
    variable Bold {{Microsoft YaHei UI} 10 bold}
    variable KeyFont {{Segoe UI} 10 bold}
    variable Categories
    variable SearchTerms
    variable Names; variable Usage; variable EditMode
    variable Page
    variable Original
    variable Query
    variable Group
    variable Current
    variable Metrics
}

proc ::QuickKeys::Changed {} {
    variable Draft; variable Original
    return [expr {$Draft ne $Original}]
}
proc ::QuickKeys::Close {} {
    variable Window
    if {[Changed]} {
        set choice [tk_messageBox -parent $Window -type yesnocancel -icon question -default cancel \
            -title "\u5FEB\u6377\u952E\u5C1A\u672A\u4FDD\u5B58" -message "\u662F\u5426\u4FDD\u5B58\u4FEE\u6539\u540E\u7684\u5FEB\u6377\u952E\uFF1F\n\u9009\u62E9\u201C\u5426\u201D\u4F1A\u653E\u5F03\u672C\u6B21\u6539\u952E\uFF0C\u529F\u80FD\u5F00\u5173\u4FDD\u6301\u4E0D\u53D8\u3002"]
        if {$choice eq "yes"} {Commit; return}
        if {$choice ne "no"} {return}
    }
    destroy $Window
}
proc ::QuickKeys::Lookup {} {
    variable Base; variable Categories; variable SearchTerms; variable Names; variable Usage
    set groups [list "\u5168\u90E8\u5206\u7C7B"]
    foreach item [::OrCADQuickTools::Catalog] {
        foreach {id group label cmd} $item break
        if {$group eq ""} {
            set group [expr {$id eq "help" ? "\u5DE5\u5177\u5E2E\u52A9" : "\u7F51\u7EDC\u5BFC\u822A"}]
        }
        set tags($cmd) [list $group $label $id]
    }
    set i 0
    foreach row $Base {
        foreach {group label id} $tags([lindex $row 4]) break
        set Names($i) $label
        set Usage($i) [Guide $id [lindex $row 2]]
        set Categories($i) $group
        set SearchTerms($i) "$label $group $Usage($i) [lindex $row 2] [lindex $row 0]"
        if {[::QuickPick::Supports $id]} {append SearchTerms($i) " \u5DE5\u5177\u680F \u53CC\u51FB \u8FDE\u7EED\u64CD\u4F5C"}
        if {[lsearch -exact $groups $group] < 0} {lappend groups $group}
        incr i
    }
    return $groups
}
proc ::QuickKeys::Filter {args} {
    variable Window; variable Query; variable Group; variable Categories
    variable SearchTerms; variable Current; variable Draft; variable Editing
    set b $Window.view.rows
    variable EditMode
    if {$EditMode} {
        set fields {desc d k clear reset}
        $b.h1 configure -text "\u5F53\u524D\u751F\u6548" -anchor center
        $b.h2 configure -text "\u4E0B\u6B21\u542F\u52A8"
        grid $b.h3
        $Window.filters.edit configure -text "\u8FD4\u56DE\u901F\u67E5"
    } else {
        set fields {desc guide k}
        $b.h1 configure -text "\u4F7F\u7528\u8BF4\u660E" -anchor w
        $b.h2 configure -text "\u5FEB\u6377\u952E"
        grid remove $b.h3
        $Window.filters.edit configure -text "\u81EA\u5B9A\u4E49\u5FEB\u6377\u952E"
    }
    set needle [string tolower [string map {" " ""} [string trim $Query]]]
    set count 0
    for {set i 0} {$i < [llength $Draft]} {incr i} {
        set hay "$SearchTerms($i) [Label [lindex $Current $i 1]] [Label [lindex $Draft $i 1]]"
        set match [expr {($Group eq "\u5168\u90E8\u5206\u7C7B" || $Group eq $Categories($i)) &&
            ($needle eq "" || [string first $needle [string tolower [string map {" " ""} $hay]]] >= 0)}]
        foreach field {desc guide d k clear reset} {
            set show [expr {[lsearch -exact $fields $field] >= 0}]
            if {$match && $show} {grid $b.$field$i} else {grid remove $b.$field$i}
        }
        if {$match} {incr count}
    }
    if {$count} {
        grid remove $b.empty
    } else {
        grid $b.empty -row 1 -column 0 -columnspan 5 -sticky ew -pady 12
    }
    if {$needle eq "" && $Group eq "\u5168\u90E8\u5206\u7C7B"} {grid $b.order} else {grid remove $b.order}
    $Window.filters.count configure -text "$count / [llength $Draft]"
    $Window.view yview moveto 0
    if {$Editing >= 0} {Cancel}
}
proc ::QuickKeys::ClearFilter {} {
    variable Query; variable Group
    set Group "\u5168\u90E8\u5206\u7C7B"
    set Query ""
    Filter
}
proc ::QuickKeys::Synchronize {args} {
    variable Window
    foreach id {toolbar continuous wheel preview debug} {
        if {$id eq "continuous"} {
            set on $::QuickPick::DoubleEnabled
        } elseif {$id eq "debug"} {
            set on [::QuickLog::Debug]
        } else {
            set on [::OrCADQuickTools::Checked $id]
        }
        if {$on} {
            $Window.view.options.$id.switch configure -text "\u5DF2\u5F00\u542F" -bg #ddf4ea -fg #066649
        } else {
            $Window.view.options.$id.switch configure -text "\u5DF2\u5173\u95ED" -bg #ebeff4 -fg #475b73
        }
    }
}
proc ::QuickKeys::LogAction {cmd} {
    variable Window
    if {[catch {$cmd} result]} {
        set result "\u65E5\u5FD7\u64CD\u4F5C\u5931\u8D25\u3002$result"
    } elseif {$cmd eq "::QuickLog::Toggle"} {
        if {[::QuickLog::Debug]} {
            set result "\u5DF2\u5F00\u542F\u8C03\u8BD5\u65E5\u5FD7\u3002\u6392\u67E5\u7ED3\u675F\u540E\u8BF7\u5173\u95ED\uFF0C\u5206\u4EAB\u524D\u8BF7\u68C0\u67E5\u7F51\u7EDC\u540D\u7B49\u4FE1\u606F\u3002"
        } else {
            set result "\u5DF2\u5173\u95ED\u8C03\u8BD5\u65E5\u5FD7\u3002\u4EC5\u8BB0\u5F55\u8B66\u544A\u548C\u9519\u8BEF\u3002"
        }
    }
    Synchronize
    $Window.note.info configure -text $result
}
proc ::QuickKeys::ToggleOption {cmd} {
    if {$cmd eq "::QuickToolbar::Toggle"} {
        set ticket [::QuickToolbar::ToggleSettings $::QuickKeys::Window]
    } else {
        ::QuickToolsHelp::Invoke $cmd
    }
    Synchronize
    ::QuickMenu::Refresh
    if {[info exists ticket]} {::QuickPalette::KeepSettings $ticket}
}
proc ::QuickKeys::Watch {op} {
    trace $op ::QuickKeys::Query w ::QuickKeys::Filter
    foreach key {::QuickToolbar::Enabled ::QuickPick::DoubleEnabled ::OrCADWheel::Enabled ::PartPreview::Enabled} {
        trace $op $key w ::QuickKeys::Synchronize
    }
}

# A single canvas keeps the window size stable across tabs and text filters.
proc ::QuickKeys::Tab {page} {
    variable Window; variable Page; variable Editing; variable EditMode
    set w $Window
    if {$Editing >= 0} {Cancel}
    set Page $page
    foreach tab {keys options about} {
        if {$page eq $tab} {
            $w.tabs.$tab configure -bg #155ca2 -fg white
        } else {
            $w.tabs.$tab configure -bg #eaf0f7 -fg #254661
        }
    }
    set body $page
    if {$page eq "keys"} {set body rows}
    $w.view itemconfigure panel -window $w.view.$body
    $w.view yview moveto 0
    $w.view xview moveto 0
    foreach part {filters note} {
        foreach child [winfo children $w.$part] {
            if {$child eq "$w.$part.info"} {continue}
            if {$page eq "keys"} {grid $child} else {grid remove $child}
        }
        if {$page eq "keys"} {
            grid remove $w.$part.info
        } else {
            grid $w.$part.info -column 0 -row 0 -columnspan 6 -sticky we
        }
    }
    if {$page eq "options"} {
        Synchronize
        $w.filters.info configure -text "\u663E\u793A\u4E0E\u4EA4\u4E92"
        $w.note.info configure -text "\u5F00\u5173\u7ACB\u5373\u751F\u6548\u3002\u5207\u6362\u529F\u80FD\u4E0D\u4F1A\u4FEE\u6539\u5FEB\u6377\u952E\u3002"
    } elseif {$page eq "about"} {
        $w.filters.info configure -text "OrCAD Capture Quick Tools"
        ::QuickUpdate::Dismiss
        $w.note.info configure -text "\u81EA\u52A8\u68C0\u67E5\u53EA\u67E5\u8BE2\u516C\u5F00\u7248\u672C\u3002\u9009\u62E9\u201C\u4EC5\u4E0B\u8F7D\u201D\u4F1A\u4FDD\u5B58 ZIP \u6587\u4EF6\uFF0C\u4F9B\u624B\u52A8\u5B89\u88C5\u3002"
    }
    foreach id {imp exp reset} {
        if {$page eq "keys" && $EditMode} {grid $w.bar.$id} else {grid remove $w.bar.$id}
    }
    if {($page eq "keys" && $EditMode) || [Changed]} {grid $w.bar.save} else {grid remove $w.bar.save}
    focus $w
}
proc ::QuickKeys::EntryFocus {} {
    variable Window; variable Editing; variable Page
    if {$Editing >= 0} {return}
    if {$Page ne "keys"} {Tab keys}
    focus $Window.filters.query
    $Window.filters.query selection range 0 end
}
proc ::QuickKeys::Header {w pad gap} {
    variable Font; variable Bold; variable Small; variable Group
    frame $w.tabs -bg #eaf0f7 -padx $pad -pady $pad
    foreach {id name} {keys "\u5FEB\u6377\u64CD\u4F5C" options "\u529F\u80FD\u8BBE\u7F6E" about "\u5173\u4E8E\u4E0E\u66F4\u65B0"} {
        button $w.tabs.$id -text $name -font $Bold -bg #eaf0f7 -fg #254661 \
            -activebackground #d2e3f7 -activeforeground #114779 -bd 0 -highlightthickness 0 \
            -relief flat -padx $pad -pady [expr {2*$gap}] -cursor hand2 -command [list ::QuickKeys::Tab $id]
        pack $w.tabs.$id -side left -padx $gap
    }
    label $w.tabs.version -text "v$::QuickToolsHelp::ToolsVersion" -font $Font -bg #eaf0f7 -fg #4a647d
    pack $w.tabs.version -side right -padx $pad
    pack $w.tabs -side top -fill x
    set f $w.filters
    frame $f -bg white -padx $pad -pady $pad
    label $f.label -text "\u641C\u7D22" -font $Font -bg white -fg #364c64
    entry $f.query -font $Font -textvariable ::QuickKeys::Query -fg #102d45 -bg #f6f9fc \
        -relief flat -highlightthickness 1 -highlightbackground #b3c7da -highlightcolor #1970bf -width 12
    button $f.clear -text "\u6E05\u7A7A" -font $Small -bg white -fg #155ea4 -relief flat -bd 0 -cursor hand2 \
        -command ::QuickKeys::ClearFilter
    menubutton $f.group -textvariable ::QuickKeys::Group -font $Font -bg #eef4fc -fg #174e85 -bd 0 \
        -relief flat -indicatoron 1 -direction below -menu $f.group.list -padx $pad -cursor hand2
    menu $f.group.list -tearoff 0
    foreach category [Lookup] {
        $f.group.list add radiobutton -label $category -value $category -font $Font \
            -variable ::QuickKeys::Group -command ::QuickKeys::Filter
    }
    label $f.count -width 8 -font $Small -fg #52677c -bg white
    label $f.info -font $Bold -anchor w -bg white -fg #174e85
    button $f.edit -text "\u81EA\u5B9A\u4E49\u5FEB\u6377\u952E" -width 12 -font $Small -bg #155ca2 -fg white \
        -activebackground #104e8d -activeforeground white -bd 0 -relief flat -cursor hand2 \
        -command {::QuickKeys::Customize [expr {!$::QuickKeys::EditMode}]}
    grid $f.label $f.query $f.clear $f.group $f.count $f.edit -sticky news -padx $gap
    grid columnconfigure $f 1 -weight 1
    pack $f -side top -fill x
}
proc ::QuickKeys::Footer {w pad gap} {
    variable Font; variable Small
    frame $w.bar -bg #f1f4f8 -padx $pad -pady $pad
    foreach {id column label command} {
        imp 0 "\u5BFC\u5165" {::QuickKeys::Choose import}
        exp 1 "\u5BFC\u51FA" {::QuickKeys::Choose export}
        reset 2 "\u6062\u590D\u9ED8\u8BA4" ::QuickKeys::Defaults
        save 4 "\u4FDD\u5B58\u5FEB\u6377\u952E" ::QuickKeys::Commit
        cancel 5 "\u5173\u95ED" ::QuickKeys::Close
    } {
        button $w.bar.$id -text $label -command $command -font $Font -padx $pad -pady [expr {2*$gap}] \
            -bg white -fg #254361 -bd 0 -relief flat -highlightthickness 0 -cursor hand2
        grid $w.bar.$id -row 0 -column $column -padx $gap
    }
    grid columnconfigure $w.bar 3 -weight 1
    $w.bar.save configure -bg #135da4 -fg white -activebackground #174675 -activeforeground white
    pack $w.bar -side bottom -fill x
    frame $w.note -bg white -padx $pad
    foreach id {text info} {
        label $w.note.$id -font $Small -anchor w -justify left -height 2 -fg #325573 -bg white -width 1
    }
    grid $w.note.text -sticky ew
    grid columnconfigure $w.note 0 -weight 1
    pack $w.note -side bottom -fill x
}

# Keep short names independent of key assignments. The same rows can display
# usage guidance or the assignment controls without re-creating input widgets.
proc ::QuickKeys::Guide {id fallback} {
    switch -- $id {
        help       {return "\u67E5\u627E\u5FEB\u6377\u952E\u3001\u8C03\u6574\u8BBE\u7F6E\u6216\u68C0\u67E5\u66F4\u65B0"}
        ncadd      {return "\u7ED9\u6240\u9009\u5668\u4EF6\u7684 Value \u6DFB\u52A0\u524D\u7F00\u300CNC,\u300D"}
        ncremove   {return "\u79FB\u9664\u6240\u9009\u5668\u4EF6 Value \u5F00\u5934\u7684\u300CNC,\u300D"}
        offpage    {return "\u9009\u4E2D\u7B26\u53F7\u672C\u4F53\uFF0C\u5207\u6362\u8F93\u5165\u8F93\u51FA\u56FE\u5F62\u5E76\u4FDD\u7559\u540D\u79F0"}
        pins       {return "\u9009\u4E2D\u5668\u4EF6\uFF0C\u5BFC\u51FA\u5F15\u811A\u4E0E\u7F51\u7EDC\u5230 Excel"}
        allpins    {return "\u5BFC\u51FA\u5F53\u524D\u8BBE\u8BA1\u6240\u6709\u9875\u7684\u5F15\u811A\u4E0E\u7F51\u7EDC\u5230 Excel"}
        title      {return "\u7EDF\u4E00\u9879\u76EE\u540D\uFF0C\u6309\u5404\u9875\u9875\u540D\u66F4\u65B0\u6807\u9898"}
        page       {return "\u6309\u4F4D\u7F6E\u91CD\u7F16\u672C\u9875\uFF0C\u8DF3\u8FC7\u5176\u4ED6\u9875\u5DF2\u5360\u7528\u7684\u4F4D\u53F7"}
        allpages   {return "\u6309\u73B0\u6709\u9875\u7801\u5206\u914D\u53F7\u6BB5\uFF0C\u4E0D\u4FEE\u6539\u9875\u7801"}
        numbers    {return "\u6309\u9875\u540D\u6392\u5E8F\uFF0C\u66F4\u65B0\u9875\u7801\u548C\u603B\u9875\u6570"}
        accumulate {return "\u8DE8\u9875\u6846\u9009\u5E76\u5408\u5E76\u590D\u5236\u4F4D\u53F7\uFF0C\u518D\u6B21\u70B9\u51FB\u9000\u51FA"}
        fix        {return "\u9009\u4E2D\u65B0\u589E\u5668\u4EF6\uFF0C\u5C06\u4F4D\u53F7\u8C03\u6574\u5230\u672C\u9875\u53F7\u6BB5"}
        replace    {return "\u53EA\u590D\u5236\u672C\u6B21\u6846\u9009\u7684\u4F4D\u53F7\uFF0C\u518D\u6B21\u70B9\u51FB\u9000\u51FA"}
        locate     {return "\u8F93\u5165\u4F4D\u53F7\u6309 Enter \u67E5\u627E\uFF0CShift+Enter \u6362\u884C"}
        similar    {return "\u9009\u4E00\u4E2A\u5668\u4EF6\uFF0C\u6309\u53C2\u6570\u7EC4\u5408\u67E5\u627E\u540C\u7C7B\u5668\u4EF6"}
        refmap     {return "\u67E5\u770B\u672C\u6B21\u4F1A\u8BDD\u6700\u8FD1\u4E00\u6B21\u6210\u529F\u91CD\u6392\u7684\u660E\u7EC6\u548C\u6620\u5C04"}
        bom        {return "\u5BFC\u5165\u6216\u7C98\u8D34 BOM\uFF0C\u6838\u5BF9\u53C2\u6570\u3001\u67E5\u627E\u5DEE\u5F02\u5E76\u5B9A\u4F4D"}
        inspect    {return "\u67E5\u5355\u5F15\u811A\u7F51\u7EDC\u3001\u8DE8\u9875\u7B26\u548C\u8FD1\u4F3C\u7F51\u540D\uFF0C\u53EF\u5B9A\u4F4D\u5BFC\u51FA"}
        navigate   {return "\u9009\u5BFC\u7EBF\u3001\u8DE8\u9875\u7B26\u6216\u5F15\u811A\uFF0C\u641C\u7D22\u5E76\u8DF3\u8F6C\u8FDE\u63A5\u70B9"}
        signals    {return "\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\uFF0C\u9F20\u6807\u505C\u5728\u7EBF\u4E0A\u518D\u6309\u5FEB\u6377\u952E"}
        default    {return $fallback}
    }
}
proc ::QuickKeys::GuideNote {} {
    Note "\u6309 Ctrl+F \u641C\u7D22\uFF0C\u70B9\u51FB\u53F3\u4FA7\u5FEB\u6377\u952E\u53EF\u4FEE\u6539\u3002\n\u641C\u7D22\u201C\u5DE5\u5177\u680F\u201D\u53EF\u67E5\u770B\u652F\u6301\u5148\u70B9\u5DE5\u5177\u518D\u9009\u76EE\u6807\u7684\u64CD\u4F5C\u3002\u7528\u6CD5\u89C1\u201C\u529F\u80FD\u8BBE\u7F6E\u201D\u3002"
}
proc ::QuickKeys::Customize {edit} {
    variable Window; variable EditMode; variable Editing; variable Current; variable Draft
    if {$Editing >= 0} {Cancel}
    set offset [lindex [$Window.view yview] 0]
    set EditMode $edit
    Filter
    Paint
    Tab keys
    $Window.view yview moveto $offset
    if {$edit} {
        Note "\u70B9\u51FB\u84DD\u8272\u6309\u952E\u6846\u5F55\u5165\u65B0\u7EC4\u5408\u952E\u3002\u6A59\u8272\u8868\u793A\u4E0E\u5F53\u524D\u4E0D\u540C\uFF0C\u4FDD\u5B58\u5E76\u91CD\u542F Capture \u540E\u751F\u6548\u3002"
    } elseif {[Changed]} {
        Note "\u901F\u67E5\u663E\u793A\u5F53\u524D\u751F\u6548\u7684\u5FEB\u6377\u952E\u3002\u6539\u52A8\u8FD8\u672A\u4FDD\u5B58\uFF0C\u53EF\u8FD4\u56DE\u81EA\u5B9A\u4E49\u5FEB\u6377\u952E\u7EE7\u7EED\u4FEE\u6539\u3002"
    } elseif {$Current ne $Draft} {
        Note "\u6B64\u5904\u663E\u793A\u5F53\u524D\u751F\u6548\u7684\u5FEB\u6377\u952E\u3002\u5DF2\u4FDD\u5B58\u7684\u6539\u52A8\u5C06\u5728\u91CD\u542F Capture \u540E\u751F\u6548\u3002"
    } else {
        GuideNote
    }
}
proc ::QuickKeys::Rows {b pad gap} {
    variable Base; variable Current; variable Font; variable Small; variable KeyFont
    variable Names; variable Usage
    set col 0
    foreach name {"\u529F\u80FD" "\u4F7F\u7528\u8BF4\u660E" "\u5FEB\u6377\u952E" "\u64CD\u4F5C"} {
        label $b.h$col -text $name -font $Small -fg #415c77 -bg #eaf1f8 -pady [expr {2*$gap}] -padx $pad
        grid $b.h$col -row 0 -column $col -sticky news
        incr col
    }
    $b.h0 configure -anchor w
    grid $b.h3 -columnspan 2
    set i 0
    foreach row $Base {
        set bg [expr {$i%2 ? "#f4f8fc" : "#ffffff"}]
        label $b.desc$i -text $Names($i) -font $Font -bg $bg -fg #142f4c -anchor w -padx $pad
        label $b.guide$i -text $Usage($i) -font $Small -bg $bg -fg #425971 -padx $pad -anchor w
        label $b.d$i -text [Label [lindex $Current $i 1]] -font $KeyFont -bg $bg -fg #445d75 -padx $pad
        button $b.k$i -font $KeyFont -relief flat -width 16 -bd 0 -cursor hand2 -pady $gap \
            -highlightthickness 1 -highlightbackground $bg -highlightcolor #135da4 \
            -command [list ::QuickKeys::Start $i]
        bind $b.k$i <KeyPress> "[list ::QuickKeys::Press $i %K %s %k]; break"
        bind $b.k$i <Tab> {if {$::QuickKeys::Editing >= 0} {::QuickKeys::Cancel}; focus [tk_focusNext %W]; break}
        foreach {id label value} [list clear "\u53D6\u6D88\u7ED1\u5B9A" "" reset "\u6062\u590D" [lindex $row 1]] {
            button $b.$id$i -text $label -font $Small -relief flat -cursor hand2 -bd 0 \
                -bg $bg -fg #155ea4 -activebackground #e6effa -disabledforeground #97a5b0 \
                -padx $pad -pady $gap -command [list ::QuickKeys::Change $i $value]
        }
        grid $b.desc$i $b.d$i $b.k$i $b.clear$i $b.reset$i -row [expr {$i+1}] -sticky news
        grid $b.guide$i -row [expr {$i+1}] -column 1 -sticky news
        set active([lindex $row 4]) [lindex $Current $i 1]
        incr i
    }
    set order "\u540C\u65F6\u66F4\u65B0\u65F6\uFF0C\u5148\u91CD\u7F6E\u9875\u7801\uFF0C\u518D\u91CD\u6392\u5168\u90E8\u9875\u4F4D\u53F7"
    if {$active(::PageAutoAnnotate::RunPageNumbers) ne "" && $active(::PageAutoAnnotate::RunAll) ne ""} {
        append order "     $active(::PageAutoAnnotate::RunPageNumbers)  \u2192  $active(::PageAutoAnnotate::RunAll)"
    }
    label $b.order -text $order -font $Small -fg #215381 -bg #eaf4ff -padx $pad -pady [expr {2*$gap}] -anchor w
    grid $b.order -row [expr {$i+2}] -column 0 -columnspan 5 -sticky ew -pady $gap
    label $b.empty -text "\u6CA1\u6709\u5339\u914D\u7684\u64CD\u4F5C\uFF0C\u8BF7\u8C03\u6574\u5173\u952E\u8BCD\u6216\u5206\u7C7B\u3002" -fg #48627e -bg white -font $Font
    Paint
    # Measure both middle-column alternatives; keep the overall width stable.
    update idletasks
    foreach c {0 2} {
        grid columnconfigure $b $c -minsize [lindex [grid bbox $b $c 0] 2]
    }
    grid columnconfigure $b 1 -weight 1
}
proc ::QuickKeys::Options {p pad gap} {
    variable Font; variable Bold; variable Small
    set details(toolbar) "\u63A7\u5236\u6574\u680F\u663E\u9690\u3002\u70B9\u51FB\u4E0A\u65B9\u201C\u5DE5\u5177\u680F\u5E03\u5C40\u201D\u53EF\u9009\u62E9\u6309\u94AE\u548C\u8C03\u6574\u987A\u5E8F\u3002"
    set details(continuous) "\u53CC\u51FB\u5DE5\u5177\u56FE\u6807\u540E\u53EF\u4F9D\u6B21\u9009\u62E9\u76EE\u6807\u3002\u518D\u70B9\u8BE5\u56FE\u6807\u6216\u6309 Esc \u9000\u51FA\u3002"
    set details(wheel) "\u6EDA\u8F6E\u76F4\u63A5\u7F29\u653E\u7ED8\u56FE\u533A\uFF0C\u6309\u4F4F\u9F20\u6807\u53F3\u952E\u62D6\u52A8\u753B\u5E03\u3002"
    set details(preview) "\u5355\u51FB\u5668\u4EF6\u540E\uFF0C\u5728\u65E5\u5FD7\u7A97\u53E3\u67E5\u770B\u5668\u4EF6\u53C2\u6570\u3002"
    # Keep layout accessible without scrolling on short or scaled displays.
    frame $p.workspace -bg white
    pack [::QuickTable::Button $p.workspace.layout "\u5DE5\u5177\u680F\u5E03\u5C40" {::QuickWorkspace::Action layout} 1] -side left -padx $gap
    foreach {id text} {diagnostic "\u590D\u5236\u8BCA\u65AD" import "\u5BFC\u5165\u914D\u7F6E" export "\u5BFC\u51FA\u914D\u7F6E"} {
        pack [::QuickTable::Button $p.workspace.$id $text [list ::QuickWorkspace::Action $id]] -side right -padx $gap
    }
    pack $p.workspace -fill x -padx $pad -pady $pad
    # Double-click and diagnostic preferences are settings-only controls.
    set cards {}
    foreach item [::OrCADQuickTools::Catalog] {
        set id [lindex $item 0]
        if {[info exists details($id)]} {lappend cards $item}
        if {$id eq "toolbar"} {
            lappend cards [list continuous {} "\u53CC\u51FB\u5DE5\u5177\u680F\u56FE\u6807\u8FDE\u7EED\u64CD\u4F5C" ::QuickPick::ToggleDouble]
        }
    }
    set details(debug) "\u5F00\u542F\u540E\u53EF\u80FD\u8BB0\u5F55\u7F51\u7EDC\u540D\u3002\u4FDD\u7559 7 \u5929\uFF0C\u6700\u591A 5 MB\u3002"
    lappend cards [list debug {} "\u8C03\u8BD5\u65E5\u5FD7\uFF08\u8DE8\u7248\u672C\u5171\u4EAB\uFF09" ::QuickLog::Toggle]
    foreach item $cards {
        foreach {id group label cmd} $item break
        set card $p.$id
        frame $card -bg #f4f7fb -padx $pad -pady $pad
        label $card.title -text $label -font $Bold -anchor w -fg #153653 -bg #f4f7fb
        label $card.detail -text $details($id) -font $Small -anchor w -justify left -fg #455f77 -bg #f4f7fb
        button $card.switch -command [list ::QuickKeys::ToggleOption $cmd] -font $Font -width 9 \
            -cursor hand2 -bd 0 -relief flat -pady [expr {3*$gap}] -activebackground #dbeaff
        grid $card.title -row 0 -column 0 -sticky ew
        grid $card.detail -row 1 -column 0 -sticky ew -pady $gap
        if {$id eq "debug"} {
            $card.switch configure -command [list ::QuickKeys::LogAction $cmd]
            grid [::QuickTable::Button $card.clear "\u6E05\u7406\u672C\u5DE5\u5177\u65E5\u5FD7" {::QuickKeys::LogAction ::QuickLog::Clear}] \
                -row 0 -column 1 -rowspan 2 -padx $gap
        } elseif {$id eq "preview"} {
            grid [::QuickTable::Button $card.config "\u914D\u7F6E\u5C5E\u6027" ::PartPreview::OpenConfig] \
                -row 0 -column 1 -rowspan 2 -padx $gap
        }
        grid $card.switch -row 0 -column 2 -rowspan 2 -padx $pad
        grid columnconfigure $card 0 -weight 1
        pack $card -fill x -pady $gap -padx $pad
    }
    label $p.pickTitle -text "\u5DE5\u5177\u680F\u7528\u6CD5" -font $Bold -fg #174e85 -bg white -anchor w
    pack $p.pickTitle -fill x -padx $pad -pady $pad
    label $p.pickGuide -font $Small -fg #325573 -bg white -justify left -anchor w \
        -text "\u5355\u51FB\u56FE\u6807\uFF0C\u518D\u70B9\u9009\u6216\u6846\u9009\u76EE\u6807\u3002\u4E5F\u53EF\u4EE5\u5148\u9009\u76EE\u6807\u518D\u70B9\u56FE\u6807\u3002\n\u652F\u6301 NC \u6807\u8BB0\u3001\u8DE8\u9875\u7B26\u3001\u4FEE\u6B63\u4F4D\u53F7\u3001\u6240\u9009\u5F15\u811A\u8868\u3001\u540C\u7C7B\u5668\u4EF6\u548C\u7F51\u7EDC\u5BFC\u822A\u3002\n\n\u5BFC\u5165\u914D\u7F6E\u524D\u53EF\u9884\u89C8\u53D8\u66F4\u3002\u914D\u7F6E\u5305\u4E0D\u542B\u5668\u4EF6\u53C2\u6570\u6216\u516C\u53F8\u81EA\u5B9A\u4E49\u5B57\u6BB5\u3002"
    pack $p.pickGuide -fill x -padx $pad
    Synchronize
}
proc ::QuickKeys::About {p pad gap} {
    variable Font; variable Bold; variable Small
    ::QuickUpdate::Panel $p $pad $gap
    label $p.news -text "\u5728\u7EBF\u5347\u7EA7" -font $Bold -fg #173752 -bg white -anchor w
    pack $p.news -fill x -padx $pad -pady $pad
    label $p.notes -font $Font -fg #324d66 -bg white -justify left -anchor w \
        -text "\u53D1\u73B0\u65B0\u7248\u540E\uFF0C\u70B9\u51FB\u201C\u7ACB\u5373\u5347\u7EA7\u201D\u4E0B\u8F7D\u5E76\u9A8C\u8BC1\u7B7E\u540D\u3002\n\u5728\u5347\u7EA7\u7A97\u53E3\u9009\u62E9 Capture 16.6 \u6216 17.4\uFF0C\u786E\u8BA4\u540E\u4FDD\u5B58\u5DE5\u4F5C\u5E76\u9000\u51FA\u3002\n\u6240\u9009\u7248\u672C\u9000\u51FA\u540E\u624D\u4F1A\u5B89\u88C5\uFF0C\u91CD\u65B0\u6253\u5F00 Capture \u5373\u53EF\u4F7F\u7528\u3002"
    pack $p.notes -fill x -padx $pad
    label $p.manual -font $Small -fg #425971 -bg #f5f8fc -justify left -anchor w -padx $pad -pady $pad \
        -text "\u4FDD\u7559\u5DF2\u4FDD\u5B58\u7684\u5FEB\u6377\u952E\u3001\u5DE5\u5177\u680F\u8BBE\u7F6E\u548C\u4E2A\u4EBA\u914D\u7F6E\u3002\n\u5982\u679C\u624B\u52A8\u4FEE\u6539\u8FC7\u63D2\u4EF6\u811A\u672C\uFF0C\u8BF7\u5148\u5907\u4EFD\uFF0C\u5347\u7EA7\u7A0B\u5E8F\u4E0D\u4F1A\u76F4\u63A5\u8986\u76D6\u3002"
    pack $p.manual -fill x -padx $pad -pady $pad
    foreach site {github gitee} label {GitHub Gitee} url [list $::QuickToolsHelp::Repository $::QuickToolsHelp::Mirror] {
        frame $p.$site -bg #f4f7fb -padx $pad -pady $pad
        button $p.$site.visit -command [list ::QuickToolsHelp::OpenRepository $site] -text "\u8BBF\u95EE $label" \
            -cursor hand2 -font $Font -width 12 -relief flat -bd 0 -pady [expr {2*$gap}] \
            -fg white -bg #155ca2 -activebackground #103e70 -activeforeground white
        label $p.$site.url -text $url -anchor w -bg #f4f7fb -font $Small -fg #285880 -cursor hand2
        bind $p.$site.url <ButtonRelease-1> [list ::QuickToolsHelp::OpenRepository $site]
        pack $p.$site.visit -side right
        pack $p.$site.url -side left -fill x -expand 1
        pack $p.$site -fill x -padx $pad -pady $pad
    }
}
proc ::QuickKeys::Build {w} {
    variable Base; variable Draft; variable Editing; variable LastFile; variable Original
    variable Font; variable Query; variable Group; variable Page; variable Current; variable Metrics; variable EditMode
    set Base [::OrCADQuickTools::Defaults]
    set Current [::OrCADQuickTools::EffectiveActions]
    set LastFile [Snapshot]
    set Editing -1
    set Draft $Base
    set invalid [catch {set Draft [Apply $Base [Saved]]} reason]
    set Original $Draft
    set EditMode [expr {$invalid || [array size ::OrCADQuickTools::RejectedKeys] > 0}]
    set Query ""; set Group "\u5168\u90E8\u5206\u7C7B"; set Page keys
    set line [font metrics $Font -linespace]
    set pad [expr {$line < 12 ? 6 : $line/2}]
    set gap [expr {$line < 8 ? 1 : $line/8}]
    toplevel $w -bg white
    wm withdraw $w
    wm title $w "\u5E2E\u52A9\u4E0E\u8BBE\u7F6E  \u00B7  OrCAD Quick Tools"
    if {[winfo viewable .]} {wm transient $w .}
    Header $w $pad $gap
    Footer $w $pad $gap
    canvas $w.view -highlightthickness 0 -bg white -yscrollincrement $line
    foreach panel {rows options about} {frame $w.view.$panel -bg white}
    $w.view create window 0 0 -window $w.view.rows -anchor nw -tags panel
    Options $w.view.options $pad $gap
    About $w.view.about $pad $gap
    Rows $w.view.rows $pad $gap
    # Measure both presentations with all rows before applying the search.
    set initialMode $EditMode
    set width 0; set height 0
    foreach EditMode {1 0} {
        Filter
        Tab keys
        update idletasks
        foreach panel {rows options about} {
            set child $w.view.$panel
            if {[winfo reqwidth $child] > $width} {set width [winfo reqwidth $child]}
            if {[winfo reqheight $child] > $height} {set height [winfo reqheight $child]}
        }
    }
    set EditMode $initialMode
    Filter
    Tab keys
    if {$invalid} {
        Note "\u672C\u5730\u8BBE\u7F6E\u65E0\u6CD5\u8BFB\u53D6\uFF0C\u5DF2\u663E\u793A\u5B89\u88C5\u9ED8\u8BA4\u3002\u4FDD\u5B58\u5C06\u66FF\u6362\u635F\u574F\u7684\u8BBE\u7F6E\u3002" 1
    } elseif {[array size ::OrCADQuickTools::RejectedKeys]} {
        set failed {}
        foreach name [array names ::OrCADQuickTools::RejectedKeys] {
            lappend failed $::OrCADQuickTools::RejectedKeys($name)
        }
        Note "\u672C\u6B21\u542F\u52A8\u672A\u80FD\u6CE8\u518C [join $failed {, }]\u3002\u8BF7\u6539\u952E\u6216\u53D6\u6D88\u7ED1\u5B9A\u540E\u91CD\u542F\u3002" 1
    } elseif {$Draft ne $Current} {
        Note "\u5F53\u524D\u663E\u793A\u5DF2\u751F\u6548\u7684\u5FEB\u6377\u952E\u3002\u70B9\u51FB\u201C\u81EA\u5B9A\u4E49\u5FEB\u6377\u952E\u201D\u67E5\u770B\u91CD\u542F\u540E\u751F\u6548\u7684\u6539\u52A8\u3002"
    } else {
        GuideNote
    }
    bind $w <Escape> {::QuickKeys::Cancel}
    # Another Capture version may have changed the shared diagnostic setting.
    bind $w <Activate> {if {"%W" eq "$::QuickKeys::Window" && $::QuickKeys::Page eq "options"} {::QuickKeys::Synchronize}}
    bind $w <Control-f> {::QuickKeys::EntryFocus; break}
    bind $w <Return> {if {[winfo class %W] eq "Button"} {%W invoke; break}}
    bind $w.filters.query <Escape> {::QuickKeys::ClearFilter; focus $::QuickKeys::Window; break}
    wm protocol $w WM_DELETE_WINDOW ::QuickKeys::Close
    wm resizable $w 0 0
    update idletasks
    set Metrics [list $width $height]
    $w.view itemconfigure panel -width $width
    foreach part {filters note} {
        set h [winfo reqheight $w.$part]
        $w.$part configure -height $h -width 1
        grid propagate $w.$part 0
    }
    bind $w <Destroy> {if {"%W" eq "$::QuickKeys::Window"} {::QuickKeys::Watch vdelete}}
    Watch variable
    Place $w
}
proc ::QuickKeys::Place {w} {
    variable Metrics
    set area [::QuickDialogs::Area $w]
    set line [$w.view cget -yscrollincrement]
    set wrap [expr {[lindex $area 2]-[lindex $area 0]-6*$line}]
    if {$wrap > [lindex $Metrics 0]-2*$line} {set wrap [expr {[lindex $Metrics 0]-2*$line}]}
    if {$wrap < 120} {set wrap 120}
    foreach id {text info} {$w.note.$id configure -wraplength $wrap}
    ::QuickDialogs::Fit $w $w.view.rows $area $line [list $w.tabs $w.filters $w.bar $w.note] $Metrics
}
proc ::QuickKeys::Open {page} {
    variable Window
    ::QuickPalette::EnsureTk
    if {![winfo exists $Window]} {
        if {[catch {Build $Window} message]} {
            set details $::errorInfo
            catch {destroy $Window}
            error $message $details
        }
    } else {
        Place $Window
    }
    Tab $page
    wm deiconify $Window
    raise $Window
    focus $Window
}
proc ::QuickKeys::Show {args} {
    if {[catch {Open options} reason]} {::OrCADQuickTools::Log "\u529F\u80FD\u8BBE\u7F6E\u65E0\u6CD5\u6253\u5F00\u3002$reason"}
}
