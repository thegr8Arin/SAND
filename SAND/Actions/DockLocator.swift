import AppKit

/// The Dock can expose its application as an NSURL, a URL string, or just a
/// named application tile. Never use coordinates from a preference file.
struct DockIdentity {
  let url: URL
  let identifier: String
  let names: Set<String>
  init?(_ app: URL) {
    guard let bundle = Bundle(url: app), let id = bundle.bundleIdentifier else { return nil }
    url = app.resolvingSymlinksInPath().standardizedFileURL
    identifier = id
    names = Set(
      [
        app.deletingPathExtension().lastPathComponent,
        bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
        bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
      ].compactMap { $0?.lowercased() })
  }

  enum Evidence: Int {
    case title = 1
    case bundle, file
  }
  func match(_ raw: Any?, title: String?, subrole: String?) -> Evidence? {
    if let raw {
      let target: URL?
      if let path = raw as? String {
        target = path.hasPrefix("/") ? URL(fileURLWithPath: path) : URL(string: path)
      } else {
        target = raw as? URL
      }
      guard let target, target.isFileURL, target.pathExtension.lowercased() == "app" else {
        return nil
      }
      let resolved = target.resolvingSymlinksInPath().standardizedFileURL
      if url.path == resolved.path { return .file }
      if target.lastPathComponent == url.lastPathComponent,
        Bundle(url: target)?.bundleIdentifier == identifier
      {
        return .bundle
      }
      return nil
    }
    guard subrole == "AXApplicationDockItem", let title, names.contains(title.lowercased()) else {
      return nil
    }
    return .title
  }
  static func unique(_ candidates: [Evidence]) -> Int? {
    guard let best = candidates.map(\.rawValue).max() else { return nil }
    let indices = candidates.indices.filter { candidates[$0].rawValue == best }
    return indices.count == 1 ? indices[0] : nil
  }
}
struct DockTarget: @unchecked Sendable {
  let element: AXUIElement
  let box: CGRect
  let evidence: DockIdentity.Evidence
  func reached(from previous: Self, feet: CGPoint, landing: CGPoint) -> Bool {
    // The Dock can recreate a tile while SAND is moving. Both scans must
    // independently identify the same requested app, in the same place.
    (CFEqual(element, previous.element) || (evidence == .file && previous.evidence == .file))
      && box.contains(CGPoint(x: previous.box.midX, y: previous.box.midY))
      && hypot(box.midX - previous.box.midX, box.midY - previous.box.midY) < 7
      && abs(box.width - previous.box.width) < 8 && abs(box.height - previous.box.height) < 8
      && hypot(feet.x - landing.x, feet.y - landing.y) < 3
  }
}
struct DockScan: Sendable {
  var target: DockTarget?
  var note: String
  init(_ note: String) { self.note = note }
  init(_ target: DockTarget) {
    self.target = target
    note = "Confirmed Dock tile by \(target.evidence)"
  }
}

extension TargetLocator {
  static func dockItem(for app: URL) -> DockScan {
    guard AXIsProcessTrusted(), let identity = DockIdentity(app) else {
      return DockScan("Dock access unavailable")
    }
    let docks = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
    var possible = [DockTarget]()
    var count = 0
    var matched = false
    for dock in docks {
      let root = AXUIElementCreateApplication(dock.processIdentifier)
      AXUIElementSetMessagingTimeout(root, 0.22)
      var queue = [(root, 0)]
      var offset = 0
      let deadline = CACurrentMediaTime() + 1.1
      while offset < queue.count && offset < 260 && CACurrentMediaTime() < deadline {
        let (node, depth) = queue[offset]
        offset += 1
        guard !Task.isCancelled else { return DockScan("Stopped") }
        let role = get(node, kAXRoleAttribute) as? String
        let sub = get(node, kAXSubroleAttribute) as? String
        if role == "AXDockItem" || sub == "AXApplicationDockItem" || depth >= 2 {
          let raw = get(node, kAXURLAttribute)
          if role == "AXDockItem" || sub == "AXApplicationDockItem" { count += 1 }
          if let reason = identity.match(
            raw, title: raw == nil ? get(node, kAXTitleAttribute) as? String : nil, subrole: sub)
          {
            matched = true
            if let box = rect(node), !possible.contains(where: { CFEqual($0.element, node) }) {
              possible.append(DockTarget(element: node, box: box, evidence: reason))
            }
          }
          if role == "AXDockItem" || sub == "AXApplicationDockItem" { continue }
        }
        if depth < 5 {
          let children = (get(node, kAXChildrenAttribute) as? [AXUIElement]) ?? []
          let next =
            children.isEmpty
            ? (get(node, kAXVisibleChildrenAttribute) as? [AXUIElement] ?? []) : children
          queue.append(contentsOf: next.prefix(160).map { ($0, depth + 1) })
        }
      }
    }
    if let index = DockIdentity.unique(possible.map(\.evidence)) {
      return DockScan(possible[index])
    }
    if !possible.isEmpty { return DockScan("Multiple matching Dock icons") }
    return DockScan(
      matched ? "Dock tile lacks visible bounds" : "No match among \(count) Dock items")
  }
}
