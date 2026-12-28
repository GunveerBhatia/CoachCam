# Visual system: colour, typography, layout, tokens

Sources (paraphrased): HIG `color.md`, `typography.md`, `layout.md`, `accessibility.md`, `branding.md`; WWDC25 "Design foundations from idea to interface" (359), "Get to know the new design system" (356); WWDC26 "Communicate your brand identity on iOS" (251).

## Typography

**Sizes** (HIG):

| Platform | Default | Minimum |
|---|---|---|
| iOS / iPadOS | 17 pt | 11 pt |
| watchOS | 16 pt | 12 pt |

iOS text styles at the default (Large) size: Large Title 34, Title 1 28, Title 2 22, Title 3 20, Headline 17 semibold, Body 17, Callout 16, Subheadline 15, Footnote 13, Caption 1 12, Caption 2 11. Use the styles, not the numbers — they scale with Dynamic Type.

**System families**: SF Pro (iOS default), SF Compact (watchOS default; complications use SF Compact Rounded), SF Mono, rounded variants of SF Pro and Compact, and New York (serif, for reading and display). They're variable fonts with dynamic optical sizing, nine weights and SF widths (condensed to expanded). SF Symbols match the font's weights.

Rules:

- Avoid Ultralight, Thin and Light at text sizes; prefer Regular, Medium, Semibold, Bold. Thin custom fonts need larger sizes.
- **Minimise typefaces.** One system family plus, at most, one expressive face for titles or the hero number. Apple's own reference apps (e.g. Gentler Streak) build a distinctive feel using only system fonts by varying width and design.
- Hierarchy through weight, size and colour, kept intact at every text size.
- Use symbolic traits (bold, leading) to tweak styles; avoid tight leading for 3+ lines.
- **Custom fonts must support Dynamic Type and Bold Text** — you build and test that yourself: `Font.custom("Name", size: 17, relativeTo: .body)`. A good split is custom for headlines, system for body and captions.
- **Dynamic Type**: test the largest accessibility sizes; enlarge meaningful icons with text (SF Symbols do it for free); minimise truncation (wrap instead); switch side-by-side layouts to stacked and reduce columns at large sizes; keep primary elements on top. Not every element must grow equally — prioritise the content people came for.
- Changing numbers: `.monospacedDigit()`; rounded design (`.fontDesign(.rounded)`) suits friendly metrics.

## Colour

- **One meaning per colour**; never use the interactive tint for static text.
- Light, dark and increased-contrast variants for every custom colour. Prefer system colours (adjusted in 2025 for better hue differentiation with Liquid Glass) and semantic colours (label, secondaryLabel, systemBackground, grouped backgrounds) by purpose, never by appearance; don't hard-code their values.
- **Accent sparingly**: primary actions, selection, status (badges). Since iOS 26, move brand colour **out of solid bars and into the content layer**, where Liquid Glass picks it up dynamically.
- **Limited palette**: Apple's design-foundations session suggests a small palette (around four colours) and a small set of recurring shapes, with simple rules for combining them.
- Never rely on colour alone (add a shape, symbol or label); consider cultural meaning (red ≠ danger everywhere).
- Test in sunlight and dim light and on real devices; check text over images (add a subtle gradient or blur behind text on busy imagery).
- Wide colour (Display P3) for accents and charts; check gradients don't clip on sRGB.
- watchOS: background colour only when it communicates something; no long-lived full-screen colour (e.g. during workouts).

Contrast targets used by Accessibility Inspector (WCAG AA): **4.5:1** for text up to 17 pt; **3:1** for 18 pt+ or bold. If the default palette can't meet that, the Increase Contrast variant must.

## Layout

- **Orient instantly**: every screen answers *Where am I? What can I do? Where can I go next?*
- Order by importance in reading order (top, leading). Align to make scanning easy; indent to show subordination; group with space, containers or separators.
- **Progressive disclosure**: essentials first, more behind a clear control; the expanded view should feel like a continuation.
- Prefer **lists** for structured or text-heavy content (scannable, fit more); collections/grids for image-heavy sets with minimal text.
- **Differentiate controls from content** with Liquid Glass and scroll edge effects, not solid bar backgrounds. Full-screen backgrounds extend under bars; use `backgroundExtensionEffect()` when a sidebar would cover the image.
- **Adapt by size class, not device or orientation.** Keep functionality identical across size classes; show more of it when there's room (e.g. tab bar → sidebar). iOS 27 makes iPhone apps resizable — test with resizable previews.
- Respect safe areas and system margins; design for Dynamic Island, rotation and text-size changes. Test the smallest and largest layouts first.
- **Concentricity**: fixed, capsule and concentric shapes; nested radius = parent radius − padding (`.rect(corner: .containerConcentric)`); no pinched or flared corners.
- Hit targets: iOS default 44×44 pt (minimum 28×28); padding around bezelled elements ~12 pt, around unbezelled ~24 pt.
- watchOS: at most three glyph buttons or two text buttons in a row.

## Token starter

```swift
enum Space { static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32 }

extension Color {
    static let brandAccent = Color("Accent")     // asset: light, dark, light HC, dark HC
    static let positive    = Color("Positive")
}

extension View {
    /// Content-layer card (NOT glass). Concentric with its container.
    func cardSurface() -> some View {
        padding(Space.l)
            .background(.background.secondary, in: .rect(corner: .containerConcentric))
    }
}
```

## Appearance checks

Light, dark, Increase Contrast (both), Reduce Transparency, Bold Text, Smart Invert, and the largest Dynamic Type size, plus right-to-left and a long-string language (German) for layout.
