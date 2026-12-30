# OrCAD Capture 16.6 / Tcl 8.4. Native off-page graphic replacement.
# No NewOffPageConnector/DeleteOffPageConnector fallback: those can leave
# dangling editor objects in older Capture builds. Test on a saved COPY first.
namespace eval ::OffPageDirection {
    variable Busy 0
    variable LogFile ""
}

proc ::OffPageDirection::Null {o} {expr {$o eq "" || $o eq "NULL"}}
proc ::OffPageDirection::Enabler {args} {
    if {[catch {GetSelectedObjects} objects]} {return 0}
    foreach object $objects {
        if {![catch {DboBaseObject_GetObjectType $object} type] && $type == 38} {return 1}
    }
    return 0
}
proc ::OffPageDirection::Check {s stage} {
    if {![$s Succeeded]} {
        set msg [DboTclHelper_sMakeCString]
        set details ""
        catch {
            $s Message $msg
            set details [DboTclHelper_sGetConstCharPtr $msg]
        }
        ::QuickToolsDbo::FreeStrings [list $msg]
        error "$stage \u8C03\u7528\u5931\u8D25\uFF08\u9519\u8BEF\u7801 [$s Code]\uFF09\u3002$details"
    }
}
# DboState is mutable. A completed iterator leaves code 1022 (normal EOF),
# which must not be checked as the result of an unrelated property read.
# Accept 1022 ONLY for Next* returning NULL; all other failures remain fatal.
proc ::OffPageDirection::Next {iterator method} {
    return [::QuickToolsDbo::Next $iterator $method]
}
proc ::OffPageDirection::Read {o method} {
    set s [DboState]
    set code [catch {
        set value [$o $method $s]
        Check $s $method
    } message]
    catch {$s -delete}
    if {$code} {error $message}
    return $value
}
proc ::OffPageDirection::Text {o method} {
    return [::QuickToolsDbo::String $o $method]
}
proc ::OffPageDirection::PropertyValue {o name} {
    return [::QuickToolsDbo::String $o GetEffectivePropStringValue $name]
}
proc ::OffPageDirection::SetPropertyVerified {o name value} {
    if {![catch {PropertyValue $o $name} current] && $current eq $value} {return}
    set pointers {}
    set status ""
    set code [catch {
        lappend pointers [DboTclHelper_sMakeCString $name]
        lappend pointers [DboTclHelper_sMakeCString $value]
        set status [eval [linsert $pointers 0 $o SetEffectivePropStringValue]]
        if {![$status Succeeded] && [$status Code] != 1} {Check $status "SetEffectivePropStringValue $name"}
    } message]
    ::QuickToolsDbo::FreeStrings $pointers
    if {![Null $status]} {catch {$status -delete}}
    if {$code} {error $message}
    if {[PropertyValue $o $name] ne $value} {error "\u672A\u80FD\u4FDD\u7559\u5C5E\u6027 $name \u7684\u503C\u3002"}
}
proc ::OffPageDirection::XY {p} {
    list [DboTclHelper_sGetCPointX $p] [DboTclHelper_sGetCPointY $p]
}
proc ::OffPageDirection::Point {xy} {
    DboTclHelper_sMakeCPoint [lindex $xy 0] [lindex $xy 1]
}
proc ::OffPageDirection::Delta {a b} {
    list [expr {[lindex $a 0]-[lindex $b 0]}] [expr {[lindex $a 1]-[lindex $b 1]}]
}
proc ::OffPageDirection::Target {name} {
    switch -- [string toupper $name] {
        OFFPAGELEFT-L {return OFFPAGELEFT-R}
        OFFPAGELEFT-R {return OFFPAGELEFT-L}
        OFFPAGELEFT/L {return OFFPAGELEFT/R}
        OFFPAGELEFT/R {return OFFPAGELEFT/L}
        default {error "\u6682\u4E0D\u652F\u6301\u8DE8\u9875\u7B26\u53F7 $name\u3002\u8BF7\u9009\u62E9 OFFPAGELEFT-L\u3001OFFPAGELEFT-R\u3001OFFPAGELEFT/L \u6216 OFFPAGELEFT/R\u3002"}
    }
}
proc ::OffPageDirection::Log {message {summary ""}} {
    variable LogFile
    # The console gets a readable summary. Keep native details and traces in the log.
    if {$summary eq ""} {set summary $message}
    catch {puts "\u8DE8\u9875\u7B26\u53F7\uFF1A$summary"}
    if {$LogFile ne ""} {
        set f ""
        catch {
            set f [open $LogFile a]
            fconfigure $f -encoding utf-8
            puts $f $message
            close $f
            set f ""
        }
        if {$f ne ""} {catch {close $f}}
    }
}

