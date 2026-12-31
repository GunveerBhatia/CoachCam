"""Preflight: one tiny real Gemini request per synthetic test picture, plus one streamed call.

Prints only results (status, time, box, IoU). Never prints the key, the request headers or the
request body. The key comes from the GEMINI_TEST_KEY environment variable (a GitHub secret).
"""
import base64, json, os, sys, time, urllib.request, urllib.error

KEY = os.environ.get("GEMINI_TEST_KEY", "")
HERE = os.path.dirname(os.path.abspath(__file__))
MODEL = os.environ.get("LAB_MODEL", "gemini-3.5-flash-lite")
BASE = "https://generativelanguage.googleapis.com/v1beta/models/"

if not KEY.strip():
    print("SECRET MISSING: GEMINI_TEST_KEY is not set for this workflow run.")
    sys.exit(1)

SCHEMA = {
    "type": "object",
    "properties": {
        "box_2d": {"type": "array", "items": {"type": "integer"}, "minItems": 4, "maxItems": 4},
        "label": {"type": "string"},
    },
    "required": ["box_2d", "label"],
}
PROMPT = ("Find the red ball. Return its bounding box as box_2d = [ymin, xmin, ymax, xmax], "
          "each from 0 to 1000 relative to the image, and a short label.")


def body(jpg):
    return {
        "contents": [{"role": "user", "parts": [
            {"inlineData": {"mimeType": "image/jpeg", "data": base64.b64encode(jpg).decode()}},
            {"text": PROMPT}]}],
        "generationConfig": {
            "responseMimeType": "application/json",
            "responseJsonSchema": SCHEMA,
            "thinkingConfig": {"thinkingLevel": "minimal"},
            "maxOutputTokens": 400,
        },
    }


def call(method, payload, stream=False):
    url = BASE + MODEL + ":" + method + ("?alt=sse" if stream else "")
    req = urllib.request.Request(url, data=json.dumps(payload).encode(), method="POST",
                                 headers={"Content-Type": "application/json", "x-goog-api-key": KEY})
    t0 = time.time()
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            if not stream:
                return r.status, json.loads(r.read()), time.time() - t0, None
            chunks, first = [], None
            for raw in r:
                line = raw.decode("utf-8", "replace").strip()
                if line.startswith("data:"):
                    if first is None:
                        first = time.time() - t0
                    chunks.append(json.loads(line[5:]))
            return r.status, chunks, time.time() - t0, first
    except urllib.error.HTTPError as e:
        try:
            msg = json.loads(e.read()).get("error", {})
            msg = f'{msg.get("status")}: {msg.get("message", "")[:200]}'
        except Exception:
            msg = "(no details)"
        return e.code, msg, time.time() - t0, None
    except Exception as e:  # network
        return 0, type(e).__name__, time.time() - t0, None


def text_of(resp):
    return "".join(p.get("text", "") for c in resp.get("candidates", [])
                   for p in c.get("content", {}).get("parts", []))


def iou(a, b):
    ya, xa, yb, xb = max(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), min(a[3], b[3])
    inter = max(0, yb - ya) * max(0, xb - xa)
    area = lambda r: max(0, r[2] - r[0]) * max(0, r[3] - r[1])
    return inter / max(1, area(a) + area(b) - inter)


expected = json.load(open(os.path.join(HERE, "expected.json")))
ok = True
print(f"model {MODEL}")
for name, want in expected.items():
    jpg = open(os.path.join(HERE, name + ".jpg"), "rb").read()
    status, resp, secs, _ = call("generateContent", body(jpg))
    if status != 200:
        print(f"{name}: HTTP {status} {resp} ({secs:.2f} s)")
        ok = False
        continue
    try:
        got = json.loads(text_of(resp))["box_2d"]
    except Exception:
        print(f"{name}: unreadable answer ({secs:.2f} s)")
        ok = False
        continue
    score = iou(got, want)
    usage = resp.get("usageMetadata", {})
    print(f"{name}: {secs:.2f} s, box {got} expected {want}, IoU {score:.2f} "
          f"{'PASS' if score >= 0.5 else 'FAIL'} · tokens in {usage.get('promptTokenCount')} "
          f"out {usage.get('candidatesTokenCount')} thinking {usage.get('thoughtsTokenCount')}")
    ok = ok and score >= 0.5
    time.sleep(4)

# Streaming check: does streamGenerateContent with SSE answer in pieces?
jpg = open(os.path.join(HERE, "portrait.jpg"), "rb").read()
status, chunks, secs, first = call("streamGenerateContent", body(jpg), stream=True)
if status == 200:
    print(f"stream: {len(chunks)} chunks, first after {first:.2f} s, done after {secs:.2f} s; "
          f"pieces: {[text_of(c)[:40] for c in chunks][:6]}")
else:
    print(f"stream: HTTP {status} {chunks}")
    ok = False
print("PREFLIGHT " + ("PASSED" if ok else "FAILED"))
sys.exit(0 if ok else 1)
