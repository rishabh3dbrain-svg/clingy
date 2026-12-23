CLINGY - More Than Quick Attach                                   v1.0
"Your objects won't let go."                          by Rishabh Gupta
Free for the 3ds Max community.  3ds Max 2020 and newer.
======================================================================

Clingy attaches lots of objects into a few, fast and safely, and
explodes them back into pieces.

INSTALL
  1. Unzip all files into one folder.
  2. Drag Clingy_Install.ms into the 3ds Max viewport
     (or Scripting > Run Script... and pick it).
  You get a "Clingy" menu on the main menu bar and one Clingy button.
  3. Toolbar button (one time): the installer opens Customize User
     Interface. Pick the Toolbars tab, Category "Clingy", and drag
     "Clingy" onto any toolbar. Max keeps it from then on.
     (Later: Customize > Customize User Interface > Toolbars.)
       Click the button        = open / close Clingy
       Shift+click the button  = Cling Again (last settings, no window)
  To dock Clingy at the side of Max, tick "Dock" at the bottom of
  the Clingy window (untick to float it again).
  Run Clingy_Install.ms again to update or uninstall.
  No install needed to just try it: drag Clingy.ms into the viewport.

CLING (attach)
  Group by   Nothing (all in one), Name (ignores numbers, so "Type 1_04"
             goes with "Type 1_17"), Exact name, Group / Hierarchy,
             Touching / Near, Similar shape, Material, Instance, Layer,
             Wirecolor
  Output     Editable Poly or Editable Mesh
  Pivot      First object / Group, Center, Bottom center
  Options    Name filter (* ? wildcards), Selection or Visible scene,
             Result name, Weld, Clean materials, Split at N faces,
             Keep originals (hidden), Exact poly (keeps every edge)
  Check      shows what will happen and colours the groups in the
             viewport before you commit.

LET GO (explode)
  Explode by Element, Material ID, Face (splines: Spline, Segment)
  Pivot      Center, Bottom center, Original
  Options    Keep originals (hidden), Name pieces by material

GOOD TO KNOW
  - Timer: while it runs, Clingy shows the time so far and roughly how
    long is left ("42%  0:13  ~0:18 left"). Check and the big-job
    prompts also tell you about how long a job will take before you
    start - so on a 10-minute job you know you can walk away.
  - Cancel or Esc stops a run at any time; your scene is left untouched.
  - One Ctrl+Z undoes a whole run.
  - Huge jobs (10,000+ objects / pieces, tens of millions of faces):
    turn Undo off. Clingy offers this when it sees a big job.
    With undo on, Max can stall for a long time later while it frees
    that many objects.
  - Clingy warns before attaching skinned / animated objects
    (attaching bakes the rig and animation in).
  - Your settings are remembered between sessions.
  - "Cling Again" (Shift+click the Clingy button) repeats the last
    Cling on the current selection without opening the window.

Tested in 3ds Max 2025: 30 million triangles attached in under a minute
(undo off), 20,000-piece explodes in about 30 seconds, UV channels 1-3,
vertex colours, explicit normals, smoothing groups, Multi/Sub materials.

Made by Rishabh Gupta. Free for personal and commercial projects.
Please share the download link, not the files (see LICENSE.txt).
Feedback and bug reports are welcome.
