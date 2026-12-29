import Foundation

/// The time of every step of finding a shot, for the log and the goals:
/// a frame within 1 s of holding still, Ready within 3 s of picking. Pure; tested.
struct FindTimes {
    /// One try: from picking a frame to Ready (or giving up).
    struct Try {
        var number: Int
        var picked: Double
        var how: String
        var firstMove: Double?
        var zoomStart: Double?
        var zoomDone: Double?
        var ready: Double?
        var shot: Double?

        var readyAfter: Double? { ready.map { $0 - picked } }
    }

    private(set) var steadySince: Double?
    private(set) var framesShownAfter: [Double] = []
    private(set) var current: Try?
    private(set) var finished: [Try] = []
    private var count = 0

    static let frameGoal = 1.0
    static let readyGoal = 3.0

    mutating func steady(at time: Double) { if steadySince == nil { steadySince = time } }
    mutating func moving() { steadySince = nil }

    /// Frames appeared. Returns seconds since the phone became steady (nil if unknown).
    @discardableResult
    mutating func framesShown(at time: Double) -> Double? {
        guard let s = steadySince else { return nil }
        let d = time - s
        framesShownAfter.append(d)
        return d
    }

    mutating func picked(at time: Double, how: String) -> Int {
        if let c = current { finished.append(c) }
        count += 1
        current = Try(number: count, picked: time, how: how)
        return count
    }

    mutating func firstMove(at time: Double) { if current?.firstMove == nil { current?.firstMove = time } }
    mutating func zoomStarted(at time: Double) { if current?.zoomStart == nil { current?.zoomStart = time } }
    mutating func zoomDone(at time: Double) { if current?.zoomDone == nil { current?.zoomDone = time } }

    /// Returns seconds from picking to the first Ready of this try.
    @discardableResult
    mutating func ready(at time: Double) -> Double? {
        guard current != nil, current?.ready == nil else { return nil }
        current?.ready = time
        return current?.readyAfter
    }

    mutating func shot(at time: Double) { if current?.shot == nil { current?.shot = time } }

    mutating func end() {
        if let c = current { finished.append(c) }
        current = nil
    }

    var allTries: [Try] { finished + (current.map { [$0] } ?? []) }

    /// "Ready within 3 s: 7 of 9 tries · frames within 1 s: 5 of 6".
    var summary: String {
        let tries = allTries
        let fast = tries.filter { ($0.readyAfter ?? .infinity) <= Self.readyGoal }.count
        let quickFrames = framesShownAfter.filter { $0 <= Self.frameGoal }.count
        return "Ready within 3 s: \(fast) of \(tries.count) tries · frames within 1 s: \(quickFrames) of \(framesShownAfter.count)"
    }

    /// One line for a try: each step's time after picking.
    static func line(_ t: Try) -> String {
        func at(_ v: Double?) -> String { v.map { String(format: "%.1f s", $0 - t.picked) } ?? "-" }
        return "TRY #\(t.number) (\(t.how)) · first move \(at(t.firstMove)) · zoom \(at(t.zoomStart))→\(at(t.zoomDone)) · Ready \(at(t.ready)) · shot \(at(t.shot))"
    }
}
