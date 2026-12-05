# macOS 26+ APIs for Slots

Research for issue #3: which macOS 26+ APIs cover Liquid Glass, the Menu bar icon, screen capture, Markup, global hotkeys and drag-out.

Researched on 2026-12-05 on a Mac running Darwin 27 (macOS 27). The installed SDKs are `MacOSX26.sdk`, `MacOSX26.5.sdk` and `MacOSX27.0.sdk`. They are Command Line Tools SDKs only, with no Xcode, so none of the snippets below were compiled.

## How to read this document

Each claim carries a tag that says where it was checked.

| Tag | Meaning |
| --- | --- |
| **[SDK]** | Read in `/Library/Developer/CommandLineTools/SDKs/MacOSX27.0.sdk` headers or `.swiftinterface` files, including the `@available` / `API_AVAILABLE` annotation. |
| **[Apple]** | An Apple primary source: a WWDC session page or transcript, or an Apple DTS engineer's post on the Apple Developer Forums. |
| **[Secondary]** | Press or a third-party project page. |
| **[Unverified]** | Recalled, or reported by one source that could not be confirmed. Treat as a lead, not a fact. |

SDK paths below are relative to `MacOSX27.0.sdk/System/Library/Frameworks/`.

## 1. Liquid Glass

### SwiftUI

All of the following are available from macOS 26.0. **[SDK]** `SwiftUI.framework/.../arm64e-apple-macos.swiftinterface`

- `View.glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape())` renders Liquid Glass behind a view.
- `struct Glass` is `Equatable` and `Sendable`. It has `.regular`, `.clear` and `.identity`, plus the modifiers `.tint(Color?)` and `.interactive(Bool = true)`.
- `GlassEffectContainer(spacing: CGFloat? = nil) { ... }` groups glass shapes so they blend and morph together. Use it whenever several glass elements sit close to each other.
- Morphing and transitions: `glassEffectID(_:in:)`, `glassEffectUnion(id:namespace:)` and `glassEffectTransition(_:)` (`.materialize`, `.identity`).
- Buttons: `.buttonStyle(.glass)`, `.buttonStyle(.glass(_ Glass))` and `.buttonStyle(.glassProminent)` (`GlassButtonStyle`, `GlassProminentButtonStyle`). A few `GlassButtonStyle` members are 26.1.
- Toolbars: `ToolbarSpacer`, `sharedBackgroundVisibility(_:)` on toolbar content, and `badge` on toolbar items.
- Other: `backgroundExtensionEffect()`, `scrollEdgeEffectStyle(_:for:)`, `ConcentricRectangle`, and `buttonSizing(_:)`.

Window styles:

- The `WindowStyle`s on macOS are `.automatic`, `.titleBar`, `.hiddenTitleBar` and `.plain`. **[SDK]**
- **There is no "glass" window style.** Glass on windows comes from system chrome (toolbar, sidebar) or from `glassEffect` on content. **[SDK]**
- Window modifiers also present: `containerBackground(_:for: .window)`, `windowBackgroundDragBehavior(_:)`, `windowLevel(_:)`, `windowResizability(_:)`, `windowToolbarStyle(_:)`, `UtilityWindow`, `windowManagerRole(_:)`, `windowIdealPlacement(_:)`, `defaultLaunchBehavior(_:)` and `restorationBehavior(_:)`. **[SDK]**

Apple's guidance is to let system components (toolbars, sidebars, standard controls) adopt glass automatically, and to use `glassEffect` only for custom floating controls. **[Apple]** WWDC25 sessions:

- 219 "Meet Liquid Glass"
- 323 "Build a SwiftUI app with the new design"
- 356 "Get to know the new design system"

The session numbers were recalled, not re-fetched. **[Unverified]**

### AppKit

These are available from macOS 26 unless noted. **[SDK]** `AppKit.framework/Headers/NSGlassEffectView.h`, `NSButton.h`, `NSButtonCell.h`, `NSToolbarItem.h`

- `NSGlassEffectView` has `contentView`, `cornerRadius`, `tintColor` and `style` (`NSGlassEffectViewStyleRegular` / `Clear`).
- `NSGlassEffectView.effectIsInteractive` is **macOS 27.0**.
- `NSGlassEffectContainerView` has `contentView` and `spacing`. It is the AppKit counterpart of `GlassEffectContainer`.
- `NSBezelStyleGlass` (= 16) is a glass button bezel.
- `NSButton.tintProminence` and `NSControl.borderShape`.
- `NSToolbarItem.style`, `backgroundTintColor` and `badge`.
- `NSBackgroundExtensionView` and `prefersCompactControlSizeMetrics`.

