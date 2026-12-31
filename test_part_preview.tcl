# Standalone Tcl 8.4 mocks. Never load this file into Capture.
source [file join [file dirname [info script]] src OrCADQuickTools.core.tcl]
source [file join [file dirname [info script]] src OrCADPartPreview.tcl]
# A generic test-only field exercises literal slashes and user customization.
rename ::PartPreview::Fields ::PartPreview::PublicDefaultFields
proc ::PartPreview::Fields {} {
    return [linsert [::PartPreview::PublicDefaultFields] 2 [list "\u81EA\u5B9A\u4E49\u5C5E\u6027" {User_P/N} {}]]
}
proc assert {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}
set ::strings 0; set ::states 0; set ::stringDeletes 0; set ::stateDeletes 0
set ::selection partA; set ::active 1; set ::page pageA
set ::events {}; set ::output {}; set ::session {}; set ::reads {}; set ::fault 0
array set ::type {partA 13 partB 13 wire 20 label 23}
array set ::ids {partA 101 partB 202}
array set ::properties {
    partA,Reference R301
    partA,Value 10K
    partA,User_P/N {EXAMPLE-001;$test[3]}
    {partA,PCB Footprint} 0402
    partA,Description {1%, 1/16W}
    partA,Manufacturer Example
    {partA,Part Number} INTERNAL-001
    {partA,ManuFacturer P/N} MODEL-0402
    partA,MPN SECONDARY-MODEL
    partB,Reference C302
    partB,Value 100nF
}
proc IsSchematicViewActive {} {return $::active}
proc GetSelectedObjects {} {if {$::fault} {error "Test selection unavailable"}; return $::selection}
proc GetActivePage {} {return $::page}
proc DboBaseObject_GetObjectType {object} {return $::type($object)}
proc RegisterAction args {lappend ::events $args}
proc DboTclHelper_sMakeCString {{value {}}} {
    set pointer cs[incr ::strings]; set ::buffer($pointer) $value; return $pointer
}
proc DboTclHelper_sGetConstCharPtr {pointer} {return $::buffer($pointer)}
proc DboTclHelper_sDeleteCString {pointer} {
    assert {[info exists ::buffer($pointer)]} "Double-freed string"
    unset ::buffer($pointer); incr ::stringDeletes
}
proc DboState {} {
    set id st[incr ::states]; set ::okay($id) 1
    interp alias {} $id {} stateCommand $id
    return $id
}
proc stateCommand {id method args} {
    switch -- $method {
        OK - Succeeded {return $::okay($id)}
        Code {return [expr {$::okay($id) ? 0 : 1022}]}
        -delete {unset ::okay($id); rename $id {}; incr ::stateDeletes}
        default {error "Unexpected state method: $method"}
    }
}
proc partA {method args} {return [partCommand partA $method $args]}
proc partB {method args} {return [partCommand partB $method $args]}
proc partCommand {object method arguments} {
    switch -- $method {
        GetId {return $::ids($object)}
        GetEffectivePropStringValue {
            set name $::buffer([lindex $arguments 0]); set value [lindex $arguments 1]
            lappend ::reads $name
            set status [DboState]
            if {[info exists ::properties($object,$name)]} {set ::buffer($value) $::properties($object,$name)} \
            else {set ::okay($status) 0}
            return $status
        }
        GetReference {set ::buffer([lindex $arguments 0]) $::fallbackReference; return}
        GetPartValue {set ::buffer([lindex $arguments 0]) fallbackValue; return}
        NewEffectivePropsIter {
            set iterId ep[incr ::iterSeq]
            set entries {}
            foreach k [lsort [array names ::properties "$object,*"]] {
                set propName [string range $k [expr {[string length $object]+1}] end]
                lappend entries [list $propName $::properties($k)]
            }
            set ::epEntries($iterId) $entries
            set ::epIndex($iterId) 0
            interp alias {} $iterId {} effIterCmd $iterId
            return $iterId
        }
        default {error "Unexpected database method, must never write: $method"}
    }
}
proc DboState_WriteToSessionLog {pointer} {lappend ::session $::buffer($pointer)}
rename ::PartPreview::Emit ::PartPreview::RealEmit
proc ::PartPreview::Emit {message} {lappend ::output $message}
set ::fallbackReference R999
set ::PartPreview::Preference [file join $::env(TEMP) OrCADPreviewTest-[pid]-[clock clicks] enabled]
set ::PartPreview::FieldsPreference [file join [file dirname $::PartPreview::Preference] part-preview.fields]