# Work only with typed objects returned by the page iterator. Never cast
# arbitrary selections (labels, parts, wires) to off-page connector pointers.
proc ::OffPageDirection::Connectors {page} {
    set s [DboState]
    set it [$page NewOffPageConnectorsIter $s]
    Check $s NewOffPageConnectorsIter
    if {[Null $it]} {error "\u65E0\u6CD5\u8BFB\u53D6\u672C\u9875\u7684\u8DE8\u9875\u8FDE\u63A5\u7B26\u3002"}
    set result {}
    set code [catch {
        for {set o [Next $it NextOffPageConnector]} {![Null $o]} {set o [Next $it NextOffPageConnector]} {
            lappend result $o
        }
    } message]
    delete_DboPageOffPageConnectorsIter $it
    if {$code} {error $message}
    return $result
}
proc ::OffPageDirection::Pages {design} {
    set s [DboState]
    set views [$design NewViewsIter $s [::QuickToolsDbo::SchematicMode]]
    Check $s NewViewsIter
    if {[Null $views]} {error "\u65E0\u6CD5\u8BFB\u53D6\u8BBE\u8BA1\u4E2D\u7684\u539F\u7406\u56FE\u3002"}
    set result {}
    set pages NULL
    set code [catch {
        for {set v [Next $views NextView]} {![Null $v]} {set v [Next $views NextView]} {
            set sch [DboViewToDboSchematic $v]
            set pages [Read $sch NewPagesIter]
            if {[Null $pages]} {error "\u65E0\u6CD5\u8BFB\u53D6\u539F\u7406\u56FE\u9875\u9762\u3002"}
            for {set p [Next $pages NextPage]} {![Null $p]} {set p [Next $pages NextPage]} {lappend result $p}
            delete_DboSchematicPagesIter $pages
            set pages NULL
        }
    } message]
    if {![Null $pages]} {delete_DboSchematicPagesIter $pages}
    delete_DboLibViewsIter $views
    if {$code} {error $message}
    return $result
}
proc ::OffPageDirection::LibrarySymbol {lib name} {
    set s [DboState]
    set sym [$lib GetSymbol [DboTclHelper_sMakeCString $name] $s]
    if {![Null $sym] && [$s Succeeded]} {return $sym}
    # Cached symbol names can differ from source symbol names. Do not guess
    # their suffixes or reinterpret an opaque DboOffPageSymbol pointer.
    return NULL
}
proc ::OffPageDirection::CurrentSession {} {
    # Read the CURRENT borrowed pointer on each lookup. A pointer string is
    # not necessarily a callable Tcl object until DboSession -this wraps it.
    # Never construct a new native session, retain it globally, or delete it.
    if {![info exists ::DboSession_s_pDboSession] || [Null $::DboSession_s_pDboSession]} {
        error "\u5F53\u524D Capture \u4F1A\u8BDD\u4E0D\u53EF\u7528\u3002\u8BF7\u4FDD\u5B58\u5DE5\u4F5C\u5E76\u91CD\u542F Capture \u540E\u518D\u8BD5\u3002"
    }
    set session $::DboSession_s_pDboSession
    if {[namespace which -command $session] eq ""} {
        if {![llength [info commands DboSession]]} {
            error "\u65E0\u6CD5\u521D\u59CB\u5316 Capture \u4F1A\u8BDD\uFF0C\u7F3A\u5C11 DboSession \u63A5\u53E3\u3002\u8BF7\u91CD\u542F Capture \u540E\u518D\u8BD5\u3002"
        }
        if {[catch {DboSession -this $session} why]} {
            error "Capture \u4F1A\u8BDD\u521D\u59CB\u5316\u5931\u8D25\uFF0C\u672A\u66FF\u6362\u4EFB\u4F55\u8DE8\u9875\u7B26\u53F7\u3002\n$why"
        }
        if {[namespace which -command $session] eq ""} {
            error "\u521D\u59CB\u5316\u540E\u4ECD\u65E0\u6CD5\u4F7F\u7528 Capture \u4F1A\u8BDD\u3002\u8BF7\u4FDD\u5B58\u5DE5\u4F5C\u5E76\u91CD\u542F Capture \u540E\u518D\u8BD5\u3002"
        }
        Log "Initialized current Capture session wrapper: $session" "\u5DF2\u521D\u59CB\u5316 Capture \u4F1A\u8BDD\uFF08$session\uFF09\u3002"
    }
    return $session
}
proc ::OffPageDirection::Resolve {design pages source target} {
    # Reuse the design's actual symbol definitions, including old library
    # paths that no longer exist on this computer.
    foreach page $pages {
        foreach o [Connectors $page] {
            if {[string equal -nocase [Text $o GetSourceSymbolName] $target] &&
                [string equal -nocase [string map {\\ /} [Text $o GetSourceLibName]] [string map {\\ /} $source]]} {
                set s [DboState]
                set sym [$o GetSymbol $s]
                Check $s GetSymbol
                if {![Null $sym]} {return $sym}
            }
        }
    }
    # Do not substitute a stock symbol for a slash-named custom library part.
    set paths [list $source]
    if {[string match OFFPAGELEFT-* $target]} {
        lappend paths [file join [file dirname [info nameofexecutable]] library capsym.olb]
    }
    set session ""
    foreach path $paths {
        if {$path eq "" || ![file isfile $path]} {continue}
        if {$session eq ""} {set session [CurrentSession]}
        set s [DboState]
        if {[catch {$session GetLib [DboTclHelper_sMakeCString $path] $s} lib]} {
            # Never retry an uncertain native call or silently substitute a
            # different session. All resolution remains before the first write.
            error "\u5F53\u524D Capture \u4F1A\u8BDD\u65E0\u6CD5\u8BFB\u53D6\u7B26\u53F7\u5E93 $path\u3002\n$lib"
        }
        if {[Null $lib] || ![$s Succeeded]} {continue}
        set sym [LibrarySymbol $lib $target]
        if {![Null $sym]} {return $sym}
    }
    error "\u5728\u5F53\u524D\u8BBE\u8BA1\u53CA\u6E90\u5E93 $source \u4E2D\u5747\u672A\u627E\u5230\u914D\u5BF9\u7B26\u53F7 $target\u3002\u8BF7\u5148\u4ECE\u540C\u4E00\u7B26\u53F7\u5E93\u653E\u7F6E\u4E00\u4E2A $target\uFF0C\u518D\u91CD\u8BD5\u3002"
}

