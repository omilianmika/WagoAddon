#!/usr/bin/env python3
"""Builds a WeakAuras import string (!WA:2!) for VendorFlip from init.lua.
Format: "!WA:2!" + EncodeForPrint(rawDeflate(LibSerialize(transmit)))."""
import os, sys, zlib, struct

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

# ---------------------------------------------------------------- LibSerialize (v1 writer subset)
def _int(n, size): return n.to_bytes(size, "big")

def ser(obj, out):
    if obj is None:
        out.append(0)
    elif obj is True:
        out.append(12 * 8)
    elif obj is False:
        out.append(13 * 8)
    elif isinstance(obj, int):
        neg, a = obj < 0, abs(obj)
        if not neg and a < 128:
            out.append(a * 2 + 1)
        else:
            for size, pos, negi in ((2, 1, 2), (3, 3, 4), (4, 5, 6), (7, 7, 8)):
                if a < 256 ** size:
                    out.append((negi if neg else pos) * 8); out += _int(a, size); break
    elif isinstance(obj, float):
        s = repr(abs(obj)).encode()
        out.append((11 if obj < 0 else 10) * 8); out.append(len(s)); out += s
    elif isinstance(obj, str):
        b = obj.encode("utf-8")
        for size, idx in ((1, 14), (2, 15), (3, 16)):
            if len(b) < 256 ** size:
                out.append(idx * 8); out += _int(len(b), size); break
        out += b
    elif isinstance(obj, list):            # Lua array
        out.append(20 * 8 if len(obj) < 256 else 21 * 8)
        out += _int(len(obj), 1 if len(obj) < 256 else 2)
        for v in obj: ser(v, out)
    elif isinstance(obj, dict):
        arr = []
        while (len(arr) + 1) in obj: arr.append(obj[len(arr) + 1])
        rest = [(k, v) for k, v in obj.items() if not (isinstance(k, int) and 1 <= k <= len(arr))]
        if arr and rest:
            out.append(23 * 8); out.append(len(arr)); out.append(len(rest))
            for v in arr: ser(v, out)
        else:
            out.append(17 * 8); out.append(len(rest))
        for k, v in rest: ser(k, out); ser(v, out)
    else:
        raise TypeError(type(obj))

def serialize(obj):
    out = bytearray([1])  # SERIALIZATION_VERSION
    ser(obj, out)
    return bytes(out)

# ---------------------------------------------------------------- LibDeflate EncodeForPrint
ALPH = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789()"
def encode_for_print(b):
    out, i, n = [], 0, len(b)
    while i <= n - 3:
        c = b[i] + b[i+1] * 256 + b[i+2] * 65536; i += 3
        out += [ALPH[c & 63], ALPH[(c >> 6) & 63], ALPH[(c >> 12) & 63], ALPH[(c >> 18) & 63]]
    c, bits = 0, 0
    while i < n:
        c += b[i] << bits; bits += 8; i += 1
    while bits > 0:
        out.append(ALPH[c & 63]); c >>= 6; bits -= 6
    return "".join(out)

def deflate_raw(b):
    co = zlib.compressobj(9, zlib.DEFLATED, -15)
    return co.compress(b) + co.flush()

# ---------------------------------------------------------------- aura
def anim():
    return {"type": "none", "easeType": "none", "easeStrength": 3, "duration_type": "seconds"}

def build(code):
    data = {
        "id": "VendorFlip", "uid": "VndrFlp7Qx2", "regionType": "text", "internalVersion": 80,
        "desc": "Scans the AH for buyouts below vendor price. Open the AH and press Scan.",
        "displayText": "", "automaticWidth": "Auto", "fixedWidth": 200, "wordWrap": "WordWrap",
        "font": "Friz Quadrata TT", "fontSize": 12, "outline": "OUTLINE", "justify": "LEFT",
        "color": [1, 1, 1, 1], "anchorPoint": "CENTER", "selfPoint": "CENTER",
        "anchorFrameType": "SCREEN", "xOffset": 0, "yOffset": 0, "frameStrata": 1,
        "triggers": {
            1: {"trigger": {"type": "custom", "custom_type": "status", "check": "event",
                            "events": "PLAYER_ENTERING_WORLD",
                            "custom": "function() return false end",
                            "spellIds": {}, "names": {}, "unit": "player"},
                "untrigger": {}},
            "activeTriggerMode": -10, "disjunctive": "any",
        },
        "load": {"size": {"multi": {}}, "spec": {"multi": {}},
                 "class": {"multi": {}}, "talent": {"multi": {}}},
        "actions": {"init": {"do_custom": True, "custom": code}, "start": {}, "finish": {}},
        "animation": {"start": anim(), "main": anim(), "finish": anim()},
        "conditions": {}, "config": {}, "authorOptions": {}, "information": {}, "subRegions": {},
    }
    return {"m": "d", "d": data, "v": 1421, "s": "5.20.0"}

def main():
    src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "init.lua")
    code = open(src, encoding="utf-8").read()
    s = "!WA:2!" + encode_for_print(deflate_raw(serialize(build(code))))
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "VendorFlip.wa.txt")
    open(out, "w").write(s)
    print(f"wrote {out} ({len(s)} chars)")

if __name__ == "__main__":
    main()
