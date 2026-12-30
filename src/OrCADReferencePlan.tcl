# The plan view and last successful receipt contain plain strings only. The
# separate equality proof is local to one Reannotate operation and never saved.
namespace eval ::QuickRefPlan {
    variable w .oqtRefPlan
    variable last {}
    variable rows {}
    variable mode all
    variable query ""
    variable accepted 0
    variable reportTitle ""
}
proc ::QuickRefPlan::Describe {plan groupsName reserved retained {writesName ""}} {
    upvar 1 $groupsName groups
    # A package can span several sheets. Only members marked Change in the
    # preview belong in the write and rollback journal, even for a shared base.
    if {$writesName ne ""} {upvar 1 $writesName writes}
    set rows {}; set changed {}; set units 0
    foreach item $plan {
        foreach {key old new prefix anchor anchorName} $item break
        set parts $groups($key)
        set count [llength $parts]
        set change 0
        foreach record $parts {
            foreach {part page name x y pageObject occ instance occurrence unitInfo} $record break
            set instanceTo [::PageAutoAnnotate::ReferenceTarget $new $instance]
            set effective $instance; set future $instanceTo
            set note ""; set multi [expr {$count>1 || [llength $unitInfo]}]
            if {$multi} {
                set note "\u540C\u5C01\u88C5 $count \u4E2A\u5355\u5143"
                if {[lindex $unitInfo 2] ne ""} {append note " \u00B7 \u5355\u5143 [lindex $unitInfo 2]"}
            }
            if {$page ne $anchor} {append note " \u00B7 \u8DDF\u968F\u7B2C $anchor \u9875"}
            if {$occurrence ne ""} {
                set effective $occurrence
                set future [::PageAutoAnnotate::ReferenceTarget $new $occurrence]
                if {$occurrence ne $instance || $instanceTo ne $future} {
                    append note " \u00B7 \u5668\u4EF6\u5B9E\u4F8B $instance \u2192 $instanceTo"
                }
            }
            set state same; set label "\u4E0D\u53D8"
            if {![string equal -nocase $instance $instanceTo] || ![string equal -nocase $effective $future]} {
                set state change; set label "\u53D8\u66F4"; set change 1; incr units
                if {$writesName ne ""} {lappend writes($key) $record}
            }
            lappend rows [list $state $multi [list $label $page $name $effective $future [string trimleft $note " \u00B7"]]]
        }
        if {$change} {lappend changed $item}
    }
    foreach entry $reserved {
        foreach {page ref pages} $entry break
        lappend rows [list skip 0 [list "\u8DF3\u8FC7\u5360\u7528" $page "" $ref "" "\u5DF2\u7531[join $pages "\u3001"]\u5360\u7528"]]
    }
    foreach entry $retained {
        foreach {page name ref reason} $entry break
        lappend rows [list skip 0 [list "\u4FDD\u7559\u539F\u53F7" $page $name $ref $ref $reason]]
    }
    return [list $rows $changed $units]
}
proc ::QuickRefPlan::Seal {mode design page plan groupsName pageNumbersName reserved retained stats} {
    upvar 1 $groupsName groups $pageNumbersName numbers
    set records {}; set pages {}
    foreach key [lsort [array names groups]] {lappend records [list $key [lsort $groups($key)]]}
    foreach no [lsort [array names numbers]] {lappend pages [list $no [lsort $numbers($no)]]}
    return [list $mode $design $page $plan $records $pages $reserved $retained $stats]
}
proc ::QuickRefPlan::Filter {rows mode query} {
    set query [string tolower [string trim $query]]
    set output {}
    foreach row $rows {
        foreach {state multi fields} $row break
        if {$mode eq "multi"} {
            if {!$multi} {continue}
        } elseif {$mode ne "all" && $state ne $mode} {continue}
        if {$query ne "" && [string first $query [string tolower [join $fields " "]]]<0} {continue}
        lappend output $fields
    }
    return $output
}
proc ::QuickRefPlan::Refresh {args} {
    variable w; variable rows; variable mode; variable query
    if {![winfo exists $w.table]} {return}
    set cells [Filter $rows $mode $query]
    ::QuickTable::SetRows $w.table $cells
    $w.top.options.count configure -text "[llength $cells] / [llength $rows]"
    if {![llength $cells]} {::QuickTable::Status $w "\u5F53\u524D\u7B5B\u9009\u6761\u4EF6\u4E0B\u6CA1\u6709\u9879\u76EE\u3002"}
}
proc ::QuickRefPlan::Detail {i} {
    variable w
    set row [lindex $::QuickTable::data($w.table,rows) $i]
    set text "[lindex $row 0]   [lindex $row 2]  [lindex $row 3]"
    if {[lindex $row 4] ne ""} {append text " \u2192 [lindex $row 4]"}
    ::QuickTable::Status $w "$text    [lindex $row end]"
}
proc ::QuickRefPlan::Export {} {
    variable w; variable rows; variable reportTitle
    set headings [list "\u72B6\u6001" "\u9875\u7801" "\u9875\u9762" "\u539F\u4F4D\u53F7" "\u76EE\u6807\u4F4D\u53F7" "\u8BF4\u660E"]
    if {[catch {set path [::QuickReports::Save $w RefMap $reportTitle $headings [Filter $rows all ""]]} why]} {
        ::QuickTable::Status $w $why 1
    } elseif {$path ne ""} {::QuickTable::Status $w "\u5DF2\u5BFC\u51FA\u5B8C\u6574\u6620\u5C04\u3002$path"}
}
proc ::QuickRefPlan::Dismiss {choice} {
    variable accepted; variable w
    if {$choice && [winfo exists $w.bar.apply] && [$w.bar.apply cget -state] eq "normal"} {set accepted 1}
    destroy $w
}
proc ::QuickRefPlan::Show {title summary warning data canApply {receipt 0}} {
    variable w; variable rows; variable mode; variable query; variable accepted; variable reportTitle
    ::QuickPalette::EnsureTk
    if {[winfo exists $w]} {raise $w; return cancel}
    set accepted 0; set rows $data; set reportTitle $title; set mode all; set query ""
    ::QuickTable::Window $w $title
    set t $w.top
    pack [::QuickTable::Label $t.heading $summary 1] -fill x
    frame $t.options -bg white
    pack $t.options -fill x -pady 7
    foreach {key label} [list all "\u5168\u90E8" change "\u53D8\u66F4" multi "\u591A\u5355\u5143" skip "\u8DF3\u8FC7\u4E0E\u4FDD\u7559"] {
        radiobutton $t.options.$key -text $label -value $key -variable ::QuickRefPlan::mode -indicatoron 0 \
            -relief flat -bd 0 -font $::QuickTable::face -bg #f1f5fa -fg #15395e -selectcolor #cfe6ff \
            -padx 9 -pady 5 -cursor hand2 -command ::QuickRefPlan::Refresh
        pack $t.options.$key -side left -padx 1
    }
    pack [::QuickTable::Label $t.options.label "\u641C\u7D22"] -side left -padx 6
    entry $t.options.input -textvariable ::QuickRefPlan::query -width 10 -font $::QuickTable::face \
        -relief flat -highlightthickness 1 -highlightcolor #166ab7 -highlightbackground #b5c7db
    pack $t.options.input -side left -expand 1 -fill both
    pack [::QuickTable::Label $t.options.count ""] -side right -padx 6
    label $t.warning -text $warning -fg #84511a -bg #fff6e4 -anchor w -justify left \
        -font $::QuickTable::face -padx 8 -pady 5 -width 1
    bind $t.warning <Configure> {if {%w > 30} {%W configure -wraplength [expr {%w-20}]}}
    pack $t.warning -fill x
    set cols [list [list "\u72B6\u6001" 12] [list "\u9875\u7801" 7] [list "\u9875\u9762" 18 2] [list "\u539F\u4F4D\u53F7" 14 1] \
        [list "\u76EE\u6807\u4F4D\u53F7" 14 1] [list "\u8BF4\u660E" 24 3]]
    ::QuickTable::Create $w.table $cols "" ::QuickRefPlan::Detail
    ::QuickTable::Tints $w.table [list "\u53D8\u66F4" #145fb0 "\u8DF3\u8FC7\u5360\u7528" #a14016 "\u4FDD\u7559\u539F\u53F7" #89590b "\u4E0D\u53D8" #536778]
    pack $w.table -fill both -expand 1 -padx 12
    pack [::QuickTable::Button $w.bar.export "\u5BFC\u51FA\u5B8C\u6574\u6620\u5C04" ::QuickRefPlan::Export] -side left -padx 2
    set close "\u53D6\u6D88"
    if {$receipt} {set close "\u5173\u95ED"}
    pack [::QuickTable::Button $w.bar.cancel $close {::QuickRefPlan::Dismiss 0}] -side right -padx 3
    if {!$receipt} {
        pack [::QuickTable::Button $w.bar.apply "\u786E\u8BA4\u5168\u90E8\u53D8\u66F4" {::QuickRefPlan::Dismiss 1} 1] -side right -padx 3
        if {!$canApply} {$w.bar.apply configure -state disabled}
    }
    wm protocol $w WM_DELETE_WINDOW {::QuickRefPlan::Dismiss 0}
    bind $w <Escape> {::QuickRefPlan::Dismiss 0; break}
    bind $w <Control-f> [list focus $t.options.input]
    set previous [grab current $w]
    set policy ""
    if {$previous ne ""} {set policy [grab status $previous]}
    trace add variable ::QuickRefPlan::query write ::QuickRefPlan::Refresh
    set failed [catch {
        Refresh
        ::QuickTable::Show $w 105 31 center 1
        grab set $w
        focus $w.bar.cancel
        tkwait window $w
    } why]
    catch {trace remove variable ::QuickRefPlan::query write ::QuickRefPlan::Refresh}
    catch {destroy $w}
    if {$previous ne "" && [winfo exists $previous]} {
        if {$policy eq "global"} {catch {grab set -global $previous}} else {catch {grab set $previous}}
    }
    set rows {}
    if {$failed} {error "\u65E0\u6CD5\u5B8C\u6574\u663E\u793A\u4F4D\u53F7\u6620\u5C04\uFF0C\u672A\u6267\u884C\u64CD\u4F5C\u3002$why"}
    if {$accepted && !$receipt} {return ok}
    return cancel
}
proc ::QuickRefPlan::Confirm {summary warning rows canApply nativeSummary} {
    if {[catch {Show "\u91CD\u6392\u4F4D\u53F7 \u00B7 \u4FEE\u6539\u524D\u9884\u89C8" $summary "$warning\n\u8BF7\u5148\u5907\u4EFD\u3002\u7B5B\u9009\u53EA\u5F71\u54CD\u67E5\u770B\uFF0C\u786E\u8BA4\u4F1A\u5904\u7406\u5168\u90E8\u53D8\u66F4\u3002" $rows $canApply} reply]} {
        ::OrCADQuickTools::Log "\u9884\u89C8\u65E0\u6CD5\u6253\u5F00\u3002$nativeSummary"
        error $reply
    }
    return $reply
}
proc ::QuickRefPlan::Remember {design summary rows} {
    variable last
    set last [list $design $summary [clock format [clock seconds] -format "%Y-%m-%d %H:%M:%S"] $rows]
}
proc ::QuickRefPlan::OpenLast {args} {
    variable last
    if {![llength $last] || [::TitleBlockSync::GetActiveDesign] ne [lindex $last 0]} {
        ::QuickDialogs::Native tk_messageBox -type ok -icon info -title "\u6700\u8FD1\u4F4D\u53F7\u91CD\u6392" \
            -message "\u672C\u6B21\u4F1A\u8BDD\u8FD8\u6CA1\u6709\u5F53\u524D\u8BBE\u8BA1\u7684\u6210\u529F\u91CD\u6392\u8BB0\u5F55\u3002"
        return
    }
    foreach {owner summary timestamp rows} $last break
    Show "\u4F4D\u53F7\u91CD\u6392\u8BB0\u5F55 \u00B7 $timestamp" $summary "\u4EC5\u8BB0\u5F55\u4E0A\u6B21\u56DE\u8BFB\u6210\u529F\u7684\u7ED3\u679C\u3002\u540E\u7EED\u7F16\u8F91\u548C\u4FDD\u5B58\u72B6\u6001\u672A\u8BA1\u5165\u3002" $rows 0 1
}
