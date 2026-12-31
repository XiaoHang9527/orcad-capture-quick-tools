# Never run this test inside Capture.
source [file join [file dirname [info script]] mock_design.tcl]
set token [lindex [::QuickParts::Current] 0]
set input " r2\nR10;R01  r2\tU1\uFF0Cc10\uFF1BR1\u3001R88 "
set keys [::QuickParts::Parse $input]
check {$keys eq {R2 R10 R01 U1 C10 R1 R88}} "Pasted names $keys"
check {[catch {::QuickParts::Parse " \t,;"}]} "Empty accepted"
set raw {[set injected 1] $variable * R?}
set bad [::QuickParts::Parse $raw]
check {![info exists injected] && ![llength [lindex [::QuickParts::Collect $token all $bad {}] 0]]} "Patterns executed"
set result [::QuickParts::Collect $token all $keys {}]
set rows [lindex $result 0]
check {[llength $rows]==7 && [lindex $result 1] eq "R88"} "Missing or multi-unit match"
check {[llength [::QuickParts::References $rows]]==6} "Wrong unique reference count"
check {[lindex $rows 0 2] eq "R01" && [lindex $rows 1 2] eq "R2" && [lindex $rows 2 2] eq "R10"} "Bad natural order"
check {[lindex $rows end 0 0] eq "Sub" && [lindex $rows end 2] eq "C10"} "Same page name in two schematics"
check {[lindex [::QuickParts::Collect $token page {R01 R1 R2} {}] 1] eq "R1"} "Leading zeros conflated"
puts "PASS: exact reference parsing, Excel, repeated units, disjoint pages and untrusted names"

set w $::QuickParts::w
proc sendKey {field event} {
    focus $field
    event generate $field <FocusIn>
    update
    event generate $field $event
    update
}
set oldBinding [bind Text <Return>]
::QuickParts::Locate
update
set inputBox $w.top.input.text
set initial [winfo id $w]
check {[string first Shift+Enter [$w.status cget -text]]>=0} "Missing input hint"
# Windows Tk 8.4 and 8.6 turn synthetic KP_Enter into keycode 0 ("??").
# Check alias parity here, then exercise the shared actions with real Tk Return events.
foreach modifier {"" Control- Shift-} {
    set main [bind $inputBox <${modifier}Return>]
    check {$main ne "" && [bind $inputBox <${modifier}KP_Enter>] eq $main} "Missing keypad binding: $modifier"
}
foreach key {Return Control-Return} {
    if {$::QuickParts::hidden} {::QuickParts::Fold 0; update}
    clipboard clear; clipboard append -- "R2\nR10 R88"
    $w.top.input.paste invoke
    set calls {}
    sendKey $inputBox <$key>
    check {[lsort $selected] eq {a b} && $::QuickParts::missing eq "R88" &&
           [$inputBox get 1.0 end-1c] eq "R2\nR10 R88" &&
           [llength [lsearch -all -exact $calls clear]]==1} "Bad $key: $calls"
}
set calls {}
::QuickParts::Fold 1
sendKey $w.table.body <Control-f>
check {!$::QuickParts::hidden && [$inputBox get sel.first sel.last] eq "R2\nR10 R88"} "Ctrl+F failed to select hidden input"
::QuickParts::Locate
update
check {[winfo id $w]==$initial && [llength $::QuickParts::results]==2 &&
       [$inputBox get 1.0 end-1c] eq "R2\nR10 R88" && ![llength $calls]} "Reopening lost the query"
$inputBox tag remove sel 1.0 end
sendKey $inputBox <Control-f>
check {[$inputBox get sel.first sel.last] eq "R2\nR10 R88" && ![llength $calls]} "Find inside text editor"
$inputBox delete 1.0 end
$inputBox insert 1.0 "R2"
sendKey $inputBox <Shift-Return>
check {[$inputBox get 1.0 end-1c] eq "R2\n" && ![llength $calls]} "Shift-Return should only insert newline"
$inputBox insert end R1
sendKey $inputBox <Return>
::QuickTable::Select $w.table 1
sendKey $w.table.body <Return>
check {$nativePage eq "p2" && $selected eq "f"} "Table Return should jump"
check {[bind Text <Return>] eq $oldBinding} "Global text binding changed"
set names(d) AnotherDesign
::QuickParts::Locate
update
check {[$inputBox get 1.0 end-1c] eq "" && ![llength $::QuickParts::results]} "Old results leaked to another design"
set names(d) Example
closesafe $w
set nativePage p1; set selected a; set calls {}
puts "PASS: Find, repeat, Return, Ctrl+Return, Shift+Return, keypad bindings, clipboard and results focus"

