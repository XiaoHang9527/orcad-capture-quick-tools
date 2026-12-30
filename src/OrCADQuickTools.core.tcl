# OrCAD Capture 16.6 quick tools.
# Alt+F1: show all quick-tool shortcuts.
# Alt+F2: add "NC," to selected part values.
# Alt+F3: remove one leading "NC," from selected part values.
# Alt+F5: replace selected off-page input/output graphics, preserving names.
# Alt+F6: export selected part pin-to-net data to an Excel workbook.
# Alt+Shift+F6: export all placed parts on every page of the current DSN.
# Alt+F7: update every title block Doc and synchronize Title with Page Name.
# Alt+F8: reannotate the current page from left to right, top to bottom.
# Alt+F9: reannotate all pages by position using existing page numbers.
# Alt+F10: reset Page Number and Page Count only.
# Alt+Shift+A: toggle accumulating unique references across selections.
# Alt+R: move selected misplaced references into the current page range.
# Alt+Shift+R: toggle copying references from each selection.
# Alt+S: list connected pins and off-page connectors directly from Capture.
# Alt+Shift+S: invoke Capture Signals via the selected wire's context menu.

package require Tcl 8.4
set ::QuickToolsDboLoadFailed [catch {package require DboTclWriteBasic 16.3.0} ::QuickToolsDboLoadResult]

namespace eval ::OrCADQuickTools {
    variable ScriptDirectory [file dirname [info script]]
    if {![info exists RegisteredActions]} {variable RegisteredActions; array set RegisteredActions {}}
    if {![info exists MenuEventsRegistered]} {variable MenuEventsRegistered 0}
}

proc ::OrCADQuickTools::TempDirectory {} {
    foreach name {TMP TEMP USERPROFILE} {
        if {[info exists ::env($name)] && $::env($name) ne "" &&
            [file isdirectory $::env($name)] && [file writable $::env($name)]} {
            return [file normalize $::env($name)]
        }
    }
    return ""
}

proc ::OrCADQuickTools::TempPath {name} {
    set directory [TempDirectory]
    if {$directory eq ""} {return ""}
    return [file join $directory $name]
}

proc ::OrCADQuickTools::PreferencePath {name} {
    if {[info exists ::env(LOCALAPPDATA)] && $::env(LOCALAPPDATA) ne ""} {
        return [file join $::env(LOCALAPPDATA) OrCADQuickTools $name]
    }
    return [TempPath [file join OrCADQuickTools $name]]
}

# Read-only Capture calls. Fresh DboState objects distinguish an empty
# iterator from a failed read, even on interfaces that do not reset status.
namespace eval ::QuickToolsDbo {}
proc ::QuickToolsDbo::Null {object} {expr {$object eq "" || $object eq "NULL"}}
proc ::QuickToolsDbo::SchematicMode {} {
    if {![info exists ::IterDefs_SCHEMATICS]} {
        set detail ""
        if {$::QuickToolsDboLoadFailed} {set detail "\nDboTclWriteBasic: $::QuickToolsDboLoadResult"}
        error "\u65E0\u6CD5\u8BBF\u95EE\u539F\u7406\u56FE\u6570\u636E\u5E93\u3002\u8BF7\u5728 Capture \u4E2D\u6253\u5F00\u8BBE\u8BA1\u540E\u91CD\u8BD5\u3002$detail"
    }
    return $::IterDefs_SCHEMATICS
}
proc ::QuickToolsDbo::Check {state stage} {
    if {![$state Succeeded]} {error "$stage \u5931\u8D25\uFF08Capture \u72B6\u6001\u7801 [$state Code]\uFF09\u3002"}
}
proc ::QuickToolsDbo::Next {iterator method} {
    set state [DboState]
    set code [catch {
        set object [$iterator $method $state]
        # Success can accompany an empty result. 1022 is the documented end
        # of iteration, and only valid when no object was returned.
        if {![$state Succeeded] && !([Null $object] && [$state Code] == 1022)} {
            Check $state $method
        }
    } message]
    catch {$state -delete}
    if {$code} {error $message}
    return $object
}
proc ::QuickToolsDbo::Objects {owner create next destroy args} {
    set iterator ""
    set state [DboState]
    set code [catch {
        set iterator [eval [linsert $args 0 $owner $create $state]]
        Check $state $create
        if {[Null $iterator]} {error "$create \u672A\u8FD4\u56DE\u53EF\u7528\u7684\u8FED\u4EE3\u5668\u3002"}
        set objects {}
        array set seen {}
        for {set object [Next $iterator $next]} {![Null $object]} {set object [Next $iterator $next]} {
            if {[info exists seen($object)]} {error "$next \u91CD\u590D\u8FD4\u56DE\u4E86\u540C\u4E00\u5BF9\u8C61\u3002"}
            set seen($object) 1
            lappend objects $object
        }
    } message]
    if {![Null $iterator]} {catch {$destroy $iterator}}
    catch {$state -delete}
    if {$code} {error $message}
    return $objects
}
proc ::QuickToolsDbo::Read {object method} {
    set state [DboState]
    set code [catch {
        set value [$object $method $state]
        Check $state $method
    } message]
    catch {$state -delete}
    if {$code} {error $message}
    return $value
}
proc ::QuickToolsDbo::FreeStrings {pointers} {
    foreach pointer $pointers {
        if {![Null $pointer]} {catch {DboTclHelper_sDeleteCString $pointer}}
    }
}

# Write to the Command Window and, when available, the Capture Session Log.
proc ::OrCADQuickTools::Log {message} {
    puts $message
    if {[llength [info commands DboState_WriteToSessionLog]]} {
        set text ""
        catch {
            set text [DboTclHelper_sMakeCString $message]
            DboState_WriteToSessionLog $text
        }
        ::QuickToolsDbo::FreeStrings [list $text]
    }
}

# Dialog coordinates must be in the same DPI space as Capture. Query again
# when reusing an existing dialog, since the frame may have changed screens.
namespace eval ::QuickDialogs {}
proc ::QuickDialogs::Area {w} {
    if {[llength [info commands ::NetNavigator::WorkArea]]} {
        return [::NetNavigator::WorkArea $w]
    }
    return [list 0 0 [winfo screenwidth $w] [winfo screenheight $w]]
}
proc ::QuickDialogs::Center {area width height} {
    foreach {l t r b} $area break
    set dx [expr {($r-$l-$width)/2}]
    set dy [expr {($b-$t-$height)/2}]
    # A sign without the leading plus is relative to Tk's right/bottom edge.
    set x [expr {$l+($dx > 0 ? $dx : 0)}]
    set y [expr {$t+($dy > 0 ? $dy : 0)}]
    return "+$x+$y"
}
proc ::QuickDialogs::Place {w area} {
    update idletasks
    wm geometry $w [Center $area [winfo reqwidth $w] [winfo reqheight $w]]
    if {[llength [info commands ::QuickToolbar::Trace]] && [llength [info commands ::GetActivePage]]} {
        after 180 [list ::QuickDialogs::CheckScreen $w $area]
    }
}
# Record the measured result only, not monitor coordinates or dialog text.
proc ::QuickDialogs::CheckScreen {w area} {
    if {![winfo exists $w] || ![winfo ismapped $w]} {return}
    foreach {l t r b} $area break
    set x [expr {[winfo rootx $w]+[winfo width $w]/2}]
    set y [expr {[winfo rooty $w]+[winfo height $w]/2}]
    ::QuickToolbar::Trace "dialog $w on target screen=[expr {$x >= $l && $x < $r && $y >= $t && $y < $b}]"
}
# The footer stays visible when a dialog moves onto a smaller work area.
# Reuse the controls so an unsaved shortcut draft survives the move.
proc ::QuickDialogs::Fit {w body area line fixed {metrics {}}} {
    foreach {l t r b} $area break
    set v $w.view
    pack forget $v
    foreach axis {x y} {
        if {[winfo exists $w.$axis]} {pack forget $w.$axis}
    }
    set limit [expr {$r-$l-4*$line}]
    if {$limit < 120} {set limit 120}
    update idletasks
    set width [winfo reqwidth $body]
    set height [winfo reqheight $body]
    if {[llength $metrics]} {foreach {width height} $metrics break}
    set visible [expr {$limit < $width ? $limit : $width}]
    if {[winfo exists $w.note] && [winfo class $w.note] eq "Label"} {$w.note configure -wraplength [expr {$visible-$line}]}
    if {[winfo exists $w.intro]} {$w.intro configure -wraplength [expr {$visible-$line}]}
    if {[winfo exists $w.bar.link]} {$w.bar.link configure -wraplength [expr {$limit-2*$line}]}
    update idletasks
    set available [expr {$b-$t-5*$line}]
    foreach widget $fixed {incr available -[winfo reqheight $widget]}
    if {$width > $limit} {
        if {![winfo exists $w.x]} {
            scrollbar $w.x -orient horizontal -command [list $v xview]
            $v configure -xscrollcommand [list $w.x set]
        }
        pack $w.x -side bottom -fill x
        incr available -[winfo reqheight $w.x]
    }
    if {$available < $line} {set available $line}
    if {$height > $available} {
        if {![winfo exists $w.y]} {
            scrollbar $w.y -command [list $v yview]
            $v configure -yscrollcommand [list $w.y set]
        }
        pack $w.y -side right -fill y
    }
    $v configure -width $visible -height [expr {$height < $available ? $height : $available}] \
        -scrollregion [list 0 0 $width $height]
    pack $v -fill both -expand 1
    bind $w <MouseWheel> "$v yview scroll \[expr {%D > 0 ? -3 : 3}\] units"
    bind $w <Prior> [list $v yview scroll -1 pages]
    bind $w <Next> [list $v yview scroll 1 pages]
    Place $w $area
}

