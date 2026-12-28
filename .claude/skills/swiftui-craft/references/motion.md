# Motion, symbols and haptics

Sources (paraphrased): HIG `motion.md`, `sf-symbols.md`, `playing-haptics.md`, `accessibility.md`, `feedback.md`; WWDC23 "Animate with springs" (10158) and "Wind your way through advanced animations in SwiftUI" (10157); WWDC24 "Enhance your UI animations and transitions" (10145); WWDC25 "What's new in SF Symbols 7" (337). For shaders, mesh gradients and text effects see `effects.md`.

## What Apple asks for

- **Purposeful**: motion conveys status, gives feedback and instruction, or enriches the experience. Gratuitous motion distracts and can cause discomfort.
- **Optional**: never the only carrier of meaning — back it with haptics, sound or text.
- **Follows the gesture**: dismiss the way it arrived; realistic feedback makes the interface understandable.
- **Brief and precise**: small, exact feedback beats big animation.
- **Quiet for frequent actions**: the system already animates standard controls.
- **Cancellable**: never make people wait, especially for something they'll see repeatedly.
- **Comes from the source**: menus, sheets and dialogs grow out of the element that opened them.

## The motion budget

| Tier | Where | Budget |
|---|---|---|
| 0 — none | Typing, scrolling, frequent toggles, list taps | System default only |
| 1 — functional | State changes, navigation, insert/remove | One spring, bounce 0, ~0.25–0.4 s |
| 2 — expressive | Completing a task, saving, unlocking | Spring with ~0.15 bounce + symbol effect + matching haptic |
| 3 — signature | The 1–3 defining moments | Choreographed (phases/keyframes), optional sound, still skippable |

If tier 3 happens more than about once per session, it isn't a signature any more.

## Springs (the default for everything)

Why: good motion needs continuous position **and** velocity. Linear has velocity jumps (use only for things like repeating spinners); ease curves can't take an initial velocity, so they halt abruptly when a gesture hands off. Springs start from any velocity, settle gradually like friction, and retarget smoothly when interrupted. SwiftUI tracks gesture velocity automatically, and `withAnimation` with no argument already uses a spring.

Two perceptual parameters, consistent across SwiftUI, UIKit and Core Animation:

- **duration**: the pacing. Choose it first.
- **bounce** (−1…1): > 0 overshoots, 0 is critically damped (smooth, the default), < 0 is flattened.

Tuning guide from Apple's springs session:

| Bounce | Feel | Use for |
|---|---|---|
| 0 | Smooth, gradual tail | Most UI (the best general choice) |
| ~0.15 | Barely bouncy, brisk | Confirmations, small expressive moments |
| ~0.3 | Noticeably bouncy | Playful moments, continuing a flick |
| > 0.4 | Usually too exaggerated for UI | Avoid |

Match bounce to the app's character (serious → restrained) and keep it consistent.

```swift
enum Motion {
    static let tap       = Animation.snappy(duration: 0.25)
    static let state     = Animation.smooth(duration: 0.3)
    static let navigate  = Animation.spring(duration: 0.4, bounce: 0)
    static let confirm   = Animation.spring(duration: 0.45, bounce: 0.15)
    static let celebrate = Animation.spring(duration: 0.6, bounce: 0.3)

    static func run(_ a: Animation, reduceMotion: Bool, _ body: () -> Void) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : a, body)
    }
}
```

- Springs never mathematically end. Don't wait for the "settling duration" before user-facing changes; use the completion handler, which follows the perceptual duration.
- `Spring` is a model type you can evaluate (`value(target:time:)`, `velocity(...)`) for charts, simulations, or custom animations.
- UIKit can take SwiftUI animations directly (`UIView.animate(.spring(duration:))`). For drags: `.interactiveSpring` while the finger moves, then `.spring` on release inherits the velocity.

## Choosing the tool

| Need | Use |
|---|---|
| Interactive, interruptible UI | Springs / state-driven animation (they retarget gracefully) |
| Looping or event-triggered multi-step sequences | `phaseAnimator(_:trigger:content:animation:)` with an enum of phases |
| Precise, per-property timing (squash and stretch, rotate + scale + move) | `keyframeAnimator` with `KeyframeTrack`s (`SpringKeyframe`, `CubicKeyframe`, `LinearKeyframe` to hold, `MoveKeyframe` to jump) |
| Curve to evaluate manually (scrubbing, charts) | `KeyframeTimeline` |
| Element moving between layouts | `matchedGeometryEffect(id:in:)` |
| Card that opens into detail | Zoom: `.navigationTransition(.zoom(sourceID:in:))` + `.matchedTransitionSource(id:in:)`; works for push, sheets and full-screen covers, and stays interactive (people can grab it mid-transition) |
| Insert/remove | Start from `.opacity`, `.scale`, `.move`; combine with `.combined(with:)`; custom `Transition` only when it serves the context; reverse direction consistently on exit |
| Changing numbers (weights, reps, timers) | `.contentTransition(.numericText(value:))` + `.monospacedDigit()` |
| Scroll-position effects | `.scrollTransition` (pair with `.scrollTargetBehavior(.paging)`), `.visualEffect` |
| Haptic tied to state | `.sensoryFeedback(_:trigger:)` |