::PartPreview::Initialize
::PartPreview::Initialize
assert {[llength $::events]==1 && [lindex [lindex $::events 0] 0] eq "_cdnOrSchViewCmdComplete"} "Click event not registered once"
assert {[::PartPreview::NeedsCallback OnLButtonUp] && ![::PartPreview::NeedsCallback ZoomIn]} "Wrong trigger"
::PartPreview::OnCommand OnLButtonUp
assert {[llength $::output]==0 && $::PartPreview::Pending ne ""} "Preview read database in mouse callback"
::PartPreview::OnCommand OnLButtonUp
update idletasks
assert {[llength $::output]==1} "Burst click callbacks did not coalesce"
set first [lindex $::output 0]
assert {[string first {EXAMPLE-001;$test[3]} $first] >= 0} "Custom value damaged or evaluated as Tcl"
assert {[string first "\u81EA\u5B9A\u4E49\u5C5E\u6027\uFF1A" $first] >= 0 && [lsearch -exact $::reads User_P/N] >= 0} "Literal custom property key missing"
assert {[string first {0402} $first] >= 0 && [string first {1%, 1/16W} $first] >= 0} "Other fields missing"
set modelLabel "\u5382\u5BB6\u578B\u53F7\uFF1A"
set codeLabel "\u7269\u6599\u7F16\u7801\uFF1A"
assert {[string first "${codeLabel}INTERNAL-001\n\u5382\u5BB6\uFF1AExample\n${modelLabel}MODEL-0402\n" $first]>=0} "Material code, manufacturer and model must be independent adjacent rows"
assert {[string first SECONDARY-MODEL $first]<0} "Later manufacturer alias overrode the first match"
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[llength $::output]==1} "Same part spammed the log"
set ::properties(partA,User_P/N) NEW-PN
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[llength $::output]==2 && [string first NEW-PN [lindex $::output end]] >= 0} "Same-part property edit not reflected"
set ::selection partB
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[llength $::output]==3 && [string first C302 [lindex $::output end]] >= 0} "Second component not displayed"
assert {[string first "\u81EA\u5B9A\u4E49\u5C5E\u6027" [lindex $::output end]] < 0} "Absent custom property not skipped"
assert {[string first $modelLabel [lindex $::output end]] < 0} "Missing manufacturer model printed an empty row"
set ::properties(partB,Manufacturer\ P/N) "  "
foreach alias [list MPN {Manufacturer Part Number} "\u5382\u5BB6\u578B\u53F7" {Manufacturer P/N}] {
    set ::properties(partB,$alias) "MODEL-$alias"
    set count [llength $::output]
    ::PartPreview::OnCommand OnLButtonUp; update idletasks
    set message [lindex $::output end]
    assert {[llength $::output]==$count+1 && [string first "${modelLabel}MODEL-$alias\n" $message]>=0} "Missing or stale manufacturer model for $alias"
    assert {[string first $codeLabel $message]<0} "Manufacturer model duplicated as material code"
    unset ::properties(partB,$alias)
}
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[string first $modelLabel [lindex $::output end]]<0} "Removed manufacturer model remained visible"
set count [llength $::output]
foreach selected [list {} wire label {partA partB}] {
    set ::selection $selected; ::PartPreview::OnCommand OnLButtonUp; update idletasks
    assert {[llength $::output]==$count} "Invalid selection printed properties"
}
set ::selection partB
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[llength $::output]==$count+1} "Reselect after blank click not displayed"
set count [llength $::output]
set ::active 0; ::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[llength $::output]==$count} "Non-schematic preview ran"
set ::active 1; set ::page pageB
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[llength $::output]==$count+1} "Same ID on different page suppressed"
set ::selection partA
::PartPreview::OnCommand OnLButtonUp
set ::selection partB
update idletasks
assert {[string first R301 [lindex $::output end]] < 0} "Deferred callback retained stale part pointer"
set ::DboBaseObject_PLACED_INSTANCE 99; set ::type(partB) 99
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[llength [::PartPreview::Identity]]==3} "Native placed-instance enum ignored"
unset ::DboBaseObject_PLACED_INSTANCE; set ::type(partB) 13