# Native Windows dialogs accept a Tk parent, not a screen position. Give
# them an invisible mapped owner on the correct monitor. Do not move the
# shared Tk root or replace any of Capture's global tk_* commands.
proc ::QuickDialogs::Native {command args} {
    if {![llength [info commands ::$command]] && [llength [info commands ::QuickPalette::EnsureTk]]} {
        ::QuickPalette::EnsureTk
    }
    set owner ""
    if {[llength [info commands ::toplevel]] && [lsearch -exact $args -parent] < 0} {
        if {[catch {
            set area [Area .]
            set anchor .oqtOwner[clock clicks]
            toplevel $anchor
            set owner $anchor
            wm withdraw $owner
            wm overrideredirect $owner 1
            wm attributes $owner -alpha 0.0
            wm geometry $owner "1x1[Center $area 1 1]"
            wm deiconify $owner
            update idletasks
            set args [linsert $args 0 -parent $owner]
        } problem]} {
            if {$owner ne ""} {catch {destroy $owner}; set owner ""}
            puts "\u5BF9\u8BDD\u6846\u5B9A\u4F4D\u4E0D\u53EF\u7528\uFF0C\u5C06\u7531\u7CFB\u7EDF\u5B9A\u4F4D\u3002$problem"
        }
    }
    set failed [catch {uplevel #0 [linsert $args 0 ::$command]} result]
    if {$owner ne ""} {catch {destroy $owner}}
    if {$failed} {error $result}
    return $result
}

proc ::QuickToolsDbo::String {object method args} {
    set pointers {}
    set status ""
    set code [catch {
        foreach arg $args {lappend pointers [DboTclHelper_sMakeCString $arg]}
        set value [DboTclHelper_sMakeCString]
        lappend pointers $value
        set status [eval [linsert $pointers 0 $object $method]]
        if {![Null $status] && [namespace which -command $status] ne ""} {Check $status $method}
        set result [DboTclHelper_sGetConstCharPtr $value]
    } message]
    FreeStrings $pointers
    if {![Null $status] && [namespace which -command $status] ne ""} {catch {$status -delete}}
    if {$code} {error "$method: $message"}
    return $result
}
proc ::QuickToolsDbo::WriteStrings {object method requiredStatus args} {
    set pointers {}
    set status ""
    set code [catch {
        foreach arg $args {lappend pointers [DboTclHelper_sMakeCString $arg]}
        set status [eval [linsert $pointers 0 $object $method]]
        if {$requiredStatus || (![Null $status] && [namespace which -command $status] ne "")} {
            if {[Null $status] || ![$status OK]} {error "$method \u5199\u5165\u5931\u8D25\u3002"}
        }
    } message]
    FreeStrings $pointers
    if {![Null $status] && [namespace which -command $status] ne ""} {catch {$status -delete}}
    if {$code} {error $message}
}
proc ::QuickToolsDbo::SchematicPages {design} {
    set pages {}
    foreach view [Objects $design NewViewsIter NextView delete_DboLibViewsIter [SchematicMode]] {
        set schematic [DboViewToDboSchematic $view]
        if {[Null $schematic]} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u89C6\u56FE\u3002"}
        foreach page [Objects $schematic NewPagesIter NextPage delete_DboSchematicPagesIter] {
            lappend pages [list $schematic $page]
        }
    }
    return $pages
}

# =============================================================================
# EXTENSION POINT: add one record here for each new keyboard operation.
# Fields: stable ActionName, Hotkey, Chinese Label, Enabler, Callback, Context.
# This ordered registry drives Capture registration, menu and help together.
# Implement the new callback in its own namespace; do not duplicate RegisterAction.
# Chinese UI text uses Unicode escapes for Capture 16.6 encoding compatibility.
# =============================================================================
proc ::OrCADQuickTools::ActionDefinitions {} {
    return [list \
        [list "Show OrCAD Quick Tools Shortcut Help" "Alt+F1" \
            "\u5E2E\u52A9\u4E0E\u8BBE\u7F6E\uFF08\u67E5\u770B\u6216\u4FEE\u6539\u5FEB\u6377\u952E\uFF09" \
            "::QuickToolsHelp::Enabler" "::QuickToolsHelp::Show" "Schematic"] \
        [list "Add NC Prefix To Selected Part Values" "Alt+F2" \
            "\u7ED9\u6240\u9009\u5668\u4EF6 Value \u524D\u6DFB\u52A0 NC," \
            "::NCValuePrefix::Enabler" "::NCValuePrefix::Run" "Schematic"] \
        [list "Remove NC Prefix From Selected Part Values" "Alt+F3" \
            "\u5220\u9664\u6240\u9009\u5668\u4EF6 Value \u5F00\u5934\u7684 NC," \
            "::NCValuePrefix::Enabler" "::NCValuePrefix::Remove" "Schematic"] \
        [list "Toggle Selected Off Page Graphics" "Alt+F5" \
            "\u5207\u6362\u6240\u9009\u8DE8\u9875\u7B26\u53F7\u7684\u8F93\u5165/\u8F93\u51FA\u56FE\u5F62\uFF08\u4FDD\u7559\u540D\u79F0\uFF09" \
            "::OffPageDirection::Enabler" "::OrCADQuickTools::ToggleOffPage" "Schematic"] \
        [list "Export Selected Part Pin Net Table To Excel" "Alt+F6" \
            "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868 (XLSX)" \
            "::SelectedPinNetExport::Enabler" "::SelectedPinNetExport::Run" "Schematic"] \
        [list "Export All Design Part Pin Net Table To Excel" "Alt+Shift+F6" \
            "\u5BFC\u51FA\u5168\u8BBE\u8BA1\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868 (XLSX)" \
            "::DesignPinNetExport::Enabler" "::DesignPinNetExport::Run" "Schematic"] \
        [list "Synchronize All Title Blocks" "Alt+F7" \
            "\u540C\u6B65\u6240\u6709\u9875\u9762\u6807\u9898\u680F" \
            "::TitleBlockSync::Enabler" "::TitleBlockSync::Run" "Schematic"] \
        [list "Reannotate Current Page By Position" "Alt+F8" \
            "\u91CD\u6392\u5F53\u524D\u9875\u4F4D\u53F7\uFF08\u8DF3\u8FC7\u5176\u4ED6\u9875\u5DF2\u7528\u4F4D\u53F7\uFF09" \
            "::PageAutoAnnotate::Enabler" "::PageAutoAnnotate::RunCurrent" "Schematic"] \
        [list "Reannotate All Pages By Position" "Alt+F9" \
            "\u6309\u73B0\u6709\u9875\u7801\u91CD\u6392\u6240\u6709\u9875\u4F4D\u53F7" \
            "::PageAutoAnnotate::Enabler" "::PageAutoAnnotate::RunAll" "Schematic"] \
        [list "Reset All Page Numbers" "Alt+F10" \
            "\u4EC5\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            "::PageAutoAnnotate::Enabler" "::PageAutoAnnotate::RunPageNumbers" "Schematic"] \
        [list "Accumulate Selected References Across Pages" "Alt+Shift+A" \
            "\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF08\u8DE8\u9875\u7D2F\u52A0\u5F00\u5173\uFF09" \
            "::QuickToolsHelp::Enabler" "::ReferenceCopy::ToggleAdd" "Schematic"] \
        [list "Fix Selected Part References To Current Page" "Alt+R" \
            "\u4FEE\u6B63\u6240\u9009\u65B0\u589E\u5668\u4EF6\u4F4D\u53F7\u5230\u5F53\u524D\u9875\u53F7\u6BB5" \
            "::PageReferenceFix::Enabler" "::PageReferenceFix::Run" "Schematic"] \
        [list "Copy Selected References On Box Selection" "Alt+Shift+R" \
            "\u6846\u9009\u590D\u5236\u4F4D\u53F7\uFF08\u8986\u76D6\u6A21\u5F0F\u5F00\u5173\uFF09" \
            "::QuickToolsHelp::Enabler" "::ReferenceCopy::ToggleReplace" "Schematic"] \
        [list "Navigate Schematic Net Connections" "Alt+S" \
            "\u72EC\u7ACB\u7F51\u7EDC\u5BFC\u822A\uFF08\u5F15\u811A\u548C\u8DE8\u9875\u8FDE\u63A5\u7B26\uFF09" \
            "::NetNavigator::Enabler" "::NetNavigator::Run" "Schematic"] \
        [list "Open Native Wire Signals Menu" "Alt+Shift+S" \
            "\u8C03\u7528\u53F3\u952E\u83DC\u5355 Signals\uFF08\u9F20\u6807\u505C\u5728\u6240\u9009\u5BFC\u7EBF\u4E0A\uFF09" \
            "::SignalsNavigation::Enabler" "::SignalsNavigation::Run" "Schematic"]]
}

# -----------------------------------------------------------------------------
# Shared wire selection and native Signals controller.
# The companion opens the REAL RMB menu and invokes its accessible Signals item.
# Do not dispatch 14844 after the helper: that would run the action twice.
# A returned menu action is NOT a readback of the Signals result pane.
# No database writes, pointer moves, left clicks or global key injection.
# -----------------------------------------------------------------------------
namespace eval ::SignalsNavigation {
    if {![info exists Pending]} {variable Pending ""}
    if {![info exists Busy]} {variable Busy 0}
    if {![info exists ServerDirectory]} {
        variable ServerDirectory [::OrCADQuickTools::TempPath OrCADSignalsServer-[pid]-[clock clicks]]
    }
    if {![info exists ServerStarted]} {variable ServerStarted 0}
    if {![info exists RequestStarted]} {variable RequestStarted 0}
    variable LogFile [::OrCADQuickTools::TempPath OrCADSignalsNavigation.log]
}

proc ::SignalsNavigation::Log {message} {
    variable LogFile
    set f ""
    catch {
        set f [open $LogFile a]
        fconfigure $f -encoding utf-8
        puts $f "[clock format [clock seconds] -format {%Y-%m-%dT%H:%M:%S}] $message"
        close $f; set f ""
    }
    if {$f ne ""} {catch {close $f}}
    puts "\u539F\u751F Signals \u5BFC\u822A\uFF1A$message"
}

proc ::SignalsNavigation::Shortcut {} {
    return [::QuickToolsHelp::Binding ::SignalsNavigation::Run]
}

proc ::SignalsNavigation::Notice {message} {
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u539F\u751F\u7F51\u7EDC\u5BFC\u822A Signals - [Shortcut]" -message $message}
}

proc ::SignalsNavigation::SelectedWire {} {
    if {[IsSchematicViewActive] != 1} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u7ED8\u56FE\u533A\u3002"}
    set objects [GetSelectedObjects]
    if {[llength $objects] != 1} {error "\u8BF7\u53EA\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\u3002"}
    set object [lindex $objects 0]
    # WIRE_SCALAR=20 is verified for Capture 16.6. Prefer its native enum.
    set scalar 20
    if {[info exists ::DboBaseObject_WIRE_SCALAR]} {set scalar $::DboBaseObject_WIRE_SCALAR}
    if {[DboBaseObject_GetObjectType $object] != $scalar} {error "\u8BF7\u9009\u4E2D\u5355\u6839\u5BFC\u7EBF\uFF0C\u907F\u5F00\u603B\u7EBF\u548C\u7F51\u7EDC\u540D\u79F0\u6587\u5B57\u3002"}
    return $object
}

proc ::SignalsNavigation::Enabler {args} {
    return [expr {![catch {::SignalsNavigation::SelectedWire}]}]
}

proc ::SignalsNavigation::Snapshot {} {
    set object [SelectedWire]
    set page [GetActivePage]
    if {$page eq "" || $page eq "NULL"} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"}
    set status [DboState]
    set code [catch {
        set id [$object GetId $status]
        if {![$status OK]} {error "\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BFC\u7EBF\u7684 ID\u3002"}
        if {![string is integer -strict $id] || $id < 0} {error "\u65E0\u6CD5\u8BC6\u522B\u6240\u9009\u5BFC\u7EBF\u3002"}
        set netName ""
        catch {set netName [::QuickToolsDbo::String $object GetNetName]}
        # Only identities/strings cross an idle callback, not a wire pointer.
        set snapshot [list $page $id $netName]
    } message]
    catch {$status -delete}
    if {$code} {error $message}
    return $snapshot
}

proc ::SignalsNavigation::StillSelected {snapshot} {
    if {[catch {set current [Snapshot]}]} {return 0}
    return [expr {$current eq $snapshot}]
}

proc ::SignalsNavigation::Run {args} {
    ::OrCADQuickTools::EndToolPick
    variable Pending
    variable Busy
    if {$Busy} {Log "\u6B63\u5728\u5904\u7406\u4E0A\u4E00\u6B21\u8BF7\u6C42\uFF0C\u672C\u6B21\u91CD\u590D\u64CD\u4F5C\u5DF2\u5FFD\u7565\u3002"; return}
    if {$Pending ne ""} {after cancel $Pending; set Pending ""}
    if {[catch {SelectedWire} message]} {
        Log "\u672A\u6267\u884C\u5BFC\u822A\u3002$message"
        # Usage belongs in Alt+F1, not in a modal dialog on first use.
        Log "\u8BF7\u5355\u51FB\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\uFF0C\u5C06\u9F20\u6807\u505C\u5728\u5BFC\u7EBF\u4E0A\uFF0C\u518D\u6309 [Shortcut]\u3002\u5FEB\u6377\u952E\u8BF4\u660E\u89C1 [::QuickToolsHelp::Binding ::QuickToolsHelp::Show]\u3002"
        return
    }
    if {[catch {set snapshot [Snapshot]} message]} {
        Log "\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u7F51\u7EDC\u3002$message"
        Notice "\u8BFB\u53D6\u6240\u9009\u7F51\u7EDC\u5931\u8D25\uFF1A\n$message"
        return
    }
    Log "\u8BF7\u6C42\u5BFC\u822A\uFF0C\u9875\u9762=[lindex $snapshot 0]\uFF0C\u5BFC\u7EBF ID=[lindex $snapshot 1]\uFF0C\u7F51\u7EDC=[lindex $snapshot 2]\u3002"
    set Pending [after idle [list ::SignalsNavigation::Refresh $snapshot]]
}

proc ::SignalsNavigation::Refresh {snapshot} {
    variable Pending
    variable Busy
    variable ServerDirectory
    variable RequestStarted
    set Pending ""
    if {![StillSelected $snapshot]} {Log "\u9875\u9762\u6216\u6240\u9009\u5BFC\u7EBF\u5DF2\u6539\u53D8\uFF0C\u672C\u6B21\u5BFC\u822A\u5DF2\u53D6\u6D88\u3002"; return}
    set resultFile [file join $ServerDirectory request-[clock clicks].result]
    set RequestStarted [clock clicks -milliseconds]
    if {[catch {StartContext $resultFile} message]} {
        Log "\u65E0\u6CD5\u542F\u52A8 Signals \u83DC\u5355\u64CD\u4F5C\u3002$message"
        Notice "\u65E0\u6CD5\u8C03\u7528 Signals \u53F3\u952E\u83DC\u5355\u3002\n$message"
        return
    }
    set Busy 1
    set Pending [after 20 [list ::SignalsNavigation::PollContext $snapshot $resultFile 0]]
}

proc ::SignalsNavigation::StartContext {resultFile} {
    variable ServerDirectory
    variable ServerStarted
    set helper [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]
    if {![file exists $helper]} {error "\u627E\u4E0D\u5230 OrCADWheelZoom.exe\uFF0C\u8BF7\u5C06\u5B83\u4E0E OrCADQuickTools.tcl \u653E\u5728\u540C\u4E00\u76EE\u5F55\u4E0B\u3002"}
    if {$ServerDirectory eq ""} {error "\u6CA1\u6709\u53EF\u5199\u7684\u4E34\u65F6\u76EE\u5F55\uFF0C\u8BF7\u68C0\u67E5\u4E34\u65F6\u76EE\u5F55\u6743\u9650\u3002"}
    file mkdir $ServerDirectory
    if {!$ServerStarted} {
        set started [clock clicks -milliseconds]
        exec $helper --signals-server [pid] $ServerDirectory < NUL >& NUL &
        set ServerStarted 1
        Log "\u5DF2\u8BF7\u6C42\u542F\u52A8 Signals \u8F85\u52A9\u7A0B\u5E8F\uFF0C\u8017\u65F6 [expr {[clock clicks -milliseconds]-$started}] \u6BEB\u79D2\u3002"
    } else {
        Log "\u6B63\u5728\u4F7F\u7528\u5DF2\u542F\u52A8\u7684 Signals \u8F85\u52A9\u7A0B\u5E8F\u3002"
    }
    # Publish atomically AFTER the launcher returns. The server never acts on
    # staging files, and cannot replay this request after it has been claimed.
    set f ""
    if {[catch {
        set f [open "$resultFile.request-writing" {WRONLY CREAT EXCL}]
        puts -nonewline $f "capture-ready-v21"
        close $f; set f ""
        file rename "$resultFile.request-writing" "$resultFile.request"
    } message]} {
        if {$f ne ""} {catch {close $f}}
        error "\u65E0\u6CD5\u5411 Signals \u8F85\u52A9\u7A0B\u5E8F\u53D1\u9001\u8BF7\u6C42\u3002$message"
    }
}

# Translate only the UI. Keep the native result verbatim in the diagnostic
# log and leave success tokens and the no-retry rule unchanged.
proc ::SignalsNavigation::ResultHint {result} {
    switch -glob -- $result {
        "error: Keep pointer over the selected network wire*" {
            return "\u8BF7\u5355\u51FB\u9009\u4E2D\u4E00\u6839\u5BFC\u7EBF\uFF0C\u9F20\u6807\u505C\u5728\u8BE5\u5BFC\u7EBF\u4E0A\uFF0C\u518D\u6309 [Shortcut]\u3002"
        }
        "error: Capture lost foreground" -
        "error: Target is not Capture" {
            return "\u8BF7\u5207\u56DE Capture\uFF0C\u5E76\u5728\u539F\u7406\u56FE\u7ED8\u56FE\u533A\u4F7F\u7528 [Shortcut]\u3002"
        }
        "error: Release mouse buttons*" {
            return "\u8BF7\u5148\u677E\u5F00\u9F20\u6807\u6309\u952E\uFF0C\u518D\u6309 [Shortcut]\u3002"
        }
        "error: Pointer or input changed*" -
        "error: Pointer or active window changed*" -
        "error: New mouse/key gesture*" {
            return "\u68C0\u6D4B\u5230\u9F20\u6807\u3001\u6309\u952E\u6216\u6D3B\u52A8\u7A97\u53E3\u53D1\u751F\u53D8\u5316\u3002\u8BF7\u4FDD\u6301\u9F20\u6807\u505C\u5728\u5BFC\u7EBF\u4E0A\uFF0C\u7B49\u5F85\u83DC\u5355\u64CD\u4F5C\u5B8C\u6210\u3002"
        }
        "error: Signals request cancelled by Escape" {
            return "\u5DF2\u6309 Esc \u53D6\u6D88\u5BFC\u822A\u3002"
        }
        "error: Signals request expired*" -
        "error: Signals request cancelled*" -
        "error: Signals menu changed*" {
            return "\u8BF7\u6C42\u5DF2\u8D85\u65F6\u6216\u53D6\u6D88\u3002\u8BF7\u786E\u8BA4\u5F53\u524D\u9875\u548C\u6240\u9009\u5BFC\u7EBF\u3002"
        }
        "error: No accessible enabled Signals*" -
        "error: Ambiguous Signals items*" -
        "error: Signals item became unavailable" {
            return "\u65E0\u6CD5\u786E\u5B9A\u53EF\u7528\u7684 Signals \u83DC\u5355\u9879\u3002\u8BF7\u68C0\u67E5\u6240\u9009\u5BFC\u7EBF\u7684\u53F3\u952E\u83DC\u5355\u4E2D\u80FD\u5426\u4F7F\u7528 Signals\u3002"
        }
        "error: Native right click failed:*" {
            return "\u65E0\u6CD5\u6253\u5F00\u53F3\u952E\u83DC\u5355\uFF0C\u8BF7\u786E\u8BA4 Capture \u7A97\u53E3\u5904\u4E8E\u524D\u53F0\u3002"
        }
        "context-ready" -
        "error: Invalid Signals request protocol" -
        "error: Capture launch handshake timed out*" {
            return "\u8BF7\u540C\u65F6\u66F4\u65B0 OrCADQuickTools.tcl \u548C OrCADWheelZoom.exe\uFF0C\u7136\u540E\u91CD\u542F Capture\u3002"
        }
        default {return $result}
    }
}

proc ::SignalsNavigation::PollContext {snapshot resultFile attempt} {
    variable Pending
    variable Busy
    variable RequestStarted
    set Pending ""
    set result ""
    if {[file exists $resultFile]} {
        set f ""
        catch {
            set f [open $resultFile r]; fconfigure $f -encoding utf-8
            set result [string trim [read $f]]; close $f; set f ""
        }
        if {$f ne ""} {catch {close $f}}
    }
    # Cancel pending work if selection changes, before the server acts. Never
    # launch a replacement process or retry an uncertain native action.
    if {$result eq "" && ![StillSelected $snapshot]} {
        catch {set f [open "$resultFile.cancel" w]; close $f}
    }
    if {$result eq "" && $attempt < 275 && [expr {[clock clicks -milliseconds]-$RequestStarted}] < 5500} {
        set Pending [after 20 [list ::SignalsNavigation::PollContext $snapshot $resultFile [expr {$attempt+1}]]]
        return
    }
    if {$result eq ""} {catch {set f [open "$resultFile.cancel" w]; close $f}}
    set Busy 0
    catch {file delete $resultFile}
    catch {file delete "$resultFile.ready"}
    if {$result ne "signals-invoked" && $result ne "signals-invoked-menu-open"} {
        if {$result eq ""} {set result "\u7B49\u5F85 Signals \u8F85\u52A9\u7A0B\u5E8F\u54CD\u5E94\u8D85\u65F6\uFF0C\u8BF7\u786E\u8BA4 TCL \u548C EXE \u5DF2\u914D\u5957\u66F4\u65B0\u3002"}
        Log "\u672A\u80FD\u786E\u8BA4 Signals \u83DC\u5355\u64CD\u4F5C\u662F\u5426\u5B8C\u6210\u3002$result"
        Notice "\u672A\u80FD\u786E\u8BA4 Signals \u662F\u5426\u5DF2\u6267\u884C\u3002\n[ResultHint $result]"
        return
    }
    if {![StillSelected $snapshot]} {
        Log "Signals \u83DC\u5355\u5DF2\u8FD4\u56DE\uFF0C\u4F46\u9875\u9762\u3001\u5BFC\u7EBF\u6216\u7F51\u7EDC\u5DF2\u6539\u53D8\uFF0C\u672A\u6838\u5B9E\u9762\u677F\u663E\u793A\u7ED3\u679C\u3002"
    } else {
        Log "Signals \u83DC\u5355\u5DF2\u8FD4\u56DE\uFF0C\u76EE\u6807\u7F51\u7EDC=[lindex $snapshot 2]\uFF0C\u5BFC\u7EBF ID=[lindex $snapshot 1]\u3002\u672A\u6838\u5B9E\u9762\u677F\u663E\u793A\u7ED3\u679C\u3002"
    }
    Log "\u6536\u5230\u54CD\u5E94\uFF0C\u8017\u65F6 [expr {[clock clicks -milliseconds]-$RequestStarted}] \u6BEB\u79D2\u3002"
    if {$result eq "signals-invoked-menu-open"} {
        Log "\u5DF2\u8C03\u7528\u4E00\u6B21 Signals\uFF0C\u53F3\u952E\u83DC\u5355\u4ECD\u7136\u53EF\u89C1\uFF0C\u672A\u91CD\u590D\u6267\u884C\u3002"
        Notice "Signals \u5DF2\u8C03\u7528\uFF0C\u4F46\u53F3\u952E\u83DC\u5355\u672A\u81EA\u52A8\u6536\u8D77\u3002\n\u8BF7\u6309 Esc \u5173\u95ED\u83DC\u5355\uFF0C\u65E0\u9700\u91CD\u590D\u6267\u884C [Shortcut]\u3002\n\u8BF7\u63D0\u4F9B OrCADSignalsNavigation-native.log \u4EE5\u4FBF\u5206\u6790\u3002"
    }
}

proc ::OrCADQuickTools::ToggleOffPage {} {
    ::OrCADQuickTools::EndToolPick
    if {[catch {
        ::OffPageDirection::Run
    } message]} {
        ::OrCADQuickTools::FailedPick
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411 - [::QuickToolsHelp::Binding ::OrCADQuickTools::ToggleOffPage]" -message "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411\u5931\u8D25\u3002\n$message"
    }
}

proc ::OrCADQuickTools::ToggleWheelZoom {} {
    if {[catch {
        ::OrCADWheel::Toggle
    } message]} {
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u9F20\u6807\u5BFC\u822A" -message "\u65E0\u6CD5\u5207\u6362\u9F20\u6807\u5BFC\u822A\u3002\n$message"
    }
}

proc ::OrCADQuickTools::IsPlacedPart {pObject} {
    if {[catch {set lObjectType [DboBaseObject_GetObjectType $pObject]}]} {
        return 0
    }
    if {[info exists ::DboBaseObject_PLACED_INSTANCE]} {
        return [expr {$lObjectType == $::DboBaseObject_PLACED_INSTANCE}]
    }
    # Older 16.6 installations may not expose the enum.
    return [expr {$lObjectType == 13}]
}

proc ::OrCADQuickTools::HasSelectedPart {} {
    if {[catch {set lSelectedObjects [GetSelectedObjects]}]} {
        return 0
    }
    foreach lObject $lSelectedObjects {
        if {[::OrCADQuickTools::IsPlacedPart $lObject]} {
            return 1
        }
    }
    return 0
}

# Database save registration is separate from writing a DSN. Only register
# pages touched by this edit. Capture owns the eventual Save or Discard.
namespace eval ::OqtSave {}

proc ::OqtSave::CheckStatus {state stage} {
    set failed [catch {::QuickToolsDbo::Check $state $stage} detail]
    catch {$state -delete}
    if {$failed} {error $detail}
}

proc ::OqtSave::Stage {pages} {
    array set seen {}
    array set owners {}
    set targets {}
    foreach page $pages {
        if {[info exists seen($page)]} {continue}
        if {[::QuickToolsDbo::Null $page]} {error "\u65E0\u6CD5\u8BC6\u522B\u5F85\u4FDD\u5B58\u7684\u9875\u9762\u3002"}
        set schematic [$page GetOwner]
        set design [$page GetContainingLib]
        if {![::QuickToolsDbo::Null $design] && [llength [info commands ::DboLibToDboDesign]]} {
            set design [DboLibToDboDesign $design]
        }
        if {[::QuickToolsDbo::Null $schematic] || [::QuickToolsDbo::Null $design]} {
            error "\u65E0\u6CD5\u8BC6\u522B\u9875\u9762\u6240\u5C5E\u7684\u539F\u7406\u56FE\u548C\u8BBE\u8BA1\u3002"
        }
        set seen($page) $schematic
        set owners($schematic) $design
        lappend targets $page
    }
    foreach page $targets {
        CheckStatus [$page MarkModified] "\u6807\u8BB0\u9875\u9762\u5DF2\u4FEE\u6539"
        CheckStatus [$seen($page) SavePage $page] "\u767B\u8BB0\u5F85\u4FDD\u5B58\u9875\u9762"
    }
    foreach schematic [array names owners] {
        set design $owners($schematic)
        CheckStatus [$design SaveSchematic $schematic] "\u767B\u8BB0\u5F85\u4FDD\u5B58\u539F\u7406\u56FE"
        if {![::QuickToolsDbo::Read $design IsModified]} {error "\u8BBE\u8BA1\u672A\u6807\u8BB0\u4E3A\u5F85\u4FDD\u5B58\u3002"}
    }
    foreach page $targets {
        if {![::QuickToolsDbo::Read $page IsModified]} {error "\u9875\u9762\u672A\u6807\u8BB0\u4E3A\u5F85\u4FDD\u5B58\u3002"}
    }
    # Keep the drawing active. Never visit the project manager or reopen a
    # sheet to force an asterisk: it changes the view and races the next edit.
    # The tab refresh is optional (absent in 16.6), not part of persistence.
    if {[llength $targets] && [llength [info commands ::capRefreshTabs]]} {
        catch {::capRefreshTabs}
    }
    return [llength $targets]
}

proc ::OqtSave::Hint {count} {
    return "\u5DF2\u4FEE\u6539 $count \u9875\u3002\u8BF7\u5728\u9879\u76EE\u7BA1\u7406\u5668\u4E2D\u9009\u4E2D .DSN\uFF0C\u6309 Ctrl+S \u4FDD\u5B58\u6574\u4E2A\u8BBE\u8BA1\u3002"
}

# -----------------------------------------------------------------------------
# Add/remove NC value prefix
# -----------------------------------------------------------------------------

namespace eval ::NCValuePrefix {
    variable Prefix "NC,"
}

proc ::NCValuePrefix::Enabler {} {
    return [::OrCADQuickTools::HasSelectedPart]
}

proc ::NCValuePrefix::Run {} {::NCValuePrefix::Update 1}

proc ::NCValuePrefix::Remove {} {::NCValuePrefix::Update 0}

# Never create a user property over an existing Value override.
proc ::NCValuePrefix::Value {part} {
    set value [::QuickToolsDbo::String $part GetPartValue]
    if {[::QuickToolsDbo::String $part GetEffectivePropStringValue Value] ne $value} {
        error "\u5668\u4EF6\u7684\u5B9E\u9645 Value \u4E0E\u5B9E\u4F8B\u503C\u4E0D\u4E00\u81F4\uFF0C\u8BF7\u68C0\u67E5\u5C5E\u6027\u8986\u76D6\u3002"
    }
    return $value
}

proc ::NCValuePrefix::CheckTarget {part page} {
    if {[::QuickToolsDbo::Null $page] || [$part GetOwner] ne $page || [GetActivePage] ne $page} {
        error "\u6240\u9009\u5668\u4EF6\u4E0D\u5C5E\u4E8E\u5F53\u524D\u9875\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u3002"
    }
    set name [DboTclHelper_sMakeCString Value]
    set failed [catch {expr {[$part IsObjLocked] || [$part IsPropertyLockedForEditing $name]}} locked]
    ::QuickToolsDbo::FreeStrings [list $name]
    if {$failed} {error $locked}
    if {$locked} {error "\u5668\u4EF6\u6216 Value \u5C5E\u6027\u5DF2\u9501\u5B9A\u3002"}
}

proc ::NCValuePrefix::Stage {page changes} {
    ::OqtSave::Stage [list $page]
    foreach change $changes {
        foreach {part old expected} $change break
        if {[Value $part] ne $expected} {error "\u767B\u8BB0\u5F85\u4FDD\u5B58\u540E\uFF0C\u5668\u4EF6 Value \u56DE\u8BFB\u4E0D\u4E00\u81F4\u3002"}
    }
}

proc ::NCValuePrefix::Restore {changes} {
    set failures 0
    foreach change $changes {
        foreach {part old} $change break
        if {[catch {
            if {[::QuickToolsDbo::String $part GetPartValue] ne $old} {
                ::QuickToolsDbo::WriteStrings $part SetPartValue 0 $old
            }
            if {[Value $part] ne $old} {error "\u6062\u590D\u540E Value \u56DE\u8BFB\u4E0D\u4E00\u81F4\u3002"}
        } detail]} {
            incr failures
            puts "\u6062\u590D\u539F\u5668\u4EF6\u503C\u5931\u8D25\u3002$detail"
        }
    }
    return $failures
}

proc ::NCValuePrefix::Update {pAdd} {
    ::OrCADQuickTools::EndToolPick
    variable Prefix
    if {[catch {GetSelectedObjects} lSelectedObjects]} {
        puts "\u4FEE\u6539 NC \u524D\u7F00\u65F6\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BF9\u8C61\u3002$lSelectedObjects"
        ::OrCADQuickTools::FailedPick
        return
    }

    set lUpdated 0
    set lUnchanged 0
    set lSkipped 0
    set lFailed 0
    set changes {}
    set restoreFailures 0
    set repaint 0
    set page ""
    set lPrefixLength [string length $Prefix]
    foreach lObject $lSelectedObjects {
        if {![::OrCADQuickTools::IsPlacedPart $lObject]} {
            incr lSkipped
            continue
        }
        if {[catch {Value $lObject} lOldValue]} {
            puts "\u8BFB\u53D6\u5668\u4EF6 Value \u5931\u8D25\u3002$lOldValue"
            incr lFailed
            continue
        }
        set lPrefixed [string equal -nocase [string range $lOldValue 0 [expr {$lPrefixLength - 1}]] $Prefix]
        if {$lPrefixed == $pAdd} {
            incr lUnchanged
            continue
        }
        if {$pAdd} {
            set lNewValue "$Prefix$lOldValue"
        } else {
            set lNewValue [string range $lOldValue $lPrefixLength end]
        }
        set attempted 0
        if {[catch {
            if {$page eq ""} {set page [GetActivePage]}
            CheckTarget $lObject $page
            set change [list $lObject $lOldValue $lNewValue]
            set attempted 1
            set repaint 1
            ::QuickToolsDbo::WriteStrings $lObject SetPartValue 0 $lNewValue
            if {[Value $lObject] ne $lNewValue} {error "\u5668\u4EF6\u503C\uFF08Value\uFF09\u7684\u56DE\u8BFB\u7ED3\u679C\u4E0E\u5199\u5165\u503C\u4E0D\u4E00\u81F4\u3002"}
            ::OqtSave::CheckStatus [$lObject MarkModified] "\u6807\u8BB0\u5668\u4EF6\u5DF2\u4FEE\u6539"
        } lError]} {
            if {$attempted} {incr restoreFailures [Restore [list $change]]}
            incr lFailed
            puts "\u4FEE\u6539 NC \u524D\u7F00\u5931\u8D25\u3002$lError"
        } else {
            lappend changes $change
        }
    }

    if {[llength $changes]} {
        if {[catch {Stage $page $changes} detail]} {
            incr lFailed [llength $changes]
            incr restoreFailures [Restore $changes]
            puts "\u4FEE\u6539 NC \u524D\u7F00\u672A\u80FD\u767B\u8BB0\u4E3A\u5F85\u4FDD\u5B58\u3002$detail"
        } else {
            set lUpdated [llength $changes]
            puts "NC \u4FEE\u6539\u5DF2\u767B\u8BB0\uFF0C\u6309 Ctrl+S \u4FDD\u5B58\u5F53\u524D\u9875\u3002"
        }
    }
    if {$repaint} {catch {Menu "View::Zoom::Redraw"}}
    puts "NC \u524D\u7F00\uFF1A\u5DF2\u66F4\u65B0 $lUpdated \u4E2A\uFF0C\u539F\u503C\u7B26\u5408\u8981\u6C42 $lUnchanged \u4E2A\uFF0C\u8DF3\u8FC7\u975E\u5668\u4EF6\u5BF9\u8C61 $lSkipped \u4E2A\uFF0C\u5931\u8D25 $lFailed \u4E2A\u3002"
    if {$lFailed > 0} {
        ::OrCADQuickTools::FailedPick
        set warning ""
        if {$restoreFailures} {
            set warning "\n\n\u8B66\u544A\uFF1A\u6709 $restoreFailures \u4E2A\u5668\u4EF6\u672A\u80FD\u786E\u8BA4\u6062\u590D\uFF0C\u8BF7\u5728\u4FDD\u5B58\u524D\u68C0\u67E5\u3002"
            puts $warning
        }
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u4FEE\u6539\u5668\u4EF6\u503C\u7684 NC \u524D\u7F00" \
            -message "\u90E8\u5206\u5668\u4EF6\u672A\u80FD\u66F4\u65B0\u6216\u901A\u8FC7\u6821\u9A8C\u3002\n\n\u5DF2\u66F4\u65B0\uFF1A$lUpdated\n\u539F\u503C\u7B26\u5408\u8981\u6C42\uFF1A$lUnchanged\n\u8DF3\u8FC7\u7684\u975E\u5668\u4EF6\u5BF9\u8C61\uFF1A$lSkipped\n\u66F4\u65B0\u6216\u6821\u9A8C\u5931\u8D25\uFF1A$lFailed$warning"}
    }
}

# -----------------------------------------------------------------------------
# Correct selected references to the current page range
# -----------------------------------------------------------------------------

namespace eval ::PageReferenceFix {
    variable NumbersPerPage 100
}

proc ::PageReferenceFix::Enabler {} {
    return [::OrCADQuickTools::HasSelectedPart]
}

# Tcl 8.4/8.6 treat zero-prefixed integers as octal in expressions.
proc ::PageReferenceFix::Decimal {text} {
    set text [string trim $text]
    if {![regexp {^[0-9]+$} $text]} {return ""}
    set digits [string trimleft $text 0]
    if {$digits eq ""} {return 0}
    return $digits
}

proc ::PageReferenceFix::SplitReference {pReference pPrefixName pNumberName} {
    upvar 1 $pPrefixName lPrefix
    upvar 1 $pNumberName lNumber

    set lPrefix ""
    set lNumber ""
    if {[regexp {^([^0-9?]+)([0-9]+)$} $pReference lWhole lFoundPrefix lFoundNumber]} {
        set lPrefix $lFoundPrefix
        set lNumber [Decimal $lFoundNumber]
        return 1
    }
    return 0
}

proc ::PageReferenceFix::GetReference {pPart} {
    if {![catch {::QuickToolsDbo::String $pPart GetEffectivePropStringValue Reference} lValue] &&
        [string trim $lValue] ne ""} {
        return [string trim $lValue]
    }
    if {[catch {::QuickToolsDbo::String $pPart GetReference} lValue]} {return ""}
    return $lValue
}

proc ::PageReferenceFix::GetCurrentPageNumber {pPage pStatus} {
    foreach lTitleBlock [::QuickToolsDbo::Objects $pPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter] {
        if {![catch {::QuickToolsDbo::String $lTitleBlock GetEffectivePropStringValue "Page Number"} lCandidate]} {
            set number [Decimal $lCandidate]
            if {$number ne "" && $number > 0} {return $number}
        }
    }

    # The title-block property is the sheet number users see and edit.  The
    # DboPage number can instead be a separate database position.
    if {![catch {
        set lPageNumber [$pPage GetPageNumber $pStatus]
        ::QuickToolsDbo::Check $pStatus GetPageNumber
    }]} {
        set number [Decimal $lPageNumber]
        if {$number ne "" && $number > 0} {return $number}
    }

    if {![catch {::QuickToolsDbo::String $pPage GetName} lPageName]} {
        if {[regexp {([0-9]+)$} $lPageName lWhole lCandidate]} {
            return [Decimal $lCandidate]
        }
    }
    return 0
}

# Keep the append position local, but reserve both instance and occurrence
# numbers from every sheet. The editor can return a placed or a part pointer.
proc ::PageReferenceFix::CollectDesignReferences {active state usedName maxName currentName} {
    upvar 1 $usedName used $maxName maximum $currentName current
    set design [::TitleBlockSync::GetActiveDesign]
    if {[::QuickToolsDbo::Null $design]} {error "\u65E0\u6CD5\u786E\u5B9A\u5F53\u524D\u8BBE\u8BA1\u3002"}
    set problem [::PageAutoAnnotate::CollectPartOccurrences $design $state occurrences]
    if {$problem ne ""} {error $problem}
    set hasOccurrences [array size occurrences]
    set found 0
    foreach pair [::QuickToolsDbo::SchematicPages $design] {
        set page [lindex $pair 1]
        if {$page eq $active} {set found 1}
        foreach part [::QuickToolsDbo::Objects $page NewPartInstsIter NextPartInst delete_DboPagePartInstsIter] {
            if {![::OrCADQuickTools::IsPlacedPart $part]} {continue}
            set ref [GetReference $part]
            if {$ref eq ""} {error "\u8BBE\u8BA1\u4E2D\u6709\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u3002"}
            set occ ""
            set visible $ref
            if {$hasOccurrences} {
                if {![info exists occurrences($part)]} {error "$ref \u7F3A\u5C11\u5BF9\u5E94\u7684\u5C42\u6B21\u5B9E\u4F8B\u3002"}
                set occ $occurrences($part)
                set visible [string trim [lindex [::PageAutoAnnotate::ReadReferenceProperty $occ] 1]]
                if {$visible eq ""} {error "\u65E0\u6CD5\u8BFB\u53D6 $ref \u7684\u5C42\u6B21\u5B9E\u4F8B\u4F4D\u53F7\u3002"}
            }
            foreach alias [list $ref $visible] {
                if {![regexp {^([^0-9?]+)([0-9]+)[A-Za-z]*$} $alias -> prefix digits]} {continue}
                set key [string toupper $prefix]
                set number [Decimal $digits]
                set used($key,$number) 1
                if {$page eq $active && (![info exists maximum($key)] || $number > $maximum($key))} {
                    set maximum($key) $number
                }
            }
            if {$page eq $active} {
                set current($part) [list $part $occ $ref $visible]
                set placed [DboPartInstToDboPlacedInst $part]
                if {![::QuickToolsDbo::Null $placed]} {set current($placed) $current($part)}
            }
        }
    }
    if {!$found} {error "\u5F53\u524D\u9875\u4E0D\u5C5E\u4E8E\u6D3B\u52A8\u8BBE\u8BA1\u3002"}
}

proc ::PageReferenceFix::Matches {part occ expected} {
    if {[GetReference $part] ne $expected} {return 0}
    if {$occ eq ""} {return 1}
    return [expr {[lindex [::PageAutoAnnotate::ReadReferenceProperty $occ] 1] eq $expected}]
}

proc ::PageReferenceFix::FindNextNumber {pPrefixKey pRangeStart pRangeEnd pUsedName pMaxName} {
    upvar 1 $pUsedName lUsed
    upvar 1 $pMaxName lMax

    set lCandidate $pRangeStart
    if {[info exists lMax($pPrefixKey)] && $lMax($pPrefixKey) >= $pRangeStart && $lMax($pPrefixKey) <= $pRangeEnd} {
        set lCandidate [expr {$lMax($pPrefixKey) + 1}]
    }

    if {$lCandidate <= $pRangeEnd && ![info exists lUsed($pPrefixKey,$lCandidate)]} {
        return $lCandidate
    }

    for {set lCandidate $pRangeStart} {$lCandidate <= $pRangeEnd} {incr lCandidate} {
        if {![info exists lUsed($pPrefixKey,$lCandidate)]} {
            return $lCandidate
        }
    }
    return 0
}

proc ::PageReferenceFix::Restore {changes} {
    set failures 0
    foreach change $changes {
        foreach {part old target occ} $change break
        if {[catch {
            if {![Matches $part $occ $old]} {
                if {![::PageAutoAnnotate::SetReference $part $old] || ![Matches $part $occ $old]} {
                    error "\u65E0\u6CD5\u6062\u590D $old"
                }
            }
        }]} {incr failures}
    }
    return $failures
}

proc ::PageReferenceFix::Run {} {
    ::OrCADQuickTools::EndToolPick
    variable NumbersPerPage

    if {[catch {set lPage [GetActivePage]} lPageError] || $lPage == "NULL" || $lPage == ""} {
        puts "\u4FEE\u6B63\u4F4D\u53F7\u524D\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"
        ::OrCADQuickTools::FailedPick
        return
    }
    if {[catch {set lSelectedObjects [GetSelectedObjects]} lSelectionError]} {
        puts "\u4FEE\u6B63\u4F4D\u53F7\u65F6\u65E0\u6CD5\u8BFB\u53D6\u6240\u9009\u5BF9\u8C61\u3002$lSelectionError"
        ::OrCADQuickTools::FailedPick
        return
    }

    set lStatus [DboState]
    set lReadFailed [catch {::PageReferenceFix::GetCurrentPageNumber $lPage $lStatus} lPageNumber]
    catch {$lStatus -delete}
    if {$lReadFailed || $lPageNumber <= 0} {
        puts "\u65E0\u6CD5\u786E\u5B9A\u5F53\u524D\u9875\u7801\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002\u8BF7\u68C0\u67E5\u6807\u9898\u680F\u4E2D\u7684 Page Number\u3002"
        ::OrCADQuickTools::FailedPick
        return
    }

    set lRangeStart [expr {$lPageNumber * $NumbersPerPage + 1}]
    set lRangeEnd [expr {$lPageNumber * $NumbersPerPage + $NumbersPerPage - 1}]
    array set lUsed {}
    array set lMax {}
    set state [DboState]
    set failed [catch {CollectDesignReferences $lPage $state lUsed lMax current} lError]
    catch {$state -delete}
    if {$failed} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u4FEE\u6B63\u6240\u9009\u5668\u4EF6\u4F4D\u53F7" -message "\u65E0\u6CD5\u6838\u5BF9\u5168\u8BBE\u8BA1\u4F4D\u53F7\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002\n\n$lError"}
        ::OrCADQuickTools::FailedPick
        return
    }

    set changes {}
    set restoreFailures 0
    set lUpdated 0
    set repaint 0
    set lAlreadyCorrect 0
    set lSkipped 0
    set lFailed 0

    foreach lObject $lSelectedObjects {
        if {![::OrCADQuickTools::IsPlacedPart $lObject]} {
            incr lSkipped
            continue
        }

        if {![info exists current($lObject)]} {incr lFailed; continue}
        foreach {part occ lOldReference visible} $current($lObject) break
        if {$visible ne $lOldReference || ![SplitReference $lOldReference lPrefix lOldNumber]} {
            incr lFailed
            continue
        }

        if {$lOldNumber >= $lRangeStart && $lOldNumber <= $lRangeEnd} {
            incr lAlreadyCorrect
            continue
        }

        # Never split a multi-unit package or overwrite a separate occurrence.
        if {[catch {::PageAutoAnnotate::PartPackage $part} package] || [lindex $package 2] != 1 ||
            ![Matches $part $occ $lOldReference]} {
            incr lFailed
            continue
        }
        set lPrefixKey [string toupper $lPrefix]
        set lNewNumber [::PageReferenceFix::FindNextNumber $lPrefixKey $lRangeStart $lRangeEnd lUsed lMax]
        if {$lNewNumber == 0} {
            incr lFailed
            continue
        }

        set lNewReference "${lPrefix}${lNewNumber}"
        set lUsed($lPrefixKey,$lNewNumber) 1
        if {[catch {$lObject GetOwner} owner] || $owner ne $lPage} {
            incr lFailed
            continue
        }
        set repaint 1
        set change [list $part $lOldReference $lNewReference $occ]
        if {[catch {
            expr {[::PageAutoAnnotate::SetReference $part $lNewReference] && [Matches $part $occ $lNewReference]}
        } lOK] || !$lOK} {
            incr restoreFailures [Restore [list $change]]
            incr lFailed
            continue
        }
        set lMax($lPrefixKey) $lNewNumber
        lappend changes $change
    }

    if {[llength $changes]} {
        if {[catch {::OqtSave::Stage [list $lPage]} detail]} {
            incr restoreFailures [Restore $changes]
            ::OrCADQuickTools::FailedPick
            catch {Menu "View::Zoom::Redraw"}
            set message "\u4F4D\u53F7\u672A\u80FD\u767B\u8BB0\u4E3A\u5F85\u4FDD\u5B58\u3002$detail\n\u5DF2\u5C1D\u8BD5\u6062\u590D\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$restoreFailures\u3002\u8BF7\u6838\u67E5\u540E\u518D\u4FDD\u5B58\u3002"
            puts $message
            catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u4FEE\u6B63\u4F4D\u53F7" -message $message}
            return
        }
        set lUpdated [llength $changes]
        foreach change $changes {puts "\u4FEE\u6B63\u4F4D\u53F7\uFF1A[lindex $change 1] \u2192 [lindex $change 2]"}
    }
    if {$repaint} {catch {Menu "View::Zoom::Redraw"}}
    puts "\u4FEE\u6B63\u4F4D\u53F7\uFF1A\u7B2C $lPageNumber \u9875\uFF0C\u7F16\u53F7\u8303\u56F4 $lRangeStart\u2013$lRangeEnd\uFF0C\u5DF2\u66F4\u65B0 $lUpdated \u4E2A\uFF0C\u539F\u4F4D\u53F7\u5728\u8303\u56F4\u5185 $lAlreadyCorrect \u4E2A\uFF0C\u8DF3\u8FC7 $lSkipped \u4E2A\uFF0C\u5931\u8D25 $lFailed \u4E2A\u3002"
    if {$lFailed > 0} {
        ::OrCADQuickTools::FailedPick
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u4FEE\u6B63\u6240\u9009\u5668\u4EF6\u4F4D\u53F7" \
            -message "\u90E8\u5206\u4F4D\u53F7\u672A\u80FD\u4FEE\u6B63\u3002\u8BF7\u68C0\u67E5\u4F4D\u53F7\u683C\u5F0F\u3001\u5C42\u6B21\u5B9E\u4F8B\u53CA\u5269\u4F59\u7A7A\u53F7\u3002\u591A\u5355\u5143\u5668\u4EF6\u8BF7\u4F7F\u7528\u4F4D\u53F7\u91CD\u6392\u3002\n\n\u5DF2\u66F4\u65B0\uFF1A$lUpdated\n\u539F\u4F4D\u53F7\u5728\u8303\u56F4\u5185\uFF1A$lAlreadyCorrect\n\u8DF3\u8FC7\uFF1A$lSkipped\n\u66F4\u65B0\u6216\u6821\u9A8C\u5931\u8D25\uFF1A$lFailed\n\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$restoreFailures"}
    }
}

# -----------------------------------------------------------------------------
# Synchronize all title blocks in the active design.
# -----------------------------------------------------------------------------

namespace eval ::TitleBlockSync {
    variable ProjectName ""
    variable DialogResult ""
    if {![info exists Busy]} {variable Busy 0}
}

proc ::TitleBlockSync::Enabler {} {
    return 1
}

proc ::TitleBlockSync::GetActiveDesign {} {
    if {![info exists ::DboSession_s_pDboSession]} {
        return "NULL"
    }
    set lSession $::DboSession_s_pDboSession
    catch {DboSession -this $lSession}
    set lDesign "NULL"
    catch {set lDesign [$lSession GetActiveDesign]}
    return $lDesign
}

proc ::TitleBlockSync::GetObjectString {pObject pMethod} {
    if {[catch {::QuickToolsDbo::String $pObject $pMethod} lValue]} {return ""}
    return $lValue
}

proc ::TitleBlockSync::GetCurrentDoc {} {
    set lPage "NULL"
    catch {set lPage [GetActivePage]}
    if {$lPage == "NULL" || $lPage == ""} {
        return ""
    }

    if {![catch {::QuickToolsDbo::Objects $lPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter} lBlocks] &&
        [llength $lBlocks] && ![catch {::QuickToolsDbo::String [lindex $lBlocks 0] GetEffectivePropStringValue Doc} lDoc]} {
        return $lDoc
    }
    return ""
}

proc ::TitleBlockSync::PromptProjectName {} {
    variable DialogOpen
    if {[info exists DialogOpen] && $DialogOpen} {return ""}
    set DialogOpen 1
    set lCode [catch {PromptDialog} lResult]
    set DialogOpen 0
    if {$lCode} {
        catch {destroy .orcadTitleBlockSync}
        error $lResult
    }
    return $lResult
}

proc ::TitleBlockSync::PromptDialog {} {
    variable ProjectName
    variable DialogResult

    if {[catch {package require Tk} lTkError]} {
        puts "\u65E0\u6CD5\u6253\u5F00\u6807\u9898\u680F\u8BBE\u7F6E\u7A97\u53E3\uFF0CTk \u4E0D\u53EF\u7528\u3002$lTkError"
        return ""
    }

    set ProjectName [::TitleBlockSync::GetCurrentDoc]
    set DialogResult ""
    set lWindow .orcadTitleBlockSync
    catch {destroy $lWindow}
    toplevel $lWindow
    wm withdraw $lWindow
    wm title $lWindow "\u540C\u6B65\u6240\u6709\u9875\u9762\u6807\u9898\u680F"
    wm resizable $lWindow 0 0
    wm protocol $lWindow WM_DELETE_WINDOW {
        set ::TitleBlockSync::DialogResult cancel
    }

    label $lWindow.message -text "\u9879\u76EE\u540D\u79F0\uFF08\u5199\u5165\u6BCF\u9875\u6807\u9898\u680F\u7684 Doc \u5B57\u6BB5\uFF09" -anchor w
    entry $lWindow.project -width 48 -textvariable ::TitleBlockSync::ProjectName
    label $lWindow.note -text "\u6BCF\u9875\u7684\u6807\u9898\uFF08Title\uFF09\u5C06\u4E0E\u5BF9\u5E94\u7684\u9875\u540D\uFF08Page Name\uFF09\u540C\u6B65\u3002" -anchor w
    frame $lWindow.buttons
    button $lWindow.buttons.ok -text "\u786E\u5B9A" -width 10 -default active -command {
        set ::TitleBlockSync::DialogResult ok
    }
    button $lWindow.buttons.cancel -text "\u53D6\u6D88" -width 10 -command {
        set ::TitleBlockSync::DialogResult cancel
    }

    pack $lWindow.message -side top -fill x -padx 14 -pady [list 14 5]
    pack $lWindow.project -side top -fill x -padx 14
    pack $lWindow.note -side top -fill x -padx 14 -pady [list 7 12]
    pack $lWindow.buttons.ok $lWindow.buttons.cancel -side left -padx 5
    pack $lWindow.buttons -side bottom -pady [list 0 12]

    bind $lWindow.project <Return> {
        set ::TitleBlockSync::DialogResult ok
    }
    bind $lWindow <Escape> {
        set ::TitleBlockSync::DialogResult cancel
    }
    bind $lWindow <Destroy> {
        if {[string equal %W ".orcadTitleBlockSync"]} {set ::TitleBlockSync::DialogResult cancel}
    }
    ::QuickDialogs::Place $lWindow [::QuickDialogs::Area $lWindow]
    if {![winfo exists $lWindow] || $DialogResult ne ""} {
        catch {destroy $lWindow}
        return ""
    }
    wm deiconify $lWindow
    raise $lWindow
    focus $lWindow.project
    $lWindow.project selection range 0 end
    catch {grab set $lWindow}
    if {$DialogResult eq ""} {tkwait variable ::TitleBlockSync::DialogResult}
    catch {grab release $lWindow}

    set lResult $DialogResult
    set lProjectName [string trim $ProjectName]
    catch {destroy $lWindow}
    if {$lResult != "ok"} {
        return ""
    }
    return $lProjectName
}

proc ::TitleBlockSync::WriteProperty {pObject pName pValue} {
    return [expr {![catch {::QuickToolsDbo::WriteStrings $pObject SetEffectivePropStringValue 1 $pName $pValue}]}]
}

proc ::TitleBlockSync::Run {} {
    ::OrCADQuickTools::EndToolPick
    variable Busy
    if {$Busy} {return}
    set Busy 1
    set lCode [catch {::TitleBlockSync::Execute} lMessage]
    set Busy 0
    if {$lCode} {
        catch {destroy .orcadTitleBlockSync}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u540C\u6B65\u6807\u9898\u680F" -message "\u540C\u6B65\u6807\u9898\u680F\u5931\u8D25\u3002\n$lMessage"}
    }
}

proc ::TitleBlockSync::Execute {} {
    set lDesign [::TitleBlockSync::GetActiveDesign]
    if {$lDesign == "NULL" || $lDesign == ""} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u540C\u6B65\u6807\u9898\u680F" \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u540C\u6B65\u6807\u9898\u680F\u7684\u8BBE\u8BA1\u3002"}
        puts "\u540C\u6B65\u6807\u9898\u680F\uFF1A\u672A\u627E\u5230\u6D3B\u52A8\u8BBE\u8BA1\u3002"
        return
    }

    set lProjectName [::TitleBlockSync::PromptProjectName]
    if {$lProjectName == ""} {
        puts "\u540C\u6B65\u6807\u9898\u680F\uFF1A\u5DF2\u53D6\u6D88\u6216\u672A\u586B\u5199\u9879\u76EE\u540D\u79F0\u3002"
        return
    }

    set lConfirmation [::QuickDialogs::Native tk_messageBox -type okcancel -default cancel -icon question \
        -title "\u540C\u6B65\u6807\u9898\u680F" \
        -message "\u662F\u5426\u66F4\u65B0\u5F53\u524D\u8BBE\u8BA1\u7684\u6240\u6709\u6807\u9898\u680F\uFF1F\n\n\u9879\u76EE\u540D\u79F0\uFF08Doc\uFF09\uFF1A$lProjectName\n\u6807\u9898\uFF08Title\uFF09\uFF1A\u4F7F\u7528\u5404\u9875\u7684\u5B9E\u9645\u9875\u540D"]
    if {$lConfirmation != "ok"} {
        puts "\u5DF2\u53D6\u6D88\u540C\u6B65\u6807\u9898\u680F\u3002"
        return
    }

    set lPageCount 0
    set lTitleBlockCount 0
    set lPageWithoutTitleBlockCount 0
    set lPlan {}
    foreach lPageRecord [::QuickToolsDbo::SchematicPages $lDesign] {
        set lPage [lindex $lPageRecord 1]
        set lPageName [::QuickToolsDbo::String $lPage GetName]
        if {$lPageName eq ""} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u540D\u3002"}
        incr lPageCount
        set lBlocks [::QuickToolsDbo::Objects $lPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter]
        if {![llength $lBlocks]} {incr lPageWithoutTitleBlockCount}
        foreach lBlock $lBlocks {
            foreach {field value} [list Doc $lProjectName Title $lPageName] {
                set old [::QuickToolsDbo::String $lBlock GetEffectivePropStringValue $field]
                if {$old ne $value} {lappend lPlan [list $lPage $lBlock $field $old $value]}
            }
        }
        incr lTitleBlockCount [llength $lBlocks]
    }
    set lJournal {}
    array set changedBlocks {}
    set pages {}
    if {[catch {
        foreach lItem $lPlan {
            foreach {page block field old value} $lItem break
            lappend lJournal [list $block $field $old]
            if {![WriteProperty $block $field $value] ||
                [::QuickToolsDbo::String $block GetEffectivePropStringValue $field] ne $value} {
                error "\u6807\u9898\u680F $field \u5199\u5165\u6216\u56DE\u8BFB\u5931\u8D25\u3002"
            }
            set changedBlocks($block) 1
            lappend pages $page
        }
        set changedCount [::OqtSave::Stage $pages]
    } detail]} {
        set failures [RestoreProperties $lJournal]
        catch {Menu "View::Zoom::Redraw"}
        error "$detail\n\u5DF2\u5C1D\u8BD5\u6062\u590D\u539F\u5C5E\u6027\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$failures\u3002\u8BF7\u6838\u67E5\u540E\u518D\u4FDD\u5B58\u3002"
    }
    set lUpdatedCount [array size changedBlocks]
    if {$lUpdatedCount} {catch {Menu "View::Zoom::Redraw"}}

    if {$lTitleBlockCount == 0} {
        set lIcon warning
        set lMessage "\u672A\u627E\u5230\u6807\u9898\u680F\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u5C5E\u6027\u3002"
    } elseif {!$lUpdatedCount} {
        set lIcon info
        set lMessage "\u6807\u9898\u680F\u5DF2\u7B26\u5408\u8981\u6C42\uFF0C\u65E0\u9700\u4FEE\u6539\u3002"
    } else {
        set lIcon info
        set lMessage "\u6807\u9898\u680F\u540C\u6B65\u5B8C\u6210\u3002\n\n\u603B\u9875\u6570\uFF1A$lPageCount\n\u5DF2\u66F4\u65B0\u6807\u9898\u680F\uFF1A$lUpdatedCount\n\u6CA1\u6709\u6807\u9898\u680F\u7684\u9875\u9762\uFF1A$lPageWithoutTitleBlockCount\n\n[::OqtSave::Hint $changedCount]"
    }
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon $lIcon -title "\u540C\u6B65\u6807\u9898\u680F" -message $lMessage}
    puts "\u6807\u9898\u680F\u540C\u6B65\uFF1A\u5171 $lPageCount \u9875\uFF0C\u6807\u9898\u680F $lTitleBlockCount \u4E2A\uFF0C\u5DF2\u66F4\u65B0 $lUpdatedCount \u4E2A\uFF0C\u7F3A\u5C11\u6807\u9898\u680F $lPageWithoutTitleBlockCount \u9875\uFF0C\u9879\u76EE\u540D\u79F0\uFF08Doc\uFF09\u4E3A $lProjectName\u3002"
}