# Exercise the real Tk double-click binding rather than calling Jump directly.
proc doubleClickResult {body time} {
    foreach offset {0 90} {
        set press [expr {$time + $offset}]
        event generate $body <ButtonPress-1> -x 8 -y 6 -time $press
        event generate $body <ButtonRelease-1> -x 8 -y 6 -time [expr {$press + 40}]
    }
    update
}
set refs(h) C302
::QuickParts::Open locate
update
set tick 10000
foreach {start suffix} {Return "" Return "\n" button "\r\n" button " ,\t"} {
    set nativePage p1; set selected a; set calls {}
    $inputBox delete 1.0 end
    $inputBox insert 1.0 C302
    if {$start eq "Return"} {sendKey $inputBox <Return>} else {$w.top.controls.find invoke; update}
    check {[llength $::QuickParts::results]==1 && ![llength $calls]} "Expected one result on another page"
    # A trailing separator after search must not invalidate the clicked row.
    $inputBox insert end $suffix
    doubleClickResult $w.table.body [incr tick 2000]
    check {$nativePage eq "p2" && $selected eq "h" && [llength $::QuickParts::results]==1 &&
           $calls eq {{open Main {P10. Signals}} clear {select 20} zoom}} \
        "Failed C302 double-click from $start suffix length [string length $suffix]: $calls / [$w.status cget -text]"
}
$inputBox delete 1.0 end
$inputBox insert 1.0 " c302\uFF0CC302\n"
clipboard clear
$w.bar.copy invoke
check {[clipboard get] eq "C302"} "Equivalent query should allow copy"
$w.bar.page invoke
check {$selected eq "h" && [llength $::QuickParts::results]==1} "Equivalent query blocked page selection"
foreach changed {C303 C0302 {C302 R1} {} {,}} {
    set nativePage p1; set selected a; set calls {}
    $inputBox delete 1.0 end
    $inputBox insert 1.0 C302
    $w.top.controls.find invoke
    $inputBox delete 1.0 end
    $inputBox insert 1.0 $changed
    doubleClickResult $w.table.body [incr tick 2000]
    check {![llength $calls] && $nativePage eq "p1" && $selected eq "a" &&
           ![llength $::QuickParts::results]} "Stale jump for '$changed'"
}
closesafe $w
set refs(h) C8
puts "PASS: C302 double-click, equivalent input, clipboard and stale jump guard"

# Use the actual async Tcl channel path with a stand-in for the Windows helper.
# Standalone tclsh has no Capture frame. Never attach to a real application here.
set ::env(ORCAD_CAPTCL_ADOPT_CHILD) 1
set ownerCalls {}; set raiseCount 0; set remapped 0
proc ::NetNavigator::open {command mode} {
    set w $::QuickParts::w
    lappend ::ownerCalls [list [lindex $command 2] [lindex $command 3] [lindex $command 4] [wm state $w] [wm title $w]]
    return [::open [list | [info nameofexecutable] << {exit 0}] r]
}
rename ::NetNavigator::RaiseAfterJump ::NetNavigator::OriginalRaise
proc ::NetNavigator::RaiseAfterJump {w id} {incr ::raiseCount; ::NetNavigator::OriginalRaise $w $id}
set nativePage p1
::QuickParts::Open locate
set until [expr {[clock clicks -milliseconds]+2500}]
while {!$::QuickTable::data($w,owned) && [clock clicks -milliseconds]<$until} {update; after 5}
update
set title "\u6279\u91CF\u4F4D\u53F7\u5B9A\u4F4D \u00B7 OrCAD Quick Tools"
check {$::QuickTable::data($w,owned) && $ownerCalls eq [list [list --own-finder [pid] [expr {wide([winfo id $w])}] normal $title]]} \
    "Wrong finder ownership request: $ownerCalls"
