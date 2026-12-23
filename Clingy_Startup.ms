/*  Clingy - More Than Quick Attach  |  menu (by Rishabh Gupta)
    Installed into the user startup scripts folder by Clingy_Install.ms; runs each time Max starts.
    The toolbar button is Max's own: drag "Clingy" from Customize User Interface onto any toolbar. */
(
global ClingyMenuCB

-- an older Clingy build had its own wide toolbar bar: close it if it is still around
try (if ClingyBar.dialogBar do cui.UnRegisterDialogBar ClingyBar) catch()
try (destroyDialog ClingyBar) catch()

-- ---------- the Clingy menu on the main menu bar ----------
if (maxVersion())[1] >= 27000 then (   -- 3ds Max 2025+: new menu system
	fn ClingyMenuCB = (
		local mgr = callbacks.notificationParam()
		local sub = mgr.mainMenuBar.CreateSubMenu "6c1e9a52-7d3b-4f0a-9b2e-c11a9e000001" "Clingy"
		sub.CreateAction "6c1e9a52-7d3b-4f0a-9b2e-c11a9e000002" 647394 "Clingy`Clingy"
	)
	callbacks.removeScripts id:#ClingyMenu
	callbacks.addScript #cuiRegisterMenus ClingyMenuCB id:#ClingyMenu
) else (                                -- 3ds Max 2020-2024: menuMan
	try (
		if menuMan.findMenu "Clingy" == undefined do (
			local m = menuMan.createMenu "Clingy"
			m.addItem (menuMan.createActionItem "Clingy" "Clingy") -1
			(menuMan.getMainMenuBar()).addItem (menuMan.createSubMenuItem "Clingy" m) -1
			menuMan.updateMenuBar()
		)
	) catch()
)
)