# -----------------------------------------------------------------------------
# Page-based reference reannotation.
# Each reference prefix has its own 01-99 sequence on each page. Components are
# ordered in horizontal rows, from left to right and then from top to bottom.
# -----------------------------------------------------------------------------

namespace eval ::PageAutoAnnotate {
    variable RowTolerance 25
}

proc ::PageAutoAnnotate::Enabler {} {
    return 1
}

proc ::PageAutoAnnotate::GetPrefix {pReference} {
    if {[regexp {^([^0-9?]+)} [string trim $pReference] lWhole lPrefix]} {
        return [string toupper [string trim $lPrefix]]
    }
    return ""
}

proc ::PageAutoAnnotate::ReferenceForm {reference} {
    if {[regexp {^([^0-9?]+[0-9]+)([A-Za-z]*)$} $reference -> base suffix]} {
        return [list $base $suffix 1]
    }
    if {[regexp {^[^0-9?]+\??$} $reference]} {return [list $reference "" 0]}
    error "\u4E0D\u652F\u6301\u6B64\u4F4D\u53F7\u683C\u5F0F\uFF1A$reference"
}

# Capture's physical-view exporter uses the cached package size and section
# designator. Cache/package identity alone cannot distinguish two copies.
proc ::PageAutoAnnotate::PartPackage {part} {
    set placed [DboPartInstToDboPlacedInst $part]
    if {[::QuickToolsDbo::Null $placed]} {error "\u65E0\u6CD5\u8BFB\u53D6\u5668\u4EF6\u5B9E\u4F8B\u3002"}
    set package [::QuickToolsDbo::Read $placed GetPackage]
    if {[::QuickToolsDbo::Null $package]} {error "\u65E0\u6CD5\u8BFB\u53D6\u7F13\u5B58\u4E2D\u7684\u5668\u4EF6\u5C01\u88C5\u3002"}
    set size [::QuickToolsDbo::Read $package GetSize]
    if {![string is integer -strict $size] || $size < 1} {error "\u65E0\u6CD5\u8BFB\u53D6\u5C01\u88C5\u7684\u5355\u5143\u6570\u91CF\u3002"}
    return [list $placed $package $size]
}

