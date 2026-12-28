import AppKit

final class PetSurface: NSView {
  var reaction: Reaction?
  var face = 4
  var elapsed = 0.0
  var impactTime = 0.8
  var sprite: CGImage? { didSet { needsDisplay = true } }
  override func draw(_ dirtyRect: NSRect) {
    guard let ctx = NSGraphicsContext.current?.cgContext, let sprite else { return }
    ctx.clear(bounds)
    ctx.interpolationQuality = .high
    if let reaction {
      reaction.paint(in: ctx, bounds: bounds, time: elapsed, face: face, impact: impactTime)
    } else {
      ctx.draw(sprite, in: bounds)
    }
  }
  var click: () -> Void = {}
  var dragEnded: () -> Void = {}
  var menuBuilder: () -> NSMenu = { NSMenu() }
  var dragging = false
  private var down = CGPoint.zero
  private var origin = CGPoint.zero
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) {
    down = NSEvent.mouseLocation
    origin = window?.frame.origin ?? .zero
    dragging = true
  }
  override func mouseDragged(with event: NSEvent) {
    let p = NSEvent.mouseLocation
    window?.setFrameOrigin(CGPoint(x: origin.x + p.x - down.x, y: origin.y + p.y - down.y))
  }
  override func mouseUp(with event: NSEvent) {
    dragging = false
    let p = NSEvent.mouseLocation
    dragEnded()
    if hypot(p.x - down.x, p.y - down.y) < 4 { click() }
  }
  override func rightMouseDown(with event: NSEvent) {
    NSMenu.popUpContextMenu(menuBuilder(), with: event, for: self)
  }
}

