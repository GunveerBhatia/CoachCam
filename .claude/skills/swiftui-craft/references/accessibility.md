# Accessibility

Sources (paraphrased): HIG `accessibility.md`, `typography.md`, `charts.md`; WWDC26 "Refine accessibility for custom controls" (220); WWDC25 "Principles of inclusive app design" (316). Accessibility is also an Apple Design Award category (Inclusivity) — 2026's app winner stood out through Dynamic Type, Increased Contrast and Differentiate Without Color support.

An accessible interface is **intuitive** (familiar, consistent interactions), **perceivable** (never one channel only) and **adaptable** (respects system settings and personalisation).

## Numbers to design to

| Item | iOS / iPadOS | watchOS |
|---|---|---|
| Default / minimum text | 17 / 11 pt | 16 / 12 pt |
| Text enlargement to support | ≥ 200% | ≥ 140% |
| Default / minimum control size | 44×44 / 28×28 pt | 44×44 / 28×28 pt |
| Contrast (WCAG AA) | 4.5:1 for text ≤ 17 pt; 3:1 for ≥ 18 pt or bold | same |
| Padding between controls | ~12 pt around bezelled, ~24 pt around unbezelled | |

## Vision

- Dynamic Type everywhere (see `visual-system.md`).
- Prefer system colours (they have accessible variants); never colour alone; let people customise colours where it matters (e.g. chart series).
- VoiceOver: every element has a label (purpose), a value (state), traits (what it is) and actions; logical reading order; decorative images hidden.

## Hearing

- Never audio-only information: captions, subtitles, audio descriptions or transcripts as appropriate.
- Pair audio cues with haptics, and audio guidance with visual cues.

## Mobility

- Big enough targets with enough spacing.
- Simple gestures for frequent actions; no custom multi-finger gestures.
- **Every gesture has an on-screen alternative** (swipe to delete → an Edit/Delete button).
- Label everything for Voice Control; support Siri, Shortcuts and the Action button for repeated tasks; test Switch Control, Full Keyboard Access and AssistiveTouch.

## Cognitive

- Familiar, consistent interactions; system gestures over custom ones.
- Avoid auto-dismissing, time-boxed UI; dismiss with an explicit action.
- Give control over audio/video playback; respect Dim Flashing Lights.
- Be careful with fast or blinking animation; honour Reduce Motion (see `motion.md` for the specific substitutions).
- **Assistive Access**: when enabled, keep core functionality only, one interaction per screen, and confirm hard-to-undo actions twice.

## Custom controls (WWDC26 session 220)

Translate what sighted people infer visually into explicit information: **purpose, value, actions, feedback**.

```swift
// One-dimensional custom control (e.g. a weight dial)
WeightDial(value: $weight)
    .accessibilityElement()
    .accessibilityLabel("Weight")
    .accessibilityValue("\(weight.formatted()) kilograms")
    .accessibilityAddTraits(.adjustable)
    .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: weight += step
        case .decrement: weight -= step
        @unknown default: break
        }
    }
```

- For fine-grained dragging via VoiceOver's passthrough (double-tap and hold), set `accessibilityActivationPoint` to the current value's position, and throttle value announcements (only when changed and ≥ 0.3 s apart).
- **Two-dimensional controls**: `.adjustable` is one-axis only, so use named custom actions ("Move up", "Move right"…), each moving one step and clamped.
- **Gesture-heavy surfaces**: `accessibilityDirectTouch` with `.requiresActivation` (and `.silentOnTouch` if the control makes its own sound). Never direct touch alone; also provide custom actions, which help Switch Control and Voice Control too.

## Charts

Swift Charts gives Audio Graphs and per-mark elements by default. Add a chart title and summary; write labels that serve the chart's purpose (summaries for trends, per-bar values when exact values matter); use actual values, not subjective words; avoid ambiguous formats ("June 6", not "6/6"; "60 minutes", not "60m"); describe what series mean, not their colours; hide visible axis and tick labels from VoiceOver.

## Testing

- Accessibility Inspector in Xcode, then real VoiceOver use of every flow.
- Publish **Accessibility Nutrition Labels** in App Store Connect once features are verified.
