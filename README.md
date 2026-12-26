# addlogo — stamp a logo onto your Stata graphs

**Exports a Stata graph and stamps a logo onto the image.**

```stata
twoway (scatter price mpg) (lfit price mpg), name(fig1, replace)
addlogo, logo("mylogo.png") saving("fig1.png") name(fig1) replace
```

Stata has no way to place a raster image inside the plot region, so `addlogo` exports the current (or named) graph and composites a logo onto it. The logo is sized *relative to the graph*, so it looks the same whether you export at 1200px or 4800px. It works on the current graph, a named graph, a saved `.gph`, or an already-exported image, with a choice of position and opacity, to PNG / TIF / JPG / PDF.

The compositing is done by **ImageMagick** or by a small **Python + Pillow** helper — whichever you have installed. `engine(auto)` (the default) picks one for you.

## Install

`addlogo` requires Stata 16 or newer and one image engine.

**1. Install one image engine** (either is fine; ImageMagick needs no Python):

```bash
brew install imagemagick        # engine(magick)  — self-contained
# --- or ---
brew install pillow             # engine(python), for Homebrew's python3
pip3 install Pillow             # engine(python), for any other python3
```

**2. Install the package in Stata:**

```stata
ssc install addlogo
```

To install the development version from this repository instead:

```stata
net install addlogo, from("https://raw.githubusercontent.com/ericabooth/addlogo-stata-public/main/") replace
help addlogo
```

**3. macOS only — point Stata at the engine.** When Stata is launched from the Dock its `PATH` does not include `/opt/homebrew/bin`, so set the full path once in your `profile.do`. (`addlogo` also probes the usual Homebrew/system locations automatically.)

```stata
global ADDLOGO_MAGICK "/opt/homebrew/bin/magick"      // if you use ImageMagick
global ADDLOGO_PY     "/opt/homebrew/bin/python3"      // the python3 that has Pillow
```

## What it does

| option | default | meaning |
|--------|---------|---------|
| `logo(file)`      | —      | logo image, ideally a **PNG with transparency** *(required)* |
| `saving(file)`    | —      | output; format from extension (`png` `tif` `jpg` `pdf`) *(required)* |
| `position(str)`   | `se`   | `nw n ne w c e sw s se` (long forms + `top-left` etc. ok with both engines; anything else is an error) |
| `scale(#)`        | `.12`  | logo **width as a fraction of the graph width** (above 0, at most 1) |
| `pad(#)`          | `.02`  | margin from the edge, as a fraction of graph width (0 to below .5) |
| `opacity(#)`      | `1`    | `0`–`1` alpha multiplier (e.g. `.85` for a subtle watermark); works on logos with or without transparency |
| `width(#)`        | `2400` | export width in px for the current graph, a named graph, or a `.gph` file |
| `name(str)`       | —      | export a specific named graph in memory |
| `engine(str)`     | `auto` | `auto` \| `python` \| `magick` |
| `pyexec(str)`     | —      | python interpreter that has Pillow |
| `magickexec(str)` | —      | path to the `magick` binary |
| `replace`         | —      | overwrite `saving()` (written only after the composite succeeds, so `saving()` may equal `using`) |

The folder named in `saving()` must already exist. If compositing fails, `addlogo` prints the engine's own messages.

`addlogo` is `rclass`: it returns `r(file)` (the output written) and `r(engine)`.

## Examples

**Set the logo once**, then brand every graph you export:

```stata
global LOGO "path/to/brand.png"

twoway …, name(fig1, replace)
addlogo, logo("$LOGO") saving("figures/fig1.png") name(fig1) replace
```

**A light watermark, top-left:**

```stata
addlogo, logo("$LOGO") saving("fig1.png") position(nw) scale(.18) opacity(.85) replace
```

**Batch-brand a whole folder of saved `.gph` files:**

```stata
capture mkdir "branded"
local files : dir "graphs" files "*.gph"
foreach f of local files {
    local stem = substr("`f'", 1, strrpos("`f'", ".") - 1)
    addlogo using "graphs/`f'", logo("$LOGO") saving("branded/`stem'.png") replace
}
```

**Re-brand PNGs you already exported** (no Stata graph needed):

```stata
addlogo using "old_figure.png", logo("$LOGO") saving("old_figure_branded.png") replace
addlogo using "old_figure.png", logo("$LOGO") saving("old_figure.png") replace   // in place
```

The helper also runs straight from a shell / Makefile, bypassing Stata:

```bash
python addlogo_helper.py --base fig.png --logo logo.png --out fig.png --position se --scale .12
```

## Notes

- **Transparency.** Use a PNG logo with an alpha channel; `opacity()` fades it further for watermarks.
- **PDF / vector.** `saving(fig.pdf)` gives a raster-in-PDF that embeds fine in Beamer. For a *true vector* overlay, export the graph as `.svg` and inject an `<image>` tag, or overlay the logo at `\includegraphics` time with a TikZ node.
- **Why not inside `twoway`?** Stata can't place a raster in the plot region, and rebuilding a logo from markers doesn't scale. Adding the logo after export works for each image format that the engine can write.
- **Try it:** `example_addlogo.do` in this repo brands `sysuse auto` with the shipped placeholder `testlogo.png`.

## Author and license

Eric A. Booth, Sr Researcher, Texas 2036 (eric.a.booth@gmail.com), 2026. MIT-licensed. Part of a Stata suite alongside [`googlechart`](https://github.com/ericabooth/googlechart-stata-public), [`googlesheets`](https://github.com/ericabooth/googlesheets-stata-public), and [`webapi`](https://github.com/ericabooth/WebAPI-stata-public).

## Changes

- **1.0.6** (2026-12-27): both engines use the first image of a TIF with several, and `saving()` is compared with `logo()` by location, so `./logo.png` and `logo.png` are one file.
- **1.0.5** (2026-12-27): a JPG gets a white background where the image is transparent, and `saving()` does not accept a `.gph` file or the logo file.
- **1.0.4** (2026-12-27): a color logo keeps its colors on a grayscale image, and the current graph stays current.
- **1.0.3** (2026-12-24): `saving()` accepts names with more than one period, such as `fig.v2.png`.
- **1.0.2** (2026-11-09): `opacity()` fades any logo, including a JPG or a PNG without transparency, with both engines. `name()` works in batch mode after `addlogo using *.gph`. `scale()`, `pad()`, `width()`, and the `saving()` folder are checked before the graph is drawn. If compositing stops, the engine's own message is shown. On Windows, the usual Python and ImageMagick folders are searched.
- **1.0.1** (2026-11-09): long-form positions such as `northwest`, `top-left`, and `center` work with both engines, and an unknown position is an error. `addlogo using X, saving(X) replace` re-brands a file in place. `logo()`, `saving()`, and `using` accept a leading `~`.
- **1.0.0** (2026-07-18): first public version.
