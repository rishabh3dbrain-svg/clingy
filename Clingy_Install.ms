/*  ==================================================================
    Clingy - More Than Quick Attach  |  INSTALLER
    by Rishabh Gupta  -  free

    Drag this file into the 3ds Max viewport (or Scripting > Run Script).
    Keep it in the same folder as Clingy.ms, Clingy.mcr, Clingy_Startup.ms
    and the icons folder.

    Adds:  a "Clingy" menu on the main menu bar and one Clingy action with
           an icon (category "Clingy").
           Drag "Clingy" onto any toolbar once: Max keeps it from then on.
           Click it = open/close Clingy.  Shift+click it = Cling Again
           (last settings, no window). "Dock" is a tick box in the window.
    Run it again to update or uninstall.
    ================================================================== */
(
	local srcDir   = getFilenamePath (getSourceFileName())
	local dstDir   = (getDir #userScripts) + "\\Clingy"
	local mainDst  = dstDir + "\\Clingy.ms"
	local mcrDst   = (getDir #userMacros) + "\\Clingy-Clingy.mcr"
	local startDst = (getDir #userStartupScripts) + "\\Clingy_Startup.ms"
	local iconDst  = (getDir #userIcons) + "\\Clingy"
	local is2025   = (maxVersion())[1] >= 27000

	fn copyOver src dst = (
		if doesFileExist dst do deleteFile dst
		copyFile src dst
	)
	fn readText f = (
		local s = openFile f mode:"rt"
		local t = ""
		while not eof s do t += readLine s + "\n"
		close s
		t
	)
	fn writeText f txt = (
		if doesFileExist f do deleteFile f
		local s = createFile f
		format "%" txt to:s
		close s
		doesFileExist f
	)
	fn reloadMenus = if is2025 do try (
		local mm = maxOps.GetICuiMenuMgr()
		mm.LoadConfiguration (mm.GetCurrentConfiguration())
	) catch ()
	fn closeAll = (
		try (if ClingyUI.dialogBar do cui.UnRegisterDialogBar ClingyUI) catch()
		try (destroyDialog ClingyUI) catch()
		try (if ClingyBar.dialogBar do cui.UnRegisterDialogBar ClingyBar) catch()   -- older build's bar
		try (destroyDialog ClingyBar) catch()
	)
	-- open Customize > Customize User Interface (looked up by name, so it works across versions)
	fn openCustomizeUI = try (
		local done = false
		for t = 1 to actionMan.numActionTables while not done do (
			local tbl = actionMan.getActionTable t
			if tbl != undefined do for i = 1 to tbl.numActionItems while not done do (
				local it = tbl.getActionItem i
				if matchPattern it.description pattern:"Customize User Interface*" do
					done = actionMan.executeAction tbl.id it.persistentActionId
			)
		)
		done
	) catch false

	fn uninstall = (
		closeAll()
		callbacks.removeScripts id:#ClingyMenu
		if not is2025 do try (local m = menuMan.findMenu "Clingy"; if m != undefined do (menuMan.unRegisterMenu m; menuMan.updateMenuBar())) catch()
		for f in #(mainDst, mcrDst, startDst) where doesFileExist f do deleteFile f
		for f in getFiles (iconDst + "\\*.png") do deleteFile f
		for d in #(dstDir, iconDst) do try (if (getFiles (d + "\\*")).count == 0 do (dotNetClass "System.IO.Directory").Delete d) catch()
		try (deleteFile ((getDir #plugcfg) + "\\Clingy.ini")) catch()
		reloadMenus()
		messageBox "Clingy has been removed.\n\nIf you put the Clingy button on a toolbar, remove it from there too.\n\nThanks for trying it!  - Rishabh Gupta" title:"Clingy"
	)

	fn install = (
		local need = #("Clingy.ms", "Clingy.mcr", "Clingy_Startup.ms", "icons\\Clingy\\Clingy_24.png")
		local missing = for f in need where not doesFileExist (srcDir + f) collect f
		if missing.count > 0 then (
			local s = ""
			for f in missing do s += "\n   " + f
			messageBox ("Can't find these next to the installer:" + s + "\n\nUnzip everything into one folder and run Clingy_Install.ms again.") title:"Clingy"
			return false
		)
		closeAll()
		makeDir dstDir all:true
		makeDir iconDst all:true
		for f in getFiles (iconDst + "\\*.png") do deleteFile f   -- drop icons an older build left behind
		local ok = (copyOver (srcDir + "Clingy.ms") mainDst) and (copyOver (srcDir + "Clingy_Startup.ms") startDst)
		for f in getFiles (srcDir + "icons\\Clingy\\*.png") do ok = ok and (copyOver f (iconDst + "\\" + filenameFromPath f))
		-- actions file: point the icons at this user's icon folder
		ok = ok and (writeText mcrDst (substituteString (readText (srcDir + "Clingy.mcr")) "%ICONS%" iconDst))
		if not ok do (
			messageBox ("Couldn't copy the files (is the folder read-only?)\n\n" + dstDir) title:"Clingy"
			return false
		)
		fileIn mcrDst          -- registers the actions (with icons)
		fileIn startDst        -- menu for this session (and every start from now on)
		reloadMenus()
		messageBox ("Clingy is installed.\n\n" + \
			"  - Clingy menu on the main menu bar\n" + \
			"  - Toolbar button: in the window that opens next, pick\n" + \
			"    Toolbars > Category \"Clingy\" and drag \"Clingy\" onto\n" + \
			"    any toolbar. Max keeps it from then on.\n" + \
			"  - Click it = open Clingy.  Shift+click it = Cling Again\n" + \
			"    (last settings, no window).\n\n" + \
			"Clingy - More Than Quick Attach, by Rishabh Gupta") title:"Clingy"
		openCustomizeUI()
		true
	)

	if doesFileExist startDst or doesFileExist mainDst then (
		case (yesNoCancelBox "Clingy is already installed.\n\nYes  = update / reinstall\nNo  = uninstall\nCancel = do nothing" title:"Clingy (by Rishabh Gupta)") of (
			#yes: install()
			#no:  uninstall()
			default: ()
		)
	) else install()
)