### What changed in macOS 27

- New AppKit API **[SDK]**:
  - `NSView.cornerConfiguration` / `NSViewCornerConfiguration`, with `.containerConcentric(minimum)` radii and `.uniformCorners(radius:)`.
  - `NSToolbarItemGroup.role`
  - `NSMenuItem.preferredImageVisibility`
  - `NSGlassEffectView.effectIsInteractive`
  - Touch-screen support, such as `NSScreen.touchCapabilities` and touch scrolling in `NSScrollView`.
- WWDC26 session 289 "Modernize your AppKit app" **[Apple]**:
  - Apps that adopted Liquid Glass in macOS 26 pick up updates automatically:
    - `NSScrollEdgeEffectStyle.automatic` resolves to a hard edge under free-floating text.
    - Sidebars extend to the window edges.
    - Bordered toolbar items over the sidebar become glass.
  - A new interactive glass effect "subtly bounces when clicked". The session advises "A little goes a long way!"
  - Concentric corners use `cornerConfiguration`.
  - Source: <https://developer.apple.com/videos/play/wwdc2026/289/>
- WWDC26 session 269 "What's new in SwiftUI" **[Apple]**:
  - Liquid Glass takes on an updated appearance automatically and follows a new system Liquid Glass tint slider.
  - Interactive glass is tuned for the mouse pointer on macOS.
  - Menus show fewer icons by default. Opt back in with `.labelStyle(.titleAndIcon)`.
  - New toolbar API: `visibilityPriority`, `ToolbarOverflowMenu` and `toolbarMinimizeBehavior`.
  - Source: <https://developer.apple.com/videos/play/wwdc2026/269/>
- The macOS 27 State of the Union says all windows share a tighter corner radius. **[Apple]** (not re-checked against a transcript)
- The exact SwiftUI spelling of the macOS 27 "bounce" effect was not found. `Glass.interactive()` has existed since 26.0. **[Unverified]**

## 2. Menu bar icon: `MenuBarExtra` vs `NSStatusItem`

### SwiftUI `MenuBarExtra`

- Available since macOS 13. **[SDK]**
- Styles are set with `.menuBarExtraStyle(_:)` **[SDK]**:
  - `.automatic`
  - `.menu` (`PullDownMenuBarExtraStyle`) renders the content as an `NSMenu`.
  - `.window` (`WindowMenuBarExtraStyle`) renders the content in a borderless popover-like window, which allows arbitrary SwiftUI.
- The only state binding is `isInserted: Binding<Bool>`, which shows or hides the Menu bar icon. **[SDK]**
- **Limitation:** the macOS 27 SDK still has no public API to open, close or observe the presented state of a `MenuBarExtra`. **[SDK]** (absence checked in the swiftinterface)
  - So "press a hotkey and open the Menu bar icon's panel" is not possible with pure SwiftUI.
  - The third-party package `orchetect/MenuBarExtraAccess` works around this with introspection. **[Unverified]**
- Other limits:
  - No right-click / secondary menu distinction.
  - No access to the underlying `NSStatusItem` button for custom drag-and-drop targets.
  - Window size is driven by SwiftUI content.
  - These are **[Unverified]**, consistent with the API surface above.

### AppKit `NSStatusItem`

Long-standing API **[SDK]** `AppKit.framework/Headers/NSStatusItem.h`:

- `NSStatusBar.system.statusItem(withLength:)`
- `button` (an `NSStatusBarButton`, so it supports image, target/action and `sendAction(on:)` for right-click)
- `menu`
- `behavior` (`.removalAllowed`, `.terminationOnRemoval`)
- `isVisible`
- `autosaveName`

You can show either an `NSMenu` or your own `NSPopover` / `NSPanel` anchored to `button`, and open it programmatically, for example from a hotkey.

**New in macOS 27** **[SDK]** `NSStatusItem.h`, `NSStatusItemExpandedInterfaceSession.h`:

- `NSStatusItem.expandedInterfaceDelegate`, a `NSStatusItemExpandedInterfaceDelegate` with:
  - `statusItem(_:didBegin session:)`
  - `statusItemDidEndExpandedInterfaceSession(_:animated:)`
