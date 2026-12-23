/*  ==================================================================
    CLINGY - More Than Quick Attach            v1.0
    "Your objects won't let go."               by Rishabh Gupta
    Free for the 3ds Max community. Works in 3ds Max 2020+

    CLING  (attach)  : Geometry -> Editable Poly / Editable Mesh
                       Splines  -> Editable Spline
                       Group by : Nothing, Name (ignore numbers), Exact name,
                                  Group / Hierarchy, Touching / Near, Similar shape,
                                  Material, Instance, Layer, Wirecolor
                       Name filter (wildcards) + Selection / Visible scene
                       Weld, Clean materials, Split at N faces, Pivot options,
                       Preview colours, memory guard
    LET GO (explode) : Geometry by Element / Material ID / Face (polygon)
                       Splines  by Spline / Segment

    Safety: everything is built on temporary copies. Originals are only
    removed at the very end, so Cancel (button or Esc) or an error leaves
    your scene exactly as it was.
    ================================================================== */
(
global Clingy
global ClingyUI
global ClingyOpts
global ClingyStruct
global ClingyAgain
global ClingyNoUI
global ClingyDock
try (if ClingyUI.dialogBar do cui.UnRegisterDialogBar ClingyUI) catch()
try (destroyDialog ClingyUI) catch()

struct ClingyOpts (
	out = #poly, exact = false, name = "", keep = false, useUndo = true, matName = false,
	pivot = #auto,          -- cling: #auto (first object / group) #center #bottom ; let go: #center #bottom #original
	weld = false, weldDist = 0.01,
	cleanMat = true,
	maxFaces = 0,           -- 0 = no limit, else split results at about this many faces
	nearDist = 1.0          -- gap for Group by Touching / Near
)

struct ClingyStruct
(
	version = "1.0",
	previewSaved = #(),      -- #(node, wirecolor) while preview colours are shown
	previewShade = undefined,
	weldNow = -1,            -- spline attach weld threshold for this run (-1 = no weld)
	cancelled = false,
	busy = false,
	lastReport = "",
	lastOutcome = #none,     -- #cling #freed #cancel #nothing #error
	lastStats = undefined,
	pb = undefined,          -- optional progressbar control
	lblPct = undefined,      -- optional label for "42%  ·  3.1 s"
	t0 = 0,
	lastUI = 0,
	lastPump = 0,
	pumpGap = 150,
	cancelAfter = 0,         -- test hook: auto-cancel at this percent (0 = off)
	fgCheck = undefined,     -- tiny helper: is 3ds Max the window in front? (false = not available)
	totEst = 0,              -- smoothed estimate of the whole run's length (s), for "time left"
	tickW = 1.0,             -- progress units per tick (set per group from the cost model)
	progLog = undefined,     -- test hook: set to #() to record #(fraction, seconds) samples
	allTemps = #(),          -- every temporary node created this run (for cancel/error cleanup)
	pendingNames = #(),      -- #(node, name): renamed in one batch at the end (renaming mid-run makes Max's own naming quadratic)
	jokesOn = true,
	jokes = #(
		#(#cling,
			"Attached. They're inseparable now.",
			"Relationship status: Editable Poly.",
			"Fewer objects, happier viewport.",
			"Your scene just lost some weight.",
			"Together forever. Or until Ctrl+Z.",
			"The Scene Explorer breathes a sigh of relief.",
			"One mesh to rule them all.",
			"Polygons united. Union rep notified.",
			"Done before the coffee got cold.",
			"Clung tighter than a bad UV seam."),
		#(#freed,
			"Set free. Fly, little elements!",
			"It's not you, it's your topology.",
			"Breakups were never this clean.",
			"Every element for itself!",
			"Exploded. No polygons were harmed.",
			"Independence day for your faces."),
		#(#cancel,
			"Commitment issues? Totally fine.",
			"Abort! Nothing happened. Nobody saw.",
			"Cold feet. Scene restored.",
			"Okay, we'll just stay friends.",
			"Plan B: pretend this never happened."),
		#(#nothing,
			"It takes two to cling.",
			"Forever alone... select 2+ objects.",
			"Empty selection, empty heart.",
			"Nothing matched. Even the filter is lonely.",
			"I looked everywhere. Even behind the camera."),
		#(#error,
			"Oops. I'll try harder next time.",
			"Don't give up! Your scene is safe, try again.",
			"Max said no. No damage done.",
			"Plot twist: an error. Your scene is fine though.",
			"Even the best render crashes once.")
	),
	jokePools = #(),

	-- ================= small helpers =================
	fn joke cat = (
		if not jokesOn do return ""
		local k = 0
		for i = 1 to jokes.count while k == 0 do if jokes[i][1] == cat do k = i
		if k == 0 do return ""
		while jokePools.count < jokes.count do append jokePools #()
		if jokePools[k].count == 0 do jokePools[k] = for i = 2 to jokes[k].count collect i
		local p = random 1 jokePools[k].count
		local line = jokes[k][jokePools[k][p]]
		deleteItem jokePools[k] p
		line
	),
	fn isGeo o = (
		superclassOf o == GeometryClass and classOf o != TargetObject and \
		(try (canConvertTo o Editable_Mesh) catch (false))
	),
	fn isShp o = (
		superclassOf o == Shape and (try (canConvertTo o SplineShape) catch (false))
	),
	-- "Type 1_023" -> "Type 1", "Panel.004" -> "Panel", "Box001" -> "Box", "Door (2)" -> "Door"
	-- "Type 1" stays "Type 1" (a short number after a space is part of the name)
	fn nameBase s = (
		s = trimRight s
		local n = s.count
		local closeP = n > 0 and s[n] == ")"
		if closeP do n -= 1
		local e = n
		while n > 0 and (findString "0123456789" s[n]) != undefined do n -= 1
		local digits = e - n
		if digits == 0 do return s
		local base = undefined
		if closeP then (
			if n > 0 and s[n] == "(" do base = substring s 1 (n - 1)
		) else if n > 0 and (findString "_.-" s[n]) != undefined then (
			base = substring s 1 (n - 1)
		) else if digits >= 3 do base = substring s 1 n
		if base == undefined then s else (
			base = trimRight base
			if base == "" then s else base
		)
	),
	fn barColor f = (
		local a = color 120 120 126, c = color 79 168 158   -- calm: grey -> soft teal
		a + (c - a) * (amin 1.0 (amax 0.0 f))
	),
	-- keyboard.escPressed sees Esc pressed in ANY program; only count it while Max is in front,
	-- so pressing Esc in a browser during a long run doesn't cancel it
	fn maxInFront = (
		if fgCheck == undefined do fgCheck = try (
			local src = "using System; using System.Runtime.InteropServices;\n" + \
				"public class ClingyFG {\n" + \
				" [DllImport(\"user32.dll\")] static extern IntPtr GetForegroundWindow();\n" + \
				" [DllImport(\"user32.dll\")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);\n" + \
				" uint me = (uint)System.Diagnostics.Process.GetCurrentProcess().Id;\n" + \
				" public bool IsFront() { uint p; GetWindowThreadProcessId(GetForegroundWindow(), out p); return p == me; }\n}"
			local prov = dotNetObject "Microsoft.CSharp.CSharpCodeProvider"
			local par = dotNetObject "System.CodeDom.Compiler.CompilerParameters"
			par.ReferencedAssemblies.Add "System.dll"
			par.GenerateInMemory = true
			local res = prov.CompileAssemblyFromSource par #(src)
			if res.Errors.Count > 0 then false else res.CompiledAssembly.CreateInstance "ClingyFG"
		) catch false
		if fgCheck == false then true else (try (fgCheck.IsFront()) catch true)
	),
	fn escHit = keyboard.escPressed and maxInFront(),
	-- lets the Cancel button click through. Pumping Windows messages makes Max refresh its own
	-- panels too (costly in big scenes), so it adapts: the slower a pump, the rarer it runs.
	fn keepAlive = (
		local now = timeStamp()
		if now - lastPump > pumpGap do (
			try (windows.processPostedMessages()) catch()
			local after = timeStamp()
			pumpGap = amax 150 ((after - now) * 8)   -- spend at most ~12% of the time pumping
			lastPump = after
			if escHit() do cancelled = true
		)
		cancelled
	),
	-- 0:07, 2:15, 1:02:03
	fn fmtTime secs = (
		local s = (floor (secs + 0.5)) as integer
		local h = s / 3600, m = ((mod s 3600) as integer) / 60, r = (mod s 60) as integer
		local ss = formattedPrint r format:"02d"
		if h > 0 then (h as string + ":" + (formattedPrint m format:"02d") + ":" + ss) else (m as string + ":" + ss)
	),
	-- run length for the status line: "4.21s" under a minute, else "2:15"
	fn fmtRun secs = if secs < 60 then (formattedPrint secs format:".2f") + "s" else fmtTime secs,
	-- throttled progress (max ~16 UI updates/s); also lets the Cancel button and Esc get through
	fn progress f = (
		if f > 1.0 do f = 1.0
		if isKindOf cancelAfter Number and cancelAfter > 0 and f * 100 >= cancelAfter do cancelled = true
		local now = timeStamp()
		if now - lastUI > 60 or f >= 1.0 do (
			lastUI = now
			if pb != undefined do (pb.value = 100.0 * f; pb.color = barColor f)
			local el = (now - t0) / 1000.0
			-- time left: smooth the estimated TOTAL time (elapsed / fraction), not the countdown,
			-- so the number ticks down steadily instead of jumping around
			if f >= 0.03 and el >= 2.0 do (
				local tot = el / f
				totEst = if totEst <= 0 then tot else (totEst * 0.85 + tot * 0.15)
			)
			local txt = ((floor (f * 100)) as integer) as string + "%  " + fmtTime el
			if totEst > 0 do (
				local left = totEst - el
				txt += if left < 1.5 then "  almost done" else ("  ~" + fmtTime left + " left")
			)
			if lblPct != undefined do lblPct.text = txt
			if isKindOf progLog Array do append progLog #(f, el, txt)
			if escHit() do cancelled = true
		)
		keepAlive()
	),
	fn tick done total = (
		done[1] += tickW
		progress (done[1] as float / total)
	),
	-- show a short note after the percent/time right now (before a long step that can't report)
	fn note txt = (
		if lblPct != undefined do (
			local el = (timeStamp() - t0) / 1000.0
			local f = if pb != undefined then pb.value else 0
			lblPct.text = ((floor f) as integer) as string + "%  " + fmtTime el + "  " + txt
			if isKindOf progLog Array do append progLog #(f / 100.0, el, lblPct.text)
			try (windows.processPostedMessages()) catch()
		)
	),
	-- add a finished step's estimated cost (ms) to the progress
	fn advance done total ms = (
		done[1] += ms
		progress (done[1] as float / total)
	),
	-- rough cost model (ms), measured in Max 2025; only used to make the bar move evenly
	fn costBuild n faces tmpKind = (
		if tmpKind == #poly then (0.9 * n + 0.0005 * faces)
		else if tmpKind == #shape then (0.5 * n)
		else (0.12 * n + 0.00029 * faces)
	),
	fn costPoly faces = (0.00094 * faces),
	fn startRun = (
		cancelled = false
		busy = true
		t0 = timeStamp()
		totEst = 0
		tickW = 1.0
		if isKindOf progLog Array do progLog = #()
		lastUI = 0
		lastPump = timeStamp()
		pumpGap = 150
		allTemps = #()
		pendingNames = #()
		if pb != undefined do (pb.value = 0; pb.color = barColor 0)
		if lblPct != undefined do lblPct.text = "0%"
	),
	fn endRun = (
		busy = false
		if pb != undefined do (
			pb.value = if lastOutcome == #cling or lastOutcome == #freed then 100 else 0
			pb.color = barColor 1.0
		)
		if lblPct != undefined do lblPct.text = case lastOutcome of (
			#cling: "100%  done in " + fmtRun lastStats[5]
			#freed: "100%  done in " + fmtRun lastStats[5]
			#cancel: "Cancelled"
			#error: "Error"
			default: ""
		)
	),
	fn applyNames = (
		for p in pendingNames where isValidNode p[1] do p[1].name = p[2]
		pendingNames = #()
	),
	fn cleanup arr = (
		local alive = for t in arr where isValidNode t collect t
		if alive.count > 0 do (try (delete alive) catch())
	),
	-- first object's transform without scale/mirror: clean pivot for the result
	fn cleanTM o = (
		local tm = (normalize o.transform.rotation) as matrix3
		tm.row4 = o.transform.row4
		tm
	),
	fn beginQuiet = (
		max create mode
		disableSceneRedraw()
		try (suspendEditing()) catch()
	),
	fn endQuiet = (
		try (resumeEditing()) catch()
		enableSceneRedraw()
	),

	-- union-find root (path halving). par is shared by reference.
	fn ufFind par x = (
		while par[x] != x do (par[x] = par[par[x]]; x = par[x])
		x
	),
	-- top of the hierarchy: the group head for grouped objects, the top parent for linked ones
	fn groupRoot o = (
		local r = o
		while r.parent != undefined do r = r.parent
		r
	),

	-- ================= result finishing =================
	fn applyPivot n pv = (
		case pv of (
			#center: centerPivot n
			#bottom: n.pivot = [n.center.x, n.center.y, n.min.z]
			default: ()
		)
	),
	fn weldResult n d = (
		case classOf n of (
			Editable_Poly: (n.weldThreshold = d; polyop.weldVertsByThreshold n #all)
			Editable_Mesh: meshop.weldVertsByThreshold n #all d
			default: ()
		)
	),
	-- remove Multi/Sub slots no face uses; one used slot -> plain material.
	-- Only touches the result's own new material, never the originals' materials.
	fn cleanMaterial n = (
		local mm = n.material
		if classOf mm != MultiMaterial do return false
		local ids = mm.materialIDList
		local used = #()
		local covered = 0
		if classOf n == Editable_Poly then (
			local nf = polyop.getNumFaces n
			for i = 1 to mm.numsubs do (
				n.EditablePoly.selectByMaterial ids[i] clearCurrentSelection:true
				local c = (polyop.getFaceSelection n).numberSet
				if c > 0 do (append used i; covered += c)
			)
			polyop.setFaceSelection n #{}
			if covered != nf do return false   -- some faces use IDs with no slot: leave it alone
		) else (
			local m = n.mesh
			if m.numfaces > 2000000 do return false
			local present = #{}
			for f = 1 to m.numfaces do present[getFaceMatID m f] = true
			for id in present where (findItem ids id) == 0 do return false
			for i = 1 to mm.numsubs where present[ids[i]] do append used i
		)
		if used.count == mm.numsubs or used.count == 0 do return false
		if used.count == 1 then (
			if mm.materialList[used[1]] != undefined do n.material = mm.materialList[used[1]]
		) else (
			local nm = MultiMaterial numsubs:used.count name:mm.name
			for k = 1 to used.count do (
				nm.materialList[k] = mm.materialList[used[k]]
				nm.materialIDList[k] = ids[used[k]]
				nm.names[k] = mm.names[used[k]]
			)
			n.material = nm
		)
		true
	),

	-- ================= grouping =================
	fn keyFor o mode = (
		case mode of (
			#name:      "n" + toLower (nameBase o.name)
			#exactname: "x" + toLower (trimRight o.name)
			#material:  if o.material == undefined then "~none" else ("m" + (getHandleByAnim o.material) as string)
			#instance: (
				local inst = #()
				InstanceMgr.GetInstances o &inst
				local h = o.inode.handle
				for i in inst where i.inode.handle < h do h = i.inode.handle
				"i" + h as string
			)
			#layer:     "l" + o.layer.name
			#wirecolor: "w" + o.wirecolor as string
			#group:     "g" + (groupRoot o).inode.handle as string
			#similar: (
				-- same face + vertex count and same local size (rotation doesn't matter)
				local pc = try (getPolygonCount o) catch #(0, 0)
				local bb = try (nodeGetBoundingBox o o.transform) catch #([0,0,0], [0,0,0])
				local d = (bb[2] - bb[1])
				local s = o.scale
				local q = 0.01
				"s" + pc[1] as string + "_" + pc[2] as string + "_" + \
				((floor (abs (d.x * s.x) / q + 0.5)) as integer) as string + "_" + \
				((floor (abs (d.y * s.y) / q + 0.5)) as integer) as string + "_" + \
				((floor (abs (d.z * s.z) / q + 0.5)) as integer) as string
			)
			default:    "all"
		)
	),
	fn cmpPair a b = (
		if a[1] < b[1] then -1 else if a[1] > b[1] then 1 else (a[2] - b[2])
	),
	fn cmpFirst a b = (if a[1] < b[1] then -1 else if a[1] > b[1] then 1 else 0),
	-- Touching / Near: bounding boxes closer than d end up in one cluster.
	-- Sweep along X (sorted) so we only compare boxes that overlap in X: fast even for 10k objects.
	fn nearKeys vs d = (
		local n = vs.count
		local h = [d, d, d] * 0.5
		local bmin = for o in vs collect (o.min - h)
		local bmax = for o in vs collect (o.max + h)
		local par = for i = 1 to n collect i
		local order = for i = 1 to n collect #(bmin[i].x, i)
		qsort order cmpFirst
		local active = #()
		for p in order while not cancelled do (
			local i = p[2]
			local keep = #()
			for j in active where bmax[j].x >= bmin[i].x do (
				append keep j
				if bmax[j].y >= bmin[i].y and bmin[j].y <= bmax[i].y and bmax[j].z >= bmin[i].z and bmin[j].z <= bmax[i].z do (
					local a = ufFind par i, b = ufFind par j
					if a != b do par[b] = a
				)
			)
			append keep i
			active = keep
			keepAlive()
		)
		for i = 1 to n collect ("c" + (ufFind par i) as string)
	),
	-- returns #(groups, skippedCount)
	fn buildGroups nodes kind mode nearDist:1.0 = (
		local pairs = #(), skipped = 0
		local vs = #(), vi = #()
		for i = 1 to nodes.count do (
			local o = nodes[i]
			local ok = if kind == #shape then isShp o else isGeo o
			if ok then (append vs o; append vi i) else skipped += 1
		)
		local keys = if mode == #near then (nearKeys vs nearDist) else (for o in vs collect keyFor o mode)
		pairs = for k = 1 to vs.count collect #(keys[k], vi[k], vs[k])
		qsort pairs cmpPair
		local groups = #(), cur = undefined, curKey = undefined
		for p in pairs do (
			if p[1] != curKey do (cur = #(); append groups cur; curKey = p[1])
			append cur p[3]
		)
		#(groups, skipped)
	),

	-- ================= CLING engine =================
	fn makeTemp o tmpKind = (
		local t = undefined
		try (
			t = copy o
			if isGroupMember t do setGroupMember t false
			t.parent = undefined
			if tmpKind == #poly then (
				convertToPoly t
				if classOf t != Editable_Poly do (delete t; t = undefined)
			) else (
				convertToSplineShape t
				if classOf t != SplineShape and classOf t != Line do (delete t; t = undefined)
			)
		) catch (
			if t != undefined and isValidNode t do delete t
			t = undefined
		)
		t
	),
	fn attachPair a b tmpKind = (
		case tmpKind of (
			#mesh:  meshop.attach a b attachMat:#IDToMat condenseMat:true
			#poly:  polyop.attach a b
			#shape: addAndWeld a b weldNow
		)
	),
	-- pairwise tree attach: n objects -> log2(n) passes instead of one long chain
	fn treeAttach temps tmpKind done total = (
		local level = temps
		while level.count > 1 and not cancelled do (
			local nxt = #()
			for i = 1 to level.count by 2 while not cancelled do (
				if i < level.count do (
					attachPair level[i] level[i+1] tmpKind
					tick done total
				)
				append nxt level[i]
			)
			level = nxt
		)
		level[1]
	),
	-- TURBO mesh path: combine world-space TriMeshes in memory (no scene node per object),
	-- one chunk per material, then let Max merge the few chunks so Multi/Sub is built natively.
	fn meshGroup g done total tm = (
		local subs = (buildGroups g #geo #material)[1]
		local chunks = #()
		for sg in subs while not cancelled do (
			local ms = #()
			for o in sg while not cancelled do (
				local m = try (snapshotAsMesh o) catch (undefined)
				if m != undefined do append ms m
				tick done total
			)
			if not cancelled and ms.count > 0 do (
				local lvl = ms
				while lvl.count > 1 and not cancelled do (
					local nx = #()
					for i = 1 to lvl.count by 2 do (
						if i < lvl.count do (meshop.attach lvl[i] lvl[i+1]; tick done total)
						append nx lvl[i]
					)
					lvl = nx
				)
				if not cancelled do (
					-- assign the world-space mesh directly (meshop.attach into an empty node drops
					-- extra UV channels / vertex colours), then move the pivot like "Affect Pivot Only"
					local n = Editable_Mesh()
					append allTemps n
					n.mesh = lvl[1]
					local inv = inverse tm
					n.transform = tm
					n.objectOffsetPos = inv.translationpart
					n.objectOffsetRot = inv.rotationpart
					n.material = sg[1].material
					update n
					append chunks n
				)
			)
		)
		if cancelled or chunks.count == 0 then undefined else treeAttach chunks #mesh done total
	),
	-- split one group into chunks of about maxF faces, sorted along X so chunks stay compact
	fn splitByFaces g maxF = (
		local srt = for i = 1 to g.count collect #(g[i].center.x, i)
		qsort srt cmpFirst
		local pieces = #(), cur = #(), curF = 0
		for p in srt do (
			local o = g[p[2]]
			local f = try ((getPolygonCount o)[1]) catch 0
			if cur.count > 0 and curF + f > maxF do (append pieces cur; cur = #(); curF = 0)
			append cur o
			curF += f
		)
		if cur.count > 0 do append pieces cur
		pieces
	),
	fn resultName g mode custom = (
		if custom != "" then custom else case mode of (
			#name: nameBase g[1].name
			#group: (groupRoot g[1]).name
			default: g[1].name
		)
	),
	-- the whole plan for a Cling run:
	-- #(work groups, part numbers (0 = not split), singles, skipped, faces, result names)
	fn planGroups nodes kind mode opts = (
		nodes = for o in nodes where isValidNode o collect o   -- deleted objects in the list are skipped
		local gb = buildGroups nodes kind mode nearDist:opts.nearDist
		local work = #(), parts = #(), names = #(), singles = 0, faces = 0
		for g in gb[1] do (
			local pieces = if opts.maxFaces > 0 and kind != #shape and g.count > 1 then (splitByFaces g opts.maxFaces) else #(g)
			local real = for p in pieces where p.count > 1 collect p
			singles += pieces.count - real.count
			local nm = resultName g mode ""
			for k = 1 to real.count do (
				append work real[k]
				append parts (if real.count > 1 then k else 0)
				append names nm
				if kind != #shape do for o in real[k] do faces += (try ((getPolygonCount o)[1]) catch 0)
			)
		)
		#(work, parts, singles, gb[2], faces, names)
	),
	-- rough memory need vs free RAM: #(needBytes, freeBytes)
	fn memCheck faces out useUndo = (
		local per = if out == #poly then 500.0 else 220.0   -- measured in Max 2025 (+ margin)
		local need = faces * per * (if useUndo then 2.0 else 1.3)
		local free = try ((sysinfo.getSystemMemoryInfo())[3] as float) catch 0.0
		#(need, free)
	),
	fn fmtGB x = (formattedPrint (x / 1073741824.0) format:".1f") + " GB",
	-- ---------- saved settings (plugcfg\Clingy.ini) ----------
	fn prefFile = (getDir #plugcfg) + "\\Clingy.ini",
	fn setPref k v = try (setINISetting (prefFile()) "Clingy" k (v as string)) catch (),
	fn getPref k def = (
		local s = try (getINISetting (prefFile()) "Clingy" k) catch ("")
		if s == "" then def else case of (
			(s == "true"): true
			(s == "false"): false
			(s[1] == "["): (
				local a = filterString s "[], "
				if a.count == 2 and (a[1] as float) != undefined and (a[2] as float) != undefined then [a[1] as float, a[2] as float] else def
			)
			((findString s ".") == undefined and (s as integer) != undefined): s as integer
			((s as float) != undefined): s as float
			default: s
		)
	),
	-- objects whose Skin / Morpher / animation would be baked away by attaching
	fn riskyCount nodes = (
		local n = 0
		for o in nodes where isValidNode o do (
			local risky = try (o.isAnimated) catch (false)
			if not risky do for m in o.modifiers while not risky do (
				local c = classOf m
				if c == Skin or c == Skin_Wrap or c == Morpher or (c as string) == "Physique" do risky = true
			)
			if risky do n += 1
		)
		n
	),
	-- rough run time before starting (ms), same cost model as the progress bar
	fn estimateCling n faces kind opts = (
		local tk = if kind == #shape then #shape else (if opts.out == #poly and opts.exact then #poly else #mesh)
		local ms = costBuild n faces tk + 0.08 * n
		if opts.out == #poly and tk == #mesh do ms += costPoly faces
		if opts.useUndo do ms += 0.00007 * faces
		ms
	),
	fn estimateLetGo pieces faces = 1.4 * pieces + 0.002 * faces,
	-- "a few seconds", "about 40 s", "about 6 min"
	fn fmtEstimate ms = (
		local s = ms / 1000.0
		if s < 8 then "a few seconds"
		else if s < 60 then "about " + ((ceil (s / 5.0) * 5) as integer) as string + " s"
		else if s < 3600 then "about " + ((ceil (s / 60.0)) as integer) as string + " min"
		else "over an hour"
	),
	fn summarize nodes kind mode opts = (
		local pl = planGroups nodes kind mode opts
		local used = 0
		for g in pl[1] do used += g.count
		local s = (if kind == #shape then "Splines" else "Geometry") + ": " + used as string + " objects -> " + pl[1].count as string + " result(s)."
		if kind != #shape do s += "  ~" + pl[5] as string + " faces."
		if used > 0 do s += "\r\nTime: " + fmtEstimate (estimateCling used pl[5] kind opts) + "."
		if pl[4] > 0 do s += "\r\nSkipped " + pl[4] as string + " (wrong type)."
		if pl[3] > 0 do s += "\r\nLeft alone " + pl[3] as string + " (nothing to cling to)."
		local all = #()
		for g in pl[1] do join all g
		local rc = riskyCount all
		if rc > 0 do s += "\r\nNote: " + rc as string + " skinned / animated - that gets baked in."
		if kind != #shape do (
			local mc = memCheck pl[5] opts.out opts.useUndo
			if mc[2] > 0 and mc[1] > mc[2] * 0.8 do s += "\r\nHeavy! Needs ~" + (fmtGB mc[1]) + ", free " + (fmtGB mc[2]) + "."
		)
		s
	),
	-- ---------- preview colours ----------
	fn restoreColors = (
		with undo off (
			for p in previewSaved where isValidNode p[1] do p[1].wirecolor = p[2]
		)
		previewSaved = #()
		if previewShade != undefined do (try (displayColor.shaded = previewShade) catch(); previewShade = undefined)
		redrawViews()
	),
	fn previewColors nodes kind mode opts = (
		restoreColors()
		local pl = planGroups nodes kind mode opts
		local k = 0
		with undo off (
			for g in pl[1] do (
				k += 1
				local c = color 255 0 0
				c.h = mod (k * 97.0) 255.0
				c.s = 120
				c.v = 215
				for o in g do (append previewSaved #(o, o.wirecolor); o.wirecolor = c)
			)
		)
		if previewSaved.count > 0 do (
			previewShade = try (displayColor.shaded) catch (undefined)
			try (displayColor.shaded = #object) catch()
		)
		redrawViews()
		pl[1].count
	),

	fn run nodes kind mode opts = (
		restoreColors()
		startRun()
		weldNow = if opts.weld then opts.weldDist else -1
		local pl = planGroups nodes kind mode opts
		local work = pl[1], parts = pl[2], singles = pl[3], skipped = pl[4]
		if work.count == 0 do (
			lastOutcome = #nothing
			lastStats = #(0, 0, skipped, singles, 0)
			lastReport = "Nothing to cling to. Select 2+ " + (if kind == #shape then "splines" else "geometry objects") + " per group."
			endRun()
			return lastReport
		)
		local tmpKind = if kind == #shape then #shape else (if opts.out == #poly and opts.exact then #poly else #mesh)
		-- progress is weighted by estimated time per step (see costBuild), so the bar and the
		-- "time left" stay honest on huge meshes where the final poly conversion dominates
		local gFaces = for g in work collect (local f = 0; for o in g do f += (try ((getPolygonCount o)[1]) catch 0); f)
		local gBuild = #(), gPoly = #()
		local total = 0.0, allN = 0
		for gi = 1 to work.count do (
			local b = costBuild work[gi].count gFaces[gi] tmpKind
			local p = if opts.out == #poly and tmpKind == #mesh then costPoly gFaces[gi] else 0.0
			append gBuild b
			append gPoly p
			total += b + p + (if opts.useUndo then 0.00007 * gFaces[gi] else 0.0)
			allN += work[gi].count
		)
		total += 0.08 * allN   -- removing the originals at the end
		total = amax 1.0 total
		local done = #(0.0)
		local results = #(), finished = #(), roots = #()
		local err = undefined
		local oldEsc = escapeEnable
		escapeEnable = false
		beginQuiet()
		try (
			with undo "Clingy" opts.useUndo (
				-- all the scratch work happens with undo off; the undo step only records
				-- "final copies created + originals deleted", which Ctrl+Z reverses cleanly
				-- (Max's material-merging attach otherwise leaves nodes behind on undo)
				with undo off (
				for gi = 1 to work.count while not cancelled do (
					local g = work[gi]
					local root = if mode == #group then groupRoot g[1] else undefined
					local pvNode = if root != undefined and opts.pivot == #auto then root else g[1]
					local res = undefined
					tickW = gBuild[gi] / (amax 1 (g.count * 2 - 1))
					if tmpKind == #mesh then (
						res = meshGroup g done total (cleanTM pvNode)
					) else (
						-- Exact poly: attach same-material objects first (Max's poly attach is ~60x slower
						-- when it has to merge two different materials), then join the few material chunks
						local subs = if tmpKind == #poly then (buildGroups g #geo #material)[1] else #(g)
						local chunks = #()
						for sg in subs while not cancelled do (
							local temps = #()
							for o in sg while not cancelled do (
								local t = makeTemp o tmpKind
								if t != undefined do (append temps t; append allTemps t)
								tick done total
							)
							if not cancelled and temps.count > 0 do append chunks (treeAttach temps tmpKind done total)
						)
						if not cancelled and chunks.count > 0 do (
							res = if chunks.count == 1 then chunks[1] else treeAttach chunks tmpKind done total
							if root != undefined and opts.pivot == #auto do res.pivot = root.pivot
						)
					)
					if not cancelled and res != undefined do (
						if opts.out == #poly and tmpKind == #mesh do (
							-- one long blocking call on huge meshes: say what's happening before it starts
							if gPoly[gi] > 1500 do note "making poly..."
							convertToPoly res
						)
						advance done total gPoly[gi]
						if opts.weld and tmpKind != #shape do weldResult res opts.weldDist
						if opts.cleanMat and tmpKind != #shape do cleanMaterial res
						applyPivot res opts.pivot
						local nm = pl[6][gi]
						if parts[gi] > 0 do nm += "_part" + parts[gi] as string
						append pendingNames #(res, nm)
						g[1].layer.addNode res
						res.wirecolor = g[1].wirecolor
						append results res
						append finished g
						if root != undefined do appendIfUnique roots root
					)
				)
				)   -- end undo off
				if not cancelled and opts.useUndo do (
					for i = 1 to results.count do (
						local scratch = results[i]
						local fin = copy scratch      -- recorded in the undo step
						fin.wirecolor = scratch.wirecolor   -- a copy gets Max's next object colour
						scratch.layer.addNode fin           -- ...and lands on the current layer
						append allTemps fin
						for p in pendingNames where p[1] == scratch do p[1] = fin
						with undo off delete scratch
						results[i] = fin
						advance done total (0.00007 * (try ((getPolygonCount fin)[1]) catch 0))
					)
				)
				if cancelled then (
					cleanup allTemps
					results = #()
				) else (
					local orig = #()
					for g in finished do for o in g where isValidNode o do append orig o
					if opts.keep then hide orig else delete orig   -- batch: ~5x faster than one by one
					-- empty group heads / dummies left behind by Group mode
					if not opts.keep do (
						local empty = for r in roots where isValidNode r and r.children.count == 0 and (superclassOf r == Helper) collect r
						if empty.count > 0 do delete empty
					)
					if opts.name != "" do (   -- custom name: Name, or Name_001, Name_002... for several results
						for i = 1 to pendingNames.count do
							pendingNames[i][2] = if pendingNames.count == 1 then opts.name else (opts.name + "_" + (formattedPrint i format:"03d"))
					)
					applyNames()
					if results.count > 0 do select results   -- inside the undo record (see Let Go)
				)
			)
		) catch (
			err = getCurrentException()
			cleanup allTemps
			results = #()
		)
		gc light:true
		endQuiet()
		escapeEnable = oldEsc
		if results.count == 0 do clearSelection()
		redrawViews()
		local secs = (timeStamp() - t0) / 1000.0
		local used = 0
		for g in finished do used += g.count
		lastStats = #(used, results.count, skipped, singles, secs)
		lastOutcome = case of (
			(err != undefined): #error
			cancelled: #cancel
			default: #cling
		)
		lastReport = case lastOutcome of (
			#error: "Nothing changed. Error:\r\n" + err
			#cancel: "Cancelled. Your scene is untouched."
			default: (
				local s = "Clung " + used as string + " objects into " + results.count as string + " in " + fmtRun secs + "."
				if skipped > 0 do s += "\r\nSkipped " + skipped as string + " (wrong type)."
				if singles > 0 do s += "\r\nLeft alone " + singles as string + " (nothing to cling to)."
				s
			)
		)
		endRun()
		lastReport
	),

	-- ================= LET GO engine (explode) =================
	-- elements = faces connected through shared vertices. One linear pass (Max's own
	-- getElementsUsingFace scans the whole mesh per call: quadratic on big explodes).
	fn elementPieces m = (
		local nv = m.numverts, nf = m.numfaces
		local par = for i = 1 to nv collect i
		local fv = for f = 1 to nf collect (getFace m f)
		for f = 1 to nf while not cancelled do (
			local v = fv[f]
			local a = ufFind par (v.x as integer)
			local b = ufFind par (v.y as integer)
			if a != b do (par[b] = a; b = a)
			local c = ufFind par (v.z as integer)
			if c != b do par[c] = b
			if mod f 4000 == 0 do keepAlive()
		)
		local pieceOf = for i = 1 to nv collect 0
		local pieces = #()
		for f = 1 to nf do (
			local r = ufFind par (fv[f].x as integer)
			local k = pieceOf[r]
			if k == 0 do (append pieces #(); k = pieces.count; pieceOf[r] = k)
			append pieces[k] f
		)
		pieces
	),
	-- face sets of one world mesh: #(pieces bitarrays, matIDs or undefined)
	-- polyNode: optional Editable_Poly whose triangulation produced m (for #face)
	fn geoPieces m mode polyNode:undefined = (
		local pieces = #(), ids = undefined
		local nf = m.numfaces
		case mode of (
			#matid: (
				ids = #()
				for f = 1 to nf do (
					local id = getFaceMatID m f
					local k = findItem ids id
					if k == 0 do (append ids id; append pieces #{}; k = ids.count)
					pieces[k][f] = true
				)
			)
			#element: pieces = elementPieces m
			#face: (
				-- each polygon of N sides becomes N-2 consecutive triangles in the mesh
				local ok = false
				if polyNode != undefined do (
					local idx = 1
					for pf = 1 to polyop.getNumFaces polyNode do (
						local n = (polyop.getFaceDeg polyNode pf) - 2
						if n > 0 do (append pieces (for i = idx to idx + n - 1 collect i); idx += n)
					)
					ok = (idx - 1 == nf)
				)
				if not ok do (   -- fallback: ask Max (slower)
					pieces = #()
					local remaining = #{1..nf}
					while not remaining.isEmpty and not cancelled do (
						local f = 0
						for i in remaining while f == 0 do f = i
						local e = meshop.getPolysUsingFace m #{f} ignoreVisEdges:false threshhold:180.0
						append pieces (e as array)
						remaining -= e
					)
				)
			)
		)
		#(pieces, ids)
	),
	fn subMatFor mat id = (
		if classOf mat != MultiMaterial do return undefined
		local k = findItem mat.materialIDList id
		if k == 0 then undefined else mat.materialList[k]
	),
	-- world mesh + face sets for one object: #(mesh, pieces, ids)
	fn piecesFor o mode = (
		local wm = undefined, pn = undefined
		try (
			if mode == #face then (
				pn = copy o
				if isGroupMember pn do setGroupMember pn false
				pn.parent = undefined
				convertToPoly pn
				if classOf pn != Editable_Poly do (delete pn; pn = undefined)
				wm = snapshotAsMesh (if pn != undefined then pn else o)
			) else wm = snapshotAsMesh o
		) catch (wm = undefined)
		local res = if wm == undefined then #(undefined, #(), undefined) else (
			local pr = geoPieces wm mode polyNode:pn
			#(wm, pr[1], pr[2])
		)
		if pn != undefined and isValidNode pn do delete pn
		res
	),
	-- every detach walks the whole source mesh, so 10k detaches from one big mesh is n*F work.
	-- Two levels instead: cut ~sqrt(n) chunks first, then detach the pieces from the small chunks.
	fn chunkedDetach wm pieces mode si sn = (
		local out = #()
		local np = pieces.count
		if np < 200 or mode == #matid then (
			for k = 1 to np while not cancelled do (
				append out (meshop.detachFaces wm (pieces[k] as bitarray) delete:false asMesh:true)
				progress ((si - 1 + 0.2 + 0.25 * k / np) / sn)
			)
		) else (
			local per = (sqrt np) as integer
			local k = 1
			while k <= np and not cancelled do (
				local kEnd = amin np (k + per - 1)
				local ua = #()
				for j = k to kEnd do join ua pieces[j]
				local u = ua as bitarray
				ua = undefined
				local cm = meshop.detachFaces wm u delete:false asMesh:true
				local sub = #()
				if mode == #face then (
					-- polygon pieces are consecutive triangle ranges: just shift them
					local s = pieces[k][1] - 1
					for j = k to kEnd do (
						local a = pieces[j]
						append sub #{(a[1] - s)..(a[a.count] - s)}
					)
				) else sub = elementPieces cm
				if sub.count == 1 then append out cm
				else for p in sub while not cancelled do append out (meshop.detachFaces cm (p as bitarray) delete:false asMesh:true)
				progress ((si - 1 + 0.2 + 0.25 * kEnd / np) / sn)
				k = kEnd + 1
			)
		)
		out
	),
	fn explodeGeo o mode opts si sn = (
		local made = #()
		-- time shares per object (measured): find pieces ~20%, cut them ~25%, build objects ~55%
		if (try ((getPolygonCount o)[1]) catch 0) > 200000 do note "finding pieces..."
		local pr = piecesFor o mode
		local wm = pr[1], ids = pr[3]
		progress ((si - 1 + 0.2) / sn)
		if wm == undefined or pr[2].count < 2 or cancelled do return made
		local meshes = chunkedDetach wm pr[2] mode si sn
		if meshes.count < 2 or cancelled do return made
		local np = meshes.count
		for k = 1 to np while not cancelled do (
			local pm = meshes[k]
			local n = Editable_Mesh()
			append allTemps n
			append made n
			n.mesh = pm
			local sub = if ids != undefined then subMatFor o.material ids[k] else undefined
			n.material = if sub != undefined then sub else o.material
			n.wirecolor = o.wirecolor
			o.layer.addNode n
			append pendingNames #(n, (if opts.matName and sub != undefined then (o.name + "_" + sub.name) else (o.name + "_" + (formattedPrint k format:"03d"))))
			if opts.out == #poly do convertToPoly n
			if opts.pivot == #original then n.pivot = o.pivot else applyPivot n opts.pivot
			progress ((si - 1 + 0.45 + 0.55 * k / np) / sn)
		)
		made
	),
	fn copySpline src s dst segK = (
		local ns = addNewSpline dst
		local nk = numKnots src s
		local nsg = numSegments src s   -- open splines have one segment less than knots
		if segK == 0 then (
			for k = 1 to nk do
				addKnot dst ns (getKnotType src s k) (if k <= nsg then getSegmentType src s k else #curve) (getKnotPoint src s k) (getInVec src s k) (getOutVec src s k)
			if isClosed src s do close dst ns
		) else (
			local k2 = if segK == nk then 1 else segK + 1
			local st = getSegmentType src s segK
			local p1 = getKnotPoint src s segK, p2 = getKnotPoint src s k2
			addKnot dst ns #bezierCorner st p1 p1 (getOutVec src s segK)
			addKnot dst ns #bezierCorner st p2 (getInVec src s k2) p2
		)
		updateShape dst
	),
	fn explodeShape o mode opts si sn = (
		local made = #()
		local t = makeTemp o #shape
		if t == undefined do return made
		append allTemps t
		local ns = numSplines t
		local jobs = #()   -- #(splineIndex, segmentIndex or 0)
		for s = 1 to ns do (
			if mode == #segment then (for k = 1 to (numSegments t s) do append jobs #(s, k))
			else append jobs #(s, 0)
		)
		if jobs.count >= 2 and not cancelled do (
			local tpl = copy t
			append allTemps tpl
			for s = ns to 1 by -1 do deleteSpline tpl s
			for j = 1 to jobs.count while not cancelled do (
				local n = copy tpl
				append allTemps n
				append made n
				copySpline t jobs[j][1] n jobs[j][2]
				n.wirecolor = o.wirecolor
				o.layer.addNode n
				append pendingNames #(n, o.name + "_" + (formattedPrint j format:"03d"))
				if opts.pivot == #original then n.pivot = o.pivot else applyPivot n opts.pivot
				progress ((si - 1 + j as float / jobs.count) / sn)
			)
			delete tpl
		)
		delete t
		made
	),
	fn explodeCount nodes kind mode = (
		local pieces = 0
		for o in nodes where isValidNode o and (if kind == #shape then isShp o else isGeo o) do (
			local c = try (
				if kind == #shape then (
					if mode == #segment then (local n = 0; for s = 1 to numSplines o do n += numSegments o s; n) else numSplines o
				) else (piecesFor o mode)[2].count
			) catch 0   -- primitives (Circle...) can't be counted without a copy; they are small anyway
			if c > 1 do pieces += c
		)
		pieces
	),
	fn explodeSummary nodes kind mode = (
		nodes = for o in nodes where isValidNode o collect o   -- deleted objects in the list are skipped
		local srcs = for o in nodes where (if kind == #shape then isShp o else isGeo o) collect o
		local pieces = 0, objs = 0
		for o in srcs do (
			local c = 0
			if kind == #shape then (
				local t = copy o
				convertToSplineShape t
				if mode == #segment then (for s = 1 to numSplines t do c += numSegments t s) else c = numSplines t
				delete t
			) else (
				c = (piecesFor o mode)[2].count
			)
			if c > 1 do (pieces += c; objs += 1)
		)
		local faces = 0
		for o in srcs where kind != #shape do faces += (try ((getPolygonCount o)[1]) catch 0)
		local s = objs as string + " object(s) -> " + pieces as string + " pieces."
		if pieces > 1 do s += "\r\nTime: " + fmtEstimate (estimateLetGo pieces faces) + "."
		if pieces > 10000 do s += "\r\nThat's a lot! Consider turning undo off."
		if nodes.count - srcs.count > 0 do s += "\r\nSkipped " + (nodes.count - srcs.count) as string + " (wrong type)."
		s
	),
	fn explode nodes kind mode opts = (
		nodes = for o in nodes where isValidNode o collect o   -- deleted objects in the list are skipped
		startRun()
		local srcs = for o in nodes where (if kind == #shape then isShp o else isGeo o) collect o
		local skipped = nodes.count - srcs.count
		local results = #(), finished = #(), singles = 0
		local err = undefined
		if srcs.count == 0 do (
			lastOutcome = #nothing
			lastStats = #(0, 0, skipped, 0, 0)
			lastReport = "Nothing to let go. Select " + (if kind == #shape then "splines" else "geometry") + " first."
			endRun()
			return lastReport
		)
		local oldEsc = escapeEnable
		escapeEnable = false
		clearSelection()
		beginQuiet()
		try (
			with undo "Clingy Let Go" opts.useUndo (
				for si = 1 to srcs.count while not cancelled do (
					local o = srcs[si]
					local made = if kind == #shape then explodeShape o mode opts si srcs.count else explodeGeo o mode opts si srcs.count
					if made.count > 1 then (join results made; append finished o) else singles += 1
					progress (si as float / srcs.count)
				)
				if cancelled then (
					cleanup allTemps
					results = #()
				) else (
					if opts.keep then hide finished else delete finished
					applyNames()
					-- select inside the undo record, so Ctrl+Z also drops the selection (else Max keeps
					-- thousands of removed pieces "selected" and gets very slow afterwards)
					if results.count > 0 and results.count <= 20000 do select results
				)
			)
		) catch (
			err = getCurrentException()
			cleanup allTemps
			results = #()
		)
		gc light:true
		endQuiet()
		escapeEnable = oldEsc
		-- (results selected inside the undo block above)
		redrawViews()
		local secs = (timeStamp() - t0) / 1000.0
		lastStats = #(finished.count, results.count, skipped, singles, secs)
		lastOutcome = case of (
			(err != undefined): #error
			cancelled: #cancel
			(results.count == 0): #nothing
			default: #freed
		)
		lastReport = case lastOutcome of (
			#error: "Nothing changed. Error:\r\n" + err
			#cancel: "Cancelled. Your scene is untouched."
			#nothing: "Nothing to let go: every object is already one piece."
			default: (
				local s = "Let go " + finished.count as string + " object(s) into " + results.count as string + " pieces in " + fmtRun secs + "."
				if skipped > 0 do s += "\r\nSkipped " + skipped as string + " (wrong type)."
				if singles > 0 do s += "\r\nLeft alone " + singles as string + " (already one piece)."
				s
			)
		)
		endRun()
		lastReport
	)
)

Clingy = ClingyStruct()

-- "Cling again": runs on the selection with the last saved Cling settings, no dialog. For a hotkey.
fn ClingyAgain = (
	if Clingy.busy do return false
	local G = Clingy.getPref
	local kind = if (G "kind" 1) == 2 then #shape else #geometry
	local sel = selection as array
	if sel.count < 2 do (messageBox "Clingy: select 2 or more objects first." title:"Clingy"; return false)
	local o = ClingyOpts()
	local modeStr = G "clingMode" "all"
	local mode = if isKindOf modeStr String then modeStr as name else #all
	o.out = if kind == #shape then #spline else (if (G "out" 1) == 2 then #mesh else #poly)
	o.exact = (G "exact" false) == true
	local pv = G "pivot" 1
	o.pivot = if isKindOf pv Integer and pv >= 1 and pv <= 3 then #(#auto, #center, #bottom)[pv] else #auto
	o.weld = (G "weld" false) == true
	local wd = G "weldDist" 0.01
	if isKindOf wd Number do o.weldDist = wd
	o.cleanMat = (G "clean" true) != false
	local sf = G "splitFaces" 1000000
	o.maxFaces = if (G "split" false) == true and isKindOf sf Number then sf else 0
	local gap = G "gap" 1.0
	if isKindOf gap Number do o.nearDist = gap
	o.keep = (G "keep" false) == true
	o.useUndo = (G "undo" true) != false
	local rc = Clingy.riskyCount sel
	if rc > 0 and not (queryBox (rc as string + " object(s) have Skin, Morpher or animation.\nAttaching bakes that in.\n\nCling anyway?") title:"Clingy") do return false
	if kind != #shape do (
		local pl = Clingy.planGroups sel kind mode o
		local mc = Clingy.memCheck pl[5] o.out o.useUndo
		if mc[2] > 0 and mc[1] > mc[2] * 0.8 and not (queryBox ("This is heavy: about " + Clingy.fmtGB mc[1] + " of memory, " + Clingy.fmtGB mc[2] + " free.\nContinue with Undo off?") title:"Clingy") do return false
		if mc[2] > 0 and mc[1] > mc[2] * 0.8 do o.useUndo = false
	)
	local r = Clingy.run sel kind mode o
	if ClingyUI != undefined and ClingyUI.open then (try (ClingyUI.say r) catch()) else displayTempPrompt r 6000
	r
)


rollout ClingyUI "Clingy - More Than Quick Attach" width:260 height:580
(
	local geoGroups = #("Nothing (all in one)", "Name (ignore numbers)", "Exact name", "Group / Hierarchy", "Touching / Near", "Similar shape", "Material", "Instance", "Layer", "Wirecolor")
	local geoKeys   = #(#all, #name, #exactname, #group, #near, #similar, #material, #instance, #layer, #wirecolor)
	local shpGroups = #("Nothing (all in one)", "Name (ignore numbers)", "Exact name", "Group / Hierarchy", "Touching / Near", "Layer", "Wirecolor")
	local shpKeys   = #(#all, #name, #exactname, #group, #near, #layer, #wirecolor)
	local geoEx     = #("Element", "Material ID", "Face (polygon)")
	local geoExKeys = #(#element, #matid, #face)
	local shpEx     = #("Spline", "Segment")
	local shpExKeys = #(#spline, #segment)
	local clingCtrls = #(), letCtrls = #()
	local isCling = true
	local tips = undefined
	local fresh = true   -- welcome text still showing (no run yet)
	-- Graphite + soft teal: calm greys, one accent
	local cBg = #(43, 43, 46), cPanel = #(35, 35, 38), cTab = #(56, 56, 60), cTabOff = #(48, 48, 52)
	local cText = #(214, 214, 214), cMuted = #(142, 142, 147)
	local cAccent = #(79, 168, 158), cGo = #(62, 140, 132), cGo2 = #(53, 122, 115), cDim = #(53, 96, 92)
	local cOk = #(127, 184, 154), cWarn = #(201, 166, 107), cErr = #(201, 122, 114), cJoke = #(150, 150, 156)
	local cStop = #(181, 86, 79)

	dotNetControl pbBanner "System.Windows.Forms.PictureBox" pos:[0,0] width:260 height:48
	dotNetControl btnTabCling "System.Windows.Forms.Button" pos:[10,56] width:118 height:28
	dotNetControl btnTabLet "System.Windows.Forms.Button" pos:[132,56] width:118 height:28
	radiobuttons rdoKind labels:#("Geometry", "Splines") pos:[64,92] columns:2 tooltip:"What to work on: meshes / polys, or splines"

	-- ---------- CLING tab ----------
	dropdownList ddlGroup "Group by" pos:[10,112] width:240 height:14 items:geoGroups tooltip:"Which objects end up together. Nothing = everything becomes one object"
	dropdownList ddlOut "Output" pos:[10,154] width:116 items:#("Editable Poly", "Editable Mesh")
	dropdownList ddlPivot "Pivot" pos:[134,154] width:116 items:#("First obj / Group", "Center", "Bottom center") tooltip:"Where the result's pivot goes. First obj / Group = keep the first object's (or the group's) pivot"
	checkbox chkExact "Exact poly (slower)" pos:[10,198] tooltip:"Keeps every edge exactly as it is. The default fast mode rebuilds polygons from the mesh."
	spinner spnNear "Gap" pos:[160,198] width:90 range:[0, 1e7, 1.0] type:#worldunits enabled:false tooltip:"Touching / Near: objects closer than this end up together"
	dotNetControl lblPick "System.Windows.Forms.Label" pos:[10,220] width:240 height:16
	edittext edtFilter "Name filter" pos:[10,238] width:240 tooltip:"Only objects whose name contains this. Wildcards * ? work. Blank = all."
	radiobuttons rdoScope labels:#("Selection", "Visible scene") pos:[12,261] columns:2 tooltip:"Work on the selection, or on every visible object (handy with the name filter)"
	dotNetControl lblOpt "System.Windows.Forms.Label" pos:[10,282] width:240 height:16
	edittext edtName "Result name" pos:[10,300] width:240 tooltip:"Blank = first object's name (or the shared / group name)"
	checkbox chkWeld "Weld" pos:[10,324] tooltip:"Weld open-edge vertices closer than this after attaching"
	spinner spnWeld "" pos:[58,324] width:66 range:[0, 1e6, 0.01] type:#worldunits enabled:false
	checkbox chkClean "Clean materials" pos:[140,324] checked:true tooltip:"Drop Multi/Sub slots nobody uses; one slot left = plain material"
	checkbox chkSplit "Split at faces" pos:[10,346] tooltip:"Keep each result under this many faces (game engines, heavy scenes)"
	spinner spnSplit "" pos:[104,346] width:96 range:[1000, 1e9, 1000000] type:#integer enabled:false
	checkbox chkKeep "Keep originals (hidden)" pos:[10,368] tooltip:"Hide the originals instead of deleting them"
	dotNetControl btnCheck "System.Windows.Forms.Button" pos:[10,392] width:76 height:36
	dotNetControl btnGo "System.Windows.Forms.Button" pos:[92,392] width:158 height:36

	-- ---------- LET GO tab ----------
	dropdownList ddlEx "Explode by" pos:[10,112] width:240 items:geoEx tooltip:"How to split each object into pieces"
	dropdownList ddlExOut "Output" pos:[10,154] width:116 items:#("Editable Poly", "Editable Mesh")
	dropdownList ddlExPivot "Pivot" pos:[134,154] width:116 items:#("Center", "Bottom center", "Original") tooltip:"Pivot of each piece. Original = same pivot as the source object"
	dotNetControl lblExOpt "System.Windows.Forms.Label" pos:[10,200] width:240 height:16
	checkbox chkExKeep "Keep originals (hidden)" pos:[10,220] tooltip:"Hide the source objects instead of deleting them"
	checkbox chkExMat "Name pieces by material" pos:[10,240] tooltip:"Material ID mode: name and material from the Multi/Sub"
	dotNetControl btnExCheck "System.Windows.Forms.Button" pos:[10,264] width:76 height:36
	dotNetControl btnExGo "System.Windows.Forms.Button" pos:[92,264] width:158 height:36

	-- ---------- shared (moved per tab by placeShared) ----------
	progressBar pb pos:[10,436] width:240 height:8 color:(color 79 168 158)
	label lblPct "" pos:[10,451] width:160
	dotNetControl btnCancel "System.Windows.Forms.Button" pos:[180,448] width:70 height:22
	dotNetControl lblStatus "System.Windows.Forms.Label" pos:[10,476] width:240 height:52
	dotNetControl lblJoke "System.Windows.Forms.Label" pos:[10,528] width:240 height:26
	checkbox chkJokes "Jokes" pos:[10,558] checked:true tooltip:"A little 3D humour after each run"
	checkbox chkUndo "Undo" pos:[60,558] checked:true tooltip:"Turn off for huge jobs to save memory"
	checkbox chkDock "Dock" pos:[108,558] checked:false tooltip:"Dock the Clingy panel at the side of Max (untick to float it again)"
	dotNetControl lblFoot "System.Windows.Forms.Label" pos:[158,559] width:92 height:16

	-- ================= look =================
	fn dnCol a alpha:255 = (dotNetClass "System.Drawing.Color").FromArgb alpha a[1] a[2] a[3]
	fn dnFont nm sz style:#regular = (
		local fs = dotNetClass "System.Drawing.FontStyle"
		local st = case style of (#bold: fs.Bold; #italic: fs.Italic; default: fs.Regular)
		dotNetObject "System.Drawing.Font" nm (sz as float) st
	)
	fn lighten a d:16 = #(amax 0 (amin 255 (a[1] + d)), amax 0 (amin 255 (a[2] + d)), amax 0 (amin 255 (a[3] + d)))
	fn styleBtn b txt bg size:9.0 fg:#(240, 240, 240) border: = (
		b.text = txt
		b.FlatStyle = (dotNetClass "System.Windows.Forms.FlatStyle").Flat
		if border == unsupplied then b.FlatAppearance.BorderSize = 0 else (
			b.FlatAppearance.BorderSize = 1
			b.FlatAppearance.BorderColor = dnCol border
		)
		b.BackColor = dnCol bg
		b.ForeColor = dnCol fg
		b.FlatAppearance.MouseOverBackColor = dnCol (lighten bg)
		b.FlatAppearance.MouseDownBackColor = dnCol (lighten bg d:-12)
		b.Font = dnFont "Segoe UI Semibold" size
		b.Cursor = (dotNetClass "System.Windows.Forms.Cursors").Hand
		b.UseVisualStyleBackColor = false
	)
	fn styleHeader l txt = (
		l.text = txt
		l.BackColor = dnCol cBg
		l.ForeColor = dnCol cAccent
		l.Font = dnFont "Segoe UI Semibold" 8
	)
	fn drawBanner = (
		local w = 260, h = 48
		local bmp = dotNetObject "System.Drawing.Bitmap" w h
		local g = (dotNetClass "System.Drawing.Graphics").FromImage bmp
		g.SmoothingMode = (dotNetClass "System.Drawing.Drawing2D.SmoothingMode").AntiAlias
		g.TextRenderingHint = (dotNetClass "System.Drawing.Text.TextRenderingHint").ClearTypeGridFit
		g.Clear (dnCol cPanel)
		-- two linked rings: the only bit of "logo", in the accent colour
		local ring = dotNetObject "System.Drawing.Pen" (dnCol cAccent) 2.2
		g.DrawEllipse ring 11 13 15 15
		g.DrawEllipse ring 20 13 15 15
		local fg = dotNetObject "System.Drawing.SolidBrush" (dnCol #(232, 232, 232))
		local mute = dotNetObject "System.Drawing.SolidBrush" (dnCol cMuted)
		g.DrawString "CLINGY" (dnFont "Segoe UI Semibold" 14) fg 40.0 3.0
		g.DrawString "More Than Quick Attach" (dnFont "Segoe UI" 8) mute 42.0 26.0
		local sf = dotNetObject "System.Drawing.StringFormat"
		sf.Alignment = (dotNetClass "System.Drawing.StringAlignment").Far
		g.DrawString ("v" + Clingy.version) (dnFont "Segoe UI" 7.5) mute (dotNetObject "System.Drawing.RectangleF" 0 4 252 14) sf
		g.DrawString "by Rishabh Gupta" (dnFont "Segoe UI" 7.5 style:#italic) mute (dotNetObject "System.Drawing.RectangleF" 0 17 252 14) sf
		local line = dotNetObject "System.Drawing.SolidBrush" (dnCol cAccent)
		g.FillRectangle line 0 (h - 2) w 2
		g.Dispose()
		pbBanner.Image = bmp
	)
	fn setStatus txt col joke:"" = (
		fresh = false
		lblStatus.ForeColor = dnCol col
		lblStatus.Text = txt
		lblJoke.Text = joke
		lblStatus.Refresh()
		lblJoke.Refresh()
	)
	fn say txt = (
		fresh = false
		local col = case Clingy.lastOutcome of (
			#cling: cOk
			#freed: cOk
			#cancel: cWarn
			#error: cErr
			default: cText
		)
		setStatus txt col joke:(Clingy.joke Clingy.lastOutcome)
	)

	-- ================= behaviour =================
	fn curKind = if rdoKind.state == 1 then #geometry else #shape
	fn clingMode = if rdoKind.state == 1 then geoKeys[ddlGroup.selection] else shpKeys[ddlGroup.selection]
	fn letMode = if rdoKind.state == 1 then geoExKeys[ddlEx.selection] else shpExKeys[ddlEx.selection]
	-- the shared bottom block sits right under whichever tab is showing: no empty gap
	fn placeShared y0 = (
		pb.pos = [10, y0]
		lblPct.pos = [10, y0 + 15]
		btnCancel.pos = [180, y0 + 12]
		lblStatus.pos = [10, y0 + 40]
		lblJoke.pos = [10, y0 + 92]
		chkJokes.pos = [10, y0 + 122]
		chkUndo.pos = [60, y0 + 122]
		chkDock.pos = [108, y0 + 122]
		lblFoot.pos = [158, y0 + 123]
		try (ClingyUI.height = y0 + 144) catch()
	)
	fn showTab cling = (
		isCling = cling
		if cling then (
			styleBtn btnTabCling "Cling  (attach)" cTab border:cAccent
			styleBtn btnTabLet "Let Go  (explode)" cTabOff fg:cMuted
		) else (
			styleBtn btnTabCling "Cling  (attach)" cTabOff fg:cMuted
			styleBtn btnTabLet "Let Go  (explode)" cTab border:cAccent
		)
		for c in clingCtrls do c.visible = cling
		for c in letCtrls do c.visible = not cling
		placeShared (if cling then 436 else 308)
		if fresh do (
			if cling then setStatus "Select objects (or type a name filter), pick a rule, hit Cling!" cText joke:"Your objects won't let go."
			else setStatus "Select objects, pick how to split them, hit Let Go!" cText joke:"Sometimes you have to let go."
			fresh = true
		)
	)
	fn refreshKind = (
		if rdoKind.state == 1 then (
			ddlGroup.items = geoGroups
			ddlOut.items = #("Editable Poly", "Editable Mesh")
			ddlEx.items = geoEx
			ddlExOut.items = #("Editable Poly", "Editable Mesh")
		) else (
			ddlGroup.items = shpGroups
			ddlOut.items = #("Editable Spline")
			ddlEx.items = shpEx
			ddlExOut.items = #("Editable Spline")
		)
		ddlGroup.selection = 1; ddlOut.selection = 1; ddlEx.selection = 1; ddlExOut.selection = 1
		local geo = rdoKind.state == 1
		chkExact.enabled = geo
		chkClean.enabled = geo
		chkSplit.enabled = geo
		spnSplit.enabled = geo and chkSplit.checked
		chkExMat.enabled = false
		spnNear.enabled = false
	)
	fn syncEnabled = (
		local geo = rdoKind.state == 1
		spnNear.enabled = (clingMode() == #near)
		chkExact.enabled = geo and ddlOut.selection == 1
		chkClean.enabled = geo
		chkSplit.enabled = geo
		spnSplit.enabled = geo and chkSplit.checked
		spnWeld.enabled = chkWeld.checked
		chkExMat.enabled = geo and ddlEx.selection == 2
	)
	fn gatherNodes = (
		local src = if rdoScope.state == 1 then (selection as array) else (for o in objects where not o.isHiddenInVpt collect o)
		local f = trimRight (trimLeft edtFilter.text)
		if f != "" do (
			if (findString f "*") == undefined and (findString f "?") == undefined do f = "*" + f + "*"
			src = for o in src where matchPattern o.name pattern:f ignoreCase:true collect o
		)
		src
	)
	fn clingOpts = (
		local o = ClingyOpts()
		o.out = if rdoKind.state == 2 then #spline else (if ddlOut.selection == 1 then #poly else #mesh)
		o.exact = chkExact.checked and chkExact.enabled
		o.name = edtName.text
		o.keep = chkKeep.checked
		o.useUndo = chkUndo.checked
		o.pivot = #(#auto, #center, #bottom)[ddlPivot.selection]
		o.weld = chkWeld.checked
		o.weldDist = spnWeld.value
		o.cleanMat = chkClean.checked and chkClean.enabled
		o.maxFaces = if chkSplit.checked and chkSplit.enabled then spnSplit.value else 0
		o.nearDist = spnNear.value
		o
	)
	fn letOpts = (
		local o = ClingyOpts()
		o.out = if rdoKind.state == 2 then #spline else (if ddlExOut.selection == 1 then #poly else #mesh)
		o.pivot = #(#center, #bottom, #original)[ddlExPivot.selection]
		o.keep = chkExKeep.checked
		o.matName = chkExMat.checked and chkExMat.enabled
		o.useUndo = chkUndo.checked
		o
	)
	fn setPreviewBtn isOn = (
		styleBtn btnCheck (if isOn then "Restore" else "Check") (if isOn then cDim else cTab)
	)
	fn setBusy b = (
		btnCancel.enabled = b
		btnCancel.BackColor = dnCol (if b then cStop else cTabOff)
		btnCancel.ForeColor = dnCol (if b then #(245, 245, 245) else cMuted)
		btnCancel.Cursor = if b then (dotNetClass "System.Windows.Forms.Cursors").Hand else (dotNetClass "System.Windows.Forms.Cursors").Default
		btnCancel.Refresh()
	)

	-- ================= saved settings =================
	fn saveSettings = (
		local P = Clingy.setPref
		P "tab" (if isCling then "cling" else "letgo")
		P "kind" rdoKind.state
		P "group" ddlGroup.selection
		P "clingMode" (clingMode())
		P "out" ddlOut.selection
		P "pivot" ddlPivot.selection
		P "exact" chkExact.checked
		P "gap" spnNear.value
		P "scope" rdoScope.state
		P "weld" chkWeld.checked
		P "weldDist" spnWeld.value
		P "clean" chkClean.checked
		P "split" chkSplit.checked
		P "splitFaces" spnSplit.value
		P "keep" chkKeep.checked
		P "ex" ddlEx.selection
		P "exOut" ddlExOut.selection
		P "exPivot" ddlExPivot.selection
		P "exKeep" chkExKeep.checked
		P "exMat" chkExMat.checked
		P "jokes" chkJokes.checked
		P "undo" chkUndo.checked
		try (P "pos" (GetDialogPos ClingyUI)) catch()
	)
	fn loadSettings = (
		local G = Clingy.getPref
		fn pick v n def = (if isKindOf v Integer and v >= 1 and v <= n then v else def)
		rdoKind.state = pick (G "kind" 1) 2 1
		refreshKind()
		ddlGroup.selection = pick (G "group" 1) ddlGroup.items.count 1
		ddlOut.selection = pick (G "out" 1) ddlOut.items.count 1
		ddlPivot.selection = pick (G "pivot" 1) 3 1
		chkExact.checked = (G "exact" false) == true
		local gap = G "gap" 1.0
		if isKindOf gap Number and gap >= 0 do spnNear.value = gap
		rdoScope.state = pick (G "scope" 1) 2 1
		chkWeld.checked = (G "weld" false) == true
		local wd = G "weldDist" 0.01
		if isKindOf wd Number and wd >= 0 do spnWeld.value = wd
		chkClean.checked = (G "clean" true) != false
		chkSplit.checked = (G "split" false) == true
		local sf = G "splitFaces" 1000000
		if isKindOf sf Number and sf >= 1000 do spnSplit.value = sf
		chkKeep.checked = (G "keep" false) == true
		ddlEx.selection = pick (G "ex" 1) ddlEx.items.count 1
		ddlExOut.selection = pick (G "exOut" 1) ddlExOut.items.count 1
		ddlExPivot.selection = pick (G "exPivot" 1) 3 1
		chkExKeep.checked = (G "exKeep" false) == true
		chkExMat.checked = (G "exMat" false) == true
		chkJokes.checked = (G "jokes" true) != false
		Clingy.jokesOn = chkJokes.checked
		chkUndo.checked = (G "undo" true) != false
		syncEnabled()
		(G "tab" "cling") != "letgo"
	)

	on ClingyUI open do (
		clingCtrls = #(ddlGroup, ddlOut, ddlPivot, chkExact, spnNear, lblPick, edtFilter, rdoScope, lblOpt, edtName, chkWeld, spnWeld, chkClean, chkSplit, spnSplit, chkKeep, btnCheck, btnGo)
		letCtrls = #(ddlEx, ddlExOut, ddlExPivot, lblExOpt, chkExKeep, chkExMat, btnExCheck, btnExGo)
		try (drawBanner()) catch()
		styleHeader lblPick "PICK"
		styleHeader lblOpt "OPTIONS"
		styleHeader lblExOpt "OPTIONS"
		setPreviewBtn false
		styleBtn btnGo "CLING!" cGo size:10.5
		styleBtn btnExCheck "Check" cTab
		styleBtn btnExGo "LET GO!" cGo2 size:10.5
		styleBtn btnCancel "Cancel" cTabOff size:8.5
		lblFoot.text = "by Rishabh Gupta"
		lblFoot.BackColor = dnCol cBg
		lblFoot.ForeColor = dnCol cMuted
		lblFoot.Font = dnFont "Segoe UI" 8 style:#italic
		lblFoot.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").MiddleRight
		lblStatus.BackColor = dnCol cPanel
		lblStatus.ForeColor = dnCol cText
		lblStatus.Font = dnFont "Segoe UI" 8.5
		lblStatus.Padding = dotNetObject "System.Windows.Forms.Padding" 5 4 4 0
		lblJoke.BackColor = dnCol cPanel
		lblJoke.ForeColor = dnCol cJoke
		lblJoke.Font = dnFont "Segoe UI" 8.5 style:#italic
		lblJoke.Padding = dotNetObject "System.Windows.Forms.Padding" 5 0 4 2
		tips = dotNetObject "System.Windows.Forms.ToolTip"
		tips.SetToolTip btnCheck "Preview: tints each future result its own colour. Click again to restore."
		tips.SetToolTip btnGo "Attach now. Originals are only removed at the very end; Cancel or Esc leaves the scene as it was."
		tips.SetToolTip btnExCheck "How many pieces would come out"
		tips.SetToolTip btnExGo "Explode now. Cancel or Esc leaves the scene as it was."
		tips.SetToolTip btnCancel "Stop and put everything back"
		setBusy false
		Clingy.pb = pb
		Clingy.lblPct = lblPct
		local clingTab = true
		try (clingTab = loadSettings()) catch()
		showTab clingTab
	)
	on ClingyUI close do (
		Clingy.cancelled = true
		try (saveSettings()) catch()
		try (Clingy.restoreColors()) catch()
		Clingy.pb = undefined
		Clingy.lblPct = undefined
	)
	on btnTabCling Click s e do showTab true
	on btnTabLet Click s e do (
		if Clingy.previewSaved.count > 0 do (Clingy.restoreColors(); setPreviewBtn false)
		showTab false
	)
	on rdoKind changed s do refreshKind()
	on ddlGroup selected i do spnNear.enabled = (clingMode() == #near)
	on ddlOut selected i do chkExact.enabled = (rdoKind.state == 1 and i == 1)
	on ddlEx selected i do chkExMat.enabled = (rdoKind.state == 1 and i == 2)
	on chkWeld changed s do spnWeld.enabled = s
	on chkSplit changed s do spnSplit.enabled = s
	on chkJokes changed s do Clingy.jokesOn = s
	on chkDock changed s do (if not (ClingyDock s) do chkDock.checked = not s)
	on btnCancel Click s e do if Clingy.busy do Clingy.cancelled = true

	on btnCheck Click s e do if not Clingy.busy do (
		if Clingy.previewSaved.count > 0 then (
			Clingy.restoreColors()
			setPreviewBtn false
			setStatus "Colours restored." cText
		) else (
			local nodes = gatherNodes()
			local o = clingOpts()
			local txt = Clingy.summarize nodes (curKind()) (clingMode()) o
			local n = Clingy.previewColors nodes (curKind()) (clingMode()) o
			if n > 0 do (setPreviewBtn true; txt += "\nEach colour = one result. Click Restore to undo the colours.")
			setStatus txt cText
		)
	)
	on btnGo Click s e do if not Clingy.busy do (
		local sel = gatherNodes()
		local o = clingOpts()
		local rc = Clingy.riskyCount sel
		if rc > 0 and not (queryBox (rc as string + " object(s) have Skin, Morpher or animation.\nAttaching bakes that in (the rig / animation is lost).\n\nCling anyway?") title:"Clingy") do (
			setStatus "Stopped before starting. Nothing changed." cWarn
			return false
		)
		local pl = if o.out != #spline then Clingy.planGroups sel (curKind()) (clingMode()) o else undefined
		local faces = if pl != undefined then pl[5] else 0
		local est = Clingy.fmtEstimate (Clingy.estimateCling sel.count faces (curKind()) o)
		if o.useUndo and sel.count > 3000 do (
			if queryBox ("That's " + sel.count as string + " objects (takes " + est + ").\nTurn undo off for this run to save memory?") title:"Clingy" do o.useUndo = false
		)
		if pl != undefined do (
			local mc = Clingy.memCheck pl[5] o.out o.useUndo
			if mc[2] > 0 and mc[1] > mc[2] * 0.8 do (
				local ans = yesNoCancelBox ("This is heavy: about " + Clingy.fmtGB mc[1] + " of memory, and " + Clingy.fmtGB mc[2] + " is free.\nIt will take " + est + ".\n\nYes = continue with Undo off (saves memory)\nNo = continue as it is\nCancel = stop (tip: try 'Split at faces')") title:"Clingy - memory check"
				case ans of (
					#yes: o.useUndo = false
					#cancel: (setStatus "Stopped before starting. Nothing changed." cWarn; return false)
					default: ()
				)
			)
		)
		setPreviewBtn false
		setBusy true
		est = Clingy.fmtEstimate (Clingy.estimateCling sel.count faces (curKind()) o)   -- undo may have changed
		setStatus ("Clinging... " + est + ".\n(Cancel or Esc to stop)") cText joke:""
		local r = Clingy.run sel (curKind()) (clingMode()) o
		setBusy false
		say r
		try (saveSettings()) catch()
	)
	on btnExCheck Click s e do if not Clingy.busy do (
		setStatus (Clingy.explodeSummary (selection as array) (curKind()) (letMode())) cText
	)
	on btnExGo Click s e do if not Clingy.busy do (
		local o = letOpts()
		if o.useUndo do (
			-- pieces can't outnumber faces: only count when the selection is big enough to matter
			local sel = selection as array
			local maxPieces = 0
			for s in sel where isValidNode s do maxPieces += (try ((getPolygonCount s)[1]) catch 0) + (try (numSplines s * 50) catch 0)
			if maxPieces > 10000 do (setStatus "Counting pieces..." cMuted joke:""; windows.processPostedMessages())
			local n = if maxPieces > 10000 then Clingy.explodeCount sel (curKind()) (letMode()) else 0
			if n > 10000 and queryBox ("That makes about " + n as string + " objects (takes " + Clingy.fmtEstimate (Clingy.estimateLetGo n maxPieces) + ").\nWith that many, Undo can make Max stall for a long time later\n(on Undo, New or Reset) while it frees them.\n\nTurn undo off for this run?") title:"Clingy" do o.useUndo = false
		)
		setBusy true
		setStatus "Letting go...  (Cancel or Esc to stop)" cText joke:""
		local r = Clingy.explode (selection as array) (curKind()) (letMode()) o
		setBusy false
		say r
		try (saveSettings()) catch()
	)
)

-- dock the panel into the Max UI (left/right) or float it again; remembered in Clingy.ini
fn ClingyDock state = (
	if ClingyUI == undefined or not ClingyUI.open do return false
	if state and not ClingyUI.dialogBar then (
		cui.RegisterDialogBar ClingyUI style:#(#cui_dock_left, #cui_dock_right, #cui_floatable, #cui_handles)
		cui.DockDialogBar ClingyUI #cui_dock_right
	) else if not state and ClingyUI.dialogBar do (
		cui.FloatDialogBar ClingyUI
		cui.UnRegisterDialogBar ClingyUI
	)
	Clingy.setPref "docked" state
	try (ClingyUI.chkDock.checked = state) catch()
	true
)

if ClingyNoUI != true do (
	local p = Clingy.getPref "pos" undefined
	local onScreen = false
	if isKindOf p Point2 do (
		for s in (dotNetClass "System.Windows.Forms.Screen").AllScreens do
			if s.WorkingArea.Contains (p.x as integer + 40) (p.y as integer + 20) do onScreen = true
	)
	if onScreen then createDialog ClingyUI pos:p bgcolor:(color 43 43 46) fgcolor:(color 214 214 214)
	else createDialog ClingyUI bgcolor:(color 43 43 46) fgcolor:(color 214 214 214)
	if Clingy.getPref "docked" false do try (ClingyDock true) catch()
)
)
