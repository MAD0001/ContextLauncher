; ============================================================================
; ModernMenu.ahk - the "Modern" menu style: a rounded, theme-aware menu drawn by
; this script (same look as the selection bar). Submenus open as a flyout.
; Mouse: hover highlights, click runs. Keyboard: Up/Down, Left/Right, Enter, Esc,
; typing a letter jumps to (or, for entries with &X, runs) the matching entry.
; Shown windows: [1] = the menu, [2] = a flyout (never activated, so keys stay with [1]).
; ============================================================================

class MM {
    static Wins := []
    static Theme := Map()
    static Focus := 1
    static NextId := 0
    static HoverId := 0
    static HoverTick := 0
    static OpenedTick := 0
    static FlyoutOwner := 0
}

ShowModernMenu(sel, x, y) {
    MenuClose()
    MM.Theme := BarTheme()
    items := BuildMenuItems(sel)
    if (items.Length = 0)
        items.Push(Map("type", "empty", "label", "No matching entries"))
    MM.NextId := 0
    MM.HoverId := 0
    MM.Focus := 1
    MM.OpenedTick := A_TickCount
    MenuCreateWindow(items, x, y, 1, false, 0, 0)
    OnMessage(0x100, MenuKeyDown)               ; WM_KEYDOWN
    SetTimer(MenuTick, 30)
}

MenuCreateWindow(items, x, y, level, noActivate, parentLeft, parentRight) {
    th := MM.Theme
    g := Gui("+AlwaysOnTop -Caption +ToolWindow" . (noActivate ? " +E0x08000000" : ""))
    g.BackColor := th["bg"]
    g.MarginX := 0
    g.MarginY := 0
    g.SetFont("s10 c" . th["text"], "Segoe UI")
    padX := 6, padY := 6, rowH := 32
    rec := Map("gui", g, "rows", [], "byHwnd", Map(), "sel", "")
    yPos := padY
    maxW := 150
    seps := []
    for it in items {
        kind := it["type"]
        if (kind = "sep") {
            seps.Push(g.AddText("x" . (padX + 8) . " y" . (yPos + 4) . " w10 h1 Background" . th["sep"]))
            yPos += 9
            continue
        }
        if (kind = "empty") {
            ec := g.AddText("x" . padX . " y" . yPos . " h" . rowH . " 0x200 c" . th["dim"] . " Background" . th["bg"], "   " . it["label"] . "   ")
            ec.GetPos(, , &ew)
            maxW := Max(maxW, ew)
            yPos += rowH
            continue
        }
        extra := (kind = "sub") ? "       " : ""
        rc := g.AddText("x" . padX . " y" . yPos . " h" . rowH . " 0x200 Background" . th["bg"], "   " . it["label"] . "   " . extra)
        rc.GetPos(, , &rw)
        maxW := Max(maxW, rw)
        MM.NextId += 1
        row := Map("id", MM.NextId, "ctl", rc, "chev", "", "item", it, "y", yPos, "level", level)
        rec["rows"].Push(row)
        rec["byHwnd"][rc.Hwnd] := row
        rc.OnEvent("Click", MenuRowClick.Bind(row))
        yPos += rowH
    }
    wd := maxW
    for sp in seps
        sp.Move(, , wd - 16)
    for r in rec["rows"] {
        r["ctl"].Move(, , wd)
        if (r["item"]["type"] = "sub") {
            ch := g.AddText("x" . (padX + wd - 26) . " y" . r["y"] . " w22 h" . rowH . " 0x200 Center Background" . th["bg"], Chr(0xE76C))
            ch.SetFont("s8", "Segoe MDL2 Assets")
            r["chev"] := ch
            rec["byHwnd"][ch.Hwnd] := r
            ch.OnEvent("Click", MenuRowClick.Bind(r))
        }
    }
    totalW := wd + padX * 2
    totalH := yPos + padY
    g.Show("w" . totalW . " h" . totalH . " Hide")
    g.GetPos(, , &gw, &gh)
    px := (level = 1) ? x : parentRight - 4
    py := y
    WorkAreaAt(px, py, &wl, &wt, &wr, &wb)
    if (level > 1 && px + gw > wr)
        px := parentLeft - gw + 4               ; no room on the right: open to the left
    px := Max(wl, Min(px, wr - gw))
    py := Max(wt, Min(py, wb - gh))
    StyleBar(g, gw, gh, th)
    g.Show("x" . px . " y" . py . (noActivate ? " NoActivate" : ""))
    if !noActivate {
        try WinActivate("ahk_id " . g.Hwnd)
    }
    MM.Wins.Push(rec)
}

; ---- mouse -----------------------------------------------------------------------
MenuRowClick(row, *) {
    if (row["item"]["type"] = "sub")
        MenuOpenSub(row)
    else
        MenuActivate(row)
}

MenuActivate(row) {
    item := row["item"]
    MenuClose()
    if (item["type"] = "settings")
        SetTimer((*) => SettingsWindow.Open(), -30)
    else
        SetTimer(ExecuteEntry.Bind(item["entry"]), -30)     ; run after the menu is gone and focus is back
}

MenuOpenSub(row) {
    MenuCloseFlyout()
    parent := MM.Wins[row["level"]]
    parent["gui"].GetPos(&px, &py, &pw)
    MM.FlyoutOwner := row["id"]
    MenuCreateWindow(row["item"]["children"], px + pw, py + row["y"] - 6, row["level"] + 1, true, px, px + pw)
}

MenuCloseFlyout() {
    while (MM.Wins.Length > 1) {
        fw := MM.Wins.Pop()
        try fw["gui"].Destroy()
    }
    MM.Focus := 1
    MM.FlyoutOwner := 0
}