proc ::OffPageDirection::Basis {o} {
    set zero [XY [$o GetOffsetGraphicPoint [Point {0 0}]]]
    set x [XY [$o GetOffsetGraphicPoint [Point {10 0}]]]
    set y [XY [$o GetOffsetGraphicPoint [Point {0 10}]]]
    return [list [Delta $x $zero] [Delta $y $zero]]
}
proc ::OffPageDirection::Reflected {basis} {
    list [Delta {0 0} [lindex $basis 0]] [lindex $basis 1]
}
proc ::OffPageDirection::WireId {o} {
    set s [DboState]
    set wire [$o GetWire $s]
    Check $s GetWire
    if {[Null $wire]} {return ""}
    set id [$wire GetId $s]
    Check $s "GetId\uFF08\u6240\u8FDE\u5BFC\u7EBF\uFF09"
    return $id
}
proc ::OffPageDirection::Snapshot {o} {
    array set r {}
    set r(name) [Text $o GetName]
    set r(source) [Text $o GetSourceSymbolName]
    set r(library) [Text $o GetSourceLibName]
    set r(symbol) [Read $o GetSymbol]
    set r(location) [XY [Read $o GetLocation]]
    set r(hotspot) [XY [Read $o GetOffsetHotSpot]]
    set r(rotation) [Read $o GetRotation]
    set r(mirror) [MirrorFlag [Read $o GetMirror]]
    set r(color) [Read $o GetColor]
    set r(basis) [Basis $o]
    set r(wire) [WireId $o]
    set r(users) {}
    set it [Read $o NewUserPropsIter]
    if {![Null $it]} {
        set code [catch {
            for {set prop [Next $it NextUserProp]} {![Null $prop]} {set prop [Next $it NextUserProp]} {
                lappend r(users) [list [Text $prop GetName] [Text $prop GetStringValue]]
            }
        } message]
        delete_DboUserPropsIter $it
        if {$code} {error $message}
    }
    set r(display) {}
    set r(displayValues) {}
    set it [Read $o NewDisplayPropsIter]
    if {![Null $it]} {
        set code [catch {
            for {set prop [Next $it NextProp]} {![Null $prop]} {set prop [Next $it NextProp]} {
                set name [Text $prop GetName]
                # IREF may not be in NewUserPropsIter. Preserve its underlying
                # value, not a formatted label copied into an unrelated field.
                # An unreadable value aborts here, before any replacement.
                if {[string equal -nocase $name IREF]} {
                    lappend r(displayValues) [list $name [PropertyValue $o $name]]
                }
                set font [DboTclHelper_sMakeLOGFONT]
                Check [$prop GetFont $::DboLib_DEFAULT_FONT_PROPERTY $font] GetFont
                lappend r(display) [list $name [XY [Read $prop GetLocation]] \
                    [Read $prop GetRotation] [Read $prop GetColor] [Read $prop GetDisplayType] $font]
            }
        } message]
        delete_DboDisplayPropsIter $it
        if {$code} {error $message}
    }
    return [array get r]
}
proc ::OffPageDirection::MirrorFlag {value} {
    if {![string is boolean -strict $value]} {error "\u65E0\u6CD5\u8BC6\u522B\u955C\u50CF\u6807\u5FD7 $value\u3002"}
    return [expr {$value ? 1 : 0}]
}

