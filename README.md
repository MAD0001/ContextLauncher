# Context Launcher

Licensed under the MIT License. See `LICENSE` for the full terms.

Press the shortcut (default **Win+Q**) to open the context menu, with or without selected text, and pick an action: search the web, open a program, run a script, open a folder. When text is selected, the menu uses that selection; when nothing is selected, it opens immediately with actions that do not require selected text.
Optionally, a small bar appears next to the selected text as soon as you select it (Settings > General > Menu on selection).

## Start
1. Install AutoHotkey v2. 
2. Download the whole repository and double-click `ContextLauncher.ahk`. 
3. Tray icon > **Settings…**

Settings are edited in a normal settings page (the Settings Component) inside a WebView2 window (needs the Microsoft Edge WebView2 Runtime, included in Windows 11 and current Windows 10).
Changes apply immediately. The window remembers its size, position and maximized state, the *Show advanced settings* switch, and the column widths of every list (all in `ui-state.json` in `%APPDATA%\ContextLauncher`; delete it to start fresh).

## Files
| File | Purpose |
|---|---|
| `settings/index.html` | Settings page. |
| `settings/style.css` | Settings page and shadow-DOM styles. |
| `settings/sc.min.js` | Settings Component library. |
| `settings/ui_structure.json` | What the settings page shows (tabs, fields, lists, tooltips). |
| `settings/defaults.json` | Shipped defaults. |
| `%APPDATA%\ContextLauncher\user.json` | The user's changes. Written by the settings window; a `.bak` of the previous version is kept. |
| `%ProgramData%\ContextLauncher\managed.json` | Optional administrator policy (overrides the user, shown as locked). |

Order: defaults < user < managed. Lists replace as a whole.

## The menu
* The configured shortcut opens the full context menu immediately, whether or not text is selected. Selection detection uses UI Automation and does not wait for the clipboard.
* Tabs that contain a menu list (a list with an Action column) become menu groups, in tab order.
* The **first** group (tab **Main Menu**) is the top level of the menu. Every other group is a **submenu named after its tab**. Tabs without menu lists (General) are ignored.
* Several lists in one tab are separated by a line.
* Reorder entries by dragging the handle at the start of a row (keyboard: focus the handle and press Up/Down, or Alt+Up/Alt+Down in a row). Drag the line between column headers to resize a column; double-click it to restore the default widths of that list.
* Columns: **On**, **Name** (`&G` makes G a keyboard shortcut), **Action**, **Target**, **Show for**, **Icon**. **Show for** includes **Selected text**, which hides an entry when the shortcut is used without selected text.

| Action | Target |
|---|---|
| Browser (smart) | empty. Opens a web address or domain, otherwise searches with the Search address. |
| Web address | `https://…` with `{urlencoded}` where the selected text belongs. Only http(s) is ever opened. |
| Program | program path, then optional arguments: `C:\Program Files\App\app.exe --open {text}` |
| PowerShell script | `.ps1` path, then optional arguments |
| Folder or file | path, for example `%USERPROFILE%\{text}`; files are shown in Explorer |

Variables: `{text}`, `{urlencoded}`, `{clipboard}` (what was on the clipboard before), `{date}`. Environment variables like `%USERPROFILE%` work.
**Safety:** in programs and scripts each variable always becomes exactly one argument (quoted and escaped), and variables are not allowed in the program/script path, so selected text cannot start programs or add arguments.

## Menu on selection (Settings > General)
* **Show bar when text is selected**: off by default. A rounded bar with Copy, the first entries and a **⋯** button (full menu) appears above the selection. It follows the Windows light/dark setting, highlights buttons on hover, and does not take focus. It ignores mouse scrolling completely. It hides on click elsewhere, Esc, window change or after the configured time (milliseconds). On Windows 11 the system draws the rounded corners and border; on Windows 10 they are drawn by the app.
* **Show Copy button**, **Copy automatically on select**, **Show a short Copied notice** (the Copy button turns into "✓ Copied" for about two seconds; if the Copy button is hidden, a small tooltip is used).
  Auto-copy copies plain text only.
