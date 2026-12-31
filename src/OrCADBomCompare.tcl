# Read-only BOM comparison. No imported text is treated as Tcl, a command
# name, an Excel expression, or a Capture attribute name.
namespace eval ::QuickBom {
    variable w .oqtBom
    variable Helper [file join $::OrCADQuickTools::ScriptDirectory OrCADWheelZoom.exe]
    variable sourceRows; variable heading; variable columns
    variable selection; variable accepted
    variable token; variable source; variable path; variable sheet
    variable records; variable mapping; variable query; variable mode; variable shown
    variable ignoreCase 0; variable rcEquiv 0
    variable categories {ref value footprint mpn maker}
    variable labels
    array set labels {ref "\u4F4D\u53F7" value "Value" footprint "\u5C01\u88C5" mpn "\u5382\u5BB6\u578B\u53F7" maker "\u5382\u5BB6"}
    variable aliases
    array set aliases {
        ref {Reference References Ref RefDes {Ref Des} {Part Reference} Designator Designators
             {Reference Designator} {Reference Designators} {Ref. Des.} "\u4F4D\u53F7" "\u5143\u4EF6\u4F4D\u53F7" "\u5668\u4EF6\u4F4D\u53F7" "\u4F4D\u7F6E" "\u5143\u4EF6\u4F4D\u7F6E" "\u53C2\u8003\u7F16\u53F7" "\u6807\u53F7"}
        value {Value {Part Value} {Component Value} "\u503C" "\u53C2\u6570" "\u5143\u4EF6\u503C" "\u5668\u4EF6\u503C" "\u6807\u79F0\u503C" "\u89C4\u683C\u503C"}
        footprint {{PCB Footprint} Footprint Package {PCB Package} "\u5C01\u88C5" "\u5C01\u88C5\u89C4\u683C" "\u5C01\u88C5\u540D\u79F0" "PCB\u5C01\u88C5"}
        mpn {{Manufacturer P/N} {Manufacturer Part Number} MPN {Mfr Part Number} {Mfr P/N} {Mfr Part #}
             "\u5382\u5BB6\u578B\u53F7" "\u5382\u5546\u578B\u53F7" "\u5236\u9020\u5546\u578B\u53F7" "\u5236\u9020\u5546\u6599\u53F7" "\u539F\u5382\u578B\u53F7" "\u539F\u5382\u6599\u53F7" "\u578B\u53F7"}
        maker {Manufacturer MFR {Manufacturer Name} "\u5382\u5BB6" "\u5236\u9020\u5546" "\u5382\u5546" "\u54C1\u724C"}
    }
}
proc ::QuickBom::Unhex {str} {
    if {[string length $str]%2 || [regexp {[^0-9a-f]} $str]} {error "BOM \u6570\u636E\u7F16\u7801\u9519\u8BEF\u3002"}
    return [encoding convertfrom utf-8 [binary format H* $str]]
}
proc ::QuickBom::ReadFile {file sheetIndex} {
    variable Helper
    if {![file isfile $file]} {error "\u627E\u4E0D\u5230\u6240\u9009 BOM \u6587\u4EF6\u3002"}
    if {![file isfile $Helper] || [catch {set payload [exec $Helper --bom-read [file nativename [file normalize $file]] $sheetIndex]}]} {
        error "\u8BFB\u53D6\u672A\u5B8C\u6210\uFF0C\u8BF7\u68C0\u67E5\u540C\u76EE\u5F55\u4E2D\u7684\u914D\u5957\u7A0B\u5E8F\u662F\u5426\u4E3A\u5F53\u524D\u7248\u672C\u3002"
    }
    set lines [split [string map [list "\r" ""] $payload] "\n"]
    if {[lindex $lines 0] ne "OQTBOM1" || [lindex $lines end] ne "END"} {error "BOM \u6570\u636E\u63A5\u6536\u4E0D\u5B8C\u6574\uFF0C\u8BF7\u68C0\u67E5\u914D\u5957\u7A0B\u5E8F\u3002"}
    set start [split [lindex $lines 1] "\t"]
    switch -- [lindex $start 0] {
        E {
            switch -- [lindex $start 1] {
                LIMIT {error "BOM \u592A\u5927\u3002\u8BF7\u590D\u5236\u9700\u8981\u7684\u5217\u5206\u6279\u68C0\u67E5\uFF0C\u6216\u53E6\u5B58\u4E3A\u8F83\u5C0F\u7684\u5DE5\u4F5C\u8868\u3002"}
                FILE {error "\u6587\u4EF6\u65E0\u6CD5\u8BFB\u53D6\u3002\u8BF7\u68C0\u67E5\u662F\u5426\u88AB\u9501\u5B9A\u6216\u7F3A\u5C11\u6743\u9650\u3002"}
                EXT {error "\u652F\u6301 XLSX\u3001CSV\u3001TSV\u3002\u65E7\u7248 XLS \u53EF\u590D\u5236\u8868\u683C\u540E\u7C98\u8D34\u3002"}
                default {error "\u8868\u683C\u7ED3\u6784\u6216\u7F16\u7801\u65E0\u6CD5\u8BC6\u522B\u3002\u8BF7\u53E6\u5B58\u4E3A XLSX \u6216\u590D\u5236\u8868\u683C\u7C98\u8D34\u3002"}
            }
        }
        T {return [list {} [Delimited [Unhex [lindex $start 1]]]]}
        S {}
        default {error "\u65E0\u6CD5\u8BC6\u522B\u7684 BOM \u8BFB\u53D6\u7ED3\u679C\u3002"}
    }
    set tabs {}
    foreach cell [lrange $start 1 end] {lappend tabs [Unhex $cell]}
    set rows {}; set last 0
    foreach line [lrange $lines 2 end-1] {
        set parts [split $line "\t"]
        set n [lindex $parts 1]
        if {[lindex $parts 0] ne "R" || ![string is integer -strict $n] || $n<=$last} {error "\u8868\u683C\u884C\u53F7\u65E0\u6548\u3002"}
        set last $n; set data {}; set issues {}
        foreach item [lrange $parts 2 end] {
            switch -- $item {
                !formula {set why "\u516C\u5F0F"}
                !error {set why "\u9519\u8BEF\u503C"}
                !format {set why "\u7279\u6B8A\u683C\u5F0F"}
                default {lappend data [Unhex $item]; continue}
            }
            lappend issues [llength $data] $why
            lappend data ""
        }
        lappend rows [list $n $data $issues]
    }
    return [list $tabs $rows]
}
proc ::QuickBom::Separator {text} {
    # Reference lists may contain many more commas than the column delimiter.
    # Prefer a separator that actually splits a recognizable header row.
    set sample [string range $text 0 8191]
    set winner ","; set best 0
    foreach line [lrange [split $sample "\n"] 0 99] {
        foreach ch [list "\t" "," ";"] {
            if {[string first $ch $line]<0} {continue}
            set fields {}
            foreach v [split $line $ch] {lappend fields [string trim $v " \""]}
            set score 0
            foreach {id ix} [Guess $fields] {
                if {$ix<0} {continue}
                incr score
                if {$id eq "ref"} {incr score 8}
            }
            if {$score>$best} {set winner $ch; set best $score}
            if {$score>=10} {return $ch}
        }
    }
    if {$best} {return $winner}
    if {[string first "\t" $sample]>=0} {return "\t"}
    if {[regexp -all {;} $sample]>[regexp -all {,} $sample]} {return ";"}
    return ","
}
proc ::QuickBom::Delimited {text} {
    if {[string length $text]>4194304} {error "\u7C98\u8D34\u5185\u5BB9\u8FC7\u957F\uFF0C\u8BF7\u5206\u6279\u6BD4\u8F83\u3002"}
    set text [string trimleft [string map [list "\r\n" "\n" "\r" "\n"] $text] "\uFEFF"]
    if {[string trim $text] eq ""} {error "\u6CA1\u6709\u53EF\u7528\u7684\u8868\u683C\u6570\u636E\uFF0C\u8BF7\u8FDE\u540C\u8868\u5934\u590D\u5236\u3002"}
    set sep [Separator $text]
    append text "\n"
    set pos 0; set line 1; set start 1; set n [string length $text]
    set pattern [format {[%s\n]} $sep]
    set row {}; set issues {}; set rows {}; set total 0
    while {$pos < $n} {
        if {[string index $text $pos] eq "\""} {
            incr pos
            set value ""
            while {1} {
                set end [string first "\"" $text $pos]
                if {$end<0} {error "\u7B2C $start \u884C\u5F15\u53F7\u6CA1\u6709\u6210\u5BF9\u51FA\u73B0\u3002"}
                append value [string range $text $pos [expr {$end-1}]]
                set pos [expr {$end+1}]
                if {[string index $text $pos] ne "\""} {break}
                append value "\""; incr pos
            }
            incr line [regexp -all {\n} $value]
            if {$sep ne [string index $text $pos] && [string index $text $pos] ne "\n"} {
                error "\u7B2C $start \u884C\u5F15\u7528\u7B26\u53F7\u540E\u5B58\u5728\u989D\u5916\u5185\u5BB9\u3002"
            }
        } else {
            if {![regexp -indices -start $pos $pattern $text idx]} {error "\u7B2C $start \u884C\u65E0\u6CD5\u8BFB\u53D6\u3002"}
            set end [lindex $idx 0]
            set value [string range $text $pos [expr {$end-1}]]
            set pos $end
        }
        set value [string trim $value]
        if {[string length $value]>32767 || [llength $row]>=256 || [incr total]>220000} {error "\u8868\u683C\u8FC7\u5927\u6216\u5305\u542B\u5F02\u5E38\u957F\u7684\u6587\u672C\uFF0C\u8BF7\u5206\u6279\u5BF9\u6BD4\u3002"}
        if {[string index $value 0] eq "="} {lappend issues [llength $row] "\u516C\u5F0F\u6587\u672C"; set value ""}
        lappend row $value
        if {[string index $text $pos] eq "\n"} {
            if {[llength $issues] || [string trim [join $row ""]] ne ""} {
                if {[llength $rows]>=30000} {error "\u8BB0\u5F55\u8D85\u51FA 30000 \u884C\uFF0C\u8BF7\u5206\u6279\u68C0\u67E5\u3002"}
                lappend rows [list $start $row $issues]
            }
            incr line; set start $line; set row {}; set issues {}
        }
        incr pos
    }
    return $rows
}
proc ::QuickBom::HeaderKey {str} {
    regsub -all {[-_ \t./:#\uFF1A\u3000]+} [string tolower [string trim $str]] {} str
    return $str
}
proc ::QuickBom::Guess {cells} {
    variable categories; variable aliases
    foreach field $categories {
        foreach name $aliases($field) {set lookup([HeaderKey $name]) $field}
    }
    set i -1
    foreach cell $cells {
        incr i
        set key [HeaderKey $cell]
        if {$key eq "" || ![info exists lookup($key)]} {continue}
        set field $lookup($key)
        if {[info exists guess($field)]} {set guess($field) -1} else {set guess($field) $i}
    }
    set result {}
    foreach field $categories {
        if {![info exists guess($field)]} {set guess($field) -1}
        lappend result $field $guess($field)
    }
    return $result
}
proc ::QuickBom::FindHeading {rows} {
    set best -1; set top 0; set i -1
    foreach row [lrange $rows 0 99] {
        incr i
        set score 0
        foreach {key idx} [Guess [lindex $row 1]] {
            if {$idx<0} {continue}
            incr score
            if {$key eq "ref"} {incr score 8}
        }
        if {$score>$best} {set best $score; set top $i}
    }
    return $top
}
proc ::QuickBom::Validate {pairs maxcol} {
    variable categories
    array set map $pairs
    if {![info exists map(ref)] || $map(ref)<0} {error "\u8BF7\u6307\u5B9A BOM \u4F4D\u53F7\u5217\u3002"}
    set result {}
    foreach field $categories {
        if {![info exists map($field)] || $map($field)==-1} {continue}
        set index $map($field)
        if {![string is integer -strict $index] || $index<0 || $index>=$maxcol} {error "\u6240\u9009\u7684 BOM \u5217\u65E0\u6548\u3002"}
        if {[info exists used($index)]} {error "\u540C\u4E00\u5217\u4E0D\u80FD\u6620\u5C04\u5230\u591A\u4E2A\u5C5E\u6027\u3002"}
        set used($index) 1
        lappend result $field $index
    }
    if {[llength $result]<4} {error "\u8BF7\u81F3\u5C11\u9009\u62E9\u4E00\u4E2A\u8981\u6838\u5BF9\u7684\u53C2\u6570\u5217\u3002"}
    return $result
}
proc ::QuickBom::ReadFields {} {
    foreach {val footprint} [::QuickParts::SummaryFields] break
    set fields(value) $val; set fields(footprint) $footprint
    set fields(mpn) [list MPN {{Manufacturer P/N} MPN {Manufacturer Part Number} {Mfr Part Number} "\u5382\u5BB6\u578B\u53F7"} ""]
    set fields(maker) [list Manufacturer {Manufacturer MFR} ""]
    foreach field [::QuickParts::Fields] {
        foreach alias [lindex $field 1] {
            if {[string equal -nocase $alias MPN] || [string equal -nocase $alias "Manufacturer P/N"]} {set fields(mpn) $field}
            if {[string equal -nocase $alias Manufacturer]} {set fields(maker) $field}
        }
    }
    return [array get fields]
}
proc ::QuickBom::Issue {row idx} {
    foreach {col why} [lindex $row 2] {if {$col==$idx} {return $why}}
    return ""
}
proc ::QuickBom::Cell {row idx} {return [string trim [lindex $row 1 $idx]]}
proc ::QuickBom::Row {state ref target field designValue bomValue numbers note {criteria {}}} {
    set location ""
    if {[llength $target]} {set location [join [lindex $target 0] " / "]}
    return [list [list $state $ref $location $field $designValue $bomValue $numbers $note] $target $criteria]
}
proc ::QuickBom::Numbers {rows} {
    set numbers {}
    foreach r [lrange $rows 0 11] {lappend numbers [lindex $r 0]}
    if {[llength $rows]>12} {lappend numbers "... ([llength $rows])"}
    return [join $numbers ", "]
}
proc ::QuickBom::ParseRC {raw} {
    set s [string trim $raw]
    if {$s eq "" || [string match "* *" $s] || [string match "*\t*" $s]} {return {}}
    set s [string map [list "\u03A9" "Ohm" "\u2126" "Ohm" "\u00B5" "u" "\u03BC" "u" "\u039C" "M"] $s]
    set kind ""; set scale 1.0; set num ""
    if {[regexp {^([0-9]+)(m|r|R|k|K|M)([0-9]+)$} $s _ a u b]} {
        set num "$a.$b"
        set kind res
        switch -exact -- $u {
            m {set scale 0.001}
            r - R {set scale 1.0}
            k - K {set scale 1000.0}
            M {set scale 1000000.0}
        }
    } elseif {[regexp {^([0-9]+)(p|n|u|U)([0-9]+)$} $s _ a u b]} {
        set num "$a.$b"
        set kind cap
        switch -exact -- $u {
            p {set scale 1.0}
            n {set scale 1000.0}
            u - U {set scale 1000000.0}
        }
    } elseif {[regexp {^([0-9]+(?:\.[0-9]+)?)(m(?:Ohm|ohm|OHM|R|r)|(?:Ohm|ohm|OHM|R|r)|[kK](?:Ohm|ohm|OHM|R|r)?|(?:M|MEG|Meg|meg)(?:Ohm|ohm|OHM|R|r)?)$} $s _ num u]} {
        set kind res
        if {[string match "m*" $u]} {
            set scale 0.001
        } elseif {[string match -nocase "k*" $u]} {
            set scale 1000.0
        } elseif {[string match "M*" $u] || [string match -nocase "meg*" $u]} {
            set scale 1000000.0
        } else {
            set scale 1.0
        }
    } elseif {[regexp {^([0-9]+(?:\.[0-9]+)?)(pF|pf|PF|p|nF|nf|NF|n|uF|uf|UF|u|U|mF)$} $s _ num u]} {
        set kind cap
        if {[string match -nocase "p*" $u]} {
            set scale 1.0
        } elseif {[string match -nocase "n*" $u]} {
            set scale 1000.0
        } elseif {[string match -nocase "u*" $u]} {
            set scale 1000000.0
        } elseif {$u eq "mF"} {
            set scale 1000000000.0
        }
    } else {
        return {}
    }
    if {[scan $num %f val] != 1 || $val < 0} {return {}}
    set scaled [expr {$val * $scale}]
    return [list $kind [format "%.6g" $scaled]]
}
proc ::QuickBom::EqualValues {field actual wanted} {
    variable ignoreCase; variable rcEquiv
    if {$actual eq $wanted} {return exact}
    if {$rcEquiv && $field eq "value"} {
        set pa [ParseRC $actual]
        if {[llength $pa] && $pa eq [ParseRC $wanted]} {return rc}
    }
    if {$ignoreCase && [string equal -nocase $actual $wanted]} {return nocase}
    return ""
}
proc ::QuickBom::Reapply {} {
    variable mapping
    if {[llength $mapping]} {Do refresh}
}
proc ::QuickBom::Compare {owner table head pairs} {
    variable labels; variable w
    if {![string is integer -strict $head] || $head<0 || $head>=[llength $table]-1} {error "\u8BF7\u8F93\u5165\u5305\u542B\u8868\u5934\u548C\u6570\u636E\u884C\u7684 BOM\u3002"}
    set pairs [Validate $pairs [llength [lindex $table $head 1]]]
    array set col $pairs
    set results {}; set valid 0
    foreach r [lrange $table [expr {$head+1}] end] {
        set number [lindex $r 0]; set ref [Cell $r $col(ref)]; set why [Issue $r $col(ref)]
        if {$why ne "" || $ref eq ""} {
            set meaningful 0
            foreach {id ix} $pairs {if {[Issue $r $ix] ne "" || [Cell $r $ix] ne ""} {set meaningful 1; break}}
            if {$meaningful} {
                if {$why eq ""} {set why "\u7A7A\u767D"}
                lappend results [Row "\u5F85\u6838\u5B9E" "" {} "\u4F4D\u53F7" "" "" $number "BOM \u4F4D\u53F7\u4E3A$why"]
            }
            continue
        }
        if {[string length $ref]>32767} {error "BOM \u7B2C $number \u884C\u4F4D\u53F7\u8FC7\u957F\u3002"}
        regsub -all {[\s,;\uFF0C\uFF1B\u3001\u00A0\u3000]+} $ref " " ref
        foreach token [split $ref " "] {
            set key [string toupper [string trim $token "\""]]
            if {$key eq ""} {continue}
            if {[incr valid]>50000} {error "BOM \u8D85\u8FC7 50000 \u4E2A\u4F4D\u53F7\uFF0C\u8BF7\u5206\u6279\u6838\u5BF9\u3002"}
            if {[string length $key]>160 || [string first "?" $key]>=0 || [regexp {[0-9][~\uFF5E\-][A-Za-z_]*[0-9]} $key]} {
                lappend results [Row "\u5F85\u6838\u5B9E" $key {} "\u4F4D\u53F7" "" "" $number "\u8303\u56F4\u6216\u672A\u7F16\u53F7\u9879\uFF0C\u8BF7\u5C55\u5F00\u4E3A\u5355\u72EC\u7684\u4F4D\u53F7"]
                continue
            }
            lappend bom($key) $r
            set all($key) 1
        }
    }
    if {![array size bom]} {error "\u8868\u5934\u4E0B\u6CA1\u6709\u53EF\u6838\u5BF9\u7684\u4F4D\u53F7\u3002\u8BF7\u68C0\u67E5\u6240\u9009\u5DE5\u4F5C\u8868\u3001\u8868\u5934\u548C\u4F4D\u53F7\u5217\u3002"}
    set page [lindex [::QuickParts::Current $owner] 1]
    array set fields [ReadFields]
    set designCount 0
    set allPages [::QuickParts::Pages $page all]
    set totalPages [llength $allPages]
    set pageIdx 0
    foreach pair $allPages {
        incr pageIdx
        if {[winfo exists $w.status]} {
            ::QuickTable::Status $w "\u6B63\u5728\u626B\u63CF\u539F\u7406\u56FE\u7B2C $pageIdx / $totalPages \u9875\u2026"
            update idletasks
        }
        foreach {pageKey p} $pair break
        foreach part [::QuickParts::Parts $p] {
            if {[incr designCount]>50000} {error "\u8BBE\u8BA1\u8FC7\u5927\uFF0C\u8BF7\u7F29\u5C0F\u6838\u5BF9\u8303\u56F4\u3002"}
            set ref [string trim [::PageReferenceFix::GetReference $part]]
            set key [string toupper $ref]
            set target [list $pageKey [::QuickToolsDbo::Read $part GetId] $ref]
            if {$key eq "" || [string first "?" $key]>=0} {
                lappend results [Row "\u5F85\u6838\u5B9E" $ref $target "\u4F4D\u53F7" "" "" "" "\u539F\u7406\u56FE\u4F4D\u53F7\u4E3A\u7A7A\u6216\u672A\u7F16\u53F7"]
                continue
            }
            set criteria {}; set values {}
            if {[info exists bom($key)]} {
                foreach {id ix} $pairs {
                    if {$id eq "ref"} {continue}
                    set value [::QuickParts::Field $part $fields($id)]
                    lappend criteria [list $fields($id) $value allowEmpty]
                    lappend values $id [string trim $value]
                }
            }
            lappend design($key) [list $target $values $criteria]
            set all($key) 1
        }
    }
    if {[lindex [::QuickParts::Current $owner] 1] ne $page} {error "\u6D3B\u52A8\u9875\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u5BF9\u6BD4\u3002"}
    foreach key [lsort -dictionary [array names all]] {
        if {[llength $results]>80000} {error "\u5BF9\u6BD4\u8BB0\u5F55\u8FC7\u591A\uFF0C\u8BF7\u51CF\u5C11\u53C2\u6570\u5217\u540E\u91CD\u8BD5\u3002"}
        set br {}; set dr {}
        if {[info exists bom($key)]} {set br $bom($key)}
        if {[info exists design($key)]} {set dr $design($key)}
        set numbers [Numbers $br]
        if {[llength $br]>1} {
            if {![llength $dr]} {set dr [list [list {} {} {}]]}
            foreach item $dr {
                lappend results [Row "\u91CD\u590D" $key [lindex $item 0] "\u4F4D\u53F7" "" "" $numbers \
                    "BOM \u6709 [llength $br] \u5904\u76F8\u540C\u4F4D\u53F7\uFF0C\u8BF7\u6838\u5B9E\u884C\u53F7\u540E\u91CD\u65B0\u5BF9\u6BD4" [lindex $item 2]]
            }
            continue
        }
        if {![llength $dr]} {
            set details {}
            foreach {id ix} $pairs {
                if {$id ne "ref"} {lappend details "$labels($id)=[Cell [lindex $br 0] $ix]"}
            }
            lappend results [Row "\u4EC5 BOM" $key {} "\u4F4D\u53F7" "" "" $numbers "\u672A\u627E\u5230\u540C\u540D\u5668\u4EF6    [join $details {  }]"]
            continue
        }
        if {[llength $dr]>1} {
            foreach item $dr {
                lappend results [Row "\u5F85\u6838\u5B9E" $key [lindex $item 0] "\u4F4D\u53F7" "" "" $numbers \
                    "\u540C\u540D\u5668\u4EF6\u6709 [llength $dr] \u4E2A\u5355\u5143\uFF0C\u8BF7\u6838\u5B9E\u8DE8\u9875\u5355\u5143\u6216\u91CD\u53F7" [lindex $item 2]]
            }
            continue
        }
        foreach {target values criteria} [lindex $dr 0] break
        if {![llength $br]} {
            lappend results [Row "\u4EC5\u539F\u7406\u56FE" $key $target "\u4F4D\u53F7" "" "" "" "BOM \u65E0\u6B64\u9879\uFF0C\u8BF7\u6838\u5B9E\u672A\u88C5\u4EF6\u6216\u6392\u9664\u9879"]
            continue
        }
        set r [lindex $br 0]
        foreach {id actual} $values {
            set wanted [Cell $r $col($id)]
            set issue [Issue $r $col($id)]
            if {$issue ne ""} {
                set state "\u5F85\u6838\u5B9E"; set note "BOM \u4E3A$issue\uFF0C\u8BF7\u590D\u5236\u4E3A\u503C\u518D\u6838\u5BF9"
            } elseif {$actual eq "" && $wanted eq ""} {
                set state "\u5F85\u6838\u5B9E"; set note "\u4E24\u4FA7\u5747\u65E0\u53EF\u8BFB\u503C"
            } elseif {$actual eq "" || $wanted eq ""} {
                set state "\u7F3A\u9879"; set note [expr {$actual eq "" ? "\u539F\u7406\u56FE\u5C5E\u6027\u4E3A\u7A7A\u6216\u4E0D\u53EF\u8BFB\u53D6" : "BOM \u5355\u5143\u683C\u4E3A\u7A7A"}]
            } else {
                set eqMode [EqualValues $id $actual $wanted]
                if {$eqMode eq "exact"} {
                    set state "\u4E00\u81F4"; set note ""
                } elseif {$eqMode eq "rc"} {
                    set state "\u4E00\u81F4"; set note "\u963B\u5BB9\u503C\u7B49\u4EF7"
                } elseif {$eqMode eq "nocase"} {
                    set state "\u4E00\u81F4"; set note "\u5FFD\u7565\u5927\u5C0F\u5199\u4E00\u81F4"
                } else {
                    set state "\u5DEE\u5F02"; set note "\u6587\u672C\u4E0D\u540C"
                }
            }
            lappend results [Row $state $key $target $labels($id) $actual $wanted $numbers $note $criteria]
        }
    }
    return $results
}
# Header and column selection happens before any design scan.
proc ::QuickBom::SetColumn {field index} {
    variable selection; variable columns
    set selection($field) $index
    set caption "\u4E0D\u6BD4\u8F83"
    if {$field eq "ref"} {set caption "\u8BF7\u9009\u62E9"}
    if {$index>=0} {set caption "[expr {$index+1}]  [lindex $columns $index]"}
    .oqtBomMap.top.fields.b$field configure -text $caption
}
proc ::QuickBom::SetHeader {idx} {
    variable heading; variable sourceRows; variable columns; variable categories
    set heading $idx
    set h .oqtBomMap
    set row [lindex $sourceRows $idx]
    set columns [lindex $row 1]
    array set guess [Guess $columns]
    $h.top.chooser.header configure -text "\u7B2C [lindex $row 0] \u884C"
    foreach id $categories {
        set m $h.top.fields.b$id.m
        $m delete 0 end
        if {$id ne "ref"} {$m add command -label "\u4E0D\u6BD4\u8F83" -command [list ::QuickBom::SetColumn $id -1]}
        set i -1
        foreach col $columns {
            incr i
            set text [string range [::QuickTable::Clean $col] 0 44]
            set first [::QuickTable::Clean [lindex $sourceRows [expr {$idx+1}] 1 $i]]
            if {$first ne ""} {append text "    \u00B7    [string range $first 0 24]"}
            $m add command -label "[expr {$i+1}]  $text" -command [list ::QuickBom::SetColumn $id $i] \
                -columnbreak [expr {$i>0 && !($i%22)}]
        }
        SetColumn $id $guess($id)
    }
    set preview {}
    set i 0
    foreach col $columns {
        set line [list [expr {$i+1}] [::QuickTable::Clean $col]]
        for {set k 1} {$k<=3} {incr k} {
            set r [lindex $sourceRows [expr {$idx+$k}]]
            set issue [Issue $r $i]
            if {$issue ne ""} {lappend line "($issue)"} else {lappend line [::QuickTable::Clean [Cell $r $i]]}
        }
        lappend preview $line
        incr i
    }
    ::QuickTable::SetRows $h.table $preview
    ::QuickTable::Status $h "\u8BF7\u9009\u62E9\u4F4D\u53F7\u548C\u81F3\u5C11\u4E00\u9879\u53C2\u6570\u3002\u7A7A\u767D\u5C5E\u6027\u548C\u516C\u5F0F\u5C06\u5355\u72EC\u63D0\u793A\u3002"
}
proc ::QuickBom::ButtonMenu {p width} {
    menubutton $p -menu $p.m -font $::QuickTable::face -width $width -anchor w -indicatoron 1 \
        -relief flat -background #eaf1fa -foreground #10447c -padx 6 -pady 4 -cursor hand2
    menu $p.m -tearoff 0 -font $::QuickTable::face
    return $p
}
proc ::QuickBom::Mapped {} {
    variable accepted; variable selection; variable heading; variable columns
    if {[catch {set pairs [Validate [array get selection] [llength $columns]]} reason]} {
        ::QuickTable::Status .oqtBomMap $reason 1; return
    }
    set accepted [list $heading $pairs]
    destroy .oqtBomMap
}
proc ::QuickBom::Map {rows} {
    variable accepted; variable sourceRows; variable labels; variable categories; variable w
    if {[llength $rows]<2} {error "\u8868\u683C\u6CA1\u6709\u6570\u636E\u3002\u8BF7\u8FDE\u540C\u8868\u5934\u548C\u81F3\u5C11\u4E00\u884C\u5668\u4EF6\u4FE1\u606F\u4E00\u8D77\u5BFC\u5165\u3002"}
    set sourceRows $rows; set accepted {}
    set h .oqtBomMap
    ::QuickTable::Window $h "BOM \u5BF9\u6BD4 \u00B7 \u9009\u62E9\u8868\u5934\u548C\u53C2\u6570"
    wm transient $h $w
    set a $h.top.chooser; set f $h.top.fields
    frame $a -bg white; frame $f -bg white
    pack $a $f -side top -fill x -pady 3
    pack [::QuickTable::Label $a.label "\u8868\u5934" 1] -side left
    pack [ButtonMenu $a.header 11] -side left -padx 6
    pack [::QuickTable::Label $a.note "\u4E0B\u65B9\u6309\u5217\u663E\u793A\u524D\u4E09\u6761\u6837\u672C"] -side left -padx 5
    set i -1
    foreach row [lrange $rows 0 99] {
        incr i
        if {$i>=[llength $rows]-1} {break}
        set snippet [string range [::QuickTable::Clean [join [lindex $row 1] { }]] 0 35]
        $a.header.m add command -label "[lindex $row 0]    $snippet" -command [list ::QuickBom::SetHeader $i] -columnbreak [expr {$i>0 && !($i%22)}]
    }
    set i 0
    foreach id $categories {
        set x [expr {2*($i%2)}]; set y [expr {$i/2}]
        grid [::QuickTable::Label $f.l$id $labels($id)] -row $y -column $x -sticky w
        grid [ButtonMenu $f.b$id 16] -row $y -column [expr {$x+1}] -sticky ew -padx 7 -pady 2
        incr i
    }
    grid columnconfigure $f 1 -weight 1
    grid columnconfigure $f 3 -weight 1
    pack [::QuickTable::Button $h.bar.ok "\u5F00\u59CB\u5BF9\u6BD4" ::QuickBom::Mapped 1] -side right
    pack [::QuickTable::Button $h.bar.cancel "\u53D6\u6D88" [list destroy $h]] -side right -padx 6
    set cols [list [list "\u5217" 5] [list "\u8868\u5934" 16 1] [list "\u6837\u672C 1" 13 1] [list "\u6837\u672C 2" 13 1] [list "\u6837\u672C 3" 13 1]]
    pack [::QuickTable::Create $h.table $cols ""] -fill both -expand 1
    if {[catch {
        SetHeader [FindHeading $rows]
        ::QuickTable::Show $h 82 26 center 1
        grab set $h; focus $h.bar.ok; tkwait window $h
    } reason]} {catch {destroy $h}; set sourceRows {}; error $reason}
    set sourceRows {}
    return $accepted
}
proc ::QuickBom::ChooseSheet {tabs} {
    variable w; variable selectedSheet
    if {[llength $tabs]<=1} {return 0}
    set selectedSheet -1; set d .oqtBomSheet
    ::QuickTable::Window $d "BOM \u5BF9\u6BD4 \u00B7 \u9009\u62E9\u5DE5\u4F5C\u8868"
    wm transient $d $w
    pack [::QuickTable::Label $d.top.label "\u8BF7\u9009\u62E9 BOM \u6240\u5728\u5DE5\u4F5C\u8868" 1] -side left
    pack [::QuickTable::Button $d.bar.open "\u6253\u5F00" [list ::QuickTable::Activate $d.table] 1] -side right
    pack [::QuickTable::Button $d.bar.cancel "\u53D6\u6D88" [list destroy $d]] -side right -padx 4
    pack [::QuickTable::Create $d.table [list [list "\u5E8F\u53F7" 8] [list "\u5DE5\u4F5C\u8868" 20 1]] ::QuickBom::Sheet] -fill both -expand 1
    set rows {}; set n 0
    foreach tab $tabs {lappend rows [list [incr n] $tab]}
    ::QuickTable::SetRows $d.table $rows
    ::QuickTable::Status $d "\u53EA\u5217\u51FA\u53EF\u89C1\u5DE5\u4F5C\u8868\u3002"
    ::QuickTable::Show $d 46 19 center 1
    if {[catch {grab set $d; focus $d.table.body; tkwait window $d} why]} {catch {destroy $d}; error $why}
    return $selectedSheet
}
proc ::QuickBom::Sheet {i} {variable selectedSheet; set selectedSheet $i; destroy .oqtBomSheet}
proc ::QuickBom::Read {how} {
    variable w; variable sheet; variable token; variable records; variable mapping; variable source; variable path
    variable mode; variable query
    ::QuickParts::Current $token
    set file ""; set title "\u526A\u8D34\u677F"; set selection $mapping
    if {$how eq "paste"} {
        if {[catch {clipboard get -displayof $w} data]} {error "\u8BF7\u5148\u5728 Excel \u4E2D\u590D\u5236\u8868\u5934\u548C\u6570\u636E\u884C\u3002"}
        set rows [Delimited $data]
    } elseif {$how eq "file"} {
        set types [list [list "BOM \u8868\u683C" {.xlsx .csv .tsv .txt}] [list "Excel" {.xlsx}] [list "CSV / TSV" {.csv .tsv .txt}]]
        set file [tk_getOpenFile -parent $w -filetypes $types -title "\u9009\u62E9 BOM \u8868\u683C"]
        if {$file eq ""} {return}
        set title [file tail $file]
        set selected 0
        if {[string equal -nocase [file extension $file] .xlsx]} {
            $w configure -cursor watch
            ::QuickTable::Status $w "\u6B63\u5728\u8BFB\u53D6 BOM \u8868\u683C\uFF0C\u8BF7\u7A0D\u5019\u2026"
            update idletasks
            set names [lindex [ReadFile $file -1] 0]
            $w configure -cursor ""
            set selected [ChooseSheet $names]
            if {$selected<0} {return}
        }
        $w configure -cursor watch
        ::QuickTable::Status $w "\u6B63\u5728\u8BFB\u53D6 BOM \u8868\u683C\uFF0C\u8BF7\u7A0D\u5019\u2026"
        update idletasks
        foreach {book rows} [ReadFile $file $selected] break
        $w configure -cursor ""
        if {[llength $book]} {
            if {$book ne $names} {error "\u5DE5\u4F5C\u8868\u5217\u8868\u5DF2\u6539\u53D8\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9\u6587\u4EF6\u3002"}
            append title "  /  [lindex $book $selected]"
        }
    } else {
        if {![llength $mapping]} {error "\u8BF7\u5148\u5BFC\u5165\u6216\u7C98\u8D34 BOM\u3002"}
        set rows $sheet; set title $source; set file $path
    }
    if {$how ne "refresh"} {
        set selection [Map $rows]
        if {![llength $selection]} {return}
    }
    $w configure -cursor watch
    ::QuickTable::Status $w "\u6B63\u5728\u6838\u5BF9\u539F\u7406\u56FE\u5668\u4EF6\uFF0C\u8BF7\u7A0D\u5019\u2026"
    update idletasks
    set result [Compare $token $rows [lindex $selection 0] [lindex $selection 1]]
    $w configure -cursor ""
    set path $file; set source $title; set sheet $rows; set mapping $selection; set records $result
    if {$how ne "refresh"} {
        set mode "\u4EC5\u95EE\u9898"
        trace vdelete ::QuickBom::query w ::QuickBom::Filter
        set query ""
        trace variable ::QuickBom::query w ::QuickBom::Filter
    }
    $w.top.source configure -text "BOM \u5FEB\u7167    $title    \u00B7    \u8868\u5934\u7B2C [lindex $rows [lindex $selection 0] 0] \u884C"
    foreach button [list $w.top.actions.refresh $w.top.actions.map] {$button configure -state normal}
    Filter
}
proc ::QuickBom::Do {op} {
    variable w
    set failed [catch {Read $op} reason]
    if {[winfo exists $w]} {$w configure -cursor ""}
    if {$failed} {
        ::QuickTable::Status $w "\u5BF9\u6BD4\u672A\u5B8C\u6210\uFF0C\u539F\u5217\u8868\u4FDD\u6301\u4E0D\u53D8\u3002$reason" 1
    }
}
proc ::QuickBom::Details {index} {
    variable w; variable shown
    if {$index<0 || $index>=[llength $shown]} {return}
    foreach {state ref site field actual target rows why} [lindex $shown $index 0] break
    set message "$ref   $field"
    if {$field ne "\u4F4D\u53F7"} {
        append message "    \u56FE\u7EB8  [string range $actual 0 69]    BOM  [string range $target 0 69]"
    }
    if {$rows ne ""} {append message "    BOM \u884C $rows"}
    if {$why ne ""} {append message "    [string range $why 0 125]"}
    ::QuickTable::Status $w $message
}
proc ::QuickBom::Filter {args} {
    variable w; variable records; variable query; variable mode; variable shown
    if {![winfo exists $w.table]} {return}
    set shown {}; set rows {}; set issues 0
    set find [string toupper [string trim $query]]
    foreach item $records {
        set row [lindex $item 0]; set state [lindex $row 0]
        if {$state ne "\u4E00\u81F4"} {incr issues}
        if {$mode eq "\u4EC5\u95EE\u9898"} {
            if {$state eq "\u4E00\u81F4"} {continue}
        } elseif {$mode ne "\u5168\u90E8" && $state ne $mode} {continue}
        if {$find ne "" && [string first $find [string toupper [join $row " "]]]<0} {continue}
        lappend shown $item; lappend rows $row
    }
    set count [llength $records]
    $w.top.filters.count configure -text "\u663E\u793A [llength $rows] / $count    \u95EE\u9898 $issues"
    set state [expr {[llength $rows] ? "normal" : "disabled"}]
    foreach id {jump copy export} {$w.bar.$id configure -state $state}
    ::QuickTable::SetRows $w.table $rows
    if {![llength $rows]} {
        if {!$count} {
            ::QuickTable::Status $w "\u5BFC\u5165\u8868\u683C\u6216\u7C98\u8D34\u542B\u8868\u5934\u7684\u6570\u636E\u3002\u53EA\u8BFB\u6838\u5BF9\uFF0C\u53CC\u51FB\u7ED3\u679C\u53EF\u5B9A\u4F4D\u5668\u4EF6\u3002"
        } elseif {!$issues && $mode eq "\u4EC5\u95EE\u9898" && $query eq ""} {
            ::QuickTable::Status $w "\u672C\u6B21\u6838\u5BF9\u7684 $count \u9879\u5747\u4E00\u81F4\u3002\u5207\u6362\u81F3\u300C\u5168\u90E8\u300D\u67E5\u770B\u660E\u7EC6\u3002"
        } else {::QuickTable::Status $w "\u6CA1\u6709\u7B26\u5408\u6761\u4EF6\u7684\u8BB0\u5F55\u3002"}
    }
}
proc ::QuickBom::Jump {index} {
    variable w; variable shown; variable token
    set item [lindex $shown $index]
    if {![llength [lindex $item 1]]} {::QuickTable::Status $w "\u8FD9\u6761\u8BB0\u5F55\u6CA1\u6709\u53EF\u5B9A\u4F4D\u7684\u56FE\u7EB8\u5BF9\u8C61\u3002"; return}
    set failed [catch {::QuickParts::SelectRows $token [list [lindex $item 1]] [lindex $item 2]} msg]
    ::QuickTable::Status $w $msg $failed
    ::QuickTable::KeepVisible $w
}
proc ::QuickBom::Copy {} {
    variable w; variable shown
    set refs {}
    foreach item $shown {
        set key [lindex $item 0 1]
        if {$key eq "" || [info exists seen($key)]} {continue}
        set seen($key) 1; lappend refs $key
    }
    if {![llength $refs]} {::QuickTable::Status $w "\u6240\u9009\u8303\u56F4\u5185\u6CA1\u6709\u53EF\u590D\u5236\u7684\u4F4D\u53F7\u3002"; return}
    if {[catch {::ReferenceCopy::CopyText [join $refs ", "]} reason]} {::QuickTable::Status $w $reason 1; return}
    ::QuickTable::Status $w "\u5DF2\u590D\u5236\u5F53\u524D\u5217\u8868\u7684 [llength $refs] \u4E2A\u4E0D\u540C\u4F4D\u53F7\u3002"
}
proc ::QuickBom::Headings {} {return [list "\u7ED3\u679C" "\u4F4D\u53F7" "\u539F\u7406\u56FE / \u9875\u9762" "\u5C5E\u6027" "\u539F\u7406\u56FE\u503C" "BOM \u503C" "BOM \u884C" "\u8BF4\u660E"]}
proc ::QuickBom::Export {} {
    variable w; variable shown; variable path; variable source
    set rows {}
    foreach item $shown {lappend rows [lindex $item 0]}
    if {![llength $rows]} {return}
    if {[catch {
        set saved [::QuickReports::Save $w BOM-Check "BOM \u5BF9\u6BD4 \u00B7 $source" [Headings] $rows $path]
    } reason]} {::QuickTable::Status $w "\u5BFC\u51FA\u672A\u5B8C\u6210\u3002$reason" 1; return}
    if {$saved ne ""} {::QuickTable::Status $w "\u5DF2\u5BFC\u51FA\u5F53\u524D\u5217\u8868\uFF0C\u5171 [llength $rows] \u6761\u3002"}
}
proc ::QuickBom::Closed {widget} {
    variable w
    if {$widget ne $w} {return}
    catch {trace vdelete ::QuickBom::query w ::QuickBom::Filter}
    foreach key {records shown sheet source sourceRows path mapping token columns query} {set ::QuickBom::$key {}}
}
proc ::QuickBom::Build {} {
    variable w; variable records; variable shown; variable token; variable mapping; variable query; variable mode
    ::QuickPick::Interrupt
    foreach {owner page} [::QuickParts::Current] break
    ::QuickParts::Design $page
    if {[winfo exists $w] && $owner eq $token} {wm deiconify $w; raise $w; return}
    ::QuickTable::Window $w "BOM \u5BF9\u6BD4 \u00B7 \u53EA\u8BFB"
    set token $owner; set records {}; set shown {}; set mapping {}; set mode "\u4EC5\u95EE\u9898"; set query ""
    bind $w <Destroy> +[list ::QuickBom::Closed %W]
    set a $w.top.actions; set f $w.top.filters
    frame $a -bg white
    pack $a -fill x
    foreach {id title op} {file "\u5BFC\u5165\u8868\u683C" file paste "\u7C98\u8D34\u8868\u683C" paste map "\u5217\u8BBE\u7F6E" map refresh "\u91CD\u8BFB\u56FE\u7EB8" refresh} {
        pack [::QuickTable::Button $a.$id $title [list ::QuickBom::Do $op] [expr {$id eq "file"}]] -side left -padx 2
    }
    $a.map configure -state disabled; $a.refresh configure -state disabled
    foreach {id text var} [list rcequiv "\u963B\u5BB9\u503C\u7B49\u4EF7" ::QuickBom::rcEquiv nocase "\u5FFD\u7565\u5927\u5C0F\u5199" ::QuickBom::ignoreCase] {
        checkbutton $a.$id -text $text -variable $var -command ::QuickBom::Reapply \
            -font $::QuickTable::face -bg white -activebackground white -fg #193554 \
            -selectcolor white -cursor hand2 -bd 0
        pack $a.$id -side right -padx 5
    }
    ::QuickTable::Label $w.top.source "\u652F\u6301 XLSX\u3001CSV \u548C TSV\uFF0C\u4E5F\u53EF\u4ECE Excel \u590D\u5236\u540E\u7C98\u8D34\u3002"
    $w.top.source configure -width 1
    pack $w.top.source -fill x -pady 6
    frame $f -bg white
    pack $f -fill x
    pack [ButtonMenu $f.mode 8] -side left
    $f.mode configure -textvariable ::QuickBom::mode
    foreach option [list "\u4EC5\u95EE\u9898" "\u5168\u90E8" "\u5DEE\u5F02" "\u7F3A\u9879" "\u4EC5 BOM" "\u4EC5\u539F\u7406\u56FE" "\u91CD\u590D" "\u5F85\u6838\u5B9E" "\u4E00\u81F4"] {
        $f.mode.m add radiobutton -label $option -variable ::QuickBom::mode -value $option -command ::QuickBom::Filter
    }
    pack [::QuickTable::Label $f.label "\u641C\u7D22"] -side left -padx 6
    entry $f.text -width 10 -textvariable ::QuickBom::query -font $::QuickTable::face -relief solid -bd 1
    pack $f.text -side left -fill x -expand 1 -padx 4
    pack [::QuickTable::Button $f.clear "\u6E05\u7A7A" {set ::QuickBom::query ""}] -side left
    pack [::QuickTable::Label $f.count "" 1] -side right -padx 6
    $f.count configure -width 23
    set cols {}
    foreach name [Headings] width {11 12 18 11 16 16 10 20} stretch {0 0 1 0 1 1 0 1} {
        lappend cols [list $name $width $stretch]
    }
    pack [::QuickTable::Create $w.table $cols ::QuickBom::Jump ::QuickBom::Details] -fill both -expand 1
    ::QuickTable::Tints $w.table [list "\u5DEE\u5F02" #b03512 "\u4E00\u81F4" #067562 "\u7F3A\u9879" #925001 "\u5F85\u6838\u5B9E" #925001 "\u91CD\u590D" #b03512]
    pack [::QuickTable::Button $w.bar.jump "\u5B9A\u4F4D\u5668\u4EF6" [list ::QuickTable::Activate $w.table]] -side left
    pack [::QuickTable::Button $w.bar.copy "\u590D\u5236\u4F4D\u53F7" ::QuickBom::Copy] -side left -padx 5
    pack [::QuickTable::Button $w.bar.export "\u5BFC\u51FA\u5F53\u524D\u5217\u8868" ::QuickBom::Export 1] -side right
    bind $w <Control-f> [list focus $f.text]
    bind $f.text <Return> [list ::QuickTable::Activate $w.table]
    trace variable ::QuickBom::query w ::QuickBom::Filter
    Filter
    ::QuickTable::Show $w 122 32 center
}
proc ::QuickBom::Open {args} {
    if {[catch {Build} reason]} {
        ::OrCADQuickTools::Log "BOM \u5BF9\u6BD4\u672A\u80FD\u6253\u5F00\u3002$reason"
        catch {tk_messageBox -type ok -title "BOM \u5BF9\u6BD4" -icon warning -message $reason}
    }
}