- `NSStatusItem.expandedInterfaceSession` and `NSStatusItemExpandedInterfaceSession.cancel()`.
- Purpose: a status item that shows a custom window tells AppKit when that window is active, so keyboard focus and menu-bar keyboard navigation behave correctly. **[Apple]** WWDC26 session 289.
  - Session 289 says: "the session might be canceled for you, if focus naturally moves somewhere else".
  - It also says SwiftUI menu bar extras handle much of this automatically.

### Comparison for Slots

| Need | `MenuBarExtra(.window)` | `NSStatusItem` + panel |
| --- | --- | --- |
| SwiftUI content | yes | yes, via `NSHostingView` / `NSHostingController` |
| Open from a global hotkey | no public API | yes |
| Drop target on the Menu bar icon | no | yes, by registering the button for dragged types |
| Right-click menu plus left-click panel | no | yes |
| macOS 27 keyboard-navigation integration | automatic | opt in with `expandedInterfaceDelegate` (27+, guard with `#available`) |

## 3. Screen capture: ScreenCaptureKit

### Capturing a Shot

`SCScreenshotManager` **[SDK]** `ScreenCaptureKit.framework/Headers/SCScreenshotManager.h`:

| API | Min macOS | Use |
| --- | --- | --- |
| `captureSampleBuffer(contentFilter:configuration:)` | 14.0 | Single frame as a `CMSampleBuffer`. |
| `captureImage(contentFilter:configuration:)` | 14.0 | Single frame as a `CGImage`. Filter = display, window(s) or app(s). |
| `captureImage(in: CGRect)` | 15.2 | Display-agnostic rect in points. Can span multiple displays. |
| `captureScreenshot(contentFilter:configuration: SCScreenshotConfiguration)` | **26.0** | New screenshot path. Returns `SCScreenshotOutput`. |
| `captureScreenshot(rect:configuration:)` | **26.0** | Same, for a rect. |

`SCScreenshotConfiguration` (macOS 26) has:

- `width`, `height`, `showsCursor`, `sourceRect`, `destinationRect`
- `ignoreShadows`, `ignoreClipping`, `includeChildWindows`
- `displayIntent` (`.canonical` / `.local`)
- `dynamicRange` (`.sdr` / `.hdr` / `.bothSDRAndHDR`)
- `contentType` (a `UTType`, limited to the class property `supportedContentTypes`)
- `fileURL`, so the system can write the file directly

`SCScreenshotOutput` (macOS 26) has `sdrImage`, `hdrImage` and `fileURL`. **[SDK]**

The three capture modes map to these APIs:

- **Full screen:** `SCShareableContent` to list `SCDisplay`s, then `SCContentFilter(display:excludingWindows:)` with `captureScreenshot(contentFilter:...)`.
- **Window:** `SCContentFilter(desktopIndependentWindow:)` with `captureScreenshot(contentFilter:...)`, plus `ignoreShadows` / `includeChildWindows` as needed.
- **Region:** draw your own selection overlay (a borderless `NSPanel` per screen), then call `captureScreenshot(rect:...)`, or use a display filter with `sourceRect`.

Legacy CoreGraphics APIs are not a fallback. `CGWindowListCreateImage` and `CGWindowListCreateImageFromArray` are marked `SCREEN_CAPTURE_OBSOLETE(10.5, 14.0, 15.0)`, and `CGDisplayCreateImage` is marked `SCREEN_CAPTURE_OBSOLETE(10.6, 14.4, 15.0)`. **[SDK]** `CoreGraphics.framework/Headers/CGWindow.h`, `CGDirectDisplay.h`

### `SCContentSharingPicker`

`SCContentSharingPicker` is available from macOS 14. **[SDK]** `SCContentSharingPicker.h`

- It is the system picker for choosing content.
- Modes: `singleWindow`, `multipleWindows`, `singleApplication`, `multipleApplications` and `singleDisplay`.
- Configuration: `excludedWindowIDs`, `excludedBundleIDs`, `allowsChangingSelectedContent` and `maximumStreamCount`.
- Presentation: `present()`, `present(using:)` and `present(for:)`.
- Observer callbacks: `didCancelFor`, `didUpdateWith filter:for:` and `contentSharingPickerStartDidFailWithError`.
- **New in macOS 27:** `isAvailable`. **[SDK]**
- There is **no region mode**. The picker can choose a window, app or display, but not an arbitrary rectangle. **[SDK]**