proc ::PageAutoAnnotate::PackageMember {part occurrence {packageInfo {}}} {
    if {$packageInfo eq ""} {set packageInfo [PartPackage $part]}
    foreach {placed package size} $packageInfo break
    if {$size <= 1} {error "\u591A\u4E2A\u5668\u4EF6\u5171\u7528\u540C\u4E00\u4F4D\u53F7\uFF0C\u4F46\u5C01\u88C5\u53EA\u6709\u4E00\u4E2A\u5355\u5143\u3002\u8BF7\u5148\u5904\u7406\u91CD\u53F7\u3002"}
    set unit [string trim [::QuickToolsDbo::String $placed GetDeviceDesignator]]
    if {$unit eq ""} {error "\u65E0\u6CD5\u786E\u5B9A\u5668\u4EF6\u7684\u5355\u5143\u6807\u8BC6\u3002"}
    if {![::QuickToolsDbo::Null $occurrence]} {
        set occurrenceUnit [string trim [::QuickToolsDbo::String $occurrence GetDesignator]]
        if {![string equal -nocase $unit $occurrenceUnit]} {
            error "\u5668\u4EF6\u5B9E\u4F8B\u4E0E\u5C42\u6B21\u5B9E\u4F8B\u7684\u5355\u5143\u6807\u8BC6\u4E0D\u4E00\u81F4\u3002"
        }
    }
    return [list $package $size [string toupper $unit]]
}

proc ::PageAutoAnnotate::ConfirmGroup {records skipName} {
    upvar 1 $skipName skip
    set skip ""
    set members {}
    set package ""
    array set usedUnits {}
    set groupSize [llength $records]
    foreach record $records {
        set suffixes {}
        foreach original [lrange $record 7 8] {
            if {$original ne ""} {
                lappend suffixes [lindex [ReferenceForm $original] 1]
            }
        }
        set identity {}
        set effective [lindex $record 8]
        if {$effective eq ""} {set effective [lindex $record 7]}
        set part [lindex $record 0]
        if {![lindex [ReferenceForm $effective] 2]} {
            if {[catch {PartPackage $part} packageInfo]} {
                set skip "\u65E0\u6CD5\u6838\u5B9E\u672A\u7F16\u53F7\u5668\u4EF6\u7684\u5355\u5143\u6570\u91CF\uFF0C\u5DF2\u4FDD\u7559\u539F\u4F4D\u53F7\u3002$packageInfo"
                return $records
            }
            if {[lindex $packageInfo 2] > 1} {
                error "\u8BF7\u5148\u4E3A\u591A\u5355\u5143\u5668\u4EF6\u8BBE\u7F6E\u5171\u7528\u4F4D\u53F7\uFF0C\u518D\u6267\u884C\u91CD\u6392\u3002"
            }
        }
        if {$groupSize > 1 || [join $suffixes {}] ne ""} {
            set packageInfo [PartPackage $part]
            if {$groupSize == 1 && [lindex $packageInfo 2] == 1} {
                set skip "\u5355\u5355\u5143\u5668\u4EF6\u7684\u4F4D\u53F7\u5E26\u5B57\u6BCD\u540E\u7F00\uFF0C\u5DF2\u4FDD\u7559\u539F\u4F4D\u53F7\u3002"
                return $records
            }
            set identity [PackageMember $part [lindex $record 6] $packageInfo]
            foreach {cache size unit} $identity break
            if {$package ne "" && $cache ne $package} {error "\u540C\u4E00\u4F4D\u53F7\u5BF9\u5E94\u4E0D\u540C\u5C01\u88C5\uFF0C\u8BF7\u5148\u5904\u7406\u91CD\u53F7\u3002"}
            if {[info exists usedUnits($unit)]} {error "\u5355\u5143 $unit \u91CD\u590D\u51FA\u73B0\uFF0C\u8BF7\u6838\u5BF9\u4F4D\u53F7\u3002"}
            foreach suffix $suffixes {
                if {$suffix ne "" && ![string equal -nocase $unit $suffix]} {
                    error "\u4F4D\u53F7\u540E\u7F00 $suffix \u4E0E\u5C01\u88C5\u5355\u5143 $unit \u4E0D\u4E00\u81F4\u3002"
                }
            }
            set package $cache
            set usedUnits($unit) 1
            if {[array size usedUnits] > $size} {error "\u5171\u7528\u8BE5\u4F4D\u53F7\u7684\u5355\u5143\u6570\u91CF\u8D85\u51FA\u5C01\u88C5\u5B9A\u4E49\u3002"}
        }
        lappend members [linsert $record end $identity]
    }
    return $members
}

proc ::PageAutoAnnotate::CheckGroupMember {record} {
    set expected [lindex $record 9]
    if {$expected ne "" && [PackageMember [lindex $record 0] [lindex $record 6]] ne $expected} {
        error "[lindex $record 2] \u7684\u5668\u4EF6 [lindex $record 7] \u5728\u91CD\u6392\u671F\u95F4\u53D1\u751F\u4E86\u5355\u5143\u53D8\u5316\u3002"
    }
}

proc ::PageAutoAnnotate::ReferenceTarget {base original} {
    return "$base[lindex [ReferenceForm $original] 1]"
}

proc ::PageAutoAnnotate::GetCoordinates {pPart pStatus} {
    set lLocation "NULL"
    if {![catch {set lLocation [$pPart GetLocation $pStatus]}] &&
        $lLocation != "NULL" && $lLocation != ""} {
        if {![catch {
            set lX [DboTclHelper_sGetCPointX $lLocation]
            set lY [DboTclHelper_sGetCPointY $lLocation]
        }]} {
            return [list $lX $lY]
        }
    }

    set lBoundingBox "NULL"
    if {![catch {set lBoundingBox [$pPart GetBoundingBox]}] &&
        $lBoundingBox != "NULL" && $lBoundingBox != ""} {
        if {![catch {
            set lTopLeft [DboTclHelper_sGetCRectTopLeft $lBoundingBox]
            set lX [DboTclHelper_sGetCPointX $lTopLeft]
            set lY [DboTclHelper_sGetCPointY $lTopLeft]
        }]} {
            return [list $lX $lY]
        }
    }
    return [list 0 0]
}

