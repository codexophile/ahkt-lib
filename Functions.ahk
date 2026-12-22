#Requires AutoHotkey v2.0

;  MARK: Screen

/**
 * Resizes a window to fill a monitor, minus padding, so it is "almost maximized".
 * Optionally moves it to another monitor, or only calculates the dimensions
 * without touching the window.
 * 
 * Uses the monitor work area by default (excludes the taskbar). The window's
 * invisible resize borders on Windows 10/11 are compensated for, so the
 * *visible* window edges land exactly on the padded rectangle.
 * 
 * @param {String|Integer} [win="A"] Any WinTitle accepted by AHK ("A", "ahk_exe notepad.exe", an HWND, etc.).
 * @param {Integer} [whichMonitor=0] Target monitor number (as in AHK's `MonitorGet`). `0` means the monitor the window is currently on.
 * @param {Number|Object} [padding=20] Pixels of margin. Either one number for all sides, or an object such as `{left: 10, top: 20, right: 10, bottom: 20}` (omitted sides default to 0).
 * @param {Boolean} [dryRun=false] If true, the window is not moved or resized; only the dimensions are returned.
 * @param {Boolean} [useWorkArea=true] If true, use the monitor work area (excludes taskbar); if false, use the full monitor bounds.
 * @returns {{x: Integer, y: Integer, w: Integer, h: Integer, monitor: Integer}} Visible window rectangle (screen coordinates) plus the monitor number used.
 * @throws {TargetError} If the window cannot be found.
 * @throws {ValueError} If `whichMonitor` is invalid or the padding leaves no usable area.
 * @example
 * ; Almost-maximize the active window on its current monitor with 20px padding
 * AlmostMaximize()
 * @example
 * ; Send the active window to monitor 2, with 40px left/right and 10px top/bottom padding
 * AlmostMaximize("A", 2, {left: 40, right: 40, top: 10, bottom: 10})
 * @example
 * ; Only query the size, don't move anything
 * r := AlmostMaximize("ahk_exe notepad.exe", 1, 30, true)
 * MsgBox(r.w "x" r.h)
 */
AlmostMaximize(win := "A", whichMonitor := 0, padding := 20, dryRun := false, useWorkArea := true) {
   hwnd := WinExist(win)
   if !hwnd
      throw TargetError("Window not found: " win)

   ; A maximized/minimized window ignores WinMove, so restore it first (unless dry run).
   minMax := WinGetMinMax(hwnd)
   if !dryRun && minMax != 0 {
      WinRestore(hwnd)
      minMax := 0
   }

   ; Resolve the target monitor.
   count := MonitorGetCount()
   if whichMonitor = 0 {
      ; A minimized window has meaningless coordinates, so fall back to the primary monitor.
      mon := (minMax = -1) ? MonitorGetPrimary() : _AM_MonitorOfWindow(hwnd)
   } else if IsInteger(whichMonitor) && whichMonitor >= 1 && whichMonitor <= count {
      mon := whichMonitor
   } else {
      throw ValueError("Invalid monitor number (1-" count " available).", , whichMonitor)
   }

   if useWorkArea
      MonitorGetWorkArea(mon, &mL, &mT, &mR, &mB)
   else
      MonitorGet(mon, &mL, &mT, &mR, &mB)

   ; Normalize padding into four sides.
   if IsNumber(padding) {
      pL := pT := pR := pB := padding
   } else {
      pL := padding.HasProp("left") ? padding.left : 0
      pT := padding.HasProp("top") ? padding.top : 0
      pR := padding.HasProp("right") ? padding.right : 0
      pB := padding.HasProp("bottom") ? padding.bottom : 0
   }

   x := mL + pL
   y := mT + pT
   w := (mR - mL) - pL - pR
   h := (mB - mT) - pT - pB
   if w < 1 || h < 1
      throw ValueError("Padding is too large for the monitor.", , padding)

   if !dryRun {
      ; Two passes: when the window crosses to a monitor with a different DPI,
      ; Windows rescales it after the first move, so apply the target again.
      loop 2 {
         f := _AM_FrameOffsets(hwnd)
         WinMove(x - f.left, y - f.top, w + f.left + f.right, h + f.top + f.bottom, hwnd)
      }
   }

   return { x: x, y: y, w: w, h: h, monitor: mon }
}

/**
 * Moves the active window to a monitor.
 * 
 * The window is placed in the monitor work area, which excludes the taskbar.
 * A maximized or minimized window is restored before it is moved. Set
 * `maximized` to true to maximize it on the target monitor afterwards.
 * 
 * @param {Integer} monitorIndex Target monitor number (1-based, as in `MonitorGet`).
 * @param {Boolean} [centered=true] If true, center the window in the target work area; otherwise place it at the work area's top-left corner.
 * @param {Boolean} [maximized=false] If true, maximize the window after moving it.
 * @returns {Integer} The window handle that was moved.
 * @throws {TargetError} If there is no active window.
 * @throws {ValueError} If `monitorIndex` is invalid.
 * @example
 * ; Move the active window to monitor 2 and center it
 * MoveWindowToMonitor(2)
 * @example
 * ; Move the active window to monitor 1 and maximize it
 * MoveWindowToMonitor(1, , true)
 */
MoveWindowToMonitor(monitorIndex, Window := "A", centered := true, maximized := false) {

   try {
      hwnd := WinGetID(Window)
   } catch {
      return
   }
   hwnd := WinGetID(Window)
   if !hwnd
      throw TargetError("No active window.")

   monitorCount := MonitorGetCount()
   if !IsInteger(monitorIndex) || monitorIndex < 1 || monitorIndex > monitorCount
      throw ValueError("Invalid monitor number (1-" monitorCount " available).", , monitorIndex)

   minMax := WinGetMinMax(hwnd)
   if minMax != 0
      WinRestore(hwnd)

   WinGetPos(, , &windowWidth, &windowHeight, hwnd)
   MonitorGetWorkArea(monitorIndex, &monitorLeft, &monitorTop, &monitorRight, &monitorBottom)

   if centered {
      x := monitorLeft + ((monitorRight - monitorLeft) - windowWidth) // 2
      y := monitorTop + ((monitorBottom - monitorTop) - windowHeight) // 2
   } else {
      x := monitorLeft
      y := monitorTop
   }

   WinMove(x, y, , , hwnd)
   if maximized
      WinMaximize(hwnd)

   return hwnd
}