### Other ScreenCaptureKit changes in macOS 27

- `SCStream.isCapturing` and `microphoneEnabled`.
- New errors `SCStreamErrorInsufficientStorage` and `SCStreamErrorNotSupported`.
- `SCClipBufferingOutput` and `SCRecordingEditor`.
- SwiftUI `recordingEditor(_ item: Binding<URL?>)` in `_ScreenCaptureKit_SwiftUI`.

None of these change still capture. **[SDK]**

### Screen Recording permission

- `CGPreflightScreenCaptureAccess()` and `CGRequestScreenCaptureAccess()` are available from macOS 10.15. **[SDK]**
  - Per the header, a process the user has already denied is not prompted again.
  - The user must then enable it in System Settings > Privacy & Security > Screen Recording. Plan an in-app "Open Settings" path.
- **Private picker bypass alert (macOS 15+).** **[Apple]** Apple DTS, Developer Forums thread 765103 (Oct 2024), <https://developer.apple.com/forums/thread/765103>
  - Apps that call `SCShareableContent` and capture directly, including `SCScreenshotManager.captureImage`, get a recurring system alert. It says the app "is requesting to bypass the system private window picker and directly access your screen and audio".
  - DTS named two ways to avoid it:
    1. Present `SCContentSharingPicker`.
    2. The `com.apple.developer.persistent-content-capture` entitlement, which is meant only for remote-desktop / screen-sharing style products and needs Apple's approval.
  - DTS also said Apple had received a lot of feedback on the alert.
- Cadence on macOS 15 **[Secondary]** (MacRumors, 9to5Mac and TidBITS coverage, Aug–Oct 2024):
  - During the betas it changed from weekly to monthly.
  - The alert stopped appearing after every reboot.
  - 15.1 reduced it further.
- macOS 26 Tahoe **[Unverified]**: secondary reports say the periodic re-consent persists. The exact cadence and the "Allow For One Month" wording could not be confirmed from an Apple source.
- macOS 27 **[Secondary / Unverified]**:
  - Apple's new privacy model promises fewer prompts.
  - Screen Recording is not part of the new declarative privacy configuration.
  - The Accessibility list was renamed "Device Control and Data Access".
  - "Screen & System Audio Recording" stays its own list.
  - One third-party report (a screenpipe GitHub issue on 27.2.1) shows that short-lived per-capture streams cause the privacy indicator to flicker.
- Not verified: whether `captureScreenshot(rect:)` (macOS 26) triggers the bypass alert the same way `captureImage` does. Assume it does. **[Unverified]**

### Non-App Store distribution

ScreenCaptureKit needs no special entitlement outside the App Sandbox. A Developer ID or locally signed app works, but it still needs the Screen Recording TCC grant.

TCC ties the grant to the code-signing identity. An ad-hoc or locally signed build whose signature changes on each rebuild can lose the grant or show a duplicate, stale entry in System Settings. Use a stable signing identity, even a self-signed one, for daily builds. **[Unverified]** This is widely observed but was not checked against Apple documentation here.

## 4. Editable Markup

The requirement: shapes, arrows and text drawn over a Shot must stay editable after saving, and the Comment stays separate from the pixels.

### Option A: PaperKit (recommended)

PaperKit's macOS 26 baseline **[SDK]** `PaperKit.framework/.../arm64e-apple-macos.swiftinterface`:

- `PaperMarkupViewController: NSViewController` has:
  - `init(markup:supportedFeatureSet:)`
  - `markup`, `isEditable`, `drawingTool`, `zoomRange`, `selectedMarkup`
  - `contentView`, an arbitrary view rendered under the Markup. Put the Shot's image here.
  - A delegate with callbacks for changed Markup, changed selection, drawing began, and changed visible content frame.
  - It is `Observable`.
- `MarkupToolbarViewController(supportedFeatureSet:)` is the macOS toolbar for inserting shapes, text and so on.
- `struct PaperMarkup` (`Sendable`, `Equatable`) is the data model:
  - `init(bounds:)`, `init(dataRepresentation:)` and `dataRepresentation() async throws -> Data` to persist an editable Markup.
  - `draw(in: CGContext, frame:, options:) async` to flatten for export.
  - `insertNewShape(...)`, `insertNewLine(...)` with start/end markers (arrows), `insertNewTextbox(...)` taking `AttributedString` / `NSAttributedString`, and `insertNewImage(...)`.
  - `append(contentsOf:)` for `PaperMarkup` or a PencilKit `PKDrawing`.
  - `transformContent(_:)`, `indexableContent` and `featureSet`.
