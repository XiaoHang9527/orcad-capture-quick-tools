# Runtime-only Capture menu. Follow the top-level popup in OrCloudMenu.tcl
# and the update/check callbacks in capObjectAlignmentInit.tcl (16.6/17.4).
# Never modify vendor XML or remove another plugin's entry.
namespace eval ::QuickMenu {
    variable Root OrCADQuickToolsMenu
    if {![info exists State]} {variable State idle}
    if {![info exists Pending]} {variable Pending ""}
    if {![info exists Running]} {variable Running 0}
    variable Registered
    variable Handler
    variable Enabler
}

# Only suppress the full Accessories menu if Capture confirms insertion.
proc ::QuickMenu::Active {} {
    variable State; variable Root
    # A later menu rebuild by Capture or another plugin may drop our tree.
    # As soon as the host asks for Accessories again, restore the fallback.
    return [expr {$State eq "verified" &&
        ![catch {Present [list $Root Item_help]} found] && $found}]
}

proc ::QuickMenu::CanRun {id args} {
    variable Running; variable Handler; variable Enabler
    if {$Running || ![info exists Handler($id)] ||
        ![llength [info commands $Handler($id)]]} {return false}
    # Settings and help are also available on the start page. The full
    # design export accepts a selected DSN in Project Manager.
    if {![info exists Enabler($id)]} {return true}
    if {$id ne "help" && $id ne "allpins" &&
        ([catch {IsSchematicViewActive} active] || ![string is true -strict $active])} {return false}
    if {[catch {$Enabler($id)} enabled] || ![string is true -strict $enabled]} {return false}
    return true
}

proc ::QuickMenu::IsChecked {id args} {
    return [expr {[::OrCADQuickTools::Checked $id] == 1}]
}

proc ::QuickMenu::Run {id args} {
    variable Handler; variable Running
    # Selection may have changed since the menu was opened.
    if {![CanRun $id]} {return}
    set Running 1
    set failed [catch {::QuickToolsHelp::Invoke $Handler($id)} message]
    set Running 0
    if {$failed} {::OrCADQuickTools::Log "\u83DC\u5355\u64CD\u4F5C\u5931\u8D25\u3002$message"}
    if {[::OrCADQuickTools::Checked $id] >= 0} {Refresh}
}

proc ::QuickMenu::Bind {kind id} {
    variable Registered
    set tag [join [list OrCADQT_Menu $kind $id] _]
    if {![info exists Registered($tag)]} {
        set alias ::QuickMenu::$tag
        interp alias {} $alias {} ::QuickMenu::$kind $id
        # The main registry alone owns key bindings. Unbound and rejected
        # shortcuts must still have menu actions.
        RegisterAction $tag ::QuickToolbar::Always "" $alias ""
        set Registered($tag) 1
    }
    return $tag
}

# Prepare all records before the first InsertXMLMenu. Keep paths ASCII and
# localize only visible labels, not native command identifiers.
proc ::QuickMenu::Records {} {
    variable Root; variable Handler; variable Enabler
    foreach row [::OrCADQuickTools::EffectiveActions] {set actions([lindex $row 4]) $row}
    set records [list [list [list $Root] "" "" \
        [list popup $::QuickToolsHelp::MenuName 0 "" "" "" ""] ""]]
    foreach item [::OrCADQuickTools::Catalog] {
        foreach {id group label callback} $item break
        if {![regexp {^[a-zA-Z][a-zA-Z0-9_]*$} $id] || [info exists seen($id)]} {
            error "Invalid menu id: $id"
        }
        set seen($id) 1
        set parent [list $Root]
        if {$group ne ""} {
            if {![info exists groups($group)]} {
                set groups($group) [list $Root Group_$id]
                lappend records [list $groups($group) "" "" [list popup $group 0 "" "" "" ""] ""]
            }
            set parent $groups($group)
        } elseif {$id eq "toolbar" || $id eq "help"} {
            lappend records [list [list $Root Sep_$id] "" "" [list separator] ""]
        }
        set Handler($id) $callback
        set key ""; set hint $label
        if {[info exists actions($callback)]} {
            set row $actions($callback)
            set key [lindex $row 1]
            set hint [lindex $row 2]
            set Enabler($id) [lindex $row 3]
        }
        set fields [list action $label 0 [Bind Run $id] [Bind CanRun $id] $key "" "" $hint]
        if {[::OrCADQuickTools::Checked $id] >= 0} {lappend fields [Bind IsChecked $id]}
        lappend records [list [linsert $parent end Item_$id] "" "" $fields ""]
    }
    return $records
}

proc ::QuickMenu::Present {path} {
    set found [FindXMLMenu $path]
    return [expr {$found ne "" && $found ne "NULL" && $found ne "0"}]
}

# Do not edit a live menu while Capture is executing its callback.
proc ::QuickMenu::Refresh {} {
    variable State; variable Pending
    if {($State eq "verified" || $State eq "unverified") &&
        $Pending eq "" && [llength [info commands ::RefreshMenu]]} {
        set Pending [after idle ::QuickMenu::RefreshNow]
    }
}
proc ::QuickMenu::RefreshNow {} {
    variable Pending; variable State
    set Pending ""
    if {[catch {RefreshMenu} reason]} {
        set State unverified
        catch {::QuickToolbar::Trace "menu refresh failed: $reason" {WARN menu refresh failed}}
    }
}

# Capture's XML command consumes a narrow native string, unlike Tk and
# AddAccessoryMenu. Serialize the list first, then pass its system bytes only
# at the API boundary. Never change the process encoding or the UI model.
proc ::QuickMenu::Insert {record} {
    if {[encoding system] eq "cp936"} {
        return [InsertXMLMenu [encoding convertfrom identity [encoding convertto cp936 $record]]]
    }
    return [InsertXMLMenu $record]
}

proc ::QuickMenu::Install {} {
    variable Root; variable State
    if {$State ne "idle"} {return [expr {$State eq "verified" || $State eq "unverified"}]}
    if {![llength [info commands ::InsertXMLMenu]] ||
        ![llength [info commands ::RegisterAction]]} {return 0}
    set State building
    set verify [llength [info commands ::FindXMLMenu]]
    set owned 0
    if {[catch {
        if {$verify && [Present [list $Root]]} {error "Menu id already in use: $Root"}
        foreach record [Records] {
            set path [lindex $record 0]
            set result [Insert $record]
            # Prefer a readback over inferring success from a Tcl return code.
            if {$verify && [lindex $record 3 0] ne "separator"} {
                if {![Present $path]} {error "Missing menu item: $path"}
            } elseif {!$verify && $result eq "0"} {
                error "Menu rejected: $path"
            }
            if {$verify && [llength $path] == 1} {set owned 1}
        }
    } reason]} {
        set State failed
        if {$owned && [llength [info commands ::DeleteXMLMenu]]} {
            catch {DeleteXMLMenu [list $Root]}
        }
        catch {::QuickToolbar::Trace "menu fallback: $reason"}
        return 0
    }
    set State [expr {$verify ? "verified" : "unverified"}]
    catch {::QuickToolbar::Trace "menu $State"}
    Refresh
    return 1
}
