#!/usr/bin/env python3
"""Builds EarshotCore/Headphones/Data/ from a clone of https://github.com/jaakkopasanen/AutoEq (MIT).

    git clone https://github.com/jaakkopasanen/AutoEq && tools/make_data.py AutoEq

Reads from Git, not the working tree: the repository has both "Rtings" and "rtings", which collide on a Mac disk.

by-ear.json is not written here. After a rebuild the tests say which headphones it should list.
"""
import csv, io, json, math, re, struct, subprocess, sys, tarfile
from pathlib import Path

repo, out = sys.argv[1], Path(__file__).resolve().parent.parent / "EarshotCore/Headphones/Data"
FREQS = [20 * 1000 ** (i / 120) for i in range(121)]

# Measurements only compare with targets made for the same kind of measuring rig. Which source uses which rig,
# and the order of preference when several measured the same model, follow AutoEq (best first).
OVER = [("oratory1990", "", "gras"), ("Kuulokenurkka", "", "gras"), ("Super Review", "", "gras"), ("Auriculares Argentina", "", "gras"),
        ("kr0mka", "", "gras"), ("Filk", "", "gras"), ("RikudouGoku", "", "gras"), ("Regan Cipher", "", "gras"),
        ("Rtings", "Bruel & Kjaer 5128", "bk"), ("HypetheSonics", "", "bk"),
        ("Rtings", "HMS II.3", "hms"), ("Innerfidelity", "", "hms"), ("Headphone.com Legacy", "", "hms")]
IN = [("oratory1990", "", "gras"), ("HypetheSonics", "GRAS RA0045", "gras"), ("Super Review", "", "gras"), ("freeryder05", "", "gras"),
      ("Harpo", "", "gras"), ("kr0mka", "", "gras"), ("Fahryst", "", "gras"), ("RikudouGoku", "", "gras"), ("Hi End Portable", "", "gras"),
      ("Bakkwatan", "", "gras"), ("Auriculares Argentina", "", "gras"), ("ToneDeafMonk", "", "gras"), ("Ted's Squig Hoard", "", "gras"),
      ("Regan Cipher", "", "gras"), ("Kazi", "", "gras"), ("Jaytiss", "", "gras"), ("DHRME", "", "gras"), ("Filk", "", "gras"),
      ("Rtings", "Bruel & Kjaer 5128", "bk"), ("HypetheSonics", "Bruel & Kjaer 5128", "bk"),
      ("Rtings", "HMS II.3", "hms"), ("Innerfidelity", "", "hms"), ("Headphone.com Legacy", "", "hms")]
BUD = [("oratory1990", "", "gras"), ("HypetheSonics", "", "bk-over"), ("Rtings", "Bruel & Kjaer 5128", "bk-over"), ("Super Review", "", "gras"),
       ("kr0mka", "", "gras"), ("Regan Cipher", "", "gras"), ("Kazi", "", "gras"), ("Innerfidelity", "", "hms"),
       ("Rtings", "HMS II.3", "hms"), ("Headphone.com Legacy", "", "hms")]
RANK = {}
for form, table, suffix in (("over-ear", OVER, "over"), ("in-ear", IN, "in"), ("earbud", BUD, "in")):
    for i, (source, rig, kind) in enumerate(table):
        RANK[source, form, rig] = (i, kind if "-" in kind else f"{kind}-{suffix}")

FULL, LIGHT = "Full bass, clear vocals. Most listeners like it.", "Harman with half the bass lift."
DF, AE = "Bright and lean, like a studio reference.", "Harman with calmer vocals and treble."
# rig: [(name, note, file, bass shelf dB)]
TARGETS = {
    "gras-over": [("Harman", FULL, "Harman over-ear 2018 without bass", 6), ("Harman light", LIGHT, "Harman over-ear 2018 without bass", 3),
                  ("Optimum HiFi", "By oratory1990. Balanced, no bass lift.", "oratory1990 optimum hifi over-ear", 0), ("Diffuse field", DF, "Diffuse field GRAS KEMAR", 0)],
    "hms-over": [("Harman", FULL, "HMS II.3 Harman over-ear 2018 without bass", 6), ("Harman light", LIGHT, "HMS II.3 Harman over-ear 2018 without bass", 3)],
    "bk-over": [("Harman style", FULL, "LMG 5128 0.6 without bass", 6), ("Harman light", "The same with half the bass lift.", "LMG 5128 0.6 without bass", 3),
                ("Diffuse field", DF, "Diffuse field 5128 -1dB per octave", 0)],
    "gras-in": [("Harman", FULL, "Harman in-ear 2019 without bass", 9.5), ("Harman light", LIGHT, "Harman in-ear 2019 without bass", 4.75),
                ("AutoEq", AE, "AutoEq in-ear", 8), ("Diffuse field", DF, "Diffuse field GRAS KEMAR", 0)],
    "hms-in": [("Harman", FULL, "HMS II.3 Harman in-ear 2019 without bass", 9.5), ("Harman light", LIGHT, "HMS II.3 Harman in-ear 2019 without bass", 4.75),
               ("AutoEq", AE, "HMS II.3 AutoEq in-ear", 8)],
    "bk-in": [("Harman style", FULL, "JM-1 with Harman treble filter", 6.5), ("Harman light", "The same with half the bass lift.", "JM-1 with Harman treble filter", 3.25),
              ("Diffuse field", DF, "Diffuse field 5128 -1dB per octave", 0)],
}