/**
 * Finds the monitor that contains the window's center point, or the nearest
 * monitor if the center is off-screen.
 * 
 * @param {Integer} hwnd Window handle.
 * @returns {Integer} Monitor number (1-based, as in AHK's `MonitorGet`).
 */
_AM_MonitorOfWindow(Window := "A") {
   try {
      hwnd := WinGetID(Window)
   } catch {
      return 0
   }
   WinGetPos(&wx, &wy, &ww, &wh, hwnd)
   cx := wx + ww // 2
   cy := wy + wh // 2

   best := MonitorGetPrimary()
   bestDist := 0x7FFFFFFF
   loop MonitorGetCount() {
      MonitorGet(A_Index, &l, &t, &r, &b)
      ; Distance from the point to the monitor rectangle (0 if inside).
      dx := Max(l - cx, 0, cx - r)
      dy := Max(t - cy, 0, cy - b)
      dist := dx * dx + dy * dy
      if dist < bestDist {
         bestDist := dist
         best := A_Index
         if dist = 0
            break
      }
   }
   return best
}

/**
 * Gets the next visible, titled top-level window below the active one in
 * z-order, skipping any window that matches one of the exclusions.
 * 
 * @param {Array<String|Integer>} [exclusions=[]] - Windows to skip. Each item is
 *   either a WinTitle string (any AHK criteria, e.g. `"ahk_exe explorer.exe"`,
 *   `"ahk_class Shell_TrayWnd"`, `"Untitled - Notepad"`, or combinations such as
 *   `"ahk_class Chrome_WidgetWin_1 ahk_exe chrome.exe"`) or a numeric HWND.
 * @returns {Integer} The HWND of the first non-excluded window below the active
 *   one, or 0 if none is found.
 * 
 * @example
 * ; Skip the taskbar and any Explorer window
 * hwnd := GetPreviousByZOrder(["ahk_class Shell_TrayWnd", "ahk_exe explorer.exe"])
 * 
 * @example
 * ; Skip this script's own GUI (by HWND) and Spotify
 * hwnd := GetPreviousByZOrder([myGui.Hwnd, "ahk_exe Spotify.exe"])
 */
GetPreviousByZOrder(exclusions := []) {
   active := WinExist("A")
   seenActive := false

   for hwnd in WinGetList() {
      if (hwnd = active) {
         seenActive := true
         continue
      }
      if (!seenActive)
         continue
      if (WinGetTitle(hwnd) = "" || (WinGetExStyle(hwnd) & 0x80)) ; untitled or WS_EX_TOOLWINDOW
         continue
      if (IsExcludedWindow(hwnd, exclusions))
         continue
      return hwnd
   }
   return 0
}

/**
 * Checks whether a window matches any entry in an exclusion list.
 * 
 * @param {Integer} hwnd - The window handle to test.
 * @param {Array<String|Integer>} exclusions - WinTitle strings and/or numeric HWNDs.
 * @returns {Boolean} True if the window matches at least one exclusion.
 */
IsExcludedWindow(hwnd, exclusions) {
   for item in exclusions {
      criteria := IsInteger(item) ? "ahk_id " item : item
      ; Combining with ahk_id tests only this specific window against the criteria
      if WinExist(criteria " ahk_id " hwnd)
         return true
   }
   return false
}

; Example: Ctrl+Alt+P goes back, ignoring the taskbar and Explorer
^!p:: {
   if (hwnd := GetPreviousByZOrder(["ahk_class Shell_TrayWnd", "ahk_exe explorer.exe"]))
      WinActivate("ahk_id " hwnd)
}

/**
 * Measures the invisible border Windows adds around a window (the difference
 * between the rectangle `WinGetPos` reports and the visible frame bounds).
 * Returns zeros if the DWM query fails.
 * 
 * @param {Integer} hwnd Window handle.
 * @returns {{left: Integer, top: Integer, right: Integer, bottom: Integer}} Invisible border thickness on each side, in pixels.
 */
_AM_FrameOffsets(hwnd) {
   WinGetPos(&x, &y, &w, &h, hwnd)
   rect := Buffer(16, 0)
   ; DWMWA_EXTENDED_FRAME_BOUNDS = 9; returns an HRESULT (0 = success).
   hr := DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 9, "Ptr", rect, "UInt", 16, "UInt")
   if hr != 0
      return { left: 0, top: 0, right: 0, bottom: 0 }

   fL := NumGet(rect, 0, "Int")
   fT := NumGet(rect, 4, "Int")
   fR := NumGet(rect, 8, "Int")
   fB := NumGet(rect, 12, "Int")
   return { left: fL - x, top: fT - y, right: (x + w) - fR, bottom: (y + h) - fB }
}

MouseGetX() {
   MouseGetPos(&x)
   return x
}

MouseGetY() {
   MouseGetPos(, &y)
   return y
}

;  MARK: Array

ArrayIncludes(arr, value, isRegex := false) {
   for element in arr {
      if isRegex {
         if RegExMatch(element, value, &MatchObj)
            return MatchObj
      } else {
         if (element = value)
            return true
      }
   }
   return false
}

ArrayJoin(arr, delimiter := " ") {
   result := ""
   for index, element in arr {
      if (index > 1)
         result .= delimiter
      result .= element
   }
   return result
}

;  MARK: File system

GetPwshPath() {
   DefaultPath := GetAppDataPath() "\Local\Microsoft\WindowsApps\pwsh.exe"
   if (FileExist(DefaultPath))
      return DefaultPath
   MsgBox("PowerShell executable not found at: " DefaultPath "`nPlease install PowerShell Core (pwsh) and try again.")
   return
}

IsVideoFile(ext) {
   static videoExts := Map(
      "mp4", true, "mkv", true, "mov", true, "avi", true, "webm", true,
      "m4v", true, "wmv", true, "flv", true, "mpg", true, "mpeg", true,
      "mts", true, "m2ts", true, "ts", true, "3gp", true, "f4v", true
   )
   if !IsSet(ext)
      return false
   extLower := StrLower(ext)
   return videoExts.Has(extLower)
}

;  MARK: Gui

CustomPrompt(BodyText := '', Title := '', OptionsTexts*) {

   MyGui := Gui()
   MyGui.Title := Title

   MyGui.SetFont("s10")
   MyGui.Add("Text", , BodyText)

   for index, optionText in OptionsTexts {
      MyGui.Add("Button", 'v' OptionText, OptionText).OnEvent("Click", HandleButtonClick)
   }

   Result := ''
   HandleButtonClick(Control, null) {
      Result := Control.Name
      MyGui.Destroy()
   }

   MyGui.Show()
   WinWaitClose(MyGui)
   return Result

}

