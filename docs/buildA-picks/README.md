# Build A: which frame it picks, before and after

Each row: the photo treated as the camera's 0.5× view (red box = build 53's first pick,
thick yellow = Build A's first pick, thin yellow = Build A's other options), then build 53's
crop, then Build A's crop. Made by running the real `ShotFinder` (old and new) on the photo's
small greyscale version with hand-drawn subject boxes (`CoachCamTests/Fixtures/photos`).
Real phones see more (Vision's own boxes, live light); only a phone proves it.

Photos: COCO 2017 validation set, original photos on Flickr, licences below. These sheets are
adaptations shared under the same licences.

| Photo | Build 53 first pick | Build A first pick | Why it won | Source |
|---|---|---|---|---|
| beach | subject 2× (0.94) | subject 1.4× (1.00) | fill 0.08, whole body, setting, lines, layers | [photo](http://farm4.staticflickr.com/3035/2385648150_d58d525cbe_z.jpg), CC BY 2.0 |
| bed | light 2× (0.73) | wide 0.5× (0.79) | fill 0.46, setting, lines, tone, layers | [photo](http://farm4.staticflickr.com/3772/9124536029_b9eaf76c3e_z.jpg), CC BY 2.0 |
| bed2 | light 2× (0.80) | wide 0.5× (0.72) | fill 0.26, setting, lines, tone, layers | [photo](http://farm1.staticflickr.com/224/474446555_8c2af75370_z.jpg), CC BY 2.0 |
| bench | wide 1× (0.40) | wide 0.5× (0.91) | fill 0.27, with object, whole body, lines | [photo](http://farm5.staticflickr.com/4057/4551440072_6100545cec_z.jpg), CC BY 2.0 |
| bike | subject 1× (0.74) | subject 1× (0.79) | fill 0.28, setting, lines, tone | [photo](http://farm4.staticflickr.com/3412/3308735477_1db07df522_z.jpg), CC BY 2.0 |
| breakfast | detail 1× (0.69) | subject 1× (0.74) | fill 0.20, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2813/8751013631_0001c7d99c_z.jpg), CC BY 2.0 |
| cake | detail 1× (0.72) | wide 0.5× (0.62) | fills the frame, fill 0.83, lines, tone, layers | [photo](http://farm6.staticflickr.com/5327/8834178988_33ecf210db_z.jpg), CC BY 2.0 |
| cat | subject 1× (0.96) | subject 1.4× (0.94) | fill 0.38, setting, lines, tone, layers | [photo](http://farm9.staticflickr.com/8068/8152724397_82f0c4fc97_z.jpg), CC BY-SA 2.0 |
| child | light 2× (0.80) | wide 0.5× (0.98) | fill 0.32, with object, whole body, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2766/4064852845_9f88b567a8_z.jpg), CC BY-SA 2.0 |
| desk | detail 2× (0.70) | wide 0.5× (0.78) | fill 0.40, setting, lines, tone, layers | [photo](http://farm2.staticflickr.com/1052/1338060761_ababfaeb9b_z.jpg), CC BY-SA 2.0 |
| dog | light 2× (0.60) | wide 0.5× (0.71) | fill 0.52, stray person at edge, setting, lines, tone | [photo](http://farm1.staticflickr.com/92/260183330_494bd996d8_z.jpg), CC BY 2.0 |
| elderly | subject 1× (0.87) | subject 1× (1.00) | fill 0.31, whole body, setting, lines | [photo](http://farm4.staticflickr.com/3300/3512771461_b79b84be7d_z.jpg), CC BY 2.0 |
| family | subject 4× (0.82) | wide 0.5× (1.07) | fill 0.14, with object, whole body, setting, lines, tone, layers | [photo](http://farm4.staticflickr.com/3712/9631334222_f91803a60d_z.jpg), CC BY-SA 2.0 |
| food | detail 1× (0.66) | wide 0.5× (0.74) | fill 0.54, setting, lines, tone | [photo](http://farm6.staticflickr.com/5021/5560942229_40538af5b5_z.jpg), CC BY 2.0 |
| kitchen | subject 1× (0.87) | subject 1.4× (0.87) | cut 0.26, fills the frame, fill 0.69, lines, tone, layers | [photo](http://farm4.staticflickr.com/3422/3941022247_9b39c55b5a_z.jpg), CC BY-SA 2.0 |
| livingroom | light 2× (0.70) | wide 0.5× (0.73) | fill 0.35, setting, tone, layers | [photo](http://farm9.staticflickr.com/8321/7918999676_9a3971bdcf_z.jpg), CC BY 2.0 |
| man | detail 1× (0.73) | wide 0.5× (1.02) | fill 0.42, with object, whole body, lines, tone, layers | [photo](http://farm3.staticflickr.com/2021/2521020235_f252d7108f_z.jpg), CC BY 2.0 |
| market | subject 4× (0.81) | wide 0.5× (0.98) | fill 0.21, whole body, setting, lines, tone | [photo](http://farm9.staticflickr.com/8327/8395092894_bc8081f393_z.jpg), CC BY-SA 2.0 |
| messyroom | light 2× (0.74) | wide 0.5× (0.79) | fill 0.30, setting, lines, tone, layers | [photo](http://farm3.staticflickr.com/2692/4164666887_536163f782_z.jpg), CC BY 2.0 |
| mountain | wide 1× (0.87) | wide 0.5× (0.78) | setting, lines, layers | [photo](http://farm2.staticflickr.com/1169/541175475_cf575c83ba_z.jpg), CC BY-SA 2.0 |
| night | subject 2× (0.78) | wide 0.5× (0.71) | fill 0.08, setting, lines, tone, layers | [photo](http://farm9.staticflickr.com/8040/7887562382_bbb9908900_z.jpg), CC BY-SA 2.0 |
| nightstreet | detail 2× (0.60) | wide 0.5× (0.78) | fill 0.21, setting, lines, layers | [photo](http://farm9.staticflickr.com/8046/8140155314_abf7a6c841_z.jpg), CC BY 2.0 |
| pizza | subject 4× (0.80) | subject 1.4× (0.87) | cut 0.31, fills the frame, fill 0.92, lines, tone, layers | [photo](http://farm5.staticflickr.com/4096/5050400852_d12877ae4a_z.jpg), CC BY 2.0 |
| skate | subject 4× (0.95) | wide 0.5× (1.04) | fill 0.16, with object, whole body, setting, lines, tone, layers | [photo](http://farm9.staticflickr.com/8029/7920294234_223ebd5544_z.jpg), CC BY-SA 2.0 |
| woman | subject 1× (0.85) | subject 1× (0.85) | cut 0.30, fill 0.51, lines, tone, layers | [photo](http://farm7.staticflickr.com/6109/6283843124_f4091ce78a_z.jpg), CC BY-SA 2.0 |
