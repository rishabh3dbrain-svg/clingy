# Clingy: More Than Quick Attach 🔗

![Clingy demo](media/clingy.gif)

Ever clicked *Attach* 300 times in a row? Waited for Max's attach list to crawl through a big CAD import? Attached a whole scene into one object, then wished you had kept it grouped by material, layer or name?

**Clingy** is a free attach & explode tool for 3ds Max. It joins lots of objects into a few, grouped the way you want, and breaks them back into pieces. It's fast enough for 30 million triangles, and one Ctrl+Z undoes it all.

| Cling (attach) | Let Go (explode) |
|---|---|
| ![Clingy panel: Cling tab](media/panel.png) | ![Clingy panel: Let Go tab](media/letgo.png) |

## Features
- **10 ways to group:**
  - Nothing (all in one)
  - Name (ignores numbers, so `Type 1_04` goes with `Type 1_17`)
  - Exact name
  - Group / Hierarchy
  - Touching / Near
  - Similar shape
  - Material
  - Instance
  - Layer
  - Wirecolor
- **Check first:** see how many results you'll get, the face count and roughly how long it will take. Each group is coloured in the viewport before you commit.
- **Let Go (explode):** by Element, Material ID or Face. Splines split by Spline or Segment. Pivot options: Center, Bottom center or Original.
- **Built for big scenes:**
  - 30 million triangles attached in under a minute
  - 20,000-piece explodes in about 30 seconds
  - UVs (channels 1–3), vertex colours, explicit normals, smoothing groups and Multi/Sub materials are kept
- **Live timer:** shows time so far and time left (`42%  0:13  ~0:18 left`), so on a 10-minute job you know you can walk away. **Cancel** or **Esc** stops a run at any time and leaves your scene untouched.
- **Safe:**
  - one Ctrl+Z undoes a whole run
  - a warning before attaching skinned or animated objects
  - an offer to turn Undo off for huge jobs
- **One toolbar button:**
  - click to open Clingy
  - **Shift+click** for *Cling Again*: it repeats your last settings on the current selection, with no window
- **Extra options:**
  - Output: Editable Poly or Editable Mesh
  - Pivot: First object / Group, Center or Bottom center
  - Name filter with `*` and `?`
  - Weld, Clean materials, Split at N faces, Keep originals (hidden)
- **Other comforts:**
  - a dockable panel that remembers your settings
  - optional jokes 😄

![Check: one colour per result](media/check.png)
![Live timer on a 30M-triangle job](media/timer.png)

## Install
1. Download [Clingy_v1.0.zip](https://github.com/rishabh3dbrain-svg/clingy/releases/latest), unzip it, and drag **Clingy_Install.ms** into any 3ds Max viewport.
2. The installer adds a **Clingy** menu and opens **Customize User Interface**. On the **Toolbars** tab, pick the category **Clingy** and drag **Clingy** onto any toolbar. You only need to do this once.

To just try it without installing, drag `Clingy.ms` into a viewport. To update or uninstall, run `Clingy_Install.ms` again.

**Works in:** 3ds Max 2020 and newer (tested in 3ds Max 2025).

## Quick start
1. Select your objects, or pick **Visible scene**.
2. Choose how to **Group by** (for example *Name* or *Material*).
3. Click **Check** to preview, then **CLING!**
4. Need the pieces back? Open the **Let Go** tab, choose *Element*, and click **LET GO!**

## Good to know
For huge jobs (10,000+ objects or tens of millions of faces), turn **Undo** off; Clingy offers to do this for you. With undo on, Max can stall for a long time afterwards while it frees that many objects.

## Changelog
- **1.0:** first public release.

## License
Free for personal and commercial projects. You may not resell, re-upload or redistribute the script itself. See [LICENSE.txt](LICENSE.txt).

## Support & feedback
Try it, break it, and send me anything that misbehaves. 😄
If Clingy saves you time, you can leave an optional tip on the download page.

— Rishabh
