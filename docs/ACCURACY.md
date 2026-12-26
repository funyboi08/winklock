# Accuracy

Measured on macOS 27.3 with an Apple M4, through the same code the app uses.

## Different faces

**Photos:** 9,161 pictures of 1,679 people from [Labeled Faces in the Wild](https://huggingface.co/datasets/vilsonrodrigues/lfw) (LFW), and 10,920 pictures from [FairFace](https://huggingface.co/datasets/HuggingFaceM4/FairFace), which is balanced across seven ethnic groups and covers all ages. In LFW, two pictures on the published error list are left out, and one man filed under two names is merged.

**Method:** for each LFW person with six or more pictures, five random pictures are enrolled. Every other LFW picture then tries to match. This is repeated three times per person, giving 11,607 owner attempts and 8,558,409 stranger attempts.

| Threshold | Strangers accepted | Owner missed (single frame) | Used for |
|---|---|---|---|
| 0.84 | 200 | 0.8% | |
| 0.86 | 15 | 1.9% | |
| 0.87 | 3 | 2.9% | |
| 0.88 | 0 | 4.4% | Standard |
| **0.90** | **0** | **11.5%** | **Strict (default)** |
| 0.92 | 0 | 29.8% | Extra strict |

**Harder strangers:** FairFace has no names, and some people are in it more than once, so its accepted strangers cannot be counted directly. We estimated them from the curve of lower scores instead. For two adults of the same group, one picture against one picture:

| Threshold | Estimated strangers accepted |
|---|---|
| 0.88 | 1 in 190,000 to 1 in 740,000, depending on the group |
| 0.90 | 1 in 740,000 to 1 in 4,500,000, depending on the group |

**Children under 10 are much more alike.** At 0.88 the estimate for them is about 1 in 20,000 overall, and far worse within some groups. Do not rely on Winklock to tell young children apart.

## Photo tricks

Pictures were shown to the real face engine as if somebody held them up to the camera, and then moved to fake a blink. The rules were tuned on 42 pictures. The results below are from 35 other pictures with new variations of the tricks. "Before" is the version without the shape, size and eyelid checks.

| Trick | Before | Now |
|---|---|---|
| Tilting the photo, six ways | 104 of 210 | 0 of 210 |
| Folding the photo, two ways | 21 of 70 | 2 of 70 |
| Covering the eyes, two ways | 7 of 70 | 1 of 70 |
| **Total** | **132 of 350** | **3 of 350** |

Set to "Wink only", none of the 350 worked, before or now.

To check that owners are not rejected more often, blinks were drawn onto the same pictures. The same number unlocked before and now: 52 of 70.

## What this does and does not show

- Accuracy is per frame. The app also needs several matching frames in a row plus a wink or blink, which is stricter for strangers. The owner gets many chances per second, so one missed frame does not matter.
- The enrolled pictures are press photos taken years apart. Enrolling with your own camera should match better.
- The photo tricks were simulated, not done with paper in front of a camera.
- There are no twins, masks or videos in these tests. Expect identical twins to match, and a good video of you may work.

## Run it yourself

The first table can be repeated. Put pictures named `Person_Name_0001.jpg` in a folder, then:

```bash
swift run -c release winklock-dev bench path/to/folder
```
