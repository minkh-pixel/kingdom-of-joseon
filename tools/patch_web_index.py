#!/usr/bin/env python3
"""웹 빌드 index.html에 index.pck?v=<size> 캐시 버스터 주입."""
import os, sys
p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "web", "index.html")
with open(p, "r", encoding="utf-8") as f:
    s = f.read()
needle = "engine.startGame({\n\t\t\t'onProgress':"
rep = "engine.startGame({\n\t\t\t'mainPack': 'index.pck?v=' + (GODOT_CONFIG.fileSizes && GODOT_CONFIG.fileSizes['index.pck'] ? GODOT_CONFIG.fileSizes['index.pck'] : Date.now()),\n\t\t\t'onProgress':"
if "mainPack" in s:
    print("CACHE_BUST_ALREADY_PRESENT")
elif needle in s:
    s = s.replace(needle, rep, 1)
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)
    print("CACHE_BUST_INJECTED")
else:
    print("NEEDLE_NOT_FOUND")
    sys.exit(1)
