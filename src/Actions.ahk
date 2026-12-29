; ============================================================================
; Actions.ahk - what happens when a menu entry is chosen
; ============================================================================

ExecuteEntry(entry, *) {
    try {
        actionType := StrLower(Trim(Fld(entry, "actionType", "")))
        target := Trim(Fld(entry, "target", ""))
        Log("Action " actionType " target=" target)
        switch actionType {
            case "browser":
                OpenInBrowser(S.SelectedText)
            case "url":
                LaunchBrowser(ResolveText(ExpandEnv(target)))
            case "program":
                RunProgram(target)
            case "powershell":
                RunPowerShell(target)
            case "folder":
                OpenFolder(ResolveText(ExpandEnv(target)))
            default:
                MsgBox("Unknown action type: " actionType, "Context Launcher", 48)
        }
    } catch Error as err {
        Log("Action failed: " err.Message)
        MsgBox("Action failed:`n`n" err.Message, "Context Launcher", 48)
    }
}

; Replaces {text}, {urlencoded}, {clipboard}, {date} for web addresses and folder paths.
ResolveText(tpl) {
    txt := Trim(S.SelectedText, ' `t`r`n"')
    out := FillUrlTemplate(tpl, txt)
    out := StrReplace(out, "{text}", txt)
    out := StrReplace(out, "{clipboard}", S.OriginalClipboardText)
    out := StrReplace(out, "{date}", FormatTime(, "yyyy-MM-dd"))
    return out
}

; ---- browser ---------------------------------------------------------------------
OpenInBrowser(text) {
    text := Trim(text, ' `t`r`n')
    if (text = "")
        return
    if RegExMatch(text, "i)^https?://\S+$") {
        LaunchBrowser(text)
        return
    }
    if RegExMatch(text, "i)^[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}(/\S*)?$") {
        LaunchBrowser("https://" text)
        return
    }
    provider := Setting("settings.search_provider", "https://www.google.com/search?q={urlencoded}")
    Log("Search text: " DescribeText(text))
    LaunchBrowser(FillUrlTemplate(provider, text))
}

LaunchBrowser(url) {
    url := Trim(url)
    ; Only web addresses are opened here, never arbitrary files or programs.
    if !RegExMatch(url, "i)^https?://\S+$")
        throw Error("Only http:// and https:// addresses can be opened by this action:`n" url)
    url := StrReplace(url, '"', "%22")
    Log("Opening: " url)
    browser := Trim(ExpandEnv(Setting("settings.browser", "")))
    if (browser = "")
        Run(url)
    else
        Run('"' browser '" "' url '"')
}

; ---- program / PowerShell ----------------------------------------------------------
; Target = program path, then optional arguments. Example:
;   C:\Program Files\App\app.exe --open {text}
RunProgram(target) {
    SplitCommand(ExpandEnv(target), &exePath, &args)
    CheckPathPart(exePath)
    cmd := '"' exePath '"'
    if (args != "")
        cmd .= " " SubstituteArgs(args)
    CheckCommandLength(cmd)
    Run(cmd)
}

; Windows itself limits a command line to 32767 characters; say so instead of failing silently.
CheckCommandLength(cmd) {
    if (StrLen(cmd) > 32000)
        throw Error("The selected text is too long to pass to a program (Windows allows about 32,000 characters on a command line). Use a web, folder or copy action instead.")
}

RunPowerShell(target) {
    SplitCommand(ExpandEnv(target), &scriptPath, &args)
    CheckPathPart(scriptPath)
    cmd := 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' scriptPath '"'
    if (args != "")
        cmd .= " " SubstituteArgs(args)
    CheckCommandLength(cmd)
    Run(cmd)
}

CheckPathPart(p) {
    if (p = "")
        throw Error("The target is empty.")
    if RegExMatch(p, "\{(text|clipboard|urlencoded)\}")
        throw Error("{text} and {clipboard} can only be used in the arguments, not in the program or script path.")
}

; Splits "C:\Program Files\App\app.exe --flag" into path and arguments.
SplitCommand(cmd, &path, &args) {
    cmd := Trim(cmd)
    path := cmd, args := ""
    if (SubStr(cmd, 1, 1) = '"') {
        close := InStr(cmd, '"', , 2)
        if close {
            path := SubStr(cmd, 2, close - 2)
            args := Trim(SubStr(cmd, close + 1))
            return
        }
    }
    if RegExMatch(cmd, "i)^(.+?\.(?:exe|com|bat|cmd|ps1|lnk|msi|vbs))(?=\s|$)\s*(.*)$", &m) {
        path := m[1], args := m[2]
        return
    }
    if RegExMatch(cmd, "^(\S+)\s*(.*)$", &m)
        path := m[1], args := m[2]
}

; Each variable becomes exactly ONE argument, so selected text can never add extra
; arguments or commands. Placeholders you already wrapped in "quotes" are escaped in place.
SubstituteArgs(tpl) {
    txt := Trim(S.SelectedText, " `t`r`n")
    clip := S.OriginalClipboardText
    vals := Map("text", txt, "urlencoded", UrlEncode(txt), "clipboard", clip, "date", FormatTime(, "yyyy-MM-dd"))
    out := ""
    pos := 1
    while RegExMatch(tpl, "\{(text|urlencoded|clipboard|date)\}", &m, pos) {
        out .= SubStr(tpl, pos, m.Pos - pos)
        before := SubStr(tpl, 1, m.Pos - 1)
        quotes := StrLen(before) - StrLen(StrReplace(before, '"'))
        v := vals[m[1]]
        out .= (Mod(quotes, 2) = 1) ? EscapeInQuotes(v) : QuoteArg(v)
        pos := m.Pos + m.Len
    }
    return out . SubStr(tpl, pos)
}

; ---- folder / file -------------------------------------------------------------------
OpenFolder(p) {
    p := Trim(p, ' `t`r`n"')
    if (p = "")
        throw Error("The target is empty.")
    if DirExist(p)
        Run('explorer.exe "' p '"')
    else if FileExist(p)
        Run('explorer.exe /select,"' p '"')
    else
        throw Error("Folder or file does not exist:`n" p)
}
