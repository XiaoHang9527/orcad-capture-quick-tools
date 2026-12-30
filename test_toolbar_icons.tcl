# Run only in standalone tclsh. All generated artifacts are isolated.
if {[llength [info commands RegisterAction]]} {error "Run outside Capture"}
source [file join [file dirname [info script]] src OrCADToolbarIcons.tcl]
proc assert {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}

proc ReadBmp {path} {
    set f [open $path r]; fconfigure $f -translation binary
    set data [read $f]; close $f
    return $data
}

proc CheckIcons {root} {
    set keys {help ncadd ncremove offpage pins allpins title page allpages numbers accumulate fix replace navigate locate similar settings inspect refmap bom}
    assert {$::QuickToolbarIcons::Keys eq $keys} "Action artwork changed"
    assert {[catch {::QuickToolbarIcons::Path $root ../other 16}]} "Bad name accepted"
    assert {[catch {::QuickToolbarIcons::Path $root help 32}]} "Bad size accepted"
    set dir [::QuickToolbarIcons::Ensure $root]
    assert {$dir eq $root} "Cache location changed"
    set bitmaps {}
    foreach key $keys {
        foreach size {16 24} {
            set path [::QuickToolbarIcons::Path $root $key $size]
            set data [ReadBmp $path]
            set fields [binary scan $data a2iiiiiissii magic total reserved offset dib w h planes depth encoding bytes]
            assert {$fields == 11 && $magic eq "BM" && $offset == 54 && $dib == 40 &&
                    $w == $size && $h == $size && $planes == 1 && $depth == 24 && $encoding == 0 &&
                    $bytes == $size*$size*3 && $total == 54+$bytes && [string length $data] == $total} "Bad BMP header in $path"
            binary scan [string range $data 54 end] H* pixels
            assert {[string range $pixels 0 5] eq "d4d4d4" && [string range $pixels end-5 end] eq "d4d4d4" &&
                    [string length [string map {d4d4d4 {}} $pixels]] > 150} "Bad background or blank icon in $path"
            assert {[lsearch -exact $bitmaps $data] < 0} "Duplicate bitmap in $path"
            lappend bitmaps $data
        }
    }
    puts "PASS: native toolbar has 20 distinct icons in each size, 24-bit BI_RGB, correct mask"
    set valid [::QuickToolbarIcons::Path $root settings 16]
    file mtime $valid 1250000000
    set prior [file mtime $valid]
    set wrong [::QuickToolbarIcons::Path $root page 24]
    file copy -force -- [::QuickToolbarIcons::Path $root title 24] $wrong
    set missing [::QuickToolbarIcons::Path $root accumulate 16]
    file delete -- $missing
    set short [::QuickToolbarIcons::Path $root fix 16]
    close [open $short w]
    ::QuickToolbarIcons::Ensure $root
    assert {[file mtime $valid] == $prior} "Unnecessary rewrite of valid icon"
    assert {[ReadBmp $wrong] eq [::QuickToolbarIcons::Bitmap page 24]} "Wrong icon not restored"
    assert {[ReadBmp $missing] eq [::QuickToolbarIcons::Bitmap accumulate 16]} "Missing icon not restored"
    assert {[ReadBmp $short] eq [::QuickToolbarIcons::Bitmap fix 16]} "Truncated icon not restored"
    assert {[llength [glob -directory $root *]] == 2*[llength $keys]} "Unexpected cache artifacts"
    puts "PASS: valid artwork reused, missing, truncated and size-matched corrupt files regenerated"
}

proc CheckToolbarPhotos {} {
    # Use ORCAD_TEST_TOOLBAR_TK=1 to also exercise real Tk rendering when a
    # display is available. The normal command-line test stays headless.
    set real [expr {[info exists ::env(ORCAD_TEST_TOOLBAR_TK)] && $::env(ORCAD_TEST_TOOLBAR_TK) eq "1"}]
    if {$real} {package require Tk; wm withdraw .}
    array set rgb $::QuickToolbarIcons::PhotoPalette
    array set bgr $::QuickToolbarIcons::Palette
    set photos 0
    foreach id $::QuickToolbarIcons::Keys {
        foreach n {16 24} {
            set rows $::QuickToolbarIcons::Pixels($id,$n)
            assert {[llength $rows] == $n} "Icon height mismatch"
            if {$real} {
                set image [::QuickToolbarIcons::Photo ::quickIconTest $id $n]
                assert {$image eq "::quickIconTest" && [image width $image] == $n && [image height $image] == $n} "Wrong Tk photo dimensions"
            }
            set y 0
            array unset colors
            foreach row $rows {
                assert {[string length $row] == $n} "Icon width mismatch"
                set x 0
                foreach ch [split $row ""] {
                    assert {[regexp {^[0-9A-F]{6}$} $rgb($ch)] && [regexp {^[0-9A-F]{6}$} $bgr($ch)]} "Invalid color"
                    set colors($ch) 1
                    if {$real} {
                        assert {[$image transparency get $x $y] == ($ch eq ".")} "Missing transparency in $id"
                        if {$ch ne "."} {
                            foreach {r g b} [$image get $x $y] break
                            assert {[format %02X%02X%02X $r $g $b] eq $rgb($ch)} "Wrong Tk color in $id"
                        }
                    }
                    incr x
                }
                incr y
            }
            assert {[array size colors] >= 10 && [info exists colors(.)]} "Missing edge shades in $id"
            incr photos
        }
    }
    if {$real} {
        image delete ::quickIconTest
        puts "PASS: Tk $::tk_patchLevel loaded $photos photos with correct RGB, transparency and resize"
    }
    puts "PASS: $photos antialiased icon grids and paired palettes verified"
}
set dir [file join $::env(TEMP) "OQT icons-\[test\]-[pid]-[clock clicks]"]
if {[file exists $dir]} {error "Temporary path already exists"}
set failed [catch {CheckIcons $dir} reason]
if {$failed} {set detail $::errorInfo}
if {[file isdirectory $dir]} {
    foreach file [glob -nocomplain -directory $dir *.bmp] {file delete -- $file}
    file delete -- $dir
}
if {$failed} {error $detail}
CheckToolbarPhotos
