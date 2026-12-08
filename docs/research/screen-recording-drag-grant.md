# "Drag to allow" helpers for the Screen Recording permission

Some macOS apps help the user grant a Privacy permission with a "drag to allow" helper. The app opens System Settings on the right Privacy list. It then floats a small panel showing the app's icon next to the Settings window, and the user drags that icon into the list. This document covers who does this, how it works, and what Slots would need to handle.

Researched on 2026-12-07 on a Mac running macOS 27.0.1 (build 26A434). The SDK is `MacOSX27.0.sdk` (Command Line Tools, no Xcode). Nothing was built or run. The drop flow was not tried by hand on macOS 15, 26 or 27.

This document extends the "Screen Recording permission" and "Non-App Store distribution" sections of [macos-apis.md](macos-apis.md). Those sections already cover:

- the API availability of `CGPreflightScreenCaptureAccess` / `CGRequestScreenCaptureAccess`
- the fact that a denied process is not prompted again
- the macOS 15 private-picker bypass alert and how often it appears
- macOS 27 renaming the Accessibility list

None of that is repeated here.

## How to read this document

The tags follow macos-apis.md, with two additions: **[Source]** and **[OS]**.

| Tag | Meaning |
| --- | --- |
| **[SDK]** | Read in `MacOSX27.0.sdk` headers. |
| **[OS]** | Read in a binary or resource that ships with macOS 27.0.1 on this Mac: `Info.plist`, `strings`, or `.loctable` files. This shows what the OS contains, not what it does at runtime. |
| **[Apple]** | An Apple primary source: Apple documentation, or an Apple DTS engineer's post on the Developer Forums. |
| **[Source]** | Read in the source code or README of an open-source project, at the commit listed under [Sources](#sources). This is what the author implemented or observed, not an Apple guarantee. |
| **[Secondary]** | A third-party report, such as a GitHub issue, a blog post or a press article. |
| **[Unverified]** | Recalled, or reported by one source that could not be confirmed. Treat it as a lead, not a fact. |

## Summary

1. Five open-source Swift libraries implement the pattern: PermissionFlow, Permiso, permission-guide, TrustMe and GrantKit. Their READMEs credit OpenAI's Codex app, and Sky before it, as the origin. Ice does not use a drag helper. No primary source was found for CleanShot X or Raycast.
2. All five libraries drop a `.fileURL` for the app bundle onto the list. Per TrustMe, System Settings then asks for Touch ID or a password and adds the app with its switch on. permission-guide instead tells the user to turn the toggle on after the drop. So the drop is not guaranteed to enable the app. Accessibility uses the same mechanism but has no "Quit & Reopen" step.
3. Every library finds the Settings window with `CGWindowListCopyWindowInfo`, which needs no permission. PermissionFlow also uses AX observers when it has Accessibility, and Permiso falls back to a fixed rectangle. The deep link is `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture`, and the legacy `com.apple.preference.security` form still resolves. The pasteboard holds the bundle's file URL. Some libraries add `NSFilenamesPboardType`.
4. No primary source says whether `CGRequestScreenCaptureAccess()` adds the app to the list switched off. The header says only that it prompts once. Ice says it is broken on macOS 15. A drag is still useful whenever the app is not in the list, or its entry is stale.
5. `CGPreflightScreenCaptureAccess()` keeps the answer it had at launch. Every library treats it that way, and System Settings offers "Quit & Reopen". One macOS 26 test showed ScreenCaptureKit capturing in the same process 12 s after the grant, while preflight still said false. Apps detect the grant by polling, by a window-title probe, by a fresh child process, or by the private `TCCAccessPreflight`.
6. Ad-hoc signing breaks this. TCC matches the grant against the designated requirement, which changes with every ad-hoc build. The old entry keeps showing "on" but no longer matches, so the grant is never detected. Sign every build with a stable identity, or remove the entry and drag again (or run `tccutil reset`).

## 1. Who does this

### Open-source libraries

| Project | Commit read | Min OS | Permissions with a drag panel |
| --- | --- | --- | --- |
| [jaywcjlove/PermissionFlow](https://github.com/jaywcjlove/PermissionFlow) | `270f20d` (2026-12-02) | macOS 13 | Accessibility, Full Disk Access, Input Monitoring, Screen Recording, Bluetooth, Media & Apple Music, App Management, Developer Tools. There is no panel for camera, microphone, calendars or reminders (`supportsFloatingAuthorizationPanel`). |
| [zats/permiso](https://github.com/zats/permiso) | `77afe0e` (2026-07-01) | — | Accessibility, Screen Recording, App Management |
| [builtby-win/permission-guide](https://github.com/builtby-win/permission-guide) | `1d4f103` (2026-11-12) | — | Accessibility, Screen Recording, Input Monitoring. It ships C ABI, Rust, Electron and Tauri bindings. |
| [piercefreeman/TrustMe](https://github.com/piercefreeman/TrustMe) | `8415295` (2026-11-05) | macOS 14 | Accessibility, Screen Recording, Input Monitoring, System Audio Recording (`Privacy_AudioCapture`) and others |
| [emileberhard/GrantKit](https://github.com/emileberhard/GrantKit) | `95bf7f4` (2026-11-06) | macOS 26 | Accessibility, Screen Recording and others |

All entries in this table are **[Source]**.

- **Origin.** **[Source]**
  - Permiso's README says it reimplements a flow that "Codex released".
  - GrantKit credits "the flow popularized by OpenAI's Codex app (and Sky before it)".
  - TrustMe credits the Codex Computer Use setup.
  - These Codex and Sky claims rest only on these READMEs. No Codex or Sky source or Apple document was checked. **[Secondary]**
- **Apps that adopted the pattern.** GitHub search also turned up adoption PRs in apps: `wzz6423/zshell` #297, `wzz6423/zisla` #333, `ReviewStage/vespin` #10584 ("drag the app into System Settings to grant computer use") and `progremir/hyperpoint` #34. GrantKit also lists `riko2chen/AskForPermission` as prior art. None of these were read. **[Secondary]**
- **Ice** (`jordanbaird/Ice`, `11edd39`) has no drag helper. It opens the Screen Recording pane and polls the permission. Its permission probes are covered in §5. **[Source]**
- **CleanShot X and Raycast** are closed source. No primary source was found showing that either one uses a drag helper. **[Unverified]**
- **MacPaw/PermissionsKit** only reads and requests permissions. It has no drag panel. **[Secondary]**

### The shared shape

All five libraries follow the same four steps. **[Source]**

1. Deep-link System Settings to the Privacy anchor.
2. Find the Settings window's frame with `CGWindowListCopyWindowInfo`.
3. Float a borderless, non-activating `NSPanel` holding an `NSDraggingSource` that carries the app bundle's file URL.
4. Poll the permission status. When the grant appears, close the panel.

## 2. Does the drop add *and* enable the app?

### What the OS contains

These items are in macOS 27.0.1. **[OS]** The source is `strings` on `/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/MacOS/SecurityPrivacyExtension`.

- **Drop handling.** The Privacy lists accept drops of files. The binary contains `onDrop(_:)`, `public.file-url` and `outlineView:acceptDrop:item:childIndex:`.
- **Writing a grant for a dropped bundle.** The binary contains `setAuthorizationStatus:forBundlePath:`, `setAuthorizationStatus:forBundle:`, `TCCAccessSetForBundle(`, `TCCAccessSetForPath failed`, `TCCAccessResetForBundle failed, trying path...` and `authorizationStatusForBundlePath:`. These names fit a drop that writes an *allowed* status for the bundle's path, not just an empty "listed" row. That reading is an inference from symbol names. **[Unverified]**
- **Authorization.** The binary contains `system.preferences.security`, `SFAuthorization`, `localAdminAuthorization` and `obtainWithRights:flags:environment:authorizedRights:error:`. These suggest that changes to the list go through an authorization right, which shows the Touch ID or password sheet.
- **Live change notification.** `com.apple.tcc.access.changed`

### What the libraries report

- **TrustMe: the drop asks for authentication, then enables.** **[Source]**
  - After a drop, the guide's caption says "Approve with Touch ID or your password".
  - The demo animation draws the system sheet it expects after the drop: "System Settings is trying to modify your Accessibility settings. Touch ID or enter your password to allow this." The sheet has "Use Password…" and "Cancel" buttons.
  - The demo README says that once the user approves, the app "appears in the list and its switch turns on".
  - The demo is a scripted recreation, not a screen recording. It shows what the author saw, not a captured run.
- **permission-guide: the user turns the toggle on.** **[Source]**
  - The README says "The user drags the tile into the list and turns the toggle on."
  - It adds "Success is detected by the API reporting trusted, so the toggle must be **ON**, not just the app listed."
- **TrustMe also plans for a drop that does not take.** **[Source]**
  - 4 s after a drop with no grant, its "stalled" caption reads "Not showing up yet. Select it, click −, then drag again."
  - Its code comment blames "a stale list entry from an older build or a switch left off".

### Conclusions

- **Authentication.** The drop asks for an administrator password or Touch ID. This matches TrustMe and the authorization symbols in the OS binary. **[Source]** It was not confirmed by hand on any OS version. **[Unverified]**
- **Enabling.** The best evidence (TrustMe) says the drop both adds and enables the app. permission-guide says a toggle may still be needed, and every library polls for the real grant rather than trusting the drop. No source states the behavior separately for macOS 15 and macOS 26. **[Unverified]** An implementation must handle "listed but off", and say so in its UI.
- **Accessibility.** The drop mechanism is the same. All five libraries use one drag path for Accessibility and Screen Recording, and only change the anchor (`Privacy_Accessibility`). **[Source]**
  - Accessibility has no "Quit & Reopen" step. The macOS 27 strings have `*_QUIT_ALLOW_TITLE` keys for `SCREEN_CAPTURE`, `AUDIO_CAPTURE`, `LISTEN_EVENT`, `CAMERA`, `MICROPHONE` and `ALL_FILES`, but none for `ACCESSIBILITY`. **[OS]**
  - `AXIsProcessTrusted()` picks up the grant while a library is polling. permission-guide warns that other code paths in a process that already checked "may need a relaunch". **[Source]**
  - On macOS 27 the list is titled "Device Control and Data Access" (`ACCESSIBILITY` in `Localizable.loctable`). **[OS]** The URL and the anchor are unchanged, per PermissionFlow's README. **[Source]**

## 3. Mechanics

### Deep link

- **Current form**: `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture` **[Source]**
  - Used by PermissionFlow (`SystemSettingsDestination.swift`), Permiso and GrantKit.
  - The anchors for the other lists are `Privacy_Accessibility`, `Privacy_ListenEvent` and `Privacy_AudioCapture`.
- **Legacy form**: `x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture` **[Source]**
  - Used by permission-guide, TrustMe and Ice.
- **Both forms resolve on macOS 27.0.1.** **[OS]**
  - The extension's `Info.plist` has `CFBundleIdentifier = com.apple.settings.PrivacySecurity.extension`.
  - It also has `legacyBundleIdentifier = com.apple.preference.security` and `legacyPrefPaneBundleName = Security.prefPane`.
  - The binary contains the anchor strings `Privacy_ScreenCapture`, `Privacy_Accessibility` and `Privacy_AudioCapture`.
- **No library splits the URL by OS version.** That includes GrantKit, which requires macOS 26, and PermissionFlow, which supports macOS 13 and later. Both use the `PrivacySecurity.extension` form on every OS they support. **[Source]**
- **Opening the URL.**
  - PermissionFlow first launches `/System/Applications/System Settings.app` with `NSWorkspace.openApplication(at:)`. It then calls `NSWorkspace.open(url)` and activates `com.apple.systempreferences`. **[Source]**
  - The others call `NSWorkspace.open(url)` once. **[Source]**

### Finding the Settings window

Every library reads the window frame with `CGWindowListCopyWindowInfo`. That call returns bounds and owner data without Screen Recording. Only `kCGWindowName` is withheld, and that is the basis of Ice's probe in §5.

- GrantKit's README: "window metadata via CGWindowListCopyWindowInfo — no Screen Recording permission needed". **[Source]**
- TrustMe's comment: "Window bounds and owner info don't require Screen Recording access." **[Source]**
- `CGWindowListCopyWindowInfo` is available from macOS 10.5 and is not deprecated in the 27 SDK. **[SDK]**

Each library uses it differently. **[Source]**

| Library | Window choice | Refresh | Panel placement |
| --- | --- | --- | --- |
| PermissionFlow | `[.optionOnScreenOnly, .excludeDesktopElements]`. Largest window with layer 0, alpha > 0 and size over 320×240, owned by the System Settings pid. | 30 Hz poll. If `AXIsProcessTrusted()`, it also registers an `AXObserver` for moved, resized, main-window and focused-window changes, and reads `kAXPositionAttribute` / `kAXSizeAttribute`. | Inside the content area, right of the sidebar. The y coordinate gets a hand-tuned −3 pt offset. Closes after 12 consecutive misses. |
| Permiso | Largest layer-0 window over 320×240, only while System Settings is frontmost. Fallback: `NSScreen.main.visibleFrame.insetBy(dx: 80, dy: 70)`. | 0.15 s timer, plus `didActivateApplicationNotification` | Fixed 170 pt sidebar offset, near the bottom of the window (`minY + 14`) |
| permission-guide | Layer-0 window of System Settings, only while it is frontmost | 60 Hz timer | Below the window. If there is no room on screen, inside its bottom edge. |
| TrustMe | Frontmost layer-0 window over 300×200 | Timer | Tries below, then right, then left, then inside. Sidebar width taken as `min(260, 0.32 × width)`. |
| GrantKit | `CGWindowListCopyWindowInfo` | Timer (0.5 s grant poll) | Next to the window |

So nobody needs AX to find the window. AX only makes tracking smoother when the app already has it. A fixed offset is used only as a fallback (Permiso) or for the sidebar width.

### The panel

- **PermissionFlow** **[Source]**
  - Uses `NSPanel` with `[.borderless, .nonactivatingPanel]`, level `.floating`, and `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`.
  - `canBecomeKey` and `canBecomeMain` are false.
  - While a drag is in progress, the panel ignores the mouse (`setDraggingPassthrough`), so the drop lands on the list underneath.
- **Permiso** **[Source]**
  - Same style mask, at level `.statusBar`, with `[.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]`.
- **Why non-activating:** System Settings stays the active app. That keeps the list highlighted as a drop target, and the window tracking stays valid.

### Drag pasteboard

All libraries use operation `.copy`. The payload is the app's own bundle URL, `Bundle.main.bundleURL`. **[Source]**

| Library | Pasteboard contents |
| --- | --- |
| Permiso, GrantKit | One `NSPasteboardItem` with `.fileURL` = `bundleURL.dataRepresentation` |
| permission-guide | `NSDraggingItem(pasteboardWriter: appURL as NSURL)` |
| TrustMe | `.fileURL` = `appURL.absoluteString`, plus `NSFilenamesPboardType` = `[path]`. Comment: "the same pasteboard Finder produces, which is what System Settings' privacy lists accept." |
| PermissionFlow | `.fileURL`, `.URL` and `com.apple.pasteboard.promised-file-url` = `absoluteString`; `NSFilenamesPboardType` = `[path]`; `.string` = `path`. Comment: "System Settings accepts drags more reliably when the payload looks close to a Finder-originated file drag." It sends the URL only when the path extension is `app`, and starts the drag after the pointer moves 4 pt. |

- **The minimum that works** is a single `.fileURL` (`public.file-url`). It is enough for Permiso and GrantKit, and it is the type the OS binary names. **[Source]** **[OS]**
- **The Finder-like extras** are defensive. No source shows a case where `.fileURL` alone fails. **[Unverified]**

## 4. Does `CGRequestScreenCaptureAccess()` already add the app to the list?

- **The SDK** **[SDK]** (`CoreGraphics.framework/Headers/CGWindow.h`)
  - The function "Requests screen capture access, prompting the user for permission if it has not yet been determined."
  - "A previously denied process is not re-prompted; the user must enable access in System Settings > Privacy & Security > Screen Recording."
  - The header does not say whether the request creates a list entry.
- **The empty list's own text** suggests that a request does add a row. **[OS]**
  - The macOS 27 empty-list string reads: "Applications that have requested access to record the contents of your screen will appear here." (`SCREEN_CAPTURE_EMPTY_APP_LIST`)
  - A row added by a request without a grant would be switched off. That is inferred, not confirmed for macOS 15 or 26. **[Unverified]**
- **Ice** reports the request as unreliable on macOS 15. **[Source]**
  - `ScreenCapture.requestPermissions()` comments that "CGRequestScreenCaptureAccess() is broken on macOS 15".
  - On macOS 15 and later it calls `SCShareableContent.getWithCompletionHandler` instead, so the system shows its prompt.
- **Third-party reports** **[Secondary]**
  - The call returns at once, without waiting for the user.
  - After a denial, or after a re-sign drops the old grant, the call shows nothing at all.
  - One forum report on a macOS 27 beta says the app was not added to the list at all.
- **Is a drag still needed?**
  - If the app is already in the list with the switch off, flipping the switch is enough. Flipping it also asks for authentication. **[Unverified]**
  - The drag covers the cases a toggle can't: no row at all, or a stale row from an older signature (§6).
  - None of the five drag libraries calls `CGRequestScreenCaptureAccess()` at all. They let the drop create the row. **[Source]** (A grep of all five clones finds it only in Ice.)

## 5. Seeing the grant without a relaunch

- **`CGPreflightScreenCaptureAccess()` is frozen at its launch value.**
  - The header only says it checks "without prompting", and says nothing about caching. **[SDK]**
  - Every library that looks at this says the answer is frozen. **[Source]**
    - GrantKit's `SystemPermission.swift`: "CGPreflightScreenCaptureAccess reflects the state the process launched with and does not observe a mid-session grant".
    - TrustMe: "Public APIs for Screen Recording and Input Monitoring cache their answer for the life of the process; TCC knows sooner."
    - Ice: preflight "only returns an initial value".
- **ScreenCaptureKit can be fresh even when preflight is not.**
  - A test log in `ThodsaphonSonthiphin/SPRecorder.Mac` issue #24 (2026-09-10) ran on macOS 26.6.2, with an ad-hoc-signed probe app. **[Secondary]**
  - In one process, `SCShareableContent` failed with -3801 before the grant, then succeeded 12 s after the switch was turned on, with no relaunch.
  - `CGPreflightScreenCaptureAccess()` still returned false in that same process.
  - That is one run on one machine. Treat ScreenCaptureKit freshness as likely but unconfirmed. **[Unverified]**
- **macOS offers "Quit & Reopen".** **[OS]**
  - On macOS 27, granting Screen Recording shows "“%@” may not be able to record the contents of your screen until it is quit." (`SCREEN_CAPTURE_QUIT_ALLOW_TITLE`).
  - The body is "You can choose to quit “%@” now, or do it on your own later."
  - The buttons are "Quit & Reopen" and "Later".
  - Revoking shows "…will be able to record the contents of your screen until it is quit."
  - TrustMe and GrantKit both describe this prompt after a Screen Recording grant. **[Source]**
- **How apps detect the grant** **[Source]**
  - **Polling**: permission-guide every 0.25 s and on app activation, GrantKit every 0.5 s, Ice every 1 s, PermissionFlow from its tracker loop. A poll of preflight alone never turns true until relaunch. Libraries that use only preflight therefore depend on "Quit & Reopen" for Screen Recording.
  - **Window-title probe (Ice)**: Ice checks whether another app's menu-bar window reports a `kCGWindowName`. Window names from other apps are withheld without Screen Recording, so this is a live signal. If it can't tell, Ice falls back to preflight.
  - **Fresh process (TrustMe `FreshProbe`)**: TrustMe runs its own binary again with `TRUSTME_TCC_PROBE` set, "since in-process answers can stay stuck on 'denied' after a grant".
  - **Private TCC (TrustMe)**: TrustMe loads `TCCAccessPreflight` with `dlopen` from `TCC.framework` (0 = granted, 1 = denied). If TCC says granted while preflight says false, it reports `.needsRelaunch`. This is a private API, so it is unsuitable for the Mac App Store.
  - **Relaunch on "Quit & Reopen" (TrustMe `Relaunch.swift`)**: TrustMe detects a `kAEQuitApplication` Apple event whose `keySenderPIDAttr` is System Settings. It then relaunches itself with a detached `/bin/sh` loop and `open`. Its comment: "Granting Screen Recording or Input Monitoring makes System Settings offer 'Quit & Reopen'."
  - **Notification**: GrantKit chose not to use the undocumented `com.apple.accessibility.api` distributed notification. The OS binary contains `com.apple.tcc.access.changed` **[OS]**, but no library observes it. **[Unverified]**

## 6. Ad-hoc, local and re-signed builds

- **Apple's explanation** **[Apple]** (DTS, Developer Forums thread 795739, Aug 2025)
  - "macOS tracks code identity using the code's designated requirement. Ad hoc signed code does not include a stable DR, and thus macOS is unable to tell that version N+1 of your app is the 'same code' as version N."
  - The fix: "Sign your code with a stable code-signing identity, ideally one issued by Apple": Apple Development during development, Developer ID for direct distribution.
  - This upgrades the **[Unverified]** TCC note in macos-apis.md "Non-App Store distribution".
- **What breaks in the drag flow** **[Source]**
  - TrustMe: "With an ad-hoc signature every rebuild invalidates earlier grants, while System Settings keeps showing the old entry switched on."
  - permission-guide: "Ad-hoc-signed dev builds have a code identity that changes per build. The .app the user dragged may not match the running binary in TCC, so the check never fires."
  - In practice:
    - The polling loop never sees the grant.
    - The old row looks enabled, but it no longer applies.
    - Dropping the new build onto the list may not replace the stale row. That is why TrustMe's stalled caption tells the user to remove it with − and drag again.
- **Recovery**
  - Remove the row with − and drag again. **[Source]**
  - Or run `tccutil reset ScreenCapture <bundle-id>`. The same works with `Accessibility` and `ListenEvent`. **[Source]**
  - GrantKit never resets existing grants during onboarding. **[Source]**
- **A requirement based only on the bundle ID is unsafe.** **[Secondary]** A `screen-cap` GitHub issue (#146) shows that any program ad-hoc signed with that identifier inherits the grant. A stable requirement needs a certificate anchor.
- **Unsigned or ad-hoc builds on macOS 15** **[Secondary]**: one report (CapSoftware/Cap #1722) says `CGPreflightScreenCaptureAccess` always returns false for them. This conflicts with the macOS 26.6.2 ad-hoc test in §5, which worked within one build. Treat it as unconfirmed. **[Unverified]**

## Implications for Slots

- A drag helper fits Slots, and it needs only public API.
  - Use `NSWorkspace.open` with the `PrivacySecurity.extension?Privacy_ScreenCapture` URL.
  - Find the window with `CGWindowListCopyWindowInfo`.
  - Show a non-activating `NSPanel` with an `NSDraggingSource` that writes `Bundle.main.bundleURL` as `.fileURL`.
  - Slots does not need Accessibility for any of this.
- Do not show the grant as complete just because the drop happened.
  - Keep polling, and tell the user to make sure the switch is on.
  - If nothing changes within a few seconds, show TrustMe-style "remove it with − and drag again" advice.
- Do not rely on `CGPreflightScreenCaptureAccess()` while the app is running.
  - Option 1: try the capture call (ScreenCaptureKit) and treat success as granted.
  - Option 2: use Ice's window-title probe.
  - Avoid the private `TCCAccessPreflight`.
  - Expect System Settings to offer "Quit & Reopen". Make sure Slots relaunches cleanly, or handle the System Settings quit event as TrustMe does.
- Sign daily builds with a stable Apple Development identity, not ad-hoc. Otherwise each rebuild leaves a stale "on" row, and the helper never sees a grant.
- Slots already calls ScreenCaptureKit directly. Per macos-apis.md, that triggers the private-picker bypass alert on macOS 15 and later. The drag helper does nothing to change that.

## Open questions

- Does a drop on macOS 15 and on macOS 26 add the app with the switch **on**, or only list it? Does it always ask for Touch ID or a password? This needs a manual test on each OS.
- Does `CGRequestScreenCaptureAccess()` create a switched-off row on 15, 26 and 27?
- Is `SCShareableContent` reliably fresh in the same process after a grant on 15, 26 and 27? So far there is only one run, on 26.6.2.
- Can an app observe the `com.apple.tcc.access.changed` distributed notification, and is it delivered to third-party apps?

## Sources

Open-source code (read at the listed commit):

- PermissionFlow — <https://github.com/jaywcjlove/PermissionFlow> @ `270f20ddac2c998783a046f6d55f4a806a4ef95b`
  - `SystemSettingsDestination.swift`, `SettingsNavigator`, `SettingsWindowTracker.swift`, `FloatingDropPanel`, `AppDropArea.swift` (`AppBundlePasteboardWriter`), module `PermissionFlowScreenRecordingStatus`
- Permiso — <https://github.com/zats/permiso> @ `77afe0eb5251d6da8756aac1b24e3c01c1433f87`
  - `SettingsWindowLocator`, `PassiveOverlayPanel`, `AppDragSourceView`
- permission-guide — <https://github.com/builtby-win/permission-guide> @ `1d4f10379987582f7e1fb9a31b39b6cef81ff9f6`
  - `README.md` ("Signing and TCC" notes)
- TrustMe — <https://github.com/piercefreeman/TrustMe> @ `841529508f9233bd4aa0845c6b87f802d0647181`
  - `Relaunch.swift`, `DragGuideView.swift`, `SystemSettingsWindowTracker`, `AppDragSource`, `FreshProbe`, `DemoVideos/README.md`, `DemoVideos/Overlays.swift`
- GrantKit — <https://github.com/emileberhard/GrantKit> @ `95bf7f44c19e9ce8e2d0d311ab3a4af351893eb2`
  - `README.md`, `SystemPermission.swift`, `AppDragChip`
- Ice — <https://github.com/jordanbaird/Ice> @ `11edd39115f3f43a83ae114b5348df6a0e1741cf`
  - `Ice/Utilities/ScreenCapture.swift`, `Ice/Permissions/Permission.swift`

Apple:

- DTS (Quinn), "Why does my app lose Screen Recording permission after updating (adhoc signature)?" — <https://developer.apple.com/forums/thread/795739>
- TN3127 "Inside Code Signing: Requirements" — <https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements>
- SDK: `MacOSX27.0.sdk/System/Library/Frameworks/CoreGraphics.framework/Headers/CGWindow.h` and `ApplicationServices.framework/.../HIServices.framework/Headers/AXUIElement.h`

OS (macOS 27.0.1, 26A434):

- `/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex`: `Contents/Info.plist`, the main binary (`strings`), and `Contents/Resources/Localizable.loctable` (en)

Secondary:

- SPRecorder.Mac issue #24, a same-process ScreenCaptureKit test on macOS 26.6.2 — <https://github.com/ThodsaphonSonthiphin/SPRecorder.Mac/issues/24>
- Cap issue #1722, ad-hoc builds on Sequoia — <https://github.com/CapSoftware/Cap/issues/1722>
- screen-cap issue #146, designated requirements based only on the bundle ID — <https://github.com/ContractorKeith/screen-cap/issues/146>
- Adoption PRs (not read): `wzz6423/zshell` #297, `wzz6423/zisla` #333, `ReviewStage/vespin` #10584, `progremir/hyperpoint` #34
