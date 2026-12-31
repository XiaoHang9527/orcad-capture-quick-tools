# Standalone Tcl 8.4+ test for the generated entry. Never load in Capture.
foreach native {RegisterAction GetActivePage IsSchematicViewActive DboState} {
    if {[llength [info commands $native]]} {error "Run test_custom_keys.tcl in standalone tclsh"}
}
set entry [file join [file dirname [info script]] OrCADQuickTools.tcl]
if {[info exists ::env(ORCAD_BUNDLE_TEST_ENTRY)]} {set entry $::env(ORCAD_BUNDLE_TEST_ENTRY)}
set entry [file normalize $entry]
if {![file isfile $entry]} {error "No bundle at $entry"}
set scratch [file normalize [file join $::env(TEMP) "QuickKeys test [pid]-[clock clicks]"]]
if {[file exists $scratch]} {error "Unexpected existing test path"}
file mkdir $scratch
set hadLocal [info exists ::env(LOCALAPPDATA)]
if {$hadLocal} {set savedLocal $::env(LOCALAPPDATA)}
set ::env(LOCALAPPDATA) $scratch

# Each fresh interpreter is a separate Capture launch. No native host, Tk,
# clipboard, external helper or actual desktop settings are needed.
proc launch {{reject ""}} {
    if {[interp exists app]} {interp delete app}
    interp create app
    app eval [list set ::env(LOCALAPPDATA) $::scratch]
    app eval [list set entry $::entry]
    app eval [list set ::reject $reject]
    app eval {
        proc check {expr why} {if {![uplevel 1 [list expr $expr]]} {error $why}}
        proc RegisterAction {name enable key callback scope} {
            if {$key ne "" && $key eq $::reject} {error "Host rejected shortcut"}
            if {[info exists ::registered($name)]} {error "Duplicate registration $name"}
            set ::registered($name) $key
            if {$key ne ""} {
                if {[info exists ::keymap($key)]} {error "Duplicate shortcut $key"}
                set ::keymap($key) $callback
            }
        }
        proc AddAccessoryMenu {category label callback} {set ::menus([lindex $callback end]) $label}
        proc UnregisterAction args {error "Live unregistration not permitted"}
        proc exec args {error "No external helper in shortcut tests"}
        proc row {items callback} {
            foreach item $items {if {[lindex $item 4] eq $callback} {return $item}}
            error "Missing action $callback"
        }
        source $entry
        set base [::OrCADQuickTools::Defaults]
        set replace ::ReferenceCopy::ToggleReplace
        set add ::ReferenceCopy::ToggleAdd
        set fix ::PageReferenceFix::Run
        set nav ::NetNavigator::Run
        set r [lindex [row $base $replace] 0]
        set a [lindex [row $base $add] 0]
        set f [lindex [row $base $fix] 0]
        set n [lindex [row $base $nav] 0]
        set locate ::QuickParts::Locate
        set findName [lindex [row $base $locate] 0]
        set custom [list $r Ctrl+Shift+F12 $f "" $n Ctrl+F2]
        set pref $::QuickKeys::Preference
        check {[string first "[file normalize $::env(LOCALAPPDATA)]/" [file normalize $pref]] == 0} "Settings escaped test area"
    }
}

