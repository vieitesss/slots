// PROTOTYPE: throwaway. Real-looking Shots rendered at 2× (Retina), with small UI text,
// so band size and shrink-readability can be judged against realistic pixels.
import SwiftUI

@MainActor
enum Samples {
  static func render<V: View>(_ v: V, _ w: CGFloat, _ h: CGFloat) -> CGImage {
    let r = ImageRenderer(content: v.frame(width: w, height: h).environment(\.colorScheme, .light))
    r.scale = 2
    return r.cgImage!
  }

  static func shots() -> [Shot] {
    [
      Shot(image: render(FullScreen(), 1512, 982), comment: """
        The build fails only on this machine. Look at the red line in the terminal pane:
            error: cannot find 'SlotStore' in scope
        It started after the rename in SlotStore.swift. Suggest a fix that keeps the public API.
        """, source: "full screen 3024×1964"),
      Shot(image: render(Settings(), 860, 560), comment: "The \"Clear Slot after copy\" switch is on by default. It should be off.", source: "window 1720×1120"),
      Shot(image: render(Toast(), 380, 104), comment: "This error shows up when the Wi-Fi drops for a second. Why is the timeout -1001 and not a retry?", source: "small region 760×208"),
      Shot(image: render(Sidebar(), 300, 700), comment: "", source: "tall narrow 600×1400 (no Comment)"),
      Shot(image: render(Dashboard(), 720, 430), comment: """
        Numbers to check:
        - p95 latency jumps at 14:05
        - errors stay flat
        Is this the cache warming up? A very long line follows to check wrapping: https://example.com/dashboards/latency?from=now-6h&to=now&var-service=api-gateway&var-region=eu-west-1
        """, source: "region 1440×860"),
    ]
  }
}

// MARK: Mock UIs

private let mono11 = Font.system(size: 11, design: .monospaced)

private struct WindowChrome<Content: View>: View {
  var title: String
  @ViewBuilder var content: Content
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 7) {
        ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 11, height: 11) }
        Spacer()
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
        Spacer()
      }
      .padding(.horizontal, 12).frame(height: 30).background(Color(white: 0.93))
      content
    }
    .background(.white)
    .clipShape(RoundedRectangle(cornerRadius: 10))
    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.15)))
  }
}