* Detection uses UI Automation (no clipboard). Works in most browsers, Office and standard text controls; terminals and some Java/Electron apps expose nothing. **Compatibility mode** presses Ctrl+C after a mouse selection as a fallback (fills clipboard history; off by default).
* "Never show in these programs" lists programs (terminals, Excel, password managers by default). Word (`WINWORD.EXE`) is on the default list because its selection bar clashes with Word's own mini toolbar. Elevated (administrator) windows are not reachable unless Context Launcher runs elevated too.
* **Selection colors:** Context Launcher does not normally change how programs draw their selection. The option "Support VS Code and other Electron apps" can enable the Windows screen-reader flag for compatibility; Context Launcher restores the previous setting when appropriate.
* Chrome/Edge may need accessibility to be active before they report a selection; if the bar never appears there, turn on Compatibility mode.

## Settings in the menu
**Show Settings in the menu** (General, on by default) adds a separated **Settings…** entry at the bottom of the full menu and of the bar's ⋯ menu, in both menu styles. If you turn it off, the tray icon still opens the settings.

## Menu look
Settings > General > **Menu style**:
* **Modern** (default): the full menu (shortcut and **⋯**) is drawn by the app, rounded and light/dark like the bar. Submenus open as a flyout. Mouse: hover and click. Keyboard: Up/Down, Left/Right, Enter, Esc; typing a letter jumps to the next entry starting with it, and entries named with `&X` run at once. Entry icons are not shown in this style.
* **Classic**: the standard Windows menu (follows dark mode; Windows 11 rounds it). Shows entry icons.
If the modern menu ever fails, the classic menu is used instead (see the log).

## Development without Windows
`python start.py` serves the settings page in a normal browser and saves
development changes to `settings/user.dev.json`. The settings UI can be tried
on any computer; Windows-only menu behavior requires Windows.

## Test checklist (first run on Windows)
1. Start: tray notice shows the shortcut. Select text, press the shortcut: menu appears; Google opens a search.
2. Settings…: change the shortcut to `^!q`: it works immediately, the old one no longer does.
3. Add a row (Tools tab), choose Action "Program", Target `notepad.exe`, click it in the menu.
4. Turn on "Show bar when text is selected"; select text in the browser and in Notepad: bar appears above it.
5. Try Copy button, auto-copy and the Copied notice; with Copy hidden the tooltip shows.
6. Turn on "Write a log file" and send `%APPDATA%\ContextLauncher\ContextLauncher.log` if something fails.

## Credits
UI Automation library: UIA-v2 by Descolada (MIT). WebView2 library, Promise
and ComVar: thqby/ahk2_lib (MIT). JSON reader: Jxon by cocobelgica (WTFPL).
Microsoft WebView2Loader.dll is bundled under its Microsoft redistribution
license. Exact third-party license texts and source links are in
`THIRD-PARTY-LICENSES.txt`.

## Contributing
Bug reports, feature requests, and proposed changes are welcome through
GitHub Issues or Pull Requests. Keep reports focused, include Windows/
AutoHotkey versions, and include steps to reproduce. This is a small personal
project, so response times are not guaranteed.

## Security
For a suspected vulnerability, use GitHub private vulnerability reporting
(Security Advisories) after the repository has it enabled. Do not publish
exploit details in a public issue. If private reporting is unavailable,
contact the repository owner through the GitHub profile linked from the
repository and request a private contact channel.


## Notes on text length, scrolling and search spacing

* **No text limit.** Selections of any length are read and copied. Only programs/PowerShell are bound by Windows' command-line limit (about 32,000 characters); a clear message appears if it is exceeded. Very large selections can take a moment.
* **Mouse wheel is ignored.** The app no longer listens to the wheel, and the "too many hotkeys" dialog is disabled.
* **Search spacing.** All kinds of spaces (no-break, thin, line breaks, zero-width) are normalised to one space, and spaces in a search query are sent as `+`. If a search still shows missing spaces, turn on *Debug* in General settings, repeat the search and send `%APPDATA%\ContextLauncher\ContextLauncher.log`; it lists the code points of unusual characters and the final URL.

