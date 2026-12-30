import Foundation

enum HeadPoseAssessment: Sendable {
    case available(HeadPoseAngles)
    case unavailable([AxisIssue])

    enum IssueKind: String, Sendable {
        case missing = "不足"
        case nonFinite = "不正値"
        case outOfRange = "表示対象範囲外"
    }

    struct AxisIssue: Equatable, Sendable {
        let axis: String
        let kind: IssueKind
    }

    init(roll: Double?, yaw: Double?, pitch: Double?) {
        var issues: [AxisIssue] = []
        for (axis, value) in [("roll", roll), ("yaw", yaw), ("pitch", pitch)] {
            guard let value else {
                issues.append(AxisIssue(axis: axis, kind: .missing))
                continue
            }
            guard value.isFinite else {
                issues.append(AxisIssue(axis: axis, kind: .nonFinite))
                continue
            }
            let limit = axis == "roll" ? Double.pi : Double.pi / 2
            if abs(value) > limit || (axis == "yaw" && abs(value) == limit) {
                issues.append(AxisIssue(axis: axis, kind: .outOfRange))
            }
        }
        if let angles = HeadPoseAngles(roll: roll, yaw: yaw, pitch: pitch) {
            self = .available(angles)
        } else {
            self = .unavailable(issues)
        }
    }

    var angles: HeadPoseAngles? {
        guard case .available(let angles) = self else { return nil }
        return angles
    }

    var message: String? {
        guard case .unavailable(let issues) = self else { return nil }
        let details = issues.map { "\($0.kind.rawValue): \($0.axis)" }.joined(separator: " / ")
        return "頭の向きを表示できません（\(details)）。3D表示を隠しています。"
    }
}
