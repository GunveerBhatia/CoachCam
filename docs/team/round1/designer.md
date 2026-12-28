# Designer, round 1

## Top 3 concerns
1. **Hands-free looks like a mode, or a second shutter.** A's "Auto" pill brings back Auto/Guide; B's coral button fights the shutter. Change: a small hand icon top-left, no word. Off: outlined. On: filled, with a small ring on the shutter. VoiceOver: "Hands-free".
2. **Progress and lock are weak.** The mocks' bottom bar reads as a slider. Change: the outline itself fills clockwise (SPEC §4), draining gently on a miss. On lock it settles once. Give the white line a soft dark edge so it survives bright sky.
3. **Feedback will get noisy.** A flickering subject could buzz repeatedly. Change: success haptic only for a newly locked subject, never the same one again. Tick on shot swipe. Sounds for lock and shutter only.

## Challenge
**iOS developer:** cut the "sharper moment earlier" chip. It is a second decision right after the shutter and interrupts the photo flying into the thumbnail. Also hide lens chips behind one "1×" chip that expands on tap.

## Pick
**A, Clear Glass:** the photo stays the loudest thing, and vibe thumbnails show the result without reading. B looks like a story app; C's serif and props feel like a filter app.

## Changes to A
- Replace the "Auto" pill as above.
- Quicker motion than "soft, slow": frame glide about 0.35 s, bounce 0.15, retargets mid-flight; other controls bounce 0. Reduce Motion: fade.
- Glass only on floating buttons.
- Dots: 44 pt touch area; hidden when there is one shot.
- Vibes (Release 2): larger thumbnails cropped to the subject, so three looks are tellable apart.

## Open questions
- Hands-free: **off** for a new user. A camera that fires by itself is a surprise. Remember the choice.
- Flip stays. Hint: one line, "Hold still", just under the frame.
