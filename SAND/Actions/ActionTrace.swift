import AppKit

/// Per-run timing only. Never persist app names, URLs, control labels or user-entered values.
@MainActor final class ActionTrace: ObservableObject {
  @Published private(set) var summary = ""
  private var start = 0.0
  private var entries = [String]()
  private var moving = false
  private var intervals = [Double]()
  private var previous = 0.0
  private var steps = Set<Int>()
  private var keys = [Double]()
  func begin() {
    start = CACurrentMediaTime()
    entries = []
    keys = []
    summary = ""
    moving = false
  }
  func record(_ part: String) {
    guard start > 0 else { return }
    entries.append(String(format: "%5.2fs   ", CACurrentMediaTime() - start) + part)
  }
  func motion() {
    guard start > 0 else { return }
    previous = CACurrentMediaTime()
    intervals = []
    steps = []
    moving = true
  }
  func tick(_ time: Double, frame: Int) {
    guard moving else { return }
    intervals.append(time - previous)
    previous = time
    steps.insert(frame)
  }
  func arrived(at actual: CGPoint, target: CGPoint, pose: Pose) {
    guard moving else { return }
    moving = false
    let hz = intervals.isEmpty ? 0 : Double(intervals.count) / max(0.001, intervals.reduce(0, +))
    let gap = intervals.max() ?? 0
    record(
      String(
        format: "%@ · %d poses · %.0f Hz · %.0f ms max · %.1f pt off", pose.title, steps.count, hz,
        gap * 1000, hypot(actual.x - target.x, actual.y - target.y)))
  }
  func character() { keys.append(CACurrentMediaTime()) }
  func submit() {
    let spacing = zip(keys.dropFirst(), keys).map { 1000 * ($0 - $1) }
    record(
      String(
        format: "%d characters · %.0f ms mean · %.0f ms max", keys.count,
        spacing.reduce(0, +) / Double(max(spacing.count, 1)), spacing.max() ?? 0))
    keys = []
  }
  func finish(_ part: String) {
    guard start > 0 else { return }
    record(part)
    summary = entries.joined(separator: "\n")
    start = 0
    moving = false
  }
}

struct DockPath {
  let approach: CGPoint
  let landing: CGPoint
  let origin: CGPoint?
  init(home: CGPoint, icon: CGRect, screen: CGRect, width: CGFloat) {
    let bottom =
      abs(icon.midY - screen.minY) < min(abs(icon.midX - screen.minX), abs(screen.maxX - icon.midX))
    let sign: CGFloat = home.x < icon.midX ? -1 : 1
    let y = min(screen.maxY - 10, icon.maxY + 1)
    var x = icon.midX + sign * max(105, width * 0.95)
    if x < screen.minX + width / 2 || x > screen.maxX - width / 2 {
      x = icon.midX - sign * max(105, width * 0.95)
    }
    landing = CGPoint(x: icon.midX, y: icon.midY + icon.height * 0.23)
    if bottom {
      approach = CGPoint(x: x, y: y + 8)
      let align = CGPoint(x: home.x, y: approach.y)
      origin = abs(home.y - align.y) > 120 && abs(home.x - x) > 130 ? align : nil
    } else {
      approach = CGPoint(
        x: icon.midX + (icon.midX < screen.midX ? 1 : -1) * width,
        y: max(home.y - 100, min(home.y + 100, icon.midY)))
      origin = nil
    }
  }
}