- `FeatureSet` has `.latest`, `.version1` and `.empty`.
  - Features include drawing, text, images, stickers, loupes, links, shapeFills, shapeStrokes and shapeOpacity.
  - `FeatureSet.colorMaximumLinearExposure` controls HDR Markup.
- `ShapeConfiguration.Shape` cases: rectangle, roundedRectangle, ellipse, line, arrowShape, chatBubble, regularPolygon and star.
- `UTType.paperkit` and `MarkupError`.

WWDC25 session 285 "Meet PaperKit" **[Apple]** <https://developer.apple.com/videos/play/wwdc2025/285/>:

- PaperKit "powers Apple's unique markup experience system-wide … Notes, Screenshots, QuickLook, and the Journal app". It is the same Markup users already know from macOS screenshots.
- On macOS it is "new to macOS Tahoe". The insertion UI is `MarkupToolbarViewController`, embedded with "the standard NSViewController embedding process".
- Persistence: save `dataRepresentation()` from the did-change-markup delegate callback.
- Forward compatibility: "When loading data from disk, it is essential to always verify the content version". Apple's best practice is to also store a pre-rendered thumbnail and show it on version mismatch, "exactly what apps like Notes are using".

**New in macOS 27: a typed element model.** **[SDK]** **[Apple]** WWDC26 session 372 "Unwrap PaperKit", <https://developer.apple.com/videos/play/wwdc2026/372>

- `PaperMarkup.subelements: MarkupOrderedSet` gives read/write access to every element on the canvas.
  - Element IDs are shape, image, link, loupe and stroke.
  - Also `PaperMarkup.backgroundColor` and `id`.
- `protocol Markup` and its concrete types:
  - `ShapeMarkup(frame:configuration:)` has `frame`, rotation, `fillColor`, `strokeColor`, `lineWidth`, `opacity`, start/end `LineMarker` (`.none` / `.arrow`) and `attributedText`.
  - `ImageMarkup`, `LinkMarkup` and `LoupeMarkup`.
- `MarkupID<Element>` is `Codable`.
- Per-element `allowedInteractions: MarkupInteractions` covers moving, resizing/rotating, deleting, styling and selecting, plus `.readOnly`.
- `MarkupAdornment` overlays are not persisted and are set via `paperMarkupViewController.adornments`. `MarkupAutoresizing` is also present.
- On the view controller: `selection` and `scrollConfiguration`. `showsVertical/HorizontalScrollIndicator` arrived in 26.1 and are deprecated in 27.
- `PKStrokePath` gains `id: UUID`. **[SDK]**
- Session 372 frames this as PaperKit opening up in "iOS, macOS and visionOS 27". **[Apple]** It gives no macOS-specific code or caveats.

### Option B: PencilKit directly

On macOS, PencilKit ships **only the data model**: `PKDrawing`, `PKStroke`, `PKStrokePath`, `PKInk`, `PKInkingTool`, `PKTool` and the `PKToolPicker*Item` types. **[SDK]**

There is no public `PKCanvasView` or `PKToolPicker` header for macOS. The symbol appears only in the `.tbd`, so it is private. PencilKit alone cannot give Slots an editing UI on macOS. Use it only through PaperKit, which embeds `PKDrawing` strokes.

### Option C: custom shape model + SwiftUI `Canvas`

- A `Codable` model: an array of Markup elements (rect, ellipse, arrow, text) with geometry and style, rendered with SwiftUI `Canvas` (macOS 12) or `CGContext`, with hit-testing and handles built by hand.
- Pros: full control of the file format, no dependence on Apple's PaperKit data versioning, trivially diffable and testable.
- Cons: you build selection, resize handles, text editing, undo, accessibility and the Liquid Glass toolbar yourself. That is weeks of work PaperKit already does.

### Option D: QuickLook / Markup extensions

