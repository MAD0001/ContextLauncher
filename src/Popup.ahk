; ============================================================================
; Popup.ahk - "menu on selection": detects selected text and shows a small bar
;
; Detection: 1) mouse gesture (drag, double/triple click, shift+click) or keyboard
; selection (shift+arrows, Ctrl+A) schedules a check. 2) The check reads the selection
; through UI Automation (no clipboard involved). 3) Only if "Compatibility mode" is on,
; Ctrl+C is used as a fallback after a mouse selection.
; The bar never takes focus, so the selection stays intact.
; ============================================================================

ApplyPopupHooks() {
    state := SettingBool("popup.enabled") ? "On" : "Off"
    Hotkey("~LButton", OnPopMouseDown, state)
    Hotkey("~LButton Up", OnPopMouseUp, state)
    Hotkey("~Esc", HidePopup, state)
    for k in ["Left", "Right", "Up", "Down", "Home", "End"]
        try Hotkey("~+" k " Up", OnPopKeySelect, state)
    try Hotkey("~^a Up", OnPopKeySelect, state)
    if (state = "Off")
        HidePopup()
    SyncScreenReaderFlag()
}

; UIA.ahk used to switch on Windows' system-wide "screen reader is running" flag by itself.
; Some programs react to it (Word draws selected text in inverted colors), so it is now OFF
; unless the user asks for it (popup.screen_reader_flag, needed only by VS Code and other
; Electron apps). It is restored when Context Launcher exits.
SyncScreenReaderFlag() {
    want := SettingBool("popup.enabled") && SettingBool("popup.screen_reader_flag")
    if (want && !S.ScreenReaderOn) {
        try {
            S.ScreenReaderPrev := UIA.GetScreenReader()
            if !S.ScreenReaderPrev
                UIA.SetScreenReader(1)
            S.ScreenReaderOn := true
        }
    } else if (!want && S.ScreenReaderOn) {
        RestoreScreenReader()
    }
}

RestoreScreenReader(*) {
    if S.ScreenReaderOn {
        try {
            if !S.ScreenReaderPrev
                UIA.SetScreenReader(0)
        }
        S.ScreenReaderOn := false
    }
}

OnPopMouseDown(*) {
    MouseGetPos(&x, &y, &win)
    S.DownX := x, S.DownY := y
    if (S.Pop && win != S.Pop.Hwnd)
        HidePopup()
}

OnPopMouseUp(*) {
    MouseGetPos(&x, &y, &win)
    if (S.Pop && win = S.Pop.Hwnd)
        return                                  ; the click was on the bar itself
    dist := Max(Abs(x - S.DownX), Abs(y - S.DownY))
    now := A_TickCount
    if (now - S.LastUpTick <= DllCall("GetDoubleClickTime") && Abs(x - S.LastUpX) <= 4 && Abs(y - S.LastUpY) <= 4)
        S.Clicks += 1
    else
        S.Clicks := 1
    S.LastUpTick := now, S.LastUpX := x, S.LastUpY := y
    if (dist >= 8 || S.Clicks >= 2 || GetKeyState("Shift", "P"))
        ScheduleDetect(true, x, y)
}

OnPopKeySelect(*) {
    MouseGetPos(&x, &y)
    ScheduleDetect(false, x, y)
}

ScheduleDetect(byMouse, x, y) {
    S.ByMouse := byMouse
    S.UpX := x, S.UpY := y
    SetTimer(DetectSelection, -Max(50, SettingNum("popup.delay_ms", 200)))
}

DetectSelection(*) {
    if (S.Detecting || !SettingBool("popup.enabled"))
        return
    S.Detecting := true
    try {
        hwnd := WinExist("A")
        if (!hwnd || WinGetPID("ahk_id " hwnd) = ProcessExist())
            return                              ; nothing active, or our own window
        proc := WinGetProcessName("ahk_id " hwnd)
        if IsExcludedProgram(proc)
            return
        text := "", rect := ""
        TryUiaSelection(&text, &rect)
        if (text = "" && S.ByMouse && SettingBool("popup.use_clipboard_probe"))
            text := ProbeSelectionViaClipboard()
        text := Trim(text, " `t`r`n")
        if (StrLen(text) < SettingNum("popup.min_chars", 2)) {
            HidePopup()
            return
        }
        try S.OriginalClipboardText := A_Clipboard
        catch
            S.OriginalClipboardText := ""
        S.SelectedText := text
        copied := false
        if SettingBool("popup.auto_copy")
            copied := CopyToClipboard(text)
        ShowPopup(text, rect, hwnd, copied)
    } catch Error as err {
        Log("Selection detection failed: " err.Message)
    } finally {
        S.Detecting := false
    }
}

IsExcludedProgram(proc) {
    for line in StrSplit(Setting("popup.excluded_programs", ""), "`n", "`r") {
        if (Trim(line) != "" && StrLower(Trim(line)) = StrLower(proc))
            return true
    }
    return false
}