bind $w <Unmap> {if {"%W" eq $::QuickParts::w} {incr ::remapped}}
$inputBox insert 1.0 C8
sendKey $inputBox <Return>
set drawn [$w.table.body find all]
doubleClickResult $w.table.body [incr tick 2000]
check {$nativePage eq "p2" && $selected eq "h" && $raiseCount==0 && !$remapped &&
       [$w.table.body find all] eq $drawn} "Owned finder raised, unmapped, redrawn or failed to jump"
::QuickParts::Locate
check {[llength $ownerCalls]==1} "Find should reuse the owned window"
set ::QuickTable::data($w,owned) 0
::QuickTable::KeepVisible $w
set ::QuickTable::data($w,owned) 1
update
check {!$raiseCount} "Stale raise after owner confirmation"
set ::QuickTable::data($w,owned) 0
::QuickTable::KeepVisible $w
update
check {$raiseCount==1} "Lost fallback when the helper is unavailable"
closesafe $w
check {![info exists ::QuickTable::data($w,owned)]} "Finder leaked its owner flag"
rename ::NetNavigator::open {}
rename ::NetNavigator::RaiseAfterJump {}
rename ::NetNavigator::OriginalRaise ::NetNavigator::RaiseAfterJump
set ::env(ORCAD_CAPTCL_ADOPT_CHILD) 0
set nativePage p1; set selected a; set calls {}
puts "PASS: owned finder stays mapped on double-click, no redundant raise or redraw, fallback preserved"

::QuickParts::Open locate
update
# The host may pass only a control character, or send it after the Tk key.
# No editing in this test may reach the drawing or a different Text widget.
set calls {}
$inputBox insert 1.0 C309
sendKey $inputBox <BackSpace>
check {[$inputBox get 1.0 end-1c] eq "C30"} "Backspace at end"
$inputBox insert end 12
$inputBox mark set insert 1.3
sendKey $inputBox <Delete>
check {[$inputBox get 1.0 end-1c] eq "C302"} "Forward delete"
$inputBox tag add sel 1.1 1.3
sendKey $inputBox <BackSpace>
check {[$inputBox get 1.0 end-1c] eq "C2"} "Backspace selected range"
$inputBox mark set insert 1.1
$inputBox insert insert 300
proc hostKey {field sym char ms} {
    # Tk event generate cannot synthesize a standalone WM_CHAR on Windows.
    if {![::QuickParts::EditorKey $field $sym $char $ms]} {$field insert insert $char}
}
hostKey $inputBox ?? "\x08" 10000
check {[$inputBox get 1.0 end-1c] eq "C302"} "Standalone backspace control"
$inputBox insert insert 1
hostKey $inputBox BackSpace "\x08" 11000
hostKey $inputBox ?? "\x08" 11001
check {[$inputBox get 1.0 end-1c] eq "C302"} "Duplicate backspace control"
$inputBox mark set insert 1.0
hostKey $inputBox ?? "\x08" 12000
hostKey $inputBox ?? "\x7f" 13000
hostKey $inputBox ?? "\x0d" 14000
check {[$inputBox get 1.0 end-1c] eq "302"} "Standalone delete and stray CR"
hostKey $inputBox ?? "\x06" 15000
check {[$inputBox get sel.first sel.last] eq "302"} "Standalone Ctrl+F"
sendKey $inputBox <Delete>
check {[$inputBox get 1.0 end-1c] eq "" && ![llength $calls]} "Selected deletion edited the drawing"
sendKey $inputBox <KeyPress-c>
sendKey $inputBox <KeyPress-3>
sendKey $inputBox <Control-a>
check {[$inputBox get sel.first sel.last] eq "c3"} "Typing or Select All blocked"
check {![::QuickParts::EditorKey $inputBox v "\x16" 16000]} "Blocked standard paste"
closesafe $w
puts "PASS: local BackSpace/Delete, selected text, standalone controls, duplicate delivery and typing"