proc ::PageAutoAnnotate::CompareYX {pLeft pRight} {
    set lLeftY [lindex $pLeft 2]
    set lRightY [lindex $pRight 2]
    if {$lLeftY < $lRightY} {
        return -1
    }
    if {$lLeftY > $lRightY} {
        return 1
    }
    set lLeftX [lindex $pLeft 1]
    set lRightX [lindex $pRight 1]
    if {$lLeftX < $lRightX} {
        return -1
    }
    if {$lLeftX > $lRightX} {
        return 1
    }
    return [string compare [lindex $pLeft 0] [lindex $pRight 0]]
}

proc ::PageAutoAnnotate::CompareX {pLeft pRight} {
    set lLeftX [lindex $pLeft 1]
    set lRightX [lindex $pRight 1]
    if {$lLeftX < $lRightX} {
        return -1
    }
    if {$lLeftX > $lRightX} {
        return 1
    }
    set lLeftY [lindex $pLeft 2]
    set lRightY [lindex $pRight 2]
    if {$lLeftY < $lRightY} {
        return -1
    }
    if {$lLeftY > $lRightY} {
        return 1
    }
    return [string compare [lindex $pLeft 0] [lindex $pRight 0]]
}

proc ::PageAutoAnnotate::SortSpatial {pRecords} {
    variable RowTolerance
    set lByY [lsort -command ::PageAutoAnnotate::CompareYX $pRecords]
    set lResult {}
    set lRow {}
    set lRowAnchorY 0

    foreach lRecord $lByY {
        set lY [lindex $lRecord 2]
        if {[llength $lRow] == 0} {
            set lRow [list $lRecord]
            set lRowAnchorY $lY
        } elseif {[expr {abs($lY - $lRowAnchorY)}] <= $RowTolerance} {
            lappend lRow $lRecord
        } else {
            set lResult [concat $lResult [lsort -command ::PageAutoAnnotate::CompareX $lRow]]
            set lRow [list $lRecord]
            set lRowAnchorY $lY
        }
    }
    if {[llength $lRow] > 0} {
        set lResult [concat $lResult [lsort -command ::PageAutoAnnotate::CompareX $lRow]]
    }
    return $lResult
}

proc ::PageAutoAnnotate::CompareBucketKeys {pLeft pRight} {
    set lLeftPage [lindex $pLeft 0]
    set lRightPage [lindex $pRight 0]
    if {$lLeftPage < $lRightPage} {
        return -1
    }
    if {$lLeftPage > $lRightPage} {
        return 1
    }
    return [string compare [lindex $pLeft 1] [lindex $pRight 1]]
}

proc ::PageAutoAnnotate::ReadReferenceProperty {pObject} {
    if {[catch {::QuickToolsDbo::String $pObject GetEffectivePropStringValue Reference} lText]} {
        return [list 0 ""]
    }
    return [list 1 $lText]
}

proc ::PageAutoAnnotate::CollectPartOccurrences {pDesign pStatus pOccurrencesName} {
    upvar 1 $pOccurrencesName lOccurrences
    array set lOccurrences {}
    if {[catch {set lReused [$pDesign DesignHasReusedSchematics]}]} {
        return "\u65E0\u6CD5\u68C0\u67E5\u539F\u7406\u56FE\u7684\u5C42\u6B21\u590D\u7528\u60C5\u51B5\uFF0C\u5DF2\u505C\u6B62\u91CD\u6392\u3002"
    }
    if {$lReused} {
        return "\u68C0\u6D4B\u5230\u91CD\u590D\u5F15\u7528\u7684\u539F\u7406\u56FE\uFF0C\u65E0\u6CD5\u5B89\u5168\u91CD\u6392\u5C42\u6B21\u5B9E\u4F8B\u7684\u4F4D\u53F7\u3002"
    }
    # Capture may still display occurrence-level Reference values even when
    # DesignHasOccurrenceProperties reports false.  Build the root occurrence
    # and enumerate it unconditionally so mixed instance/occurrence designs do
    # not update only a subset of the visible references.
    if {[catch {set lRootExists [$pDesign IsRootOccurrenceExisting]}]} {
        return "\u65E0\u6CD5\u68C0\u67E5\u8BBE\u8BA1\u7684\u6839\u5C42\u6B21\u5B9E\u4F8B\u3002"
    }
    if {!$lRootExists} {
        set lRoot "NULL"
        if {[catch {set lRoot [$pDesign GetRootOccurrence $pStatus]}] ||
            $lRoot == "NULL" || $lRoot == ""} {
            return "\u65E0\u6CD5\u5EFA\u7ACB\u8BBE\u8BA1\u7684\u6839\u5C42\u6B21\u5B9E\u4F8B\u3002"
        }
    }
    if {[catch {DboDesignOccurrencesIter quickToolsOccurrencesIter $pDesign}]} {
        return "\u65E0\u6CD5\u8BFB\u53D6\u8BBE\u8BA1\u4E2D\u7684\u5C42\u6B21\u5B9E\u4F8B\u3002"
    }
    set lError ""
    if {[catch {
        array set lSeen {}
        while {1} {
            set lOccurrence [::QuickToolsDbo::Next quickToolsOccurrencesIter NextOccurrence]
            if {[::QuickToolsDbo::Null $lOccurrence]} {break}
            if {[info exists lSeen($lOccurrence)]} {error "\u8BFB\u53D6\u5C42\u6B21\u5B9E\u4F8B\u65F6\u91CD\u590D\u8FD4\u56DE\u4E86\u540C\u4E00\u5BF9\u8C61\u3002"}
            set lSeen($lOccurrence) 1
            set lPart [$lOccurrence GetPartInst $pStatus]
            if {![::QuickToolsDbo::Null $lPart]} {
                ::QuickToolsDbo::Check $pStatus GetPartInst
                if {[::OrCADQuickTools::IsPlacedPart $lPart]} {
                    if {[info exists lOccurrences($lPart)]} {
                        error "\u540C\u4E00\u5668\u4EF6\u5BF9\u5E94\u591A\u4E2A\u5C42\u6B21\u5B9E\u4F8B\u3002"
                    }
                    set lOccurrences($lPart) $lOccurrence
                }
            }
        }
    } lReadError]} {
        set lError "\u65E0\u6CD5\u8BFB\u53D6\u8BBE\u8BA1\u4E2D\u7684\u5C42\u6B21\u5B9E\u4F8B\u3002$lReadError"
    }
    catch {rename quickToolsOccurrencesIter {}}
    return $lError
}

proc ::PageAutoAnnotate::SetReference {pPart pReference {pExpected ""}} {
    if {$pExpected eq ""} {set pExpected $pReference}
    if {[catch {::QuickToolsDbo::WriteStrings $pPart SetReference 1 $pReference}]} {return 0}
    set lVisible [::PageAutoAnnotate::ReadReferenceProperty $pPart]
    if {![lindex $lVisible 0] || ![string equal -nocase [lindex $lVisible 1] $pExpected]} {
        if {![::TitleBlockSync::WriteProperty $pPart "Reference" $pExpected]} {
            puts "\u5199\u5165\u4F4D\u53F7\u5C5E\u6027\u5931\u8D25\uFF0C\u76EE\u6807\u4F4D\u53F7\u4E3A $pExpected\u3002"
            return 0
        }
        set lVisible [::PageAutoAnnotate::ReadReferenceProperty $pPart]
    }
    if {![lindex $lVisible 0] || ![string equal -nocase [lindex $lVisible 1] $pExpected]} {
        puts "\u4F4D\u53F7\u56DE\u8BFB\u5931\u8D25\uFF0C\u9884\u671F $pExpected\uFF0C\u5B9E\u9645\u4E3A [lindex $lVisible 1]\u3002"
        return 0
    }
    return 1
}

proc ::PageAutoAnnotate::ApplyReferenceToGroup {pRecords pReference} {
    foreach lRecord $pRecords {
        set lPart [lindex $lRecord 0]
        if {![SetReference $lPart $pReference [ReferenceTarget $pReference [lindex $lRecord 7]]]} {
            return 0
        }
        set lOccurrence [lindex $lRecord 6]
        if {$lOccurrence != "" && $lOccurrence != "NULL" &&
            ![SetReference $lOccurrence $pReference [ReferenceTarget $pReference [lindex $lRecord 8]]]} {
            return 0
        }
        CheckGroupMember $lRecord
    }
    return 1
}

proc ::PageAutoAnnotate::ReadTitleProperty {pTitleBlock pName} {
    if {[catch {::QuickToolsDbo::String $pTitleBlock GetEffectivePropStringValue $pName} lText]} {
        return [list 0 ""]
    }
    return [list 1 $lText]
}