proc runTests {} {
    launch
    app eval {
        check {[array size keymap]==14 && $keymap(Ctrl+F) eq $locate &&
               ![info exists keymap(Alt+Shift+A)] && ![info exists keymap(Alt+Shift+R)] &&
               [::OrCADQuickTools::EffectiveActions] eq $base} "Unexpected clean start"
        check {[::QuickKeys::Normalize { ctrl + f } $findName] eq "Ctrl+F"} "Find cannot restore its shortcut"
        check {[catch {::QuickKeys::Normalize Ctrl+F}]} "Find key globally unreserved"
        check {[catch {::QuickKeys::Apply $base [list $findName "" $n Ctrl+F]}]} "Non-locator took over Find"
        check {[::QuickKeys::Apply $base [list $findName ctrl+f]] eq $base} "Imported Find binding"
        foreach {raw expected} {
            "" "" alt+f1 Alt+F1 CTRL+F2 Ctrl+F2 Alt+9 Alt+9
            SHIFT+Alt+r Alt+Shift+R ctrl+shift+f12 Ctrl+Shift+F12
            { Ctrl + Alt + 3 } Ctrl+Alt+3
        } {
            check {[::QuickKeys::Normalize $raw] eq $expected} "Incorrect normalization of $raw"
        }
        foreach bad {R F1 Shift+R Alt+ Ctrl+C Alt+F4 CTRL+c Alt+F0 Alt+F13 Alt+Space
                     Alt+Alt+R Ctrl++A Win+A Ctrl+RR Ctrl+1+2 {Alt+S;set ::injected 1}} {
            check {[catch {::QuickKeys::Normalize $bad}]} "Invalid shortcut accepted: $bad"
        }
        puts "PASS: defaults, normalization, modifiers, reserved keys and syntax"

        set adjusted [::QuickKeys::Apply $base $custom]
        check {[llength $adjusted]==[llength $base]} "Dropped or added a command"
        foreach before $base after $adjusted {
            check {[llength $after]==6 && [lindex $before 0] eq [lindex $after 0] &&
                   [lrange $before 2 end] eq [lrange $after 2 end]} "Changed command metadata"
        }
        check {[lindex [row $adjusted $replace] 1] eq "Ctrl+Shift+F12" &&
               [lindex [row $adjusted $fix] 1] eq "" &&
               [lindex [row $adjusted $nav] 1] eq "Ctrl+F2"} "Wrong override target"
        set cleared [::QuickKeys::Apply $base [list $f "" $n ""]]
        check {[lindex [row $cleared $fix] 1] eq "" && [lindex [row $cleared $nav] 1] eq ""} "Multiple unbindings failed"
        set swapped [::QuickKeys::Apply $base [list $f Alt+S $n Alt+R]]
        check {[lindex [row $swapped $fix] 1] eq "Alt+S" &&
               [lindex [row $swapped $nav] 1] eq "Alt+R"} "Rejected valid two-way swap"
        foreach bad [list [list $r Alt+R] [list $r Ctrl+F2 $a ctrl+f2] [list $r Ctrl+F2 $r Alt+9] \
                          [list unknown Ctrl+F2] [list $a] [list $r Alt+F4]] {
            check {[catch {::QuickKeys::Apply $base $bad}]} "Invalid override accepted: $bad"
        }
        puts "PASS: metadata preserved, multiple unbindings, swaps, duplicates and unknown IDs"

        set data [::QuickKeys::Encode $custom]
        set decoded [::QuickKeys::Decode $data]
        check {[llength $decoded]==[llength $custom] && [::QuickKeys::Apply $base $decoded] eq $adjusted} "Document roundtrip failed"
        set delta [::QuickKeys::ChangeList $adjusted]
        set full [::QuickKeys::ChangeList $adjusted 1]
        check {[llength $delta]==6 && [llength $full]==2*[llength $base] &&
               [::QuickKeys::Apply $base $delta] eq $adjusted &&
               [::QuickKeys::Apply $base [::QuickKeys::Decode [::QuickKeys::Encode $full]]] eq $adjusted} "Changed or full key list lost bindings"
        check {[llength [::QuickKeys::Decode [::QuickKeys::Encode {}]]]==0} "Empty overrides roundtrip failed"
        set header [lindex $data 0]
        foreach bad [list "" "not a valid document" "\{" {set ::injected 1} \
                          {[set ::injected 1]} "$data\nset ::injected 1" \
                          [list $header [list $r {[set ::injected 1]}]] \
                          [list $header [list $r Ctrl+F2 $r Ctrl+F3]] [list $header [list $r Alt+R]] \
                          [list $header [list unknown Alt+6]] "$data[string repeat { } 65537]"] {
            check {[catch {::QuickKeys::Decode $bad}] && ![info exists ::injected]} "Executed or accepted malformed document"
        }
        puts "PASS: import/export roundtrip and inert malformed data"

        ::QuickKeys::Save $custom
        check {[file isfile $pref]} "Missing saved preference"
        set saved [::QuickPreferences::Read $pref]
        check {[::QuickKeys::Apply $base [::QuickKeys::Decode $saved]] eq $adjusted} "File content mismatch"
        check {[catch {::QuickKeys::Save [list $a Alt+F1]}] && [::QuickPreferences::Read $pref] eq $saved} "Conflicting save damaged good settings"
        set ::QuickKeys::Preference $::env(LOCALAPPDATA)
        check {[catch {::QuickKeys::Save $custom}]} "Write failure went unnoticed"
        set ::QuickKeys::Preference $pref
        source $entry
        check {[::OrCADQuickTools::EffectiveActions] eq $base && [array size keymap]==14 &&
               ![info exists keymap(Ctrl+F2)]} "Save/reload rebound live session"
        puts "PASS: validation before write, failed save, deferred activation and reload"
    }
    launch
    app eval {
        set adjusted [::QuickKeys::Apply $base $custom]
        check {[::OrCADQuickTools::EffectiveActions] eq $adjusted && [array size keymap]==14 &&
               $keymap(Ctrl+Shift+F12) eq $replace && $keymap(Ctrl+F2) eq $nav &&
               ![info exists registered($f)] && ![info exists keymap(Alt+R)] &&
               ![info exists keymap(Alt+S)]} "Restart did not replace bindings cleanly"
        ::QuickToolsHelp::AddAccessoryMenus
        set label [lindex [row $base $fix] 2]
        set help [::QuickToolsHelp::ShortcutText]
        check {[string first $label $help]>=0 && [string first $label $menus($fix)]>=0 &&
               [string first Ctrl+F2 $help]>=0 && [string first Ctrl+F2 $menus($nav)]>=0 &&
               [string first Alt+R $help]<0} "Help or menus lost actions or displayed old shortcuts"
        foreach button [::QuickToolbar::Items] {set hint([lindex $button 0]) [lindex $button 1]}
        check {[string first Ctrl+Shift+F12 $hint(replace)]>=0 && [string first Ctrl+F2 $hint(navigate)]>=0 &&
               [string first Alt+R $hint(fix)]<0 && [string first Alt+Shift+A $hint(accumulate)]<0} "Toolbar uses stale binding"
        puts "PASS: restart binds only enabled shortcuts and preserves unbound menu, help and toolbar entries"
        ::QuickKeys::Save {}
        check {[::OrCADQuickTools::EffectiveActions] eq $adjusted} "Reset altered active session"
    }
    launch
    app eval {
        check {[::OrCADQuickTools::EffectiveActions] eq $base && [array size keymap]==14} "Reset did not restore bindings"
        ::QuickPreferences::Write $pref {set ::injected 1}
    }
    launch
    app eval {
        check {![info exists ::injected] && [::OrCADQuickTools::EffectiveActions] eq $base &&
               [array size keymap]==14} "Malformed preference prevented a safe startup"
        puts "PASS: reset, corrupt preference fallback and no script evaluation"
        ::QuickKeys::Save {}
    }
    launch Alt+R
    app eval {
        ::QuickToolsHelp::AddAccessoryMenus
        set items [::OrCADQuickTools::EffectiveActions]
        check {[array size keymap]==13 && [info exists keymap(Alt+S)] && [info exists menus($fix)] &&
               [info exists menus(::QuickKeys::Show)] && [lindex [row $items $fix] 1] eq "" &&
               [string first Alt+R [::QuickToolsHelp::ShortcutText]]<0} "Host rejection broke other controls"
        source $entry
        check {[array size keymap]==13 && [array size ::OrCADQuickTools::RejectedKeys]==1} "Duplicate retry"
        puts "PASS: host rejects one key, remaining bindings, menus and help survive"
    }
    launch Ctrl+F
    app eval {
        ::QuickToolsHelp::AddAccessoryMenus
        check {[array size keymap]==13 && ![info exists keymap(Ctrl+F)] &&
            [info exists menus($locate)] && [string first Ctrl+F $menus($locate)]<0 &&
            [lindex [row [::OrCADQuickTools::EffectiveActions] $locate] 1] eq ""} "Find key rejection broke menus"
        ::QuickKeys::Save [list $findName Ctrl+F7]
    }
    launch
    app eval {
        check {$keymap(Ctrl+F7) eq $locate && ![info exists keymap(Ctrl+F)]} "Previous Find override discarded"
        ::QuickKeys::Save [list $findName ""]
    }
    launch
    app eval {
        check {![info exists keymap(Ctrl+F)] && ![info exists keymap(Ctrl+F7)]} "Explicit unbinding discarded"
        puts "PASS: Find registration failure, rebind and explicit unbinding survive restart"
    }
}
set failed [catch {runTests} reason]
if {$failed} {set details $::errorInfo}
if {[interp exists app]} {interp delete app}
if {$hadLocal} {set ::env(LOCALAPPDATA) $savedLocal} else {unset ::env(LOCALAPPDATA)}
if {[file dirname $scratch] eq [file normalize $::env(TEMP)] &&
    [string match "QuickKeys test [pid]-*" [file tail $scratch]]} {
    file delete -force -- $scratch
}
if {$failed} {error $reason $details}
