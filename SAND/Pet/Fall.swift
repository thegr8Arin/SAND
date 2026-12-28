import AppKit

struct Fall {
  let start: CGPoint
  let floor: CGFloat
  let drift: CGFloat
  static let wobble = 0.21
  static let recovery = 0.68
  var flight: Double { max(0.24, sqrt(2 * max(start.y - floor, 0) / 2400)) }
  var impact: Double { Self.wobble + flight }
  var duration: Double { impact + Self.recovery }

  static func lostSupport(_ support: Surroundings, _ now: Surroundings?) -> Bool {
    guard let now else { return true }
    if now.window.isEmpty { return true }
    let a = support.window
    let b = now.window
    return support.pid != now.pid || abs(a.minX - b.minX) > 4 || abs(a.maxY - b.maxY) > 4
      || abs(a.maxX - b.maxX) > 4
  }
  func position(at elapsed: Double) -> CGPoint {
    let t = max(0, min(1, (elapsed - Self.wobble) / flight))
    let after = elapsed - impact
    let hop = after > 0.075 && after < 0.305 ? 12 * sin(.pi * (after - 0.075) / 0.23) : 0
    return CGPoint(x: start.x + drift * t, y: start.y + (floor - start.y) * t * t + hop)
  }

  static func paint(_ ctx: CGContext, time: Double, impact: Double) {
    let after = time - impact
    let rect = CGRect(x: 0, y: 0, width: 192, height: 208)
    let art = Atlas.shared
    if time < wobble {
      let p = time / wobble
      ctx.translateBy(x: 96, y: 42)
      ctx.rotate(by: 0.18 * sin(p * .pi * 1.5))
      ctx.translateBy(x: -96, y: -42)
      ctx.draw(art.image(.waiting, 0), in: rect)
    } else if after < 0 {
      let p = min(1, (time - wobble) / (impact - wobble))
      ctx.translateBy(x: 96, y: 106)
      ctx.rotate(by: 0.12 * sin(p * .pi * 2.3))
      ctx.translateBy(x: -96, y: -106)
      let frame = p < 0.17 ? 1 : p < 0.75 ? 2 : 3
      ctx.draw(art.image(.jump, frame), in: rect)
    } else {
      let t = min(1, after / recovery)
      let squash = 0.27 * exp(-5.8 * t) * cos(15 * t)
      ctx.translateBy(x: 96, y: 5)
      ctx.scaleBy(x: 1 + squash * 0.48, y: 1 - squash)
      ctx.translateBy(x: -96, y: -5)
      if t < 0.26 {
        ctx.draw(art.image(.jump, 4), in: rect)
      } else {
        ctx.draw(art.image(.idle, t < 0.57 ? 2 : 6), in: rect)
      }
    }
  }
}

enum SleepingPose {
  static func draw(_ ctx: CGContext, time: Double) {
    let settle = min(1, max(0, time / 0.85))
    let u = settle * settle * (3 - 2 * settle)
    let breath = sin((time - 0.85) * 1.65)
    let sink = 3.5 * exp(-6 * max(0, time - 0.75)) * sin(max(0, time - 0.75) * 16)
    let ink = CGColor(gray: 0.04, alpha: 1)
    let frame = CGRect(x: 0, y: 0, width: 192, height: 208)
    ctx.setFillColor(CGColor(gray: 0, alpha: 0.19 * u))
    ctx.fillEllipse(in: CGRect(x: 10, y: 2, width: 170, height: 10))
    ctx.saveGState()
    ctx.translateBy(x: 127, y: 8)
    ctx.scaleBy(x: max(0.001, u), y: max(0.001, u) * (1 - 0.05 * breath))
    ctx.setFillColor(CGColor(red: 1, green: 0.9, blue: 0.43, alpha: 1))
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(4)
    ctx.move(to: CGPoint(x: -55, y: 0))
    ctx.addQuadCurve(to: CGPoint(x: -45, y: 20), control: CGPoint(x: -61, y: 18))
    ctx.addCurve(
      to: CGPoint(x: 48, y: 24), control1: CGPoint(x: -28, y: 37), control2: CGPoint(x: 22, y: 16))
    ctx.addQuadCurve(to: CGPoint(x: 52, y: 0), control: CGPoint(x: 66, y: 30))
    ctx.addQuadCurve(to: CGPoint(x: -55, y: 0), control: CGPoint(x: -3, y: -7))
    ctx.closePath()
    ctx.drawPath(using: .fillStroke)
    ctx.setLineWidth(2.4)
    ctx.move(to: CGPoint(x: 40, y: 8))
    ctx.addLine(to: CGPoint(x: 51, y: 14))
    ctx.strokePath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.translateBy(x: 96 + 3 * u, y: 104 - 29 * u + breath * 1.7 * u - sink)
    ctx.rotate(by: -1.29 * u)
    ctx.scaleBy(x: 1 - 0.17 * u + 0.018 * breath * u, y: 1 - 0.11 * u)
    ctx.translateBy(x: -96, y: -104)
    if u < 0.65 {
      ctx.draw(Atlas.shared.image(.idle, 6), in: frame)
    } else {
      // Tuck the shoes up at the knees while the upper body relaxes.
      let amount = (u - 0.65) / 0.35
      for sign in [-1.0, 1.0] {
        let pivot = CGPoint(x: 94 + sign * 22, y: 49)
        ctx.saveGState()
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: (0.24 + sign * 0.17 + 0.035 * breath) * amount)
        ctx.translateBy(x: -pivot.x, y: -pivot.y)
        ctx.clip(to: CGRect(x: sign < 0 ? 0 : 95, y: 0, width: 95, height: 46))
        ctx.draw(Atlas.shared.image(.idle, 2), in: frame)
        ctx.restoreGState()
      }
      ctx.clip(to: CGRect(x: 0, y: 41, width: 192, height: 167))
      ctx.draw(Atlas.shared.image(.idle, 2), in: frame)
    }
    ctx.restoreGState()
    guard time > 1 else { return }
    for offset in [0.0, 0.5] {
      let phase = ((time - 1) * 0.39 + offset).truncatingRemainder(dividingBy: 1)
      let a = sin(phase * .pi) * min(1, (time - 1) * 2)
      let size = 10 + 7 * phase
      ctx.saveGState()
      ctx.translateBy(x: 139 + 17 * phase + 3 * sin(phase * 7), y: 132 + 46 * phase)
      ctx.rotate(by: -0.12 + 0.28 * phase)
      for width in [6.0, 2.6] {
        ctx.setLineWidth(width)
        ctx.setStrokeColor(CGColor(gray: width == 6 ? 0 : 1, alpha: a))
        ctx.move(to: CGPoint(x: 0, y: size))
        ctx.addLine(to: CGPoint(x: size, y: size))
        ctx.addLine(to: .zero)
        ctx.addLine(to: CGPoint(x: size, y: 0))
        ctx.strokePath()
      }
      ctx.restoreGState()
    }
  }
}