Keyframe caveats: they can't retarget like springs (don't change them mid-flight), and values update every frame, so avoid expensive work during them.

Design zoom transitions assuming they can start or be interrupted at any time; keep transition-only state to a minimum.

## SF Symbols effects

Choose by meaning:

| Effect | Communicates |
|---|---|
| Appear / Disappear | Arrival or departure |
| Bounce | An action happened, or needs to (plays once) |
| Scale | Selection or emphasis (persists) |
| Pulse | Ongoing activity (opacity only) |
| Breathe | A living, ongoing state (opacity + size), e.g. recording |
| Variable colour | Progress or activity across layers (cumulative or iterative; closed-loop symbols repeat seamlessly) |
| Replace (down-up / up-up / off-up) | State change / forward progress / next available action |
| Magic Replace | Smart transition between related symbols (slashes draw on/off, badges swap); preserves shared enclosures |
| Wiggle | Draw attention to something easily missed; reinforce direction |
| Rotate | Work in progress, or imitating a real object (can rotate one layer only) |
| **Draw On / Draw Off** (SF Symbols 7) | Progress along a path (downloads), reinforcing meaning (a checkmark being drawn, an arrow moving) |

SF Symbols 7 details:

- Draw plays **by layer** (default, staggered), **whole symbol**, or **individually** (each layer waits for the previous). Direction is designed per symbol (it follows writing direction for script glyphs); arrowheads travel with their path; Draw Off can reverse.
- **Variable Draw** renders a layer to a percentage over a faded copy — ideal for progress like a set or rest-timer completion. A symbol uses either variable colour or variable draw at render time.
- **Gradients** derived from one colour work in all rendering modes; best at larger sizes.
- Custom symbols need **guide points** (start and end per path, corner points for sharp turns) to draw. Annotate Regular weight; Ultralight and Black are interpolated.
- The SF Symbols app's Copy Code button gives ready snippets. Verify API names (e.g. `.symbolEffect(.drawOn, isActive:)`, gradient rendering) in the docs.

Rules: one effect per moment, a clear purpose, and a fit with the app's tone. Too many animated symbols overwhelm.

## Haptics: one meaning per pattern

| Event | iOS (`sensoryFeedback`) | watchOS |
|---|---|---|
| Task completed | `.success` | `.success` |
| Failed | `.error` | `.failure` |
| Failed, can retry / warning | `.warning` | `.retry` |
| Value crossed an important threshold | `.increase` / `.decrease` | `.directionUp` / `.directionDown` |
| Activity started / stopped (timers) | `.start` / `.stop` | `.start` / `.stop` |
| Value changing in a picker | `.selection` | `.click` (sparingly; overlapping clicks confuse) |
| Snapping or collision | `.impact(weight:intensity:)` | — |
| Something significant needs attention | — | `.notification` |

From the HIG: use system patterns only for their documented meaning; be consistent so cause and effect is learned; match haptic intensity and sharpness to the animation; prefer short haptics for discrete events; don't overuse ("the best haptics are noticed only when missing"); make them optional; pair audio cues with haptics for people who can't hear them.

## Reduce Motion (from the HIG accessibility page)

When `@Environment(\.accessibilityReduceMotion)` is true:

- tighten springs to reduce bounce,
- track animations directly with gestures,
- avoid animating depth (z-axis) changes,
- replace x/y/z transitions with fades,
- avoid animating into and out of blurs,
- reduce automatic and repeating animations (zooms, scaling, peripheral motion).

Keep small symbol effects that carry state; drop decorative ones. Test every tier 2–3 moment with it on.

## Surface-specific limits

- Widgets and Live Activities: animations up to 2 seconds; none on reduced-luminance Always-On displays.
- watchOS: SwiftUI animations get built-in easing; keep motion brief. Don't show indeterminate spinners on the watch — tell people you'll notify them instead.
- Always On: when entering, settle the current motion gracefully rather than stopping it instantly.

## Choreography tips

- Lead with the element the person touched; consequences follow.
- Stagger related items 30–50 ms; exits faster than entrances.
- Animate fewer properties (position *or* scale *or* opacity).
- Break signature animations into named phases, and tune them with an on-screen tuning panel (sliders for duration, bounce, delays) instead of editing constants blind — Apple's own teams prototype this way.
- Slow animations in the simulator and inspect frame by frame; dropped frames read as low quality even when people can't name why.
