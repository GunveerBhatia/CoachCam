import json, os
ROOT='/tmp/claude-0/s/267517158954/scratchpad/canvas/project'

def scene(i):
    g=f"sky{i}"
    return f'''<svg viewBox="0 0 360 480" preserveAspectRatio="none" style="position: absolute; inset: 0; width: 100%; height: 100%" aria-hidden="true"><defs><linearGradient id="{g}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#e9a877"></stop><stop offset="0.55" stop-color="#f4d3a6"></stop><stop offset="1" stop-color="#c6cfd4"></stop></linearGradient></defs><rect width="360" height="480" fill="url(#{g})"></rect><circle cx="305" cy="110" r="36" fill="#fff4da" opacity="0.9"></circle><path d="M0 300 L0 210 L40 210 L40 176 L92 176 L92 228 L128 228 L128 196 L176 196 L176 300 Z" fill="#8c8088" opacity="0.55"></path><rect x="0" y="300" width="360" height="180" fill="#5f5a54"></rect><rect x="0" y="300" width="360" height="8" fill="#7a746c"></rect><rect x="259" y="200" width="5" height="160" fill="#47474a"></rect><polygon points="252,158 270,158 283,171 283,189 270,202 252,202 239,189 239,171" fill="#c4302a" stroke="#ffffff" stroke-width="2.5"></polygon><text x="261" y="185" text-anchor="middle" font-family="Arial, Helvetica, sans-serif" font-weight="700" font-size="11" fill="#ffffff">STOP</text><circle cx="130" cy="214" r="22" fill="#6b4a3a"></circle><path d="M92 300 Q92 247 130 243 Q168 247 168 300 L176 412 L84 412 Z" fill="#2f4a6b"></path><rect x="96" y="404" width="30" height="76" fill="#2b2b33"></rect><rect x="134" y="404" width="30" height="76" fill="#2b2b33"></rect></svg>'''

ICON_HF='<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 9V5h4M20 9V5h-4M4 15v4h4M20 15v4h-4"></path><circle cx="12" cy="12" r="3"></circle></svg>'
ICON_FLIP='<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12a8 8 0 0 1 14-5.3L20 9M20 12a8 8 0 0 1-14 5.3L4 15M20 4v5h-5M4 20v-5h5"></path></svg>'
ICON_X='<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"></path></svg>'
ICON_CHECK='<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"></path></svg>'

LOGIC = r'''
class Component extends DCLogic {
  state = { hf: true, opt: 0, vibe: 1, str: 70, orig: false, fly: false, shots: 3 };
  renderVals() {
    const s = this.state;
    const boxes = [[20, 30, 63, 70], [21, 37, 31, 63], [63, 30, 21, 46]];
    const b = boxes[s.opt];
    const V = [
      { name: 'Natural', sep: 0, sat: 1.08, bri: 1.03, con: 1.05, hue: 0 },
      { name: 'Golden', sep: 0.35, sat: 1.28, bri: 1.07, con: 1.04, hue: -10 },
      { name: 'Moody', sep: 0.1, sat: 0.68, bri: 0.8, con: 1.22, hue: 8 }
    ];
    const k = s.orig ? 0 : s.str / 100;
    const v = V[s.vibe];
    const mix = (a, t) => (a + (t - a) * k).toFixed(3);
    const f = (x, kk) => `sepia(${(x.sep * kk).toFixed(3)}) saturate(${(1 + (x.sat - 1) * kk).toFixed(3)}) brightness(${(1 + (x.bri - 1) * kk).toFixed(3)}) contrast(${(1 + (x.con - 1) * kk).toFixed(3)}) hue-rotate(${(x.hue * kk).toFixed(1)}deg)`;
    return {
      fl: b[0] + '%', ft: b[1] + '%', fw: b[2] + '%', fh: b[3] + '%',
      hf: s.hf, hfOff: !s.hf, hfLabel: s.hf ? 'Hands-free on' : 'Hands-free off',
      hfPressed: s.hf ? 'true' : 'false',
      toggleHf: () => this.setState({ hf: !s.hf }),
      dots: [0, 1, 2].map((i) => ({ on: i === s.opt, off: i !== s.opt, label: ['Person and sign', 'Person only', 'Sign only'][i], pick: () => this.setState({ opt: i }) })),
      next: () => this.setState({ opt: (s.opt + 1) % 3 }),
      shoot: () => { this.setState({ fly: false, shots: s.shots + 1 }); setTimeout(() => this.setState({ fly: true }), 10); setTimeout(() => this.setState({ fly: false }), 700); },
      fly: s.fly, shots: s.shots,
      photoFilter: f(v, k),
      vibes: V.map((x, i) => ({ name: x.name, on: i === s.vibe, off: i !== s.vibe, thumbFilter: f(x, 1), pick: () => this.setState({ vibe: i }) })),
      vibeName: v.name,
      str: s.str, strText: s.str + '%',
      setStr: (e) => this.setState({ str: Number(e.target.value) }),
      holdOn: () => this.setState({ orig: true }), holdOff: () => this.setState({ orig: false }),
      orig: s.orig
    };
  }
}
'''