- `QuickLookUI` on macOS (`QLPreviewPanel`, `QLPreviewView`, `QLPreviewingController`) has **no public Markup or editing API**. **[SDK]**
- SwiftUI `quickLookPreview(_:)` is preview only. **[SDK]**
- The Markup in Finder and Quick Look is delivered as a system extension that flattens edits into the file. It does not give back an editable model. **[Unverified]**
- Not viable for editable Markup.

## 5. Global hotkeys

- No SwiftUI or AppKit API registers a system-wide hotkey. **[SDK]** Searched in the macOS 27 SDK.
  - `keyboardShortcut(_:)` and `NSMenuItem.keyEquivalent` only fire while the app is active.
  - `NSEvent.addGlobalMonitorForEvents(matching:handler:)` sees events but cannot consume them, and it needs Accessibility / Input Monitoring consent. **[Unverified]** for the permission detail.
- **Carbon `RegisterEventHotKey`** is still in the macOS 27 SDK and is **not marked deprecated** in `HIToolbox/CarbonEvents.h`. **[SDK]**
  - Signature: `RegisterEventHotKey(UInt32 keyCode, UInt32 modifiers, EventHotKeyID, EventTargetRef, OptionBits, EventHotKeyRef*)`.
  - Available since 10.0. `kEventHotKeyExclusive` is available since 10.5.
  - It needs no TCC permission.
- **macOS 15 restriction** **[Apple]** Apple DTS, Developer Forums thread 763878, <https://developer.apple.com/forums/thread/763878>
  - Hotkeys whose only modifiers are Shift and/or Option fail to register, with error `-9868`. Apple did this deliberately to stop key-logging via hotkeys.
  - Each shortcut needs at least one modifier other than Shift or Option, such as Command or Control.
  - A later relaxation in 15.2 was reported. **[Unverified]**
  - Status on 26 and 27 was not re-checked. **[Unverified]**
- **`KeyboardShortcuts`** (sindresorhus) **[Secondary]** project README, <https://github.com/sindresorhus/KeyboardShortcuts>:
  - Requires macOS 10.15+. `repeatingKeyDownEvents(for:)` needs 13+.
  - It is "fully sandboxed and Mac App Store compatible", uses Carbon "including registering global keyboard shortcuts", and causes no permission dialogs.
  - It ships a SwiftUI `KeyboardShortcuts.Recorder` that stores shortcuts in `UserDefaults` and warns about conflicts with system and main-menu shortcuts.
  - The README does not mention the Sequoia Option-only restriction.
  - No media keys, and no Caps Lock.

## 6. Drag-out

- **`Transferable` + `.draggable(_:)`** (macOS 13) **[SDK]** `CoreTransferable` swiftinterface:
  - `FileRepresentation(contentType:shouldAttemptToOpenInPlace:exporting:)` and `FileRepresentation(exportedContentType:...)`
  - `DataRepresentation`, `ProxyRepresentation`, `CodableRepresentation` and `SentTransferredFile`
  - Plus `.suggestedFileName(_:)` and `.exportingCondition(_:)`
  - This is the SwiftUI path for dragging a Shot out as a PNG with the Markup flattened.
- **SwiftUI drag configuration (macOS 26)** **[SDK]**:
  - `DragConfiguration` with `operationsOutsideApp` (`allowCopy` / `allowMove` / `allowDelete`) and `.dragConfiguration(_:)`.
  - Multi-item drags come from `draggable(containerItemID:)`, `dragContainer(for:...)`, `dragContainerSelection(...)`, `onDragSessionUpdated(_:)` and `dragPreviewsFormation(_:)`. Their annotation reads `iOS 27.0, macOS 26.0`, so they are usable on macOS 26.
  - Dragging a whole Slot (several Shots) out at once is possible from SwiftUI.
- **`onDrag { NSItemProvider }`** (macOS 10.15) **[SDK]** is the older SwiftUI path, useful when you need `NSItemProvider` file promises.
- **`NSFilePromiseProvider`** (macOS 10.12) **[SDK]** `AppKit.framework/Headers/NSFilePromiseProvider.h`:
  - `init(fileType:delegate:)`.
  - The delegate provides `filePromiseProvider(_:fileNameForType:)`, `filePromiseProvider(_:writePromiseTo:completionHandler:)` and an optional operation queue.
  - Use it from AppKit when rendering is expensive and should run only when the user actually drops, or when exporting a Slot as a folder.
