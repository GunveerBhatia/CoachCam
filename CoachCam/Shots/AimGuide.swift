import CoreGraphics
import Foundation

/// Guides you to a target (a place plus a lens): a centre mark, a thin dotted line to the
/// target's centre, ONE smooth zoom to the target's lens once you're close, then "Ready"
/// when it's lined up. It never zooms out by itself and never shoots. Pure; tested.
struct AimGuide {
    struct Config {
        /// Zoom once the target's centre is this close to the view's centre, as a share of
        /// the target's width (and at least `zoomMinimum` of the view)…
        var zoomWithin: CGFloat = 0.2
        var zoomMinimum: CGFloat = 0.03
        /// …and all of it is on screen (with this much slack).
        var zoomSlack: CGFloat = 0.02
        /// Lined up: centred within this much of the view (after the zoom)…
        var readyWithin: CGFloat = 0.045
        /// …and stays Ready until it's off by this much (hysteresis).
        var leaveReadyAt: CGFloat = 0.09
        /// The zoom counts as done at this share of the target lens, or after this long.
        var zoomDoneAt: CGFloat = 0.97
        var zoomTimeout = 2.0
        /// The goal dot never sits closer than this to the edge of the view.
        var edge: CGFloat = 0.05
    }

    enum Phase: String { case aiming, zooming, lined }

    enum Cue: String, Equatable {
        case moveToDot = "Move the circle to the dot"
        case turnLeft = "Turn left"
        case turnRight = "Turn right"
        case tiltUp = "Tilt up"
        case tiltDown = "Tilt down"
        case holdThere = "Hold it there"
        case centre = "Put the dot in the circle"
        case ready = "Ready"
    }

    struct Output: Equatable {
        /// Ask the camera for this zoom (only once).
        var zoomTo: CGFloat?
        var ready: Bool
        /// It just became Ready (play the click and haptic once).
        var becameReady: Bool
        /// Where the dotted line goes (target centre, kept inside the view).
        var goal: CGPoint
        /// The target's centre is off screen (the dot sits on the edge).
        var offScreen: Bool
        var cue: Cue
        var phase: Phase
    }

    var config = Config()
    let lens: CGFloat
    private(set) var phase: Phase = .aiming
    private(set) var ready = false
    private var zoomStarted: Double?
    private(set) var readyCount = 0

    init(lens: CGFloat, config: Config = Config()) {
        self.lens = lens
        self.config = config
    }

    mutating func update(target: CGRect, zoom: CGFloat, time: Double) -> Output {
        let dx = target.midX - 0.5, dy = target.midY - 0.5
        let distance = hypot(dx, dy)
        var zoomTo: CGFloat?

        switch phase {
        case .aiming:
            let needsZoom = lens > zoom * 1.03
            if !needsZoom {
                phase = .lined
            } else {
                let within = max(config.zoomMinimum, target.width * config.zoomWithin)
                let slack = config.zoomSlack
                let onScreen = target.minX >= -slack && target.minY >= -slack
                    && target.maxX <= 1 + slack && target.maxY <= 1 + slack
                if distance <= within && onScreen {
                    phase = .zooming
                    zoomStarted = time
                    zoomTo = lens
                }
            }
        case .zooming:
            if zoom >= lens * config.zoomDoneAt || time - (zoomStarted ?? time) > config.zoomTimeout {
                phase = .lined
            }
        case .lined:
            break
        }

        let wasReady = ready
        if phase == .lined {
            ready = ready ? distance <= config.leaveReadyAt : distance <= config.readyWithin
        } else {
            ready = false
        }
        if ready && !wasReady { readyCount += 1 }

        let e = config.edge
        let goal = CGPoint(x: min(1 - e, max(e, target.midX)), y: min(1 - e, max(e, target.midY)))
        let offScreen = target.midX < 0 || target.midX > 1 || target.midY < 0 || target.midY > 1

        let cue: Cue
        if ready {
            cue = .ready
        } else if offScreen {
            if abs(dx) >= abs(dy) {
                cue = dx > 0 ? .turnRight : .turnLeft
            } else {
                cue = dy > 0 ? .tiltDown : .tiltUp
            }
        } else if phase == .zooming {
            cue = .holdThere
        } else if phase == .lined {
            cue = .centre
        } else {
            cue = .moveToDot
        }
        return Output(zoomTo: zoomTo, ready: ready, becameReady: ready && !wasReady, goal: goal,
                      offScreen: offScreen, cue: cue, phase: phase)
    }
}
