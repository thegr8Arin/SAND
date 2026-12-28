import AppKit

enum Pose: Int, CaseIterable, Identifiable {
  case idle, right, left, wave, jump, failed, waiting, running, review, look
  var id: Int { rawValue }
  var title: String {
    [
      "Idle", "Run right", "Run left", "Wave", "Jump", "Oops", "Waiting", "Run", "Thinking",
      "Look around",
    ][rawValue]
  }
  private static let durations = [
    [280, 110, 110, 140, 140, 320], [120, 120, 120, 120, 120, 120, 120, 220],
    [120, 120, 120, 120, 120, 120, 120, 220], [140, 140, 140, 280], [140, 140, 140, 140, 280],
    [140, 140, 140, 140, 140, 140, 140, 240], [150, 150, 150, 150, 150, 260],
    [120, 120, 120, 120, 120, 220], [150, 150, 150, 150, 150, 280],
    Array(repeating: 130, count: 16),
  ]
  var times: [Int] { Self.durations[rawValue] }
  var length: Double { Double(times.reduce(0, +)) / 1000 }
  func frame(at t: Double) -> Int {
    var ms = Int(max(0, t) * 1000) % times.reduce(0, +)
    for (index, duration) in times.enumerated() {
      if ms < duration { return index }
      ms -= duration
    }
    return 0
  }
}

enum Motion {
  static func macPoint(_ point: CGPoint, height: CGFloat) -> CGPoint {
    CGPoint(x: point.x, y: height - point.y)
  }
  static func gaze(x: CGFloat, y: CGFloat) -> Int {
    (Int((atan2(x, y) * 8 / .pi).rounded()) + 16) % 16
  }
  static func travel(_ a: CGPoint, _ b: CGPoint, progress: Double, lift: Double) -> CGPoint {
    let t = min(1, max(0, progress))
    let u = t * t * (3 - 2 * t)
    return CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u + 4 * lift * t * (1 - t))
  }
}

final class Atlas {
  static let shared = Atlas()
  private var cells = [Int: CGImage]()
  private struct Manifest: Decodable {
    struct Cell: Decodable { let rowIndex, columnIndex: Int }
    let lookDirections: [Cell]
  }
  private init() {
    let bundle = Bundle.module
    guard let file = bundle.url(forResource: "spritesheet-extended", withExtension: "png"),
      let config = bundle.url(forResource: "atlas-manifest", withExtension: "json"),
      let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: config)),
      let source = CGImageSourceCreateWithURL(file as CFURL, nil),
      let sheet = CGImageSourceCreateImageAtIndex(
        source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
      sheet.width == 1536, sheet.height == 2288, manifest.lookDirections.count == 16
    else { fatalError("The installed SAND artwork is damaged.") }
    for pose in Pose.allCases {
      for i in pose.times.indices {
        let dir = manifest.lookDirections[i]
        let col = pose == .look ? dir.columnIndex : i
        let row = pose == .look ? dir.rowIndex : pose.rawValue
        cells[pose.rawValue * 20 + i] = sheet.cropping(
          to: CGRect(x: col * 192, y: row * 208, width: 192, height: 208))
      }
    }
    cells[6] = sheet.cropping(to: CGRect(x: 6 * 192, y: 0, width: 192, height: 208))
    precondition(cells.count == 74)
  }
  func image(_ pose: Pose, _ frame: Int) -> CGImage {
    cells[pose.rawValue * 20 + frame]!
  }
}