- **Reordering Shots in a Slot (macOS 27)** **[SDK]** **[Apple]** WWDC26 session 269:
  - `reorderable()` / `reorderable(collectionID:)` on `ForEach` content, and `reorderContainer(for:...)`.
  - Works with `List` and `LazyVGrid`.
  - It is 27-only, so it needs a fallback (`onMove` / `onDrop`) on 26.

## 7. Minimum OS versions and distribution limits

| Area | API | Min macOS |
| --- | --- | --- |
| Glass (SwiftUI) | `glassEffect`, `Glass`, `GlassEffectContainer`, `.glass` button styles | 26.0 |
| Glass (AppKit) | `NSGlassEffectView`, `NSGlassEffectContainerView`, `NSBezelStyleGlass` | 26.0 |
| Glass, interactive (AppKit) | `NSGlassEffectView.effectIsInteractive` | 27.0 |
| Menu bar icon | `MenuBarExtra` | 13.0 |
| Menu bar icon | `NSStatusItem` | 10.0 |
| Menu bar icon | `expandedInterfaceDelegate` | 27.0 |
| Capture | `SCScreenshotManager.captureImage(contentFilter:)` | 14.0 |
| Capture | `captureImage(in:)` | 15.2 |
| Capture | `captureScreenshot(...)` + `SCScreenshotConfiguration` | 26.0 |
| Capture | `SCContentSharingPicker` | 14.0 |
| Capture | `SCContentSharingPicker.isAvailable` | 27.0 |
| Markup | PaperKit `PaperMarkupViewController`, `PaperMarkup` | 26.0 |
| Markup | PaperKit typed elements (`subelements`, `ShapeMarkup`, …) | 27.0 |
| Hotkeys | Carbon `RegisterEventHotKey` | 10.0 (macOS 15 Option/Shift-only rule) |
| Hotkeys | `KeyboardShortcuts` package | 10.15 |
| Drag-out | `Transferable` / `draggable` | 13.0 |
| Drag-out | `DragConfiguration`, drag containers | 26.0 |
| Drag-out | `NSFilePromiseProvider` | 10.12 |
| Reorder | `reorderable()` / `reorderContainer` | 27.0 |

Every API above is usable outside the Mac App Store; none requires the App Sandbox. Limits for a Developer ID or locally signed build:

- Screen Recording TCC consent is still required, along with the periodic bypass alert.
- `persistent-content-capture` is not realistically available to a screenshot app.
- Signing identity stability affects whether the TCC grant persists. **[Unverified]**
- Developer ID builds need notarization to launch cleanly for other users. Local-only builds do not.

## Recommended stack for Slots

1. **App shell:** SwiftUI app with an AppKit `NSApplicationDelegate`.
   - Create the Menu bar icon with `NSStatusItem` and host SwiftUI in an `NSPanel` (or `NSPopover`) anchored to the status button.
   - This makes it possible to open the panel from a hotkey, accept drops on the Menu bar icon, and split left-click and right-click.
   - On macOS 27, set `expandedInterfaceDelegate` behind `#available(macOS 27, *)` for correct keyboard navigation.
   - `MenuBarExtra(.window)` is the simpler fallback if programmatic opening turns out not to matter.
2. **Liquid Glass:**
   - Rely on system chrome first: toolbar, `.buttonStyle(.glass)` / `.glassProminent`.
   - Use `glassEffect` inside a `GlassEffectContainer` only for the floating capture HUD and the Markup toolbar.
   - In AppKit-hosted overlays, such as the region-selection panel, use `NSGlassEffectView`.
   - Do not hand-roll blur or materials.
3. **Capture:**
   - ScreenCaptureKit `SCScreenshotManager.captureScreenshot(rect:configuration:)` for region Shots, using a custom per-display selection overlay.
   - `captureScreenshot(contentFilter:configuration:)` with a window or display filter for window and full-screen Shots.
   - Use `SCContentSharingPicker` as an optional window/display path to reduce bypass alerts.
   - Check `CGPreflightScreenCaptureAccess()` at launch and deep-link to System Settings when it is denied.
4. **Markup:** PaperKit.
   - Show the Shot image as `PaperMarkupViewController.contentView`, and add a `MarkupToolbarViewController`.
   - Persist each Shot as: original image file + `PaperMarkup.dataRepresentation()` blob + a pre-rendered flattened PNG (used as thumbnail, drag-out payload and version-mismatch fallback) + the Comment as plain text in Slots' own model.
   - Use the macOS 27 `subelements` / `ShapeMarkup` API only where needed, behind `#available`.
   - Keep Option C (custom model + `Canvas`) as the fallback if PaperKit proves too rigid.