set ::selection partA
set ::properties(partA,Description) "Line1\nLine2\t[binary format c 0]Text"
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[string first {Line1 Line2 Text} [lindex $::output end]] >= 0} "Multiline/control chars not sanitized"
assert {[string length [::PartPreview::Clean [string repeat A 2000]]]==1003} "Unbounded field output"
unset ::properties(partA,Reference)
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[string first R999 [lindex $::output end]] >= 0} "Native getter fallback failed"
set temporary [DboTclHelper_sMakeCString BAD]
::PartPreview::FreeString $temporary
assert {$::strings==$::stringDeletes && $::states==$::stateDeletes} "Temporary pointers leaked"

set ::fault 1
proc capturePreviewError {command operation} {set ::previewError [lindex $command end]}
trace add execution puts enter capturePreviewError
::PartPreview::OnCommand OnLButtonUp; update idletasks
trace remove execution puts enter capturePreviewError
assert {[string first "\u5668\u4EF6\u53C2\u6570\u9884\u89C8\u5931\u8D25" $::previewError] >= 0 && [string first "Test selection unavailable" $::previewError] >= 0} "Preview fault lost localization or technical detail"
assert {!$::PartPreview::Busy && $::PartPreview::Pending eq ""} "Read failure leaked busy/timer"
set ::fault 0
::PartPreview::OnCommand OnLButtonUp
::PartPreview::Toggle
assert {!$::PartPreview::Enabled && $::PartPreview::Pending eq "" && ![::PartPreview::NeedsCallback OnLButtonUp]} "Disable did not cancel preview"
set count [llength $::output]
::PartPreview::OnCommand OnLButtonUp; update idletasks
assert {[llength $::output]==$count} "Disabled feature still printed"
set f [open $::PartPreview::Preference r]; set saved [read $f]; close $f
assert {$saved eq "0"} "Preference not persisted"
set testPreference $::PartPreview::Preference
set testFieldsPreference $::PartPreview::FieldsPreference
source [file join [file dirname [info script]] src OrCADPartPreview.tcl]
set ::PartPreview::Preference $testPreference
set ::PartPreview::FieldsPreference $testFieldsPreference
# Re-source reloads only procedure bodies, never re-registers or resets enabled.
::PartPreview::Initialize
assert {!$::PartPreview::Enabled && [llength $::events]==1} "Reload duplicated event or reset preference"
rename ::PartPreview::Emit {}
rename ::PartPreview::RealEmit ::PartPreview::Emit
::PartPreview::Emit "\u81EA\u5B9A\u4E49\u5C5E\u6027\uFF1AEXAMPLE-TEST"
assert {[llength $::session]==1 && [string first EXAMPLE-TEST [lindex $::session 0]] >= 0} "Session log output missing"
assert {$::strings==$::stringDeletes && $::states==$::stateDeletes} "Log output leaked pointers"
set ::PartPreview::Initialized 0; set ::PartPreview::Enabled 1
::PartPreview::Initialize
assert {!$::PartPreview::Enabled} "Startup ignored saved disabled preference"
::PartPreview::Toggle
set f [open $::PartPreview::Preference r]; set saved [read $f]; close $f
assert {$saved eq "1" && $::PartPreview::Enabled} "Enable preference not saved"
file delete $::PartPreview::Preference
# --- Field configuration unit tests ---
::PartPreview::ResetConfig
set defaultCfg [::PartPreview::DefaultConfig]
assert {[llength $defaultCfg] == 7} "Unexpected default field count"
assert {[::PartPreview::ParseAliases " Foo, Bar\uFF0CFoo , \n Baz "] eq {Foo Bar Baz}} "Alias parsing failed"
foreach bad [list \
    {} \
    [list [list 0 Value {Value} GetPartValue]] \
    [list [list 1 {} {Value} GetPartValue]] \
    [list [list 1 Value {Value} GetPartValue] [list 1 value {Other} {}]] \
    [list [list 1 Custom {} {}]] \
    [list [list 2 Value {Value} GetPartValue]] \
    [list [list 1 Value {Value} ExecArbitraryMethod]]] {
    assert {[catch {::PartPreview::NormalizeConfig $bad}]} "Invalid field config accepted: $bad"
}
foreach badFile [list {set ::injected 1} {OrCADQuickTools-PreviewFields-1 {}} [list OrCADQuickTools-PreviewFields-1 [list [list 1 Bad {A} {puts evil}]]]] {
    ::PartPreview::WriteConfigFile $::PartPreview::FieldsPreference $badFile
    ::PartPreview::InvalidateConfig
    assert {[::PartPreview::ConfiguredRows] eq $defaultCfg && ![info exists ::injected]} "Corrupt/unsafe config did not fall back safely"
}
# Save custom field, reorder, and hide Description; verify Display updates immediately
set customCfg $defaultCfg
lset customCfg 3 0 0
set customCfg [linsert $customCfg 0 [list 1 "\u6D4B\u8BD5\u5B57\u6BB5" {MissingKey Custom_Alt} {}]]
set ::properties(partA,Custom_Alt) "ALT-VAL-42"
::PartPreview::SaveConfig $customCfg
assert {[file isfile $::PartPreview::FieldsPreference]} "FieldsPreference not written"
set ::selection partA
set ::PartPreview::Enabled 1
set ::output {}
rename ::PartPreview::Emit ::PartPreview::RealEmit2
proc ::PartPreview::Emit {message} {lappend ::output $message}
::PartPreview::OnCommand OnLButtonUp; update idletasks
set cfgOut [lindex $::output 0]
assert {[string first "\u6D4B\u8BD5\u5B57\u6BB5\uFF1AALT-VAL-42\n" $cfgOut] == [string first "\n" $cfgOut]+1} "Custom field not placed first or alias priority failed"
assert {[string first "\u63CF\u8FF0\uFF1A" $cfgOut] < 0} "Hidden Description still shown in preview"
set allLabels {}
foreach item [::PartPreview::AllFields] {lappend allLabels [lindex $item 0]}
assert {[lsearch -exact $allLabels "\u6D4B\u8BD5\u5B57\u6BB5"] >= 0 && [lsearch -exact $allLabels "\u63CF\u8FF0"] >= 0} "AllFields lost hidden or custom field"
rename ::PartPreview::Emit {}
rename ::PartPreview::RealEmit2 ::PartPreview::Emit
# Reset restores defaults and deletes the custom file
::PartPreview::ResetConfig
assert {![file exists $::PartPreview::FieldsPreference] && [::PartPreview::ConfiguredRows] eq $defaultCfg} "ResetConfig failed"