; ---- reading the selection ----------------------------------------------------------
; Looks at the focused element and at the element under the mouse (this also wakes up
; the accessibility tree of Chromium browsers) and walks up a few parents.
TryUiaSelection(&text, &rect) {
    text := "", rect := ""
    cands := []
    try cands.Push(UIA.GetFocusedElement())
    try cands.Push(UIA.ElementFromPoint())
    for el in cands {
        cur := el
        Loop 5 {
            try {
                if cur.IsPassword
                    return                      ; never read password fields
            }
            try {
                sels := cur.TextPattern.GetSelection()
                if (sels.Length > 0) {
                    r := sels[1]
                    t := r.GetText(-1)
                    if (t != "") {
                        text := t
                        try {
                            rs := r.GetBoundingRectangles()
                            if (rs.Length > 0)
                                rect := rs[1]
                        }
                        return
                    }
                }
            }
            try
                cur := cur.Parent
            catch
                break
        }
    }
}

ProbeSelectionViaClipboard() {
    saved := ClipboardAll()
    A_Clipboard := ""
    Send("^c")
    ok := ClipWait(Max(SettingNum("settings.copy_timeout_ms", 1000), 400) / 1000)
    t := ok ? A_Clipboard : ""
    A_Clipboard := saved
    return t
}

CopyToClipboard(text) {
    try {
        A_Clipboard := text
        return true
    } catch {
        return false
    }
}

; ---- the bar -----------------------------------------------------------------------------
ShowPopup(sel, rect, sourceHwnd, copied) {
    HidePopup()
    entries := TopEntries(sel, SettingNum("popup.max_buttons", 3))
    showCopy := SettingBool("popup.show_copy_button")
    if (!showCopy && entries.Length = 0 && S.MenuModel.Length = 0)
        return
    th := BarTheme()
    g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000")   ; no-activate: keeps the selection and its colors
    g.BackColor := th["bg"]
    g.MarginX := 5
    g.MarginY := 4
    g.SetFont("s10 c" . th["text"], "Segoe UI")
    S.PopBtns := Map()
    S.PopTheme := th
    S.PopHovered := 0
    S.PopCopyBtn := ""
    first := true
    if showCopy {
        S.PopCopyBtn := PopAddButton(g, th, first, "Copy", "w66")
        S.PopCopyBtn.OnEvent("Click", PopCopyClick.Bind(sel))
        first := false
    }
    for entry in entries {
        label := StrReplace(Trim(Fld(entry, "name")), "&", "")
        btn := PopAddButton(g, th, first, label, "")
        btn.OnEvent("Click", PopEntryClick.Bind(entry, sel))
        first := false
    }
    more := PopAddButton(g, th, first, Chr(0xE712), "w36")      ; "more" glyph of Segoe MDL2 Assets
    more.SetFont("s11", "Segoe MDL2 Assets")
    more.OnEvent("Click", PopMoreClick.Bind(sel))
    g.Show("AutoSize Hide")
    g.GetPos(, , &w, &h)
    PlacePopup(w, h, rect, &px, &py)
    StyleBar(g, w, h, th)
    g.Show("x" . px . " y" . py . " NoActivate")
    S.Pop := g
    S.PopSel := sel
    S.PopSourceHwnd := sourceHwnd
    SetTimer(PopWatch, 250)
    SetTimer(PopHover, 40)
    hideMs := SettingNum("popup.autohide_ms", 6000)
    if (hideMs > 0)
        SetTimer(HidePopup, -hideMs)
    if (copied && SettingBool("popup.copy_notice"))
        ShowCopiedNotice(px, py)
}

; A flat button: a text control whose background changes on hover. Thin lines separate the buttons.
PopAddButton(g, th, first, label, width) {
    pos := ""
    if !first {
        g.AddText("x+2 yp+6 w1 h18 Background" . th["sep"])
        pos := "x+2 yp-6 "
    }
    text := (width = "") ? "  " . label . "  " : label
    ctl := g.AddText(pos . "h30 0x200 Center Background" . th["bg"] . " " . width, text)
    S.PopBtns[ctl.Hwnd] := ctl
    return ctl
}

; Follows the Windows light/dark setting.
BarTheme() {
    light := 1
    try light := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1)
    if light
        return Map("bg", "FFFFFF", "border", "D5D9E2", "text", "1B1F27", "hover", "EAEEF8", "accent", "1F7A4D", "sep", "E3E6EC", "dim", "8A92A0")
    return Map("bg", "2B2E36", "border", "454957", "text", "ECEFF5", "hover", "3B3F4B", "accent", "6FD59B", "sep", "3D414C", "dim", "7C8494")
}

ColorRef(hex) {
    r := Integer("0x" . SubStr(hex, 1, 2))
    gr := Integer("0x" . SubStr(hex, 3, 2))
    b := Integer("0x" . SubStr(hex, 5, 2))
    return (b << 16) | (gr << 8) | r
}

