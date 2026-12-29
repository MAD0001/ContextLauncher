; ============================================================================
; SettingsWindow.ahk - hosts settings\index.html (the Settings Component) in a
; WebView2 window. No web server is involved: the app folder is mapped to the
; virtual address https://app.local/ and the page talks to this script through
; text messages ("type<US>field<US>field", US = character 31).
;   page -> app:  init | save<US>json | ui<US>json | pick<US>id<US>file|folder
;   app -> page:  init<US>userJson<US>managedJson<US>uiJson | saved | error<US>text | picked<US>id<US>path
; ui-state.json holds interface state, separate from the settings:
;   {"ui": <what the page sends: advanced switch, column widths>, "window": {x, y, w, h, max}}
; The page's part is stored exactly as sent; the window part is written by this script.
; The user file is written exactly as the page sends it (this script never
; re-serialises JSON).
; ============================================================================

class SettingsWindow {
    static gui := ""
    static wvc := ""
    static wv := ""
    static tokens := []
    static normal := ""          ; last known restored (not maximized) position and size
    static maxed := false
    static uiText := "null"      ; the page's interface state as JSON text, stored untouched
    static savedWin := ""        ; window rectangle read from ui-state.json

    static Open(*) {
        if (SettingsWindow.gui) {
            try {
                WinActivate("ahk_id " SettingsWindow.gui.Hwnd)
                return
            }
        }
        g := Gui("+Resize", "Context Launcher Settings")
        g.MarginX := 0
        g.MarginY := 0
        g.OnEvent("Close", (*) => SettingsWindow.Close())
        g.OnEvent("Size", (gui, mm, *) => SettingsWindow.OnSize(mm))
        SettingsWindow.gui := g
        SettingsWindow.ReadState()
        geo := SettingsWindow.CheckGeometry(SettingsWindow.savedWin)
        shown := false
        if (geo is Map) {
            try {
                g.Show("Hide w1200 h760")
                g.Move(geo["x"], geo["y"], geo["w"], geo["h"])     ; Gui.Move works on a hidden window (WinMove would not find it)
                SettingsWindow.normal := geo
                g.Show(geo["max"] ? "Maximize" : "")
                shown := true
            } catch Error as err {
                Log("Restoring the window position failed, using the default: " err.Message)
            }
        }
        if !shown
            g.Show("w1200 h760")
        SettingsWindow.maxed := (geo is Map) && geo["max"] && shown
        try {
            ; NOTE: AutoHotkey names are case-insensitive, so a local called "dataDir" would hide the function DataDir().
            profileDir := DataDir() "\WebView2"
            DirCreate(profileDir)
            SettingsWindow.wvc := WebView2.create(g.Hwnd, , 0, profileDir)
            wv := SettingsWindow.wvc.CoreWebView2
            SettingsWindow.wv := wv
            wv.SetVirtualHostNameToFolderMapping("app.local", A_ScriptDir, 0)
            st := wv.Settings
            st.IsStatusBarEnabled := false
            st.AreDevToolsEnabled := SettingBool("settings.debug")
            SettingsWindow.tokens.Push(wv.WebMessageReceived((sender, args) => SettingsWindow.OnMessage(sender, args)))
            wv.Navigate("https://app.local/settings/index.html")
            SettingsWindow.Fit()
        } catch Error as err {
            SettingsWindow.Close()
            detail := err.Message "`n(" err.What ", " err.File ", line " err.Line ")"
            Log("WebView2 failed: " detail)
            if (MsgBox("The settings window could not be created:`n" detail "`n`nIf this mentions WebView2, it needs the Microsoft Edge WebView2 Runtime (included in Windows 11 and current Windows 10 updates).`n`nOpen the settings file in Notepad instead?", "Context Launcher", "YesNo Icon!") = "Yes")
                OpenUserFileInNotepad()
        }
    }

    static Fit() {
        try SettingsWindow.wvc.Fill()
    }

    static OnSize(mm) {
        if (mm = 1)
            SettingsWindow.maxed := true
        else if (mm = 0) {
            SettingsWindow.maxed := false
            try {
                WinGetPos(&x, &y, &w, &h, "ahk_id " SettingsWindow.gui.Hwnd)
                SettingsWindow.normal := Map("x", x, "y", y, "w", w, "h", h, "max", false)
            }
        }
        SettingsWindow.Fit()
    }

    ; Reads ui-state.json (new format {"ui":..., "window":...}; the first release stored only the page's
    ; part, and window.ini held the window rectangle - both are still understood).
    static ReadState() {
        SettingsWindow.uiText := "null"
        SettingsWindow.savedWin := ""
        txt := ReadText(UiStatePath())
        try {
            probe := txt
            obj := Jxon_Load(&probe)
            if (obj is Map) {
                if obj.Has("ui") || obj.Has("window") {
                    p1 := InStr(txt, '"ui":')
                    p2 := InStr(txt, ',"window":', , -1)
                    if (p1 && !p2)
                        p2 := InStr(txt, "}", , -1)
                    if (p1 && p2 > p1) {
                        piece := Trim(SubStr(txt, p1 + 5, p2 - p1 - 5))
                        chk := piece
                        Jxon_Load(&chk)
                        SettingsWindow.uiText := piece
                    }
                    if (obj.Has("window") && obj["window"] is Map) {
                        w := obj["window"]
                        SettingsWindow.savedWin := Map("x", Integer(w["x"]), "y", Integer(w["y"]), "w", Integer(w["w"]), "h", Integer(w["h"]), "max", Integer(w["max"]) = 1)
                    }
                } else {
                    SettingsWindow.uiText := Trim(txt)        ; first release: the file held only the page's state
                }
            }
        }
        if (SettingsWindow.savedWin = "" && FileExist(WindowIniPath())) {
            try {
                ini := WindowIniPath()
                SettingsWindow.savedWin := Map("x", Integer(IniRead(ini, "Window", "X")), "y", Integer(IniRead(ini, "Window", "Y"))
                    , "w", Integer(IniRead(ini, "Window", "W")), "h", Integer(IniRead(ini, "Window", "H")), "max", IniRead(ini, "Window", "Max", "0") = "1")
            }
        }
    }