proc deliverFind {} {
    ::QuickFindKey::Dispatch $::QuickFindKey::serial [clock seconds]
}
set findName "Locate Parts By Reference"
set savedOverrides $::QuickKeys::Active
set ::QuickFindKey::lastNative ""
set ::QuickKeys::Active [list $findName Ctrl+F7]
deliverFind
set ::QuickKeys::Active [list $findName ""]
deliverFind
set ::QuickKeys::Active $savedOverrides
::QuickFindKey::Dispatch $::QuickFindKey::serial [expr {[clock seconds]-3}]
::QuickFindKey::Dispatch [expr {$::QuickFindKey::serial-1}] [clock seconds]
set ::QuickParts::busy 1; deliverFind; set ::QuickParts::busy 0
proc IsSchematicViewActive {} {return 0}
deliverFind
proc IsSchematicViewActive {} {return 1}
check {![winfo exists $w]} "Rebound, disabled, stale, busy or non-schematic Find dispatched"
set ::QuickFindKey::lastNative [clock clicks -milliseconds]
deliverFind
check {![winfo exists $w]} "Helper duplicated a native Find"
set ::QuickFindKey::lastNative ""
set messages [file join $::env(TEMP) "oqt-test-find-[pid]-[clock clicks]"]
set channel [open $messages {WRONLY EXCL CREAT}]
puts $channel "find-ready"
puts $channel {find [set ::unexpected 1]}
puts $channel "find [clock seconds]"
close $channel
set ::QuickFindKey::pipe [open $messages r]
foreach step {ready malformed find} {::QuickFindKey::Read $::QuickFindKey::pipe $::QuickFindKey::serial}
after 100 {set ::findDone 1}
vwait ::findDone
check {[winfo exists $inputBox] && ![info exists unexpected]} "Find notification did not open the editor"
::QuickFindKey::Close
file delete $messages
closesafe $w
set channel [open $messages {WRONLY EXCL CREAT}]
puts $channel "find-priority-ready"
puts $channel {find-owned [set ::unexpected 1]}
puts $channel "find-owned [clock seconds]"
close $channel
set ::QuickFindKey::pipe [open $messages r]
set ::QuickFindKey::lastNative [clock clicks -milliseconds]
foreach step {ready malformed} {::QuickFindKey::Read $::QuickFindKey::pipe $::QuickFindKey::serial}
check {![winfo exists $inputBox] && ![info exists unexpected]} "Unexpected dispatch"
::QuickFindKey::Read $::QuickFindKey::pipe $::QuickFindKey::serial
check {[winfo exists $inputBox] && $::QuickFindKey::pending eq ""} "Owned Find must open synchronously"
update
check {[winfo ismapped $w]} "Find window not mapped"
::QuickFindKey::Close
file delete $messages
closesafe $w
set reloc {}
rename ::QuickPalette::Relocate ::QuickPalette::RealRelocate
proc ::QuickPalette::Relocate {rect} {set ::reloc $rect}
set channel [open $messages {WRONLY EXCL CREAT}]
puts $channel "toolbar-watch-ready"
puts $channel "area -1200 40 -200 760"
close $channel
set ::QuickFindKey::pipe [open $messages r]
::QuickFindKey::Read $::QuickFindKey::pipe $::QuickFindKey::serial
::QuickFindKey::Read $::QuickFindKey::pipe $::QuickFindKey::serial
check {$reloc eq {-1200 40 -200 760}} "Merged relay did not forward toolbar area"
::QuickFindKey::Close
rename ::QuickPalette::Relocate {}
rename ::QuickPalette::RealRelocate ::QuickPalette::Relocate
file delete $messages
puts "PASS: priority Find consumes the request immediately even after a recent native action"
puts "PASS: schematic-only Find delivery, native deduplication, stale events and overrides"

