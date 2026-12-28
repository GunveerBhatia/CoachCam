# Mirrors CoachCam/Detection/Composition.swift, SubjectStabilizer speed EMA and
# AutoCaptureDecider hold logic (build 25) to check the suspected causes numerically.
import random, math
random.seed(1)
anchors=[(1/3,1/3),(2/3,1/3),(1/3,2/3),(2/3,2/3),(.5,.5)]
def comp(x,y,w,h,person=True):
    area=w*h; margin=min(x,y,1-x-w,1-y-h); cut=1.0
    if margin<0.01 and area<0.5: cut=0.3
    if person and y<0.01 and area<0.6: cut=0.2
    size=0.4 if area<0.02 else (0.6 if area>0.8 else 1)
    cx,cy=x+w/2,y+h/2; d=min(math.hypot(cx-a,cy-b) for a,b in anchors)
    place=max(0,min(1,1-(d-0.1)/0.2*0.7)); return min(cut,size,place)
print("1) Composition (needs >= 0.6):")
for name,b in [("waist-up portrait, box to bottom edge",(0.25,0.12,0.5,0.88)),
               ("full body, small margins",(0.35,0.05,0.3,0.9)),
               ("tall building touching top",(0.3,0.0,0.4,0.8)),
               ("head-and-shoulders, fills frame",(0.1,0.15,0.8,0.85)),
               ("person centred, fully inside",(0.35,0.2,0.3,0.6))]:
    print(f"   {name:40s} {comp(*b, person='building' not in name):.2f}")
print("2) Subject 'speed' from box jitter on a perfectly still person (limit 0.12/s):")
for sigma in (0.005,0.01,0.02):
    speed=0; prev=(0.5,0.5); over=0; n=400
    for i in range(n):
        c=(0.5+random.gauss(0,sigma),0.5+random.gauss(0,sigma))
        inst=math.hypot(c[0]-prev[0],c[1]-prev[1])/0.125; prev=c
        speed+= (inst-speed)*0.4
        if i>20 and speed>0.12: over+=1
    print(f"   box jitter ±{sigma*100:.1f}% of frame: 'subject moving' on {100*over/(n-21):.0f}% of frames")
print("3) Hold of 0.35 s needs ~4 passing frames in a row at 8/s; one miss restarts it:")
for p in (0.95,0.85,0.7):
    trials=2000; got=0
    for _ in range(trials):
        run=0
        for f in range(16):            # 2 seconds
            run = run+1 if random.random()<p else 0
            if run>=4: got+=1; break
    print(f"   each check passes {int(p*100)}% of frames -> fires within 2 s in {100*got/trials:.0f}% of tries")
print("4) Minimum time from pointing to a shot, even if every check passes:")
print("   stabilizer 5 frames (0.5 s) + subject switch delay 0.5 s + hold 0.35 s = ~1.35-1.5 s (target ~1 s)")