    static WriteState() {
        win := ""
        n := SettingsWindow.normal
        if (n is Map)
            win := ',"window":{"x":' n["x"] ',"y":' n["y"] ',"w":' n["w"] ',"h":' n["h"] ',"max":' (SettingsWindow.maxed ? 1 : 0) '}'
        text := '{"ui":' SettingsWindow.uiText win '}'
        DirCreate(DataDir())
        tmp := UiStatePath() ".tmp"
        try FileDelete(tmp)
        FileAppend(text, tmp, "UTF-8-RAW")
        FileMove(tmp, UiStatePath(), true)
        try FileDelete(WindowIniPath())              ; old location, no longer used
    }

    ; Makes sure a remembered window rectangle is still on a connected screen; "" means use the default.
    static CheckGeometry(r) {
        if !(r is Map)
            return ""
        try {
            x := r["x"], y := r["y"], w := Max(r["w"], 640), h := Max(r["h"], 420)
            loop MonitorGetCount() {
                MonitorGetWorkArea(A_Index, &l, &t, &rr, &b)
                visW := Min(x + w, rr) - Max(x, l)
                if (visW >= 200 && y >= t - 10 && y <= b - 80) {
                    w := Min(w, rr - l), h := Min(h, b - t)
                    x := Min(Max(x, l - 8), rr - w + 8)
                    y := Max(y, t)
                    return Map("x", x, "y", y, "w", w, "h", h, "max", r["max"])
                }
            }
        }
        return ""                                ; the screen it was on is gone: use the default placement
    }

    static SaveGeometry() {
        try {
            hwnd := SettingsWindow.gui.Hwnd
            if (WinGetMinMax("ahk_id " hwnd) = 0) {
                WinGetPos(&x, &y, &w, &h, "ahk_id " hwnd)
                SettingsWindow.normal := Map("x", x, "y", y, "w", w, "h", h, "max", false)
            }
            if (SettingsWindow.normal is Map)
                SettingsWindow.WriteState()
        }
    }

    static Close() {
        SettingsWindow.SaveGeometry()
        SettingsWindow.tokens := []
        try SettingsWindow.wvc.Close()
        SettingsWindow.wvc := ""
        SettingsWindow.wv := ""
        if SettingsWindow.gui {
            try SettingsWindow.gui.Destroy()
            SettingsWindow.gui := ""
        }
    }

    static Post(text) {
        try SettingsWindow.wv.PostWebMessageAsString(text)
    }

    static OnMessage(sender, args) {
        msg := args.TryGetWebMessageAsString()
        parts := StrSplit(msg, Chr(31))
        switch parts[1] {
            case "init":
                SettingsWindow.Post("init" Chr(31) ReadText(UserPath()) Chr(31) ReadText(ManagedPath()) Chr(31) SettingsWindow.uiText)
            case "save":
                SettingsWindow.Save(parts.Length >= 2 ? parts[2] : "")
            case "ui":
                SettingsWindow.SaveUi(parts.Length >= 2 ? parts[2] : "")
            case "pick":
                id := parts.Length >= 2 ? parts[2] : ""
                kind := parts.Length >= 3 ? parts[3] : "file"
                chosen := (kind = "folder") ? DirSelect() : FileSelect(3, , "Choose a file")
                SettingsWindow.Post("picked" Chr(31) id Chr(31) chosen)
        }
    }

    static SaveUi(text) {
        try {
            probe := text
            Jxon_Load(&probe)
            SettingsWindow.uiText := Trim(text)
            SettingsWindow.WriteState()
        } catch Error as err {
            Log("Saving interface state failed: " err.Message)
        }
    }

    static Save(text) {
        try {
            probe := text
            Jxon_Load(&probe)                    ; must be valid JSON, otherwise nothing is written
            DirCreate(DataDir())
            tmp := UserPath() ".tmp"
            try FileDelete(tmp)
            FileAppend(text, tmp, "UTF-8-RAW")
            if FileExist(UserPath())
                try FileCopy(UserPath(), UserPath() ".bak", true)
            FileMove(tmp, UserPath(), true)
            ReloadConfiguration(true)            ; the new settings apply immediately
            SettingsWindow.Post("saved")
        } catch Error as err {
            Log("Saving settings failed: " err.Message)
            SettingsWindow.Post("error" Chr(31) err.Message)
        }
    }
}

ReadText(filePath) {
    try return FileExist(filePath) ? FileRead(filePath, "UTF-8") : ""
    catch
        return ""
}

OpenUserFileInNotepad() {
    try {
        DirCreate(DataDir())
        if !FileExist(UserPath())
            FileAppend('{"format":"settings-values","schemaVersion":1,"fileRole":"user","values":{}}', UserPath(), "UTF-8-RAW")
        Run('notepad.exe "' UserPath() '"')
    }
}

OpenDataFolder(*) {
    DirCreate(DataDir())
    Run('explorer.exe "' DataDir() '"')
}