HELMET_COMMON = '''body{margin:0}
@keyframes fill{from{transform:scaleX(0)}to{transform:scaleX(1)}}
@keyframes fly{0%{opacity:.95;transform:translate(0,0) scale(1);border-radius:0}100%{opacity:.2;transform:translate(-120px,362px) scale(.14);border-radius:60px}}
@keyframes pop{0%{transform:scale(.6)}60%{transform:scale(1.12)}100%{transform:scale(1)}}
.fill{animation:fill 1s cubic-bezier(.4,0,.2,1) infinite;transform-origin:left}
.fly{animation:fly .55s cubic-bezier(.5,0,.75,0) forwards}
.pop{animation:pop .45s cubic-bezier(.34,1.56,.64,1)}
.frame{transition:left .45s cubic-bezier(.34,1.4,.64,1),top .45s cubic-bezier(.34,1.4,.64,1),width .45s cubic-bezier(.34,1.4,.64,1),height .45s cubic-bezier(.34,1.4,.64,1)}
.photo{transition:filter .25s ease-out}
@media (prefers-reduced-motion: reduce){.fill{animation:none;transform:scaleX(.6)}.fly{animation:none;opacity:0}.pop{animation:none}.frame{transition:none}}'''

def build(d):
    P = d['p']
    frame_inner = d['frame_inner']
    cam = f'''<div style="position: relative; width: 360px; height: 760px; border-radius: 44px; overflow: hidden; background: {P['phone']}; box-shadow: 0 0 0 10px {P['bezel']}, 0 24px 60px rgba(0,0,0,0.35); flex-shrink: 0">
<div style="position: absolute; left: 0; right: 0; top: 14px; height: 44px; display: flex; align-items: center; justify-content: space-between; padding: 0 16px">
{d['top_left']}
<button aria-label="Switch camera" style="width: 44px; height: 44px; border-radius: 22px; border: none; display: flex; align-items: center; justify-content: center; {P['iconbtn']}">{ICON_FLIP}</button>
</div>
<div style="position: absolute; left: 0; top: 70px; width: 360px; height: 480px; overflow: hidden">
{scene(d['id']+'a')}
<div class="frame" style="position: absolute; left: {{{{fl}}}}; top: {{{{ft}}}}; width: {{{{fw}}}}; height: {{{{fh}}}}; box-sizing: border-box">
{frame_inner}
</div>
<button aria-label="Choose a different subject" onClick="{{{{ next }}}}" style="position: absolute; inset: 0; border: none; padding: 0; background: transparent"></button>
</div>
<sc-if value="{{{{ fly }}}}" hint-placeholder-val="{{{{ false }}}}"><div class="fly" style="position: absolute; left: 0; top: 70px; width: 360px; height: 480px; background: linear-gradient(180deg, #e9a877 0%, #f4d3a6 55%, #5f5a54 63%); box-shadow: 0 0 0 3px #ffffff"></div></sc-if>
<div style="position: absolute; left: 0; right: 0; top: 562px; display: flex; justify-content: center; gap: 4px">
<sc-for list="{{{{ dots }}}}" as="d" hint-placeholder-count="3">
<button aria-label="{{{{ d.label }}}}" onClick="{{{{ d.pick }}}}" style="width: 28px; height: 28px; border: none; background: transparent; padding: 0; display: flex; align-items: center; justify-content: center">
<sc-if value="{{{{ d.on }}}}" hint-placeholder-val="{{{{ true }}}}"><span style="{P['dot_on']}"></span></sc-if>
<sc-if value="{{{{ d.off }}}}" hint-placeholder-val="{{{{ false }}}}"><span style="{P['dot_off']}"></span></sc-if>
</button>
</sc-for>
</div>
<div style="position: absolute; left: 0; right: 0; bottom: 40px; height: 96px; display: flex; align-items: center; justify-content: space-between; padding: 0 34px">
<div style="width: 52px; height: 52px; border-radius: {P['thumb_r']}; overflow: hidden; position: relative; {P['thumb_ring']}" aria-label="Last photo" role="img"><div style="position: absolute; inset: 0; background: linear-gradient(180deg, #e9a877 0%, #f4d3a6 55%, #5f5a54 63%)"></div></div>
<button aria-label="Take photo" onClick="{{{{ shoot }}}}" style="border: none; padding: 0; background: transparent; width: 84px; height: 84px; display: flex; align-items: center; justify-content: center">{d['shutter']}</button>
{d['bottom_right']}
</div>
</div>'''
    vib = f'''<div style="position: relative; width: 360px; height: 760px; border-radius: 44px; overflow: hidden; background: {P['phone']}; box-shadow: 0 0 0 10px {P['bezel']}, 0 24px 60px rgba(0,0,0,0.35); flex-shrink: 0">
<div style="position: absolute; left: 0; right: 0; top: 14px; height: 44px; display: flex; align-items: center; justify-content: space-between; padding: 0 16px">
<button aria-label="Close" style="width: 44px; height: 44px; border-radius: 22px; border: none; display: flex; align-items: center; justify-content: center; {P['iconbtn']}">{ICON_X}</button>
<button aria-label="Save" style="height: 40px; padding: 0 18px; border-radius: 20px; border: none; display: flex; gap: 6px; align-items: center; font: inherit; font-weight: 600; font-size: 15px; {P['savebtn']}">{ICON_CHECK}Save</button>
</div>
<button class="photo" style="position: absolute; left: 0; top: 70px; width: 360px; height: 480px; overflow: hidden; border: none; padding: 0; background: transparent; filter: {{{{ photoFilter }}}}" onPointerDown="{{{{ holdOn }}}}" onPointerUp="{{{{ holdOff }}}}" onPointerLeave="{{{{ holdOff }}}}" aria-label="Photo with the chosen vibe. Hold to see the original.">
{scene(d['id']+'b')}
</button>
<sc-if value="{{{{ orig }}}}" hint-placeholder-val="{{{{ false }}}}"><div style="position: absolute; left: 50%; top: 86px; transform: translateX(-50%); padding: 6px 12px; border-radius: 14px; background: rgba(0,0,0,0.6); color: #ffffff; font-size: 13px; font-weight: 600">Original</div></sc-if>
{d['vibes']}
</div>'''
    html = f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Klarity direction {d['letter']}: {d['name']}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?{d['fonts']}&amp;display=swap" rel="stylesheet">
