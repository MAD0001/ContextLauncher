; ============================================================================
; Menu.ahk - builds the native context menu and handles the keyboard trigger
; ============================================================================

ShowDynamicMenu(*) {
    HidePopup()
    S.SelectedText := CaptureSelection()
    ShowFullMenu(S.SelectedText)                 ; at the mouse pointer, even without a selection
}

EntryVisible(entry, sel) {
    if !(entry is Map)
        return false
    if !Fld(entry, "enabled", true)
        return false
    if (Trim(Fld(entry, "name", "")) = "")
        return false
    return MatchesShowFor(Fld(entry, "showFor", "any"), sel)
}

; First group = top level, further groups = submenus named after their tab.
BuildContextMenu(sel) {
    root := Menu()
    rootItems := 0
    sepAdded := false
    for g in S.MenuModel {
        m := g["top"] ? root : Menu()
        n := AddGroupEntries(m, g, sel)
        if g["top"] {
            rootItems += n
        } else if (n > 0) {
            if (rootItems > 0 && !sepAdded) {
                root.Add()
                sepAdded := true
            }
            root.Add(g["label"], m)
            rootItems += n
        }
    }
    if (rootItems = 0) {
        root.Add("No matching entries", (*) => 0)
        root.Disable("No matching entries")
    }
    if SettingBool("settings.menu_show_settings", true) {
        root.Add()
        root.Add("Settings…", (*) => SettingsWindow.Open())
    }
    return root
}

; A line separates the lists (sections) of one tab.
AddGroupEntries(m, g, sel) {
    total := 0
    seen := Map()
    for key in g["keys"] {
        rows := Setting(key, [])
        if !(rows is Array)
            continue
        sepPending := total > 0
        for entry in rows {
            if !EntryVisible(entry, sel)
                continue
            name := Trim(Fld(entry, "name"))
            lower := StrLower(name)
            if seen.Has(lower)
                continue
            seen[lower] := true
            if sepPending {
                m.Add()
                sepPending := false
            }
            m.Add(name, ExecuteEntry.Bind(entry))
            icon := Trim(Fld(entry, "icon", ""))
            if (icon != "")
                try m.SetIcon(name, ExpandEnv(icon))
            total++
        }
    }
    return total
}

; The first entries of the top-level group (used for the buttons in the selection bar).
TopEntries(sel, maxCount) {
    out := []
    if (S.MenuModel.Length = 0 || maxCount <= 0)
        return out
    for key in S.MenuModel[1]["keys"] {
        rows := Setting(key, [])
        if !(rows is Array)
            continue
        for entry in rows {
            if EntryVisible(entry, sel) {
                out.Push(entry)
                if (out.Length >= maxCount)
                    return out
            }
        }
    }
    return out
}

; ---- reading the selection with the keyboard trigger (user asked for it) -------------
CaptureSelection() {
    try {
        TryUiaSelection(&text, &rect)
        if (text != "")
            return Trim(text, " `t`r`n")
    }
    return ""
}

; Lets the native menu follow the Windows dark/light setting (Windows 10 1903 and later).
; Uses an undocumented uxtheme function; if it is missing nothing happens.
EnableThemedMenus() {
    try {
        hUx := DllCall("kernel32\LoadLibrary", "str", "uxtheme", "ptr")
        setMode := DllCall("kernel32\GetProcAddress", "ptr", hUx, "ptr", 135, "ptr")
        flush := DllCall("kernel32\GetProcAddress", "ptr", hUx, "ptr", 136, "ptr")
        if setMode
            DllCall(setMode, "int", 1)         ; AllowDark: follow the system setting
        if flush
            DllCall(flush)
    }
}

; Shows the full menu in the style chosen in the settings.
ShowFullMenu(sel, x := "", y := "") {
    if (StrLower(Setting("settings.menu_style", "modern")) != "classic") {
        if (x = "") {
            MouseGetPos(&mx, &my)
            x := mx + 2, y := my + 2
        }
        try {
            ShowModernMenu(sel, x, y)
            return
        } catch Error as err {
            Log("Modern menu failed, using the classic menu: " err.Message)
            MenuClose()
        }
    }
    m := BuildContextMenu(sel)
    if (x = "")
        m.Show()
    else
        m.Show(x, y)
}

; Menu content as plain data for the modern menu: entry / sub / sep items.
BuildMenuItems(sel) {
    items := []
    subs := 0
    for g in S.MenuModel {
        list := CollectGroupItems(g, sel)
        if (list.Length = 0)
            continue
        if g["top"] {
            for it in list
                items.Push(it)
        } else {
            if (subs = 0 && items.Length > 0)
                items.Push(Map("type", "sep"))
            subs++
            items.Push(Map("type", "sub", "label", g["label"], "accel", "", "initial", StrUpper(SubStr(g["label"], 1, 1)), "children", list))
        }
    }
    if SettingBool("settings.menu_show_settings", true) {
        if (items.Length > 0)
            items.Push(Map("type", "sep"))
        items.Push(Map("type", "settings", "label", "Settings…", "accel", "", "initial", "S"))
    }
    return items
}

CollectGroupItems(g, sel) {
    out := []
    seen := Map()
    for key in g["keys"] {
        rows := Setting(key, [])
        if !(rows is Array)
            continue
        sepPending := out.Length > 0
        for entry in rows {
            if !EntryVisible(entry, sel)
                continue
            name := Trim(Fld(entry, "name"))
            lower := StrLower(name)
            if seen.Has(lower)
                continue
            seen[lower] := true
            if sepPending {
                out.Push(Map("type", "sep"))
                sepPending := false
            }
            plain := StrReplace(name, "&", "")
            accel := RegExMatch(name, "&(.)", &am) ? StrUpper(am[1]) : ""
            out.Push(Map("type", "entry", "label", name, "accel", accel, "initial", StrUpper(SubStr(plain, 1, 1)), "entry", entry))
        }
    }
    return out
}
