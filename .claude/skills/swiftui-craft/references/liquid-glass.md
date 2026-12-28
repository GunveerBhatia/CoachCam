# Liquid Glass

Sources (paraphrased; fetch for detail): HIG `materials.md`, `color.md`, `layout.md`, `toolbars.md`, `tab-bars.md`; WWDC25 "Meet Liquid Glass" (219), "Get to know the new design system" (356), "Build a SwiftUI app with the new design" (323); WWDC26 "What's new in SwiftUI" (269). Verify API names against current docs for your deployment target.

## Mental model

- Apps have a **content layer** (your data, media, backgrounds) and a **functional layer** (navigation and controls) that floats above it. Liquid Glass is the material of the functional layer.
- It's a digital "meta-material" that **bends and concentrates light (lensing)** instead of scattering it like older blurs. That's what lets very light, transparent controls stay distinguishable while content shows through.
- Visuals and motion were designed together: glass flexes and lights up on touch (the glow starts under the finger and spreads to nearby glass), elements appear and disappear by changing their lensing rather than simply fading, and environmental light produces highlights that follow geometry and motion.
- Controls can rest quietly and **lift into glass while being touched** (sliders, toggles), which keeps resting screens calm.
- You get all of this by adopting system components; don't try to fake it.

## How it adapts (so you don't fight it)

- It's built from several layers that each adapt to what's behind them: shadows strengthen over text and weaken over light backgrounds; tint and dynamic range shift to keep legibility.
- **Small elements** (nav bars, tab bars) flip between light and dark depending on the content beneath. **Large elements** (menus, sidebars) adapt but don't flip, because a big light↔dark jump would be distracting. Larger glass also behaves like a thicker material: deeper shadows, stronger refraction.
- Symbols and text on regular glass flip automatically for maximum contrast.
- Sidebars pick up ambient colour from nearby content.
- On iPad and Mac, glass recedes when the window loses focus. On iOS 27, `@Environment(\.appearsActive)` tells you if the window is active.
- People control the look: iOS 27 added a system slider from ultra-clear to fully tinted, and Reduce Transparency (frostier), Increase Contrast (mostly black/white with a border) and Reduce Motion (less intensity, no elasticity) all modify glass automatically. **Never depend on one specific glass appearance for legibility.**

## Rules

1. **Never in the content layer.** No glass on cards, list rows, table views or backgrounds; it competes with content and muddles the hierarchy. Use standard materials or plain surfaces there.
2. **No glass on glass.** Don't stack glass elements. For things placed *on* glass, use fills, transparency and vibrancy so they read as a thin overlay that belongs to the material.
3. **Sparingly on custom controls.** Only the most important functional elements. Apply the material to the control itself, not its inner views.
4. **Regular vs clear — never mix them.**
   - *Regular* is the default: fully adaptive, works at any size, over any content, holds any content. Use it for anything text-heavy (alerts, sidebars, popovers).
   - *Clear* is permanently more transparent and not adaptive. Use it only when **all three** hold: it sits over media-rich content; a dimming layer won't harm that content; and the symbols/labels on it are bold and bright. Over bright content, add a dark dimming layer (~35%); localised dimming on small elements preserves more of the media's vibrancy.
5. **Tint with intent.** Tinting generates a range of tones mapped to the brightness behind, like stained glass. Use it for the primary action or meaningful status only. Tinting everything makes nothing stand out. A solid opaque fill breaks the glass character; use the built-in tint instead. Put broad brand colour in the content layer, where it scrolls under the glass and gets picked up dynamically.
6. **Colourful content → monochrome controls.** If content is colourful, keep bar labels monochrome or pick an accent with strong differentiation; make sure the resting state (top of scroll) is legible.
7. **Avoid content–glass intersections in steady states** (e.g. at launch): reposition or scale content so it doesn't sit awkwardly under controls.
8. **Remove old bar decoration.** Custom bar backgrounds, borders and tints interfere with the system effects. Express hierarchy through grouping and layout instead.
9. **Provide light and dark variants of custom colours even in a single-appearance app**, because glass adapts between them.

## Material as meaning

- **Modal tasks** that interrupt the flow: glass plus a dimming layer to focus attention.
- **Parallel tasks**: glass alone separates without breaking flow.
- When focus deepens (dragging a sheet up), the material becomes more opaque and grows slightly.
- **Surfaces come from their source:** menus pop out of the control that opened them; action sheets and confirmation dialogs originate from the tapped element; sheets can zoom out of a toolbar button. Keep that spatial relationship.

## Scroll edge effects