private struct FullScreen: View {
  let code = """
  import Foundation

  @Observable final class SlotsModel {
      var slots: [Slot] = (1...5).map { Slot(number: $0) }
      var current = 1
      private let store: SlotStore

      init(store: SlotStore = .shared) {
          self.store = store
          slots = store.load()
      }

      func file(_ shot: Shot, into number: Int? = nil) {
          let n = number ?? current
          slots[n - 1].shots.append(shot)
          current = n
          try? store.save(slots)
      }

      func clear(_ number: Int) {
          slots[number - 1].shots.removeAll()
          try? store.save(slots)
      }
  }
  """
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 18) {
        Image(systemName: "apple.logo")
        Text("Xcode").bold(); Text("File"); Text("Edit"); Text("View"); Text("Find"); Text("Navigate"); Text("Editor"); Text("Product"); Text("Debug")
        Spacer()
        Text("3").padding(.horizontal, 5).background(RoundedRectangle(cornerRadius: 3).stroke())
        Image(systemName: "wifi"); Image(systemName: "battery.75"); Text("Sun 6 Dec  18:42")
      }
      .font(.system(size: 13)).padding(.horizontal, 14).frame(height: 26).background(Color(white: 0.96))
      ZStack {
        LinearGradient(colors: [Color(red: 0.25, green: 0.35, blue: 0.6), Color(red: 0.55, green: 0.4, blue: 0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
        WindowChrome(title: "Slots — SlotsModel.swift") {
          HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
              ForEach(["Slots", "  App", "    SlotsApp.swift", "    AppDelegate.swift", "  Model", "    SlotsModel.swift", "    Slot.swift", "    Shot.swift", "    SlotStore.swift", "  Capture", "    CaptureOverlay.swift", "    RegionPicker.swift", "  Editor", "    EditorSheet.swift", "    MarkupCanvas.swift", "  Copy", "    CopyLayout.swift", "    CommentBand.swift"], id: \.self) {
                Text($0).font(.system(size: 11)).foregroundStyle($0.hasSuffix("Model.swift") ? .blue : .primary)
              }
              Spacer()
            }
            .padding(10).frame(width: 220).background(Color(white: 0.965))
            Divider()
            VStack(spacing: 0) {
              HStack(alignment: .top, spacing: 10) {
                Text((1...24).map(String.init).joined(separator: "\n")).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                Text(code)
                Spacer()
              }
              .font(mono11).padding(10)
              Spacer()
              Divider()
              VStack(alignment: .leading, spacing: 3) {
                Text("$ swift build").foregroundStyle(.secondary)
                Text("Building for debugging...")
                Text("/Users/dev/Slots/Model/SlotsModel.swift:6:27: error: cannot find 'SlotStore' in scope").foregroundStyle(.red)
                Text("    private let store: SlotStore")
                Text("                       ^~~~~~~~~")
                Text("/Users/dev/Slots/Model/SlotsModel.swift:8:31: error: cannot find 'SlotStore' in scope").foregroundStyle(.red)
                Text("error: fatalError")
              }
              .font(mono11).frame(maxWidth: .infinity, alignment: .leading).padding(10).frame(height: 150, alignment: .top).background(Color(white: 0.98))
            }
          }
        }
        .padding(EdgeInsets(top: 40, leading: 60, bottom: 50, trailing: 300))
        VStack {
          Spacer()
          HStack(spacing: 10) {
            ForEach(["folder.fill", "safari.fill", "hammer.fill", "terminal.fill", "message.fill", "gearshape.fill"], id: \.self) {
              Image(systemName: $0).font(.system(size: 26)).foregroundStyle(.white).frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.35)))
            }
          }
          .padding(8).background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.3))).padding(.bottom, 6)
        }
      }
    }
  }
}

private struct Settings: View {
  var body: some View {
    WindowChrome(title: "Slots Settings") {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 8) {
          Label("General", systemImage: "gearshape").padding(4).background(RoundedRectangle(cornerRadius: 5).fill(Color.blue.opacity(0.15)))
          Label("Shortcuts", systemImage: "keyboard")
          Label("Capture", systemImage: "camera.viewfinder")
          Label("Copy", systemImage: "doc.on.doc")
          Label("Storage", systemImage: "internaldrive")
          Spacer()
        }
        .font(.system(size: 12)).padding(12).frame(width: 190).background(Color(white: 0.965))
        Divider()
        VStack(alignment: .leading, spacing: 14) {
          section("Behaviour", [("Open at login", "On"), ("Clear Slot after copy", "On"), ("Play sound on capture", "Off"), ("Preview stays for", "5 seconds")])
          section("Comment band", [("Font", "SF Mono"), ("Minimum size", "32 px")])
          Text("Comments are drawn under the image so web chats that drop pasted text still see them.").font(.system(size: 10)).foregroundStyle(.secondary)
          section("Storage", [("Location", "~/Library/Application Support/Slots"), ("Using", "184.2 MB (37 Shots)")])
          Spacer()
        }
        .padding(16)
      }
    }
    .padding(1)
  }

  func section(_ title: String, _ rows: [(String, String)]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
      VStack(spacing: 0) {
        ForEach(rows.indices, id: \.self) { i in
          HStack {
            Text(rows[i].0)
            Spacer()
            if rows[i].1 == "On" || rows[i].1 == "Off" {
              Capsule().fill(rows[i].1 == "On" ? Color.blue : Color(white: 0.85)).frame(width: 30, height: 17)
                .overlay(Circle().fill(.white).padding(2).frame(maxWidth: .infinity, alignment: rows[i].1 == "On" ? .trailing : .leading))
            } else {
              Text(rows[i].1).foregroundStyle(.secondary)
            }
          }
          .font(.system(size: 12)).padding(.horizontal, 10).padding(.vertical, 7)
          if i < rows.count - 1 { Divider().padding(.leading, 10) }
        }
      }
      .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.965)))
    }
  }
}