proc ::OffPageDirection::SetVerified {o setter getter value {kind scalar}} {
    if {$kind eq "text"} {
        set before [Text $o $getter]
    } elseif {$kind eq "point"} {
        set before [XY [Read $o $getter]]
        set argument [Point $value]
    } else {
        set before [Read $o $getter]
        set argument $value
    }
    if {$getter eq "GetMirror"} {set before [MirrorFlag $before]}
    # Capture can return code 1 for a setter. Avoid no-op writes altogether;
    # never assume that code 1 by itself means success.
    if {$before eq $value} {return}
    if {$kind eq "text"} {
        set argument [DboTclHelper_sMakeCString $value]
    }
    set code [catch {$o $setter $argument} result]
    if {$kind eq "text"} {::QuickToolsDbo::FreeStrings [list $argument]}
    if {$code} {error $result}
    if {$kind eq "text"} {
        set after [Text $o $getter]
    } elseif {$kind eq "point"} {
        set after [XY [Read $o $getter]]
    } else {set after [Read $o $getter]}
    if {$getter eq "GetMirror"} {set after [MirrorFlag $after]}
    if {![$result Succeeded] && [$result Code] != 1} {Check $result $setter}
    if {$after ne $value} {error "$setter \u5199\u5165\u540E\u6821\u9A8C\u5931\u8D25\uFF0C\u9884\u671F $value\uFF0C\u5B9E\u9645\u4E3A $after\uFF0C\u8FD4\u56DE\u7801\u4E3A [$result Code]\u3002"}
    if {![$result Succeeded]} {
        set statusCode [$result Code]
        Log "$setter code=$statusCode, verified actual value=$after" "$setter \u8FD4\u56DE\u7801\u4E3A $statusCode\uFF0C\u5DF2\u6838\u5BF9\u5B9E\u9645\u503C $after\u3002"
    }
}
proc ::OffPageDirection::Orient {o basis snapshot} {
    array set r $snapshot
    SetVerified $o SetRotation GetRotation $r(rotation)
    SetVerified $o SetMirror GetMirror $r(mirror)
    if {[Basis $o] eq $basis} {return}
    # Toggle the local reflection first. If Capture mirrors the other local
    # axis, one half-turn completes the desired reflection. No 8-state trial
    # loop on live objects. The final basis MUST match the requested basis.
    SetVerified $o SetMirror GetMirror [expr {!$r(mirror)}]
    set actual [Basis $o]
    if {$actual eq $basis} {return}
    set opposite [list [Delta {0 0} [lindex $basis 0]] [Delta {0 0} [lindex $basis 1]]]
    if {$actual ne $opposite} {error "\u4E0D\u652F\u6301\u5F53\u524D\u7684\u955C\u50CF\u53D8\u6362\uFF0C\u5DF2\u505C\u6B62\u5207\u6362\u3002"}
    set rotations [list $::DboValue_NOROTATION $::DboValue_NINETY $::DboValue_ONEEIGHTY $::DboValue_TWOSEVENTY]
    set index [lsearch -exact $rotations $r(rotation)]
    if {$index < 0} {error "\u65E0\u6CD5\u8BC6\u522B\u539F\u65CB\u8F6C\u89D2\u5EA6 $r(rotation)\u3002"}
    SetVerified $o SetRotation GetRotation [lindex $rotations [expr {($index+2)%4}]]
    if {[Basis $o] ne $basis} {error "\u5F53\u524D\u65B9\u5411\u4E0B\u65E0\u6CD5\u4FDD\u6301\u8FDE\u63A5\u7B26\u7684\u63A5\u7EBF\u4FA7\u4E0D\u53D8\u3002"}
}
proc ::OffPageDirection::RestoreProperties {o snapshot} {
    array set r $snapshot
    SetVerified $o SetName GetName $r(name) text
    SetVerified $o SetColor GetColor $r(color)
    foreach pair $r(users) {
        SetPropertyVerified $o [lindex $pair 0] [lindex $pair 1]
    }
    if {[info exists r(displayValues)]} {
        foreach pair $r(displayValues) {SetPropertyVerified $o [lindex $pair 0] [lindex $pair 1]}
    }
    set failures {}
    foreach item $r(display) {
        foreach {name xy rot color type font} $item break
        # Process every saved display property, including during recovery.
        # Do not let a failure on IREF prevent restoring the Name label.
        if {[catch {RestoreDisplay $o $item} why]} {lappend failures "$name\uFF1A$why"}
    }
    if {[llength $failures]} {error "\u663E\u793A\u5C5E\u6027\u6062\u590D\u5931\u8D25\u3002\n[join $failures "\n"]"}
}
proc ::OffPageDirection::RestoreDisplay {o item} {
        foreach {name xy rot color type font} $item break
        set s [DboState]
        set p [$o GetDisplayProp [DboTclHelper_sMakeCString $name] $s]
        set created 0
        if {[Null $p]} {
            # GetDisplayProp may leave a not-found status. Use a new DboState
            # for creation. No pointers owned by the deleted instance are used.
            set createStatus [DboState]
            set p [$o NewDisplayProp $createStatus [DboTclHelper_sMakeCString $name] [Point $xy] $rot $font $color]
            if {[Null $p]} {error "\u65E0\u6CD5\u91CD\u5EFA\u7F3A\u5931\u7684\u663E\u793A\u5C5E\u6027 $name\u3002"}
            Check $createStatus "NewDisplayProp $name"
            set lookupStatus [DboState]
            set retained [$o GetDisplayProp [DboTclHelper_sMakeCString $name] $lookupStatus]
            Check $lookupStatus "GetDisplayProp\uFF08\u91CD\u5EFA\u540E\u56DE\u8BFB $name\uFF09"
            if {[Null $retained]} {error "Capture \u672A\u4FDD\u7559\u91CD\u5EFA\u7684\u663E\u793A\u5C5E\u6027 $name\u3002"}
            set p $retained
            set created 1
            Log "Recreated display property: $name" "\u5DF2\u91CD\u5EFA\u663E\u793A\u5C5E\u6027 $name\u3002"
        } else {Check $s "GetDisplayProp $name"}
        SetVerified $p SetLocation GetLocation $xy point
        SetVerified $p SetRotation GetRotation $rot
        SetVerified $p SetColor GetColor $color
        SetVerified $p SetDisplayType GetDisplayType $type
        # NewDisplayProp already received the saved font.
        if {!$created} {Check [$p SetFont $font] SetDisplayFont}
}
proc ::OffPageDirection::Verify {o snapshot expected basis} {
    array set r $snapshot
    set s [DboState]
    if {[Text $o GetName] ne $r(name)} {error "\u66FF\u6362\u540E\u7F51\u7EDC\u540D\u79F0\u53D1\u751F\u53D8\u5316\u3002"}
    if {![string equal -nocase [Text $o GetSourceSymbolName] $expected]} {error "Capture \u672A\u4FDD\u7559\u76EE\u6807\u7B26\u53F7 $expected\u3002"}
    if {[XY [Read $o GetOffsetHotSpot]] ne $r(hotspot)} {error "\u8FDE\u63A5\u70B9\u4F4D\u7F6E\u53D1\u751F\u53D8\u5316\u3002"}
    if {[Basis $o] ne $basis} {error "\u7B26\u53F7\u65B9\u5411\u672A\u6309\u9884\u671F\u5207\u6362\u3002"}
    if {[Read $o GetColor] ne $r(color)} {error "\u8FDE\u63A5\u7B26\u989C\u8272\u53D1\u751F\u53D8\u5316\u3002"}
    if {[string equal -nocase $expected $r(source)] &&
        ([Read $o GetRotation] ne $r(rotation) || [MirrorFlag [Read $o GetMirror]] ne $r(mirror))} {
        error "\u539F\u8FDE\u63A5\u7B26\u7684\u65CB\u8F6C\u89D2\u5EA6\u6216\u955C\u50CF\u72B6\u6001\u53D1\u751F\u53D8\u5316\u3002"
    }
    if {[WireId $o] ne $r(wire)} {error "\u8FDE\u63A5\u7B26\u6240\u8FDE\u7684\u5BFC\u7EBF\u53D1\u751F\u53D8\u5316\u3002"}
    foreach pair $r(users) {
        if {[PropertyValue $o [lindex $pair 0]] ne [lindex $pair 1]} {error "\u672A\u80FD\u4FDD\u7559\u81EA\u5B9A\u4E49\u5C5E\u6027 [lindex $pair 0]\u3002"}
    }
    if {[info exists r(displayValues)]} {
        foreach pair $r(displayValues) {
            if {[PropertyValue $o [lindex $pair 0]] ne [lindex $pair 1]} {error "\u663E\u793A\u5C5E\u6027 [lindex $pair 0] \u7684\u539F\u59CB\u503C\u53D1\u751F\u53D8\u5316\u3002"}
        }
    }
    foreach item $r(display) {
        foreach {name xy rot color type font} $item break
        set p [$o GetDisplayProp [DboTclHelper_sMakeCString $name] $s]
        if {[Null $p]} {error "\u7F3A\u5C11\u663E\u793A\u5C5E\u6027 $name\u3002"}
        if {[XY [$p GetLocation $s]] ne $xy || [$p GetRotation $s] != $rot ||
            [$p GetColor $s] != $color || [$p GetDisplayType $s] != $type} {
            error "\u663E\u793A\u5C5E\u6027 $name \u53D1\u751F\u53D8\u5316\u3002"
        }
        VerifyDisplayFont $p $font $name
    }
}

