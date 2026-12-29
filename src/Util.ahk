; ============================================================================
; Util.ahk - shared state, settings access and small helpers
; ============================================================================

; All mutable state lives here (avoids scattered "global" declarations).
class S {
    static Structure := ""
    static Values := Map()
    static MenuModel := []
    static UserStamp := ""
    static SelectedText := ""
    static OriginalClipboardText := ""
    static ActiveHotkey := ""
    ; popup / selection detection
    static Pop := ""
    static PopSel := ""
    static PopCopyBtn := ""
    static PopSourceHwnd := 0
    static PopBtns := Map()
    static PopHovered := 0
    static PopTheme := Map()
    static ScreenReaderOn := false
    static ScreenReaderPrev := 0
    static Detecting := false
    static ByMouse := true
    static DownX := 0
    static DownY := 0
    static UpX := 0
    static UpY := 0
    static LastUpTick := 0
    static LastUpX := 0
    static LastUpY := 0
    static Clicks := 0
}

; ---- paths -----------------------------------------------------------------
DataDir() => A_AppData "\ContextLauncher"
UserPath() => A_AppData "\ContextLauncher\user.json"       ; written by the settings window
ManagedPath() => A_AppDataCommon "\ContextLauncher\managed.json"  ; optional, set by an administrator
UiStatePath() => A_AppData "\ContextLauncher\ui-state.json"     ; advanced switch, column widths (written by the settings page)
WindowIniPath() => A_AppData "\ContextLauncher\window.ini"      ; settings window size and position
StateIniPath() => A_AppData "\ContextLauncher\state.ini"        ; which one-time migrations have run
LogPath() => A_AppData "\ContextLauncher\ContextLauncher.log"

; ---- settings access ---------------------------------------------------------
Setting(key, default := "") => S.Values.Has(key) ? S.Values[key] : default
SettingBool(key, default := false) => !!Setting(key, default)
SettingNum(key, default := 0) {
    v := Setting(key, default)
    return IsNumber(v) ? v + 0 : default
}
; Field of a list row (Map). Rows use plain keys: enabled, name, actionType, target, showFor, icon.
Fld(row, name, default := "") => (row is Map && row.Has(name)) ? row[name] : default

; ---- messages / log ------------------------------------------------------------
Notify(text) {
    try TrayTip(text, "Context Launcher")
}
Log(text) {
    if !SettingBool("settings.debug")
        return
    try {
        DirCreate(DataDir())
        FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " text "`n", LogPath(), "UTF-8")
    }
}

; ---- text helpers ----------------------------------------------------------------
ExpandEnv(str) {
    if !InStr(str, "%")
        return str
    size := DllCall("ExpandEnvironmentStrings", "str", str, "ptr", 0, "uint", 0, "uint")
    if (size = 0)
        return str
    buf := Buffer(size * 2)
    DllCall("ExpandEnvironmentStrings", "str", str, "ptr", buf, "uint", size, "uint")
    return StrGet(buf)
}

UrlEncode(str, plusForSpace := false) {
    result := ""
    bytes := Buffer(StrPut(str, "UTF-8"))
    StrPut(str, bytes, "UTF-8")
    loop bytes.Size - 1 {
        b := NumGet(bytes, A_Index - 1, "UChar")
        if (b = 32 && plusForSpace)
            result .= "+"
        else if ((b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b = 45 || b = 46 || b = 95 || b = 126)
            result .= Chr(b)
        else
            result .= "%" Format("{:02X}", b)
    }
    return result
}

; Turns every kind of Unicode space (no-break, thin, ideographic, line/paragraph separators, tabs,
; line breaks) into one plain space, turns zero-width spaces into word breaks and removes other
; invisible characters, so a selection that looks like "abc cde" is always searched as two words.
NormalizeSearchText(str) {
    str := StrReplace(str, Chr(0x200B), " ")      ; zero-width space marks a word break
    str := RegExReplace(str, "[\x{200C}\x{200D}\x{2060}\x{FEFF}\x{00AD}]", "")
    str := RegExReplace(str, "[\s\x{00A0}\x{1680}\x{2000}-\x{200A}\x{2028}\x{2029}\x{202F}\x{205F}\x{3000}]+", " ")
    return Trim(str)
}

; Fills {urlencoded} in a web address. Inside the query string (after "?") a space becomes "+",
; which every search engine understands; elsewhere it becomes %20.
FillUrlTemplate(tpl, txt) {
    txt := NormalizeSearchText(txt)
    p := InStr(tpl, "{urlencoded}")
    q := InStr(tpl, "?")
    plus := (p && q && q < p)
    return StrReplace(tpl, "{urlencoded}", UrlEncode(txt, plus))
}

; Lists the code points of unusual characters (for the debug log only).
DescribeText(str) {
    out := ""
    for ch in StrSplit(str) {
        c := Ord(ch)
        if (c < 32 || c > 126)
            out .= Format("U+{:04X} ", c)
    }
    return "len=" StrLen(str) (out != "" ? " special: " Trim(out) : "")
}

; Put a value into a command line as ONE argument (Windows CommandLineToArgvW rules).
QuoteArg(v) => '"' EscapeInQuotes(v) '"'
EscapeInQuotes(v) {
    v := RegExReplace(v, "[\r\n]+", " ")
    v := RegExReplace(v, '(\\*)"', '$1$1\"')
    return RegExReplace(v, "(\\+)$", "$1$1")
}

; Does the selected text look like...
MatchesShowFor(kind, text) {
    t := Trim(text, ' `t`r`n"')
    switch StrLower(kind) {
        case "", "any":
            return true
        case "selected":
            return t != ""
        case "url":
            return !!RegExMatch(t, "i)^(https?://|www\.)\S+$") || !!RegExMatch(t, "i)^[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}(/\S*)?$")
        case "email":
            return !!RegExMatch(t, "i)^[^\s@]+@[^\s@]+\.[^\s@]{2,}$")
        case "number":
            return !!RegExMatch(t, "^\d[\d\s.,_-]*$")
        case "path":
            return !!RegExMatch(t, 'i)^([a-z]:\\|\\\\|%[a-z_]+%\\)[^<>|?*"]*$')
        default:
            return true
    }
}
