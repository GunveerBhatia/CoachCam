---
name: swiftui-craft
description: Design and build Apple-platform apps (iOS, iPadOS, watchOS) with award-level craft — from brand, naming, logo and app icon to screens, Liquid Glass, motion, haptics, widgets, Live Activities, charts and accessibility — grounded in Apple's current Human Interface Guidelines and WWDC design sessions, which it reads live. Use this skill whenever the user is designing or building SwiftUI UI, wants an app to look or feel "native", "premium", "polished" or "Apple-like", asks about Liquid Glass, animations, transitions, SF Symbols effects, haptics, app icons, Icon Composer, watchOS screens or workout UI, widgets or Live Activities, or wants a design review of SwiftUI code — even if they don't mention the HIG or this skill by name.
---

# SwiftUI Craft

Build iOS and watchOS interfaces that feel at home on Apple platforms *and* have a distinct personality. The bar is an Apple Design Award finalist, not "compliant".

Two failure modes to avoid:

- **Generic native:** correct system components, zero personality. Compliant, forgettable.
- **Generic AI:** gradients everywhere, glass on everything, emoji as icons, custom tab bars, every element animated. Busy, cheap, un-Apple.

Craft sits between them: system structure and conventions in the UI layer, brand and personality in the content layer, and a few deliberate, high-quality details concentrated in defining moments.

## How to use this skill

For new screens or apps, work through the phases in order. For a focused question, jump to the matching reference. For a review of existing code, go to Phase 8.

| File | Read when |
|---|---|
| `references/principles.md` | Starting any design work; making trade-offs; writing the design intent |
| `references/components.md` | Information architecture, tab bars, toolbars, sheets, menus, feedback, onboarding |
| `references/liquid-glass.md` | Navigation, bars, floating controls, sheets, custom glass, concentric shapes |
| `references/visual-system.md` | Colour, typography, layout, spacing, tokens, dark mode |
| `references/motion.md` | Any animation, transition, SF Symbol effect, haptic, Reduce Motion |
| `references/effects.md` | Signature moments only: shaders, mesh gradients, text effects, scroll effects |
| `references/accessibility.md` | Every screen (numbers to hit), custom controls, charts |
| `references/watchos.md` | Any Apple Watch UI, workout sessions, Digital Crown, Always On |
| `references/system-surfaces.md` | Widgets, Live Activities, controls, complications |
| `references/data-viz.md` | Charts and progress visualisation |
| `references/words.md` | UI copy, error messages, naming features and labels |
| `references/brand-and-icon.md` | Visual direction, brand expression, logo, app icon, Icon Composer |
| `references/critique.md` | Exploring variations; reviewing before calling anything done |
| `references/hig-index.md` | Finding the live HIG page or WWDC session for a topic |

## Ground truth: read Apple's guidance live

Apple's guidance changes every year (Liquid Glass arrived in 2025 and was refined in 2026; design principles were reintroduced in June 2026). The reference files are distilled summaries with sources; for specifics, read the source.

Every HIG page is available as Markdown by appending `.md` to its URL:

```
https://developer.apple.com/design/human-interface-guidelines/<slug>.md
```

Fetch the pages relevant to the task (web-fetch tool, or `scripts/fetch_hig.sh <slug>...`). WWDC session pages (`developer.apple.com/videos/play/<event>/<id>/`) include transcripts. When the live source and a reference file disagree, the live source wins — mention the discrepancy so the skill can be updated.

Before using a SwiftUI API you're unsure about, check Apple's documentation for the deployment target; gate newer APIs with `if #available` and provide a fallback.

Summarise and link Apple's material; don't paste large chunks of it into the user's project.

## Phase 1 — Design intent (before any code)

Write a short design intent (template in `principles.md`) and show it to the user:

1. **Purpose**: what the app is for, in one sentence, and the one job of each key screen.
2. **Emotion**: the feeling to evoke (a fitness app might energise; a meditation app might calm). 2–3 mood words.
3. **Direction**: commit to one clear aesthetic: palette character, type voice, density, motion personality.
4. **Defining moments**: 1–3 interactions that carry the character; everything else stays quiet.
5. **Constraints and "not this"**.

If no direction is chosen, propose **three genuinely different directions** (name, mood words, accent, type moment, motion personality, signature moment) and let the user pick.

## Phase 2 — Structure

Do the information architecture before drawing screens: list features, imagine real contexts of use, cut, rename, group, and decide what's a **tab** (destination), a **toolbar action** (screen-level), or **content**. Every screen must answer *Where am I? What can I do? Where can I go next?* See `components.md`.

## Phase 3 — Visual system as code

Turn the intent into tokens before building screens: semantic colours (light, dark, increased contrast), text styles (Dynamic Type), a spacing scale, concentric shapes, 3–5 named spring animations, and a haptic map. See `visual-system.md` and `motion.md`.

## Phase 4 — Explore (go wide, then narrow)

Build 3–5 divergent variations of key screens, each in its own **named SwiftUI preview**, with realistic sample data in a separate file and explicit edge cases (empty, huge, long text, largest type size). Remix the best parts, repeat, then commit. Details: `critique.md`.

## Phase 5 — Build with system components

- Standard navigation, bars, sheets, lists and menus: they bring Liquid Glass, accessibility and platform behaviour for free.
- Brand lives in the **content layer** (imagery, illustration, charts, colour, typography moments). The UI layer stays familiar.
- Liquid Glass only in the functional layer; never on content, never glass on glass. Read `liquid-glass.md` before any custom glass.
- Custom components only where they make content stand out, keeping native sizing, placement and behaviour.

## Phase 6 — Motion, feedback and signature moments

Motion explains (where did this come from, what changed, did it work); it never decorates. Springs (bounce 0 for most UI), interruptible, sourced from the control that triggered them, paired with haptics of matching meaning and intensity, with a Reduce Motion alternative. Spend the motion budget on defining moments; tune them with an on-screen tuning panel. `motion.md`, `effects.md`.

## Phase 7 — Platform and system surfaces

- **watchOS**: glanceable in 2 s, Crown-first, Always On designed. `watchos.md`.
- **Widgets, Live Activities, controls, complications**: often where people meet the app most. `system-surfaces.md`.
- **Brand and icon**: `brand-and-icon.md`; names and copy: `words.md`.

## Phase 8 — Critique loop (don't skip)

1. **Look at it**: render (previews, or the simulator via `scripts/sim_screenshot.sh`) and inspect the image in light, dark, largest Dynamic Type, Reduce Motion/Transparency and Increase Contrast.
2. **Run `critique.md`**, including the AI-slop signals and accessibility numbers.
3. **Fix the top three issues**, look again. Stop when a demanding designer would ship it, not when it compiles.

When reviewing someone else's code, report findings ordered by impact with the exact line and a concrete fix.

## Working style

- Explain each design decision in one line, so the user learns the reasoning and can push back.
- When a request conflicts with platform conventions, say so plainly, offer the native alternative, then do what the user decides.
- The human makes the final call on taste; the skill's job is to raise the floor, widen the options and catch problems.
- Fewer, better details beat many effects. If you can't say why something exists, remove it.
