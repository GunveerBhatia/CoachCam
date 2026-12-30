# Test photos for picking the shot

Small greyscale versions (PGM, about 96 × 128) of freely licensed photos from the COCO 2017
validation set, each with hand-drawn subject boxes in `photo-boxes.json` that stand in for
what Vision reports (person, animal, object, face, or a scene). `PhotoPickTests` runs the real
`ShotFinder` on each one as if the photo were the camera's 0.5× view.

Only photos whose Flickr licence is CC BY 2.0, CC BY-SA 2.0 or "no known copyright
restrictions" were used. The greyscale copies are shared under the same licence as the photo.
No photos of the owner are stored in this repository.

| File | What it shows (COCO caption) | Source | Licence |
|---|---|---|---|
| `bed.pgm` | Two twin beds pushed together with white blankets and pillows on top of them. | http://farm4.staticflickr.com/3772/9124536029_b9eaf76c3e_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000068286.jpg) | CC BY 2.0 |
| `bed2.pgm` | a bed room with a neatly made bed | http://farm1.staticflickr.com/224/474446555_8c2af75370_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000464358.jpg) | CC BY 2.0 |
| `messyroom.pgm` | A messy room with door and bed and chair. | http://farm3.staticflickr.com/2692/4164666887_536163f782_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000039956.jpg) | CC BY 2.0 |
| `livingroom.pgm` | a couch in a living room with three pillows | http://farm9.staticflickr.com/8321/7918999676_9a3971bdcf_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000509824.jpg) | CC BY 2.0 |
| `breakfast.pgm` | A plate of food with meat, eggs and potatoes. | http://farm3.staticflickr.com/2813/8751013631_0001c7d99c_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000347335.jpg) | CC BY 2.0 |
| `pizza.pgm` | A beautiful woman sitting at a table with two pizzas. | http://farm5.staticflickr.com/4096/5050400852_d12877ae4a_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000336356.jpg) | CC BY 2.0 |
| `food.pgm` | Several plates of food are set on a table. | http://farm6.staticflickr.com/5021/5560942229_40538af5b5_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000062554.jpg) | CC BY 2.0 |
| `cake.pgm` | White flowers on a white decorative wedding cake. | http://farm6.staticflickr.com/5327/8834178988_33ecf210db_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000453040.jpg) | CC BY 2.0 |
| `woman.pgm` | Smiling lady standing by two bunches of bananas on a table. | http://farm7.staticflickr.com/6109/6283843124_f4091ce78a_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000008844.jpg) | CC BY-SA 2.0 |
| `man.pgm` | a man standing in front of the grill of a  hot dog stand. | http://farm3.staticflickr.com/2021/2521020235_f252d7108f_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000213255.jpg) | CC BY 2.0 |
| `child.pgm` | A white plate topped with a toy hot dog in a toy bun. | http://farm3.staticflickr.com/2766/4064852845_9f88b567a8_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000283268.jpg) | CC BY-SA 2.0 |
| `family.pgm` | a small cooler is on a wood table | http://farm4.staticflickr.com/3712/9631334222_f91803a60d_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000266768.jpg) | CC BY-SA 2.0 |
| `elderly.pgm` | A man standing in front of a mirror in a room. | http://farm4.staticflickr.com/3300/3512771461_b79b84be7d_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000229358.jpg) | CC BY 2.0 |
| `bench.pgm` | A person sitting on a bench in a park. | http://farm5.staticflickr.com/4057/4551440072_6100545cec_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000566436.jpg) | CC BY 2.0 |
| `nightstreet.pgm` | A transit bus riding through a city street at night. | http://farm9.staticflickr.com/8046/8140155314_abf7a6c841_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000176037.jpg) | CC BY 2.0 |
| `night.pgm` | A street at night is lit up by streetlights. | http://farm9.staticflickr.com/8040/7887562382_bbb9908900_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000423798.jpg) | CC BY-SA 2.0 |
| `mountain.pgm` | Cows lounge in a field with a mountain backdrop. | http://farm2.staticflickr.com/1169/541175475_cf575c83ba_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000332318.jpg) | CC BY-SA 2.0 |
| `beach.pgm` | A group of people flying kites at the beach | http://farm4.staticflickr.com/3035/2385648150_d58d525cbe_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000570756.jpg) | CC BY 2.0 |
| `dog.pgm` | A dog laying on grass near a flying disc. | http://farm1.staticflickr.com/92/260183330_494bd996d8_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000139872.jpg) | CC BY 2.0 |
| `cat.pgm` | A fat orange cat on a couch beside a TV remote | http://farm9.staticflickr.com/8068/8152724397_82f0c4fc97_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000271728.jpg) | CC BY-SA 2.0 |
| `bike.pgm` | A moped is parked next to bicycles on a sidewalk. | http://farm4.staticflickr.com/3412/3308735477_1db07df522_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000259830.jpg) | CC BY 2.0 |
| `desk.pgm` | A laptop sitting on a desk next to a chair and another computer. | http://farm2.staticflickr.com/1052/1338060761_ababfaeb9b_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000027620.jpg) | CC BY-SA 2.0 |
| `market.pgm` | A group of people are sitting outside an outdoor market. | http://farm9.staticflickr.com/8327/8395092894_bc8081f393_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000540414.jpg) | CC BY-SA 2.0 |
| `kitchen.pgm` | A little girl sitting on a kitchen counter next to a plate of food. | http://farm4.staticflickr.com/3422/3941022247_9b39c55b5a_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000473406.jpg) | CC BY-SA 2.0 |
| `skate.pgm` | A skateboarder performing a trick on a skateboard. | http://farm9.staticflickr.com/8029/7920294234_223ebd5544_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000365521.jpg) | CC BY-SA 2.0 |
| `messy_baby_cake.pgm` | A baby in plaid shirt eating a frosted cake. | http://farm9.staticflickr.com/8030/8037209348_6491cf571e_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000321214.jpg) | CC BY 2.0 |
| `messy_cake_cut.pgm` | Man cutting a cake on the table in the kitchen. | http://farm3.staticflickr.com/2728/4421878446_e5505c825a_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000570471.jpg) | CC BY-SA 2.0 |
| `messy_control_room.pgm` | A man in a suit standing next to a control board and computer. | http://farm4.staticflickr.com/3179/2986591710_d76622fdf0_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000009483.jpg) | CC BY 2.0 |
| `messy_gear_desk.pgm` | Several different pieces of electronic equipment and computers on a desk. | http://farm3.staticflickr.com/2797/4256603007_6fbbea22de_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000363840.jpg) | CC BY 2.0 |
| `messy_lunch.pgm` | A cup with soda in front of a panini with a side of greens. | http://farm4.staticflickr.com/3372/3178812639_f6e31bec0b_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000311303.jpg) | CC BY 2.0 |
| `messy_office.pgm` | A man sitting in front of a laptop computer in an office. | http://farm7.staticflickr.com/6144/5987177856_785814a990_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000013659.jpg) | CC BY 2.0 |
| `messy_tv_room.pgm` | a cat laying on top of a chair in the living room | http://farm3.staticflickr.com/2585/3704586407_21804c6219_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000366141.jpg) | CC BY-SA 2.0 |
| `messy_two_men.pgm` | A copse of men sitting next to each other at a table. | http://farm3.staticflickr.com/2710/4252543190_2e6b88828f_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000286553.jpg) | CC BY 2.0 |
| `messy_workroom.pgm` | Kitchen utensils and appliances have been left unattended | http://farm7.staticflickr.com/6167/6180130159_ae0bf83d72_z.jpg (via COCO 2017 val, http://images.cocodataset.org/val2017/000000078266.jpg) | CC BY 2.0 |

The `messy_` photos are unposed, cluttered scenes (an office, a desk full of gear, a lunch
table, a baby with cake): the kind of view a hurried phone sees, not a photographer's framing.

`color/*.jpg` are 640 px colour versions of the same Flickr/COCO photos listed above (same
names, same licences), with EXIF stripped. `RealDetectionTests` runs them through the app's
real Vision detection (`FrameAnalyzer.analyzeStill`).