proc ::OffPageDirection::VerifyDisplayFont {property savedFont name} {
    set actualFont ""
    set code [catch {
        set lib [$property GetContainingLib]
        if {[Null $lib]} {error "\u65E0\u6CD5\u8BFB\u53D6\u5B57\u4F53\u5E93\u3002"}
        set expected [$lib GetFontId $savedFont]
        set actualFont [DboTclHelper_sMakeLOGFONT]
        Check [$property GetFont $::DboLib_DEFAULT_FONT_PROPERTY $actualFont] "GetFont ($name)"
        set actual [$lib GetFontId $actualFont]
        if {![string is integer -strict $expected] || $expected < 0 ||
            ![string is integer -strict $actual] || $actual < 0} {error "\u65E0\u6CD5\u8BFB\u53D6\u5B57\u4F53 ID\u3002"}
    } message]
    if {$actualFont ne "" && [llength [info commands DboTclHelper_sDeleteLOGFONT]]} {
        catch {DboTclHelper_sDeleteLOGFONT $actualFont}
    }
    if {$code} {
        Log "Display font verification unavailable for $name: $message" "\u65E0\u6CD5\u6838\u5B9E $name \u7684\u663E\u793A\u5B57\u4F53\u3002$message"
    } elseif {$expected != $actual} {
        error "$name \u7684\u663E\u793A\u5B57\u4F53\u53D1\u751F\u53D8\u5316\uFF0C\u9884\u671F\u5B57\u4F53 ID \u4E3A $expected\uFF0C\u5B9E\u9645\u4E3A $actual\u3002"
    }
}
proc ::OffPageDirection::Replace {page object snapshot symbol name basis currentIdVar} {
    upvar 1 $currentIdVar currentId
    array set r $snapshot
    set s [DboState]
    Log "Replacing id=$currentId name=$r(name) $r(source) -> $name" "\u6B63\u5728\u5207\u6362 $r(name) \u7684\u65B9\u5411\uFF08$r(source) \u2192 $name\uFF09\u3002"
    # Native replacement owns the original object's lifetime. Never dereference
    # 'object' again after this call, even when Capture returns an error status.
    set fresh [$page ReplaceGraphicInst $object $symbol [DboTclHelper_sMakeCString $r(name)] $s]
    if {[Null $fresh]} {error "\u66FF\u6362\u7B26\u53F7\u5931\u8D25\uFF0CReplaceGraphicInst \u8FD4\u56DE NULL\u3002"}
    if {[$fresh GetObjectType] != 38} {error "\u66FF\u6362\u540E\u8FD4\u56DE\u7684\u5BF9\u8C61\u4E0D\u662F\u8DE8\u9875\u8FDE\u63A5\u7B26\u3002"}
    set ns [DboGraphicInstanceToDboNetSymbolInstance $fresh]
    set o [DboNetSymbolInstanceToDboOffPageConnector $ns]
    set idStatus [DboState]
    set currentId [$o GetId $idStatus]
    # Restore/check the net name BEFORE orientation, location or style. The
    # native packageName argument is the instance name, not the library name.
    SetVerified $o SetName GetName $r(name) text
    Check $s ReplaceGraphicInst
    Orient $o $basis $snapshot
    set hot [XY [$o GetOffsetHotSpot $idStatus]]
    set loc [XY [$o GetLocation $idStatus]]
    set shift [Delta $r(hotspot) $hot]
    set position [list [expr {[lindex $loc 0]+[lindex $shift 0]}] [expr {[lindex $loc 1]+[lindex $shift 1]}]]
    SetVerified $o SetLocation GetLocation $position point
    RestoreProperties $o $snapshot
    DboTclHelper_sEvalPage $page
    Verify $o $snapshot $name $basis
    Log "Verified id=$currentId name=$r(name) hotspot=$r(hotspot) symbol=$name" "\u5DF2\u6821\u9A8C $r(name) \u7684\u7B26\u53F7 $name \u548C\u8FDE\u63A5\u70B9 $r(hotspot)\uFF08ID $currentId\uFF09\u3002"
    return $o
}

