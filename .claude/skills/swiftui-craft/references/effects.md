# Advanced visual effects (signature moments only)

Sources (paraphrased): WWDC24 "Create custom visual effects with SwiftUI" (10151); WWDC26 "Compose advanced graphics effects with SwiftUI" (322). Use these for tier-3 moments and hero content — never for routine UI.

## Apple's own advice on effects

- **Experiment, then live with it.** Many effects delight on day one and annoy by week two. Test over days and in different contexts.
- **Effects must serve the interface**: explain state, direct attention, or express personality. Never tacked on.
- **Emphasis is the point.** Animating everything at the same intensity dilutes the effect; reserve the strongest motion for what matters. (Apple's text-animation demo ended up animating only the emphasised words and fading the rest in quickly — glyph-by-glyph for everything felt monotonous.)
- **Dial back when in doubt**: fewer, stronger effects.
- **Build tuning UI** (sliders, scrubbing, overlays) to tune parameters live in previews or on device instead of guessing constants.

## Toolkit

| Technique | What it does | Good for |
|---|---|---|
| `.scrollTransition { content, phase in }` | Modifies views by their position in a scroll view (`phase.value`, `phase.isIdentity`) | Carousels, parallax windows, captions with momentum |
| `.visualEffect { content, proxy in }` | Style from on-screen geometry; fast enough for scroll views | Hue or brightness shifts down a list, stacking, emphasis at the top |
| `MeshGradient(width:height:points:colors:)` | Smooth fill from a grid of points; closer points mean sharper transitions; animatable | Living backgrounds, matching imagery, signalling state change |
| Custom `Transition` (`body(content:phase:)`) | Distinct appear/identity/disappear styling | Branded entrances that still explain the change |
| `TextRenderer` + `TextAttribute` | Draw `Text` per line/run/glyph; animate via an `Animatable` elapsed time | One emphasised headline moment (use `disablesSubpixelQuantization` to avoid jitter) |
| `colorEffect` shader | New colour per pixel | Tints, grayscale, colour grading |
| `distortionEffect` shader | Moves pixels without changing colour | Shears, waves |
| `layerEffect` shader | Can sample anywhere in the layer | Ripples from a tap, warps, blur-like effects (set `maxSampleOffset` to cover the distortion) |
| `TimelineView(.animation)` | Per-frame time for stateless shaders | Continuously flowing backgrounds independent of state |
| `alignmentGuide` + `overlay(alignment:)` | Pins views semantically instead of offsets | Floating labels and timestamps that track their anchor |

Shaders are stateless: pass time or progress in as a parameter (from `TimelineView` or a `keyframeAnimator`). Use a precomputed noise texture rather than computing noise in the shader; domain warping (sampling noise at a noise-offset position) gives organic, flowing shapes. Expose strength constants so they're easy to tune.

## The creative pipeline method (WWDC26)

1. Break the design into layers and name the data each needs.
2. Map each layer to a stage: *input → transform → view* (e.g. image → blur → shader → animated background; playback time → highlighted line → auto-scroll).
3. Connect stages so outputs feed inputs; merge parallel branches (background + foreground) at the end.
4. Swap inputs and effects freely: gyroscope instead of audio, ripple instead of twist.

## Guardrails

- Honour Reduce Motion and Reduce Transparency: provide a static or crossfade version.
- Never put shader effects behind text people must read unless the result passes contrast.
- Profile on the oldest supported device; dropped frames destroy the premium feel.
- One signature effect per app is usually enough to be memorable.
