# بيعمل نغمة رنة 3S وقت البناء (من غير ملفات صوت في المستودع)
import math, struct, sys, wave, os
R = 22050
L = 3.6
buf = [0.0] * int(R * L)
def note(freq, start, dur, vol):
    s = int(start * R)
    for i in range(int(dur * R)):
        if s + i >= len(buf): break
        t = i / R
        env = min(1.0, t / 0.006) * math.exp(-t * 5.5)
        v = (math.sin(2*math.pi*freq*t) + 0.45*math.sin(2*math.pi*freq*2*t)
             + 0.2*math.sin(2*math.pi*freq*3.01*t))
        buf[s + i] += v * env * vol
# ثلاث دقات مميزة (3S) وبعدها رد سريع
for base in (0.0, 1.25):
    note(783.99, base + 0.00, 0.45, 0.8)
    note(987.77, base + 0.14, 0.45, 0.8)
    note(1318.51, base + 0.28, 0.75, 1.0)
    note(1174.66, base + 0.62, 0.30, 0.6)
    note(1567.98, base + 0.74, 0.55, 0.7)
peak = max(abs(x) for x in buf)
out = sys.argv[1]
os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
with wave.open(out, "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(R)
    w.writeframes(b"".join(struct.pack("<h", int(x / peak * 30000)) for x in buf))
