import XCTest

@testable import SAND

final class MotionTests: XCTestCase {
  func testPositions() {
    XCTAssertEqual(
      Motion.macPoint(CGPoint(x: -120, y: -200), height: 900), CGPoint(x: -120, y: 1100))
    XCTAssertEqual(Motion.gaze(x: 1, y: 0), 4)
    XCTAssertEqual(Motion.gaze(x: -0.001, y: 1), 0)
    XCTAssertEqual(Motion.gaze(x: -1, y: 0), 12)
    XCTAssertEqual(Motion.gaze(x: 0, y: -1), 8)
  }
  func testFrames() {
    XCTAssertEqual(Pose.allCases.map { $0.times.count }, [6, 8, 8, 4, 5, 8, 6, 6, 6, 16])
    XCTAssertEqual(Pose.jump.frame(at: 0.559), 3)
    XCTAssertEqual(Pose.jump.frame(at: 0.560), 4)
    for pose in Pose.allCases {
      for tick in 0...3000 {
        XCTAssertTrue(pose.times.indices.contains(pose.frame(at: Double(tick) / 100)))
      }
    }
  }
}
