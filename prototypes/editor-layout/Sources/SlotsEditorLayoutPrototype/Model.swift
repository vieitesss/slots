// PROTOTYPE: throwaway. In-memory state: one Shot plus the switcher's choices. Nothing is saved except the switcher's last choices.
import AppKit
import Observation
import ScreenCaptureKit
import SwiftUI

func log(_ s: String) { FileHandle.standardError.write(("[proto] " + s + "\n").data(using: .utf8)!) }

enum Variant: String, CaseIterable {
  case A, B, C, D
  var name: String {
    switch self {
    case .A: "Glass sheet, actions under the Comment"
    case .B: "Two columns, actions on the right"
    case .C: "Header bar above the Shot"
    case .D: "Composer card"
    }
  }
}

enum SizePreset: String, CaseIterable {
  case tiny, small, medium, wide, tall, full
  var title: String {
    switch self {
    case .tiny: "Tiny"
    case .small: "Small"
    case .medium: "Medium"
    case .wide: "Very wide"
    case .tall: "Very tall"
    case .full: "Full screen"
    }
  }

  func size(in screen: CGSize) -> CGSize {
    switch self {
    case .tiny: CGSize(width: 96, height: 64)
    case .small: CGSize(width: 340, height: 190)
    case .medium: CGSize(width: 900, height: 560)
    case .wide: CGSize(width: screen.width, height: 150)
    case .tall: CGSize(width: 440, height: screen.height)
    case .full: screen
    }
  }
}

enum SmallRule: String, CaseIterable {
  case actual, enlarge
  var name: String { self == .actual ? "Actual size" : "Enlarge up to 3×" }
}

struct ShotState {
  var image: CGImage
  var crop: CGRect?
}

@MainActor @Observable final class Shot {
  var image: CGImage
  let scale: CGFloat
  /// Non-destructive crop in image points, top-left origin. nil = whole image.
  var crop: CGRect?
  var comment = ""
  /// Set by Re-capture so it can be undone.
  var beforeRecapture: ShotState?

  init(image: CGImage, scale: CGFloat) {
    self.image = image
    self.scale = scale
  }

  var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
  var visibleSize: CGSize { crop?.size ?? pointSize }
  var fullImage: NSImage { NSImage(cgImage: image, size: pointSize) }

  var visibleCG: CGImage {
    guard let c = crop else { return image }
    let px = CGRect(x: c.minX * scale, y: c.minY * scale, width: c.width * scale, height: c.height * scale).integral
    return image.cropping(to: px) ?? image
  }

  var visibleImage: NSImage { NSImage(cgImage: visibleCG, size: visibleSize) }
}

@MainActor @Observable final class Store {
  static let shared = Store()

  var variant: Variant { didSet { remember() } }
  var preset: SizePreset { didSet { remember() } }
  var smallRule: SmallRule { didSet { remember() } }
  /// false: a fresh capture opened from the Preview. true: a Shot already filed into a Slot.
  var saved = false
  var shot: Shot
  var names = ["Inbox", "Login bug", "Slot 3", "Onboarding redesign", "Slot 5"]
  var current = 1
  var destination = 1
  var savedSlot = 1
  var tool = 1
  var cropping = false
  var cropDraft = CGRect.zero
  @ObservationIgnored var cropDragStart: CGRect?
  var showUndoRecapture = false
  var editorOpen = false
  var lastAction = "Ready"
  var screenSize: CGSize = CGSize(width: 1512, height: 982)
  @ObservationIgnored var screen: (image: CGImage, scale: CGFloat)?
  @ObservationIgnored var regionShift = 0

  init() {
    let d = UserDefaults.standard
    variant = d.string(forKey: "proto.variant").flatMap(Variant.init) ?? .A
    preset = d.string(forKey: "proto.preset").flatMap(SizePreset.init) ?? .medium
    smallRule = d.string(forKey: "proto.smallRule").flatMap(SmallRule.init) ?? .enlarge
    shot = Shot(image: Store.blank, scale: 2)
    let args = CommandLine.arguments
    for (i, a) in args.enumerated() where i + 1 < args.count {
      switch a {
      case "--variant": if let v = Variant(rawValue: args[i + 1].uppercased()) { variant = v }
      case "--size": if let p = SizePreset(rawValue: args[i + 1]) { preset = p }
      default: break
      }
    }
    if args.contains("--saved") { saved = true }
  }

  private func remember() {
    let d = UserDefaults.standard
    d.set(variant.rawValue, forKey: "proto.variant")
    d.set(preset.rawValue, forKey: "proto.preset")
    d.set(smallRule.rawValue, forKey: "proto.smallRule")
  }

  static let blank: CGImage = {
    let ctx = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return ctx.makeImage()!
  }()

  /// What the layout sizes against: the whole image while cropping, the cropped part otherwise.
  var layoutContent: CGSize { cropping ? shot.pointSize : shot.visibleSize }
  var full: CGRect { CGRect(origin: .zero, size: shot.pointSize) }

  // MARK: Screen content

