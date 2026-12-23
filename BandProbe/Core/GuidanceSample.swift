import TurnBitMotoBand

struct GuidanceSample: Identifiable {
    // Raw values match GMSNavigationManeuver / NavigationFrame.googleManeuver.
    private enum Maneuver: UInt8 {
        case unknown = 0, destination = 2, straight = 5, left = 6, right = 7
        case slightLeft = 10, slightRight = 11, uTurnClockwise = 14
        case mergeUnspecified = 16, roundaboutClockwise = 43, roundaboutStraightClockwise = 45
    }

    let id: String
    let title: String
    let guidance: BandGuidance

    private init(_ id: String, _ title: String, _ maneuver: Maneuver, _ distance: UInt32 = 0,
                 road: String = "", state: BandGuidance.State = .guiding,
                 remainingTime: UInt32 = 0, remainingDistance: UInt32 = 0,
                 next: (Maneuver, UInt32)? = nil, progress: UInt16? = nil) {
        self.id = id
        self.title = title
        guidance = BandGuidance(state: state, maneuver: maneuver.rawValue, distance: distance, road: road,
                                remainingTime: remainingTime, remainingDistance: remainingDistance,
                                nextManeuver: next?.0.rawValue, nextDistance: next?.1, progress: progress)
    }

    private static func example(_ id: String, _ title: String, _ maneuver: Maneuver, _ distance: UInt32,
                                road: String = "国道1号", remainingTime: UInt32 = 180,
                                remainingDistance: UInt32 = 2400,
                                next: (Maneuver, UInt32)? = nil, progress: UInt16 = 350) -> Self {
        Self(id, title, maneuver, distance, road: road, remainingTime: remainingTime,
             remainingDistance: remainingDistance, next: next, progress: progress)
    }

    private static let arrived = Self("arrived", "到着", .destination, state: .arrived)

    static let examples = [
        example("right", "右折 350m", .right, 350, road: "県道 中央通り",
                remainingTime: 38 * 60, remainingDistance: 19000,
                next: (.roundaboutClockwise, 1200), progress: 400),
        example("left", "左折 50m", .left, 50, road: "国道1号 名古屋方面 栄・名古屋駅",
                remainingTime: 39 * 60, remainingDistance: 20000, next: (.right, 500)),
        example("straight", "直進 1.2km", .straight, 1200,
                remainingTime: 95 * 60, remainingDistance: 82000, progress: 100),
        example("slight-right", "ゆるく右 150m", .slightRight, 150),
        example("slight-left", "ゆるく左 150m", .slightLeft, 150),
        example("u-turn", "U ターン 100m", .uTurnClockwise, 100),
        example("roundabout-exit-2", "環状交差点（出口2）250m", .roundaboutStraightClockwise, 250),
        example("merge", "合流 200m", .mergeUnspecified, 200),
        Self("near-destination", "到着の手前 0m", .destination, road: "県道"),
        example("long-road", "長い道の名前", .straight, 500,
                road: "市道中央公園東口広場文化会館前通り駅前商店街南口連絡道路みどりの並木通り"),
        example("no-road", "道の名前なし", .straight, 500, road: ""),
        Self("rerouting", "再検索中", .unknown, state: .rerouting, remainingTime: 90, remainingDistance: 800),
        arrived,
        Self("idle", "案内なし", .unknown, state: .idle)
    ]

    static let drive: [Self] = {
        // One entry per second. Cut most of the opening straight to fit the demonstration.
        let arrivalSecond = 71
        let initialRemaining: UInt32 = 2050
        func progress(_ remaining: UInt32) -> UInt16 {
            UInt16((initialRemaining - remaining) * 1000 / initialRemaining)
        }
        func leg(_ seconds: ClosedRange<Int>, _ id: String, _ title: String, _ maneuver: Maneuver,
                 road: String, from start: Int, to end: Int, remainingAfter: UInt32,
                 next: (maneuver: Maneuver, afterTurn: UInt32)? = nil) -> [Self] {
            seconds.map { second in
                let duration = seconds.upperBound - seconds.lowerBound
                let distance = UInt32(end + (start - end) * (seconds.upperBound - second) / duration)
                let remaining = distance + remainingAfter
                return Self(id, title, maneuver, distance, road: road,
                            remainingTime: UInt32(arrivalSecond - second),
                            remainingDistance: remaining,
                            next: next.map { ($0.maneuver, distance + $0.afterTurn) },
                            progress: progress(remaining))
            }
        }

        var frames = leg(0...2, "drive-straight", "直進", .straight, road: "国道1号",
                         from: 1200, to: 1172, remainingAfter: 850, next: (.right, 350))
        frames += leg(3...28, "drive-right", "右折", .right, road: "国道1号",
                      from: 350, to: 0, remainingAfter: 500, next: (.left, 200))
        frames += leg(29...43, "drive-left", "左折", .left, road: "県道",
                      from: 200, to: 0, remainingAfter: 300)
        frames += (44...48).map { second in
            Self("drive-rerouting", "再検索中", .unknown, state: .rerouting,
                 remainingTime: UInt32(arrivalSecond - second), remainingDistance: 300, progress: progress(300))
        }
        frames += leg(49...70, "drive-final-straight", "直進", .straight, road: "県道",
                      from: 300, to: 0, remainingAfter: 0)
        frames.append(Self("drive-arrived", arrived.title, .destination, state: .arrived, progress: 1000))
        return frames
    }()
}