<style>
{HELMET_COMMON}
</style>
</helmet>
<div style="width: 880px; height: 1000px; box-sizing: border-box; padding: 40px 40px 0; background: {P['bg']}; color: {P['ink']}; font-family: {P['font']}; display: flex; flex-direction: column; gap: 32px">
<div style="display: flex; flex-direction: column; gap: 8px">
<div style="font-size: 14px; font-weight: 600; letter-spacing: 0.08em; text-transform: uppercase; color: {P['muted']}">Direction {d['letter']}</div>
<h1 style="margin: 0; font-family: {P['display']}; font-size: 44px; line-height: 1.05; font-weight: {P['h1w']}">{d['name']}</h1>
<p style="margin: 0; font-size: 16px; line-height: 1.45; color: {P['muted']}; max-width: 780px">{d['blurb']}</p>
</div>
<div style="display: flex; gap: 60px; justify-content: center">
{cam}
{vib}
</div>
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":880,"height":1000}}}}'>
{LOGIC}
</script>
</body>
</html>
'''
    path=os.path.join(ROOT, d['file'])
    open(path,'w').write(html)
    return len(html)

# ---------- Direction A: Glass ----------
A = dict(id='A', letter='A', name='Clear Glass', file='Main.dc.html',
  fonts='family=Inter:wght@400;500;600;700',
  blurb='Calm and premium. The photo is everything; controls are frosted glass that almost disappear. White frame with a soft glow, warm-white accent. Motion: soft, slow springs. Feel: frame locks with a gentle success tap; shutter is a firm tap and a soft “tk”.',
  p=dict(bg='#0e0f11', ink='#f5f3ef', muted='#a9a7a2', font='Inter, system-ui, sans-serif', display='Inter, system-ui, sans-serif', h1w='600',
    phone='#050506', bezel='#1b1c1f', iconbtn='background: rgba(255,255,255,0.14); color: #ffffff; backdrop-filter: blur(14px)',
    savebtn='background: rgba(255,255,255,0.92); color: #111111',
    dot_on='width: 8px; height: 8px; border-radius: 4px; background: #ffffff',
    dot_off='width: 6px; height: 6px; border-radius: 3px; background: rgba(255,255,255,0.35)',
    thumb_r='14px', thumb_ring='box-shadow: 0 0 0 2px rgba(255,255,255,0.85)'),
  top_left='''<button aria-label="{{ hfLabel }}" aria-pressed="{{ hfPressed }}" onClick="{{ toggleHf }}" style="height: 40px; padding: 0 14px 0 10px; border-radius: 20px; border: none; display: flex; align-items: center; gap: 6px; font: inherit; font-size: 14px; font-weight: 600; background: rgba(255,255,255,0.14); color: #ffffff; backdrop-filter: blur(14px)">'''+ICON_HF+'''<sc-if value="{{ hf }}" hint-placeholder-val="{{ true }}"><span>Auto</span></sc-if><sc-if value="{{ hfOff }}" hint-placeholder-val="{{ false }}"><span style="opacity: 0.6">Auto</span></sc-if></button>''',
  frame_inner='''<div style="position: absolute; inset: 0; border: 2px solid rgba(255,255,255,0.95); border-radius: 20px; box-shadow: 0 0 18px rgba(255,255,255,0.45)"></div>