  /// Grabs the main screen once so Shots show real content. Falls back to a drawn fake screen without permission.
  func loadScreen() async {
    let main = NSScreen.main!
    screenSize = main.frame.size
    if CGPreflightScreenCaptureAccess(), let grab = await Self.grab(main) {
      screen = grab
      log("using a real screen grab \(grab.image.width)×\(grab.image.height)")
    } else {
      let r = ImageRenderer(content: FakeScreen().frame(width: screenSize.width, height: screenSize.height))
      r.scale = 2
      screen = (r.cgImage ?? Self.blank, 2)
      log("no Screen Recording permission: using a drawn fake screen")
    }
    newShot()
  }

  static func grab(_ screen: NSScreen) async -> (image: CGImage, scale: CGFloat)? {
    do {
      let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
      let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID
      guard let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
      let filter = SCContentFilter(display: display, excludingWindows: [])
      let s = CGFloat(filter.pointPixelScale)
      let cfg = SCStreamConfiguration()
      cfg.width = Int(filter.contentRect.width * s)
      cfg.height = Int(filter.contentRect.height * s)
      cfg.showsCursor = false
      cfg.captureResolution = .best
      return (try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg), s)
    } catch {
      log("screen grab failed: \(error)")
      return nil
    }
  }

  private func region(_ size: CGSize) -> CGImage {
    guard let (img, s) = screen else { return Self.blank }
    let W = screenSize.width, H = screenSize.height
    let w = min(size.width, W), h = min(size.height, H)
    let fx: [CGFloat] = [0.5, 0.15, 0.85, 0.3, 0.7], fy: [CGFloat] = [0.35, 0.6, 0.2, 0.8, 0.5]
    let k = regionShift % fx.count
    let r = CGRect(x: (W - w) * fx[k], y: (H - h) * fy[k], width: w, height: h)
    return img.cropping(to: CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s).integral) ?? img
  }

  // MARK: Switcher actions

  /// A new image of the current size preset. The Comment is kept so long Comments can be judged across sizes.
  func newShot() {
    let comment = shot.comment
    withAnimation(.snappy) {
      cropping = false
      showUndoRecapture = false
      shot = Shot(image: region(preset.size(in: screenSize)), scale: screen?.scale ?? 2)
      shot.comment = comment
    }
  }

  func setPreset(_ p: SizePreset) {
    preset = p
    newShot()
  }

  func setSaved(_ s: Bool) {
    saved = s
    showUndoRecapture = false
    if s { savedSlot = destination }
  }

  func note(_ s: String) { lastAction = s; log(s) }

  // MARK: Editor actions

  func done() {
    if saved {
      note("Done · autosaved in \(names[savedSlot])")
    } else {
      savedSlot = destination
      current = destination
      saved = true
      note("Done · filed into \(names[destination]); reopening shows it as a saved Shot")
    }
    cropping = false
    showUndoRecapture = false
    EditorWindow.shared.hide()
  }

  func discard() {
    guard !saved else { return }
    note("Discarded; reopening shows a new Shot")
    EditorWindow.shared.hide()
    regionShift += 1
    shot.comment = ""
    newShot()
  }

  func copy() {
    let item = NSPasteboardItem()
    if let png = NSBitmapImageRep(cgImage: shot.visibleCG).representation(using: .png, properties: [:]) {
      item.setData(png, forType: .png)
    }
    if !shot.comment.isEmpty { item.setString(shot.comment, forType: .string) }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([item])
    note("Copied image + Comment")
  }

  /// Simulated: hides the editor, swaps in another part of the screen, keeps the Comment, clears crop.
  func recapture() {
    guard saved else { return }
    EditorWindow.shared.hide()
    note("Re-capture (simulated): editor off screen")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in
      shot.beforeRecapture = ShotState(image: shot.image, crop: shot.crop)
      regionShift += 1
      shot.image = region(preset.size(in: screenSize))
      shot.crop = nil
      cropping = false
      showUndoRecapture = true
      note("Re-captured; Comment kept, crop cleared")
      EditorWindow.shared.show()
    }
  }

  func undoRecapture() {
    guard let before = shot.beforeRecapture else { return }
    withAnimation(.snappy) {
      shot.image = before.image
      shot.crop = before.crop
      shot.beforeRecapture = nil
      showUndoRecapture = false
    }
    note("Re-capture undone")
  }

  func toggleCrop() {
    if cropping { cancelCrop(); return }
    cropDraft = shot.crop ?? full
    withAnimation(.snappy) { cropping = true }
  }

  func applyCrop() {
    withAnimation(.snappy) {
      shot.crop = cropDraft.equalTo(full) ? nil : cropDraft
      cropping = false
    }
    note("Cropped to \(Int(shot.visibleSize.width))×\(Int(shot.visibleSize.height)) pt")
  }

  func cancelCrop() { withAnimation(.snappy) { cropping = false } }
  func resetCrop() { cropDraft = full }
}

/// Stand-in screen content when Screen Recording is not granted.
struct FakeScreen: View {
  var body: some View {
    ZStack(alignment: .topLeading) {
      LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
      ForEach(0..<4, id: \.self) { i in
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 6) { ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 11) } }
          ForEach(0..<14, id: \.self) { l in
            Text("let value\(l) = compute(\(i), \(l)) // window \(i + 1), line \(l + 1)")
              .font(.system(size: 13, design: .monospaced)).foregroundStyle(.black.opacity(0.75))
          }
        }
        .padding(14)
        .frame(width: 520, height: 330, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .offset(x: 60 + CGFloat(i) * 300, y: 60 + CGFloat(i % 2) * 360)
      }
    }
  }
}
