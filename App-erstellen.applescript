-- NTFS-RW 1.7.0 • Einmaliger grafischer Bau im Apple-Skripteditor
-- Keine Administratorfreigabe. Kein Start der App und kein Zugriff auf Karten.
-- Wähle den entpackten NTFS-RW-Ordner auf der internen Festplatte.
on run
	set expectedHash to "a249fb31028432286bbfb1d6dea4eb80cbbe8cb44b03e1db8ac0fc361454c584"
	set appTitle to "NTFS-RW 1.7.0"
	try
		display dialog "NTFS-RW für diesen Mac erstellen?" & return & return & "Wähle gleich den Projektordner mit main.swift und GUI-erstellen.command auf deinem Mac. Der Bauhelfer prüft die Quelldateien und erstellt die App lokal in diesem Ordner. Dafür werden die Apple-Entwicklerwerkzeuge benötigt. Vorhandene Apps bleiben erhalten." buttons {"Abbrechen", "Ordner wählen …"} default button 2 cancel button 1 with title appTitle
		set sourceFolder to choose folder with prompt "Den Projektordner mit GUI-erstellen.command auswählen" default location (path to downloads folder)
		set basePath to POSIX path of sourceFolder
		set quotedPath to quoted form of basePath
		set baseCmd to "cd " & quotedPath & " && "
		set testBuild to "test -f ./GUI-erstellen.command && test ! -L ./GUI-erstellen.command && "
		set hashLine to "printf '%s\\n' " & quoted form of (expectedHash & "  GUI-erstellen.command") & " | /usr/bin/shasum -a 256 -c -"
		try
			do shell script (baseCmd & testBuild & hashLine)
		on error
			display alert "Ordner oder Prüfsumme stimmt nicht" message "Wähle den vollständigen, unveränderten Ordner von Version 1.7.0. Prüfe bei Bedarf den Zugriff des Skripteditors auf „Downloads“. Es wurde kein Bau gestartet." as critical
			return
		end try
		with timeout of 600 seconds
			do shell script (baseCmd & testBuild & hashLine & " && /bin/bash -p ./GUI-erstellen.command 2>&1")
		end timeout
		set targetPath to basePath & "NTFS-RW.app"
		display dialog "NTFS-RW wurde erstellt." & return & return & targetPath & return & return & "Die App wurde lokal signiert und hat keine Beglaubigung durch Apple. Beende ältere Versionen. Öffne die neue App selbst im Finder, wenn du der Quelle vertraust." buttons {"Fertig", "Im Finder zeigen"} default button 2 with title appTitle
		if button returned of result is "Im Finder zeigen" then
			try
				do shell script ("/usr/bin/open -R " & quoted form of targetPath)
			on error
				display alert "App erstellt" message targetPath
			end try
		end if
	on error errorMessage number errorCode
		if errorCode is not -128 then
			display alert "Erstellung abgebrochen" message (errorMessage & return & return & "Die App wird nicht gestartet. Bei einem bereits vorhandenen Ziel das neue ZIP in einen frischen Ordner entpacken.") as critical
		end if
	end try
end run
