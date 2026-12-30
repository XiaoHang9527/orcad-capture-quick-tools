# Used only in the isolated sample tests. Expose the view commands used by
# Capture so an accidental editor/PM round trip cannot pass unnoticed just
# because the standalone database runtime lacks an editor.
if {[llength [info commands ::RegisterAction]] || ![file isfile MOCK.DSN] ||
    ![regexp {^Oqt(Edit|NC)-[a-f0-9]{32}$} [file tail [pwd]]]} {
    error "Run the isolated persistence tests outside Capture"
}
namespace eval ::ui {}
set ::viewChanges {}
set ::viewRedraws 0
set ::tabRefreshes 0
proc GetActiveOpjName {} {return [file normalize MOCK.DSN]}
proc IsDocModified {} {return [::QuickToolsDbo::Read $::design IsModified]}
proc ::ui::PMActivate args {lappend ::viewChanges PMActivate}
proc ::ui::SchematicActivate args {lappend ::viewChanges SchematicActivate}
proc OPage args {lappend ::viewChanges OPage}
proc Menu {name} {
    if {$name eq "View::Zoom::Redraw"} {incr ::viewRedraws} else {lappend ::viewChanges $name}
}
if {[package vcompare [info patchlevel] 8.6] >= 0} {
    proc capRefreshTabs {} {incr ::tabRefreshes}
}
proc checkEditView {phase expected} {
    foreach id [after info] {
        set cmd [lindex [after info $id] 0]
        if {[string match *OqtSave::* $cmd]} {error "$phase pending view callback: $cmd"}
    }
    update idletasks
    if {[llength $::viewChanges]} {error "$phase switched views: $::viewChanges"}
    if {$::viewRedraws != $expected} {error "$phase redraws=$::viewRedraws expected=$expected"}
    if {$::tabRefreshes != ($expected && [llength [info commands ::capRefreshTabs]])} {
        error "$phase unexpected tab refresh count: $::tabRefreshes"
    }
    set ::viewRedraws 0
    set ::tabRefreshes 0
}