def level(v):
    mids = [y for f, y in zip(FREQS, v) if 300 <= f <= 1000]
    return [y - sum(mids) / len(mids) for y in v]


def curve(text):
    rows = [r for r in csv.reader(io.StringIO(text)) if r]
    column = rows[0].index("raw")
    pts = sorted((math.log2(float(r[0])), float(r[column])) for r in rows[1:])
    pts = [p for p in pts if math.isfinite(p[1])]
    if len(pts) < 50 or 2 ** pts[0][0] > 30 or 2 ** pts[-1][0] < 15000:
        raise ValueError("does not cover the audible range")
    result, half = [], 1 / 24
    for f in FREQS:  # average over a twelfth of an octave, or interpolate where points are sparse
        x = math.log2(f)
        near = [v for u, v in pts if abs(u - x) <= half]
        if not near:
            below, above = [p for p in pts if p[0] <= x], [p for p in pts if p[0] > x]
            if below and above:
                (a, va), (b, vb) = below[-1], above[0]
                near = [va + (vb - va) * (x - a) / (b - a)]
            else:
                near = [below[-1][1] if below else above[0][1]]
        result.append(sum(near) / len(near))
    return level(result)


def shelf(gain, fc=105, q=0.7, fs=48000):
    A, w = 10 ** (gain / 40), 2 * math.pi * fc / fs
    c, s = math.cos(w), 2 * math.sqrt(A) * math.sin(w) / (2 * q)
    b = [A * (A + 1 - (A - 1) * c + s), 2 * A * (A - 1 - (A + 1) * c), A * (A + 1 - (A - 1) * c - s)]
    a = [A + 1 + (A - 1) * c + s, -2 * (A - 1 + (A + 1) * c), A + 1 + (A - 1) * c - s]

    def size(k, f):
        z = complex(math.cos(2 * math.pi * f / fs), -math.sin(2 * math.pi * f / fs))
        return abs(k[0] + k[1] * z + k[2] * z * z)
    return [20 * math.log10(size(b, f) / size(a, f)) for f in FREQS]


blob = subprocess.run(["git", "-C", repo, "archive", "HEAD", "measurements", "targets"], check=True, capture_output=True).stdout
commit = subprocess.run(["git", "-C", repo, "rev-parse", "HEAD"], check=True, capture_output=True, text=True).stdout.strip()
tar = tarfile.open(fileobj=io.BytesIO(blob))
read = lambda m: tar.extractfile(m).read().decode("utf-8-sig")
found, targets, skipped, unknown = {}, {}, [], set()
for m in tar.getmembers():
    parts = m.name.split("/")
    if not m.isfile() or not m.name.endswith(".csv"):
        continue
    if parts[0] == "targets":
        targets[parts[1][:-4]] = m
        continue
    if len(parts) < 5 or parts[2] != "data":
        continue
    source = "Rtings" if parts[1] == "rtings" else parts[1]
    rank = RANK.get((source, parts[3], "/".join(parts[4:-1])))
    if not rank:
        unknown.add("/".join(parts[1:-1]))
        continue
    name = parts[-1][:-4].replace(chr(0x200B), "").replace(chr(0xFEFF), "").strip()
    key = (re.sub(r"[^\w+]", "", name.lower()), parts[3] == "over-ear")
    found.setdefault(key, []).append((rank[0], name, source, rank[1], m))

models, data = [], b""
for options in found.values():
    for _, name, source, rig, m in sorted(options, key=lambda o: o[0]):
        try:
            v = curve(read(m))
        except ValueError as e:
            skipped.append(f"{source}/{name}: {e}")
            continue
        models.append((name, source, rig, v))
        break
models.sort(key=lambda m: m[0].lower())
for *_, v in models:
    data += struct.pack("<121h", *(round(max(-300, min(300, y)) * 100) for y in v))
sources = sorted({m[1] for m in models})
rigs = {rig: [{"name": n, "note": note, "curve": [round(y, 2) for y in level([a + b for a, b in zip(curve(read(targets[file])), shelf(bass))])]}
              for n, note, file, bass in options] for rig, options in TARGETS.items()}
out.mkdir(exist_ok=True)
(out / "curves.bin").write_bytes(data)
(out / "headphones.json").write_text(json.dumps({"commit": commit, "sources": sources, "models": [[n, s, r] for n, s, r, _ in models]},
                                                ensure_ascii=False, separators=(",", ":")).replace("],[", "],\n["))
(out / "targets.json").write_text(json.dumps(rigs, ensure_ascii=False, separators=(",", ":")).replace("},{", "},\n{"))
print(len(models), "models;", {s: sum(m[1] == s for m in models) for s in sources}, {r: sum(m[2] == r for m in models) for r in TARGETS})
print("not used:", sorted(unknown), "| skipped:", len(skipped), skipped[:8])
