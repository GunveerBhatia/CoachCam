# Charts and data visualisation

Sources (paraphrased): HIG `charting-data.md`, `charts.md`; WWDC26 "Principles of great design" (250). The 2026 Visuals and Graphics award went to an app whose full-screen, custom-animated charts are its identity — charts can be the centrepiece.

## When to chart

Chart when you want people to **learn something** from data: a trend, the current state of a changing quantity, or a comparison. If people just need values, a searchable, sortable list is better.

## Design

- **Simple first**; let people opt into more detail (levels of detail, subsets, progressively more capable versions).
- **Common chart types** (bar, line, point) unless a novel form is essential; if novel, teach it (Activity animates each ring to explain it).
- **Lead with the takeaway**: a title or headline summary ("PR on bench press this week") so people get it at a glance — also vital for VoiceOver users.
- Look at the data at macro (totals, averages), mid (useful subsets) and micro (individual points) levels to find what to highlight.
- **Size to purpose**: small for glanceable previews, large enough for interaction and labels when exploring.
- **Consistency**: similar charts share type and style; the same dataset keeps type, colours and annotations across views (small trend card → full chart).

## Marks and axes

- Bars: compare categories or sums per period (e.g. volume per session). Lines: change over time and trend. Points: individual values, outliers, relationships. Combine line + points to show the trend and the sessions.
- **Fixed axis range** when min/max are meaningful (0–100%); **dynamic** when values vary widely.
- Bars usually start at zero; for metrics far from zero (e.g. heart rate, or a 1RM trend), a non-zero lower bound shows meaningful differences.
- Familiar tick sequences (0, 5, 10…), and grid density tuned to the task — fewer, lighter lines when people can inspect points.
- Data is the most prominent layer; axes and labels support it.
- Compact widths: maximise plot width, short axis labels, units in the title, consider a trailing y-axis to keep a clean leading edge.

## Interaction

- Interaction is optional; never required to reveal critical information.
- Make the whole plot area the hit target for scrubbing (marks are too small).
- Predictable keyboard/Switch Control navigation (e.g. along the x-axis, or by subset for large data).
- Animate changes, but also announce them for VoiceOver and people with animations off.
- Align the chart's leading edge with surrounding content.
- watchOS: glanceable charts, no complex interaction; put exploration on iPhone.

## Colour

Never colour alone (combine with shape, e.g. different point symbols); separate adjacent colour segments with gaps; let people customise series colours where it helps.

Accessibility for charts is covered in `accessibility.md`.