proc ::PageAutoAnnotate::ReadPageTitleBlocks {pPage} {
    set lRecords {}
    foreach lTitleBlock [::QuickToolsDbo::Objects $pPage NewTitleBlocksIter NextTitleBlock delete_DboPageTitleBlocksIter] {
        set lOldVisibleNumber [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Number"]
        set lOldVisibleCount [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Count"]
        lappend lRecords [list $lTitleBlock $lOldVisibleNumber $lOldVisibleCount]
    }
    return $lRecords
}

proc ::PageAutoAnnotate::ApplyPageNumbers {pPagePlan pPageCount pJournalName} {
    upvar 1 $pJournalName lJournal
    set pages {}
    foreach lPageRecord $pPagePlan {
        set lNumber [lindex $lPageRecord 3]
        set lPageName [lindex $lPageRecord 2]
        foreach lTitleRecord [lindex $lPageRecord 5] {
            set lTitleBlock [lindex $lTitleRecord 0]
            foreach {lProperty lValue lOldIndex} [list "Page Number" $lNumber 1 "Page Count" $pPageCount 2] {
                set old [lindex [lindex $lTitleRecord $lOldIndex] 1]
                if {$old eq $lValue} {continue}
                lappend lJournal [list $lTitleBlock $lProperty $old]
                lappend pages [lindex $lPageRecord 1]
                if {![::TitleBlockSync::WriteProperty $lTitleBlock $lProperty $lValue]} {
                    error "\u65E0\u6CD5\u66F4\u65B0 $lPageName \u6807\u9898\u680F\u4E2D\u7684 $lProperty\u3002"
                }
            }
            set lVisibleNumber [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Number"]
            set lVisibleCount [::PageAutoAnnotate::ReadTitleProperty $lTitleBlock "Page Count"]
            if {![lindex $lVisibleNumber 0] || [lindex $lVisibleNumber 1] ne $lNumber ||
                ![lindex $lVisibleCount 0] || [lindex $lVisibleCount 1] ne $pPageCount} {
                error "$lPageName \u7684\u9875\u7801\u548C\u603B\u9875\u6570\u6821\u9A8C\u5931\u8D25\u3002\n\u9884\u671F\uFF1A$lNumber / $pPageCount\n\u5B9E\u9645\uFF1A[lindex $lVisibleNumber 1] / [lindex $lVisibleCount 1]"
            }
            catch {puts "\u9875\u7801\u6821\u9A8C\u901A\u8FC7\uFF1A$lPageName \u2192 $lNumber / $pPageCount"}
        }
    }
    return [::OqtSave::Stage $pages]
}

proc ::TitleBlockSync::RestoreProperties {pJournal} {
    set lFailures 0
    for {set i [expr {[llength $pJournal] - 1}]} {$i >= 0} {incr i -1} {
        foreach {lTitleBlock lProperty lOriginal} [lindex $pJournal $i] break
        if {![catch {::QuickToolsDbo::String $lTitleBlock GetEffectivePropStringValue $lProperty} current] &&
            $current eq $lOriginal} {continue}
        if {[catch {
            if {![::TitleBlockSync::WriteProperty $lTitleBlock $lProperty $lOriginal]} {error "\u6062\u590D\u539F\u5C5E\u6027\u65F6\u5199\u5165\u5931\u8D25\u3002"}
            set lRestored [::QuickToolsDbo::String $lTitleBlock GetEffectivePropStringValue $lProperty]
            if {$lRestored ne $lOriginal} {
                error "\u6062\u590D\u539F\u5C5E\u6027\u540E\u56DE\u8BFB\u6821\u9A8C\u5931\u8D25\u3002"
            }
        }]} {incr lFailures}
    }
    return $lFailures
}

# NewPagesIter is a database iterator, not the Project Manager's visible order.
# Compare names naturally: P2 < P10, 2 < 10, and Alpha < Beta.
# Refuse empty or naturally equivalent names rather than guessing their order.
proc ::PageAutoAnnotate::CompareNaturalPageNames {pLeft pRight} {
    set lLeft [string trim $pLeft]
    set lRight [string trim $pRight]
    while {$lLeft != "" && $lRight != ""} {
        set lLeftNumber [regexp {^([0-9]+)} $lLeft lMatch lLeftChunk]
        if {!$lLeftNumber} {
            regexp {^([^0-9]+)} $lLeft lMatch lLeftChunk
        }
        set lRightNumber [regexp {^([0-9]+)} $lRight lMatch lRightChunk]
        if {!$lRightNumber} {
            regexp {^([^0-9]+)} $lRight lMatch lRightChunk
        }

        if {$lLeftNumber != $lRightNumber} {
            if {$lLeftNumber} {return -1}
            return 1
        }
        if {$lLeftNumber} {
            regsub {^0+} $lLeftChunk "" lLeftDigits
            regsub {^0+} $lRightChunk "" lRightDigits
            if {$lLeftDigits == ""} {set lLeftDigits "0"}
            if {$lRightDigits == ""} {set lRightDigits "0"}
            set lComparison [expr {[string length $lLeftDigits] - [string length $lRightDigits]}]
            if {$lComparison == 0} {
                set lComparison [string compare $lLeftDigits $lRightDigits]
            }
        } else {
            set lComparison [string compare [string toupper $lLeftChunk] [string toupper $lRightChunk]]
        }
        if {$lComparison < 0} {return -1}
        if {$lComparison > 0} {return 1}
        set lLeft [string range $lLeft [string length $lLeftChunk] end]
        set lRight [string range $lRight [string length $lRightChunk] end]
    }
    if {$lLeft == "" && $lRight == ""} {return 0}
    if {$lLeft == ""} {return -1}
    return 1
}

proc ::PageAutoAnnotate::ComparePageRecords {pLeft pRight} {
    return [::PageAutoAnnotate::CompareNaturalPageNames [lindex $pLeft 2] [lindex $pRight 2]]
}

proc ::PageAutoAnnotate::ResolveNamedPageOrder {pPagePlan pInvalidPagesName} {
    upvar 1 $pInvalidPagesName lInvalidPages

    foreach lPageRecord $pPagePlan {
        set lPageName [string trim [lindex $lPageRecord 2]]
        if {$lPageName == ""} {
            lappend lInvalidPages "\u6709\u9875\u9762\u7684\u9875\u540D\u4E3A\u7A7A\u3002"
        }
    }
    if {[llength $lInvalidPages] > 0} {
        return {}
    }
    set lSortable [lsort -command ::PageAutoAnnotate::ComparePageRecords $pPagePlan]
    set lPreviousName ""
    foreach lPageRecord $lSortable {
        set lPageName [lindex $lPageRecord 2]
        if {$lPreviousName != "" &&
            [::PageAutoAnnotate::CompareNaturalPageNames $lPreviousName $lPageName] == 0} {
            lappend lInvalidPages "$lPageName \u4E0E $lPreviousName \u7684\u6392\u5E8F\u4F4D\u7F6E\u76F8\u540C\uFF0C\u8BF7\u68C0\u67E5\u9875\u540D\u3002"
        }
        set lPreviousName $lPageName
    }
    if {[llength $lInvalidPages] > 0} {return {}}

    set lOrderedPlan {}
    set lNewNumber 0
    foreach lPageRecord $lSortable {
        incr lNewNumber
        lappend lOrderedPlan [lreplace $lPageRecord 3 3 $lNewNumber]
    }
    return $lOrderedPlan
}

proc ::PageAutoAnnotate::CollectDesign {pDesign pStatus pMode pRecordsName pPrefixName pOldReferenceName pOrderName pExistingName pPagesName pInvalidPagesName pSkippedGroupsName pStatsName} {
    upvar 1 $pRecordsName lGroupRecords
    upvar 1 $pPrefixName lGroupPrefix
    upvar 1 $pOldReferenceName lGroupOldReference
    upvar 1 $pOrderName lGroupOrder
    upvar 1 $pExistingName lExistingOwners
    upvar 1 $pPagesName lPageOccurrences
    upvar 1 $pInvalidPagesName lInvalidPages
    upvar 1 $pSkippedGroupsName lSkippedGroups
    upvar 1 $pStatsName lStats

    array set lGroupRecords {}
    array set lGroupPrefix {}
    array set lGroupOldReference {}
    array set lExistingOwners {}
    array set lPageOccurrences {}
    array set lSkippedGroups {}
    set lGroupOrder {}
    set lInvalidPages {}
    set lPageCount 0
    set lPartCount 0
    set lSkippedCount 0

    array set lPartOccurrences {}
    set lOccurrenceError [::PageAutoAnnotate::CollectPartOccurrences $pDesign $pStatus lPartOccurrences]
    if {$lOccurrenceError != ""} {
        lappend lInvalidPages $lOccurrenceError
        set lStats [list 0 0 0]
        return 0
    }
    set lOccurrenceMode [expr {[array size lPartOccurrences] > 0}]

    foreach lPageRecord [::QuickToolsDbo::SchematicPages $pDesign] {
        set lPage [lindex $lPageRecord 1]
        incr lPageCount
        set lPageName [::TitleBlockSync::GetObjectString $lPage GetName]
        if {$lPageName eq ""} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u540D\u3002"}
        set lPageNumber [::PageReferenceFix::GetCurrentPageNumber $lPage $pStatus]
        if {$lPageNumber <= 0} {
            lappend lInvalidPages "$lPageName \u7F3A\u5C11\u6709\u6548\u7684\u9875\u7801\uFF08Page Number\uFF09\u3002"
        } else {
            lappend lPageOccurrences($lPageNumber) $lPageName
        }
        if {[catch {::QuickToolsDbo::Objects $lPage NewPartInstsIter NextPartInst delete_DboPagePartInstsIter} lParts]} {
            error "\u65E0\u6CD5\u8BFB\u53D6 $lPageName \u7684\u5668\u4EF6\u3002$lParts"
        }
        foreach lPart $lParts {
            if {![::OrCADQuickTools::IsPlacedPart $lPart]} {
                incr lSkippedCount
                continue
            }
            set lPartReference [::PageReferenceFix::GetReference $lPart]
            if {$lPartReference eq ""} {error "$lPageName \u4E2D\u6709\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u3002"}
            set lOccurrence ""
            set lOccurrenceReference ""
            if {[info exists lPartOccurrences($lPart)]} {
                set lOccurrence $lPartOccurrences($lPart)
                set lOccurrenceValue [::PageAutoAnnotate::ReadReferenceProperty $lOccurrence]
                if {![lindex $lOccurrenceValue 0] || [lindex $lOccurrenceValue 1] eq ""} {
                    error "$lPageName \u4E2D\u7684 $lPartReference \u65E0\u6CD5\u8BFB\u53D6\u5C42\u6B21\u5B9E\u4F8B\u4F4D\u53F7\u3002"
                }
                set lOccurrenceReference [lindex $lOccurrenceValue 1]
            } elseif {$lOccurrenceMode} {
                error "$lPageName \u4E2D\u7684 $lPartReference \u7F3A\u5C11\u5BF9\u5E94\u7684\u5C42\u6B21\u5B9E\u4F8B\u3002"
            }
            set lOldReference $lPartReference
            if {$lOccurrenceReference ne ""} {set lOldReference $lOccurrenceReference}
            if {[catch {
                foreach {lBase lSuffix lAssigned} [ReferenceForm $lOldReference] break
                set lInstanceBase [lindex [ReferenceForm $lPartReference] 0]
            } lError]} {error "$lPageName\uFF1A$lError"}
            set lPrefix [GetPrefix $lBase]
            set lReferenceKey [list $lPrefix [string toupper $lBase]]
            set lGroupKey $lReferenceKey
            if {!$lAssigned} {lappend lGroupKey $lPart}
            if {![info exists lGroupRecords($lGroupKey)]} {
                set lGroupPrefix($lGroupKey) $lPrefix
                set lGroupOldReference($lGroupKey) $lBase
                lappend lGroupOrder $lGroupKey
            }
            foreach {lX lY} [GetCoordinates $lPart $pStatus] break
            lappend lGroupRecords($lGroupKey) [list $lPart $lPageNumber $lPageName $lX $lY $lPage $lOccurrence $lPartReference $lOccurrenceReference]
            # Record the page of each alias, including units on other sheets.
            set lOwner [list $lGroupKey $lPageNumber $lPageName]
            lappend lExistingOwners($lReferenceKey) $lOwner
            set lInstanceKey [list [GetPrefix $lInstanceBase] [string toupper $lInstanceBase]]
            if {$lInstanceKey ne $lReferenceKey} {lappend lExistingOwners($lInstanceKey) $lOwner}
            incr lPartCount
        }
    }
    foreach key $lGroupOrder {
        if {[catch {ConfirmGroup $lGroupRecords($key) skipReason} members]} {
            set pageNames {}
            foreach record $lGroupRecords($key) {lappend pageNames [lindex $record 2]}
            set pages [join [lsort -unique $pageNames] { / }]
            lappend lInvalidPages "$lGroupOldReference($key)\uFF08$pages\uFF09\uFF1A$members"
        } elseif {$skipReason ne ""} {
            set lSkippedGroups($key) $skipReason
        } else {
            set lGroupRecords($key) $members
        }
    }
    set lStats [list $lPageCount $lPartCount $lSkippedCount]
    if {$pMode == "all" && $lPageCount == 0} {
        return 0
    }
    foreach lPageNumber [array names lPageOccurrences] {
        if {[llength $lPageOccurrences($lPageNumber)] > 1} {
            lappend lInvalidPages "\u9875\u7801 $lPageNumber \u91CD\u590D\uFF0C\u8BF7\u68C0\u67E5 [join $lPageOccurrences($lPageNumber) { / }]\u3002"
        }
    }
    return 1
}

# Reassigned groups vacate their old numbers, even for swaps and linked units.
# All other owners keep their instance and occurrence numbers.
proc ::PageAutoAnnotate::ReservedPages {key ownersName selectedName} {
    upvar 1 $ownersName owners $selectedName selected
    if {![info exists owners($key)]} {return {}}
    set pages {}
    foreach owner $owners($key) {
        foreach {group number name} $owner break
        if {![info exists selected($group)]} {
            lappend pages "\u7B2C $number \u9875\uFF08$name\uFF09"
        }
    }
    return [lsort -unique -dictionary $pages]
}

proc ::PageAutoAnnotate::RestoreOriginalReferences {pPlan pRecordsName} {
    upvar 1 $pRecordsName lGroupRecords
    set lFailures 0
    foreach lItem $pPlan {
        set lGroupKey [lindex $lItem 0]
        foreach lRecord $lGroupRecords($lGroupKey) {
            set lOld [lindex $lRecord 7]
            if {[catch {SetReference [lindex $lRecord 0] [lindex [ReferenceForm $lOld] 0] $lOld} lOK] || !$lOK} {
                incr lFailures
            }
            set lOccurrence [lindex $lRecord 6]
            set lOld [lindex $lRecord 8]
            if {$lOccurrence != "" && $lOccurrence != "NULL" &&
                ([catch {SetReference $lOccurrence [lindex [ReferenceForm $lOld] 0] $lOld} lOK] || !$lOK)} {
                incr lFailures
            }
            if {[catch {CheckGroupMember $lRecord}]} {incr lFailures}
        }
    }
    return $lFailures
}

proc ::PageAutoAnnotate::Run {pMode} {
    ::OrCADQuickTools::EndToolPick
    variable Busy
    if {[info exists Busy] && $Busy} {return}
    set Busy 1
    set title "\u91CD\u6392\u5668\u4EF6\u4F4D\u53F7"
    set code [catch {
        if {$pMode eq "pages"} {
            set title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570"
            ResetPageNumbers
        } else {
            Reannotate $pMode
        }
    } message]
    set Busy 0
    if {$code} {
        if {$pMode eq "pages"} {
            set message "\u9875\u7801\u91CD\u7F6E\u672A\u5B8C\u6210\u3002\u8BF7\u68C0\u67E5\u539F\u7406\u56FE\u548C\u6807\u9898\u680F\u3002\n\n$message"
        } else {
            set message "\u4F4D\u53F7\u91CD\u6392\u672A\u5B8C\u6210\u3002\u8BF7\u68C0\u67E5\u8BBE\u8BA1\u548C\u539F\u7406\u56FE\u9875\u3002\n\n$message"
        }
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $title -message $message}
    }
}

proc ::PageAutoAnnotate::Reannotate {pMode {approved {}}} {
    set lTitle "\u91CD\u6392\u5668\u4EF6\u4F4D\u53F7"
    set lDesign [::TitleBlockSync::GetActiveDesign]
    if {$lDesign == "NULL" || $lDesign == ""} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title $lTitle \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u91CD\u6392\u4F4D\u53F7\u7684\u8BBE\u8BA1\u3002"}
        puts "\u4F4D\u53F7\u91CD\u6392\uFF1A\u672A\u627E\u5230\u6D3B\u52A8\u8BBE\u8BA1\u3002"
        return
    }

    set lCurrentPage "NULL"
    catch {set lCurrentPage [GetActivePage]}
    if {$pMode == "current" && ($lCurrentPage == "NULL" || $lCurrentPage == "")} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title $lTitle \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u91CD\u6392\u4F4D\u53F7\u7684\u539F\u7406\u56FE\u9875\u3002"}
        return
    }

    set lStatus [DboState]
    set lCurrentPageName ""
    set lCurrentPageNumber 0
    if {$pMode == "current"} {
        set lCurrentPageName [::TitleBlockSync::GetObjectString $lCurrentPage "GetName"]
        if {[catch {::PageReferenceFix::GetCurrentPageNumber $lCurrentPage $lStatus} lCurrentPageNumber] ||
            $lCurrentPageNumber <= 0} {
            catch {$lStatus -delete}
            catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
                -message "\u65E0\u6CD5\u786E\u5B9A\u5F53\u524D\u9875\u7801\uFF0C\u8BF7\u68C0\u67E5\u6807\u9898\u680F\u4E2D\u7684 Page Number\u3002"}
            return
        }
    }

    array set lGroupRecords {}
    array set lGroupPrefix {}
    array set lGroupOldReference {}
    array set lExistingOwners {}
    array set lPageOccurrences {}
    array set lSkippedGroups {}
    set lGroupOrder {}
    set lInvalidPages {}
    set lStats {}
    set lReadCode [catch {::PageAutoAnnotate::CollectDesign $lDesign $lStatus $pMode \
        lGroupRecords lGroupPrefix lGroupOldReference lGroupOrder \
        lExistingOwners lPageOccurrences lInvalidPages lSkippedGroups lStats} lReadResult]
    if {$lReadCode || !$lReadResult} {
        catch {$lStatus -delete}
        set lDetail [join $lInvalidPages {, }]
        if {$lReadCode} {set lDetail $lReadResult}
        if {$lDetail == ""} {set lDetail "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u9762\u3002"}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u8BFB\u53D6\u8BBE\u8BA1\u5931\u8D25\uFF0C\u672A\u4F5C\u4EFB\u4F55\u4FEE\u6539\u3002\n\n$lDetail"}
        return
    }

    if {[llength $lInvalidPages] > 0} {
        catch {$lStatus -delete}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u4F4D\u53F7\u91CD\u6392\u5DF2\u505C\u6B62\uFF0C\u672A\u4F5C\u4EFB\u4F55\u4FEE\u6539\u3002\u8BF7\u68C0\u67E5\u4EE5\u4E0B\u9879\u76EE\u3002\n\n[join $lInvalidPages "\n"]"}
        return
    }

    array set lBuckets {}
    array set lSelectedGroups {}
    array set lAnchorPageName {}
    set lSkippedInScope {}
    set retained {}; set reserved {}
    foreach lGroupKey $lGroupOrder {
        set lAnchor ""
        foreach lRecord $lGroupRecords($lGroupKey) {
            set lPageNumber [lindex $lRecord 1]
            set lPageName [lindex $lRecord 2]
            set lX [lindex $lRecord 3]
            set lY [lindex $lRecord 4]
            if {$pMode == "current" &&
                !($lPageNumber == $lCurrentPageNumber && [string equal $lPageName $lCurrentPageName])} {
                continue
            }
            if {$lPageNumber <= 0} {
                continue
            }
            if {$lAnchor == "" ||
                $lPageNumber < [lindex $lAnchor 0] ||
                ($lPageNumber == [lindex $lAnchor 0] && $lY < [lindex $lAnchor 3]) ||
                ($lPageNumber == [lindex $lAnchor 0] && $lY == [lindex $lAnchor 3] && $lX < [lindex $lAnchor 2])} {
                set lAnchor [list $lPageNumber $lPageName $lX $lY]
            }
        }
        if {$lAnchor != ""} {
            if {[info exists lSkippedGroups($lGroupKey)]} {
                set lRecord [lindex $lGroupRecords($lGroupKey) 0]
                set lRef [lindex $lRecord 8]
                if {$lRef eq ""} {set lRef [lindex $lRecord 7]}
                lappend retained [list [lindex $lAnchor 0] [lindex $lAnchor 1] $lRef $lSkippedGroups($lGroupKey)]
                lappend lSkippedInScope "[lindex $lAnchor 1] / $lRef: $lSkippedGroups($lGroupKey)"
                continue
            }
            set lSelectedGroups($lGroupKey) 1
            set lPageNumber [lindex $lAnchor 0]
            set lPageName [lindex $lAnchor 1]
            set lPrefix $lGroupPrefix($lGroupKey)
            set lBucketKey [list $lPageNumber $lPrefix]
            lappend lBuckets($lBucketKey) [list $lGroupKey [lindex $lAnchor 2] [lindex $lAnchor 3]]
            set lAnchorPageName($lGroupKey) $lPageName
        }
    }

    set lSkipSummary ""
    if {[llength $lSkippedInScope]} {
        if {![llength $approved]} {foreach lSkipped $lSkippedInScope {puts "\u4F4D\u53F7\u91CD\u6392\u9884\u89C8\uFF1A\u4FDD\u7559 $lSkipped"}}
        set lSkipSummary "\n\u4FDD\u7559\u539F\u4F4D\u53F7\uFF1A[llength $lSkippedInScope] \u4E2A\n[join [lrange $lSkippedInScope 0 4] \n]"
        if {[llength $lSkippedInScope] > 5} {append lSkipSummary "\n\u5176\u4F59\u6761\u76EE\u8BF7\u67E5\u770B\u547D\u4EE4\u7A97\u53E3\u3002"}
    }
    if {[array size lSelectedGroups] == 0} {
        catch {$lStatus -delete}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title $lTitle \
            -message "\u5F53\u524D\u8303\u56F4\u5185\u6CA1\u6709\u53EF\u91CD\u6392\u7684\u5668\u4EF6\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002$lSkipSummary"}
        return
    }

    # Log only numbers actually reached during planning. A cancelled preview
    # or an exhausted range must not leave a partially renumbered design.
    set lOccupiedCount 0
    set lPlan {}
    set lPlanError ""
    foreach lBucketKey [lsort -command ::PageAutoAnnotate::CompareBucketKeys [array names lBuckets]] {
        set lPageNumber [lindex $lBucketKey 0]
        set lPrefix [lindex $lBucketKey 1]
        set lSorted [::PageAutoAnnotate::SortSpatial $lBuckets($lBucketKey)]
        set lMaxPerPrefix [expr {$::PageReferenceFix::NumbersPerPage - 1}]
        if {[llength $lSorted] > $lMaxPerPrefix} {
            set lPlanError "\u7B2C $lPageNumber \u9875\u9700\u8981 [llength $lSorted] \u4E2A $lPrefix \u4F4D\u53F7\uFF0C\u8D85\u8FC7\u6BCF\u9875 $lMaxPerPrefix \u4E2A\u7684\u4E0A\u9650\u3002"
            break
        }
        set lSequence 1
        set lReservedInRange 0
        foreach lSpatialRecord $lSorted {
            set lGroupKey [lindex $lSpatialRecord 0]
            while {$lSequence <= $lMaxPerPrefix} {
                set lNewReference "${lPrefix}[expr {$lPageNumber * $::PageReferenceFix::NumbersPerPage + $lSequence}]"
                set lOccupiedPages [ReservedPages [list $lPrefix $lNewReference] lExistingOwners lSelectedGroups]
                if {![llength $lOccupiedPages]} {break}
                incr lReservedInRange
                lappend reserved [list $lPageNumber $lNewReference $lOccupiedPages]
                if {![llength $approved]} {::OrCADQuickTools::Log "\u4F4D\u53F7\u91CD\u6392\u9884\u89C8\uFF1A\u8DF3\u8FC7 $lNewReference\uFF0C\u5DF2\u7531[join $lOccupiedPages "\u3001"]\u5360\u7528\u3002"}
                incr lSequence
            }
            if {$lSequence > $lMaxPerPrefix} {
                set lFree [expr {$lMaxPerPrefix - $lReservedInRange}]
                set lPlanError "\u7B2C $lPageNumber \u9875\u7684 $lPrefix \u53F7\u6BB5\u4E0D\u8DB3\uFF0C\u9700\u8981 [llength $lSorted] \u4E2A\uFF0C\u53EF\u7528 $lFree \u4E2A\u3002\n\u8BF7\u5728\u65E5\u5FD7\u4E2D\u67E5\u770B\u88AB\u5360\u7528\u7684\u4F4D\u53F7\u548C\u6240\u5728\u9875\u3002"
                break
            }
            lappend lPlan [list $lGroupKey $lGroupOldReference($lGroupKey) $lNewReference $lPrefix $lPageNumber $lAnchorPageName($lGroupKey)]
            incr lSequence
        }
        incr lOccupiedCount $lReservedInRange
        if {$lPlanError ne ""} {break}
    }
    if {$lOccupiedCount} {
        append lSkipSummary "\n\u8DF3\u8FC7\u5DF2\u5360\u7528\u7684\u4F4D\u53F7\uFF1A$lOccupiedCount \u4E2A\uFF08\u8BE6\u89C1\u65E5\u5FD7\uFF09"
    }
    if {$lPlanError != ""} {
        catch {$lStatus -delete}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
            -message "$lPlanError\n\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002"}
        return
    }

    array set lPlannedTargets {}
    foreach lItem $lPlan {
        set lTargetKey [list [lindex $lItem 3] [string toupper [lindex $lItem 2]]]
        if {[info exists lPlannedTargets($lTargetKey)]} {
            set lPlanError "\u76EE\u6807\u4F4D\u53F7 [lindex $lItem 2] \u5728\u91CD\u6392\u8BA1\u5212\u4E2D\u91CD\u590D\u51FA\u73B0\u3002"
            break
        }
        set lPlannedTargets($lTargetKey) [lindex $lItem 0]
        if {[info exists lExistingOwners($lTargetKey)]} {
            foreach lOwner $lExistingOwners($lTargetKey) {
                if {![info exists lSelectedGroups([lindex $lOwner 0])]} {
                    set lPlanError "\u76EE\u6807\u4F4D\u53F7 [lindex $lItem 2] \u4ECD\u88AB\u91CD\u6392\u8303\u56F4\u5916\u7684\u7B2C [lindex $lOwner 1] \u9875\uFF08[lindex $lOwner 2]\uFF09\u5360\u7528\u3002"
                    break
                }
            }
        }
        if {$lPlanError != ""} {
            break
        }
    }
    if {$lPlanError != ""} {
        catch {$lStatus -delete}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
            -message "$lPlanError\n\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002"}
        return
    }

    set lObjectCount 0
    foreach lItem $lPlan {
        incr lObjectCount [llength $lGroupRecords([lindex $lItem 0])]
    }
    if {$pMode == "all"} {
        set lScopeText "\u5168\u90E8\u539F\u7406\u56FE\u9875"
        set lWarningText "\u5C06\u6309\u73B0\u6709\u9875\u7801\u91CD\u6392\u5168\u90E8\u9875\u9762\u7684\u5668\u4EF6\u4F4D\u53F7\uFF0C\u9875\u7801\u548C\u603B\u9875\u6570\u4FDD\u6301\u4E0D\u53D8\u3002"
        set lScopePageCount [lindex $lStats 0]
    } else {
        set lScopeText "\u7B2C $lCurrentPageNumber \u9875\uFF08$lCurrentPageName\uFF09"
        set lWarningText "\u5C06\u91CD\u6392\u5F53\u524D\u9875\u5668\u4EF6\u4F4D\u53F7\u3002\u540C\u4E00\u5C01\u88C5\u7684\u8DE8\u9875\u5355\u5143\u4F1A\u540C\u6B65\u66F4\u65B0\u3002"
        set lScopePageCount 1
    }
    set lSkippedCount [lindex $lStats 2]
    set proof [::QuickRefPlan::Seal $pMode $lDesign $lCurrentPage $lPlan lGroupRecords \
        lPageOccurrences $reserved $retained $lStats]
    array set changedRecords {}
    foreach {preview changes changedUnits} [::QuickRefPlan::Describe $lPlan lGroupRecords $reserved $retained changedRecords] break
    set summary "$lScopeText \u00B7 \u53D8\u66F4 [llength $changes] / [llength $lPlan] \u4E2A\u4F4D\u53F7 \u00B7 $changedUnits \u4E2A\u5355\u5143 \u00B7 \u8DF3\u8FC7\u6216\u4FDD\u7559 [expr {[llength $retained]+[llength $reserved]}] \u9879"
    if {![llength $approved]} {
        catch {$lStatus -delete}
        set message "$lWarningText\n\n\u8303\u56F4\uFF1A$lScopeText\n\u9875\u6570\uFF1A$lScopePageCount\n\u8BA1\u5212\u91CD\u6392\u4F4D\u53F7\uFF1A[llength $lPlan] \u4E2A\n\u5668\u4EF6\u5355\u5143\uFF1A$lObjectCount \u4E2A\n\u8BBE\u8BA1\u4E2D\u4E0D\u53C2\u4E0E\u7F16\u53F7\u7684\u5BF9\u8C61\uFF1A$lSkippedCount \u4E2A$lSkipSummary\n\u6392\u5E8F\uFF1A\u4ECE\u5DE6\u5230\u53F3\uFF0C\u518D\u4ECE\u4E0A\u5230\u4E0B\n\n\u8BF7\u786E\u8BA4\u5DF2\u5907\u4EFD\u8BBE\u8BA1\u3002\u662F\u5426\u7EE7\u7EED\uFF1F"
        set warning "$lWarningText \u987A\u5E8F\u4E3A\u4ECE\u5DE6\u5230\u53F3\uFF0C\u518D\u4ECE\u4E0A\u5230\u4E0B\u3002"
        set answer [::QuickRefPlan::Confirm $summary $warning $preview [llength $changes] $message]
        if {$answer ne "ok" || ![llength $changes]} {
            puts "\u4F4D\u53F7\u91CD\u6392\u5DF2\u53D6\u6D88\u6216\u65E0\u53D8\u5316\uFF0C\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\u3002"
            return
        }
        # Window events may close, edit, reannotate or switch the design.
        # Rebuild the whole plan. No handle from this pass is used to write.
        Reannotate $pMode $proof
        return
    }
    if {$approved ne $proof} {
        catch {$lStatus -delete}
        error "\u9884\u89C8\u540E\u8BBE\u8BA1\u3001\u9009\u9875\u6216\u7F16\u53F7\u8BA1\u5212\u5DF2\u6539\u53D8\u3002\u672A\u4FEE\u6539\u4EFB\u4F55\u4F4D\u53F7\uFF0C\u8BF7\u91CD\u65B0\u9884\u89C8\u3002"
    }
    set lPlan $changes
    set lObjectCount $changedUnits

    array set lTemporaryReferences {}
    set lTemporaryNumber 900000000
    foreach lItem $lPlan {
        set lGroupKey [lindex $lItem 0]
        set lPrefix [lindex $lItem 3]
        while {1} {
            set lTemporaryReference "${lPrefix}${lTemporaryNumber}"
            set lTemporaryKey [list $lPrefix [string toupper $lTemporaryReference]]
            incr lTemporaryNumber
            if {![info exists lExistingOwners($lTemporaryKey)] &&
                ![info exists lPlannedTargets($lTemporaryKey)]} {
                break
            }
        }
        set lTemporaryReferences($lGroupKey) $lTemporaryReference
    }

    catch {$lStatus -delete}
    set lAttempted {}
    set lFinalPhase 0
    if {[catch {
        foreach lItem $lPlan {
            set lGroupKey [lindex $lItem 0]
            lappend lAttempted $lItem
            if {![::PageAutoAnnotate::ApplyReferenceToGroup $changedRecords($lGroupKey) $lTemporaryReferences($lGroupKey)]} {
                error "\u5206\u914D\u4E34\u65F6\u4F4D\u53F7\u5931\u8D25\uFF0C\u539F\u4F4D\u53F7\u4E3A [lindex $lItem 1]\u3002"
            }
        }
        set lFinalPhase 1
        foreach lItem $lPlan {
            set lGroupKey [lindex $lItem 0]
            set lNewReference [lindex $lItem 2]
            if {![::PageAutoAnnotate::ApplyReferenceToGroup $changedRecords($lGroupKey) $lNewReference]} {
                error "\u5199\u5165\u76EE\u6807\u4F4D\u53F7 $lNewReference \u5931\u8D25\u3002"
            }
        }
        set changedPages {}
        foreach lItem $lPlan {
            set lTarget [lindex $lItem 2]
            foreach lRecord $lGroupRecords([lindex $lItem 0]) {
                set lPartValue [::PageAutoAnnotate::ReadReferenceProperty [lindex $lRecord 0]]
                set lExpected [ReferenceTarget $lTarget [lindex $lRecord 7]]
                if {![lindex $lPartValue 0] || ![string equal -nocase [lindex $lPartValue 1] $lExpected]} {
                    error "[lindex $lRecord 2] \u7684\u5668\u4EF6\u5B9E\u4F8B\u4F4D\u53F7\u6821\u9A8C\u5931\u8D25\uFF0C\u9884\u671F $lExpected\uFF0C\u5B9E\u9645\u4E3A [lindex $lPartValue 1]\u3002"
                }
                set lOccurrence [lindex $lRecord 6]
                if {$lOccurrence != "" && $lOccurrence != "NULL"} {
                    set lVisibleValue [::PageAutoAnnotate::ReadReferenceProperty $lOccurrence]
                    set lExpected [ReferenceTarget $lTarget [lindex $lRecord 8]]
                    if {![lindex $lVisibleValue 0] || ![string equal -nocase [lindex $lVisibleValue 1] $lExpected]} {
                        error "[lindex $lRecord 2] \u7684\u5C42\u6B21\u5B9E\u4F8B\u4F4D\u53F7\u6821\u9A8C\u5931\u8D25\uFF0C\u9884\u671F $lExpected\uFF0C\u5B9E\u9645\u4E3A [lindex $lVisibleValue 1]\u3002"
                    }
                }
                CheckGroupMember $lRecord
            }
            foreach lRecord $changedRecords([lindex $lItem 0]) {
                lappend changedPages [lindex $lRecord 5]
            }
        }
        set changedCount [::OqtSave::Stage $changedPages]
    } lOperationError]} {
        # Free original refdes before restoration if final writes had begun.
        # Continue the restore even when one temporary write fails.
        if {$lFinalPhase} {
            foreach lItem $lAttempted {
                set lGroupKey [lindex $lItem 0]
                catch {::PageAutoAnnotate::ApplyReferenceToGroup $changedRecords($lGroupKey) $lTemporaryReferences($lGroupKey)}
            }
        }
        set lRestoreFailures [::PageAutoAnnotate::RestoreOriginalReferences $lAttempted changedRecords]
        catch {Menu "View::Zoom::Redraw"}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title $lTitle \
            -message "\u4F4D\u53F7\u91CD\u6392\u5931\u8D25\u3002$lOperationError\n\n\u5DF2\u5C1D\u8BD5\u6062\u590D\u539F\u4F4D\u53F7\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"}
        puts "\u4F4D\u53F7\u91CD\u6392\u5931\u8D25\uFF1A$lOperationError \u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"
        return
    }

    if {[catch {::QuickRefPlan::Remember $lDesign $summary $preview} note]} {
        puts "\u4F4D\u53F7\u5DF2\u66F4\u65B0\uFF0C\u4F46\u65E0\u6CD5\u4FDD\u7559\u672C\u6B21\u8BB0\u5F55\u3002$note"
    }
    catch {Menu "View::Zoom::Redraw"}
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title $lTitle \
        -message "\u4F4D\u53F7\u91CD\u6392\u5B8C\u6210\u3002\n\n\u8303\u56F4\uFF1A$lScopeText\n\u5DF2\u91CD\u6392\u4F4D\u53F7\uFF1A[llength $lPlan] \u4E2A\n\u5668\u4EF6\u5355\u5143\uFF1A$lObjectCount \u4E2A\n\u8BBE\u8BA1\u4E2D\u4E0D\u53C2\u4E0E\u7F16\u53F7\u7684\u5BF9\u8C61\uFF1A$lSkippedCount \u4E2A$lSkipSummary\n\n[::OqtSave::Hint $changedCount]"}
    puts "\u4F4D\u53F7\u91CD\u6392\u5B8C\u6210\uFF1A$lScopeText\uFF0C\u5171 $lScopePageCount \u9875\uFF0C\u91CD\u6392 [llength $lPlan] \u4E2A\u4F4D\u53F7\uFF0C\u6D89\u53CA $lObjectCount \u4E2A\u5355\u5143\uFF0C\u8DF3\u8FC7 $lOccupiedCount \u4E2A\u5DF2\u5360\u7528\u4F4D\u53F7\u3002"
}


