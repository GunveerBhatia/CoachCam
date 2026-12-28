import CoreGraphics

/// Turns jumpy per-frame detections into steady subjects.
///
/// - A detection is matched to an existing track by overlap (same kind only).
/// - A track only becomes a subject after it has been seen in `minHits` of the last
///   `window` frames, so one-frame flukes never show up. It then stays a subject until it
///   drops below `keepHits`, so a detector that misses some frames doesn't make it flicker.
/// - Boxes and confidence are smoothed, so the frame on screen glides instead of jittering.
/// - A track that isn't seen for `dropAfter` seconds is forgotten.
/// - "Whole scene" (landscape) uses hysteresis: it turns on above `landscapeOn` and only
///   turns off again below `landscapeOff`, so it doesn't flicker at the threshold.
///
/// Pure logic (no camera, no Vision), covered by unit tests.
struct SubjectStabilizer {
    struct Config {
        var matchIoU: CGFloat = 0.3
        var matchCenterDistance: CGFloat = 0.08   // Also match small boxes whose centres are this close.
        var boxSmoothing: CGFloat = 0.35          // Weight of the newest box.
        var confidenceSmoothing = 0.3
        var speedSmoothing = 0.5
        /// Speed is measured over this much time, so per-frame detector jitter averages out
        /// while real movement shows up at once (no smoothing lag).
        var speedWindow = 0.5
        var window = 8
        var minHits = 3                           // Hits (of `window`) to become a subject…
        var keepHits = 2                          // …and to stay one (hysteresis).
        var dropAfter = 0.8                       // Seconds unseen before a track is forgotten.
        var landscapeSmoothing = 0.3
        var landscapeOn = 0.35
        var landscapeOff = 0.2
    }

    private struct Track {
        let id: Int
        let kind: SubjectKind
        var box: CGRect
        var confidence: Double
        var eyesOpen: Bool?
        var contrast: Double?
        var luma: Double?
        var history: [Bool]
        var lastSeen: Double
        var speed: Double
        /// Recent raw centres, for the speed.
        var centers: [(time: Double, point: CGPoint)] = []
        var isStable = false
        var hits: Int { history.filter { $0 }.count }
    }

    var config = Config()
    private var tracks: [Track] = []
    private var nextID = 1
    private var landscape = 0.0
    private(set) var landscapeIsOn = false

    init(config: Config = Config()) {
        self.config = config
    }

    mutating func reset() {
        tracks.removeAll()
        landscape = 0
        landscapeIsOn = false
    }

    /// Feeds one analysed frame; returns the subjects that are currently stable.
    mutating func update(_ observation: FrameObservation) -> [StableSubject] {
        let now = observation.time
        var matched = Set<Int>()   // Track indexes already used this frame.

        for candidate in observation.candidates.sorted(by: { $0.confidence > $1.confidence }) {
            if let index = bestTrack(for: candidate, excluding: matched) {
                matched.insert(index)
                updateTrack(at: index, with: candidate, time: now)
            } else {
                tracks.append(Track(id: nextID, kind: candidate.kind, box: candidate.box,
                                    confidence: candidate.confidence, eyesOpen: candidate.eyesOpen,
                                    contrast: candidate.contrast, luma: candidate.luma,
                                    history: [true], lastSeen: now, speed: 0,
                                    centers: [(now, candidate.box.center)]))
                matched.insert(tracks.count - 1)
                nextID += 1
            }
        }
        for index in tracks.indices where !matched.contains(index) {
            tracks[index].history.append(false)
            trimHistory(at: index)
        }
        tracks.removeAll { now - $0.lastSeen > config.dropAfter }

        // Landscape with hysteresis.
        landscape += (observation.landscapeScore - landscape) * config.landscapeSmoothing
        if landscapeIsOn {
            if landscape < config.landscapeOff { landscapeIsOn = false }
        } else if landscape > config.landscapeOn {
            landscapeIsOn = true
        }

        for index in tracks.indices {
            let hits = tracks[index].hits
            if tracks[index].isStable {
                if hits < config.keepHits { tracks[index].isStable = false }
            } else if hits >= config.minHits {
                tracks[index].isStable = true
            }
        }
        var stable = tracks
            .filter(\.isStable)
            .map { StableSubject(id: $0.id, kind: $0.kind, box: $0.box, confidence: $0.confidence,
                                 eyesOpen: $0.eyesOpen, speed: $0.speed, contrast: $0.contrast, luma: $0.luma) }
        if landscapeIsOn {
            stable.append(.scene(confidence: landscape))
        }
        return stable
    }

    private func bestTrack(for candidate: Candidate, excluding used: Set<Int>) -> Int? {
        var best: (index: Int, score: CGFloat)?
        for (index, track) in tracks.enumerated() where !used.contains(index) && track.kind == candidate.kind {
            let overlap = track.box.iou(candidate.box)
            let close = track.box.center.distance(to: candidate.box.center) < config.matchCenterDistance
            guard overlap >= config.matchIoU || close else { continue }
            let score = overlap + (close ? 0.01 : 0)
            if best == nil || score > best!.score { best = (index, score) }
        }
        return best?.index
    }

    private mutating func updateTrack(at index: Int, with candidate: Candidate, time: Double) {
        var track = tracks[index]
        let a = config.boxSmoothing
        track.box = CGRect(x: track.box.minX + (candidate.box.minX - track.box.minX) * a,
                           y: track.box.minY + (candidate.box.minY - track.box.minY) * a,
                           width: track.box.width + (candidate.box.width - track.box.width) * a,
                           height: track.box.height + (candidate.box.height - track.box.height) * a)
        track.confidence += (candidate.confidence - track.confidence) * config.confidenceSmoothing
        if let eyes = candidate.eyesOpen { track.eyesOpen = eyes }
        if let c = candidate.contrast { track.contrast = track.contrast.map { $0 + (c - $0) * 0.3 } ?? c }
        if let l = candidate.luma { track.luma = track.luma.map { $0 + (l - $0) * 0.3 } ?? l }
        // Speed: how far the RAW centre moved over the last `speedWindow` seconds, in subject
        // heights per second. Frame-to-frame raw jitter made a still person read as moving
        // (build 25 diagnosis, cause 6); the smoothed box lagged so much that a walking person
        // read as still. Measuring over half a second gets both right.
        track.centers.append((time, candidate.box.center))
        track.centers.removeAll { time - $0.time > config.speedWindow + 1e-6 }
        if let first = track.centers.first, time - first.time > 0.001 {
            let size = max(Double(track.box.height), 0.2)
            let instant = Double(candidate.box.center.distance(to: first.point)) / (time - first.time) / size
            track.speed = track.centers.count == 2 ? instant : track.speed + (instant - track.speed) * config.speedSmoothing
        }
        track.lastSeen = time
        track.history.append(true)
        tracks[index] = track
        trimHistory(at: index)
    }

    private mutating func trimHistory(at index: Int) {
        let extra = tracks[index].history.count - config.window
        if extra > 0 { tracks[index].history.removeFirst(extra) }
    }
}