MenuClose(*) {
    SetTimer(MenuTick, 0)
    try OnMessage(0x100, MenuKeyDown, 0)
    while (MM.Wins.Length > 0) {
        cw := MM.Wins.Pop()
        try cw["gui"].Destroy()
    }
    MM.FlyoutOwner := 0
    MM.HoverId := 0
    MM.Focus := 1
}

MenuRowUnderMouse() {
    try {
        MouseGetPos(, , &win, &hc, 2)
        for cw in MM.Wins {
            if (cw["gui"].Hwnd = win && cw["byHwnd"].Has(hc))
                return cw["byHwnd"][hc]
        }
    }
    return ""
}

MenuHighlight(level, row) {
    if (level > MM.Wins.Length)
        return
    rec := MM.Wins[level]
    prev := rec["sel"]
    if (prev && (!row || prev["id"] != row["id"]))
        MenuPaintRow(prev, MM.Theme["bg"])
    if row
        MenuPaintRow(row, MM.Theme["hover"])
    rec["sel"] := row
}

MenuPaintRow(row, hex) {
    SetBtnBg(row["ctl"], hex)
    if row["chev"]
        SetBtnBg(row["chev"], hex)
}

; Runs every 30 ms: closes the menu when it loses focus, follows the mouse, opens/closes the flyout.
MenuTick(*) {
    if (MM.Wins.Length = 0) {
        SetTimer(MenuTick, 0)
        return
    }
    active := WinExist("A")
    inMenu := false
    for cw in MM.Wins {
        if (cw["gui"].Hwnd = active)
            inMenu := true
    }
    if (!inMenu && A_TickCount - MM.OpenedTick > 400) {
        MenuClose()
        return
    }
    row := MenuRowUnderMouse()
    id := row ? row["id"] : 0
    if (id != MM.HoverId) {
        MM.HoverId := id
        MM.HoverTick := A_TickCount
        if row {
            MenuHighlight(row["level"], row)
            MM.Focus := row["level"]
        }
    }
    if (row && A_TickCount - MM.HoverTick >= 150) {
        if (row["item"]["type"] = "sub") {
            if (MM.FlyoutOwner != row["id"])
                MenuOpenSub(row)
        } else if (row["level"] = 1 && MM.Wins.Length > 1) {
            MenuCloseFlyout()
        }
    }
}

; ---- keyboard --------------------------------------------------------------------
MenuKeyDown(wParam, lParam, msg, hwnd) {
    if (MM.Wins.Length = 0)
        return
    top := DllCall("GetAncestor", "ptr", hwnd, "uint", 2, "ptr")
    mine := false
    for cw in MM.Wins {
        if (cw["gui"].Hwnd = hwnd || cw["gui"].Hwnd = top)
            mine := true
    }
    if !mine
        return
    switch wParam {
        case 0x1B:                              ; Esc
            if (MM.Wins.Length > 1)
                MenuCloseFlyout()
            else
                MenuClose()
        case 0x26:                              ; Up
            MenuMove(-1)
        case 0x28:                              ; Down
            MenuMove(1)
        case 0x24:                              ; Home
            MenuMoveTo(1)
        case 0x23:                              ; End
            MenuMoveTo(MM.Wins[MM.Focus]["rows"].Length)
        case 0x27:                              ; Right
            MenuEnterSub()
        case 0x25:                              ; Left
            if (MM.Wins.Length > 1)
                MenuCloseFlyout()
        case 0x0D, 0x20:                        ; Enter, Space
            MenuEnter()
        default:
            if (wParam >= 0x41 && wParam <= 0x5A)
                MenuLetter(Chr(wParam))
            else
                return
    }
    return 0
}

MenuMove(delta) {
    rec := MM.Wins[MM.Focus]
    n := rec["rows"].Length
    if (n = 0)
        return
    cur := 0
    for i, r in rec["rows"] {
        if (rec["sel"] && r["id"] = rec["sel"]["id"])
            cur := i
    }
    if (cur = 0)
        nxt := (delta > 0) ? 1 : n
    else
        nxt := Mod(cur - 1 + delta + n, n) + 1
    MenuHighlight(MM.Focus, rec["rows"][nxt])
}

MenuMoveTo(index) {
    rec := MM.Wins[MM.Focus]
    if (index >= 1 && index <= rec["rows"].Length)
        MenuHighlight(MM.Focus, rec["rows"][index])
}

MenuEnterSub() {
    rec := MM.Wins[MM.Focus]
    row := rec["sel"]
    if (!row || row["item"]["type"] != "sub" || MM.Focus != 1)
        return
    MenuOpenSub(row)
    if (MM.Wins.Length > 1 && MM.Wins[2]["rows"].Length > 0) {
        MM.Focus := 2
        MenuHighlight(2, MM.Wins[2]["rows"][1])
    }
}

MenuEnter() {
    row := MM.Wins[MM.Focus]["sel"]
    if !row
        return
    if (row["item"]["type"] = "sub")
        MenuEnterSub()
    else
        MenuActivate(row)
}

; &X accelerator runs the entry; otherwise the next entry starting with the letter is selected.
MenuLetter(ch) {
    rec := MM.Wins[MM.Focus]
    for r in rec["rows"] {
        if (r["item"]["accel"] = ch) {
            MenuHighlight(MM.Focus, r)
            MenuRowClick(r)
            return
        }
    }
    start := 0
    for i, r in rec["rows"] {
        if (rec["sel"] && r["id"] = rec["sel"]["id"])
            start := i
    }
    n := rec["rows"].Length
    Loop n {
        idx := Mod(start + A_Index - 1, n) + 1
        if (rec["rows"][idx]["item"]["initial"] = ch) {
            MenuHighlight(MM.Focus, rec["rows"][idx])
            return
        }
    }
}
