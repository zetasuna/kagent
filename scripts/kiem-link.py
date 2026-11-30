#!/usr/bin/env python3
# kiem-link.py - kiem moi link tuong doi va anchor trong file .md cua repo (bo qua upstream/, .runs/, .git/).
# Anchor tinh theo kieu GitHub (chu thuong, giu chu co dau, bo dau cau, khoang trang -> "-").
# Dung: python3 -I scripts/kiem-link.py   -> in tung link hong, dong cuoi "tong N link, M loi"; exit 1 neu co loi.
import os, re, sys, unicodedata, urllib.parse
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def slug(h):
    h = re.sub(r"`|\*\*|\*|_(?=\W)|\[|\]\([^)]*\)", "", h)  # bo dinh dang co ban
    h = unicodedata.normalize("NFC", h).lower()
    h = "".join(ch for ch in h if ch.isalnum() or ch in " -_")
    return h.replace(" ", "-")
def anchors(path):
    out, seen, fence = set(), {}, False
    for line in open(path, encoding="utf-8"):
        if line.lstrip().startswith("```"):
            fence = not fence; continue
        if fence: continue
        m = re.match(r"^(#{1,6})\s+(.*?)\s*#*\s*$", line)
        if m:
            h = m.group(2)
            e = re.search(r"\{#([^}]+)\}\s*$", h)          # Hugo: tieu de co id rieng {#id}
            if e:
                out.add(e.group(1)); h = h[:e.start()].strip()
            s = slug(h); n = seen.get(s, 0); seen[s] = n + 1
            out.add(s if n == 0 else f"{s}-{n}")
        for a in re.findall(r'<a\s+(?:name|id)="([^"]+)"', line):
            out.add(a)
    return out
cache, bad, total = {}, 0, 0
for dp, dn, fn in os.walk(ROOT):
    dn[:] = [d for d in dn if d not in (".git", ".runs", "upstream", "node_modules")]
    for f in fn:
        if not f.endswith(".md"): continue
        src = os.path.join(dp, f); fence = False
        for no, line in enumerate(open(src, encoding="utf-8"), 1):
            if line.lstrip().startswith("```"):
                fence = not fence; continue
            if fence: continue
            for target in re.findall(r"\]\(([^)\s]+)\)", re.sub(r"`[^`]*`", "", line)):
                if re.match(r"^[a-z]+:", target): continue
                total += 1
                path, _, anc = target.partition("#")
                path = urllib.parse.unquote(path); anc = urllib.parse.unquote(anc)
                full = os.path.normpath(os.path.join(os.path.dirname(src), path)) if path else src
                if not os.path.exists(full):
                    bad += 1; print(f"{os.path.relpath(src, ROOT)}:{no}: khong co file {target}"); continue
                if anc:
                    tgt = os.path.join(full, "README.md") if os.path.isdir(full) else full
                    if not tgt.endswith(".md"): continue
                    if tgt not in cache: cache[tgt] = anchors(tgt)
                    if anc not in cache[tgt]:
                        bad += 1; print(f"{os.path.relpath(src, ROOT)}:{no}: khong co anchor #{anc} trong {os.path.relpath(tgt, ROOT)}")
print(f"tong {total} link, {bad} loi")
sys.exit(1 if bad else 0)
