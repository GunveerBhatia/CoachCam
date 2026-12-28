import random, math
W=(0.35,0.30,0.35)
def ramp(v,good,bad,hib=False):
    t=(v-bad)/(good-bad) if hib else (bad-v)/(bad-good); return min(max(t,0),1)
class Stab:
    def __init__(s,early=True): s.box=None; s.speed=0; s.n=0; s.hits=0; s.early=early
    def upd(s,b,t):
        if s.box is None: s.box=list(b); s.last=t; s.hits=1; return None
        oc=(s.box[0]+s.box[2]/2,s.box[1]+s.box[3]/2)
        s.box=[s.box[i]+(b[i]-s.box[i])*0.35 for i in range(4)]
        dt=t-s.last; size=max(s.box[3],.2)
        nc=(s.box[0]+s.box[2]/2,s.box[1]+s.box[3]/2)
        inst=math.hypot(nc[0]-oc[0],nc[1]-oc[1])/dt/size
        s.n+=1
        a=max(0.25,1/s.n) if s.early else 0.25
        s.speed+=(inst-s.speed)*a; s.last=t; s.hits+=1
        return s.speed if s.hits>=3 else None
def decide_run(frames):
    meter=0; fired=[]; last=None
    for t,speed,rot,sharp in frames:
        if speed is None: meter=0; continue
        if last is not None and t-last<1: continue
        phone=ramp(rot,.05,.25); still=ramp(speed,.15,.6)
        sc=W[0]*phone+W[1]*1+W[2]*still
        if sc>=.7: meter+=.125/.6
        elif sc>=.5: meter-=.125/1.2
        else: meter-=.125/.6
        meter=min(max(meter,0),1)
        if meter>=1-1e-9: fired.append(t); meter=0; last=t
    return fired
for early in (False,True):
  for walk in (0.15,0.3):
    random.seed(1); fr=[]; s=Stab(early)
    for k in range(40):
        t=k*.125; x=.1+min(t,2)*walk
        b=(x+random.gauss(0,.01),.25+random.gauss(0,.01),.15,.5)
        sp=s.upd(b,t); fr.append((t,sp,.02,40))
    print("early",early,"walk",walk,"fired",decide_run(fr)[:3])
# jitter test
for early in (False,True):
    random.seed(42); s=Stab(early); sp=[]
    for i in range(64):
        b=(.35+random.gauss(0,.015),.2+random.gauss(0,.015),.3,.6)
        v=s.upd(b,i*.125)
        if v is not None and i>8: sp.append(v)
    print("jitter early",early, sum(v>.15 for v in sp)/len(sp))
    random.seed(7); s=Stab(early); first=None
    for i in range(30):
        b=(.22+random.gauss(0,.01),.1+random.gauss(0,.01),.56,.9)
        v=s.upd(b,i*.125)
    # steady waist-up fire time
    random.seed(3); s=Stab(early); fr=[]
    for i in range(24):
        b=(.4+random.gauss(0,.015),.25+random.gauss(0,.015),.15,.5)
        fr.append((i*.125,s.upd(b,i*.125),.02,40))
    print(" steady fullbody fire", decide_run(fr)[:1])
print("speeds walking .3")
random.seed(1); s=Stab(True)
for k in range(16):
    t=k*.125; b=(.1+t*.3,.25,.15,.5); print(round(t,3), s.upd(b,t) and round(s.speed,3), round(s.speed,3))
