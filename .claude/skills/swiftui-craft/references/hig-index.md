# Sources index — what to fetch, and when

## HIG pages

Base URL: `https://developer.apple.com/design/human-interface-guidelines/`
Append `<slug>.md` for clean Markdown, e.g. `.../materials.md`. Fetch with a web-fetch tool or `scripts/fetch_hig.sh <slug>...` (caches to `.hig-cache/` — don't commit it; the content is Apple's).

Slugs verified December 2026. If one 404s, fetch the index (`human-interface-guidelines.md`) and the section pages (`foundations.md`, `patterns.md`, `components.md`, `inputs.md`, `technologies.md`).

| Topic | Slugs |
|---|---|
| Principles | `design-principles`, `getting-started` |
| Foundations | `accessibility`, `app-icons`, `branding`, `color`, `dark-mode`, `icons`, `layout`, `materials`, `motion`, `sf-symbols`, `typography`, `right-to-left`, `privacy`, `inclusion`, `voiceover` |
| Patterns | `onboarding`, `launching`, `loading`, `feedback`, `modality`, `charting-data`, `entering-data`, `undo-and-redo`, `managing-notifications`, `offering-help`, `ratings-and-reviews`, `workouts`, `going-full-screen`, `playing-haptics`, `playing-audio`, `searching` |
| Components | `tab-bars`, `toolbars`, `sidebars`, `sheets`, `alerts`, `action-sheets`, `buttons`, `menus`, `lists-and-tables`, `charts`, `gauges`, `progress-indicators`, `pickers`, `sliders`, `steppers`, `toggles`, `segmented-controls`, `text-fields`, `search-fields`, `scroll-views`, `widgets`, `live-activities`, `complications`, `notifications`, `controls` |
| Inputs | `gestures`, `digital-crown`, `action-button`, `keyboards` |
| Platforms | `designing-for-ios`, `designing-for-ipados`, `designing-for-watchos` |
| watchOS | `designing-for-watchos`, `workouts`, `digital-crown`, `always-on`, `complications`, `watch-faces`, `widgets`, `action-button` |

## WWDC sessions behind this skill

Video pages (with transcripts): `https://developer.apple.com/videos/play/<event>/<id>/`

| Event / id | Title | Used in |
|---|---|---|
| wwdc2026/250 | Principles of great design | principles |
| wwdc2026/251 | Communicate your brand identity on iOS | brand-and-icon, components |
| wwdc2026/290 | Craft clear names for features and labels in your app | words |
| wwdc2026/227 | Create UI prototypes using agents in Xcode | critique |
| wwdc2026/220 | Refine accessibility for custom controls | accessibility |
| wwdc2026/322 | Compose advanced graphics effects with SwiftUI | effects |
| wwdc2026/269 | What's new in SwiftUI | liquid-glass, components |
| wwdc2025/219 | Meet Liquid Glass | liquid-glass |
| wwdc2025/356 | Get to know the new design system | liquid-glass, visual-system |
| wwdc2025/359 | Design foundations from idea to interface | components, visual-system |
| wwdc2025/323 | Build a SwiftUI app with the new design | liquid-glass |
| wwdc2025/220 | Say hello to the new look of app icons | brand-and-icon |
| wwdc2025/361 | Create icons with Icon Composer | brand-and-icon |
| wwdc2025/337 | What's new in SF Symbols 7 | motion |
| wwdc2025/404 | Make a big impact with small writing changes | words |
| wwdc2025/334 | What's new in watchOS 26 | watchos, system-surfaces |
| wwdc2024/10151 | Create custom visual effects with SwiftUI | effects |
| wwdc2024/10145 | Enhance your UI animations and transitions | motion |
| wwdc2023/10158 | Animate with springs | motion |
| wwdc2023/10157 | Wind your way through advanced animations in SwiftUI | motion |

Worth watching for more depth: wwdc2025/316 (Principles of inclusive app design), wwdc2025/208 (Elevate the design of your iPad app), wwdc2026/292 (Design intuitive search experiences), wwdc2026/321 (lazy stacks and scrolling), wwdc2026/223 and wwdc2025/216 (Live Activities), wwdc2026/277 and wwdc2025/278 (widgets), wwdc2025/313 (Swift Charts).

## Other Apple design resources

- What's new in design: https://developer.apple.com/design/whats-new/
- Design resources (Figma/Sketch kits, icon templates, Dynamic Type tables, Live Activity templates): https://developer.apple.com/design/resources/
- Icon Composer: https://developer.apple.com/icon-composer/
- SF Symbols app: https://developer.apple.com/sf-symbols/
- Fonts (SF Pro, SF Compact, SF Mono, New York): https://developer.apple.com/fonts/
- All design videos: https://developer.apple.com/videos/design/
- Apple Design Awards: https://developer.apple.com/design/awards/
- App Store marketing guidelines: https://developer.apple.com/app-store/marketing/guidelines/