::QuickParts::Open locate
update
clipboard clear; clipboard append -- $input
$w.top.input.paste invoke
$w.top.controls.find invoke
update
check {[lsort $selected] eq {a b c m}} "Current page selection $selected [$w.status cget -text]"
check {[llength $::QuickParts::results]==7 && [llength $::QuickParts::missing]==1} "Results not displayed"
$w.bar.missing invoke
check {[clipboard get] eq "R88"} "Wrong missing clipboard"
$w.bar.copy invoke
check {[llength [split [clipboard get] ,]]==6} "Copy did not deduplicate"
::QuickTable::Select $w.table 3
$w.bar.next invoke
check {$nativePage eq "p2" && $selected eq "f"} "Cross-page forward"
$w.bar.page invoke
check {[lsort $selected] eq {f g}} "Batch selection of destination"
$w.bar.prev invoke
check {$nativePage eq "p1" && $selected eq "m"} "Cross-page back"
::QuickTable::Move $w.table last 1
check {$nativePage eq "p3" && $selected eq "z"} "Wrong schematic"
::QuickTable::Copy $w.table
check {[string match "C10\t*" [clipboard get]]} "TSV row copy"
$w.top.input.text delete 1.0 end; $w.top.input.text insert end X999
set copyBefore [clipboard get]
$w.bar.copy invoke
check {[clipboard get] eq $copyBefore && [$w.bar.copy cget -state] eq "disabled"} "Old results copied after input change"
$w.top.controls.find invoke
check {$selected eq "z" && [$w.bar.page cget -state] eq "disabled"} "Empty match cleared selection"
closesafe $w
puts "PASS: classic Tk paste, copy found/missing, previous/next, page batch, no-match preservation"

set refs(e) R?
check {[lindex [::QuickParts::Collect $token all {R?} {}] 2]==1} "Unannotated reference accepted"
set refs(e) R3
set nativePage p1; set selected a; set calls {}
set refs(a) R99
check {[catch {::QuickParts::SelectRows $token [lrange $rows 1 1]}] && ![llength $calls]} "Stale reference"
set refs(a) R2
set wrongOpen 1
check {[catch {::QuickParts::SelectRows $token [lrange $rows 4 4]}] && $selected eq "a"} "Wrong page accepted"
set wrongOpen 0; set skippedId 11
check {[catch {::QuickParts::SelectRows $token [lrange $rows 0 2]}] && $selected eq "a"} "Partial selection not restored"
set skippedId {}; set nativeDesign other
check {[catch {::QuickParts::SelectRows $token [lrange $rows 1 1]}] && $selected eq "a"} "Stale design"
set nativeDesign d; set reused 1
check {[catch {::QuickParts::Collect $token all $keys {}}]} "Reused schematic not refused"
set reused 0
set selected {a b}
check {![::QuickParts::SimilarEnabler] && [catch {::QuickParts::Seed}]} "Ambiguous seed"
puts "PASS: stale design, wrong activation, stale reference, incomplete selection recovery and reuse guard"

set selected a
::QuickParts::Open similar
update
check {[bind $w <Control-f>] eq ""} "Find binding leaked into similar parts"
check {[llength [::QuickParts::Criteria]]==2} "Value and footprint defaults"
$w.top.controls.find invoke
check {[lsort $selected] eq {a b}} "Case, value and footprint match $selected [$w.status cget -text]"
::QuickParts::Fold 1; update
check {![winfo ismapped $w.top.fields] && [::QuickTable::Page $w.table]>=4} "Compact results"
$w.top.controls.fold invoke; update
check {[winfo ismapped $w.top.fields]} "Cannot reopen filters"
set i 0
foreach pair [lindex $::QuickParts::seed 3] {
    if {[lsearch -exact [lindex $pair 0 1] MPN]>=0} {set mpn $i}
    if {[lindex $pair 1] eq ""} {check {[$w.top.fields.c$i cget -state] eq "disabled"} "Empty available"}
    incr i
}
$w.top.controls.all invoke
$w.top.fields.c$mpn invoke
$w.top.controls.find invoke
check {[::QuickParts::References $::QuickParts::results] eq {R2 R10 R21}} "MPN or leading zero was not exact"
set other [lindex $::QuickParts::results end]
set makers(i) OLD
check {[catch {::QuickParts::SelectRows $token [list $other] $::QuickParts::conditions}]} "Stale attribute"
foreach key [array names ::QuickParts::chosen] {set ::QuickParts::chosen($key) 0}
check {[catch {::QuickParts::Criteria}]} "No criteria allowed"
closesafe $w
puts "PASS: seed sample, AND filters, custom aliases, missing fields, case and leading zeroes"

set nativePage p1
::QuickParts::Open locate
update
set emptySize [list [winfo width $w] [winfo height $w]]
set anchor [expr {[winfo y $w]+[winfo height $w]}]
set line [font metrics $::QuickTable::face -linespace]
check {![winfo ismapped $w.table] && ![winfo ismapped $w.bar] && ![winfo ismapped $w.top.summary] &&
       ![winfo ismapped $w.top.controls.fold] && [winfo ismapped $w.top.input.text] &&
       [winfo width $w] < 75*[font measure $::QuickTable::face 0] &&
       [winfo height $w] < 12*$line} "Finder should start with just the query controls"