private struct Toast: View {
  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 24)).foregroundStyle(.yellow)
      VStack(alignment: .leading, spacing: 3) {
        Text("The operation couldn’t be completed.").font(.system(size: 12, weight: .semibold))
        Text("NSURLErrorDomain error -1001 (The request timed out.) while uploading “login-bug-2.png”.").font(.system(size: 10.5)).foregroundStyle(.secondary)
        HStack { Spacer(); Text("Retry").font(.system(size: 11)).padding(.horizontal, 10).padding(.vertical, 3).background(Capsule().fill(Color(white: 0.9))) }
      }
    }
    .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.97)))
  }
}

private struct Sidebar: View {
  let rows: [(String, String, String)] = [
    ("Ana", "Pushed 3 commits to main", "2m"), ("CI", "Build #418 failed on macos-26", "4m"), ("Leo", "Can you look at the paste bug?", "11m"),
    ("Bot", "Dependency check passed", "20m"), ("Sam", "Merged: Comment band wraps long lines", "35m"), ("CI", "Build #417 passed", "41m"),
    ("Ana", "Review requested: copy-layout", "1h"), ("Leo", "Screenshot attached (3 files)", "1h"), ("Bot", "Weekly digest is ready", "2h"),
    ("Sam", "Re: Slot names with emoji?", "3h"), ("CI", "Nightly archive uploaded", "5h"), ("Ana", "Closed: menu bar icon blurry", "6h"),
  ]
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Activity").font(.system(size: 13, weight: .bold)).padding(10)
      ForEach(rows.indices, id: \.self) { i in
        HStack(alignment: .top, spacing: 8) {
          Circle().fill([Color.blue, .orange, .green, .purple][i % 4].opacity(0.7)).frame(width: 22, height: 22)
            .overlay(Text(String(rows[i].0.prefix(1))).font(.system(size: 10, weight: .bold)).foregroundStyle(.white))
          VStack(alignment: .leading, spacing: 1) {
            HStack { Text(rows[i].0).font(.system(size: 11, weight: .semibold)); Spacer(); Text(rows[i].2).font(.system(size: 10)).foregroundStyle(.secondary) }
            Text(rows[i].1).font(.system(size: 10.5)).foregroundStyle(.secondary)
          }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        Divider()
      }
      Spacer()
    }
    .background(Color(white: 0.985))
  }
}

private struct Dashboard: View {
  let points: [Double] = [120, 118, 125, 122, 119, 121, 124, 260, 310, 290, 200, 160, 140, 132, 128, 126]
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("api-gateway · eu-west-1").font(.system(size: 13, weight: .semibold))
        Spacer()
        Text("Last 6 hours").font(.system(size: 11)).padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().stroke(Color.gray))
      }
      HStack(spacing: 10) {
        ForEach([("Requests", "48.2k/min"), ("Errors", "0.21 %"), ("p50", "84 ms"), ("p95", "312 ms")], id: \.0) { k, v in
          VStack(alignment: .leading, spacing: 2) { Text(k).font(.system(size: 10)).foregroundStyle(.secondary); Text(v).font(.system(size: 16, weight: .semibold, design: .rounded)) }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.96)))
        }
      }
      Text("p95 latency (ms)").font(.system(size: 10)).foregroundStyle(.secondary)
      GeometryReader { g in
        let maxV = points.max()!
        Path { p in
          for (i, v) in points.enumerated() {
            let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(points.count - 1), y: g.size.height * (1 - v / maxV))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
          }
        }.stroke(Color.orange, lineWidth: 2)
      }
      HStack { ForEach(["12:00", "13:00", "14:00", "15:00", "16:00", "17:00"], id: \.self) { Text($0); if $0 != "17:00" { Spacer() } } }
        .font(.system(size: 9)).foregroundStyle(.secondary)
    }
    .padding(14).background(.white)
  }
}
