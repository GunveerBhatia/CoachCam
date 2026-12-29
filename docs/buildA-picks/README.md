# Build A: which frame it picks, before and after

Made by running the real `ShotFinder` (build 53's and Build A's) on each photo's small greyscale
version with hand-drawn subject and face boxes (`CoachCamTests/Fixtures/photos`). Real phones
see more (Vision's own boxes, live light); only a phone proves it.

Red box = build 53's first pick, thick yellow = Build A's first pick, thin yellow = Build A's
other options; then build 53's crop and Build A's crop.

## Unposed, cluttered photos (`messy-*.jpg`)
Nine real photos nobody framed carefully: an office, a desk full of gear, a lunch table, a baby
with cake, two people at a pizza table. Whole view first: 4 of 9 (the baby, the two people
close to the camera, the lunch table and the living room).

## The photos as they were taken (`before-after-*.jpg`)
Each photo treated as the camera's whole 0.5× view. Whole view first: 12 of 25. These were
framed by a photographer, so their whole view is often already the photo.

## Hurried views (`hurried-*.jpg`)
Each framed photo placed inside a wider view, as a quick hand-held 0.5× view would see it: the
photo fills 65% of it, off-centre, and the rest is more of the same place mirrored from the
photo's edges. The mirroring makes odd scenes (doubled people and dogs); read these as a stress
test, not as photos. Whole view first: 19 of 136 over all 34 photos (≤ 15% is a unit test).

## Rules behind the picks (owner's notes on the earlier sheets)
- The whole view has to beat the best framed shot by 0.1 to come first.
- A frame that cuts off part of a thing that would fit is never first.
- Never a cut face (with a margin around it).
- Someone close to the camera facing it is the subject; two such people stay together; a
  portrait is judged by face size (head and shoulders to the waist), with no reward for
  stepping back into the clutter.
- A close-up of food, flowers or a cake (fine detail) may come first when it's better by 0.05;
  a close-up of a dog, a bed or a sofa needs 0.12. The strongest close-up is always offered.
- A frame about something other than the main thing needs to be 0.08 better.
- A close-up comes first only if it holds the middle of its subject (the cake, not the
  topper), and a close-up wants a longer lens than 0.7×. Food on a plate may be cropped by a
  close-up of the plate.
- A person with no visible face is never framed as a strip of their side.
- A small figure is never blown up past 2× for the first pick; a wide place with only small
  figures in it (the beach full of kites) shows the place.
- Light sources are never the subject. The eye line sits in the upper part of a portrait.

Photos: COCO 2017 validation set, original photos on Flickr, licences below. These sheets are
adaptations shared under the same licences.

## Unposed photos
| Photo | Build 53 first pick | Build A first pick | Why it won | Source |
|---|---|---|---|---|
| baby_cake | detail 2× (0.40) | subject 0.7× (0.85) | cut 0.31, fill 0.84, lines | [photo](http://farm9.staticflickr.com/8030/8037209348_6491cf571e_z.jpg), CC BY 2.0 |
| cake_cut | light 2× (0.66) | subject 1× (0.54) | cut 0.42, cuts object, fill 1.00, lines, tone, layers | [photo](http://farm3.staticflickr.com/2728/4421878446_e5505c825a_z.jpg), CC BY-SA 2.0 |
| control_room | subject 1× (0.94) | subject 1.4× (1.00) | cut 0.31, eyes low, fill 0.48, lines, tone, layers | [photo](http://farm4.staticflickr.com/3179/2986591710_d76622fdf0_z.jpg), CC BY 2.0 |
| gear_desk | light 2× (0.72) | subject 1× (0.76) | fill 0.60, lines, tone, layers | [photo](http://farm3.staticflickr.com/2797/4256603007_6fbbea22de_z.jpg), CC BY 2.0 |
| lunch | light 2× (0.71) | wide 0.5× (0.81) | fill 0.31, setting, lines, tone, layers | [photo](http://farm4.staticflickr.com/3372/3178812639_f6e31bec0b_z.jpg), CC BY 2.0 |
| office | subject 4× (0.67) | subject 1.4× (0.74) | cut 0.32, eyes low, cuts object, fill 0.45, lines, tone, layers | [photo](http://farm7.staticflickr.com/6144/5987177856_785814a990_z.jpg), CC BY 2.0 |
| tv_room | subject 1× (0.69) | wide 0.5× (0.88) | fill 0.24, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2585/3704586407_21804c6219_z.jpg), CC BY-SA 2.0 |
| two_men | light 2× (0.68) | wide 0.5× (0.93) | fill 0.53, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2710/4252543190_2e6b88828f_z.jpg), CC BY 2.0 |
| workroom | detail 4× (0.59) | subject 0.7× (0.77) | fill 0.17, setting, lines, tone, layers | [photo](http://farm7.staticflickr.com/6167/6180130159_ae0bf83d72_z.jpg), CC BY 2.0 |

## Framed photos
| Photo | Build 53 first pick | Build A first pick | Why it won | Source |
|---|---|---|---|---|
| beach | subject 2× (0.94) | wide 0.5× (0.89) | fill 0.01, setting, layers | [photo](http://farm4.staticflickr.com/3035/2385648150_d58d525cbe_z.jpg), CC BY 2.0 |
| bed | light 2× (0.73) | wide 0.5× (0.81) | fill 0.46, setting, lines, tone, layers | [photo](http://farm4.staticflickr.com/3772/9124536029_b9eaf76c3e_z.jpg), CC BY 2.0 |
| bed2 | light 2× (0.80) | wide 0.5× (0.72) | cut by the view, fill 0.26, setting, lines, tone, layers | [photo](http://farm1.staticflickr.com/224/474446555_8c2af75370_z.jpg), CC BY 2.0 |
| bench | wide 1× (0.40) | wide 0.5× (0.96) | fill 0.27, with object, whole body, lines | [photo](http://farm5.staticflickr.com/4057/4551440072_6100545cec_z.jpg), CC BY 2.0 |
| bike | subject 1× (0.74) | subject 1× (0.71) | cut by the view, fill 0.48, setting, lines, tone, layers | [photo](http://farm4.staticflickr.com/3412/3308735477_1db07df522_z.jpg), CC BY 2.0 |
| breakfast | detail 2× (0.70) | detail 1.4× (0.60) | texture 23, fill 1.00, lines | [photo](http://farm3.staticflickr.com/2813/8751013631_0001c7d99c_z.jpg), CC BY 2.0 |
| cake | detail 1× (0.72) | detail 1.4× (0.65) | texture 17, fill 1.00, lines, layers | [photo](http://farm6.staticflickr.com/5327/8834178988_33ecf210db_z.jpg), CC BY 2.0 |
| cat | subject 1× (0.96) | subject 1.4× (1.00) | fill 0.38, setting, lines, tone, layers | [photo](http://farm9.staticflickr.com/8068/8152724397_82f0c4fc97_z.jpg), CC BY-SA 2.0 |
| child | light 2× (0.80) | wide 0.5× (1.03) | fill 0.32, with object, whole body, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2766/4064852845_9f88b567a8_z.jpg), CC BY-SA 2.0 |
| desk | detail 2× (0.70) | wide 0.5× (0.80) | fill 0.40, setting, lines, tone, layers | [photo](http://farm2.staticflickr.com/1052/1338060761_ababfaeb9b_z.jpg), CC BY-SA 2.0 |
| dog | light 2× (0.60) | wide 0.5× (0.82) | fill 0.52, stray person at edge, setting, lines, tone | [photo](http://farm1.staticflickr.com/92/260183330_494bd996d8_z.jpg), CC BY 2.0 |
| elderly | subject 1× (0.87) | subject 1× (0.96) | fill 0.31, setting, lines | [photo](http://farm4.staticflickr.com/3300/3512771461_b79b84be7d_z.jpg), CC BY 2.0 |
| family | subject 4× (0.82) | wide 0.5× (1.01) | fill 0.14, with object, setting, lines, tone, layers | [photo](http://farm4.staticflickr.com/3712/9631334222_f91803a60d_z.jpg), CC BY-SA 2.0 |
| food | detail 1× (0.66) | wide 0.5× (0.76) | cut by the view, fill 0.54, setting, lines, tone | [photo](http://farm6.staticflickr.com/5021/5560942229_40538af5b5_z.jpg), CC BY 2.0 |
| kitchen | subject 1× (0.87) | subject 1× (0.89) | cut 0.39, eyes low, fill 0.78, lines, tone, layers | [photo](http://farm4.staticflickr.com/3422/3941022247_9b39c55b5a_z.jpg), CC BY-SA 2.0 |
| livingroom | light 2× (0.70) | wide 0.5× (0.76) | fill 0.35, setting, tone, layers | [photo](http://farm9.staticflickr.com/8321/7918999676_9a3971bdcf_z.jpg), CC BY 2.0 |
| man | detail 1× (0.73) | subject 1.4× (0.89) | cut 0.35, fill 0.80, lines, tone, layers | [photo](http://farm3.staticflickr.com/2021/2521020235_f252d7108f_z.jpg), CC BY 2.0 |
| market | subject 4× (0.81) | subject 0.7× (0.95) | fill 0.41, whole body, setting, lines, tone | [photo](http://farm9.staticflickr.com/8327/8395092894_bc8081f393_z.jpg), CC BY-SA 2.0 |
| messyroom | light 2× (0.74) | wide 0.5× (0.68) | cut by the view, cut by the view, fill 0.30, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2692/4164666887_536163f782_z.jpg), CC BY 2.0 |
| mountain | wide 1× (0.87) | wide 0.5× (0.78) | setting, lines, layers | [photo](http://farm2.staticflickr.com/1169/541175475_cf575c83ba_z.jpg), CC BY-SA 2.0 |
| night | subject 2× (0.78) | subject 0.7× (0.64) | cut by the view, fill 0.16, setting, tone, layers | [photo](http://farm9.staticflickr.com/8040/7887562382_bbb9908900_z.jpg), CC BY-SA 2.0 |
| nightstreet | detail 2× (0.60) | subject 0.7× (0.81) | fill 0.40, setting, lines | [photo](http://farm9.staticflickr.com/8046/8140155314_abf7a6c841_z.jpg), CC BY 2.0 |
| pizza | subject 4× (0.80) | subject 1.4× (1.02) | cut 0.31, fill 0.92, lines, tone, layers | [photo](http://farm5.staticflickr.com/4096/5050400852_d12877ae4a_z.jpg), CC BY 2.0 |
| skate | subject 4× (0.95) | subject 1× (1.09) | fill 0.63, whole body, setting, lines, tone, layers | [photo](http://farm9.staticflickr.com/8029/7920294234_223ebd5544_z.jpg), CC BY-SA 2.0 |
| woman | subject 1× (0.85) | subject 1× (0.91) | cut 0.30, eyes low, fill 0.51, lines, tone, layers | [photo](http://farm7.staticflickr.com/6109/6283843124_f4091ce78a_z.jpg), CC BY-SA 2.0 |