<sc-if value="{{ hf }}" hint-placeholder-val="{{ true }}"><div style="position: absolute; left: 14px; right: 14px; bottom: 10px; height: 3px; border-radius: 2px; background: rgba(255,255,255,0.3); overflow: hidden"><div class="fill" style="height: 100%; background: #ffffff"></div></div></sc-if>''',
  shutter='<span style="width: 76px; height: 76px; border-radius: 38px; box-shadow: 0 0 0 4px rgba(255,255,255,0.9); display: flex; align-items: center; justify-content: center"><span style="width: 62px; height: 62px; border-radius: 31px; background: #ffffff"></span></span>',
  bottom_right='<div style="width: 52px"></div>',
  vibes='''<div style="position: absolute; left: 0; right: 0; top: 576px; display: flex; justify-content: center; gap: 10px">
<sc-for list="{{ vibes }}" as="v" hint-placeholder-count="3">
<button onClick="{{ v.pick }}" style="border: none; padding: 0; background: transparent; display: flex; flex-direction: column; align-items: center; gap: 8px; width: 92px; font: inherit; color: #ffffff">
<span style="width: 64px; height: 64px; border-radius: 32px; overflow: hidden; display: block; filter: {{ v.thumbFilter }}; background: linear-gradient(180deg, #e9a877 0%, #f4d3a6 50%, #2f4a6b 51%, #5f5a54 100%)"></span>
<sc-if value="{{ v.on }}" hint-placeholder-val="{{ true }}"><span style="font-size: 14px; font-weight: 600; padding: 4px 10px; border-radius: 12px; background: rgba(255,255,255,0.18)">{{ v.name }}</span></sc-if>
<sc-if value="{{ v.off }}" hint-placeholder-val="{{ false }}"><span style="font-size: 14px; font-weight: 500; padding: 4px 10px; color: #a9a7a2">{{ v.name }}</span></sc-if>
</button>
</sc-for>
</div>
<label style="position: absolute; left: 40px; right: 40px; bottom: 46px; display: flex; align-items: center; gap: 12px; color: #d8d6d1; font-size: 13px"><span>Strength</span><input type="range" min="0" max="100" value="{{ str }}" onInput="{{ setStr }}" style="flex: 1; accent-color: #ffffff"><span style="width: 36px; text-align: right">{{ strText }}</span></label>''')

# ---------- Direction B: Signal ----------
B = dict(id='B', letter='B', name='Bold Signal', file='Signal.dc.html',
  fonts='family=Space+Grotesk:wght@500;700&amp;family=Inter:wght@400;500;600',
  blurb='Confident and playful. Pure black, one hot coral accent, big type. The frame is four thick corners that snap onto the subject; vibes are big words you swipe like a story. Motion: quick, bouncy springs. Feel: crisp ticks as words pass, a punchy shutter.',
  p=dict(bg='#000000', ink='#ffffff', muted='#b3b3b3', font='Inter, system-ui, sans-serif', display="'Space Grotesk', Inter, sans-serif", h1w='700',
    phone='#000000', bezel='#222222', iconbtn='background: #1c1c1c; color: #ffffff',
    savebtn='background: #ff5a36; color: #000000',
    dot_on='width: 18px; height: 6px; border-radius: 3px; background: #ff5a36',
    dot_off='width: 6px; height: 6px; border-radius: 3px; background: #6b6b6b',
    thumb_r='26px', thumb_ring='box-shadow: 0 0 0 2px #ffffff'),
  top_left='<div style="width: 44px"></div>',
  frame_inner='''<div style="position: absolute; left: 0; top: 0; width: 26px; height: 26px; border-left: 5px solid #ffffff; border-top: 5px solid #ffffff; border-top-left-radius: 10px"></div>
