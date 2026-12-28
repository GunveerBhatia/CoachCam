# swiftui-craft

An agent skill (Claude Code and other `SKILL.md`-compatible agents) for designing and building iOS and watchOS apps with **award-level craft**: brand and app icon, screens, Liquid Glass, motion, SF Symbol effects, haptics, accessibility, and a critique loop.

Most HIG skills stop at "compliant". This one aims higher: native foundations, plus a few deliberate, high-quality choices that give an app its own personality. The bar is an Apple Design Award finalist.

## What makes it different

- **Reads Apple's guidance live.** Every HIG page is available as Markdown (`<page-url>.md`). The skill fetches the current pages instead of relying on stale copies, so it stays correct as Apple updates the guidance every year.
- **A process, not a rulebook.** Design intent → visual system as code → system structure → motion and feedback → platform specifics → brand and icon → critique loop.
- **Craft tools:** a motion budget, motion tokens, an SF Symbol effect meaning table, a haptic meaning map, watchOS logging patterns, an Icon Composer workflow, and an "AI-slop" checklist.
- **Looks at its own work.** Its critique phase renders screens (previews or simulator screenshots) and reviews them against a checklist before calling them done.

## Install

**Claude Code (all projects):**

```bash
git clone https://github.com/umitozturk/swiftui-craft ~/.claude/skills/swiftui-craft
```

**Claude Code (one project):**

```bash
git clone https://github.com/umitozturk/swiftui-craft .claude/skills/swiftui-craft
```

The skill triggers automatically on SwiftUI design work, or you can ask for it by name ("use swiftui-craft to design the workout screen").

Add `.hig-cache/` and `.design-review/` to your project's `.gitignore`.

## Structure

```
SKILL.md                     Workflow (8 phases) and when to read what
references/
  principles.md              Apple design principles as decisions; ADA criteria; design intent template
  components.md              Information architecture, tab bars, toolbars, sheets, menus, feedback, onboarding
  liquid-glass.md            Layers, adaptivity, regular vs clear, tinting, scroll edge effects, concentric shapes, SwiftUI APIs
  visual-system.md           Typography numbers, colour, layout, contrast, tokens
  motion.md                  Motion budget, springs, phase/keyframe animators, zoom transitions, SF Symbols 7, haptics, Reduce Motion
  effects.md                 Shaders, mesh gradients, text renderers, scroll effects - for signature moments
  accessibility.md           Numbers to design to, custom control accessibility, charts
  watchos.md                 Glanceable design, Digital Crown, workout UI, Always On, logging patterns
  system-surfaces.md         Widgets, Live Activities, controls, complications
  data-viz.md                Charts that teach something
  words.md                   UX writing and naming features
  brand-and-icon.md          Brand in the content layer, logo process, new app icon material, Icon Composer workflow
  critique.md                Exploration loop (named previews, tuning panels) and pre-ship checklist with AI-slop signals
  hig-index.md               HIG slugs and the WWDC sessions behind each file
scripts/
  fetch_hig.sh               Cache HIG pages as Markdown locally
  sim_screenshot.sh          Capture simulator screenshots (light/dark) for review
```

## Sources

Distilled (paraphrased, with links) from Apple's Human Interface Guidelines and 20 WWDC design sessions from 2023 to 2026, including "Meet Liquid Glass", "Get to know the new design system", "Principles of great design", "Communicate your brand identity on iOS", "Animate with springs" and "Create icons with Icon Composer". The full list is in `references/hig-index.md`.

## Pairs well with

- [Dimillian/Skills](https://github.com/Dimillian/Skills) (`swiftui-liquid-glass`) for deeper Liquid Glass API detail
- Anthropic's `frontend-design` skill for your marketing website
- A naming skill (e.g. [glacierphonk/naming](https://github.com/glacierphonk/naming)) before you design the icon

## Contributing

Contributions are welcome, especially:

- corrections when Apple updates guidance or APIs (cite the HIG page or docs link),
- new reference files (iPadOS, visionOS, widgets, Live Activities),
- before/after examples showing the critique loop at work.

Please paraphrase and link Apple's material rather than copying it. See `CONTRIBUTING.md`.

## Disclaimer

Not affiliated with or endorsed by Apple Inc. Apple, Apple Watch, SF Symbols, Liquid Glass and related names are trademarks of Apple Inc. This skill summarises and links to Apple's public documentation; it doesn't redistribute it. No skill can guarantee an award — taste, iteration and real user testing still matter most.

## License

MIT
