# Data-only preferences. Imported files cannot choose a destination or a Tcl command.
namespace eval ::QuickWorkspace {
    variable Preference [::QuickPreferences::Path toolbar.layout]
    variable Window .oqtLayout
    variable Draft
    variable Original
    variable flags {toolbar continuous wheel preview updates}
}
proc ::QuickWorkspace::Defaults {} {
    set rows {}
    foreach id {help ncadd ncremove offpage pins allpins title page allpages numbers fix navigate locate similar replace accumulate settings} {
        lappend rows [list $id 1]
    }
    foreach id {inspect refmap bom} {lappend rows [list $id 0]}
    return $rows
}
proc ::QuickWorkspace::Normalize {rows} {
    set known [Defaults]
    foreach row $known {set ok([lindex $row 0]) 1}
    set count 0; set result {}
    foreach row $rows {
        foreach {id on} $row break
        if {[llength $row]!=2 || ![info exists ok($id)] || [info exists seen($id)] || ($on ne "0" && $on ne "1")} {
            error "\u5DE5\u5177\u680F\u65B9\u6848\u4E2D\u5B58\u5728\u672A\u77E5\u6309\u94AE\u3001\u91CD\u590D\u9879\u6216\u65E0\u6548\u72B6\u6001\u3002"
        }
        set seen($id) 1
        incr count $on
        lappend result [list $id $on]
    }
    if {!$count} {error "\u8BF7\u81F3\u5C11\u4FDD\u7559\u4E00\u4E2A\u5DE5\u5177\u6309\u94AE\u3002\u6574\u680F\u663E\u9690\u53EF\u5728\u529F\u80FD\u8BBE\u7F6E\u4E2D\u5207\u6362\u3002"}
    # Preserve order and append buttons introduced after this scheme was saved.
    foreach row $known {
        set id [lindex $row 0]
        if {![info exists seen($id)]} {lappend result [list $id 0]}
    }
    return $result
}
proc ::QuickWorkspace::Snapshot {path} {
    if {$path eq ""} {error "\u627E\u4E0D\u5230\u7528\u6237\u914D\u7F6E\u76EE\u5F55\u3002"}
    if {![file exists $path]} {return [list absent]}
    if {![file isfile $path]} {error "\u914D\u7F6E\u6587\u4EF6\u8DEF\u5F84\u5F02\u5E38\u3002"}
    return [list exists [::QuickPreferences::Read $path]]
}
proc ::QuickWorkspace::Layout {state} {
    if {[lindex $state 0] eq "absent"} {return [Defaults]}
    set data [lindex $state 1]
    if {[llength $data]!=2 || [lindex $data 0] ne "OrCADQuickTools-Layout-1"} {error "\u65E0\u6548\u7684\u5DE5\u5177\u680F\u914D\u7F6E\u3002"}
    return [Normalize [lindex $data 1]]
}
proc ::QuickWorkspace::IDs {rows} {
    set result {}
    foreach row $rows {if {[lindex $row 1]} {lappend result [lindex $row 0]}}
    return $result
}
proc ::QuickWorkspace::Visible {} {
    variable Preference
    if {[catch {set layout [Layout [Snapshot $Preference]]}]} {
        puts "\u5DE5\u5177\u680F\u914D\u7F6E\u4E0D\u53EF\u7528\uFF0C\u672C\u6B21\u4F7F\u7528\u9ED8\u8BA4\u5E03\u5C40\u3002"
        set layout [Defaults]
    }
    return [IDs $layout]
}
proc ::QuickWorkspace::Open {} {
    variable Window; variable Draft; variable Original; variable Preference
    set w $Window
    if {[winfo exists $w]} {wm deiconify $w; raise $w; return}
    set Original [Snapshot $Preference]
    set invalid [catch {set Draft [Layout $Original]}]
    if {$invalid} {set Draft [Defaults]}
    ::QuickTable::Window $w "\u5DE5\u5177\u680F\u5E03\u5C40"
    if {[winfo exists $::QuickKeys::Window]} {wm transient $w $::QuickKeys::Window}
    pack [::QuickTable::Label $w.top.heading "\u52FE\u9009\u8981\u663E\u793A\u7684\u6309\u94AE" 1] -side left
    foreach {id name op} {down "\u4E0B\u79FB" 1 up "\u4E0A\u79FB" -1 toggle "\u663E\u793A / \u9690\u85CF" 0} {
        pack [::QuickTable::Button $w.top.$id $name [list ::QuickWorkspace::Move $op]] -side right -padx 3
    }
    pack [::QuickTable::Button $w.bar.reset "\u6062\u590D\u9ED8\u8BA4" ::QuickWorkspace::Reset] -side left
    pack [::QuickTable::Button $w.bar.save "\u4FDD\u5B58\u5E03\u5C40" ::QuickWorkspace::Commit 1] -side right
    pack [::QuickTable::Button $w.bar.cancel "\u53D6\u6D88" [list destroy $w]] -side right -padx 5
    set cols [list [list "\u663E\u793A" 7] [list "\u5DE5\u5177\u6309\u94AE" 24 1] [list "\u5F53\u524D\u5FEB\u6377\u952E" 18]]
    pack [::QuickTable::Create $w.table $cols ::QuickWorkspace::Flip] -expand 1 -fill both
    ::QuickTable::CheckColumn $w.table "\u663E\u793A"
    bind $w.table.body <space> {::QuickWorkspace::Move 0; break}
    bind $w.table.body <Alt-Up> {::QuickWorkspace::Move -1; break}
    bind $w.table.body <Alt-Down> {::QuickWorkspace::Move 1; break}
    Paint 0
    if {$invalid} {::QuickTable::Status $w "\u5E03\u5C40\u6587\u4EF6\u65E0\u6548\u3002\u4FDD\u5B58\u5C06\u7528\u65B0\u5E03\u5C40\u66FF\u6362\u539F\u8BBE\u7F6E\u3002" 1}
    ::QuickTable::Show $w 64 29 center 1
    focus $w.table.body
}
proc ::QuickWorkspace::Paint {at} {
    variable Window; variable Draft
    set w $Window; set rows {}; set n 0
    foreach item [::OrCADQuickTools::EffectiveActions] {set keys([lindex $item 4]) [lindex $item 1]}
    foreach item [::OrCADQuickTools::Catalog] {
        set labels([lindex $item 0]) [lindex $item 2]
        set cmd([lindex $item 0]) [lindex $item 3]
    }
    foreach row $Draft {
        foreach {id on} $row break
        set key ""
        if {[info exists keys($cmd($id))]} {set key $keys($cmd($id))}
        incr n $on
        lappend rows [list [expr {$on ? "\u663E\u793A" : "\u9690\u85CF"}] $labels($id) $key]
    }
    ::QuickTable::SetCheckRows $w.table $rows $at
    if {$::QuickToolbar::State eq "loaded"} {
        set hint "\u91CD\u542F Capture \u540E\u66F4\u65B0\u539F\u751F\u680F"
    } elseif {!$::QuickToolbar::Enabled} {
        set hint "\u5DE5\u5177\u680F\u5DF2\u5173\u95ED"
    } elseif {$::QuickToolbar::State eq "palette"} {
        set hint "\u4FDD\u5B58\u540E\u5237\u65B0\u6D6E\u52A8\u680F"
    } else {
        set hint "\u4FDD\u5B58\u540E\u5E94\u7528\u5E03\u5C40"
    }
    ::QuickTable::Status $w "\u5DF2\u9009 $n / [llength $rows]    $hint\uFF0C\u9690\u85CF\u6309\u94AE\u4E0D\u5F71\u54CD\u5FEB\u6377\u952E\u3002"
}
proc ::QuickWorkspace::Flip {i} {
    variable Draft
    if {$i<0 || $i>=[llength $Draft]} {return}
    lset Draft $i 1 [expr {![lindex $Draft $i 1]}]
    Paint $i
}
proc ::QuickWorkspace::Move {by} {
    variable Window; variable Draft
    set i [::QuickTable::Index $Window.table]
    if {!$by} {Flip $i; return}
    set j [expr {$i+$by}]
    if {$i<0 || $j<0 || $j>=[llength $Draft]} {return}
    set tmp [lindex $Draft $i]
    lset Draft $i [lindex $Draft $j]; lset Draft $j $tmp
    Paint $j
}
proc ::QuickWorkspace::Reset {} {variable Draft; set Draft [Defaults]; Paint 0}
proc ::QuickWorkspace::Commit {} {
    variable Window; variable Draft; variable Original; variable Preference
    if {[catch {
        set data [list OrCADQuickTools-Layout-1 [Normalize $Draft]]
        if {[Snapshot $Preference] ne $Original} {error "\u5E03\u5C40\u5DF2\u5728\u522B\u5904\u53D8\u66F4\uFF0C\u8BF7\u5173\u95ED\u540E\u91CD\u65B0\u6253\u5F00\u3002"}
        ::QuickPreferences::Write $Preference $data
    } reason]} {::QuickTable::Status $Window $reason 1; return}
    set state $::QuickToolbar::State
    set msg "\u5E03\u5C40\u5DF2\u4FDD\u5B58\u3002"
    if {$state eq "loaded"} {append msg "\u91CD\u542F Capture \u540E\u66F4\u65B0\u539F\u751F\u680F\u3002"}
    if {$state eq "palette"} {
        ::QuickPick::Cancel
        set area $::QuickPalette::Area
        set ::QuickPalette::Area {}
        if {$::QuickToolbar::Enabled && [::QuickPalette::Visible]} {
            if {[catch {::QuickPalette::Show $area}]} {
                set ::QuickToolbar::State failed
                catch {::QuickPalette::Hide}
                append msg "\u6D6E\u52A8\u680F\u672A\u80FD\u5237\u65B0\uFF0C\u8BF7\u91CD\u65B0\u6253\u5F00\u5DE5\u5177\u680F\u3002"
            }
        }
    }
    destroy $Window
    set w $::QuickKeys::Window
    if {[winfo exists $w.note.info]} {raise $w; focus $w; $w.note.info configure -text $msg}
}
# The version-specific shortcut file and layout are separate from both legacy
# shared boolean preferences. No paths, library identifiers or part fields travel.
proc ::QuickWorkspace::Paths {} {
    variable Preference
    return [list keys $::QuickKeys::Preference layout $Preference toolbar $::QuickToolbar::Preference \
        continuous $::QuickPick::Preference wheel $::OrCADWheel::Preference \
        preview $::PartPreview::Preference updates $::QuickUpdate::Preference]
}
proc ::QuickWorkspace::SnapshotAll {} {
    set result {}
    foreach {name path} [Paths] {lappend result $name [Snapshot $path]}
    return $result
}
proc ::QuickWorkspace::ReadFlag {state} {
    if {[lindex $state 0] eq "absent"} {return 1}
    set value [string trim [lindex $state 1]]
    if {$value ne "0" && $value ne "1"} {error "\u5F00\u5173\u914D\u7F6E\u5F02\u5E38\uFF0C\u8BF7\u68C0\u67E5\u5E76\u91CD\u65B0\u4FDD\u5B58\u3002"}
    return $value
}
proc ::QuickWorkspace::FromSnapshot {all} {
    variable flags; array set st $all
    set overrides {}
    if {[lindex $st(keys) 0] eq "exists"} {set overrides [::QuickKeys::Decode [lindex $st(keys) 1]]}
    set records [::QuickKeys::Apply [::OrCADQuickTools::Defaults] $overrides]
    set states {}
    foreach name $flags {lappend states $name [ReadFlag $st($name)]}
    return [list OrCADQuickTools-Workspace-1 [::QuickKeys::ChangeList $records 1] [Layout $st(layout)] $states]
}
proc ::QuickWorkspace::Encode {} {return [FromSnapshot [SnapshotAll]]}
proc ::QuickWorkspace::Decode {data} {
    variable flags
    if {[string length $data]>65536 || [llength $data]!=4 || [lindex $data 0] ne "OrCADQuickTools-Workspace-1"} {
        error "\u8BF7\u9009\u62E9\u6709\u6548\u7684 Quick Tools \u914D\u7F6E\u5305\u3002"
    }
    set keys [lindex $data 1]
    if {![llength $keys]} {error "\u5FEB\u6377\u952E\u6570\u636E\u7F3A\u5931\u3002"}
    set rows [::QuickKeys::Apply [::OrCADQuickTools::Defaults] $keys]
    set layout [Normalize [lindex $data 2]]
    set toggles [lindex $data 3]
    if {[llength $toggles] != 2*[llength $flags]} {error "\u5F00\u5173\u8BB0\u5F55\u4E0D\u5B8C\u6574\u3002"}
    foreach {name value} $toggles {
        if {[lsearch -exact $flags $name]<0 || [info exists seen($name)] || ($value ne "1" && $value ne "0")} {
            error "\u5F00\u5173\u914D\u7F6E\u4E2D\u5B58\u5728\u91CD\u590D\u9879\u6216\u65E0\u6548\u6570\u636E\u3002"
        }
        set seen($name) $value
    }
    set result {}
    foreach name $flags {lappend result $name $seen($name)}
    return [list OrCADQuickTools-Workspace-1 [::QuickKeys::ChangeList $rows 1] $layout $result]
}
proc ::QuickWorkspace::Diff {before after} {
    array set old [lindex $before 1]
    array set now [lindex $after 1]
    set lines {}
    foreach row [::OrCADQuickTools::Defaults] {
        set name [lindex $row 0]
        if {$old($name) ne $now($name)} {
            lappend lines [list [lindex $row 2] [::QuickKeys::Label $old($name)] [::QuickKeys::Label $now($name)]]
        }
    }
    foreach item [::OrCADQuickTools::Catalog] {set label([lindex $item 0]) [lindex $item 2]}
    foreach {side idx} {a 0 b 1} {
        set pos 0
        foreach row [lindex [lindex [list $before $after] $idx] 2] {
            set place($side,[lindex $row 0]) "\u9690\u85CF"
            if {[lindex $row 1]} {set place($side,[lindex $row 0]) "\u7B2C [incr pos] \u9879"}
        }
    }
    foreach row [lindex $after 2] {
        set id [lindex $row 0]
        if {$place(a,$id) ne $place(b,$id)} {
            lappend lines [list "\u5DE5\u5177\u680F \u00B7 $label($id)" $place(a,$id) $place(b,$id)]
        }
    }
    if {[lindex $before 2] ne [lindex $after 2] && [IDs [lindex $before 2]] eq [IDs [lindex $after 2]]} {
        lappend lines [list "\u9690\u85CF\u6309\u94AE\u987A\u5E8F" "\u672C\u673A\u987A\u5E8F" "\u5BFC\u5165\u987A\u5E8F"]
    }
    array set title {toolbar "\u663E\u793A\u5DE5\u5177\u680F" continuous "\u53CC\u51FB\u8FDE\u7EED" wheel "\u9F20\u6807\u5BFC\u822A\uFF08\u5171\u4EAB\uFF09" preview "\u5355\u51FB\u9884\u89C8\uFF08\u5171\u4EAB\uFF09" updates "\u81EA\u52A8\u68C0\u67E5\u66F4\u65B0"}
    array set oldFlag [lindex $before 3]
    foreach {id value} [lindex $after 3] {
        if {$value ne $oldFlag($id)} {
            lappend lines [list $title($id) [expr {$oldFlag($id) ? "\u5F00\u542F" : "\u5173\u95ED"}] [expr {$value ? "\u5F00\u542F" : "\u5173\u95ED"}]]
        }
    }
    return $lines
}
proc ::QuickWorkspace::Apply {snapshot data} {
    set after [Decode $data]
    set before [FromSnapshot $snapshot]
    if {[SnapshotAll] ne $snapshot} {error "\u672C\u5730\u8BBE\u7F6E\u5728\u9884\u89C8\u671F\u95F4\u5DF2\u66F4\u6539\uFF0C\u8BF7\u91CD\u65B0\u5BFC\u5165\u3002"}
    array set paths [Paths]
    array set initial $snapshot
    set todo {}
    if {[lindex $before 1] ne [lindex $after 1]} {
        set keys [::QuickKeys::Apply [::OrCADQuickTools::Defaults] [lindex $after 1]]
        lappend todo keys [::QuickKeys::Encode [::QuickKeys::ChangeList $keys]]
    }
    if {[lindex $before 2] ne [lindex $after 2]} {
        lappend todo layout [list OrCADQuickTools-Layout-1 [lindex $after 2]]
    }
    array set prev [lindex $before 3]
    foreach {name flag} [lindex $after 3] {
        if {$flag ne $prev($name)} {lappend todo $name $flag}
    }
    set restore {}
    if {[catch {
        foreach {name value} $todo {
            if {[Snapshot $paths($name)] ne $initial($name)} {error "\u5199\u5165\u671F\u95F4\u672C\u5730\u914D\u7F6E\u5DF2\u66F4\u6539\u3002"}
            ::QuickPreferences::Write $paths($name) $value
            set restore [linsert $restore 0 $name]
            set written($name) [list exists $value]
            if {[Snapshot $paths($name)] ne $written($name)} {error "\u914D\u7F6E\u56DE\u8BFB\u4E0D\u4E00\u81F4\u3002"}
        }
        if {[Encode] ne $after} {error "\u5BFC\u5165\u540E\u6838\u5BF9\u5931\u8D25\u3002"}
    } problem]} {
        set failures {}
        foreach name $restore {
            if {[catch {
                if {[Snapshot $paths($name)] ne $written($name)} {error "concurrent edit"}
                if {[lindex $initial($name) 0] eq "absent"} {
                    file delete -- $paths($name)
                } else {
                    ::QuickPreferences::Write $paths($name) [lindex $initial($name) 1]
                }
                if {[Snapshot $paths($name)] ne $initial($name)} {error "restore verification"}
            }]} {lappend failures $name}
        }
        if {[llength $failures]} {error "\u4EE5\u4E0B\u914D\u7F6E\u672A\u80FD\u81EA\u52A8\u6062\u590D\uFF0C\u8BF7\u68C0\u67E5 [join $failures {, }]\u3002"}
        error "\u5BFC\u5165\u4E2D\u6B62\uFF0C\u5DF2\u64A4\u56DE\u672C\u6B21\u5199\u5165\u3002$problem"
    }
    return [expr {[llength $todo]/2}]
}
proc ::QuickWorkspace::Preview {rows} {
    variable Accepted
    set Accepted 0; set w .oqtSettingsPreview
    ::QuickTable::Window $w "\u5BFC\u5165\u914D\u7F6E \u00B7 \u6838\u5BF9\u53D8\u66F4"
    if {[winfo exists $::QuickKeys::Window]} {wm transient $w $::QuickKeys::Window}
    pack [::QuickTable::Label $w.top.heading "\u5171 [llength $rows] \u9879\u53D8\u5316     \u5F53\u524D\u4FDD\u5B58\u7684\u8BBE\u7F6E \u2192 \u5BFC\u5165\u540E" 1] -side left
    pack [::QuickTable::Button $w.bar.ok "\u786E\u8BA4\u5BFC\u5165" {set ::QuickWorkspace::Accepted 1; destroy .oqtSettingsPreview} 1] -side right
    pack [::QuickTable::Button $w.bar.cancel "\u53D6\u6D88" [list destroy $w]] -side right -padx 5
    pack [::QuickTable::Create $w.table [list [list "\u9879\u76EE" 28 1] [list "\u5F53\u524D" 17] [list "\u5BFC\u5165\u540E" 17]] ""] -expand 1 -fill both
    ::QuickTable::SetRows $w.table $rows
    ::QuickTable::Status $w "\u786E\u8BA4\u540E\u8BF7\u91CD\u542F Capture\u3002\u9F20\u6807\u5BFC\u822A\u548C\u5355\u51FB\u9884\u89C8\u5F00\u5173\u7531\u4E24\u4E2A\u7248\u672C\u5171\u4EAB\u3002"
    ::QuickTable::Show $w 76 23 center 1
    if {[catch {grab set $w; focus $w.bar.cancel; tkwait window $w} reason]} {catch {destroy $w}; error $reason}
    return $Accepted
}
proc ::QuickWorkspace::Diagnostics {} {
    set tk "-"
    if {[info exists ::tk_patchLevel]} {set tk $::tk_patchLevel}
    set bits [expr {8*$::tcl_platform(wordSize)}]
    if {[info exists ::tcl_platform(pointerSize)]} {set bits [expr {8*$::tcl_platform(pointerSize)}]}
    set state $::QuickToolbar::State
    if {[lsearch -exact {idle inserting opening waiting loaded palette failed} $state]<0} {set state unknown}
    set count 0
    foreach item [::OrCADQuickTools::EffectiveActions] {if {[lindex $item 1] ne ""} {incr count}}
    set info [list "OrCAD Quick Tools v$::QuickToolsHelp::ToolsVersion ($::QuickToolsHelp::ReleaseVersion)" \
        "Tcl [info patchlevel] / Tk $tk / $bits bit" \
        "\u5DE5\u5177\u680F $state \u00B7 \u5DF2\u914D\u7F6E [llength [Visible]] \u4E2A\u6309\u94AE" \
        "\u5DF2\u7ED1\u5B9A $count \u00B7 \u6CE8\u518C\u5931\u8D25 [array size ::OrCADQuickTools::RejectedKeys]" \
        "\u8F85\u52A9\u7A0B\u5E8F [expr {[file isfile $::QuickUpdate::Helper] ? "\u5B58\u5728" : "\u672A\u627E\u5230"}]"]
    foreach {label val} [list "\u9F20\u6807\u5BFC\u822A" $::OrCADWheel::Enabled "\u8F85\u52A9\u8FDB\u7A0B" $::OrCADWheel::Running \
        "\u53CC\u51FB\u8FDE\u7EED" $::QuickPick::DoubleEnabled "\u53C2\u6570\u9884\u89C8" $::PartPreview::Enabled "\u542F\u52A8\u68C0\u67E5" $::QuickUpdate::Enabled] {
        lappend info "$label [expr {$val ? "\u5F00" : "\u5173"}]"
    }
    return [join $info "\n"]
}
proc ::QuickWorkspace::CheckDraft {} {
    variable Window
    if {[winfo exists $Window]} {error "\u8BF7\u5148\u4FDD\u5B58\u6216\u5173\u95ED\u5DE5\u5177\u680F\u5E03\u5C40\u7A97\u53E3\u3002"}
    if {[::QuickKeys::Changed]} {error "\u5FEB\u6377\u952E\u5C1A\u672A\u4FDD\u5B58\uFF0C\u8BF7\u5148\u4FDD\u5B58\u6216\u653E\u5F03\u4FEE\u6539\u3002"}
    if {[::QuickKeys::Snapshot] ne $::QuickKeys::LastFile} {error "\u5DF2\u4FDD\u5B58\u7684\u5FEB\u6377\u952E\u53D1\u751F\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u6253\u5F00\u8BBE\u7F6E\u3002"}
}
proc ::QuickWorkspace::Action {op} {
    set w $::QuickKeys::Window
    set errorCode [catch {Run $w $op} reason]
    if {$errorCode && [winfo exists $w]} {
        tk_messageBox -parent $w -type ok -icon warning -title "\u914D\u7F6E\u4E0E\u8BCA\u65AD" -message $reason
    }
}
proc ::QuickWorkspace::Run {w op} {
    if {$op eq "layout"} {Open; return}
    if {$op eq "diagnostic"} {
        set data [Diagnostics]
        clipboard clear -displayof $w
        clipboard append -displayof $w -- $data
        $w.note.info configure -text "\u8BCA\u65AD\u6458\u8981\u5DF2\u590D\u5236\u3002\u4EC5\u5305\u542B\u7248\u672C\u3001\u529F\u80FD\u72B6\u6001\u548C\u6570\u91CF\u3002"
        return
    }
    CheckDraft
    set types [list [list "Quick Tools \u914D\u7F6E" .oqtsettings]]
    if {$op eq "export"} {
        set path [tk_getSaveFile -parent $w -title "\u5BFC\u51FA\u5DF2\u4FDD\u5B58\u7684\u914D\u7F6E" -filetypes $types \
            -defaultextension .oqtsettings -initialfile "OrCADQuickTools.oqtsettings"]
        if {$path eq ""} {return}
        if {![string equal -nocase [file extension $path] .oqtsettings]} {error "\u8BF7\u4F7F\u7528 .oqtsettings \u6269\u5C55\u540D\u3002"}
        CheckDraft
        ::QuickPreferences::Write $path [Encode]
        $w.note.info configure -text "\u5DF2\u5BFC\u51FA\u5FEB\u6377\u952E\u3001\u5DE5\u5177\u680F\u5E03\u5C40\u548C\u529F\u80FD\u5F00\u5173\u3002"
    } elseif {$op eq "import"} {
        set path [tk_getOpenFile -parent $w -title "\u5BFC\u5165 Quick Tools \u914D\u7F6E" -filetypes $types]
        if {$path eq ""} {return}
        set data [Decode [::QuickPreferences::Read $path]]
        set snapshot [SnapshotAll]
        set rows [Diff [FromSnapshot $snapshot] $data]
        if {![llength $rows]} {$w.note.info configure -text "\u914D\u7F6E\u4E0E\u672C\u673A\u4E00\u81F4\uFF0C\u65E0\u9700\u5BFC\u5165\u3002"; return}
        if {![Preview $rows]} {return}
        CheckDraft
        Apply $snapshot $data
        tk_messageBox -parent $w -type ok -icon info -title "\u914D\u7F6E\u5DF2\u5BFC\u5165" \
            -message "\u914D\u7F6E\u5DF2\u4FDD\u5B58\u3002\u8BF7\u91CD\u542F Capture \u540E\u4F7F\u7528\u65B0\u8BBE\u7F6E\u3002"
        destroy $w
    }
}
