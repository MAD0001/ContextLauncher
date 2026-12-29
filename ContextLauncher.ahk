#Requires AutoHotkey v2.0
#SingleInstance Force

Persistent()
A_MaxHotkeysPerInterval := 99000000   ; never show the "too many hotkeys" dialog

; ============================================================================
; Context Launcher
;   Select text anywhere, press the shortcut (or use the bar that appears next to
;   the selection) and pick an action. Everything is configured in the settings
;   window (tray icon -> Settings), which is the Settings Component driven by
;   settings\ui_structure.json and settings\defaults.json.
; ============================================================================

; UIA.ahk would otherwise turn on Windows' "screen reader" flag system-wide, which changes how
; some programs draw (Word shows selected text in inverted colors). See popup.screen_reader_flag.
IUIAutomationActivateScreenReader := 0

#Include lib\Jxon.ahk
#Include lib\UIA.ahk
#Include lib\WebView2\WebView2.ahk
#Include src\Util.ahk
#Include src\Config.ahk
#Include src\Actions.ahk
#Include src\Menu.ahk
#Include src\ModernMenu.ahk
#Include src\Popup.ahk
#Include src\SettingsWindow.ahk

EnableThemedMenus()
OnExit(RestoreScreenReader)

CoordMode("Menu", "Screen")
CoordMode("Mouse", "Screen")
CoordMode("ToolTip", "Screen")

try {
    LoadConfiguration()
} catch Error as err {
    MsgBox("Context Launcher cannot start:`n`n" err.Message, "Context Launcher", 16)
    ExitApp()
}

TraySetIcon("img\icon.ico")
A_TrayMenu.Delete()
A_TrayMenu.Add("Settings…", SettingsWindow.Open)
A_TrayMenu.Add("Open settings folder", OpenDataFolder)
A_TrayMenu.Add("Reload configuration", (*) => ReloadConfiguration())
A_TrayMenu.Add()
A_TrayMenu.Add("Exit", (*) => ExitApp())
A_TrayMenu.Default := "Settings…"
A_IconTip := "Context Launcher`nSelect a text and press`nWindows key + Q"

ApplyConfiguration()
SetTimer(CheckConfigChanged, 2000)
Notify("Loaded successfully. Shortcut: " S.ActiveHotkey)