# --- Read-only schematic property scanning tests ---
set ::iterSeq 0
set ::vTypes 0; set ::vTypeDeletes 0
set ::ints 0; set ::intDeletes 0
proc DboTclHelper_sMakeDboValueType {} {incr ::vTypes; return vt$::vTypes}
proc DboTclHelper_sDeleteDboValueType {p} {incr ::vTypeDeletes}
proc DboTclHelper_sMakeInt {} {incr ::ints; return int$::ints}
proc DboTclHelper_sDeleteInt {p} {incr ::intDeletes}
proc effIterCmd {iterId method namePtr valPtr typePtr editPtr} {
    assert {$method eq "NextEffectiveProp"} "Unexpected iter method: $method"
    set st [DboState]
    set idx $::epIndex($iterId)
    set entries $::epEntries($iterId)
    if {$idx >= [llength $entries]} {
        set ::okay($st) 0
        return $st
    }
    foreach {n v} [lindex $entries $idx] break
    set ::buffer($namePtr) $n
    set ::buffer($valPtr) $v
    incr ::epIndex($iterId)
    return $st
}
proc delete_DboEffectivePropsIter {iterId} {
    unset ::epEntries($iterId); unset ::epIndex($iterId)
    rename $iterId {}
}
proc makeListIter {prefix items nextMethod} {
    set id ${prefix}[incr ::iterSeq]
    set ::listItems($id) $items
    set ::listIdx($id) 0
    interp alias {} $id {} listIterCmd $id $nextMethod
    return $id
}
proc listIterCmd {id expected method state} {
    assert {$method eq $expected} "Unexpected list iter method: $method"
    set i $::listIdx($id)
    if {$i >= [llength $::listItems($id)]} {return NULL}
    incr ::listIdx($id)
    return [lindex $::listItems($id) $i]
}
proc delete_DboLibViewsIter {id} {unset ::listItems($id); unset ::listIdx($id); rename $id {}}
proc delete_DboSchematicPagesIter {id} {unset ::listItems($id); unset ::listIdx($id); rename $id {}}
proc delete_DboPagePartInstsIter {id} {unset ::listItems($id); unset ::listIdx($id); rename $id {}}
set ::IterDefs_SCHEMATICS 1
proc DboViewToDboSchematic {v} {return schemA}
proc DboLibToDboDesign {l} {return $l}
proc pageA {method args} {
    switch -- $method {
        GetContainingLib {return designA}
        NewPartInstsIter {return [makeListIter pi {partA partB} NextPartInst]}
        default {error "Unexpected pageA method: $method"}
    }
}
proc designA {method args} {
    switch -- $method {
        NewViewsIter {return [makeListIter vw {viewA} NextView]}
        default {error "Unexpected designA method: $method"}
    }
}
proc schemA {method args} {
    switch -- $method {
        NewPagesIter {return [makeListIter pg {pageA} NextPage]}
        default {error "Unexpected schemA method: $method"}
    }
}
set ::properties(partA,Color) "Black"
set ::properties(partB,Primitive) "YES"
set ::properties(partA,Tolerance) "1%"
set ::properties(partB,Tolerance) "5%"
set ::properties(partA,Value) "10K"
set ::properties(partB,Value) "100nF"
set ::selection {partA}
set ::page pageA
set ::active 1
set scanSel [::PartPreview::ScanProperties auto]
assert {[lindex $scanSel 0] eq "selected" && [lindex $scanSel 1] == 1} "Auto scan did not prefer selected part"
array unset scanMap
foreach row [lindex $scanSel 2] {set scanMap([lindex $row 0]) $row}
assert {[info exists scanMap(Tolerance)] && [lindex $scanMap(Tolerance) 1] == 1 && [lindex $scanMap(Tolerance) 2] eq "1%" && ![lindex $scanMap(Tolerance) 3]} "Missing scanned Tolerance"
assert {[info exists scanMap(Color)] && [lindex $scanMap(Color) 3] == 1} "Color should be flagged as system property"
set ::selection {}
set scanAll [::PartPreview::ScanProperties auto]
assert {[lindex $scanAll 0] eq "design" && [lindex $scanAll 1] == 2} "Auto scan did not fall back to design"
array unset scanMap
foreach row [lindex $scanAll 2] {set scanMap([lindex $row 0]) $row}
assert {[lindex $scanMap(Tolerance) 1] == 2} "Design scan count mismatch for Tolerance"
assert {[info exists scanMap(Primitive)] && [lindex $scanMap(Primitive) 3] == 1} "Primitive should be flagged as system property"
assert {[catch {::PartPreview::ScanProperties selected}]} "Empty selection must error when scope is selected"
assert {$::strings==$::stringDeletes && $::states==$::stateDeletes && $::vTypes==$::vTypeDeletes && $::ints==$::intDeletes} "Scan leaked temporary DBO objects"
unset ::properties(partA,Color) ::properties(partB,Primitive) ::properties(partA,Tolerance) ::properties(partB,Tolerance)

file delete [file dirname $::PartPreview::Preference]
assert {$::PartPreview::Pending eq "" && !$::PartPreview::Busy} "Preview leaked idle callbacks"
puts "PASS: native click/deferred reads, generic custom fields, aliases/fallback, dedup/changed properties, invalid selections, enum, errors, reload/preference, field config UI helpers, schematic property scan, log and pointer cleanup; no database writes"
