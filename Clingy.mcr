/*  Clingy - More Than Quick Attach  |  toolbar action (by Rishabh Gupta)
    Installed by Clingy_Install.ms (it fills in the icon folder below).
    Put Clingy on a toolbar: Customize > Customize User Interface > Toolbars, category "Clingy",
    drag "Clingy" onto any toolbar.
      Click        = open / close the Clingy window
      Shift+click  = Cling Again (attach the selection with the last settings, no window)
    Docking: tick "Dock" at the bottom of the Clingy window. */

macroScript Clingy category:"Clingy" buttonText:"Clingy" iconName:@"%ICONS%\Clingy_24.png" tooltip:"Clingy  (Shift+click: Cling Again)"
(
	on isChecked do (::ClingyUI != undefined and ::ClingyUI.open)
	on execute do (
		if keyboard.shiftPressed then (
			-- Cling Again: last settings, no window
			if ::ClingyAgain == undefined do (
				::ClingyNoUI = true
				fileIn ((getDir #userScripts) + "\\Clingy\\Clingy.ms")
				::ClingyNoUI = undefined
			)
			::ClingyAgain()
		) else if ::ClingyUI != undefined and ::ClingyUI.open then (
			try (if ::ClingyUI.dialogBar do cui.UnRegisterDialogBar ::ClingyUI) catch()
			destroyDialog ::ClingyUI
		) else fileIn ((getDir #userScripts) + "\\Clingy\\Clingy.ms")
	)
)