; Rounded corners, thin border, soft shadow.
;  Windows 11: the system rounds the window (DWM) and draws the border.
;  Windows 10: a rounded window region and a hand-drawn 1px border.
StyleBar(g, w, h, th) {
    hwnd := g.Hwnd
    try DllCall("SetClassLongPtr", "ptr", hwnd, "int", -26, "ptr", DllCall("GetClassLongPtr", "ptr", hwnd, "int", -26, "ptr") | 0x20000, "ptr")   ; CS_DROPSHADOW
    if (VerCompare(A_OSVersion, "10.0.22000") >= 0) {
        pref := 2                                            ; DWMWCP_ROUND
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "int", 33, "int*", &pref, "int", 4)
        bc := ColorRef(th["border"])
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "int", 34, "uint*", &bc, "int", 4)
    } else {
        w1 := w - 1
        h1 := h - 1
        g.AddText("x0 y0 w" . w . " h1 Background" . th["border"])
        g.AddText("x0 y" . h1 . " w" . w . " h1 Background" . th["border"])
        g.AddText("x0 y0 w1 h" . h . " Background" . th["border"])
        g.AddText("x" . w1 . " y0 w1 h" . h . " Background" . th["border"])
        rgn := DllCall("gdi32\CreateRoundRectRgn", "int", 0, "int", 0, "int", w + 1, "int", h + 1, "int", 18, "int", 18, "ptr")
        DllCall("user32\SetWindowRgn", "ptr", hwnd, "ptr", rgn, "int", 1)
    }
}

PopHover(*) {
    if !S.Pop {
        SetTimer(PopHover, 0)
        return
    }
    hov := 0
    try {
        MouseGetPos(, , &win, &hc, 2)
        if (win = S.Pop.Hwnd && S.PopBtns.Has(hc))
            hov := hc
    }
    if (hov = S.PopHovered)
        return
    if (S.PopHovered && S.PopBtns.Has(S.PopHovered))
        SetBtnBg(S.PopBtns[S.PopHovered], S.PopTheme["bg"])
    if hov
        SetBtnBg(S.PopBtns[hov], S.PopTheme["hover"])
    S.PopHovered := hov
}

SetBtnBg(ctl, hex) {
    try {
        ctl.Opt("Background" . hex)
        ctl.Redraw()
    }
}

PlacePopup(w, h, rect, &px, &py) {
    if IsObject(rect) {
        px := rect.x
        py := rect.y - h - 8                    ; above the selection
        WorkAreaAt(px, rect.y, &l, &t, &r, &b)
        if (py < t)
            py := rect.y + rect.h + 8           ; no room above: below the selection
    } else {
        px := S.UpX - w // 2                     ; fallback: above the mouse pointer
        py := S.UpY - h - 24
        WorkAreaAt(S.UpX, S.UpY, &l, &t, &r, &b)
        if (py < t)
            py := S.UpY + 24
    }
    px := Max(l, Min(px, r - w))
    py := Max(t, Min(py, b - h))
}

WorkAreaAt(x, y, &l, &t, &r, &b) {
    MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
    Loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, &ml, &mt, &mr, &mb)
        if (x >= ml && x < mr && y >= mt && y < mb) {
            l := ml, t := mt, r := mr, b := mb
            return
        }
    }
}

ShowCopiedNotice(px, py) {
    if S.PopCopyBtn {
        SetCopiedState(true)
        SetTimer(PopCopyRevert, -1800)
    } else {
        ToolTip("✓ Copied", px, py - 26)
        SetTimer(() => ToolTip(), -1500)
    }
}

SetCopiedState(on) {
    if !S.PopCopyBtn
        return
    try {
        S.PopCopyBtn.Text := on ? "✓ Copied" : "Copy"
        S.PopCopyBtn.SetFont("c" . (on ? S.PopTheme["accent"] : S.PopTheme["text"]))
    }
}

PopCopyRevert(*) {
    SetCopiedState(false)
}

PopCopyClick(sel, ctl, *) {
    if CopyToClipboard(sel) {
        if SettingBool("popup.copy_notice") {
            SetCopiedState(true)
            SetTimer(PopCopyRevert, -1800)
        }
    }
}

PopEntryClick(entry, sel, *) {
    S.SelectedText := sel
    HidePopup()
    ExecuteEntry(entry)
}

PopMoreClick(sel, *) {
    S.SelectedText := sel
    x := 0, y := 0
    try S.Pop.GetPos(&x, &y, , &h)
    catch
        h := 0
    HidePopup()
    ShowFullMenu(sel, x, y + h + 2)
}

PopWatch(*) {
    if !S.Pop {
        SetTimer(PopWatch, 0)
        return
    }
    active := WinExist("A")
    if (active != S.PopSourceHwnd && active != S.Pop.Hwnd)
        HidePopup()
}

HidePopup(*) {
    SetTimer(PopWatch, 0)
    SetTimer(PopHover, 0)
    SetTimer(HidePopup, 0)
    if S.Pop {
        try S.Pop.Destroy()
        S.Pop := ""
    }
    S.PopCopyBtn := ""
    S.PopBtns := Map()
}