proc compactQuery {text} {
    global w
    $w.top.input.text delete 1.0 end
    $w.top.input.text insert 1.0 $text
    $w.top.controls.find invoke
    update
}
compactQuery R2
set singleH [winfo height $w]
check {[winfo ismapped $w.table.body] && [winfo ismapped $w.bar.copy] &&
       ![winfo ismapped $w.table.y] && ![winfo ismapped $w.table.x] &&
       [winfo ismapped $w.top.input] && [::QuickTable::Page $w.table]==1 &&
       $singleH>[lindex $emptySize 1] && abs([winfo y $w]+$singleH-$anchor)<=2} "Single result geometry"
compactQuery X999
check {![winfo ismapped $w.table] && ![winfo ismapped $w.bar.prev] &&
       [winfo ismapped $w.top.miss] && [winfo ismapped $w.bar.missing]} "No match should only offer to copy misses"
$w.bar.missing invoke
check {[clipboard get] eq "X999"} "Missing-only list not copied"
compactQuery {R01 R2 R10 U1 C10 C8 R1 X999}
set batchH [winfo height $w]
set visible [::QuickTable::Page $w.table]
set rowH $::QuickTable::data($w.table,line)
check {$visible>=1 && $visible<=6 && ($visible==6 || $batchH+$rowH>$anchor) &&
       [winfo height $w.table.body]==$visible*$rowH && [winfo ismapped $w.table.y] &&
       ![winfo ismapped $w.table.x] && $batchH>$singleH &&
       abs([winfo y $w]+$batchH-$anchor)<=2} "Batch should expand upwards by at most six whole rows"
foreach b [winfo children $w.bar] {
    check {[winfo ismapped $b] && [winfo width $b]>=[winfo reqwidth $b] &&
           [winfo x $b]+[winfo width $b]<=[winfo width $w.bar]} "Clipped button $b"
}
set customW [expr {[winfo width $w]+48}]
set customH [expr {$singleH+$rowH+8}]
wm geometry $w [format "%dx%d" $customW $customH]
update
compactQuery {R2 R10}
check {[winfo width $w]==$customW && [winfo height $w]==$customH} "User resizing lost on next search"
$w.top.controls.page invoke
update
check {![winfo ismapped $w.table] && [winfo height $w]==[lindex $emptySize 1]} "Changing scope should clear results"
compactQuery {R2 R10}
check {[winfo height $w]==$customH} "Custom results height lost after changing scope"
puts "PASS: compact finder [join $emptySize x], single H=$singleH, batch H=$batchH, missing-only copy and manual resize"

set many {}
for {set idx 0} {$idx<10000} {incr idx} {lappend many [list R$idx P0 Long 0402 Main]}
::QuickTable::SetRows $w.table $many
::QuickTable::Move $w.table last
::QuickTable::Scroll $w.table moveto 0.5
update
check {[llength [$w.table.body find all]]<420 && $::QuickTable::data($w.table,top)==5000} "All rows rendered or bad scroll"
check {[::QuickTable::Index $w.table]==9999} "Wrong keyboard position"
check {[winfo height $w]<=730 && [winfo width $w]<=1366} "Window extends beyond work area"
closesafe $w
check {![llength [array names ::QuickTable::data "$w.table,*"]]} "Table leaked state"
set defaults [::OrCADQuickTools::Defaults]
set action1 [lindex $defaults 15]; set action2 [lindex $defaults 16]
check {[lindex $action1 1] eq "Ctrl+F" && [lindex $action2 1] eq ""} "Defaults collide"
set new [::QuickKeys::Apply $defaults [list [lindex $action1 0] Ctrl+F7 [lindex $action2 0] Ctrl+F8]]
check {[lindex $new 15 1] eq "Ctrl+F7" && [lindex $new 16 1] eq "Ctrl+F8"} "Cannot bind new commands"
puts "PASS: window bounds, virtualized 10000 rows, cleanup and locator shortcut overrides"