# Recovery is intentionally separate from forward replacement: never call
# Orient while rolling back. Attempt independent saved fields even if one
# fails, particularly the net name. Do not stop recovery at a style error.
proc ::OffPageDirection::RestoreOriginal {page o saved idVar} {
    upvar 1 $idVar id
    array set r $saved
    set failures {}
    if {[catch {SetVerified $o SetName GetName $r(name) text} why]} {lappend failures "\u7F51\u7EDC\u540D\u79F0\uFF1A$why"}
    if {![string equal -nocase [Text $o GetSourceSymbolName] $r(source)]} {
        set s [DboState]
        set fresh [$page ReplaceGraphicInst $o $r(symbol) [DboTclHelper_sMakeCString $r(name)] $s]
        # Old o is invalid from this point. Never try it after a native failure.
        if {[Null $fresh]} {error "\u6062\u590D\u539F\u7B26\u53F7\u65F6 ReplaceGraphicInst \u8FD4\u56DE NULL\uFF0C\u65E0\u6CD5\u5B89\u5168\u5730\u7EE7\u7EED\u4F7F\u7528\u539F\u5BF9\u8C61\u3002"}
        if {[$fresh GetObjectType] != 38} {error "\u6062\u590D\u65F6\u8FD4\u56DE\u7684\u5BF9\u8C61\u4E0D\u662F\u8DE8\u9875\u8FDE\u63A5\u7B26\u3002"}
        set o [DboNetSymbolInstanceToDboOffPageConnector [DboGraphicInstanceToDboNetSymbolInstance $fresh]]
        set id [Read $o GetId]
        if {[catch {Check $s "ReplaceGraphicInst\uFF08\u6062\u590D\u539F\u7B26\u53F7\uFF09"} why]} {lappend failures $why}
    }
    foreach action [list \
        [list SetVerified $o SetName GetName $r(name) text] \
        [list SetVerified $o SetRotation GetRotation $r(rotation)] \
        [list SetVerified $o SetMirror GetMirror $r(mirror)] \
        [list SetVerified $o SetLocation GetLocation $r(location) point] \
        [list RestoreProperties $o $saved]] {
        if {[catch {eval $action} why]} {lappend failures $why}
    }
    if {[catch {DboTclHelper_sEvalPage $page} why]} {lappend failures $why}
    if {[catch {Verify $o $saved $r(source) $r(basis)} why]} {lappend failures $why}
    if {[llength $failures]} {error "\u6062\u590D\u65F6\u51FA\u73B0\u9519\u8BEF\u3002\n[join $failures "\n"]"}
    Log "RESTORED id=$id name=$r(name) symbol=$r(source) rotation=$r(rotation) mirror=$r(mirror) location=$r(location)" "\u5DF2\u6062\u590D $r(name) \u7684\u539F\u7B26\u53F7 $r(source)\uFF08ID $id\uFF09\u3002"
}