;  MARK: Keyboard

AllPressedPhysical(Keys*) {
   for key in Keys {
      if !GetKeyState(key, "P")
         return false
   }
   return true
}

AllNotPressedPhysical(Keys*) {
   for key in Keys {
      if GetKeyState(key, "P")
         return false
   }
   return true
}

AllNotPressed(Keys*) {
   for key in Keys {
      if GetKeyState(key)
         return false
   }
   return true
}

;  MARK: Explorer

RevealInExplorer(Path) {
   Run "explorer.exe /select, " Path
}

GetVivaldiPath() {
   Path1 := GetAppDataPath() "\Local\Vivaldi\Application\vivaldi.exe"
   Path2 := A_ProgramFiles "\Vivaldi\Application\vivaldi.exe"
   if (FileExist(Path1))
      return Path1
   if (FileExist(Path2))
      return Path2
   return ''
}

GetExplorerPath() {
   try
      explorerHwnd := WinGetID("ahk_class CabinetWClass")
   catch
      return
   for window in ComObject("Shell.Application").Windows {
      if (window.HWND == explorerHwnd) {
         return window.Document.Folder.Self.Path
      }
   }
   return ""
}

GetAppDataPath() {
   return StrReplace(A_AppData, '\roaming', , 0)
}

GetCurrentMediaFileName() {
   A_Clipboard := ""
   try {
      WinActivate("ahk_class PotPlayer64")
   } catch Error as e {
      return
   }
   ;? Pause is a cutom hotkey set in potplayer. If newly installed set the key to
   ;? Playback -> Playlist -> Add & Edit -> Copy
   ControlSend("{Pause}", , "ahk_class PotPlayer64")
   ClipWaitResult := ClipWait(3)
   if (ClipWaitResult) {
      RegExMatch(A_Clipboard, "\*PotPlayerPlayListItem\*	(.+?)", &MatchedFileName)
      return MatchedFileName.1
   }
   else {
      Sleep 1000
      return GetCurrentMediaFileName()
   }
}

GetShowMovieInfo(MediaFullName, &ShowMovieName := '', &Season := '', &Episode := '') {

   SplitPath(MediaFullName, , , , &MediaNameNoExt)
   ShowFound := RegExMatch(MediaNameNoExt, "i)s(\d\d)e(\d\d)", &SeasonAndEpisode)

   if (ShowFound) {

      ShowMovieName := Trim(RegExReplace(MediaNameNoExt, "i)s\d\de\d\d.*"))
      ShowMovieName := Trim(StrReplace(ShowMovieName, " ", "+"))
      ShowMovieName := Trim(StrReplace(ShowMovieName, "'", "+"))
      ; getting rid of the show year 👇🏻(if present) ; Matches -> (2024) or .2024.
      ShowMovieName := Trim(RegExReplace(ShowMovieName, "[\(\.]\d\d\d\d[\)\.]"))

      Season := LTrim(SeasonAndEpisode.1, "0")
      Episode := LTrim(SeasonAndEpisode.2, "0")

      return 'Show'

   }
   else {
      MovieFound := RegExMatch(MediaNameNoExt, "(\w+[.\s])+\d\d\d\d\.", &MovieName)
      if (MovieFound) {
         ShowMovieName := MovieName.0
         ShowMovieName := Trim(StrReplace(ShowMovieName, ".", "+"))
         return 'Movie'
      }
   }
}

;  MARK: Web

/**
 * Sends a synchronous HTTP request using the WinHttp COM object.
 * 
 * @param {String} requestUrl - Full URL to request, including scheme (e.g. "https://example.com/api").
 * @param {String} [httpMethod="GET"] - HTTP verb such as "GET", "POST", "PUT" or "DELETE".
 * @param {String} [requestBody=""] - Raw request body to send. Leave empty for GET requests.
 * @param {Map} [requestHeaders] - Map of header names to values, e.g. Map("Content-Type", "application/json").
 * @returns {{status: Integer, statusText: String, body: String, headers: String}}
 *          Object containing the HTTP status code, status text, response body text,
 *          and the raw response header block.
 * @throws {Error} Thrown by COM if the request cannot be completed (DNS failure, timeout, etc.).
 * @example
 * response := HttpFetch("https://httpbin.org/post", "POST", '{"name":"Jay"}', Map("Content-Type", "application/json"))
 * MsgBox response.status . "`n" . response.body
 */
HttpFetch(requestUrl, httpMethod := "GET", requestBody := "", requestHeaders := Map()) {
   winHttpRequest := ComObject("WinHttp.WinHttpRequest.5.1")
   winHttpRequest.Open(httpMethod, requestUrl, false)

   for headerName, headerValue in requestHeaders
      winHttpRequest.SetRequestHeader(headerName, headerValue)

   winHttpRequest.Send(requestBody)

   return {
      status: winHttpRequest.Status,
      statusText: winHttpRequest.StatusText,
      body: winHttpRequest.ResponseText,
      headers: winHttpRequest.GetAllResponseHeaders()
   }
}