<div style="position: absolute; right: 0; top: 0; width: 26px; height: 26px; border-right: 5px solid #ffffff; border-top: 5px solid #ffffff; border-top-right-radius: 10px"></div>
<div style="position: absolute; left: 0; bottom: 0; width: 26px; height: 26px; border-left: 5px solid #ffffff; border-bottom: 5px solid #ffffff; border-bottom-left-radius: 10px"></div>
<div style="position: absolute; right: 0; bottom: 0; width: 26px; height: 26px; border-right: 5px solid #ffffff; border-bottom: 5px solid #ffffff; border-bottom-right-radius: 10px"></div>
<sc-if value="{{ hf }}" hint-placeholder-val="{{ true }}"><div style="position: absolute; left: 0; right: 0; bottom: 0; height: 5px; overflow: hidden"><div class="fill" style="height: 100%; background: #ff5a36"></div></div></sc-if>''',
  shutter='<span style="width: 78px; height: 78px; border-radius: 39px; box-shadow: 0 0 0 5px #ff5a36; display: flex; align-items: center; justify-content: center"><span style="width: 60px; height: 60px; border-radius: 30px; background: #ffffff"></span></span>',
  bottom_right='''<button aria-label="{{ hfLabel }}" aria-pressed="{{ hfPressed }}" onClick="{{ toggleHf }}" style="width: 52px; height: 52px; border-radius: 26px; border: none; padding: 0; display: flex; align-items: center; justify-content: center; background: transparent">
<sc-if value="{{ hf }}" hint-placeholder-val="{{ true }}"><span class="pop" style="width: 52px; height: 52px; border-radius: 26px; background: #ff5a36; color: #000000; display: flex; align-items: center; justify-content: center">'''+ICON_HF+'''</span></sc-if>
<sc-if value="{{ hfOff }}" hint-placeholder-val="{{ false }}"><span style="width: 52px; height: 52px; border-radius: 26px; background: #1c1c1c; color: #ffffff; display: flex; align-items: center; justify-content: center">'''+ICON_HF+'''</span></sc-if>
</button>''',
  vibes='''<div style="position: absolute; left: 0; right: 0; top: 572px; display: flex; justify-content: center; align-items: baseline; gap: 18px; font-family: 'Space Grotesk', Inter, sans-serif">
