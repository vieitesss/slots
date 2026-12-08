# Clipboard formats that agent chats accept

Research for issue #2. The question: when Slots copies one or more Shots with
their Comments, what pasteboard contents reach the model in each common agent
chat on macOS?

Researched 2026-12-05. Each claim is marked:

- **Verified (source)**: read in the target's own source code at a pinned
  commit, or in its official docs.
- **Verified (experiment)**: reproduced on this Mac (macOS 27, Darwin 27.0.0).
- **Inferred**: follows from verified facts about a shared layer (for example,
  an Electron app uses Chromium's paste code), but the app itself was not
  tested.
- **Unverified**: closed source, not testable here (GUI apps could not be
  clicked), and no first-party statement found.

## Pasteboard background

A macOS pasteboard holds a list of **items**. Each item holds one or more
**representations** (types) of the same thing, for example `public.png` and
`public.utf8-plain-text`.

| Reader API | What it sees | Status |
| --- | --- | --- |
| `-[NSPasteboard dataForType:]` | First item that has the type. One image only. | Verified (experiment) |
| `NSImage(pasteboard:)` / `initWithPasteboard:` | One image, first item. Also loads an image from a file URL. | Verified (experiment) |
| `readObjects(forClasses: [NSImage])` | One image per item. | Verified (experiment) |
| `-[NSPasteboard stringForType:]` | Strings of all items joined with `\n`. | Verified (experiment) |
| `pasteboardItems` loop | Every item and every type. | Verified (experiment) |

macOS synthesizes types on read. A pasteboard item with only `public.png`
also answers `dataForType: public.tiff` (TIFF built from the PNG), and
AppleScript `clipboard info` lists PNGf, TIFF, JPEG, GIF, BMP, and others. The
reverse also holds: a TIFF-only item answers PNG to AppleScript `«class PNGf»`.
**Verified (experiment).**

`NSPasteboard.writeObjects([NSImage])` writes only `public.tiff`.
**Verified (experiment).**

### Experiment

[`clipboard-formats-scripts/pb.swift`](clipboard-formats-scripts/pb.swift) writes one layout
to the general pasteboard and reports what each reader above returns. Results:

| Layout written | `dataForType` PNG | `NSImage(pasteboard:)` | `readObjects(NSImage)` | `stringForType` | Ghostty paste text |
| --- | --- | --- | --- | --- | --- |
| 1 item: PNG | 10px image | 10px | 1 | nil | none |
| 1 item: PNG + text | 10px | 10px | 1 | comment | comment |
| 1 item: text + PNG (text written first) | 10px | 10px | 1 | comment | comment |
| 1 item: PNG + HTML (`data:` URI `<img>`) + text | 10px | 10px | 1 | comment | comment |
| 2 items: PNG + text each | first only (10px) | first only | 2 (10px, 20px) | `Comment 1\nComment 2` | `Comment 1 Comment 2` |
| 2 items: `public.file-url` each | nil | 10px (read from file) | 0 | nil | `/tmp/.../shot\ 1.png /tmp/.../shot-2.png` |

Representation order inside one item did not change any reader's result.

## Terminals: what Cmd+V sends

A terminal can only send text to a TUI. On Cmd+V it wraps the text in
bracketed-paste markers (`ESC[200~ ... ESC[201~`). A TUI that wants an image
must read the pasteboard itself.

| Terminal | Cmd+V behaviour | Status |
| --- | --- | --- |
| Ghostty | For each item, a file URL becomes its shell-escaped path, otherwise the item's plain string. Items are joined with a space. If no item has either, the paste is reported unavailable and nothing is sent. Source: `macos/Sources/Helpers/Extensions/NSPasteboard+Extension.swift` (`getOpinionatedStringContents`) and `Ghostty.App.swift` (`readClipboard`) at ghostty-org/ghostty@11fc1fbb488a6b2e463e9553ba1a6d81ba01f9e2. | Verified (source). The "nothing sent for image-only" part is inferred from `GHOSTTY_CLIPBOARD_READ_UNAVAILABLE`. |
| iTerm2 | Prefers `NSPasteboardTypeFileURL` over `NSPasteboardTypeString`. File URLs become shell-escaped paths joined with spaces. Otherwise the string. Source: `sources/Categories/NSStringITerm.m` (`stringFromPasteboard`) at gnachman/iTerm2@987644ca28c56648690bf509347c451229d68009. Claude Code docs list Cmd+V as the image-paste key in iTerm2, which implies iTerm2 sends an empty bracketed paste for an image-only pasteboard. | Verified (source) for text. Empty-paste behaviour inferred from Claude Code docs. |
| Terminal.app | Closed source. | Unverified. Claude Code docs name Ctrl+V as the image key outside iTerm2, so do not rely on Cmd+V. |

So in any terminal, an item's text representation is what Cmd+V pastes. The
image in the same item is ignored by the terminal.

## Claude Code (v2.1.337)

Source: the shipped Bun binary at
`~/.local/share/claude/versions/2.1.337`, plus Bun's clipboard shim
(`src/jsc/bindings/image_coregraphics_shim.cpp` at
oven-sh/bun@5f3f8fe483e7ecae886ed65ac3c46193ab6d0b9c), plus docs at
<https://code.claude.com/docs/en/interactive-mode> and
<https://code.claude.com/docs/en/common-workflows>.

How images get in:

1. **Clipboard image, Ctrl+V (or Cmd+V in iTerm2), or an empty bracketed
   paste.** Claude Code calls `Bun.Image.fromClipboard()`. Bun calls
   `[NSPasteboard.generalPasteboard dataForType:]` for these UTIs, in order:
   `public.png`, `public.heic`, `public.heif`, `public.avif`, `public.jpeg`,
   `org.webmproject.webp`, `com.compuserve.gif`, `com.microsoft.bmp`,
   `public.tiff`. Fallback: AppleScript `the clipboard as «class PNGf»`. Both
   read the first item only. One image per keypress.
2. **Pasted text that contains absolute image paths.** The paste is split into
   lines. Each line is split on a space that comes before `/`, `"/`, `'/`, or a
   Windows drive. If every segment of a line is a path, each path that ends in
   `.png`, `.jpg`, `.jpeg`, `.gif`, or `.webp` and exists becomes an image chip
   (`[Image #N]`). Other lines stay as text. Backslash-escaped spaces are
   unescaped. A line that mixes prose and a path stays text.
3. **Bare filename.** If the pasted text is a bare filename, Claude Code asks
   AppleScript for `POSIX path of (the clipboard as «class furl»)` and matches
   by basename.

Claude Code also shows "Image in clipboard · ctrl+v to paste" when it detects
an image on the pasteboard.

Pty experiment ([`clipboard-formats-scripts/cc_pty.py`](clipboard-formats-scripts/cc_pty.py), isolated
`CLAUDE_CONFIG_DIR`, dummy API key, nothing submitted). Payloads are the bytes a
terminal would send. **Verified (experiment):**

| Payload | Pasteboard | Result |
| --- | --- | --- |
| Ctrl+V | 1 item PNG | 1 chip |
| Ctrl+V | 2 items PNG + text | 1 chip (first item, per Bun source) |
| Empty bracketed paste | 1 item PNG | 1 chip |
| Empty bracketed paste | 1 item TIFF only | 1 chip |
| Empty bracketed paste | 2 file URLs, no image data | no chip |
| Paste `/abs/shot-2.png` | any | 1 chip |
| Paste `/abs/shot\ 1.png /abs/shot-2.png` (Ghostty/iTerm2 format for 2 copied files) | any | 2 chips |
| Paste `Comment 1\n/abs/shot\ 1.png\nComment 2\n/abs/shot-2.png` | any | 2 chips, comment lines kept as text |
| Paste `file:///abs/shot-2.png` | any | text only, no chip |
| Paste `look at /abs/shot-2.png please` | any | text only, no chip |

## Codex CLI

Source: openai/codex@dac6ca8ac33ffd40be31617eaaf991f7ff105a38, files
`codex-rs/tui/src/chatwidget/clipboard.rs`, `clipboard_paste.rs`,
`clipboard_paste/macos.rs`, `paste_input.rs`. Codex was not installed here, so
nothing below was run. **Verified (source).**

1. **Ctrl+V or Alt+V** reads one image (`paste_image_as_png`). Order:
   - A copied file wins over its preview: the first decodable image file in
     the pasteboard's file list.
   - Else, iterate pasteboard items. In the first item with an image, prefer
     `public.png`, else `public.jpeg`. A TIFF-only item falls through.
   - Else, arboard `get_image()` (TIFF via NSImage).
   - The image is re-encoded as PNG.
2. **Pasted text** of 2 characters up to the large-paste threshold is checked
   with `normalize_pasted_path`. It accepts one path: plain, quoted,
   shell-escaped, or a `file://` URL. More than one token returns no path. The
   file must exist and have an image extension. Then it becomes an image
   attachment. Otherwise the text is inserted.

So Codex takes one image per paste. Two shell-escaped paths (what Ghostty and
iTerm2 send for two copied files) paste as text. Image + text in one item
attaches the image on Ctrl+V; Cmd+V pastes only the text.

## Browsers

### Chrome and other Chromium browsers

Source: chromium/chromium@266ce6d5651d3b992f1cd766705e574a8057c582,
`ui/base/clipboard/clipboard_mac.mm`,
`ui/base/clipboard/clipboard_util_mac.mm`,
`third_party/blink/renderer/core/clipboard/data_object.cc` and
`data_object_item.cc`. **Verified (source).**

The `paste` event's `clipboardData` gets one entry per MIME type:

- `text/plain` (from `stringForType:`, which joins all items), `text/html`
  (HTML, or RTF converted to HTML), `image/svg+xml`, `text/rtf`.
- **If any item has a file URL**: one `File` per item with a file URL
  (`FilesFromPasteboard` loops `pasteboardItems`). Images are then ignored,
  matching Safari, because Finder puts both the file and its icon on the
  pasteboard.
- **Otherwise, if `NSImage` can read the pasteboard**: exactly one `File`
  named `image.png`. `ReadPng` uses `dataForType: public.png` (first item),
  else `NSImage initWithPasteboard:` transcoded to PNG. A TIFF-only item works.

So in Chrome: one image + text in one item gives the page one `image.png` file
and `text/plain`. Several image items give one image (the first) and the
joined text. Several file URLs give several files.

### Safari (WebKit)

Source: WebKit/WebKit@06b58e877a55200e3a7ea93125c4c2ca5839c9a3,
`Source/WebCore/platform/cocoa/PasteboardCocoa.mm` (`Pasteboard::read`,
`fileContentState`) and `Source/WebCore/dom/DataTransfer.cpp`.
**Verified (source).**

- **File URLs on the pasteboard**: every file path becomes a `File`. In this
  state WebKit treats the pasteboard as "may contain file paths". It hides
  `text/plain` from the page and exposes only `Files`, `text/uri-list`, and
  `text/html`.
- **No file URLs**: WebKit loops over **all** pasteboard items. Each item
  gives at most one image `File`, the highest-fidelity type among PNG, TIFF
  (converted to PNG and labelled `image/png`), JPEG, GIF, SVG. Safe text types
  (`text/plain`, `text/html`) stay readable next to `Files`, unless a URL type
  on the pasteboard suggests the text could hold a file path.

So Safari is the one target that turns several image items into several files.

### claude.ai and chatgpt.com

Their paste handlers are closed source. What they can receive is fixed by the
browser rules above. What they do with it is **unverified**:

- Anthropic's help center says images can be pasted from the clipboard, in
  JPEG, PNG, GIF, or WebP, up to 20 files per chat
  (<https://support.claude.com/en/articles/8241126-upload-files-to-claude>).
- OpenAI's image FAQ says an image copied to the clipboard can be pasted, in
  PNG, JPEG, or non-animated GIF
  (<https://help.openai.com/en/articles/8400551-chatgpt-image-inputs-faq>).
- Whether either app also inserts `text/plain` when the paste carries an image,
  or uploads every `File` when there are several, is unverified.

## Desktop apps and editors

| Target | What is known | Status |
| --- | --- | --- |
| Claude desktop | Widely reported to be an Electron wrapper around claude.ai, so it should get Chrome's paste data. | Inferred |
| ChatGPT desktop (macOS) | Native app. Help center documents attachments and a screenshot tool, but not paste formats (<https://help.openai.com/en/articles/9295234>). | Unverified |
| VS Code chat | `PasteImageProvider` takes the first of `image/png`, `image/jpeg`, `image/jpg`, `image/bmp`, `image/gif`, `image/tiff` in the data transfer and attaches **one** image. It only runs when an extension with the `chatReferenceBinaryData` proposed API (GitHub Copilot Chat) is installed. When an image is present, the text provider skips its "pasted text attachment" path. Source: `src/vs/workbench/contrib/chat/browser/widget/input/editor/chatPasteProviders.ts` at microsoft/vscode@b2edd04d952fa6b8a828d3abbc1c34f4e2ae65fe. VS Code is Electron, so its data transfer follows Chrome's rules. | Verified (source). Whether the text is also inserted next to the image chip is unverified. |
| Cursor | VS Code fork with its own closed-source chat. | Unverified. Likely Chrome's rules, since Cursor is Electron. |
| Slack desktop | Electron. Help center documents drag-and-drop and the file picker, up to 10 files per message, but not clipboard paste (<https://slack.com/help/articles/201330736-Add-files-to-Slack>). | Unverified. Likely Chrome's rules. |

## Matrix

Key: **img** = image reaches the model, **txt** = text reaches the model,
**1** = only the first image, **n** = all images. "Clipboard" cases use real
image data on the pasteboard. "Paths" cases put absolute PNG paths in text.

| Target | 1 image | Image + text, one item | Several image items | Several file URLs | Paths in text |
| --- | --- | --- | --- | --- | --- |
| Claude Code (Ghostty) | img via Ctrl+V | Cmd+V: txt. Ctrl+V: img. Two keystrokes. | Ctrl+V: 1 | Cmd+V: escaped paths, then n imgs | n imgs, one path per line or space-separated. Mixed prose lines stay text. |
| Claude Code (iTerm2) | img via Cmd+V or Ctrl+V | Cmd+V: txt only (string present, so not empty). Ctrl+V: img. | 1 | Cmd+V: escaped paths, then n imgs | as above |
| Claude Code (Terminal.app) | img via Ctrl+V (docs) | Ctrl+V: img. Cmd+V: txt (unverified). | 1 | unverified | as above |
| Codex CLI (any terminal) | img via Ctrl+V | Ctrl+V: img. Cmd+V: txt. | 1 | Ctrl+V: first image file | 1 img only if the paste is exactly one path |
| Chrome (claude.ai, chatgpt.com) | img (browser verified, site unverified) | browser gives img + txt; site unverified | browser gives 1 + joined txt | browser gives n files, plus any `text/plain` the items carry | text only |
| Safari (claude.ai, chatgpt.com) | img (browser verified, site unverified) | browser gives img + txt | browser gives n files + joined txt | browser gives n files, `text/plain` hidden | text only |
| Claude desktop | inferred like Chrome | inferred like Chrome | inferred 1 | inferred n files | text only |
| ChatGPT desktop | unverified | unverified | unverified | unverified | unverified |
| VS Code chat (Copilot) | img | img; txt unverified | 1 | 1 (first image file, inferred) | text only |
| Cursor | unverified | unverified | unverified | unverified | unverified |
| Slack | unverified, likely like Chrome | unverified | unverified, likely 1 | unverified, likely n | text only |

## Formats that matter

- **`public.png`**: read by every image path above. Put it first in each
  item.
- **`public.tiff`**: works as a fallback in Bun, Chromium, and WebKit. Codex
  falls back to arboard for it. Not needed if PNG is present, because macOS
  synthesizes TIFF on demand.
- **`public.utf8-plain-text`**: the only thing terminals paste. In browsers it
  arrives next to the image in Chrome and Safari, unless file URLs are present
  (Safari then hides it, and Chrome drops the image).
- **`public.file-url`**: makes Chrome and Safari expose real files, one per
  item, and makes Ghostty and iTerm2 paste escaped paths. It also makes
  Chrome drop any in-memory image, and Safari hide `text/plain`.
- **HTML or RTF with embedded images**: Chrome passes `text/html` through
  (RTF converted). No target above reads a `data:` URI image out of HTML as
  an attachment. Not worth writing.

## Hand tests (issue #9)

Run 2026-12-06 on this Mac. The agent wrote each layout with
[`clipboard-formats-scripts/pb.swift`](clipboard-formats-scripts/pb.swift)
(images are labelled SHOT 1 and SHOT 2). The human pasted with Cmd+V and
reported what landed in the composer. Nothing was sent to a model.
**Verified (experiment).**

Targets: claude.ai and x.com in Helium (a Chromium-based browser, so the
Chrome rules above apply), and Claude Code 2.1.337 in Rex.

| Layout (`pb.swift` mode) | claude.ai (Helium) | x.com (Helium) | Claude Code (Rex) |
| --- | --- | --- | --- |
| One item, PNG + text (`png+text`) | image only, text dropped | image only, text dropped | Cmd+V: text only. Ctrl+V: no image. |
| Two items, PNG + text each (`two-png`) | SHOT 1 only, no text | SHOT 1 only, no text | Cmd+V: `Comment 1 Comment 2` |
| Two file URLs (`files`) | both images | both images | both images (2 chips) |
| Text with escaped absolute paths (`paths`) | plain text | plain text | both images + both Comments, but the chips come first and the Comment lines after, so each Comment is no longer next to its Shot |

Follow-up with the two-items layout (`two-png`) only:

| Target | Result |
| --- | --- |
| chatgpt.com (Safari) | `Comment 1` and `Comment 2` as text, no images |
| gemini.google.com (Safari) | nothing pasted |
| gemini.google.com (Helium) | SHOT 1 image |

What this changes:

- **The web chats drop the text whenever the paste carries an image.**
  Chromium hands the page both, but claude.ai and x.com keep only the image. So
  strategy 1 below (one item, composite PNG + text) loses every Comment in
  these web chats.
- **Several image items never deliver more than one image to a web chat.**
  In Helium that is Chromium's limit (it exposes one image). In Safari, which
  exposes one file per item, chatgpt.com took only the text and
  gemini.google.com took nothing. claude.ai in Safari is untested.
- **File URLs are the only layout that delivered every image to all three
  targets** in one paste. They carry no Comment text.
- **No tested layout delivers images and Comments to a web chat in one
  paste.** Comments reach web chats only as a separate text paste, or drawn
  into the image.
- **Claude Code's Ctrl+V found no image in Rex** for the PNG + text item,
  unlike the Bun source reading above predicts. Not investigated. Cmd+V with
  file URLs or path text works.

Not tested by hand, still as in the matrix: claude.ai and x.com in Safari,
the other layouts in chatgpt.com and gemini.google.com, Claude desktop, ChatGPT desktop, Cursor, Slack, Terminal.app, pi,
opencode, and agy.

## Implications for Slots

Strategies ranked by how many targets read them:

1. **One item: composite PNG + plain-text comments.** This is the most
   universal. Every image reader gets the image from the first item. Terminals
   paste the text on Cmd+V and attach the image on Ctrl+V. Chrome and Safari
   pages receive both. Cost: Shots are merged into one image, and in terminals
   the user must press two keys.
2. **One item per Shot, each PNG + its Comment.** Only Safari (and any app
   that loops `pasteboardItems`) gets every image. Claude Code, Codex, Chrome,
   Electron apps, and VS Code get only the first image. Text from all items is
   joined, so all Comments still arrive. Write the first item as the
   composite or most important Shot if Slots uses this layout.
3. **Temp PNG files on disk + text with absolute paths, one per line, each
   after its Comment.** Claude Code turns every path line into an image and
   keeps the Comment lines as text, in every terminal, with one Cmd+V. Verified
   by experiment. Codex attaches an image only for a single bare path. Web and
   desktop chats see only text.
4. **File URLs, one item per Shot.** Chrome, Safari, and Electron apps get n
   real files. Ghostty and iTerm2 paste escaped paths, which Claude Code turns
   into n images. Costs: Chrome drops in-memory images and Safari hides
   `text/plain` in this state, so Comments must live elsewhere. Codex gets only
   the first image file on Ctrl+V.

A practical default: write one composite PNG + text item for "copy", and offer
temp files + paths (or file URLs) as a separate "copy for terminal agent"
mode. Mixing file URLs and in-memory images on one pasteboard is risky:
Chromium ignores the images once any file URL is present.

### Open risks

- claude.ai and x.com were tested by hand in Helium (see "Hand tests"):
  they drop text when an image is present. chatgpt.com, ChatGPT desktop,
  Cursor, and Slack paste handlers are closed source and still untested.
- Terminal.app Cmd+V behaviour with an image-only or image + text pasteboard
  is unverified.
- Temp files must outlive the paste. Claude Code reads the file when the paste
  is processed. Web chats upload `File` objects later, when the message is
  sent.
- Claude Code's path splitting changes between versions (this is v2.1.337,
  minified). A path inside a prose line stays text.
- Codex reads at most one image per Ctrl+V. Multi-Shot copies reach Codex only
  as the first image or as text.
