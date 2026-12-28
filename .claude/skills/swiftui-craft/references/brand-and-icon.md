# Brand, logo and app icon

Sources (paraphrased): HIG `branding.md`, `app-icons.md`; WWDC25 "Say hello to the new look of app icons" (220) and "Create icons with Icon Composer" (361); WWDC26 "Communicate your brand identity on iOS" (251). Naming and voice: `words.md`.

## Brand inside a native app

**Two layers**: the UI layer (tab bars, toolbars) stays native and familiar; the **content layer** is where the brand lives. Apple's examples: Gentler Streak's playful illustrations and charts with a fully native tab bar; Moonlitt's edge-to-edge night-sky gradients; Crumbl's full-bleed weekly flavour videos and a custom typeface for headers.

Channels, in order of impact:

1. **Content**: imagery, illustration, data visualisation, video. Edge to edge when it helps.
2. **Colour**: limited palette with purpose (hierarchy, grouping, actions, status). Since iOS 26, put brand colour in the scrolling content, not in solid bars; tint controls sparingly (primary action, unread badges, selected tab). Refined dark mode palettes are expected.
3. **Typography**: custom face for headlines or hero numbers (must support Dynamic Type and Bold Text; wrap rather than truncate), system fonts for body. Or system-only, varying width and design.
4. **Iconography**: custom glyphs in tab bars, toolbars and inline actions — recognisable, consistent line weight, scales small — while keeping platform conventions for common actions (share looks like the platform's share). Or SF Symbols (7,000+, scale like text, accessible, localised).
5. **Motion**: spring personality in key moments (Gentler Streak's recap); zoom transitions that connect tap target and destination. Slow loading and dropped frames hurt perceived quality even when people can't name why.
6. **Voice**: consistent tone in every string.
7. **Widgets and Live Activities**: brand palette and imagery make them recognisable at a glance.

Avoid:

- logos in the UI (people know which app they're in; at most one on the home screen, fading on scroll),
- brand colour on every control,
- branded launch screens,
- custom components that break familiar behaviour,
- Apple trademarks in your app name or images.

Don't force every touchpoint (web, marketing, Android) to be identical; adapt each one to its context.

## Logo / mark process

1. **Concept first.** From the design intent, list 10–15 metaphors tied to the product's core job; pick the 3 strongest.
2. **Reduce each to 1–3 simple, filled shapes.** If it isn't recognisable as a small silhouette, it won't work as an icon.
3. **Draw as clean vectors (SVG)**: simple geometry, rounded corners, bold weights; no hairlines or sharp micro-corners (light travels smoothly along rounded edges in the glass material).
4. **Test small and in mono**: 16, 29, 40, 60 pt; light and dark; tinted.
5. **Check uniqueness** against competitors and Apple's own icons. SF Symbols and confusingly similar images can't be used in icons or logos.

When generating SVG concepts in code: one file per concept, square 1024 canvas, **each layer a separate SVG at full canvas size** (background excluded — set it in Icon Composer), text converted to outlines, numbered in z-order.

## App icon (the new material)

**Material**: edge highlights, frostiness and translucency; it looks lit from within, and on iOS light moves with the gyroscope. Appearances: default, dark, clear (light and dark) and tinted (light and dark). On Apple Watch the light-mode icon gets the new look.

**Grid and canvas**: one unified design works across platforms. iPhone/iPad/Mac use a 1024 px canvas with a rounder rectangle grid; watchOS uses 1088 px, which overshoots the rounded rectangle on the same grid, so designs translate easily. Templates for Figma, Sketch, Photoshop and Illustrator are on Apple Design Resources.

**Design rules**:

- One concept, minimal shapes; you don't need to fill the canvas.
- **Layers**: a background plus one or more foreground layers; stacked, filled, overlapping shapes give depth (the Podcasts redesign stacks shapes instead of using a stencil).
- **Frontal, flatter views** beat realistic 3D perspective, which competes with the material. Use perspective only with a clear purpose.
- **Translucency and blur** add lightness; fewer overlaps make intersections and reflective edges read better.
- **No baked effects** (shadows, bevels, glows, highlights) — the material provides dynamic ones.
- Clearly defined edges on foreground shapes; no feathering.
- **Backgrounds**: soft light-to-dark gradients suit the directional lighting; use the System Light/Dark gradients instead of pure white or black; lean into a colourful background for the default icon so it stays distinct across modes.
- No text unless essential (never words like "Watch" or "Play"); illustrations, not photos; no UI screenshots; no Apple hardware.
- Keep core features identical across appearances; base the dark icon on the light one.

## Icon Composer workflow

1. **Design tool**: start from Apple's template; build in z-layers; separate colours into separate layers (so a dark variant only changes one fill); keep art flat, opaque and simple.
2. **Export**: every layer at full canvas size; numbered in z-order; SVG for vectors (outline text), PNG for gradients/raster; don't export the mask; don't export solid or simple-gradient backgrounds (set them in Icon Composer). Illustrator templates include a layer-to-SVG script.
3. **Icon Composer**: set the background (solid, gradient, or the system light/dark presets); organise layers into **1–4 groups** (groups receive glass properties; use more groups when layers need distinct glass); tune per group: **specular** (turn off to reduce pillowy highlights in narrow areas), **shadow** (neutral by default; chromatic can suit light backgrounds with colourful art — keep neutral for dark and mono), blur, translucency, opacity, blend mode; per layer: fill and composition, and glass on/off.
4. **Appearances**: preview all six; adjust fills, opacity or blend mode for dark; for mono/tinted, make at least one prominent element white and map others to greys, then tune contrast. Use the plus control to create a per-appearance variant of a property.
5. **Platforms**: check the circle composition for watch; scale elements that touch the edge so they still reach it, or build bleed into the art.
6. **Preview**: different wallpapers, grid overlay, light movement, close-up and small sizes.
7. **Ship**: save the `.icon` file, drag it into Xcode, select it in the project editor, build and run. Icon Composer can also export marketing images.

Fetch `app-icons.md` before final production — the guidance was refined again for iOS 27 (more layering in icons) and in October 2026 (icon format options).