proc ::OffPageDirection::Execute {} {
    set page [GetActivePage]
    if {[Null $page]} {error "\u8BF7\u5148\u6253\u5F00\u539F\u7406\u56FE\u9875\u3002"}
    array set selected {}
    set s [DboState]
    foreach o [GetSelectedObjects] {
        if {[DboBaseObject_GetObjectType $o] == 38} {set selected([$o GetId $s]) 1}
    }
    if {![array size selected]} {error "\u8BF7\u9009\u4E2D\u8DE8\u9875\u7B26\u53F7\u672C\u4F53\uFF0C\u518D\u4F7F\u7528 [::QuickToolsHelp::Binding ::OrCADQuickTools::ToggleOffPage]\u3002\u4EC5\u9009\u4E2D\u7F51\u7EDC\u540D\u79F0\u65F6\u65E0\u6CD5\u5207\u6362\u65B9\u5411\u3002"}
    set design [$page GetContainingLib]
    set pages [Pages $design]
    set plan {}
    set skipped 0
    array set symbols {}
    foreach o [Connectors $page] {
        set id [$o GetId $s]
        if {![info exists selected($id)]} {continue}
        if {[string equal -nocase [Text $o GetSourceSymbolName] O-L-I]} {incr skipped; continue}
        if {[$o IsObjLocked]} {error "\u6240\u9009\u8DE8\u9875\u8FDE\u63A5\u7B26\u5DF2\u9501\u5B9A\uFF08ID $id\uFF09\u3002"}
        array set r [Snapshot $o]
        Log "SNAPSHOT id=$id name=[list $r(name)] source=$r(source) rotation=$r(rotation) mirror=$r(mirror) location=$r(location) hotspot=$r(hotspot)" "\u5DF2\u8BB0\u5F55 $r(name) \u7684\u539F\u59CB\u72B6\u6001\uFF08ID $id\uFF0C\u7B26\u53F7 $r(source)\uFF09\u3002"
        set target [Target $r(source)]
        set key [list $r(library) $target]
        if {![info exists symbols($key)]} {set symbols($key) [Resolve $design $pages $r(library) $target]}
        set symbol $symbols($key)
        lappend plan [list $id [array get r] $symbol $target]
    }
    if {[llength $plan] + $skipped != [array size selected]} {error "\u8BF7\u4EC5\u9009\u62E9\u5F53\u524D\u9875\u4E0A\u7684\u8DE8\u9875\u8FDE\u63A5\u7B26\u3002"}
    if {$skipped} {Log "Skipped $skipped O-L-I connector(s)" "\u5DF2\u8DF3\u8FC7 $skipped \u4E2A O-L-I \u8FDE\u63A5\u7B26\u3002"}
    if {![llength $plan]} {return}
    # The user explicitly requested direct execution, including the first use.
    # Backup/usage guidance is in Alt+F1; validation and recovery stay enabled.
    # All lookups and snapshots completed before the first write. Clear editor
    # selection before replacement to avoid dangling selected-object pointers.
    UnSelectAll
    set journal {}
    set changed 0
    set currentId ""
    set inFlight 0
    set code [catch {
        foreach item $plan {
            set inFlight 0
            foreach {currentId snapshot symbol target} $item break
            array set r $snapshot
            set o [$page GetOffPageConnectorFromID $currentId]
            if {[Null $o]} {error "\u66FF\u6362\u524D\u5DF2\u627E\u4E0D\u5230\u6240\u9009\u8FDE\u63A5\u7B26\uFF08ID $currentId\uFF09\u3002"}
            lappend journal [list $currentId $snapshot]
            set inFlight 1
            Replace $page $o $snapshot $symbol $target [Reflected $r(basis)] currentId
            set journal [lreplace $journal end end [list $currentId $snapshot]]
            set inFlight 0
            incr changed
        }
        # Each replacement has been evaluated and verified. Register the
        # entire page once, while the journal can still undo a staging error.
        ::OqtSave::Stage [list $page]
    } message]
    if {$code} {
        set details $::errorInfo
        # The failing native call may already have returned a new object ID.
        if {$inFlight} {set journal [lreplace $journal end end [list $currentId $snapshot]]}
        set failures {}
        for {set i [expr {[llength $journal]-1}]} {$i >= 0} {incr i -1} {
            foreach {id saved} [lindex $journal $i] break
            array set old $saved
            if {[catch {
                set o [$page GetOffPageConnectorFromID $id]
                if {[Null $o]} {error "\u627E\u4E0D\u5230\u66FF\u6362\u540E\u7684\u8FDE\u63A5\u7B26\uFF08ID $id\uFF09\u3002"}
                if {[catch {Verify $o $saved $old(source) $old(basis)}]} {
                    RestoreOriginal $page $o $saved id
                }
            } why]} {lappend failures "$old(name)\uFF1A$why"}
        }
        catch {DboTclHelper_sEvalPage $page}
        catch {Menu "View::Zoom::Redraw"}
        catch {Log "FAILED: $details" "\u5207\u6362\u5931\u8D25\u3002$message"}
        if {[llength $failures]} {
            Log "RESTORE FAILURES: $failures" "\u539F\u7B26\u53F7\u672A\u80FD\u5168\u90E8\u6062\u590D\uFF0C\u8BF7\u52FF\u4FDD\u5B58\u3002"
            error "\u6062\u590D\u539F\u7B26\u53F7\u5931\u8D25\uFF01\u8BF7\u52FF\u4FDD\u5B58\u5F53\u524D\u8BBE\u8BA1\u3002\u8BF7\u5173\u95ED\u8BBE\u8BA1\u540E\u91CD\u65B0\u6253\u5F00\u5907\u4EFD\u3002\n\n$message\n[join $failures "\n"]"
        }
        error "$message\n\n\u5DF2\u6062\u590D\u5904\u7406\u8FC7\u7684\u8FDE\u63A5\u7B26\uFF0C\u672C\u6B21\u5207\u6362\u672A\u5B8C\u6210\u3002"
    }
    catch {Menu "View::Zoom::Redraw"}
    Log "SUCCESS: changed=$changed; names, connection points and wire IDs verified" "\u5DF2\u5207\u6362 $changed \u4E2A\u8DE8\u9875\u7B26\u53F7\uFF0C\u5DF2\u6838\u5BF9\u7F51\u7EDC\u540D\u79F0\u3001\u8FDE\u63A5\u70B9\u548C\u5BFC\u7EBF ID\u3002"
}
proc ::OffPageDirection::Run {} {
    variable Busy
    variable LogFile
    if {$Busy} {return}
    set Busy 1
    set code [catch {
        set LogFile [::OrCADQuickTools::TempPath OrCADOffPageToggle.log]
        Log "--- [clock format [clock seconds]] version=0.2.6 ---" "\u5F00\u59CB\u68C0\u67E5\u6240\u9009\u7B26\u53F7\u3002"
        Execute
    } message]
    set Busy 0
    if {$code} {
        if {[llength [info commands ::QuickPick::Cancel]]} {::QuickPick::Cancel}
        catch {Log "ERROR: $message\n$::errorInfo" "$message"}
        ::QuickDialogs::Native tk_messageBox -type ok -icon error -title "\u5207\u6362\u8DE8\u9875\u7B26\u53F7\u65B9\u5411 - [::QuickToolsHelp::Binding ::OrCADQuickTools::ToggleOffPage]" \
            -message "\u8DE8\u9875\u7B26\u53F7\u65B9\u5411\u5207\u6362\u672A\u5B8C\u6210\u3002\n$message\n\n\u8BCA\u65AD\u65E5\u5FD7\n$LogFile"
    }
}
