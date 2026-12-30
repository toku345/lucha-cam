import XCTest

final class HeadPoseAssessmentTests: XCTestCase {
    func testEachMissingAxisAndCombinedProblemsAreReported() {
        for axis in 0..<3 {
            var values: [Double?] = [0, 0, 0]
            values[axis] = nil
            let pose = HeadPoseAssessment(roll: values[0], yaw: values[1], pitch: values[2])
            guard case .unavailable(let issues) = pose else { return XCTFail("Expected missing axis") }
            XCTAssertEqual(issues, [.init(axis: ["roll", "yaw", "pitch"][axis], kind: .missing)])
            XCTAssertNil(pose.angles)
        }
        let mixed = HeadPoseAssessment(roll: nil, yaw: .nan, pitch: .pi)
        guard case .unavailable(let issues) = mixed else { return XCTFail("Expected mixed issues") }
        XCTAssertEqual(issues, [
            .init(axis: "roll", kind: .missing),
            .init(axis: "yaw", kind: .nonFinite),
            .init(axis: "pitch", kind: .outOfRange)
        ])
        XCTAssertTrue(mixed.message?.contains("不足: roll") == true)
        XCTAssertTrue(mixed.message?.contains("不正値: yaw") == true)
        XCTAssertTrue(mixed.message?.contains("表示対象範囲外: pitch") == true)
    }

    func testAllMissingAndNonFiniteValues() {
        for pose in [
            HeadPoseAssessment(roll: nil, yaw: nil, pitch: nil),
            HeadPoseAssessment(roll: .infinity, yaw: -.infinity, pitch: .nan)
        ] {
            guard case .unavailable(let issues) = pose else { return XCTFail("Expected three issues") }
            XCTAssertEqual(issues.count, 3)
            XCTAssertNil(pose.angles)
        }
    }

    func testBoundariesAndRecoveryHaveConsistentAnglesAndMessage() {
        for sign in [-1.0, 1.0] {
            let allowed = HeadPoseAssessment(roll: sign * .pi, yaw: 0, pitch: sign * .pi / 2)
            XCTAssertNotNil(allowed.angles)
            XCTAssertNil(allowed.message)
            let profile = HeadPoseAssessment(roll: 0, yaw: sign * .pi / 2, pitch: 0)
            XCTAssertNil(profile.angles)
            XCTAssertNotNil(profile.message)
            let inside = HeadPoseAssessment(roll: 0, yaw: sign * (.pi / 2 - 0.001), pitch: 0)
            XCTAssertNotNil(inside.angles)
            XCTAssertNil(inside.message)
        }
        var pose = HeadPoseAssessment(roll: 0, yaw: 0, pitch: nil)
        XCTAssertNotNil(pose.message)
        pose = HeadPoseAssessment(roll: 0, yaw: 0, pitch: 0)
        XCTAssertNotNil(pose.angles)
        XCTAssertNil(pose.message)
    }
}