<sc-for list="{{ vibes }}" as="v" hint-placeholder-count="3">
<button onClick="{{ v.pick }}" style="border: none; padding: 4px 0; background: transparent; font: inherit; min-height: 44px">
<sc-if value="{{ v.on }}" hint-placeholder-val="{{ true }}"><span style="font-size: 32px; font-weight: 700; color: #ffffff">{{ v.name }}</span></sc-if>
<sc-if value="{{ v.off }}" hint-placeholder-val="{{ false }}"><span style="font-size: 20px; font-weight: 500; color: #8a8a8a">{{ v.name }}</span></sc-if>
</button>
</sc-for>
</div>
<label style="position: absolute; left: 40px; right: 40px; bottom: 52px; display: flex; align-items: center; gap: 12px; color: #ffffff; font-size: 13px; font-weight: 600"><span>Strength</span><input type="range" min="0" max="100" value="{{ str }}" onInput="{{ setStr }}" style="flex: 1; accent-color: #ff5a36"><span style="width: 36px; text-align: right">{{ strText }}</span></label>''')

# ---------- Direction C: Darkroom ----------
C = dict(id='C', letter='C', name='Warm Darkroom', file='Darkroom.dc.html',
  fonts='family=Fraunces:opsz,wght@9..144,500;9..144,600&amp;family=Inter:wght@400;500;600',
  blurb='Warm and tactile, like a film camera. Deep brown-black, paper-cream controls, amber light. A fine cream frame with small corner ticks; vibes are a strip of three live prints. The hands-free switch is a real slide switch. Motion: weighted, gentle settle. Feel: soft mechanical clicks.',
  p=dict(bg='#17120d', ink='#f2e8d8', muted='#bfb3a1', font='Inter, system-ui, sans-serif', display="Fraunces, Georgia, serif", h1w='600',
    phone='#120e0a', bezel='#2a221a', iconbtn='background: #2a221a; color: #f2e8d8',
    savebtn='background: #e8a33d; color: #1a1209',
    dot_on='width: 8px; height: 8px; border-radius: 4px; background: #e8a33d',
    dot_off='width: 7px; height: 7px; border-radius: 4px; border: 1.5px solid #8f8372; box-sizing: border-box',
    thumb_r='6px', thumb_ring='box-shadow: 0 0 0 3px #f2e8d8'),
  top_left='''<button aria-label="{{ hfLabel }}" aria-pressed="{{ hfPressed }}" onClick="{{ toggleHf }}" style="height: 44px; border: none; padding: 0 4px; background: transparent; display: flex; align-items: center; gap: 8px; font: inherit; font-size: 13px; font-weight: 600; color: #f2e8d8">
<span style="position: relative; width: 46px; height: 26px; border-radius: 13px; background: #2a221a; box-shadow: inset 0 1px 3px rgba(0,0,0,0.6); display: block">
<sc-if value="{{ hf }}" hint-placeholder-val="{{ true }}"><span style="position: absolute; left: 22px; top: 3px; width: 20px; height: 20px; border-radius: 10px; background: #e8a33d; box-shadow: 0 0 10px rgba(232,163,61,0.6)"></span></sc-if>
<sc-if value="{{ hfOff }}" hint-placeholder-val="{{ false }}"><span style="position: absolute; left: 4px; top: 3px; width: 20px; height: 20px; border-radius: 10px; background: #8f8372"></span></sc-if>
</span><span>Auto</span></button>''',
  frame_inner='''<div style="position: absolute; inset: 0; border: 1.5px solid rgba(242,232,216,0.9); border-radius: 4px"></div>
