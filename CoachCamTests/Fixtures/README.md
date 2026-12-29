# Test video frames

Small greyscale frames (8-bit, row-major, no header) cut from freely licensed video, used to
test image matching (holding a place while the phone pans and zooms). Each file is a stack of
frames; the size is in the name. All are centre crops to the 3:4 portrait camera view.

| File | Frames | Source | Author | License |
|---|---|---|---|---|
| `pan-96x128.gray` | 31 at 15 fps, from 20.33 s | "360 View of the Isle of Wight in Hampshire from Bembridge Fort" (handheld pan, daylight, grass and sky), https://archive.org/details/360ViewOfTheIsleOfWightInHampshireFromBembridgeFort | David Knockton | CC0 1.0 (public domain dedication) |
| `pan-288x384.gray` | 1 still, at 20.4 s | same | David Knockton | CC0 1.0 |
| `statue-96x128.gray` | 31 at 15 fps, from 55.33 s | "Ganesh Chaturthi Visarjan Dhol 2016 Belagavi", Video 05 (handheld at night, coloured lights, people), https://archive.org/details/GaneshChaturthiVisarjanDhol2016Belagavi | Sefra Correa | CC0 1.0 (public domain dedication) |
| `statue-288x384.gray` | 1 still, at 55.4 s | same | Sefra Correa | CC0 1.0 |

Made with ffmpeg: `fps=15,crop=ih*3/4:ih,scale=96:128,format=gray` (and `scale=288:384` for the stills).
No photos of the owner are stored in this repository.
