import AppKit
import ImageIO
import XCTest

@testable import SAND

/// Use the production poses on a synthetic desktop, without touching any windows or private data.
/// Set SAND_MOTION_PREVIEW to an absolute GIF path to save the complete loop.
final class MotionPreviewTests: XCTestCase {
  let bounds = CGRect(x: 0, y: 0, width: 480, height: 400)
  let pet = CGRect(x: 0, y: 0, width: 148, height: 148 * 208.0 / 192)
  let drop = Fall(start: CGPoint(x: 259, y: 222), floor: 38, drift: -23)
  let dislodged = 2.12
  let sleep = 4.02
  let wake = 7.18
  let fps = 25
  let frames = 207

  func testReactionLoop() throws {
    let path = ProcessInfo.processInfo.environment["SAND_MOTION_PREVIEW"]
    let url = path.map { URL(fileURLWithPath: $0) }
    let gif = url.flatMap {
      CGImageDestinationCreateWithURL($0 as CFURL, "com.compuserve.gif" as CFString, frames, nil)
    }
    if let gif {
      CGImageDestinationSetProperties(
        gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    }
    var sums = Set<Int>()
    for i in 0..<frames where gif != nil || i % 4 == 0 {
      try autoreleasepool {
        let cg = try XCTUnwrap(
          CGContext(
            data: nil, width: Int(bounds.width), height: Int(bounds.height), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let t = Double(i) / Double(fps)
        scene(cg, t)
        let frame = try XCTUnwrap(cg.makeImage())
        let bytes = try XCTUnwrap(frame.dataProvider?.data as Data?)
        sums.insert(bytes.hashValue)
        if let gif {
          CGImageDestinationAddImage(
            gif, frame,
            [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / Double(fps)]]
              as CFDictionary)
        }
      }
    }
    XCTAssertGreaterThan(sums.count, 40)
    if let url {
      XCTAssertTrue(CGImageDestinationFinalize(try XCTUnwrap(gif)))
      XCTAssertEqual(
        CGImageSourceGetCount(try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))), frames)
    }
  }

  private func scene(_ cg: CGContext, _ t: Double) {
    func fill(_ hex: Int) {
      cg.setFillColor(
        CGColor(
          red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
          blue: CGFloat(hex & 255) / 255, alpha: 1))
    }
    func rounded(_ rect: CGRect, _ radius: CGFloat) {
      cg.addPath(
        CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
      cg.fillPath()
    }
    func ease(_ t: Double) -> Double {
      let u = min(1, max(0, t))
      return u * u * (3 - 2 * u)
    }
    fill(0x303854)
    cg.fill(bounds)
    fill(0x242B43)
    cg.fill(CGRect(x: 0, y: 0, width: bounds.width, height: 37))
    let x = 36 - 306 * (ease((t - dislodged + 0.06) / 0.42) - ease((t - wake - 0.32) / 0.51))
    let top = drop.start.y + pet.height * 0.21
    fill(0x20263F)
    rounded(CGRect(x: x, y: 62, width: 314, height: top - 69), 15)
    fill(0xE6E7F4)
    rounded(CGRect(x: x, y: 69, width: 314, height: top - 69), 15)
    fill(0xF8F8FE)
    rounded(CGRect(x: x + 5, y: 74, width: 304, height: top - 106), 11)
    for (i, col) in [0xF97369, 0xF7BF3F, 0x49C470].enumerated() {
      fill(col)
      cg.fillEllipse(in: CGRect(x: x + 13 + Double(i) * 16, y: top - 21, width: 10, height: 10))
    }
    fill(0xD0D3E5)
    rounded(CGRect(x: x + 92, y: top - 23, width: 169, height: 15), 7)
    let age = t - dislodged
    let end = drop.position(at: drop.duration)
    let jump = (t - wake - 0.32) / 0.74
    var feet = drop.position(at: age)
    if jump > 0 { feet = Motion.travel(end, drop.start, progress: jump, lift: 42) }
    cg.interpolationQuality = .high
    cg.translateBy(x: feet.x - pet.width / 2, y: feet.y - pet.height * 0.03)
    cg.clip(to: pet)
    if age < 0 || jump >= 1 {
      Reaction.perched.paint(in: cg, bounds: pet, time: age < 0 ? t : 0, face: 6)
    } else if age < drop.duration {
      Reaction.falling.paint(in: cg, bounds: pet, time: age, face: 6, impact: drop.impact)
    } else if t < sleep {
      cg.draw(Atlas.shared.image(.idle, Pose.idle.frame(at: age - drop.duration)), in: pet)
    } else if jump <= 0 {
      Reaction.rest.paint(
        in: cg, bounds: pet,
        time: t < wake ? t - sleep : max(0, 0.85 * (1 - ease((t - wake) / 0.32))), face: 6)
    } else {
      cg.draw(Atlas.shared.image(.jump, min(4, Int(jump * 4.4))), in: pet)
    }
  }
}
