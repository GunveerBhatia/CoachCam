import Foundation

/// Eight original looks. Each one adapts to the photo (fixes its exposure first, holds back on
/// skin, never crushes blacks), so they stay natural. Pure; tested.
enum Look: String, CaseIterable, Identifiable {
    case clean = "Clean"
    case ember = "Ember"
    case velvet = "Velvet"
    case dusk = "Dusk"
    case linen = "Linen"
    case noir = "Noir"
    case tide = "Tide"
    case bloom = "Bloom"

    var id: String { rawValue }
}

/// The numbers behind a look (identity = no change).
struct LookParams: Equatable {
    var exposure = 0.0        // Stops.
    var contrast = 1.0        // Multiplier around mid-grey.
    var highlights = 1.0      // 1 = as is, lower = calmer highlights.
    var shadows = 0.0         // 0 = as is, higher = lifted shadows.
    var warmth = 0.0          // −0.1…0.1: red up / blue down.
    var tint = 0.0            // −0.05…0.05: + = magenta, − = green.
    var vibrance = 0.0        // −1…1 (protects skin and already-strong colour).
    var saturation = 1.0
    var fade = 0.0            // Lifts black to this level.
    var mono = false

    static let identity = LookParams()

    /// `strength` 0 = the photo as taken, 1 = the full look.
    func scaled(_ strength: Double) -> LookParams {
        let s = min(max(strength, 0), 1)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * s }
        let id = LookParams.identity
        var p = LookParams()
        p.exposure = mix(id.exposure, exposure)
        p.contrast = mix(id.contrast, contrast)
        p.highlights = mix(id.highlights, highlights)
        p.shadows = mix(id.shadows, shadows)
        p.warmth = mix(id.warmth, warmth)
        p.tint = mix(id.tint, tint)
        p.vibrance = mix(id.vibrance, vibrance)
        p.saturation = mono ? mix(1, 0) : mix(id.saturation, saturation)
        p.fade = mix(id.fade, fade)
        p.mono = false   // Mono comes through saturation, so the slider works for it too.
        return p
    }
}

enum LookRecipe {
    /// The look for this photo.
    static func params(_ look: Look, for s: PhotoStats) -> LookParams {
        var p = base(s)
        let skin = s.skin > 0.03
        switch look {
        case .clean:
            p.contrast = 1.05
            p.vibrance = 0.15
        case .ember:
            p.warmth = s.warmth > 0.12 ? 0.02 : 0.05
            p.contrast = 1.08
            p.vibrance = 0.15
            p.highlights = min(p.highlights, 0.85)
            p.exposure += 0.25   // A warm glow.
        case .velvet:
            p.contrast = 1.14
            p.saturation = 0.92
            p.tint = 0.012
            p.fade = 0.025
            p.exposure -= 0.05
        case .dusk:
            p.warmth = -0.035
            p.tint = 0.02
            p.exposure -= skin ? 0.35 : 0.45   // Evening; a face stays readable.
            p.contrast = 1.08
            p.highlights = min(p.highlights, 0.8)
        case .linen:
            p.fade = 0.04
            p.contrast = 0.92
            p.saturation = 0.86
            p.warmth = 0.02
            p.exposure += 0.08
        case .noir:
            p.mono = true
            p.contrast = 1.18
            p.fade = 0.02
        case .tide:
            p.warmth = -0.045
            p.tint = -0.01
            p.vibrance = 0.22
            p.contrast = 1.06
            p.exposure -= 0.25   // Deep and cool.
        case .bloom:
            p.exposure += skin ? 0.35 : 0.4   // Airy, without blowing out cheeks.
            p.contrast = 0.95
            p.highlights = min(p.highlights, 0.85)
            p.vibrance = 0.28
            p.warmth = 0.015
            p.fade = 0.03
        }
        if skin {
            // Skin stays its own colour: small colour shifts, no saturation boost.
            p.warmth = max(-0.03, min(0.045, p.warmth))
            p.tint = max(-0.008, min(0.012, p.tint))
            p.vibrance = min(p.vibrance, 0.3)   // Core Image's vibrance already spares skin.
            p.saturation = min(max(p.saturation, 0.9), 1.0)
        }
        // Never more than half a stop either way, fix and look together.
        p.exposure = max(-0.5, min(0.5, p.exposure))
        // Already very colourful: don't push it further.
        if s.saturation > 0.35 { p.vibrance = min(p.vibrance, 0.05) }
        // Never crush: no extra contrast on a photo that already has deep blacks.
        if s.crushed > 0.08 { p.contrast = min(p.contrast, 1.0) }
        return p
    }

    /// The fix every look starts from: exposure toward a natural middle, calm clipped
    /// highlights, open up crushed shadows.
    static func base(_ s: PhotoStats) -> LookParams {
        var p = LookParams()
        let target = 0.42
        // Only fix a clearly dark or bright photo (snow stays white, night stays night).
        if s.meanLuma > 0.01, s.meanLuma < 0.30 || s.meanLuma > 0.55 {
            p.exposure = max(-0.4, min(0.4, log2(target / s.meanLuma) * 0.45))
        }
        if s.clipped > 0.02 { p.highlights = max(0.6, 1 - s.clipped * 4) }
        if s.crushed > 0.05 { p.shadows = min(0.4, s.crushed * 2) }
        return p
    }

    /// Best fit first.
    static func ranked(for s: PhotoStats) -> [Look] {
        let skin = s.skin > 0.03
        func fit(_ l: Look) -> Double {
            switch l {
            case .clean: return 0.6
            case .ember: return 0.5 + (skin ? 0.08 : 0) + (s.warmth < 0.02 ? 0.08 : -0.08)
            case .velvet: return 0.46 + (s.contrast < 0.45 ? 0.08 : 0)
            case .dusk: return 0.4 + (s.meanLuma < 0.32 ? 0.22 : 0)
            case .linen: return 0.42 + (s.meanLuma > 0.5 ? 0.12 : 0) + (skin ? 0.04 : 0)
            case .noir: return 0.36 + (s.saturation < 0.1 ? 0.3 : 0) + (s.contrast > 0.6 ? 0.06 : 0)
            case .tide: return 0.4 + (s.warmth < -0.03 ? 0.15 : 0) - (skin ? 0.12 : 0)
            case .bloom: return 0.43 + (s.meanLuma > 0.4 && skin ? 0.1 : 0)
            }
        }
        let order = Look.allCases
        return order.sorted { a, b in
            let fa = fit(a), fb = fit(b)
            return fa != fb ? fa > fb : order.firstIndex(of: a)! < order.firstIndex(of: b)!
        }
    }
}