proc ::PageAutoAnnotate::RunCurrent {} {
    ::PageAutoAnnotate::Run current
}

proc ::PageAutoAnnotate::RunAll {} {
    ::PageAutoAnnotate::Run all
}

proc ::PageAutoAnnotate::RunPageNumbers {} {
    ::PageAutoAnnotate::Run pages
}

proc ::PageAutoAnnotate::ResetPageNumbers {} {
    set lDesign [::TitleBlockSync::GetActiveDesign]
    if {$lDesign == "NULL" || $lDesign == ""} {
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon warning -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u8BF7\u5148\u6253\u5F00\u9700\u8981\u91CD\u7F6E\u9875\u7801\u7684\u8BBE\u8BA1\u3002"}
        return
    }

    set lPagePlan {}
    set lInvalidPages {}
    if {[catch {
        foreach lPageRecord [::QuickToolsDbo::SchematicPages $lDesign] {
            foreach {lSchematic lPage} $lPageRecord break
            set lPageName [::TitleBlockSync::GetObjectString $lPage GetName]
            if {[catch {::PageAutoAnnotate::ReadPageTitleBlocks $lPage} lTitleRecords]} {
                error "\u65E0\u6CD5\u8BFB\u53D6 $lPageName \u7684\u6807\u9898\u680F\u3002$lTitleRecords"
            }
            if {![llength $lTitleRecords]} {
                lappend lInvalidPages "$lPageName \u7F3A\u5C11\u6807\u9898\u680F\u3002"
            }
            foreach lTitleRecord $lTitleRecords {
                if {![lindex [lindex $lTitleRecord 1] 0] || ![lindex [lindex $lTitleRecord 2] 0]} {
                    lappend lInvalidPages "\u65E0\u6CD5\u8BFB\u53D6 $lPageName \u6807\u9898\u680F\u4E2D\u7684\u9875\u7801\u6216\u603B\u9875\u6570\u3002"
                    break
                }
            }
            lappend lPagePlan [list $lSchematic $lPage $lPageName 0 0 $lTitleRecords]
        }
    } lReadError]} {lappend lInvalidPages $lReadError}

    if {[llength $lInvalidPages] == 0} {
        set lPagePlan [::PageAutoAnnotate::ResolveNamedPageOrder \
            $lPagePlan lInvalidPages]
    }
    if {[llength $lPagePlan] == 0 || [llength $lInvalidPages] > 0} {
        set lDetail [join $lInvalidPages \n]
        if {$lDetail == ""} {set lDetail "\u672A\u627E\u5230\u539F\u7406\u56FE\u9875\u3002"}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u65E0\u6CD5\u91CD\u7F6E\u9875\u7801\uFF0C\u672A\u4F5C\u4EFB\u4F55\u4FEE\u6539\u3002\n\n$lDetail"}
        return
    }

    set lPreview ""
    set lIndex 0
    foreach lPageRecord $lPagePlan {
        incr lIndex
        puts "\u9875\u7801\u91CD\u7F6E\u9884\u89C8\uFF1A\u7B2C $lIndex \u9875 \u2192 [lindex $lPageRecord 2]"
        if {$lIndex <= 8} {append lPreview "\n$lIndex. [lindex $lPageRecord 2]"}
    }
    if {$lIndex > 8} {
        append lPreview "\n\u53E6\u6709 [expr {$lIndex - 8}] \u9875\uFF0C\u5B8C\u6574\u987A\u5E8F\u89C1\u547D\u4EE4\u7A97\u53E3\u3002"
    }
    set lConfirmation "cancel"
    catch {set lConfirmation [::QuickDialogs::Native tk_messageBox -type okcancel -default cancel -icon warning \
        -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
        -message "\u672C\u6B21\u4EC5\u91CD\u7F6E\u9875\u7801\uFF08Page Number\uFF09\u548C\u603B\u9875\u6570\uFF08Page Count\uFF09\uFF0C\u4E0D\u4FEE\u6539\u5668\u4EF6\u4F4D\u53F7\u3002\n\n\u5171 [llength $lPagePlan] \u9875\uFF0C\u65B0\u7684\u9875\u9762\u987A\u5E8F\u5982\u4E0B\u3002$lPreview\n\n\u8BF7\u786E\u8BA4\u5DF2\u5907\u4EFD\u8BBE\u8BA1\u3002\u662F\u5426\u7EE7\u7EED\uFF1F"]}
    if {$lConfirmation != "ok"} {
        puts "\u5DF2\u53D6\u6D88\u91CD\u7F6E\u9875\u7801\u3002"
        return
    }

    set lJournal {}
    if {[catch {
        set changedCount [::PageAutoAnnotate::ApplyPageNumbers $lPagePlan [llength $lPagePlan] lJournal]
    } lError]} {
        set lRestoreFailures [::TitleBlockSync::RestoreProperties $lJournal]
        catch {Menu "View::Zoom::Redraw"}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u91CD\u7F6E\u9875\u7801\u5931\u8D25\u3002$lError\n\n\u5DF2\u5C1D\u8BD5\u6062\u590D\u539F\u9875\u7801\u548C\u603B\u9875\u6570\uFF0C\u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"}
        puts "\u9875\u7801\u91CD\u7F6E\u5931\u8D25\uFF1A$lError \u6062\u590D\u5931\u8D25\u9879\u6570\uFF1A$lRestoreFailures\u3002"
        return
    }

    if {!$changedCount} {
        puts "\u9875\u7801\u548C\u603B\u9875\u6570\u5DF2\u7B26\u5408\u8981\u6C42\uFF0C\u65E0\u9700\u4FEE\u6539\u3002"
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
            -message "\u9875\u7801\u548C\u603B\u9875\u6570\u5DF2\u7B26\u5408\u8981\u6C42\uFF0C\u65E0\u9700\u4FEE\u6539\u3002"}
        return
    }
    catch {Menu "View::Zoom::Redraw"}
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title "\u91CD\u7F6E\u9875\u7801\u548C\u603B\u9875\u6570" \
        -message "\u9875\u7801\u548C\u603B\u9875\u6570\u5DF2\u66F4\u65B0\uFF0C\u5171 $changedCount \u9875\u3002\n\u5668\u4EF6\u4F4D\u53F7\u672A\u4FEE\u6539\u3002\n\n[::OqtSave::Hint $changedCount]"}
    puts "\u9875\u7801\u91CD\u7F6E\u5B8C\u6210\uFF0C\u5171\u66F4\u65B0 $changedCount \u9875\u3002"
}

# -----------------------------------------------------------------------------
# Export the selected parts' pins and connected nets to an Excel workbook.
# The schematic is read only.  A pure Tcl 8.4 writer creates the standard
# Open XML .xlsx package without Excel, WPS automation, PowerShell, or any
# external process.
# -----------------------------------------------------------------------------

namespace eval ::SelectedPinNetExport {
    if {![info exists Busy]} {variable Busy 0}
}

proc ::SelectedPinNetExport::Enabler {} {
    return [::OrCADQuickTools::HasSelectedPart]
}


proc ::SelectedPinNetExport::GetDefaultLocation {} {
    set lDirectory [pwd]
    set lBaseName "Selected_Pin_Net"

    set lDesign "NULL"
    catch {set lDesign [GetActivePMDesign]}
    if {$lDesign != "NULL" && $lDesign != ""} {
        set lDesignName [::TitleBlockSync::GetObjectString $lDesign "GetName"]
        if {$lDesignName != ""} {
            set lCandidateDirectory [file dirname $lDesignName]
            if {[file isdirectory $lCandidateDirectory]} {
                set lDirectory $lCandidateDirectory
            }
            set lCandidateBase [file rootname [file tail $lDesignName]]
            if {$lCandidateBase != ""} {
                set lBaseName "${lCandidateBase}_Selected_Pin_Net"
            }
        }
    }

    set lTimestamp [clock format [clock seconds] -format "%Y%m%d_%H%M%S"]
    return [list $lDirectory "${lBaseName}_${lTimestamp}.xlsx"]
}