@MainActor final class PetPanel: NSPanel {
  let trace = ActionTrace()
  let surface = PetSurface()
  let controls = PetControls()
  var relocated: () -> Void = {}
  var observed: Set<Int>?
  private var clock: CADisplayLink?
  private var pose: Pose = .idle
  private var since = 0.0
  private var expires = 0.0
  private var lastCell = -1
  private var lastPointer = CGPoint.zero
  private var lookUntil = 0.0
  private var direction: Int?
  private var nextLook = 0.0
  private var roamAt = 0.0
  private var travel: (start: CGPoint, end: CGPoint, seconds: Double, lift: CGFloat)?
  private let environment = Environment()
  private var scene: Surroundings?
  private var sampling = false
  private var lastCheck = 0.0
  private var lastTouch = CACurrentMediaTime()
  private var cooldown = 0.0
  private var previewUntil = 0.0
  private var support: Surroundings?
  private var fall: Fall?
  private var previewDrop = 0.0
  private func tumble() {
    guard !reduced, let area = screen?.visibleFrame else {
      react(.idle)
      return
    }
    let drop = Fall(
      start: feet, floor: min(feet.y, area.minY + 55), drift: feet.x > area.midX ? -23 : 23)
    react(.idle)
    fall = drop
    surface.reaction = .falling
    surface.impactTime = drop.impact
    lastTouch = since
    setRate(moving: true)
  }
  private var onArrival: Reaction?
  let badge = TaskBadge()
  var busy = false { didSet { if busy { interacted() } } }
  func interacted() {
    lastTouch = CACurrentMediaTime()
    cooldown = lastTouch + 2
    if surface.reaction != nil || travel != nil { react(.idle) }
  }
  func preview(_ pose: Reaction) {
    if !isVisible { reveal() }
    react(.idle)
    if pose == .falling, let area = screen?.visibleFrame, !reduced {
      let destination = clamp(CGPoint(x: feet.x, y: area.minY + area.height * 0.62))
      _ = beginMove(destination, jump: true)
      onArrival = .perched
      previewDrop = CACurrentMediaTime() + 1.65
      return
    }
    surface.reaction = pose
    surface.face = pose == .watching ? 14 : 6
    previewUntil = CACurrentMediaTime() + 5
  }
  private func checkEnvironment(_ now: Double) {
    guard fall == nil, previewDrop == 0, now > previewUntil, !busy, !anchored, !surface.dragging,
      travel == nil, pose == .idle
    else { return }
    if previewUntil > 0 {
      previewUntil = 0
      react(.idle)
    }
    guard !reduced else {
      if surface.reaction != nil { react(.idle) }
      return
    }
    guard !sampling, now - lastCheck > (scene?.window.isEmpty == true ? 0.6 : 0.15),
      let app = NSWorkspace.shared.frontmostApplication,
      let id = app.bundleIdentifier ?? Bundle.main.bundleIdentifier, let a = screen,
      let root = NSScreen.screens.first
    else { return }
    let pid = app.processIdentifier
    let media = prefs.bool(forKey: "reactMedia")
    let avoid = prefs.bool(forKey: "reactWindows")
    let rest = prefs.bool(forKey: "rest")
    let screenHeight = root.frame.height
    let area = a.visibleFrame
    if !(media || avoid || rest) {
      if surface.reaction != nil { react(.idle) }
      return
    }
    lastCheck = now
    sampling = true
    Task { [weak self] in
      guard let self else { return }
      defer { self.sampling = false }
      let found = await self.environment.snapshot(
        pid: pid, id: id, screenHeight: screenHeight, observeMedia: media)
      guard self.isVisible, !self.busy, !self.anchored, !self.surface.dragging, self.travel == nil,
        self.pose == .idle,
        now >= self.previewUntil, app.isActive
      else { return }
      if let support = self.support, self.surface.reaction == .perched,
        Fall.lostSupport(support, found)
      {
        self.scene = found
        self.tumble()
        return
      }
      guard let current = found, current.window.isEmpty || area.intersects(current.window) else {
        self.scene = nil
        if self.surface.reaction != nil { self.react(.idle) }
        return
      }
      let previous = self.scene
      self.scene = current
      guard now >= self.cooldown else { return }
      let idle = now - self.lastTouch
      guard
        let plan = ReactionPlan.decide(
          current, previous: previous, area: area, feet: self.feet, size: self.frame.size,
          idle: idle, avoid: avoid, media: media, rest: rest)
      else {
        if self.surface.reaction != nil
          && !(self.surface.reaction == .perched && self.support != nil && (avoid || rest))
        {
          self.react(.idle)
        }
        return
      }
      self.surface.face = current.window.midX < self.feet.x ? 14 : 2
      let distance = hypot(plan.destination.x - self.feet.x, plan.destination.y - self.feet.y)
      if distance > 10 {
        _ = self.beginMove(plan.destination, jump: plan.jump)
        self.onArrival = plan.pose
        self.cooldown = now + 1.1
      } else if self.surface.reaction != plan.pose {
        self.react(.idle)
        self.surface.reaction = plan.pose
        if plan.pose == .perched { self.support = current }
      }
    }
  }
  var anchored = false
  private let prefs = UserDefaults.standard
  var reduced: Bool {
    prefs.bool(forKey: "reduce") || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  }
  var feet: CGPoint { CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.03) }
  var speed: Double { max(0.5, prefs.double(forKey: "speed")) }
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    level = .statusBar
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    surface.wantsLayer = true
    surface.layer?.contentsGravity = .resize
    surface.layer?.minificationFilter = .trilinear
    surface.setAccessibilityLabel("Ask SAND")
    contentView = surface
    let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1024, height: 768)
    let point =
      (prefs.object(forKey: "home") as? String).map(NSPointFromString)
      ?? CGPoint(x: screen.maxX - 130, y: screen.minY + 90)
    resize(at: point)
    addChildWindow(controls, ordered: .above)
    alignControls()
    surface.dragEnded = { [weak self] in
      guard let self else { return }
      self.interacted()
      self.resize()
      self.prefs.set(NSStringFromPoint(self.feet), forKey: "home")
      self.react(.wave)
    }
    react(.wave)
  }

  func resize(at point: CGPoint? = nil) {
    let p = point ?? feet
    let w = max(56, min(192, prefs.double(forKey: "size")))
    setContentSize(NSSize(width: w, height: w * 208 / 192))
    place(clamp(p))
    alignControls()
    relocated()
  }
  func alignControls() {
    controls.setFrameOrigin(CGPoint(x: frame.midX - 61, y: frame.minY - 47))
  }
  func clamp(_ p: CGPoint) -> CGPoint {
    let area =
      (NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main)?.visibleFrame ?? frame
    return CGPoint(
      x: min(area.maxX - max(65, frame.width / 2), max(area.minX + max(65, frame.width / 2), p.x)),
      y: min(area.maxY - frame.height * 0.97, max(area.minY + 55, p.y)))
  }
  private func place(_ p: CGPoint) {
    setFrameOrigin(CGPoint(x: p.x - frame.width / 2, y: p.y - frame.height * 0.03))
  }
  func reveal() {
    orderFrontRegardless()
    alignControls()
    controls.alphaValue = 1
    controls.ignoresMouseEvents = false
    controls.orderFrontRegardless()
    if clock == nil {
      let link = surface.displayLink(target: self, selector: #selector(tick))
      link.add(to: .main, forMode: .common)
      clock = link
    }
    react(.wave)
  }
  func conceal() {
    clock?.invalidate()
    clock = nil
    controls.orderOut(nil)
    badge.orderOut(nil)
    orderOut(nil)
  }
  func react(_ next: Pose, loop: Bool = false) {
    travel = nil
    previewUntil = 0
    onArrival = nil
    fall = nil
    support = nil
    previewDrop = 0
    surface.reaction = nil
    surface.needsDisplay = true
    pose = next
    direction = nil
    since = CACurrentMediaTime()
    expires = (loop || next == .idle) ? .infinity : since + next.length
    roamAt = since + Double.random(in: 17...34)
    setRate(moving: false)
    drawCell(next, 0)
  }
  private func setRate(moving: Bool) {
    clock?.preferredFrameRateRange =
      moving
      ? CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
      : CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
  }
  func look(at p: CGPoint) {
    if pose != .look || direction == nil { react(.look, loop: true) }
    direction = Motion.gaze(x: p.x - frame.midX, y: p.y - frame.midY)
    drawCell(.look, direction!)
  }
  private func beginMove(_ end: CGPoint, jump: Bool) -> Double {
    let distance = hypot(end.x - feet.x, end.y - feet.y)
    let duration =
      jump ? max(0.56, min(1.12, distance / 870)) : max(0.40, min(3.1, distance / (390 * speed)))
    react(jump ? .jump : (end.x > feet.x ? .right : .left), loop: true)
    travel = (feet, end, duration, jump ? min(distance * 0.18, 52) : 0)
    trace.motion()
    setRate(moving: true)
    return duration
  }
  func go(_ end: CGPoint, jump: Bool) async throws {
    try Task.checkCancellation()
    if reduced {
      place(end)
      react(.idle)
      return
    }
    let duration = beginMove(end, jump: jump)
    try await Task.sleep(for: .seconds(duration))
    while travel != nil && CACurrentMediaTime() < since + duration + 0.060 {
      try await Task.sleep(for: .milliseconds(6))
    }
    try Task.checkCancellation()
    finishMove()
    if jump {
      drawCell(.jump, 4)
      try await Task.sleep(for: .milliseconds(24))
    }
  }
  private func finishMove() {
    guard let travel else { return }
    place(travel.end)
    if pose == .jump {
      drawCell(.jump, 4)
      trace.tick(CACurrentMediaTime(), frame: 4)
    }
    trace.arrived(at: feet, target: travel.end, pose: pose)
    self.travel = nil
    if let arrival = onArrival {
      let wait = previewDrop
      react(.idle)
      previewDrop = wait
      surface.reaction = arrival
      if arrival == .perched { support = scene }
      return
    }
    setRate(moving: false)
    if pose == .jump {
      since = CACurrentMediaTime() - 0.56
      expires = since + 0.84
    } else {
      react(.idle)
    }
  }
  private func drawCell(_ p: Pose, _ i: Int) {
    let index = p.rawValue * 20 + i
    guard lastCell != index else {
      observed?.insert(index)
      return
    }
    lastCell = index
    observed?.insert(index)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    surface.sprite = Atlas.shared.image(p, i)
    CATransaction.commit()
  }

  @objc private func tick(_ link: CADisplayLink) {
    let now = CACurrentMediaTime()
    let pointer = NSEvent.mouseLocation
    // Keep the title bar usable when sitting on a window. Hovering the pet
    // reveals the strip again, including the gap between the two panels.
    if badge.isVisible { badge.follow(self) }
    if !busy && controls.isVisible {
      let near = frame.union(controls.frame).insetBy(dx: -20, dy: -20).contains(pointer)
      let resting = surface.reaction != nil || travel != nil
      let hide = resting && !near && !anchored && !surface.dragging
      let goal: CGFloat = hide ? 0 : 1
      if controls.alphaValue != goal {
        let step = reduced ? 1 : min(1, CGFloat(link.duration) * 9)
        controls.alphaValue =
          hide ? max(0, controls.alphaValue - step) : min(1, controls.alphaValue + step)
      }
      controls.ignoresMouseEvents = hide
    }
    if surface.dragging {
      travel = nil
      relocated()
      return
    }
    // Keep the transparent border clear of the user's mouse.
    ignoresMouseEvents = busy || !frame.insetBy(dx: frame.width * 0.11, dy: 3).contains(pointer)
    if previewDrop > 0, now >= previewDrop { tumble() }
    if let drop = fall {
      let age = now - since
      place(drop.position(at: age))
      surface.elapsed = age
      surface.needsDisplay = true
      if age >= drop.duration {
        react(.idle)
        cooldown = now + 3.5
        lastTouch = now
        resize()
      }
      return
    }
    if let m = travel {
      let t = (now - since) / m.seconds
      if t >= 1 {
        finishMove()
      } else {
        place(Motion.travel(m.start, m.end, progress: t, lift: m.lift))
        let frame =
          pose == .jump ? min(3, Int(t * 4)) : pose.frame(at: (now - since) * speed * 1.25)
        drawCell(pose, frame)
        trace.tick(now, frame: frame)
        return
      }
    }
    if now >= expires { react(.idle) }
    checkEnvironment(now)
    if surface.reaction != nil {
      surface.elapsed = reduced ? 0 : now - since
      surface.needsDisplay = true
      return
    }
    if pose == .idle && !busy && !reduced {
      if prefs.bool(forKey: "gaze"), pointer != lastPointer {
        lastPointer = pointer
        lookUntil = now + 1.25
      }
      if now < lookUntil && prefs.bool(forKey: "gaze") {
        let dx = pointer.x - frame.midX
        let dy = pointer.y - frame.midY
        if hypot(dx, dy) < 18 {
          direction = nil
          drawCell(.idle, 6)
          return
        }
        if now >= nextLook {
          let target = Motion.gaze(x: dx, y: dy)
          let old = direction ?? target
          let delta = (target - old + 24) % 16 - 8
          direction = (old + delta.signum() + 16) % 16
          nextLook = now + 0.046
        }
        drawCell(.look, direction ?? 0)
        return
      }
      direction = nil
      if now > roamAt && !anchored && prefs.bool(forKey: "roam") {
        let target = clamp(CGPoint(x: feet.x + (Bool.random() ? 195 : -195), y: feet.y))
        if abs(target.x - feet.x) > 35 { _ = beginMove(target, jump: false) } else { react(.wave) }
      }
    }
    let rate = (pose == .left || pose == .right) && travel != nil ? speed * 1.25 : 1
    drawCell(pose, direction ?? (reduced ? 0 : pose.frame(at: (now - since) * rate)))
  }
}