They replace hard dividers with a subtle dissolve where content meets floating UI. They're functional, so only apply them where floating UI actually exists.

- **Soft** (default on iOS/iPadOS): gradually dissolves content under glass; switches to subtle dimming when dark content scrolls under.
- **Hard**: a uniform, more opaque edge for dense UIs, background-less controls, or pinned headers (mostly macOS).
- One style per view, never stacked. In split views, keep the heights of each pane's effect consistent.
- Scroll views apply it automatically when pinned controls overlap them.

## Shape and concentricity

- Three shape types: **fixed** (constant radius), **capsule** (radius = half the height, inherently concentric — ideal for touch), and **concentric** (parent radius − padding).
- Nested containers must be concentric; watch for pinched or flared corners.
- Near the iPhone screen edge, use a capsule with extra margin; on iPad/Mac, use a concentric shape aligned to the window edge.
- For components used both nested and standalone, use a concentric shape with a fallback radius.
- Optical balance beats mathematical centring where they disagree.

## SwiftUI toolkit

```swift
// Buttons (capsule is now the default bordered shape)
Button("Done") { }.buttonStyle(.glassProminent)   // ONE primary action per bar, trailing side
Button { } label: { Image(systemName: "plus") }.buttonStyle(.glass)

// Custom glass
view.glassEffect()                                  // capsule by default
view.glassEffect(in: .rect(cornerRadius: 16))
view.glassEffect(.regular.tint(.green))             // tint must carry meaning
view.glassEffect(.regular.interactive())            // custom controls: scales, bounces, shimmers on touch (iOS)

// Group nearby glass: glass can't sample other glass, so elements in separate
// containers render inconsistently. Grouping also enables blending/morphing.
GlassEffectContainer(spacing: 16) { HStack { a.glassEffect(); b.glassEffect() } }

// Morph glass elements into/out of each other
@Namespace var ns
view.glassEffect().glassEffectID("badge", in: ns)

// Concentric background shape that matches its container
.background(.blue.opacity(0.2), in: .rect(corner: .containerConcentric))

// Content extending under the floating sidebar / edges
heroImage.backgroundExtensionEffect()

// Scroll edge effect style
.scrollEdgeEffectStyle(.hard, for: .top)
```

Bars and navigation (iOS 26+, verify each):

| Need | API |
|---|---|
| Dedicated search tab | `Tab(role: .search)` + `.searchable(text:)` on the `TabView` |
| Tab bar collapses on scroll | `.tabBarMinimizeBehavior(.onScrollDown)` |
| Persistent accessory above the tab bar (mini player, active workout) | `.tabViewBottomAccessory { }`, read `@Environment(\.tabViewBottomAccessoryPlacement)` to adapt when inline |
| Distinct trailing tab (iOS 27) | `Tab(role: .prominent)` |
| Split toolbar groups | `ToolbarSpacer(.fixed)`, `ToolbarSpacer(.flexible, placement: .bottomBar)` |
| Item standing alone (avatar) | `.sharedBackgroundVisibility(.hidden)` |
| Badge on a toolbar item | `.badge(_:)` |
| Search in bottom toolbar / minimised search | `DefaultToolbarItem(kind: .search, placement: .bottomBar)`, `.searchToolbarBehavior(.minimize)` |
| Dialog morphing from its button | attach `.confirmationDialog` to the toolbar button |
| Sheet zooming out of a button | `.matchedTransitionSource(id:in:)` + `.navigationTransition(.zoom(sourceID:in:))` |
| Partial sheets (inset glass by default) | `.presentationDetents([.medium, .large])`; remove custom `presentationBackground` so system glass shows |
| Toolbar priority when space is tight (iOS 27) | `.visibilityPriority(.high)`, `ToolbarOverflowMenu`, `.topBarPinnedTrailing` |
| Nav bar minimises on scroll (iOS 27) | `.toolbarMinimizeBehavior(.onScrollDown, for: .navigationBar)` |

## Review checklist

- [ ] No glass in the content layer; no glass on glass
- [ ] Regular and clear never mixed; clear only when all three conditions hold
- [ ] At most one tinted/prominent control per bar
- [ ] Nearby glass grouped in `GlassEffectContainer`
- [ ] Old bar backgrounds/borders removed; scroll edge effect used instead
- [ ] Menus, sheets and dialogs originate from their source control
- [ ] Concentric shapes; no pinched or flared corners
- [ ] Legible at rest (top of scroll) in light, dark, Increase Contrast, Reduce Transparency, and both ends of the iOS 27 glass slider
- [ ] `#available` gating with a non-glass fallback for older OS versions
