# Explore, then critique

Sources (paraphrased): WWDC26 "Create UI prototypes using agents in Xcode" (227) and "Principles of great design" (250); WWDC25 "Design foundations from idea to interface" (359); all other reference files.

## Exploration loop (before committing to a design)

Apple's own guidance for agent-driven prototyping:

1. **Specific prompts**: name the features, structure, audience and mood (palette, typography, feel). Vague prompts produce arbitrary layouts and invented features that anchor you to a weak start.
2. **Go wide**: build 3–5 genuinely divergent variations, each in its own **named SwiftUI preview** so they can be compared and referred to precisely.
3. **Remix**: list what works in each, ask for hybrids (again in named previews). Repeat.
4. **Make it feel lived in**: many previews, realistic sample data in a separate reusable file, real images, and explicit edge cases (empty states, no data yet, very long lists, long names, the largest text size).
5. **Tune key moments with a tuning panel**: an on-screen side panel with sliders for duration, bounce, delays, stagger, colours and fonts, and animations broken into named phases. Faster and more honest than editing constants blind.
6. **The human decides**: agents are collaborators, not designers. Judge every variation against the intended experience; check edge cases, states and audience fit yourself; test with real people.

## Critique loop (after building a screen)

Look at rendered output (previews or `scripts/sim_screenshot.sh`), not just code. Report issues ordered by impact, each with a concrete fix. Fix the top three, look again, and repeat until a demanding designer would ship it.

### 1. Purpose and hierarchy

- [ ] Answers *Where am I? What can I do? Where can I go next?* within 5 seconds
- [ ] Exactly one obvious primary action
- [ ] Squint test: the most important element is the most prominent
- [ ] Every element earns its place; no decoration without purpose
- [ ] Title names the screen (not the app or a slogan)

### 2. Native structure (`components.md`, `liquid-glass.md`)

- [ ] Tabs for navigation only; actions live with their content or in the toolbar
- [ ] Toolbar: ≤ 3 groups, symbols over text, no text+symbol in the same group, one prominent primary action at the trailing edge
- [ ] No glass in the content layer, no glass on glass, regular and clear never mixed
- [ ] No custom bar backgrounds; scroll edge effects instead
- [ ] Sheets, menus and dialogs originate from their control
- [ ] Concentric corners; no pinched or flared shapes
- [ ] Custom components only where they make content stand out, with native behaviour

### 3. Visual system (`visual-system.md`)

- [ ] Semantic colour tokens; accent only for primary/selection/status; brand colour in the content layer
- [ ] Text styles throughout; no light weights at small sizes; ≤ 2 typefaces
- [ ] Contrast ≥ 4.5:1 for body text (≥ 3:1 large/bold)
- [ ] Spacing from the scale; whitespace groups, not lines
- [ ] Light, dark and increased contrast all checked

### 4. Motion and feedback (`motion.md`)

- [ ] Every animation has a one-sentence reason
- [ ] Motion budget respected; tier 3 only on defining moments
- [ ] Springs with sensible bounce (0 for most UI, ≤ 0.3 for playful moments); nothing blocks input
- [ ] Haptics match meaning and intensity; none on frequent actions
- [ ] Reduce Motion alternative exists and was tested

### 5. Accessibility (`accessibility.md`)

- [ ] VoiceOver: label, value, traits and actions for every control; logical order
- [ ] Custom controls are adjustable or have custom actions
- [ ] Never colour alone; targets ≥ 44 pt with spacing
- [ ] Largest accessibility text size: no clipped or overlapping essentials
- [ ] Every gesture has an on-screen alternative

### 6. States and words (`components.md`, `words.md`)

- [ ] Empty, loading, error, first-run and offline states designed
- [ ] Copy without filler, apologies or jargon; consistent terms from the word list
- [ ] Errors say what happened and how to recover

### 7. Platform extras (`watchos.md`, `system-surfaces.md`)

- [ ] Watch: glanceable in 2 s, Crown with feedback, Always On designed, no spinners
- [ ] Widgets, Live Activities, controls and complications planned where they add value

### 8. AI-slop signals (remove on sight)

- Gradients or glass on everything; glass cards in content
- Emoji as icons; generic stock illustration
- Everything centred, uniform padding, no rhythm
- Multiple competing accents; several tinted controls in one bar
- Animations on load, parallax for its own sake, bouncing everything, bounce > 0.4
- Generic copy ("Welcome to your journey!"), exclamation marks everywhere
- Custom tab bars or nav chrome that badly imitate the system's
- Fake depth: heavy drop shadows, inner glows, bevels (also in the icon)
- Logos in navigation bars; branded launch screens

### 9. Award bar (`principles.md`)

- [ ] One cohesive idea visible across icon, palette, motion, copy and widgets
- [ ] Defining moments still satisfying on the tenth try
- [ ] Deep use of platform technology (haptics, widgets, Live Activities, accessibility, Watch)
- [ ] Craft details: no jitter, no dropped frames, nothing misaligned, rotation and resizing hold up
