# Structure and components

Sources (paraphrased): HIG `tab-bars.md`, `toolbars.md`, `feedback.md`, `onboarding.md`, `layout.md`; WWDC25 "Design foundations from idea to interface" (359), "Get to know the new design system" (356), "Build a SwiftUI app with the new design" (323); WWDC26 "Communicate your brand identity on iOS" (251), "What's new in SwiftUI" (269). Liquid Glass specifics are in `liquid-glass.md`.

## Information architecture first

Before any screen:

1. List every feature, workflow and nice-to-have without judging them.
2. Imagine when, where and how different people use the app, and what gets in their way.
3. Remove the non-essential, rename the unclear, group what belongs together.
4. Decide for each item: **navigation destination** (tab), **screen-level action** (toolbar), or **content** (in the view).

If you can't say what's essential, the interface can't express it. Expect several iterations before navigation feels predictable.

## Tab bars

- For **navigation between top-level sections only**, never for actions (put a checkout or "start workout" action with the content it belongs to).
- Few tabs; merge sections that overlap. Each tab is a decision people have to make.
- Always visible across sections (except under modals). Never disable or hide a tab; if it's empty, explain why inside it.
- Single-word labels and familiar SF Symbols (filled variants) so people know what's there without tapping.
- Badges only for critical information.
- Avoid overflow ("More") tabs.
- iOS: floats on glass at the bottom; can minimise on scroll; can carry a **bottom accessory** for persistent features (e.g. a mini player or an active-session bar); can have a dedicated **search tab** at the trailing end; iOS 27 adds a **prominent** trailing tab role.
- iPad: top tab bar that can convert to a sidebar (`.sidebarAdaptable`); let people customise tabs (default ≤ 5).
- Colourful content → monochrome tab labels.

## Toolbars

- Contain the **title**, **navigation** (back, search) and **actions** for the current view.
- **Title**: names the screen (never the app name or a brand line), under ~15 characters; large titles on iOS collapse when scrolling.
- Standard Back and Close buttons with standard symbols (no "Back"/"Close" text).
- **Symbols over text**, except actions without a clear symbol (Edit, Select). System symbols without borders (no outlined circles); the group provides the container.
- **One prominent primary action** (Done, Save) on the trailing side.
- **Group by function and frequency**, at most about three groups; navigation and critical actions in their own familiar groups; **never put a text button next to a symbol button in the same group** (it reads as one button) — separate them with a fixed spacer.
- Crowded? Remove items, then move secondary actions into a More menu. Let the system manage overflow on iPad/Mac.
- No custom bar backgrounds or tints; use the content layer for colour and scroll edge effects for separation. Custom components in bars need concentric corners.
- Contextually hiding bars for focus is fine if it's easy to bring them back.
- watchOS: buttons in the top corners or along the bottom (stay visible over scrolling content), or a scroll-revealed `primaryAction` for important but secondary functions.

## Sheets, menus and dialogs

- Partial-height sheets are inset glass by default; don't override the background.
- Sheets, menus, action sheets and confirmation dialogs should **originate from the control** that triggered them (attach them to that control, or use a zoom transition).
- **Context menus** are an underused standard: icons, sections with headers, submenus — use them before building custom pop-ups.
- Alerts only for critical, ideally actionable information; overuse kills their impact.
- iOS 27: `alert(_:item:)` and `confirmationDialog(_:item:)` driven by optional items.

## Custom components: when it's worth it

Custom components are expensive to build and maintain. Spend that budget only where it makes the content stand out (e.g. Moonlitt's lunar calendar). Even then, keep native sizing, placement, behaviour, glass backing, primary dismiss actions and concentric edges. Audit functional elements that could be standard — utilitarian custom versions make apps look dated.

## Feedback

- Match the delivery to the significance: passive status integrated near what it describes; interruptions only for possible data loss or critical issues.
- Warn before **unexpected, irreversible** data loss — not when loss is the expected result (deleting a file).
- Confirm significant completions (payments, saves of real consequence); people expect success, so mainly tell them about failure.
- Explain when something can't be done, and why.
- Make all feedback accessible: combine colour, text, sound and haptics.
- watchOS: no indeterminate spinners; say you'll notify them.

## Onboarding and first run

- Ideally the app teaches itself by being used. If onboarding is needed: fast, fun, optional, and interactive (let people do the thing safely).
- Prefer **contextual tips** (TipKit) near the relevant UI over a long upfront tour.
- Don't teach the system or device; don't show licences; postpone non-essential setup (sensible defaults).
- Ask for permission where its value is obvious — during onboarding if the app can't work without it, otherwise at first use of the feature. Explain why.
- Let people experience value before asking for ratings or purchases.
- No branded launch screens; a brief splash only if it communicates something at a glance.

## Lists, reordering, swipes (iOS 27 additions)

`reorderable()` on a `ForEach` plus `reorderContainer(for:)` on the container works on all platforms, including watchOS; swipe actions now work on any view (`swipeActionsContainer()` coordinates them in lazy stacks).

## Questions to ask of every screen

- Where am I, what can I do, where can I go next?
- Is this a destination (tab), a screen action (toolbar) or content?
- Can someone understand each label and icon without tapping it?
- What happens with longer text, another language, the largest text size?
- Is the most important thing the first thing the eye lands on?
- Does it still work in dark mode and with contrast settings?
