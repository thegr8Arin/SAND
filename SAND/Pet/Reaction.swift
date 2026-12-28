import AppKit

enum Reaction: String, CaseIterable {
  case listening = "Headphones"
  case watching = "Watch video"
  case perched = "Swing feet"
  case rest = "Lie down"
  case falling = "Fall and stand up"
  var seated: Bool { self == .watching || self == .perched }

  /// Draw using the original atlas. The feet rotate separately from the two knee joints.
  func paint(in ctx: CGContext, bounds: CGRect, time: Double, face: Int, impact: Double = 0.8) {
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.scaleBy(x: bounds.width / 192, y: bounds.height / 208)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let white = CGColor(gray: 1, alpha: 1)
    let black = CGColor(gray: 0.035, alpha: 1)
    let image = Atlas.shared.image(.look, face)
    let frame = CGRect(x: 0, y: 0, width: 192, height: 208)
    func disk(_ rectangle: CGRect, fill: CGColor, line: CGFloat = 4) {
      ctx.setFillColor(fill)
      ctx.setStrokeColor(black)
      ctx.setLineWidth(line)
      ctx.addEllipse(in: rectangle)
      ctx.drawPath(using: .fillStroke)
    }
    switch self {
    case .perched, .watching:
      let swing = sin(time * 3.35)
      for n in [-1.0, 1.0] {
        let x = 94 + n * 22
        let movement = n * swing * (self == .perched ? 14 : 4)
        let foot = CGPoint(x: x + n * 7 + movement, y: 20 + abs(movement) * 0.54)
        for line in [19.0, 11.0] {
          ctx.setStrokeColor(line == 19 ? black : white)
          ctx.setLineWidth(line)
          ctx.move(to: CGPoint(x: x, y: 51))
          ctx.addQuadCurve(to: foot, control: CGPoint(x: x + n * 2, y: 37))
          ctx.strokePath()
        }
        ctx.saveGState()
        ctx.translateBy(x: foot.x, y: foot.y)
        ctx.rotate(by: (movement / 55 + n * 0.12))
        disk(CGRect(x: -17 + n * 3, y: -12, width: 35, height: 21), fill: white)
        ctx.restoreGState()
      }
      ctx.saveGState()
      ctx.clip(to: CGRect(x: 0, y: 39, width: 192, height: 169))
      ctx.draw(image, in: frame.offsetBy(dx: 0, dy: 1.1 * sin(time * 2.1)))
      ctx.restoreGState()
    case .rest: SleepingPose.draw(ctx, time: time)
    case .falling: Fall.paint(ctx, time: time, impact: impact)
    case .listening:
      let beat = sin(time * 4.6)
      ctx.translateBy(x: 96, y: 8)
      ctx.rotate(by: beat * 0.048)
      ctx.translateBy(x: -96, y: -8 + abs(beat) * 2)
      ctx.draw(Atlas.shared.image(.idle, 6), in: frame)
      for line in [14.0, 6.0] {
        ctx.setStrokeColor(line == 14 ? black : CGColor(gray: 0.33, alpha: 1))
        ctx.setLineWidth(line)
        ctx.move(to: CGPoint(x: 31, y: 108))
        ctx.addCurve(
          to: CGPoint(x: 161, y: 108), control1: CGPoint(x: 20, y: 220),
          control2: CGPoint(x: 172, y: 220))
        ctx.strokePath()
      }
      for n in [-1.0, 1.0] {
        ctx.saveGState()
        ctx.translateBy(x: 96 + 65 * n, y: 104)
        ctx.rotate(by: -0.12 * n)
        disk(CGRect(x: -16, y: -24, width: 32, height: 48), fill: CGColor(gray: 0.17, alpha: 1))
        disk(
          CGRect(x: -11 + n * 6, y: -19, width: 22, height: 38),
          fill: CGColor(red: 1, green: 0.87, blue: 0.31, alpha: 1))
        ctx.setFillColor(black)
        for j in -1...1 {
          let h = CGFloat(4 + abs(sin(time * 5 + Double(j))) * 9)
          ctx.fill(CGRect(x: n * 6 + CGFloat(j) * 4 - 1.1, y: -h / 2, width: 2.2, height: h))
        }
        ctx.restoreGState()
      }
    }
  }
}

struct Surroundings: Equatable, Sendable {
  var window: CGRect
  var fullScreen: Bool
  var media: Reaction?
  var pid: pid_t
}

struct ReactionPlan: Equatable {
  let destination: CGPoint
  let pose: Reaction?
  let jump: Bool
  static func decide(
    _ scene: Surroundings, previous: Surroundings?, area: CGRect, feet: CGPoint, size: CGSize,
    idle: Double, avoid: Bool, media: Bool, rest: Bool
  ) -> ReactionPlan? {
    let w = scene.window
    let half = size.width / 2
    let safeX = { (x: CGFloat) in min(area.maxX - half - 6, max(area.minX + half + 6, x)) }
    let headroom = area.maxY - w.maxY
    let top = CGPoint(
      x: safeX(min(w.maxX - half - 16, max(w.minX + half + 16, feet.x))),
      y: w.maxY - size.height * 0.21)
    let canSit = !scene.fullScreen && headroom > size.height * 0.77 && w.width > size.width
    let low = CGPoint(
      x: safeX(feet.x < area.midX ? area.minX + half + 18 : area.maxX - half - 18),
      y: area.minY + 56)
    let body = CGRect(
      x: feet.x - half * 0.72, y: feet.y + 6, width: half * 1.44, height: size.height * 0.78)
    let moved = !w.isEmpty && (previous.map { $0.window != w || $0.pid != scene.pid } ?? false)
    if avoid && moved && w.intersects(body) && !scene.fullScreen {
      let swept = previous.map { $0.pid == scene.pid && !$0.window.intersects(body) } ?? false
      if canSit && !swept { return .init(destination: top, pose: .perched, jump: true) }
      let spots = [
        CGPoint(x: w.minX - half - 12, y: feet.y), CGPoint(x: w.maxX + half + 12, y: feet.y),
        CGPoint(x: feet.x, y: w.minY - size.height - 12), CGPoint(x: top.x, y: w.maxY + 4),
      ]
      if let spot = spots.filter({
        area.insetBy(dx: half, dy: 0).contains($0) && $0.y >= area.minY + 54
          && $0.y + size.height <= area.maxY
      })
      .min(by: { hypot(feet.x - $0.x, feet.y - $0.y) < hypot(feet.x - $1.x, feet.y - $1.y) }) {
        return .init(destination: spot, pose: nil, jump: true)
      }
      if canSit { return .init(destination: top, pose: .perched, jump: true) }
    }
    if media, let mood = scene.media {
      return .init(destination: mood == .watching ? low : feet, pose: mood, jump: false)
    }
    if rest && idle >= 60 {
      return .init(destination: canSit ? top : low, pose: canSit ? .perched : .rest, jump: canSit)
    }
    return nil
  }
}
