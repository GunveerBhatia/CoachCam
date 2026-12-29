# Build A: which frame it picks, before and after

Made by running the real `ShotFinder` (build 53's and Build A's) on each photo's small greyscale
version with hand-drawn subject and face boxes (`CoachCamTests/Fixtures/photos`). Real phones
see more (Vision's own boxes, live light); only a phone proves it.

## The photos as they were taken (`before-after-*.jpg`)
Each photo treated as the camera's whole 0.5× view. Red box = build 53's first pick, thick
yellow = Build A's first pick, thin yellow = Build A's other options; then build 53's crop and
Build A's crop. Whole view first: 13 of 25. These photos were already framed by a
photographer, so their whole view is a composed photo; that's why the next set exists.

## Hurried, unframed views (`hurried-*.jpg`)
Each photo placed inside a wider view the way a quick hand-held 0.5× view would see it: the
photo fills 65% of it, off-centre, and the rest is more of the same place, mirrored from the
photo's edges (it looks odd, but it's real clutter with nothing marked in it). Whole view first:
5 of 100 (the mountain ×4 and one more); every face whole; nothing that fits cut by accident.
Sheets show the top-left and bottom-right versions of each photo.

Rules behind the picks (owner's notes on the first sheets): the whole view has to beat the best
framed shot by 0.1 to come first; a close-up has to be clearly better (0.12) to come first and a
strong one is always offered; never a cut face (with a margin); the person facing the camera is
the subject; the main thing in the view is never "background" (half a bed is a cut bed); a
sliver of it along an edge counts as a cut; light sources are never the subject; eye line in the
upper part of a portrait. Face boxes for kitchen and the food items in breakfast were redrawn
to match the photos, so build 53's crops for those two differ from the first sheets.

Photos: COCO 2017 validation set, original photos on Flickr, licences below. These sheets are
adaptations shared under the same licences.

| Photo | Build 53 first pick | Build A first pick | Why it won | Source |
|---|---|---|---|---|
| beach | subject 2× (0.94) | subject 1.4× (1.00) | fill 0.08, whole body, setting, lines, layers | [photo](http://farm4.staticflickr.com/3035/2385648150_d58d525cbe_z.jpg), CC BY 2.0 |
| bed | light 2× (0.73) | wide 0.5× (0.76) | fill 0.46, setting, lines, tone, layers | [photo](http://farm4.staticflickr.com/3772/9124536029_b9eaf76c3e_z.jpg), CC BY 2.0 |
| bed2 | light 2× (0.80) | wide 0.5× (0.69) | fill 0.26, setting, lines, tone, layers | [photo](http://farm1.staticflickr.com/224/474446555_8c2af75370_z.jpg), CC BY 2.0 |
| bench | wide 1× (0.40) | wide 0.5× (0.91) | fill 0.27, with object, whole body, lines | [photo](http://farm5.staticflickr.com/4057/4551440072_6100545cec_z.jpg), CC BY 2.0 |
| bike | subject 1× (0.74) | subject 1× (0.70) | cut by the view, fill 0.28, setting, lines, tone | [photo](http://farm4.staticflickr.com/3412/3308735477_1db07df522_z.jpg), CC BY 2.0 |
| breakfast | detail 2× (0.70) | detail 3× (0.60) | texture 28, fill 0.84, setting, lines, layers | [photo](http://farm3.staticflickr.com/2813/8751013631_0001c7d99c_z.jpg), CC BY 2.0 |
| cake | detail 1× (0.72) | wide 0.5× (0.65) | fills the frame, fill 0.83, lines, tone, layers | [photo](http://farm6.staticflickr.com/5327/8834178988_33ecf210db_z.jpg), CC BY 2.0 |
| cat | subject 1× (0.96) | subject 1.4× (0.94) | fill 0.38, setting, lines, tone, layers | [photo](http://farm9.staticflickr.com/8068/8152724397_82f0c4fc97_z.jpg), CC BY-SA 2.0 |
| child | light 2× (0.80) | wide 0.5× (0.98) | fill 0.32, with object, whole body, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2766/4064852845_9f88b567a8_z.jpg), CC BY-SA 2.0 |
| desk | detail 2× (0.70) | wide 0.5× (0.75) | fill 0.40, setting, lines, tone, layers | [photo](http://farm2.staticflickr.com/1052/1338060761_ababfaeb9b_z.jpg), CC BY-SA 2.0 |
| dog | light 2× (0.60) | wide 0.5× (0.76) | fill 0.52, stray person at edge, setting, lines, tone | [photo](http://farm1.staticflickr.com/92/260183330_494bd996d8_z.jpg), CC BY 2.0 |
| elderly | subject 1× (0.87) | subject 1× (1.00) | fill 0.31, whole body, setting, lines | [photo](http://farm4.staticflickr.com/3300/3512771461_b79b84be7d_z.jpg), CC BY 2.0 |
| family | subject 4× (0.82) | wide 0.5× (1.07) | fill 0.14, with object, whole body, setting, lines, tone, layers | [photo](http://farm4.staticflickr.com/3712/9631334222_f91803a60d_z.jpg), CC BY-SA 2.0 |
| food | detail 1× (0.66) | wide 0.5× (0.73) | fill 0.54, setting, lines, tone | [photo](http://farm6.staticflickr.com/5021/5560942229_40538af5b5_z.jpg), CC BY 2.0 |
| kitchen | subject 1× (0.87) | subject 1× (0.84) | cut 0.39, eyes low, fill 0.78, lines, tone, layers | [photo](http://farm4.staticflickr.com/3422/3941022247_9b39c55b5a_z.jpg), CC BY-SA 2.0 |
| livingroom | light 2× (0.70) | wide 0.5× (0.73) | fill 0.35, setting, tone, layers | [photo](http://farm9.staticflickr.com/8321/7918999676_9a3971bdcf_z.jpg), CC BY 2.0 |
| man | detail 1× (0.73) | wide 0.5× (0.99) | fill 0.42, with object, whole body, lines, tone, layers | [photo](http://farm3.staticflickr.com/2021/2521020235_f252d7108f_z.jpg), CC BY 2.0 |
| market | subject 4× (0.81) | subject 0.7× (0.94) | fill 0.41, whole body, setting, lines, tone | [photo](http://farm9.staticflickr.com/8327/8395092894_bc8081f393_z.jpg), CC BY-SA 2.0 |
| messyroom | light 2× (0.74) | wide 0.5× (0.67) | cut by the view, fill 0.30, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2692/4164666887_536163f782_z.jpg), CC BY 2.0 |
| mountain | wide 1× (0.87) | wide 0.5× (0.78) | setting, lines, layers | [photo](http://farm2.staticflickr.com/1169/541175475_cf575c83ba_z.jpg), CC BY-SA 2.0 |
| night | subject 2× (0.78) | subject 0.7× (0.59) | cut by the view, fill 0.16, setting, tone, layers | [photo](http://farm9.staticflickr.com/8040/7887562382_bbb9908900_z.jpg), CC BY-SA 2.0 |
| nightstreet | detail 2× (0.60) | subject 0.7× (0.77) | fill 0.40, setting, lines | [photo](http://farm9.staticflickr.com/8046/8140155314_abf7a6c841_z.jpg), CC BY 2.0 |
| pizza | subject 4× (0.80) | subject 1.4× (0.89) | cut 0.31, fills the frame, fill 0.92, lines, tone, layers | [photo](http://farm5.staticflickr.com/4096/5050400852_d12877ae4a_z.jpg), CC BY 2.0 |
| skate | subject 4× (0.95) | subject 1× (1.01) | fill 0.63, whole body, setting, lines, tone, layers | [photo](http://farm9.staticflickr.com/8029/7920294234_223ebd5544_z.jpg), CC BY-SA 2.0 |
| woman | subject 1× (0.85) | subject 1× (0.83) | cut 0.30, eyes low, fill 0.51, lines, tone, layers | [photo](http://farm7.staticflickr.com/6109/6283843124_f4091ce78a_z.jpg), CC BY-SA 2.0 |