5. **Hotkeys:** the `KeyboardShortcuts` package (Carbon-based, no permission prompt) with its SwiftUI `Recorder`. Ship defaults that include Command or Control, never Option/Shift-only.
6. **Drag-out:**
   - Make Shot `Transferable` with `FileRepresentation(exportedContentType: .png)` that writes the flattened image, plus `.suggestedFileName`, used via `.draggable`.
   - Use macOS 26 drag containers for dragging a whole Slot.
   - Fall back to `NSFilePromiseProvider` only if lazy rendering is needed.
   - Use `reorderable()` for ordering Shots in a Slot on 27, with `onMove` on 26.

## Open risks

- **Screen Recording re-consent.** The recurring "bypass the system private window picker" alert can't be suppressed for a region-capture app without the restricted entitlement. The cadence on 26 and 27 is unverified. This is the biggest UX risk, so measure it on a real macOS 27 install early.
- **Whether `captureScreenshot(rect:)` triggers the alert** is unverified. Prototype it.
- **TCC grant loss on re-sign.** Local builds with changing signatures may lose the Screen Recording grant. Use a stable signing identity. **[Unverified]**
- **PaperKit lock-in.**
  - The Markup data format is opaque and Apple-versioned.
  - Shots must store a flattened PNG fallback.
  - The typed element model is macOS 27-only.
  - PaperKit on macOS is new, and its macOS-specific behaviour was not exercised here. In session 372, the PaperKit demos ran on iPad.
- **`MenuBarExtra` has no programmatic open/close.** This drives the `NSStatusItem` recommendation.
- **Hotkey rules.** The macOS 15 Option/Shift-only rule (`-9868`). Status on 26 and 27 is not re-checked.
- **Liquid Glass keeps moving.** macOS 27 changed glass appearance, corner radii and the tint slider automatically. Custom glass should stay minimal so it tracks system changes.
- **Nothing compiled.** This environment has Command Line Tools only, with no Xcode. Every API here was checked by reading SDK interfaces, not by building.

## Sources

Apple SDK (`/Library/Developer/CommandLineTools/SDKs/MacOSX27.0.sdk/System/Library/Frameworks/`):

- `SwiftUI.framework` and `SwiftUICore.framework` `.swiftinterface`
- `AppKit.framework/Headers/NSGlassEffectView.h`, `NSStatusItem.h`, `NSStatusItemExpandedInterfaceSession.h`, `NSButton.h`, `NSButtonCell.h`, `NSToolbarItem.h`, `NSFilePromiseProvider.h`
- `ScreenCaptureKit.framework/Headers/SCScreenshotManager.h`, `SCContentSharingPicker.h`, `SCStream.h`, `SCError.h`
- `CoreGraphics.framework/Headers/CGWindow.h`, `CGDirectDisplay.h`
- `PaperKit.framework` and `PencilKit.framework` `.swiftinterface` and headers
- `QuickLookUI.framework/Headers`
- `Carbon.framework/.../HIToolbox.framework/Headers/CarbonEvents.h`
- `CoreTransferable.framework` `.swiftinterface`

Apple primary:

- WWDC25 session 285 "Meet PaperKit": <https://developer.apple.com/videos/play/wwdc2025/285/>
- WWDC26 session 269 "What's new in SwiftUI": <https://developer.apple.com/videos/play/wwdc2026/269/>
- WWDC26 session 289 "Modernize your AppKit app": <https://developer.apple.com/videos/play/wwdc2026/289/>
- WWDC26 session 372 "Unwrap PaperKit": <https://developer.apple.com/videos/play/wwdc2026/372>
- Apple Developer Forums thread 765103 (DTS, ScreenCaptureKit bypass alert): <https://developer.apple.com/forums/thread/765103>
- Apple Developer Forums thread 763878 (DTS, Sequoia hotkey modifiers): <https://developer.apple.com/forums/thread/763878>

Secondary:

- sindresorhus/KeyboardShortcuts README: <https://github.com/sindresorhus/KeyboardShortcuts>
- MacRumors, 9to5Mac and TidBITS coverage of macOS 15 Screen Recording prompts (2024)
