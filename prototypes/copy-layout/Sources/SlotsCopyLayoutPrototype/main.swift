// PROTOTYPE: throwaway. Entry point. `--dump <dir>` writes every output PNG and exits.
import AppKit

MainActor.assumeIsolated {
  let args = CommandLine.arguments
  if let i = args.firstIndex(of: "--dump"), args.indices.contains(i + 1) {
    let dir = URL(filePath: args[i + 1])
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let shots = Samples.shots(), t = Tuning(), n = shots.count
    func write(_ img: CGImage, _ name: String) {
      try! Render.png(img).write(to: dir.appending(path: name))
      print(name, img.width, "x", img.height)
    }
    for (k, s) in shots.enumerated() {
      write(Render.banded(s, label: nil, t), "copy-\(k + 1).png")
      write(Render.banded(s, label: "\(k + 1)/\(n)", t), "slot-file-\(k + 1).png")
    }
    write(Render.combined(shots, t).0, "slot-combined-5.png")
    write(Render.shrink(Render.combined(shots, t).0, longEdge: 1568), "slot-combined-5-shrunk.png")
    write(Render.combined(Array(shots.prefix(3)), t).0, "slot-combined-3.png")
    write(Render.combined(Array(shots.dropFirst()), t).0, "slot-combined-4-no-fullscreen.png")
    print(Render.slotComments(shots))
    exit(0)
  }
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.setActivationPolicy(.regular)
  app.run()
}
