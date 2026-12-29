; ============================================================================
; Config.ahk - layered settings (defaults -> site -> user -> managed)
; The settings window (SC) writes user.json; this app only READS the files.
; ============================================================================

LoadConfiguration() {
    try RunMigrations()
    structure := ReadJson(A_ScriptDir "\settings\ui_structure.json", true)
    defaults := ReadJson(A_ScriptDir "\settings\defaults.json", true)
    values := Map()
    MergeInto(values, defaults)
    for layerPath in [A_ScriptDir "\settings\site.json", UserPath(), ManagedPath()] {
        obj := ReadJson(layerPath, false)
        if (obj != "")
            MergeInto(values, obj)
    }
    S.Structure := structure
    S.Values := values
    S.MenuModel := BuildMenuModel(structure)
    S.UserStamp := UserStamp()
}

UserStamp() => FileExist(UserPath()) ? FileGetTime(UserPath()) "|" FileGetSize(UserPath()) : ""

ReadJson(filePath, required) {
    if !FileExist(filePath) {
        if required
            throw Error("Required settings file not found:`n" filePath)
        return ""
    }
    try {
        text := FileRead(filePath, "UTF-8")
        return Jxon_Load(&text)
    } catch Error as err {
        if required
            throw Error("Settings file is not valid JSON:`n" filePath "`n" err.Message)
        Notify("Ignored invalid settings file " filePath ": " err.Message)
        return ""
    }
}

; A layer is either the full file object ({ format, values: {...} }) or a plain values map.
MergeInto(values, obj) {
    src := obj
    if (obj is Map && obj.Has("values") && obj["values"] is Map)
        src := obj["values"]
    if !(src is Map)
        return
    for k, v in src
        values[k] := v          ; lists replace, they are not merged
}

; ---- menu model ---------------------------------------------------------------
; Tabs are sorted by "order". A tab that holds at least one menu list (a list with an
; actionType column) becomes a menu group. The FIRST group is the top level of the menu,
; every other group becomes a submenu named after the tab. Tabs without menu lists
; (for example General) are ignored.
BuildMenuModel(structure) {
    tabs := []
    for i, tab in structure["tabs"]
        tabs.Push(Map("tab", tab, "order", tab.Has("order") ? tab["order"] : i * 10, "idx", i))
    Loop tabs.Length - 1 {                       ; insertion sort, stable
        j := A_Index + 1
        item := tabs[j]
        k := j - 1
        while (k >= 1 && tabs[k]["order"] > item["order"]) {
            tabs[k + 1] := tabs[k]
            k--
        }
        tabs[k + 1] := item
    }
    model := []
    for t in tabs {
        tab := t["tab"]
        keys := []
        if tab.Has("sections") {
            for sec in tab["sections"] {
                if IsMenuList(sec)
                    keys.Push(sec["key"])
            }
        }
        if (keys.Length = 0)
            continue
        label := tab.Has("label") ? tab["label"] : tab["id"]
        model.Push(Map("label", label, "top", model.Length = 0, "keys", keys))
    }
    return model
}

IsMenuList(sec) {
    if !(sec is Map && sec.Has("type") && sec["type"] = "list" && sec.Has("key") && sec.Has("columns"))
        return false
    for col in sec["columns"] {
        if (col is Map && col.Has("id") && col["id"] = "actionType")
            return true
    }
    return false
}

ReloadConfiguration(quiet := false, *) {
    try {
        LoadConfiguration()
        ApplyConfiguration()
        if !quiet
            Notify("Configuration reloaded.")
    } catch Error as err {
        Notify("Configuration reload failed: " err.Message)
    }
}

; Picks up edits made outside the settings window (for example by an administrator).
CheckConfigChanged(*) {
    if (UserStamp() != S.UserStamp)
        ReloadConfiguration(true)
}

ApplyConfiguration() {
    RegisterHotkey()
    ApplyPopupHooks()
    SyncStartup()
}

SyncStartup() {
    lnk := A_Startup "\Context Launcher.lnk"
    want := SettingBool("settings.start_with_windows")
    try {
        if (want && !FileExist(lnk))
            FileCreateShortcut(A_ScriptFullPath, lnk, A_ScriptDir)
        else if (!want && FileExist(lnk))
            FileDelete(lnk)
    }
}

; ---- trigger hotkey -----------------------------------------------------------
RegisterHotkey() {
    trigger := Trim(Setting("settings.trigger", "#q"))
    if (S.ActiveHotkey != "") {
        try Hotkey(S.ActiveHotkey, "Off")
        S.ActiveHotkey := ""
    }
    for candidate in [trigger, "#q"] {
        if (candidate = "")
            continue
        try {
            Hotkey(candidate, ShowDynamicMenu, "On")
            S.ActiveHotkey := candidate
            if (candidate != trigger)
                Notify("The shortcut '" trigger "' is not valid. Using " candidate " instead.")
            return
        }
    }
    Notify("No keyboard shortcut could be registered.")
}

; ---- one-time migrations ---------------------------------------------------------
; A saved user value replaces the shipped default as a whole, so a new default entry (for example
; a program added to the exclusion list) would never reach existing users. Each migration here
; appends one line to such a saved text value, once, and is then recorded in state.ini.
; Only that value is touched; the rest of the user file stays byte-for-byte the same.
RunMigrations() {
    static items := [Map("id", "2026-12-exclude-winword", "key", "popup.excluded_programs", "line", "WINWORD.EXE")]
    ini := StateIniPath()
    for m in items {
        if (IniRead(ini, "Migrations", m["id"], "") = "1")
            continue
        try {
            MigrateAddLine(m["key"], m["line"])
        } catch Error as err {
            Log("Migration " m["id"] " failed (will retry): " err.Message)
            continue
        }
        DirCreate(DataDir())
        IniWrite("1", ini, "Migrations", m["id"])
    }
}

MigrateAddLine(key, line) {
    text := ReadText(UserPath())
    if (text = "")
        return                                   ; no user file: the defaults (which already have the line) apply
    pat := '"' StrReplace(key, ".", "\.") '"\s*:\s*"((?:[^"\\]|\\.)*)"'
    if !RegExMatch(text, pat, &m)
        return                                   ; not saved by the user (or not text): nothing to merge
    cur := m[1]                                  ; still JSON-escaped, line breaks are the two characters \n
    for ln in StrSplit(StrReplace(StrReplace(cur, "\r", "`n"), "\n", "`n"), "`n") {
        if (Trim(ln) = line)
            return                               ; already listed
    }
    newVal := (cur = "") ? line : cur "\n" line
    out := SubStr(text, 1, m.Pos[1] - 1) newVal SubStr(text, m.Pos[1] + m.Len[1])
    tmp := UserPath() ".tmp"
    try FileDelete(tmp)
    FileAppend(out, tmp, "UTF-8-RAW")
    try FileCopy(UserPath(), UserPath() ".bak", true)
    FileMove(tmp, UserPath(), true)
    Log("Migration: added " line " to " key)
}