<div style="position: absolute; left: 50%; top: -6px; width: 1.5px; height: 12px; background: #f2e8d8"></div>
<div style="position: absolute; left: 50%; bottom: -6px; width: 1.5px; height: 12px; background: #f2e8d8"></div>
<div style="position: absolute; top: 50%; left: -6px; width: 12px; height: 1.5px; background: #f2e8d8"></div>
<div style="position: absolute; top: 50%; right: -6px; width: 12px; height: 1.5px; background: #f2e8d8"></div>
<sc-if value="{{ hf }}" hint-placeholder-val="{{ true }}"><div style="position: absolute; left: 0; right: 0; bottom: 0; height: 3px; overflow: hidden"><div class="fill" style="height: 100%; background: #e8a33d"></div></div></sc-if>''',
  shutter='<span style="width: 78px; height: 78px; border-radius: 39px; background: #f2e8d8; display: flex; align-items: center; justify-content: center; box-shadow: 0 4px 0 #8f8372"><span style="width: 56px; height: 56px; border-radius: 28px; border: 2px solid #c9bba6; box-sizing: border-box"></span></span>',
  bottom_right='<div style="width: 52px"></div>',
  vibes='''<div style="position: absolute; left: 0; right: 0; top: 568px; display: flex; justify-content: center; gap: 14px">
<sc-for list="{{ vibes }}" as="v" hint-placeholder-count="3">
<button onClick="{{ v.pick }}" style="border: none; padding: 0; background: transparent; display: flex; flex-direction: column; align-items: center; gap: 6px; font: inherit">
<sc-if value="{{ v.on }}" hint-placeholder-val="{{ true }}"><span style="padding: 5px 5px 0; background: #f2e8d8; border-radius: 3px; display: block; transform: translateY(-6px); box-shadow: 0 6px 14px rgba(0,0,0,0.5)"><span style="width: 76px; height: 76px; display: block; filter: {{ v.thumbFilter }}; background: linear-gradient(180deg, #e9a877 0%, #f4d3a6 50%, #2f4a6b 51%, #5f5a54 100%)"></span><span style="display: block; height: 24px; line-height: 24px; text-align: center; font-family: Fraunces, Georgia, serif; font-size: 14px; color: #1a1209">{{ v.name }}</span></span></sc-if>
<sc-if value="{{ v.off }}" hint-placeholder-val="{{ false }}"><span style="padding: 5px 5px 0; background: #cfc3b0; border-radius: 3px; display: block; opacity: 0.75"><span style="width: 76px; height: 76px; display: block; filter: {{ v.thumbFilter }}; background: linear-gradient(180deg, #e9a877 0%, #f4d3a6 50%, #2f4a6b 51%, #5f5a54 100%)"></span><span style="display: block; height: 24px; line-height: 24px; text-align: center; font-family: Fraunces, Georgia, serif; font-size: 14px; color: #1a1209">{{ v.name }}</span></span></sc-if>
</button>
</sc-for>
</div>
<label style="position: absolute; left: 40px; right: 40px; bottom: 46px; display: flex; align-items: center; gap: 12px; color: #f2e8d8; font-size: 13px"><span>Strength</span><input type="range" min="0" max="100" value="{{ str }}" onInput="{{ setStr }}" style="flex: 1; accent-color: #e8a33d"><span style="width: 36px; text-align: right">{{ strText }}</span></label>''')

for d in (A,B,C): print(d['file'], build(d))
canvas = {"v":3,"createdOnFiles":{"v":1,"at":"2026-12-28T12:00:00Z"},"title":"Klarity — three visual directions","launch":{"view":"canvas"},"pages":[],
 "boards":{"Main.dc.html":{"x":0,"y":0,"w":880,"h":1000,"title":"A · Clear Glass","is_interactive":True},
           "Signal.dc.html":{"x":0,"y":1120,"w":880,"h":1000,"title":"B · Bold Signal","is_interactive":True},
           "Darkroom.dc.html":{"x":0,"y":2240,"w":880,"h":1000,"title":"C · Warm Darkroom","is_interactive":True}},
 "order":["Main.dc.html","Signal.dc.html","Darkroom.dc.html"],
 "notes":{"how":{"x":940,"y":0,"w":320,"text":"Try it: tap the photo or the dots to move the frame (person + sign → person → sign). Tap the hands-free control. Tap the shutter. Pick a vibe, drag Strength, hold the photo to see the original. Haptics and sounds are described in each header; only the phone can play them.","size":"m","fill":"gray"}},
 "designSystems":[]}
open(os.path.join(ROOT,'canvas.json'),'w').write(json.dumps(canvas,indent=1, ensure_ascii=False))