proc ::SelectedPinNetExport::ChooseOutputFile {} {
    foreach {lInitialDirectory lInitialFile} [::SelectedPinNetExport::GetDefaultLocation] break

    if {[catch {package require Tk}]} {
        return [file join $lInitialDirectory $lInitialFile]
    }
    set lOutputFile [::QuickDialogs::Native tk_getSaveFile \
        -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" \
        -initialdir $lInitialDirectory \
        -initialfile $lInitialFile \
        -defaultextension ".xlsx" \
        -filetypes [list [list "Excel \u5DE5\u4F5C\u7C3F" ".xlsx"] [list "\u6240\u6709\u6587\u4EF6" "*"]]]
    return $lOutputFile
}

proc ::SelectedPinNetExport::Run {} {
    ::OrCADQuickTools::EndToolPick
    variable Busy
    if {$Busy} {return}
    set Busy 1
    set code [catch {Execute} message]
    set Busy 0
    if {$code} {
        ::OrCADQuickTools::FailedPick
        set logFile [::OrCADQuickTools::TempPath OrCADPinNetExport.log]
        set channel ""
        set details ""
        if {$logFile ne "" && ![catch {
            set channel [open $logFile w]
            fconfigure $channel -encoding utf-8
            puts $channel $message
            close $channel
            set channel ""
        }]} {set details "\n\n\u8BCA\u65AD\u65E5\u5FD7\uFF1A\n$logFile"}
        if {$channel ne ""} {catch {close $channel}}
        catch {::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" -message "\u5BFC\u51FA\u5931\u8D25\u3002\n$message$details"}
        puts "\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868\u5BFC\u51FA\u5931\u8D25\u3002$message"
    }
}

proc ::SelectedPinNetExport::Execute {} {
    set page [GetActivePage]
    if {[::QuickToolsDbo::Null $page]} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"}
    set selection [GetSelectedObjects]
    set parts {}; set skipped 0
    array set seen {}
    foreach object $selection {
        if {[info exists seen($object)]} {continue}
        set seen($object) 1
        if {[::OrCADQuickTools::IsPlacedPart $object]} {
            lappend parts $object
        } else {
            incr skipped
        }
    }
    if {![llength $parts]} {error "\u8BF7\u81F3\u5C11\u9009\u4E2D\u4E00\u4E2A\u539F\u7406\u56FE\u5668\u4EF6\u3002"}

    set output [ChooseOutputFile]
    if {$output eq ""} {return}
    if {[GetActivePage] ne $page || [GetSelectedObjects] ne $selection} {
        error "\u9009\u62E9\u4FDD\u5B58\u4F4D\u7F6E\u65F6\uFF0C\u5F53\u524D\u9875\u9762\u6216\u9009\u4E2D\u5BF9\u8C61\u53D1\u751F\u4E86\u53D8\u5316\u3002\u8BF7\u91CD\u65B0\u5BFC\u51FA\u3002"
    }
    if {![string equal -nocase [file extension $output] .xlsx]} {append output .xlsx}

    set pageName [::QuickToolsDbo::String $page GetName]
    set rows {}; set noPins 0
    foreach part $parts {
        set reference [::PageReferenceFix::GetReference $part]
        if {$reference eq ""} {error "$pageName \u4E2D\u6709\u9009\u4E2D\u5668\u4EF6\u7684\u4F4D\u53F7\u65E0\u6CD5\u8BFB\u53D6\u3002"}
        set unitRows [::DesignPinNetExport::PartRows $page $pageName $part $reference]
        if {![llength $unitRows]} {incr noPins}
        foreach row $unitRows {lappend rows $row}
    }
    if {![llength $rows]} {error "\u6240\u9009\u5668\u4EF6\u5747\u6CA1\u6709\u53EF\u5BFC\u51FA\u7684\u5F15\u811A\u3002"}
    ::OrCADQuickTools::PinNetXlsx::WriteWorkbook $output $rows
    catch {::QuickDialogs::Native tk_messageBox -type ok -icon info -title "\u5BFC\u51FA\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868" \
        -message "\u5BFC\u51FA\u5B8C\u6210\u3002\n\n\u5668\u4EF6\u5355\u5143\uFF1A[llength $parts]\n\u5F15\u811A\uFF1A[llength $rows]\n\u6CA1\u6709\u5F15\u811A\u7684\u5355\u5143\uFF1A$noPins\n\u8DF3\u8FC7\u7684\u5176\u4ED6\u5BF9\u8C61\uFF1A$skipped\n\n\u4FDD\u5B58\u4F4D\u7F6E\uFF1A\n$output"}
    puts "\u6240\u9009\u5668\u4EF6\u7684\u5F15\u811A-\u7F51\u7EDC\u8868\u5BFC\u51FA\u5B8C\u6210\u3002\u5668\u4EF6\u5355\u5143 [llength $parts] \u4E2A\uFF0C\u5F15\u811A [llength $rows] \u4E2A\uFF0C\u65E0\u5F15\u811A\u5355\u5143 $noPins \u4E2A\uFF0C\u8DF3\u8FC7\u5176\u4ED6\u5BF9\u8C61 $skipped \u4E2A\u3002\u4FDD\u5B58\u4F4D\u7F6E\uFF1A$output"
}

# -----------------------------------------------------------------------------
# Shortcut help and clickable Accessories > Quick Tools menu.
# Capture owns the bare Alt key, so the menu and Alt+F1 provide discoverable
# access without intercepting the application's normal menu behavior.
# -----------------------------------------------------------------------------

namespace eval ::QuickToolsHelp {
    variable MenuName "\u5FEB\u6377\u5DE5\u5177"
    variable ReleaseVersion
    variable Mirror "https://gitee.com/xiaohang_hw/orcad-capture-quick-tools"
    variable Repository "https://github.com/XiaoHang9527/orcad-capture-quick-tools"
}

proc ::QuickToolsHelp::Enabler {} {
    return 1
}

# Keep ActionDefinitions literal so Cadence Toolbox can overlay a local profile.
# Keep newer tools separate from the legacy shortcut rows read by the
# external profile renderer. All commands share the same runtime registry.
proc ::OrCADQuickTools::Defaults {} {
    return [concat [ActionDefinitions] [list \
        [list "Locate Parts By Reference" "Ctrl+F" "\u6279\u91CF\u4F4D\u53F7\u5B9A\u4F4D" \
            "::QuickParts::Enabler" "::QuickParts::Locate" "Schematic"] \
        [list "Select Matching Parts" "" "\u9009\u53D6\u540C\u7C7B\u5668\u4EF6" \
            "::QuickParts::SimilarEnabler" "::QuickParts::Similar" "Schematic"] \
        [list "Inspect Physical Nets" "" "\u5168\u8BBE\u8BA1\u7F51\u7EDC\u68C0\u67E5" \
            "::QuickParts::Enabler" "::NetReview::Open" "Schematic"] \
        [list "View Last Reference Mapping" "" "\u6700\u8FD1\u4F4D\u53F7\u91CD\u6392\u8BB0\u5F55" \
            "::QuickParts::Enabler" "::QuickRefPlan::OpenLast" "Schematic"] \
        [list "Compare External BOM" "" "BOM \u5BF9\u6BD4" \
            "::QuickParts::Enabler" "::QuickBom::Open" "Schematic"]]]
}
proc ::OrCADQuickTools::EffectiveActions {} {
    variable RejectedKeys
    set definitions [::OrCADQuickTools::Defaults]
    if {[info exists ::QuickKeys::Active] && [llength $::QuickKeys::Active]} {
        set definitions [::QuickKeys::Apply $definitions $::QuickKeys::Active]
    }
    if {[array size RejectedKeys]} {
        set result {}
        foreach row $definitions {
            if {[info exists RejectedKeys([lindex $row 0])]} {lset row 1 ""}
            lappend result $row
        }
        return $result
    }
    return $definitions
}
# Presentation metadata is keyed by callback so a local profile can rebind keys
# without changing the order, menu ids, icon ids, or the full help descriptions.
proc ::OrCADQuickTools::Catalog {} {
    set items {}
    foreach {id group label command} {
        navigate   {}       "\u7F51\u7EDC\u5BFC\u822A"             ::NetNavigator::Run
        signals    {}       "\u539F\u751F Signals"         ::SignalsNavigation::Run
        locate     "\u5668\u4EF6\u64CD\u4F5C" "\u6279\u91CF\u4F4D\u53F7\u5B9A\u4F4D"         ::QuickParts::Locate
        similar    "\u5668\u4EF6\u64CD\u4F5C" "\u9009\u53D6\u540C\u7C7B\u5668\u4EF6"         ::QuickParts::Similar
        ncadd      "\u5668\u4EF6\u64CD\u4F5C" "\u6DFB\u52A0 NC \u6807\u8BB0"         ::NCValuePrefix::Run
        ncremove   "\u5668\u4EF6\u64CD\u4F5C" "\u79FB\u9664 NC \u6807\u8BB0"         ::NCValuePrefix::Remove
        offpage    "\u5668\u4EF6\u64CD\u4F5C" "\u5207\u6362\u8DE8\u9875\u7B26\u65B9\u5411"       ::OrCADQuickTools::ToggleOffPage
        fix        "\u4F4D\u53F7\u7BA1\u7406" "\u4FEE\u6B63\u6240\u9009\u4F4D\u53F7"         ::PageReferenceFix::Run
        page       "\u4F4D\u53F7\u7BA1\u7406" "\u91CD\u6392\u5F53\u524D\u9875\u4F4D\u53F7"       ::PageAutoAnnotate::RunCurrent
        allpages   "\u4F4D\u53F7\u7BA1\u7406" "\u91CD\u6392\u5168\u90E8\u9875\u4F4D\u53F7"       ::PageAutoAnnotate::RunAll
        refmap     "\u4F4D\u53F7\u7BA1\u7406" "\u6700\u8FD1\u4F4D\u53F7\u91CD\u6392\u8BB0\u5F55"     ::QuickRefPlan::OpenLast
        replace    "\u4F4D\u53F7\u7BA1\u7406" "\u6846\u9009\u590D\u5236\uFF08\u8986\u76D6\uFF09"     ::ReferenceCopy::ToggleReplace
        accumulate "\u4F4D\u53F7\u7BA1\u7406" "\u6846\u9009\u590D\u5236\uFF08\u8DE8\u9875\u7D2F\u52A0\uFF09" ::ReferenceCopy::ToggleAdd
        title      "\u9875\u9762\u7BA1\u7406" "\u540C\u6B65\u6240\u6709\u9875\u6807\u9898\u680F"     ::TitleBlockSync::Run
        numbers    "\u9875\u9762\u7BA1\u7406" "\u91CD\u7F6E\u9875\u7801\u4E0E\u603B\u9875\u6570"     ::PageAutoAnnotate::RunPageNumbers
        pins       "\u6570\u636E\u5BFC\u51FA" "\u6240\u9009\u5668\u4EF6\u5F15\u811A\u7F51\u7EDC\u8868"   ::SelectedPinNetExport::Run
        allpins    "\u6570\u636E\u5BFC\u51FA" "\u5168\u8BBE\u8BA1\u5F15\u811A\u7F51\u7EDC\u8868"     ::DesignPinNetExport::Run
        inspect    "\u8BBE\u8BA1\u68C0\u67E5" "\u5168\u8BBE\u8BA1\u7F51\u7EDC\u68C0\u67E5"       ::NetReview::Open
        bom        "\u8BBE\u8BA1\u68C0\u67E5" "BOM \u5BF9\u6BD4"             ::QuickBom::Open
        toolbar    {}       "\u663E\u793A\u5FEB\u6377\u5DE5\u5177\u680F"       ::QuickToolbar::Toggle
        wheel      {}       "\u9F20\u6807\u5BFC\u822A"             ::OrCADQuickTools::ToggleWheelZoom
        preview    {}       "\u5355\u51FB\u5668\u4EF6\u9884\u89C8\u53C2\u6570"     ::PartPreview::Toggle
        help       {}       "\u5E2E\u52A9\u4E0E\u8BBE\u7F6E"           ::QuickToolsHelp::Show
        settings   {}       "\u529F\u80FD\u8BBE\u7F6E"             ::QuickKeys::Show
    } {
        set known($command) 1
        lappend items [list $id $group $label $command]
    }
    set i 0
    foreach action [Defaults] {
        set command [lindex $action 4]
        if {![info exists known($command)]} {
            lappend items [list extra[incr i] "\u5176\u4ED6\u64CD\u4F5C" [lindex $action 2] $command]
        }
    }
    return $items
}
proc ::OrCADQuickTools::Checked {id} {
    switch -- $id {
        replace - accumulate {return [::QuickToolbar::IsChecked $id]}
        toolbar {return $::QuickToolbar::Enabled}
        wheel   {return $::OrCADWheel::Enabled}
        preview {return $::PartPreview::Enabled}
        default {return -1}
    }
}

proc ::QuickToolsHelp::MenuPath {{target ""}} {
    variable MenuName
    set native [expr {[llength [info commands ::QuickMenu::Active]] && [::QuickMenu::Active]}]
    set path $MenuName
    if {!$native} {set path "Accessories > $path"}
    if {$target ne ""} {
        if {!$native} {
            foreach row [::OrCADQuickTools::Defaults] {
                if {$target eq [lindex $row 4]} {return "$path > [lindex $row 2]"}
            }
        }
        foreach item [::OrCADQuickTools::Catalog] {
            foreach {id group label command} $item break
            if {$target ne $command} {continue}
            if {$native && $group ne ""} {append path " > $group"}
            append path " > $label"
            break
        }
    }
    return $path
}
proc ::QuickToolsHelp::Binding {command} {
    foreach item [ShortcutItems] {
        if {[lindex $item 2] eq $command} {
            if {[lindex $item 0] eq "\u672A\u7ED1\u5B9A"} {return [MenuPath $command]}
            return [lindex $item 0]
        }
    }
    return [MenuPath]
}
proc ::QuickToolsHelp::ShortcutItems {} {
    set items {}
    foreach definition [::OrCADQuickTools::EffectiveActions] {
        set key [lindex $definition 1]
        if {$key eq ""} {set key "\u672A\u7ED1\u5B9A"}
        lappend items [list $key [lindex $definition 2] [lindex $definition 4]]
    }
    return $items
}

proc ::QuickToolsHelp::ShortcutText {} {
    set lText ""
    set lItems [::QuickToolsHelp::ShortcutItems]
    foreach lItem $lItems {
        append lText "[lindex $lItem 0]    [lindex $lItem 1]\n"
    }
    set lNumberStep 0
    foreach lCommand {::PageAutoAnnotate::RunPageNumbers ::PageAutoAnnotate::RunAll} {
        foreach lItem $lItems {
            if {[lindex $lItem 2] eq $lCommand} {
                lappend lSteps "[incr lNumberStep]. [Binding $lCommand]"
                break
            }
        }
    }
    if {$lNumberStep == 2} {
        append lText "\n\u5982\u9700\u540C\u65F6\u91CD\u7F6E\u9875\u7801\u548C\u6240\u6709\u4F4D\u53F7\uFF0C\u8BF7\u6309\u987A\u5E8F\u6267\u884C\uFF1A\n[join $lSteps \n]"
    }
    append lText "\n\n\u9F20\u6807\u6EDA\u8F6E\uFF1A\u7ED8\u56FE\u533A\u76F4\u63A5\u7F29\u653E\uFF08\u65E0\u9700 Ctrl\uFF09\n\u6309\u4F4F\u53F3\u952E\u62D6\u52A8\uFF1A\u753B\u5E03\u8DDF\u968F\u9F20\u6807\u79FB\u52A8\uFF0C\u677E\u5F00\u505C\u6B62\n[MenuPath ::OrCADQuickTools::ToggleWheelZoom]"
    append lText "\n\n\u5355\u51FB\u5668\u4EF6\uFF1A\u65E5\u5FD7\u663E\u793A\u53C2\u6570\u3002\n[MenuPath ::PartPreview::Toggle]"
    return $lText
}

proc ::QuickToolsHelp::OpenRepository {{site github}} {
    variable Repository
    variable Mirror
    set target $Repository
    if {$site eq "gitee"} {set target $Mirror}
    if {[catch {exec rundll32.exe url.dll,FileProtocolHandler $target &} message]} {
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u8BBF\u95EE\u9879\u76EE" -message "\u65E0\u6CD5\u6253\u5F00\u9879\u76EE\u9875\u9762\u3002\u8BF7\u5728\u6D4F\u89C8\u5668\u4E2D\u8BBF\u95EE\u4EE5\u4E0B\u5730\u5740\u3002\n$target\n\n$message"
    }
}

proc ::QuickToolsHelp::Show {args} {
    ::OrCADQuickTools::EndToolPick
    if {[catch {::QuickKeys::Open keys} reason]} {
        variable ToolsVersion; variable ReleaseVersion; variable Repository
        puts "\u5E2E\u52A9\u4E0E\u8BBE\u7F6E\u7A97\u53E3\u65E0\u6CD5\u6253\u5F00\uFF0C\u6539\u7528\u7B80\u7248\u5E2E\u52A9\u3002$reason"
        set message "[ShortcutText]\n\nv$ToolsVersion  \u00B7  $ReleaseVersion\n$Repository"
        ::QuickDialogs::Native tk_messageBox -type ok -icon info -title "OrCAD \u5FEB\u6377\u5DE5\u5177" -message $message
    }
}

# Menus and keyboard commands supersede an armed toolbar action.
proc ::OrCADQuickTools::FailedPick {} {
    if {[llength [info commands ::QuickPick::Cancel]]} {::QuickPick::Cancel}
}
proc ::OrCADQuickTools::EndToolPick {} {
    if {[llength [info commands ::QuickPick::Interrupt]]} {::QuickPick::Interrupt}
}
proc ::QuickToolsHelp::Invoke {pCommand args} {
    ::OrCADQuickTools::EndToolPick
    if {[llength [info commands $pCommand]] > 0} {
        uplevel #0 [list $pCommand]
    }
}

proc ::QuickToolsHelp::AddOneMenuItem {pLabel pCommand} {
    variable MenuName
    set lCallback "::QuickToolsHelp::Invoke $pCommand"
    if {[catch {AddAccessoryMenu $MenuName $pLabel $lCallback}]} {
        catch {ui::AddAccessoryMenu $MenuName $pLabel $lCallback}
    }
}

proc ::QuickToolsHelp::AddAccessoryMenus {args} {
    # Never create a second entry under Accessories for a verified menu.
    if {[llength [info commands ::QuickMenu::Active]] && [::QuickMenu::Active]} {return}
    foreach item [::OrCADQuickTools::Catalog] {
        foreach {id group label command} $item break
        set short($command) $label
    }
    foreach item [ShortcutItems] {
        foreach {key description command} $item break
        AddOneMenuItem "$description    $key" $command
    }
    foreach command {::QuickToolbar::Toggle ::QuickKeys::Show ::OrCADQuickTools::ToggleWheelZoom ::PartPreview::Toggle} {
        AddOneMenuItem $short($command) $command
    }
}

# =============================================================================
# BOOTSTRAP: validate all actions before changing any existing registration.
# Re-sourcing keeps the wheel controller's timers and single-instance state.
# =============================================================================
proc ::OrCADQuickTools::ValidateActions {definitions} {
    array set names {}
    array set keys {}
    foreach definition $definitions {
        if {[llength $definition] != 6} {error "\u5FEB\u6377\u64CD\u4F5C\u914D\u7F6E\u5E94\u5305\u542B 6 \u4E2A\u5B57\u6BB5\u3002\u8BF7\u68C0\u67E5 $definition\u3002"}
        foreach {name key label enabler command context} $definition break
        if {$name eq "" || $label eq ""} {error "\u8BF7\u4E3A\u5FEB\u6377\u64CD\u4F5C\u586B\u5199\u540D\u79F0\u548C\u663E\u793A\u6587\u5B57\u3002"}
        set normalizedKey [string toupper $key]
        if {[info exists names($name)]} {error "\u5FEB\u6377\u64CD\u4F5C\u540D\u79F0\u91CD\u590D\uFF1A$name"}
        if {$key ne "" && [info exists keys($normalizedKey)]} {error "\u5FEB\u6377\u952E\u91CD\u590D\uFF1A$key"}
        foreach callback [list $enabler $command] {
            if {![llength [info commands $callback]]} {error "\u672A\u627E\u5230\u5FEB\u6377\u64CD\u4F5C\u5BF9\u5E94\u7684\u547D\u4EE4\uFF1A$callback"}
        }
        set names($name) 1
        set keys($normalizedKey) 1
    }
}

proc ::OrCADQuickTools::RegisterActions {} {
    variable RegisteredActions
    variable RejectedKeys
    variable MenuEventsRegistered
    set definitions [::OrCADQuickTools::EffectiveActions]
    ::OrCADQuickTools::ValidateActions $definitions
    foreach definition $definitions {
        foreach {name key label enabler command context} $definition break
        # Capture 16.6 can leave stale accelerators after unregister/register.
        # Reload procedure bodies in place; retain the native action identity.
        set binding [list $enabler $key $command $context]
        if {[info exists RegisteredActions($name)]} {
            if {$RegisteredActions($name) ne $binding} {
                puts "\u5FEB\u6377\u64CD\u4F5C\u201C$label\u201D\u7684\u6309\u952E\u5DF2\u66F4\u6539\uFF0C\u91CD\u542F Capture \u540E\u751F\u6548\u3002"
            }
            continue
        }
        # Unbound commands remain accessible in menus and on the toolbar.
        if {$key ne "" && [catch {RegisterAction $name $enabler $key $command $context} reason]} {
            if {$key eq "Ctrl+F" && $command eq "::QuickParts::Locate" &&
                [llength [info commands ::QuickFindKey::Host]] && [::QuickFindKey::Host]} {
                # The drawing-only bridge also handles a native key conflict.
                set RegisteredActions($name) $binding
                catch {::QuickToolbar::Trace "Native Find key unavailable; using focused drawing"}
                continue
            }
            # A rejected accelerator must not block the settings menu or later actions.
            set RejectedKeys($name) $key
            lset binding 1 ""
            puts "Capture \u672A\u80FD\u6CE8\u518C $key\uFF08$label\uFF09\u3002\u53EF\u5728\u201C\u5E2E\u52A9\u4E0E\u8BBE\u7F6E\u201D\u4E2D\u6539\u952E\u3002$reason"
        }
        set RegisteredActions($name) $binding
    }
    # Capture menu-building events are shared; do not unregister these events.
    if {!$MenuEventsRegistered} {
        RegisterAction "_cdnCapTclAddPageCustomMenu" \
            "::QuickToolsHelp::Enabler" "" "::QuickToolsHelp::AddAccessoryMenus" ""
        RegisterAction "_cdnCapTclAddDesignCustomMenu" \
            "::QuickToolsHelp::Enabler" "" "::QuickToolsHelp::AddAccessoryMenus" ""
        set MenuEventsRegistered 1
    }
}

proc ::OrCADQuickTools::Initialize {} {
    if {[llength [info commands ::QuickPick::Initialize]]} {::QuickPick::Initialize}
    if {[llength [info commands ::QuickKeys::Initialize]]} {::QuickKeys::Initialize}
    if {[llength [info commands RegisterAction]]} {
        ::OrCADQuickTools::RegisterActions
        set shortcuts {}
        foreach item [::OrCADQuickTools::EffectiveActions] {
            if {[lindex $item 1] ne ""} {lappend shortcuts [lindex $item 1]}
        }
        puts "OrCAD \u5FEB\u6377\u5DE5\u5177\u5DF2\u52A0\u8F7D\uFF1A[join $shortcuts {, }]"
    }
    ::OrCADWheel::Initialize
    if {[llength [info commands ::RegisterAction]] && [llength [info commands ::QuickUpdate::Initialize]]} {
        if {[catch {::QuickUpdate::Initialize} message]} {puts "\u81EA\u52A8\u68C0\u67E5\u66F4\u65B0\u521D\u59CB\u5316\u5931\u8D25\u3002$message"}
    }
    if {[llength [info commands ::PartPreview::Initialize]]} {
        if {[catch {::PartPreview::Initialize} message]} {puts "\u5355\u51FB\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u4E0D\u53EF\u7528\u3002$message"}
    }
    if {[llength [info commands ::QuickToolbar::Initialize]] && [catch {::QuickToolbar::Initialize} message]} {
        puts "\u5FEB\u6377\u5DE5\u5177\u680F\u521D\u59CB\u5316\u5931\u8D25\u3002$message"
    }
    if {[llength [info commands ::RegisterAction]] && [llength [info commands ::QuickMenu::Install]]} {
        if {[catch {::QuickMenu::Install} message]} {puts "\u9876\u7EA7\u83DC\u5355\u52A0\u8F7D\u5931\u8D25\uFF0C\u8BF7\u4F7F\u7528 Accessories > \u5FEB\u6377\u5DE5\u5177\u3002$message"}
    }
}
