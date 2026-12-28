# Speed-window check for the stabilizer (walking vs jitter). Needs sim.py from the scratchpad copy below.
import random, math
exec(open(__file__.replace('speed_window','speed_base')).read().split('for early in')[0])
class Stab2:
    def __init__(s,win=0.5,a=0.5): s.box=None; s.speed=None; s.hits=0; s.c=[]; s.win=win; s.a=a
    def upd(s,b,t):
        rc=(b[0]+b[2]/2,b[1]+b[3]/2)
        if s.box is None: s.box=list(b)
        else: s.box=[s.box[i]+(b[i]-s.box[i])*0.35 for i in range(4)]
        s.c.append((t,rc)); s.c=[x for x in s.c if t-x[0]<=s.win+1e-9]
        s.hits+=1
        if len(s.c)>=2:
            t0,c0=s.c[0]; size=max(s.box[3],.2)
            inst=math.hypot(rc[0]-c0[0],rc[1]-c0[1])/(t-t0)/size
            s.speed=inst if s.speed is None else s.speed+(inst-s.speed)*s.a
        return (s.speed or 0) if s.hits>=3 else None
for win,a in ((0.5,0.5),(0.5,0.35),(0.75,0.5)):
    print("== win",win,"a",a)
    for walk in (0.15,0.3):
        random.seed(1); fr=[]; s=Stab2(win,a)
        for k in range(40):
            t=k*.125; x=.1+min(t,2)*walk
            b=(x+random.gauss(0,.01),.25+random.gauss(0,.01),.15,.5)
            fr.append((t,s.upd(b,t),.02,40))
        print(" walk",walk,"fired",decide_run(fr)[:3])
    tot=0;over=0
    for seed in range(200):
        random.seed(seed); s=Stab2(win,a)
        for i in range(64):
            b=(.35+random.gauss(0,.015),.2+random.gauss(0,.015),.3,.6)
            v=s.upd(b,i*.125)
            if v is not None and i>8: tot+=1; over+=v>.15
    print(" jitter frac",over/tot)
    for sig in (.01,.015):
        ft=[]
        for seed in range(200):
            random.seed(seed); s=Stab2(win,a); fr=[]
            for i in range(24):
                b=(.4+random.gauss(0,sig),.25+random.gauss(0,sig),.15,.5)
                fr.append((i*.125,s.upd(b,i*.125),.02,40))
            f=decide_run(fr); ft.append(f[0] if f else 99)
        ft.sort(); print(" steady h.5 sig",sig,"median",ft[100],"p90",ft[180],"max",ft[-1])
    s=Stab2(win,a)
    for i in range(24): v=s.upd((.05+i*.04,.2,.2,.6),i*.125)
    print(" real movement",round(v,3))
