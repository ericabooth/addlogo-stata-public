*! version 1.0.6  27dec2026  Eric A. Booth, Sr Researcher, Texas 2036
*! Stamp a logo onto a Stata graph: export the graph, composite a logo, save it.
*!
*! Syntax:
*!   addlogo [using imagefile] , logo(file) saving(file) [options]
*!
*! With no  using , the CURRENT graph (or the one in name()) is exported first.
*! A  using  ending in .gph is opened and rendered; any other  using  is treated
*! as an already-exported image (png/tif/jpg/...).
*!
*! Options:
*!   logo(file)      logo image, ideally a PNG with transparency          (required)
*!   saving(file)    output file; format inferred from extension          (required)
*!   position(str)   nw n ne w c e sw s se, or long forms such as
*!                   northwest, top-left, center               (default: se)
*!   scale(#)        logo width as a fraction of graph width    (default: .12)
*!   pad(#)          margin from edge as a fraction of width    (default: .02)
*!   opacity(#)      0..1 alpha multiplier for the logo         (default: 1)
*!   width(#)        export width in px for a Stata graph      (default: 2400)
*!   name(str)       export a specific named graph in memory
*!   engine(str)     auto | python | magick                    (default: auto)
*!   pyexec(str)     python interpreter that has Pillow
*!   magickexec(str) path to the ImageMagick 'magick' binary
*!   replace         overwrite saving() if it exists
*!
*! Set-once defaults (e.g. in profile.do) avoid macOS PATH surprises:
*!   global ADDLOGO_PY     "/opt/homebrew/bin/python3"   // must have Pillow
*!   global ADDLOGO_MAGICK "/opt/homebrew/bin/magick"
*!
*
* Versions
*   1.0.6  27dec2026  both engines use the first image of a TIF with several;
*                     saving() is compared with logo() by location
*   1.0.5  27dec2026  a JPG gets a white background where the image is
*                     transparent; saving() does not accept a .gph file or the
*                     logo file
*   1.0.4  27dec2026  a color logo keeps its colors on a grayscale image; the
*                     current graph stays current
*   1.0.3  24dec2026  file names with more than one period, such as fig.v2.png
*   1.0.2  09nov2026  opacity() fades any logo with both engines; name() works in
*                     batch mode after addlogo using *.gph; scale(), pad(),
*                     width(), and the saving() folder are checked first; usual
*                     Python and ImageMagick folders searched on Windows
*   1.0.1  09nov2026  long-form positions with both engines; re-branding in place;
*                     leading ~ in logo(), saving(), and using
*   1.0.0  18jul2026  first public version

program define addlogo, rclass
    version 16.0

    syntax [using/] ,                       ///
        Logo(string)                        ///
        SAVing(string)                      ///
        [                                   ///
        POSition(string)                    ///
        SCale(real 0.12)                    ///
        PAD(real 0.02)                      ///
        OPacity(real 1.0)                   ///
        Width(integer 2400)                 ///
        Name(string)                        ///
        ENGine(string)                      ///
        PYexec(string)                      ///
        MAGICKexec(string)                  ///
        replace                             ///
        ]

    // ---------- defaults & light validation ----------
    if (`"`engine'"' == "") local engine auto
    local engine = lower("`engine'")
    if (!inlist("`engine'","auto","python","magick")) {
        di as error "addlogo: engine() must be auto, python, or magick"
        exit 198
    }
    if (`opacity' < 0 | `opacity' > 1) {
        di as error "addlogo: opacity() must be between 0 and 1"
        exit 198
    }
    if (`scale' <= 0 | `scale' > 1) {
        di as error "addlogo: scale() must be greater than 0 and at most 1"
        exit 198
    }
    if (`pad' < 0 | `pad' >= .5) {
        di as error "addlogo: pad() must be at least 0 and less than .5"
        exit 198
    }
    if (`width' < 1) {
        di as error "addlogo: width() must be a positive number of pixels"
        exit 198
    }

    // position(): normalise long forms to the nine short codes
    local position = lower(strtrim(`"`macval(position)'"'))
    if (`"`position'"' == "") local position se
    local pos ""
    if inlist(`"`position'"', "nw", "northwest", "topleft", "top-left")  local pos nw
    if inlist(`"`position'"', "n", "north", "top")                       local pos n
    if inlist(`"`position'"', "ne", "northeast", "topright", "top-right") local pos ne
    if inlist(`"`position'"', "w", "west", "left")                       local pos w
    if inlist(`"`position'"', "c", "center", "centre", "middle")         local pos c
    if inlist(`"`position'"', "e", "east", "right")                      local pos e
    if inlist(`"`position'"', "sw", "southwest", "bottomleft", "bottom-left") local pos sw
    if inlist(`"`position'"', "s", "south", "bottom")                    local pos s
    if inlist(`"`position'"', "se", "southeast", "bottomright", "bottom-right") local pos se
    if ("`pos'" == "") {
        di as error `"addlogo: unknown position(`macval(position)')"'
        di as error "         use one of nw n ne w c e sw s se (or northwest, top-left, center, ...)"
        exit 198
    }
    local position `pos'

    mata: st_local("misread", strofreal(_addlogo_misread("saving")))
    if `misread' {
        di as error "addlogo: saving(): Stata reads a part of the name as a macro ($ or a left quote); use another name"
        exit 198
    }

    // expand a leading ~ ourselves (external programs do not)
    local home : env HOME
    if (`"`home'"' == "") local home : env USERPROFILE
    foreach f in logo saving using {
        local v `"`macval(`f')'"'
        if (`"`macval(v)'"' == "~" | substr(`"`macval(v)'"', 1, 2) == "~/" | ///
            substr(`"`macval(v)'"', 1, 2) == "~\") {
            if (`"`home'"' == "") {
                di as error "addlogo: cannot expand ~ (HOME is not set)"
                exit 198
            }
            local tail = substr(`"`macval(v)'"', 2, .)
            local `f' `"`home'`macval(tail)'"'
        }
    }

    capture confirm file `"`logo'"'
    if (_rc) {
        di as error `"addlogo: logo file not found: `macval(logo)'"'
        exit 601
    }

    // ---------- saving() is an image, and not the logo itself ----------
    if (substr(lower(`"`saving'"'), -4, 4) == ".gph") {
        di as error "addlogo: saving() must be an image file such as .png; a .gph file cannot contain the logo"
        exit 198
    }
    mata: st_local("same", strofreal(_addlogo_same(st_local("saving"), st_local("logo"))))
    if (`same') {
        di as error "addlogo: saving() and logo() name the same file"
        exit 198
    }

    // ---------- the saving() folder must exist ----------
    local sl0 = max(strrpos(`"`saving'"', "/"), strrpos(`"`saving'"', "\"))
    if (`sl0' > 1) {
        local sdir = substr(`"`saving'"', 1, `sl0' - 1)
        mata: st_local("sdirok", strofreal(direxists(st_local("sdir"))))
        if (!`sdirok') {
            di as error `"addlogo: the folder for saving() does not exist: `macval(sdir)'"'
            di as error "         (create it first, e.g. with mkdir)"
            exit 603
        }
    }

    // ---------- overwrite guard ----------
    if ("`replace'" == "") {
        capture confirm file `"`saving'"'
        if (_rc == 0) {
            di as error `"addlogo: `macval(saving)' already exists (specify -replace-)"'
            exit 602
        }
    }

    // ---------- working files ----------
    // All intermediates sit beside saving() with clean names: graph export
    // reads the suffix at the first period of the name, so Stata tempfile
    // names are not used, and a period or other sign inside the name
    // (fig.v2.png) becomes an underscore in the working names.
    // The composite is written to a temporary output and copied over saving()
    // only when it succeeds, so using X, saving(X) never loses X.
    local sl = max(strrpos(`"`saving'"', "/"), strrpos(`"`saving'"', "\"))
    local dot = strrpos(`"`saving'"', ".")
    if (`dot' > `sl' + 1) {
        local stub = substr(`"`saving'"', 1, `dot' - 1)
        local ext  = substr(`"`saving'"', `dot', .)
    }
    else {
        local stub `"`saving'"'
        local ext ""
    }
    local wdir  = substr(`"`stub'"', 1, `sl')
    local wname = ustrregexra(substr(`"`stub'"', `sl' + 1, .), "[^\w-]", "_")
    local stub `"`wdir'`wname'"'
    local basepng `"`stub'__addlogo_base.png"'
    local logopng `"`stub'__addlogo_logo.png"'
    local outtmp  `"`stub'__addlogo_out`ext'"'
    local wtmp    `"`stub'__addlogo_w.txt"'
    local errtmp  `"`stub'__addlogo_msg.txt"'
    foreach f in basepng logopng outtmp wtmp errtmp {
        capture erase `"``f''"'
    }

    // the graph that is current now, to make it current again at the end
    local curgraph ""
    capture local curgraph `"`._Gr_Global.current_graph'"'

    capture noisily {
        // ---------- resolve the base image ----------
        if (`"`using'"' != "") {
            capture confirm file `"`using'"'
            if (_rc) {
                di as error `"addlogo: file not found: `macval(using)'"'
                exit 601
            }
            if (substr(lower(`"`using'"'), -4, 4) == ".gph") {
                // Open under its own name: a bare -graph use- leaves the
                // graph unnamed, and in batch mode a later name() export of
                // another graph then fails with "could not find Graph window".
                graph use `"`using'"', name(_addlogo_gph, replace)
                graph export `"`basepng'"', width(`width') replace name(_addlogo_gph)
                local base `"`basepng'"'
                local exported 1
            }
            else {
                local base `"`using'"'
            }
        }
        else {
            if ("`name'" != "") {
                local gname name(`name')
                capture quietly graph display `name'
            }
            capture noisily graph export `"`basepng'"', width(`width') replace `gname'
            if (_rc) {
                local rc = _rc
                di as error "addlogo: could not export the current graph " ///
                            "(is a graph open, or pass a name()/using?)"
                exit `rc'
            }
            local base `"`basepng'"'
            local exported 1
        }

        // ---------- resolve engine executables (survive minimal GUI PATH) ----------
        local magick ""
        if (`"`magickexec'"' != "")            local magick `"`magickexec'"'
        else if (`"$ADDLOGO_MAGICK"' != "")    local magick "$ADDLOGO_MAGICK"
        else {
            foreach c in /opt/homebrew/bin/magick /usr/local/bin/magick /usr/bin/magick {
                if ("`magick'" == "") {
                    capture confirm file "`c'"
                    if (_rc == 0) local magick "`c'"
                }
            }
            if ("`magick'" == "" & "`c(os)'" == "Windows") {
                foreach pf in "C:/Program Files" "C:/Program Files (x86)" {
                    mata: st_local("pfok", strofreal(direxists(st_local("pf"))))
                    if ("`magick'" == "" & `pfok') {
                        local im : dir "`pf'" dirs "ImageMagick-*"
                        foreach d of local im {
                            capture confirm file "`pf'/`d'/magick.exe"
                            if ("`magick'" == "" & _rc == 0) local magick "`pf'/`d'/magick.exe"
                        }
                    }
                }
            }
        }

        local py ""
        if (`"`pyexec'"' != "")          local py `"`pyexec'"'
        else if (`"$ADDLOGO_PY"' != "")  local py "$ADDLOGO_PY"
        else {
            foreach c in /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3 {
                if ("`py'" == "") {
                    capture confirm file "`c'"
                    if (_rc == 0) local py "`c'"
                }
            }
        }
        if ("`py'" == "" & "`c(os)'" == "Windows") {
            // python.org installs, then the py launcher
            local lad : env LOCALAPPDATA
            local pyroot "`lad'/Programs/Python"
            mata: st_local("prok", strofreal(direxists(st_local("pyroot"))))
            if (`"`lad'"' != "" & `prok') {
                local pv : dir "`pyroot'" dirs "Python3*"
                local pv : list sort pv
                foreach d of local pv {
                    capture confirm file "`pyroot'/`d'/python.exe"
                    if (_rc == 0) local py "`pyroot'/`d'/python.exe"
                }
            }
            if ("`py'" == "") {
                capture confirm file "C:/Windows/py.exe"
                if (_rc == 0) local py "C:/Windows/py.exe"
            }
        }
        if ("`py'" == "") local py "python3"

        if ("`engine'" == "auto") {
            if ("`magick'" != "") local engine magick
            else                  local engine python
        }
        if ("`engine'" == "magick" & "`magick'" == "") local magick "magick"

        // stderr sink for the width probe (cmd.exe has no /dev/null)
        if ("`c(os)'" == "Windows") local nullerr "2>NUL"
        else                        local nullerr "2>/dev/null"

        // Every engine call goes through _addlogo_run, which captures the
        // engine's own messages in errtmp (shown if compositing fails) and,
        // on Windows, wraps the line in cmd /c "..." so cmd.exe does not
        // strip the quotes around the program path.

        // ---------- composite ----------
        if ("`engine'" == "python") {
            capture findfile addlogo_helper.py
            if (_rc) {
                di as error "addlogo: cannot find addlogo_helper.py on the adopath " ///
                            "(reinstall the package; keep it beside addlogo.ado)"
                exit 601
            }
            local pyscript "`r(fn)'"
            // PLUS can start with ~ , which a quoted shell path keeps as typed
            if (substr(`"`pyscript'"', 1, 2) == "~/") ///
                local pyscript `"`home'`=substr(`"`pyscript'"', 2, .)'"'
            _addlogo_run `"`errtmp'"' `""`py'" "`pyscript'" --base "`base'" --logo "`logo'" --out "`outtmp'" --position "`position'" --scale `scale' --pad `pad' --opacity `opacity'"'
        }
        else {   // magick
            // base width, to size the logo & pad relative to the graph
            if ("`c(os)'" == "Windows") {
                capture quietly shell cmd /c ""`magick'" identify -format "%w " "`base'" > "`wtmp'" `nullerr'"
            }
            else {
                shell "`magick'" identify -format "%w " "`base'" > "`wtmp'" `nullerr'
            }
            local _wline ""
            capture confirm file `"`wtmp'"'
            if (_rc == 0) {
                tempname fh
                file open `fh' using `"`wtmp'"', read text
                file read `fh' _wline
                file close `fh'
            }
            // a file with more than one image gives one width per image; the
            // first image is the one used
            local bw = real(word(`"`_wline'"', 1))
            // addlogo exported the base itself at width(): use that if the
            // probe could not run
            if ((`bw' >= . | `bw' <= 0) & "`exported'" == "1") local bw `width'
            if (`bw' >= . | `bw' <= 0) {
                di as error "addlogo: could not read base width via ImageMagick"
                exit 459
            }
            local lw = round(`scale' * `bw')
            if (`lw' < 1) local lw 1
            local padpx = round(`pad' * `bw')

            // gravity + offsets from the chosen anchor
            if ("`position'" == "nw") local grav NorthWest
            if ("`position'" == "n")  local grav North
            if ("`position'" == "ne") local grav NorthEast
            if ("`position'" == "w")  local grav West
            if ("`position'" == "c")  local grav Center
            if ("`position'" == "e")  local grav East
            if ("`position'" == "sw") local grav SouthWest
            if ("`position'" == "s")  local grav South
            if ("`position'" == "se") local grav SouthEast
            local dx `padpx'
            local dy `padpx'
            if (inlist("`position'","n","c","s")) local dx 0
            if (inlist("`position'","w","c","e")) local dy 0

            // resize + apply opacity, then composite.  -alpha set gives an
            // opaque logo (JPG, PNG without transparency) an alpha channel,
            // without which -channel A -evaluate multiply does nothing.
            _addlogo_run `"`errtmp'"' `""`magick'" "`logo'[0]" -alpha set -resize `lw'x -channel A -evaluate multiply `opacity' +channel "`logopng'""'
            capture confirm file `"`logopng'"'
            if (_rc) {
                _addlogo_showmsg `"`errtmp'"'
                di as error `"addlogo: ImageMagick could not read or resize the logo: `macval(logo)'"'
                exit 459
            }
            // a JPG has no transparency: put white behind it, as Python does
            local flat ""
            if inlist(lower("`ext'"), ".jpg", ".jpeg", ".bmp") local flat -background white -alpha remove -alpha off
            _addlogo_run `"`errtmp'"' `""`magick'" "`base'[0]" -colorspace sRGB "`logopng'" -gravity `grav' -geometry +`dx'+`dy' -composite `flat' "`outtmp'""'
        }

        // ---------- confirm, then move into place ----------
        capture confirm file `"`outtmp'"'
        if (_rc) {
            _addlogo_showmsg `"`errtmp'"'
            di as error "addlogo: compositing failed (engine=`engine'); see the engine messages above."
            exit 459
        }
        copy `"`outtmp'"' `"`saving'"', replace
    }
    local rc = _rc
    foreach f in basepng logopng outtmp wtmp errtmp {
        capture erase `"``f''"'
    }
    capture graph drop _addlogo_gph
    if ("`curgraph'" != "") {
        if ("`curgraph'" != "`._Gr_Global.current_graph'") capture quietly graph display `curgraph'
    }
    if (`rc') exit `rc'

    di as text "addlogo: wrote " as result `""`saving'""' ///
       as text "  [engine=`engine', pos=`position', scale=`scale', opacity=`opacity']"

    return local engine "`engine'"
    return local file `"`saving'"'
end

* run one engine command line, capturing stdout+stderr in a message file
program define _addlogo_run
    version 16.0
    args msgfile cmdline
    capture erase `"`msgfile'"'
    if ("`c(os)'" == "Windows") {
        shell cmd /c "`macval(cmdline)' > "`msgfile'" 2>&1"
    }
    else {
        shell `macval(cmdline)' > "`msgfile'" 2>&1
    }
end

* print what the engine said, if anything
program define _addlogo_showmsg
    version 16.0
    args msgfile
    capture confirm file `"`msgfile'"'
    if (_rc) exit
    tempname fh
    file open `fh' using `"`msgfile'"', read text
    file read `fh' line
    local any 0
    while (r(eof) == 0) {
        if (!`any') di as error "addlogo: the engine reported:"
        local any 1
        di as error `"  `macval(line)'"'
        file read `fh' line
    }
    file close `fh'
end

version 16.0
mata:
// a full file name in lower case; the folder is the one the system opens, so
// ./logo.png, an absolute path, and a link to the folder give one name; an
// accented letter has one form
string scalar _addlogo_fullname(string scalar f)
{
    string scalar s, dir, base, here
    s = pathisabs(f) ? f : pathjoin(pwd(), f)
    dir = base = ""
    pathsplit(s, dir, base)
    here = pwd()
    // the last / matters: without it, _chdir() leaves out a .. at the end
    if (_chdir(dir + "/") == 0) {
        s = pathjoin(pwd(), base)
        (void) _chdir(here)
    }
    return(ustrlower(ustrnormalize(subinstr(s, char(92), "/"), "nfc")))
}

// Do two names point to one file?  On Mac and Linux the system is asked too,
// because one name can be a link to the file.
real scalar _addlogo_same(string scalar a, string scalar b)
{
    string scalar t, q, e
    if (_addlogo_fullname(a) == _addlogo_fullname(b)) return(1)
    if (st_global("c(os)") == "Windows" | !fileexists(a) | !fileexists(b)) return(0)
    t = st_tempfilename()
    q = char(39)
    e = q + char(92) + q + q
    st_local("_al_cmd", "[ " + q + subinstr(a, q, e) + q + " -ef " + q + subinstr(b, q, e) + q + " ] && echo 1 > " + q + t + q)
    stata("quietly shell " + char(96) + "macval(_al_cmd)" + char(39), 1)
    return(fileexists(t))
}

// Does Stata read a part of the text in local macro n as a macro of its own?
// A file name with such a part would lead to another file.
real scalar _addlogo_misread(string scalar n)
{
    if (_stata("local _al_v " + char(96) + char(34) + char(96) + n + char(39) + char(34) + char(39), 1)) return(1)
    return(st_local("_al_v") != st_local(n))
}
end