GetDefaultBrowser() {
   ; Step 1: Get the ProgId of the default HTTP handler
   try {
      progId := RegRead(
         "HKEY_CURRENT_USER\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\http\UserChoice",
         "ProgId")
   } catch {
      return ""
   }

   ; Step 2: Resolve the ProgId to its shell open command
   try {
      command := RegRead("HKEY_CLASSES_ROOT\" progId "\shell\open\command")
   } catch {
      ; Some browsers register per-user instead of machine-wide
      try {
         command := RegRead("HKEY_CURRENT_USER\Software\Classes\" progId "\shell\open\command")
      } catch {
         return ""
      }
   }

   ; Step 3: Extract the executable path from the command string
   ; command looks like: "C:\Program Files\...\browser.exe" -- "%1"
   if RegExMatch(command, '^"([^"]+)"', &m)
      exePath := m[1]
   else
      exePath := Trim(StrSplit(command, " ")[1])

   return exePath
}

OpenUrlInBrowser(Url, BrowserName := "default", ProfileName := "LastUsed") {
   if (BrowserName = "Default" AND ProfileName = "LastUsed") {
      Run Url
      return
   }
   if (ProfileName = "LastUsed") {
      ProfileName := ""
   }
   ProfileName := Join(, "`"", [ProfileName])
   BrowserName := StrLower(BrowserName)
   switch (BrowserName) {
      case "vivaldi":
         BrowserPath := GetAppDataPath() "\Local\Vivaldi\Application\vivaldi.exe"
      case "chrome":
         BrowserPath := EnvGet('ProgramW6432') "\Google\Chrome\Application\chrome.exe"
      case "edge":
         BrowserPath := EnvGet('ProgramW6432') "\Microsoft\Edge\Application\msedge.exe"
      case "firefox":
         BrowserPath := EnvGet('ProgramW6432') "\Mozilla Firefox\firefox.exe"
      case "default":
         BrowserPath := GetDefaultBrowser()
      default:
         MsgBox "Unsupported browser: " BrowserName
         return
   }
   if InStr(BrowserPath, "firefox.exe") {
      BrowserName := "firefox"
   }
   if (BrowserName = "firefox") {
      BrowserCommandLine := "-P " ProfileName = "LastUsed" ? "" : ProfileName
   } else {
      BrowserCommandLine := "--profile-directory=" ProfileName
   }
   FinalCommand := Join(" ", , [BrowserPath, BrowserCommandLine, Url])
   ; MsgBox FinalCommand
   Run FinalCommand
}

RunInPrivateProfile(Url) {
   OpenUrlInBrowser(Url, "Chrome", "Profile 1")
   return
}

RunInMainProfile(Url) {
   browserPath := GetVivaldiPath()
   if (!browserPath) {
      MsgBox 'Vivaldi not found'
      return
   }
   BrowserCommandLine := browserPath " --profile-directory=`"Profile 1`" --disable-features=LockProfileCookieDatabase"
   Run browserPath ' ' Url
}

GoogleIflSiteSearch(site, Query) {
   UrlBase := "https://www.google.com/search?btnI=1&q=site:"
   Query := StrReplace(Query, ' ', '%20')
   FinalUrl := UrlBase site "+" Query
   Run FinalUrl
}

openInTrakt(GivenPath, Prompt := false) {

   Result := GetShowMovieInfo(GivenPath, &Name, &Season, &Episode)
   if (!Result) {
      MsgBox "Could not determine if the file is a show or movie."
      return
   }

   switch Result {
      case 'Show':
         Message := "Open " Name " S" Season "E" Episode " in Trakt?"
         Query := "shows/*/seasons/" Season "/episodes/" Episode "+inurl:(" Name ")"
      case 'Movie':
         Message := "Open " Name " in Trakt?"
         Query := "movies/+" Name
   }

   if (Prompt)
      Response := MsgBox(Message, , 36)
   if ( NOT Prompt OR Response = "Yes")
      GoogleIflSiteSearch("trakt.tv", Query)
   else
      return

}

;  MARK: Other

#Requires AutoHotkey v2.0

/**
 * Converts any value into a readable, indented string for debugging.
 * 
 * Expands `Array`, `Map` and object own properties recursively.
 * Dynamic properties are labelled but not invoked, to avoid side effects.
 * 
 * @param {Any} value - The value to describe.
 * @param {Integer} [maxDepth=5] - Maximum number of nesting levels to expand.
 * @param {Integer} [currentDepth=0] - Current recursion level. Leave as default.
 * @param {Map} [ancestorObjects] - Parent object addresses, used to detect circular references. Leave as default.
 * @returns {String} A readable representation of the value.
 * @example
 * MsgBox Stringify(Map("name", "Jay", "scores", [1, 2, 3]))
 */
Stringify(value, maxDepth := 5, currentDepth := 0, ancestorObjects := Map()) {
   if value is String
      return '"' value '"'
   if !IsObject(value)
      return String(value)

   typeName := Type(value)
   if value is Func
      return typeName " " value.Name
   if !(value is Object)  ; e.g. COM objects
      return typeName
   if ancestorObjects.Has(ObjPtr(value))
      return typeName " <circular>"
   if currentDepth >= maxDepth
      return typeName " <max depth>"

   ancestorObjects[ObjPtr(value)] := true
   indentation := ""
   loop currentDepth + 1
      indentation .= "    "
   memberLines := ""

   if value is Array {
      loop value.Length {
         elementText := value.Has(A_Index)
            ? Stringify(value[A_Index], maxDepth, currentDepth + 1, ancestorObjects)
            : "<unset>"
         memberLines .= indentation A_Index ": " elementText "`n"
      }
   } else if value is Map {
      for mapKey, mapValue in value
         memberLines .= indentation Stringify(mapKey, 1) ": "
         . Stringify(mapValue, maxDepth, currentDepth + 1, ancestorObjects) "`n"
   } else {
      for propertyName in value.OwnProps() {
         propertyDescriptor := value.GetOwnPropDesc(propertyName)
         propertyText := propertyDescriptor.HasOwnProp("Value")
            ? Stringify(propertyDescriptor.Value, maxDepth, currentDepth + 1, ancestorObjects)
            : "<dynamic property>"
         memberLines .= indentation propertyName ": " propertyText "`n"
      }
   }

   ancestorObjects.Delete(ObjPtr(value))
   closingIndentation := SubStr(indentation, 5)
   return typeName " {`n" memberLines closingIndentation "}"
}

pwsh(args*) {
   pwshPath := GetPwshPath()
   if !pwshPath
      MsgBox("PowerShell executable not found. Please install PowerShell Core (pwsh) and try again.")
   Run pwshPath " " ArrayJoin(args, " ")
}

/**
 * Parses command-line arguments in POSIX/GNU style.
 * 
 * Supported forms:
 * - `-v`              short flag
 * - `-abc`            combined short flags
 * - `-ofile.txt`      short option with attached value
 * - `-o file.txt`     short option with separate value
 * - `--verbose`       long flag
 * - `--out=file.txt`  long option with `=` value
 * - `--out file.txt`  long option with separate value
 * - `--`              end of options; the rest is positional
 * - `-`               lone dash, treated as positional
 * 
 * Long option names are matched case-insensitively. Short options are
 * case-sensitive (`-v` and `-V` are distinct).
 * 
 * @param {Map} spec Map of long option name (no dashes) to its definition.
 *   Each value may be:
 *   - a `String`: used as the option's description (flag, no short alias)
 *   - an object: `{short?: String, value?: Boolean, desc?: String}`, where
 *     `short` is a one-character alias and `value` is `true` if the option
 *     requires a value. `{}` means a plain flag.
 * @param {Array} [args=A_Args] The raw arguments to parse.
 * @returns {{options: Map, positional: Array}} `options` is a case-insensitive
 *   Map keyed by the spec's spelling of each name, with `true` for flags or the
 *   supplied string for value options. `positional` holds non-option arguments in order.
 * @throws {ValueError} On an unknown option, a missing value, or a value given to a flag.
 * @example
 * parsed := ParseArgs(Map(
 *     "Get-AllWindows", "List every window",
 *     "Output",         {short: "o", value: true}
 * ), ["--get-allwindows", "-o", "out.txt", "extra"])
 * MsgBox parsed.options.Has("get-allwindows")  ; 1
 * MsgBox parsed.options["Output"]              ; out.txt
 */
ParseArgs(spec, args := A_Args) {
   ; A lone string is treated as a single argument
   if !(args is Array)
      args := [args]

   ; Normalize the spec into case-insensitive lookups
   defs := Map()
   defs.CaseSense := false
   shortToName := Map()                 ; case-sensitive on purpose
   for name, def in spec {
      norm := { name: name, short: "", value: false, desc: "" }
      if def is String {
         norm.desc := def
      } else if IsObject(def) {
         if def.HasOwnProp("short")
            norm.short := def.short
         if def.HasOwnProp("value")
            norm.value := !!def.value
         if def.HasOwnProp("desc")
            norm.desc := def.desc
      }
      defs[name] := norm
      if norm.short != ""
         shortToName[norm.short] := name
   }

   result := { options: Map(), positional: [] }
   result.options.CaseSense := false

   i := 1
   while i <= args.Length {
      arg := args[i]

      ; "--" ends option parsing
      if arg == "--" {
         while ++i <= args.Length
            result.positional.Push(args[i])
         break
      }

      ; Long option: --name or --name=value
      if SubStr(arg, 1, 2) == "--" {
         body := SubStr(arg, 3)
         eq := InStr(body, "=")
         given := eq ? SubStr(body, 1, eq - 1) : body

         if !defs.Has(given)
            throw ValueError("Unknown option: --" given)

         def := defs[given]
         if def.value {
            if eq
               result.options[def.name] := SubStr(body, eq + 1)
            else if i < args.Length
               result.options[def.name] := args[++i]
            else
               throw ValueError("Option --" def.name " requires a value")
         } else {
            if eq
               throw ValueError("Option --" def.name " does not take a value")
            result.options[def.name] := true
         }
      }
      ; Short option(s): -v, -abc, -ofile, -o file
      else if SubStr(arg, 1, 1) == "-" && StrLen(arg) > 1 {
         pos := 2
         while pos <= StrLen(arg) {
            c := SubStr(arg, pos, 1)
            if !shortToName.Has(c)
               throw ValueError("Unknown option: -" c)

            def := defs[shortToName[c]]
            if def.value {
               rest := SubStr(arg, pos + 1)
               if rest != ""
                  result.options[def.name] := rest
               else if i < args.Length
                  result.options[def.name] := args[++i]
               else
                  throw ValueError("Option -" c " requires a value")
               break
            }
            result.options[def.name] := true
            pos++
         }
      }
      ; Positional (including a lone "-")
      else {
         result.positional.Push(arg)
      }
      i++
   }
   return result
}

IsADoubleTap() {
   if (A_ThisHotkey = A_PriorHotkey) and (A_TimeSincePriorHotkey < 180) {
      return true
   } else
      return false
}

RunDirElectron(DirPath, Args := []) {
   ElectronExePath := A_AppData "\Electron Fiddle\electron-bin\current\electron.exe"
   if !FileExist(ElectronExePath) {
      MsgBox "Electron Fiddle not found. Please install it first."
      return
   }
   ArgsString := Join(" ", , Args)
   MsgBox ArgsString
   Run ElectronExePath " " DirPath " " ArgsString
}

KandoBlackList := [
   'Thief',
   'Little Nightmares ',
   'Little Nightmares II Enhanced  ',
   'Little Nightmares III  ',
   'REANIMAL  '
]
TriggerKando() {
   try ActiveWinTitle := WinGetTitle("A")
   catch {
      Send '{LButton}'
      return
   }
   if (ArrayIncludes(KandoBlackList, ActiveWinTitle)) {
      Send '{LButton}'
      return
   }
   Send "^+!{Space}"
}

/**
 * Executes a string of AutoHotkey v2 code dynamically by saving it to a temporary
 * file and running it as a separate process.
 * 
 * @param CodeString {String} The string containing the AutoHotkey v2 code to execute.
 * @param WaitForCompletion {Boolean} [Optional] If true (default), the function waits
 *   for the dynamic script to finish before returning. If false, the function
 *   returns immediately after launching the script.
 * @param DeleteTempFile {Boolean} [Optional] If true (default), the temporary .ahk
 *   file created will be deleted after execution (or attempted launch if not waiting).
 *   Set to false for debugging purposes (to inspect the generated script).
 * @param ShowErrors {Boolean} [Optional] If true (default), MsgBox errors encountered
 *   during file creation or the Run command's *initial launch attempt* will be shown.
 *   Runtime errors *within* the dynamic code will appear in their own error dialogs
 *   from the separate process, regardless of this setting.
 * 
 * @returns {Integer | Boolean}
 *   - If WaitForCompletion is true: Returns true if Run successfully launched the process
 *     (didn't throw an error) and the script subsequently waited for it to complete.
 *     Returns false if Run threw an error on launch or if another error occurred beforehand.
 *   - If WaitForCompletion is false: Returns the Process ID (PID) of the launched
 *     script if the initial launch was successful (PID > 0), or 0 if the Run command
 *     failed to launch (e.g., returned PID 0, though typically it throws).
 *     Returns false if there was an error *before* the Run command (e.g., file write error).
 *     Note: A returned PID only confirms successful *launch*, not successful *execution*
 *     of the dynamic code.
 */
RunDynamicAHK(CodeString, WaitForCompletion := true, DeleteTempFile := true, ShowErrors := true) {
   local tempScriptPath, file, runOptions, pid := 0 ; Initialize pid

   ; Basic validation
   if Trim(CodeString) == "" {
      if ShowErrors
         MsgBox "RunDynamicAHK Error: CodeString parameter cannot be empty.", "RunDynamicAHK Error", 48 ; Exclamation icon
      return false
   }

   ; Generate temporary file path
   tempScriptPath := A_Temp . "\DynamicAHK_" . A_TickCount . "_" . Random(1000, 9999) . ".ahk"

   try {
      ; --- Write code to temporary file ---
      file := FileOpen(tempScriptPath, "w", "UTF-8-RAW")
      if !IsObject(file) {
         throw Error("Failed to open temporary file for writing: " . tempScriptPath)
      }
      file.Write("#Requires AutoHotkey v2.0`n")
      file.Write(CodeString)
      file.Close()

      ; --- Prepare and execute the Run command ---
      if WaitForCompletion {
         runOptions := "Wait"
         ; Execute and wait. If Run fails to launch, it throws an Error.
         ; If successful, execution pauses here until the process ends.
         RunWait(A_AhkPath . " " "" . tempScriptPath . "" "", , runOptions)
         ; If we reach here, Run launched successfully and the wait completed.
         return true
      } else {
         runOptions := ""
         ; Execute without waiting. Returns PID on successful launch, throws Error on failure.
         pid := Run(A_AhkPath . " " "" . tempScriptPath . "" "", , runOptions)
         ; Although Run typically throws on failure, defensively check PID just in case.
         if (pid > 0) {
            return pid ; Return the PID of the successfully launched process
         } else {
            ; This case might be rare as Run usually throws, but handle defensively.
            throw Error("Run command failed to launch the process (PID=" . pid . ").")
         }
      }

   } catch Error as e {
      if ShowErrors {
         ; MsgBox(
         ;   "RunDynamicAHK Error:`n`n"
         ;   . "File: " (e.File ?? "N/A") "`n"
         ;   . "Line: " (e.Line ?? "N/A") "`n"
         ;   . "Message: " e.Message "`n"
         ;   . "Extra: " (e.Extra ?? "N/A"),
         ;   "RunDynamicAHK Error", 16
         ; ) ; Stop icon
      }
      return false ; Indicate failure occurred
   } finally {
      ; --- Clean up the temporary file ---
      if DeleteTempFile {
         try FileDelete tempScriptPath
         catch {
            ; Ignore cleanup errors
         }
      }
   }
}

/**
 * Converts a data URL from clipboard to an image file
 * @param outputPath The path where the image will be saved. If empty, uses desktop with timestamp
 * @param clipboardText Optional clipboard text. If empty, gets from clipboard
 * @return True if successful, False otherwise
 */
DataUrlToImage(outputPath := "", clipboardText := "") {
   ; Get data URL from clipboard if not provided
   if (clipboardText = "") {
      clipboardText := A_Clipboard
   }

   ; Check if the clipboard contains a data URL
   if (!RegExMatch(clipboardText, "^data:image\/[^;]+;base64,")) {
      MsgBox("Clipboard does not contain a valid image data URL")
      return false
   }

   ; Extract the base64 data (everything after the comma)
   base64Data := RegExReplace(clipboardText, "^data:image\/[^;]+;base64,", "")

   ; Generate output path if not provided
   if (outputPath = "") {
      timestamp := FormatTime(, "yyyyMMdd_HHmmss")
      outputPath := A_Desktop "\clipboard_image_" timestamp ".png"
   }

   try {
      ; Convert base64 to binary
      binary := Base64ToBinary(base64Data)

      ; Write binary data to file
      file := FileOpen(outputPath, "w")
      if !IsObject(file) {
         MsgBox("Error: Unable to open file for writing.`n" outputPath)
         return false
      }

      file.RawWrite(binary, binary.Size)
      file.Close()

      MsgBox("Image saved to:`n" outputPath)
      return true
   } catch Error as e {
      MsgBox("Error converting data URL to image:`n" e.Message)
      return false
   }
}

/**
 * Converts base64 string to binary data
 * @param base64 The base64 string to convert
 * @return Binary buffer
 */
Base64ToBinary(base64) {
   ; Create DllCall to CryptStringToBinary
   static CRYPT_STRING_BASE64 := 0x00000001

   ; Calculate length
   if (DllCall("crypt32\CryptStringToBinary", "Str", base64, "UInt", 0, "UInt", CRYPT_STRING_BASE64, "Ptr", 0, "UInt*", &
      size := 0, "Ptr", 0, "Ptr", 0)) {
      ; Allocate buffer
      buffer := Buffer(size, 0)

      ; Convert string
      if (DllCall("crypt32\CryptStringToBinary", "Str", base64, "UInt", 0, "UInt", CRYPT_STRING_BASE64, "Ptr", buffer.Ptr,
         "UInt*", &size, "Ptr", 0, "Ptr", 0)) {
         return buffer
      }
   }

   throw Error("Failed to decode base64 string")
}

PowerShell(commands, options := "", return_ := false) {

   commands := ". ( 'D:\Mega\IDEs\powershell\#lib\functions.ps1' );`n" commands

   if (InStr(options, "beep"))
      commands := commands ";`n [console]::beep(1500,50); [console]::beep(2000,50); [console]::beep(2500,50)"
   if (InStr(options, "activate"))
      commands := commands ";`n (New-Object -ComObject WScript.Shell).AppActivate((get-process -id $pid).MainWindowTitle)"
   if (InStr(options, "pause"))
      commands := commands ";`n pause"
   if (InStr(options, "anykey"))
      commands := commands ";`n Write-Host -NoNewLine 'Press any key to continue...'; $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')"
   if (InStr(options, "exit"))
      commands := commands ";`n exit"

   if return_
      return ComObject("WScript.Shell").Exec("pwsh -noExit -command " commands).StdOut.ReadAll()

   if (InStr(options, "runwait")) {
      RunWait "pwsh -noExit -command " commands, , , &PID
      return PID
   }
   Run "pwsh -noExit -command " commands, , , &PID
   return PID

}

HiddenCommandLine(cmd) {
   static CREATE_NO_WINDOW := 0x08000000
   pipeRead := 0, pipeWrite := 0

   sa := Buffer(24, 0)
   NumPut("UInt", 24, sa, 0)      ; nLength
   NumPut("Ptr", 0, sa, 8)        ; lpSecurityDescriptor = NULL
   NumPut("Int", 1, sa, 16)       ; bInheritHandle = TRUE

   DllCall("CreatePipe", "Ptr*", &pipeRead, "Ptr*", &pipeWrite, "Ptr", sa, "UInt", 0)
   DllCall("SetHandleInformation", "Ptr", pipeRead, "UInt", 1, "UInt", 0)

   si := Buffer(104, 0)
   NumPut("UInt", 104, si, 0)
   NumPut("UInt", 0x100, si, 60)      ; STARTF_USESTDHANDLES
   NumPut("Ptr", pipeWrite, si, 88)   ; hStdOutput
   NumPut("Ptr", pipeWrite, si, 96)   ; hStdError

   pi := Buffer(24, 0)
   fullCmd := 'cmd.exe /c ' cmd

   ok := DllCall("CreateProcess", "Ptr", 0, "Str", fullCmd, "Ptr", 0, "Ptr", 0,
      "Int", 1, "UInt", CREATE_NO_WINDOW, "Ptr", 0, "Ptr", 0,
      "Ptr", si, "Ptr", pi)

   DllCall("CloseHandle", "Ptr", pipeWrite)

   output := ""
   buf := Buffer(4096)
   loop {
      bytesRead := 0
      success := DllCall("ReadFile", "Ptr", pipeRead, "Ptr", buf, "UInt", 4096, "UInt*", &bytesRead, "Ptr", 0)
      if (!success || bytesRead = 0)
         break
      output .= StrGet(buf, bytesRead, "CP0")
   }

   DllCall("WaitForSingleObject", "Ptr", NumGet(pi, 0, "Ptr"), "UInt", 0xFFFFFFFF)
   DllCall("CloseHandle", "Ptr", pipeRead)
   DllCall("CloseHandle", "Ptr", NumGet(pi, 0, "Ptr"))
   DllCall("CloseHandle", "Ptr", NumGet(pi, 8, "Ptr"))
   return output
}

;  MARK: Window functions

/**
 * Adds one or more window criteria to an AutoHotkey window group.
 * 
 * Each entry can be either a plain WinTitle string (e.g. `"ahk_exe app.exe"`),
 * or an options object with the shape `{ title: String, excludeTitle?: String }`.
 * Entries that are omitted (e.g. from a trailing comma in the call) are skipped.
 * 
 * @param {String} GroupName - Name of the window group to add the criteria to.
 * @param {...(String | { title: String, excludeTitle?: String })} WindowEntries -
 *   Window criteria. Strings are used as the WinTitle directly. Objects must
 *   have a `title` property (the WinTitle) and may have an `excludeTitle`
 *   property; windows whose titles contain it are not matched.
 * @returns {void}
 * @example
 * GroupAddWrapper("StayOnSecondMonitor",
 *   { title: "ahk_exe avidemux.exe", excludeTitle: "Encoding" },
 *   "ahk_exe ebook-viewer.exe",
 * )
 */
GroupAddWrapper(GroupName, WindowEntries*) {
   for windowEntry in WindowEntries {
      ; Skip omitted entries (e.g. from a trailing comma in the call)
      if !IsSet(windowEntry)
         continue

      if IsObject(windowEntry) {
         excludeTitle := windowEntry.HasProp("excludeTitle") ? windowEntry.excludeTitle : ""
         GroupAdd(GroupName, windowEntry.title, , excludeTitle)
      } else {
         GroupAdd(GroupName, windowEntry)
      }
   }
}

IsWindowFullScreen(winTitle := "A") {
   ; Get the window handle
   if winTitle = "A"
      winHandle := WinExist("A")
   else
      winHandle := WinExist(winTitle)

   if !winHandle
      return false

   ; Get window style
   style := WinGetStyle(winHandle)

   ; Get window information
   try {
      X := Y := Width := Height := 0  ; Initialize variables
      WinGetPos(&X, &Y, &Width, &Height, winHandle)
   } catch {
      return false
   }

   ; Get monitor information
   monitorHandle := DllCall("MonitorFromWindow", "Ptr", winHandle, "UInt", 0x2)
   if (monitorHandle) {
      ; Create MONITOR_INFO structure
      NumPut("UInt", 40, MONITOR_INFO := Buffer(40))

      ; Get monitor info
      if DllCall("GetMonitorInfo", "Ptr", monitorHandle, "Ptr", MONITOR_INFO) {
         ; Extract monitor working area
         monitorLeft := NumGet(MONITOR_INFO, 20, "Int")
         monitorTop := NumGet(MONITOR_INFO, 24, "Int")
         monitorRight := NumGet(MONITOR_INFO, 28, "Int")
         monitorBottom := NumGet(MONITOR_INFO, 32, "Int")

         ; Check if window covers the entire monitor and has no border
         return (X <= monitorLeft && Y <= monitorTop
            && Width >= monitorRight - monitorLeft
            && Height >= monitorBottom - monitorTop
            && !(style & 0xC00000))  ; WS_CAPTION = 0xC00000
      }
   }
   return false
}

MinimizeAllButActive() {
   ActiveWindowId := WinGetID("A")
   WindowIds := WinGetList()
   ExcludeList := ["ahk_class Internet Explorer_Hidden", 'ahk_class PseudoConsoleWindow', 'ahk_class Progman'
      'ahk_class RainmeterMeterWindow']
   for Id in WindowIds {
      if (Id != ActiveWindowId) {
         WinMinimize('ahk_id ' Id)
      }
   }
}

WinActiveAny(WinTitles*) {
   for title in WinTitles {
      if WinActive(title)
         return true
   }
   return false
}

WinUnderCursor(WindowTitle := '') {
   MouseGetPos(, , &WindowUnderCursor)
   return WindowUnderCursor = WinGetID(WindowTitle)
}

AnimateWindowMove(winTitle, targetX, targetY, duration := 1000, fps := 60) {
   if not WinExist(winTitle)
      return false

   WinGetPos(&startX, &startY)

   steps := duration * fps // 1000

   loop steps {
      t := A_Index / steps
      easedT := EaseInOutCubic(t)

      newX := startX + (targetX - startX) * easedT
      newY := startY + (targetY - startY) * easedT

      WinMove(Round(newX), Round(newY))
      Sleep(1000 // fps)
   }

   WinMove(targetX, targetY) ; Ensure final position is exact
   return true
}

EaseInOutCubic(t) {
   return t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2
}

/**
 * Checks whether a window exists but is hidden.
 * Temporarily enables DetectHiddenWindows, and restores the previous setting afterwards.
 * @param {String|Integer} winTitle - Any WinTitle accepted by AHK.
 * @returns {Boolean} True only if the window exists and is hidden.
 */
IsWindowHidden(winTitle) {
   static WS_VISIBLE := 0x10000000
   prev := A_DetectHiddenWindows
   DetectHiddenWindows true
   try {
      if !WinExist(winTitle)
         return false
      return !(WinGetStyle(winTitle) & WS_VISIBLE)
   } finally {
      DetectHiddenWindows prev
   }
}

;  MARK: String functions

#Requires AutoHotkey v2.0

/**
 * Converts a duration in seconds into a zero-padded "HHh MMm SSs" string.
 * 
 * Fractional seconds are truncated (floored). Hours are not capped at 24,
 * so durations of 100+ hours produce a three-digit hour field.
 * 
 * @param {Integer|Float} totalDurationInSeconds - Non-negative duration in seconds.
 * @returns {String} The formatted duration (e.g. `"01h 02m 03s"`), or
 * `"Invalid input"` if the argument is not a non-negative number.
 * @example
 * FormatSecondsAsHoursMinutesSeconds(3723)    ; "01h 02m 03s"
 * FormatSecondsAsHoursMinutesSeconds(59.9)    ; "00h 00m 59s"
 * FormatSecondsAsHoursMinutesSeconds(-1)      ; "Invalid input"
 * FormatSecondsAsHoursMinutesSeconds("abc")   ; "Invalid input"
 */
FormatSecondsAsHoursMinutesSeconds(totalDurationInSeconds) {
   ; Type() is used instead of IsNumber() so numeric strings like "5" are
   ; rejected, matching the strict `typeof seconds !== 'number'` check.
   durationType := Type(totalDurationInSeconds)
   if (durationType != "Integer" && durationType != "Float")
   || totalDurationInSeconds < 0
      return "Invalid input"

   wholeSeconds := Floor(totalDurationInSeconds)
   hoursComponent := wholeSeconds // 3600
   minutesComponent := Mod(wholeSeconds, 3600) // 60
   secondsComponent := Mod(wholeSeconds, 60)

   return Format("{:02d}h {:02d}m {:02d}s", hoursComponent, minutesComponent, secondsComponent)
}

/**
 * Checks whether a string is syntactically valid as a Windows file or folder path.
 * Supports drive-letter paths (`C:\dir\file.txt`, `C:\`) and UNC paths
 * (`\\server\share\dir\file.txt`). Does NOT check whether the path exists.
 * Rejects characters illegal in Windows paths (`< > : " / | ? *`) and control
 * characters, which also rejects multi-line text.
 * 
 * @param {String} path - The string to test. Leading/trailing whitespace is ignored.
 * @returns {Boolean} `true` if the trimmed string looks like a valid path, otherwise `false`.
 * @example
 * IsValidPath("C:\Users\Jay\file.txt")  ; true
 * IsValidPath("\\server\share\a.txt")   ; true
 * IsValidPath("hello world")            ; false
 */
IsValidPath(path) {
   static seg := '[^<>:"/\\|?*\x00-\x1F]'
   static pattern := '^(?:[A-Za-z]:\\(?:' seg '+\\)*' seg '*|\\\\' seg '+\\' seg '+(?:\\' seg '+)*\\?)\z'
   return RegExMatch(Trim(path), pattern) > 0
}

GetLine(text, lineNumber) {
   lines := StrSplit(text, "`n", "`r")
   return lines[lineNumber]
}

Join(Delimiter := " ", Wrapper := "", ValuesArray := []) {
   Result := ""
   for index, value in ValuesArray {
      Result .= value
      if (index < ValuesArray.Length)
         Result .= Delimiter
   }
   Result := Wrapper Result Wrapper
   return Result
}

HexToAscii(hexString) {
   ; Remove any spaces and commas from the input
   hexString := RegExReplace(hexString, "[,\s]", "")

   ; Initialize empty result string
   result := ""

   ; Process hex string two characters at a time
   loop StrLen(hexString) // 2 {
      ; Extract each pair of hex characters
      hexPair := SubStr(hexString, A_Index * 2 - 1, 2)
      ; Convert hex pair to decimal
      decimal := Integer("0x" . hexPair)
      ; Convert decimal to character if it's in printable ASCII range (32-126)
      if (decimal >= 32 && decimal <= 126)
         result .= Chr(decimal)
      else
         result .= "." ; Replace non-printable characters with a dot
   }

   return result
}

ClipSend(Text, PS := "") {
   ClipSave := A_Clipboard
   A_Clipboard := ''
   A_Clipboard := Text
   if !ClipWait(2) {
      MsgBox
      return
   }
   ; Sleep 4000
   Send("^v")
   if PS
      Send(PS)
   Sleep 250
   A_Clipboard := ClipSave
}

SplitIntoLines(text, lineLength := 40) {
   result := ""
   words := StrSplit(text, " ")
   currentLine := ""

   for index, word in words {
      if (StrLen(currentLine) + StrLen(word) > lineLength) {
         result .= RTrim(currentLine) . "`n"
         currentLine := ""
      }
      currentLine .= word . " "
   }

   if (currentLine != "") {
      result .= RTrim(currentLine)
   }

   return RTrim(result)
}

UrlUnescape(Url, Flags := 0x00140000) {
   return !DllCall("Shlwapi.dll\UrlUnescape", "Ptr", StrPtr(Url), "Ptr", 0, "UInt", 0, "UInt", Flags, "UInt") ? Url :
      ""
}

;  MARK: Downloaders

InvokeYtdlp(Url, Destination := "unset", Mode := "quick", Browser := "", Profile := "", title := "",
   SkipAlreadyExistsPrompt := false) {
   PwshPath := GetPwshPath()
   RunWhat := Join(" ", , [
      PwshPath,
      "-NoProfile",
      "-noexit",
      "-file", '"c:\mega\IDEs\powershell\yt-dlp\yt-dlp.ps1"',
      "-mode", Join("", '"', [Mode]),
      "-destination", Join("", '"', [Destination]),
      "-browser", Join("", '"', [Browser]),
      "-BrowserProfile", Join("", '"', [Profile]),
      "-GivenName", Join("", '"', [title]),
      "-url", Join("", '"', [Url]),
      SkipAlreadyExistsPrompt ? "-SkipAlreadyExistsPrompt" : ""
   ])
   ; A_Clipboard := RunWhat
   Run(RunWhat)
}

InvokeGallerydl(Url, Destination := '', Browser := '', Profile := '', totalCount := '') {
   ; Run "pwsh -noexit -file C:\mega\IDEs\powershell\gallery-dl\gallery-dl-main.ps1 -url " url " -destination " destination " -mode " Mode
   PwshPath := GetPwshPath()
   RunWhat := Join(" ", , [
      PwshPath,
      "-noexit",
      "-NoProfile",
      "-file", "C:\mega\IDEs\powershell\gallery-dl\gallery-dl-main.ps1",
      "-url", url,
      "-destination", destination,
      "-browser", Join("", '"', [Browser]),
      "-BrowserProfile", Join("", '"', [Profile]),
      ; "-mode", Mode
      "-totalCount", Join("", '"', [totalCount])
   ])
   ; A_Clipboard := RunWhat
   Run(RunWhat)
}
