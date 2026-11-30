#!/usr/bin/env python3
"""lab-check.py - chay NGUYEN VAN cac khoi ```bash trong README cua mot lab, giong nguoi dung copy-paste vao zsh,
de kiem tra huong dan con chay dung. Quy trinh: quet tinh -> sinh script zsh -> chay trong `zsh -i` -> tom tat.

Cach dung (tu thu muc goc repo):
  ./scripts/lab-check.py 12                   # quet tinh + chay lab 12; log o .runs/lab-check/
  ./scripts/lab-check.py 12 --luu vong4       # ... va luu log da lam sach vao labs/12-*/evidence/<ngay>-vong4.log
  ./scripts/lab-check.py --chi-quet 10 11 12  # chi quet tinh, khong chay gi (exit 1 neu co canh bao)
  ./scripts/lab-check.py 14 --bo-qua 'C —'    # bo qua them cac khoi duoi heading chua chuoi nay

Chi tiet:
  - Trich moi khoi ```bash/sh/zsh (ca khoi thut le trong danh sach) theo thu tu; tach thanh tung lenh hoan chinh
    (vong for, ham nhieu dong, dong noi bang '\') nho `zsh -n`.
  - Moi lenh: in "$ <lenh>", chay, in "[exit=<ma>  <giay>s]". Khong dung set -e: lenh loi van chay tiep, nhu khi dan.
  - Chay bang `zsh -i -c 'source <script>'`, stdin=/dev/null: dung rc that cua nguoi dung (noclobber, extendedglob,
    alias cat=bat...). Lenh doi nhap tu ban phim se nhan EOF -> lo ra trong log.
  - Khoi chi gom `kubectl -n kagent port-forward svc/kagent-controller 8083:8083` (Terminal 1) -> chay nen, tu chay lai
    khi thoat, va chay lai truoc khoi ma doan van ngay truoc no noi "chạy lại port-forward". Neu cong 8083 da co
    port-forward cua nguoi dung thi dung luon, khong mo them, khong tat.
  - Bo qua: khoi co dong "# Terminal 3" (UI); heading trong MAC_DINH_BO_QUA; heading truyen qua --bo-qua.
  - Quet tinh nhung bay CHI co khi dan vao zsh tuong tac: '!' (banghist), '^ # ~' khong nhay (extendedglob),
    $var:x (modifier cua zsh), `cat <file>` ra terminal (alias cat=bat co pager).
  - An toan: neu log chua gia tri bi mat trong .env (ten bien co KEY/TOKEN/SECRET/PASSWORD) thi KHONG luu evidence.
  - Sau khi chay: doi chieu tung muc "Mong đợi" trong README voi log - cong cu chi tom tat, khong tu cham dung/sai.
"""
import argparse
import datetime
import glob
import json
import os
import re
import socket
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, ".runs", "lab-check")
MARK = "=== lab-check:"
PF_RE = re.compile(r"^kubectl -n kagent port-forward svc/kagent-controller 8083:8083\s*$")
MAC_DINH_BO_QUA = {
    "10": ["Dọn dẹp"],                # go cai dat - cac lab sau can ban cai
    "12": ["F — Tạo agent bằng UI"],  # thao tac tren UI, can trinh duyet
}


def zq(x):
    """Nhay don cho zsh."""
    return "'" + x.replace("'", "'\\''") + "'"


def rel(p):
    return os.path.relpath(p, ROOT)


def find_readme(lab):
    m = sorted(glob.glob(os.path.join(ROOT, "labs", f"{lab}-*", "README.md")))
    if not m:
        sys.exit(f"khong thay labs/{lab}-*/README.md")
    return m[0]


# ---------------------------------------------------------------- doc README
def parse_blocks(path):
    lines = open(path, encoding="utf-8").read().split("\n")
    heading, blocks, i, prose = "", [], 0, []
    while i < len(lines):
        line = lines[i]
        prose.append(line)
        m = re.match(r"^(#{2,4})\s+(.*)$", line)
        if m:
            heading = m.group(2).strip()
        f = re.match(r"^(\s*)```(\w*)\s*$", line)
        if f:
            indent, lang, start = len(f.group(1)), f.group(2), i + 1
            body, i = [], i + 1
            while i < len(lines) and not re.match(r"^\s*```\s*$", lines[i]):
                body.append(lines[i][indent:] if lines[i][:indent].strip() == "" else lines[i])
                i += 1
            if lang in ("bash", "sh", "zsh"):
                blocks.append({"heading": heading, "line": start, "text": "\n".join(body),
                               "pf_restart": "chạy lại port-forward" in "\n".join(prose).lower()})
            prose = []
        i += 1
    return blocks


def complete(chunk):
    last = chunk.rstrip("\n").split("\n")[-1].rstrip()
    if re.search(r"(\\|\|\||&&|\|)$", last):
        return False
    return subprocess.run(["zsh", "-f", "-n", "-c", chunk], capture_output=True).returncode == 0


HEREDOC_RE = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")


def split_commands(text):
    """Tach thanh tung lenh hoan chinh. `zsh -n` coi heredoc chua dong la hop le, nen tu theo doi dau ket thuc heredoc."""
    out, cur, pending = [], [], []
    for line in text.split("\n"):
        if not cur and (line.strip() == "" or line.lstrip().startswith("#")):
            if line.strip():
                out.append(("comment", line))
            continue
        cur.append(line)
        if pending:
            if line.strip() == pending[0]:
                pending.pop(0)
            if pending:
                continue
        else:
            pending = [m.group(2) for m in HEREDOC_RE.finditer(strip_comment(line))]
            if pending:
                continue
        if complete("\n".join(cur)):
            out.append(("cmd", "\n".join(cur)))
            cur = []
    if cur:
        out.append(("cmd", "\n".join(cur)))  # khong dong duoc: de zsh tu bao loi
    return out


# ---------------------------------------------------------------- quet tinh
def unquoted_segments(line):
    """Cac doan KHONG nam trong '...' (zsh khong mo rong ! trong nhay don)."""
    segs, cur, q, i = [], "", None, 0
    while i < len(line):
        c = line[i]
        if q == "'":
            if c == "'":
                q = None
            i += 1
            continue
        if c == "\\" and i + 1 < len(line):
            cur += "  "
            i += 2
            continue
        if c == "'" and q is None:
            segs.append(cur)
            cur, q = "", "'"
        elif c == '"':
            q = None if q == '"' else ('"' if q is None else q)
            cur += c
        else:
            cur += c
        i += 1
    segs.append(cur)
    return segs


def strip_comment(line):
    out, q = "", None
    for i, c in enumerate(line):
        if q:
            if c == q:
                q = None
        elif c in "'\"":
            q = c
        elif c == "#" and (i == 0 or line[i - 1] in " \t;"):
            break
        out += c
    return out


def scan(readme):
    n = 0
    for bi, b in enumerate(parse_blocks(readme), 1):
        for ln, line in enumerate(b["text"].split("\n")):
            code, probs = strip_comment(line), []
            for seg in unquoted_segments(code):
                if re.search(r"!(?=[^\s=(])", seg):
                    probs.append("banghist: '!' + ky tu khac khoang trang/=/( -> zsh tuong tac mo rong lich su")
                seg2 = re.sub(r'"[^"]*"', '""', re.sub(r"\$\{[^}]*\}|\$#", "", seg))
                if re.search(r"(^|[\s=])[^\s'\"]*\^", seg2):
                    probs.append("extendedglob: '^' khong nhay la mau glob")
                if re.search(r"\S#", seg2):
                    probs.append("extendedglob: '#' giua tu khong nhay la mau glob")
                if re.search(r"[^\s/=:]~", seg2):
                    probs.append("extendedglob: '~' giua tu khong nhay")
                if re.search(r"\$[A-Za-z_][A-Za-z0-9_]*:[A-Za-z]", seg):
                    probs.append("zsh modifier: $var:x khong ngoac nhon -> dung ${var}:x")
            bare = " ".join(unquoted_segments(code)).strip()   # bo phan trong nhay (vd lenh giao cho agent chay)
            if re.search(r"(^|[;&|]\s*)cat\s+[^|<>]*$", bare) and "<<" not in code and "'" not in bare[-1:]:
                probs.append("alias cat=bat --paging=auto: in ra terminal co the mo pager (doi phim q)")
            for p in probs:
                n += 1
                print(f"  ! {rel(readme)}:{b['line'] + ln} ({b['heading'][:40]}): {p}\n      {line.strip()[:140]}")
    print(f"quet tinh {rel(readme)}: {n} canh bao")
    return n


# ---------------------------------------------------------------- sinh script
def gen_script(readme, skips, pflog, pfpid, use_own_pf):
    s = [
        "zmodload zsh/datetime",
        "_rl_show() { local _l; while IFS= read -r _l; do print -r -- \"\\$ $_l\"; done; }",
        "_rl_rc() { printf '[exit=%d  %.1fs]\\n' $1 $(( EPOCHREALTIME - $2 )); }",
        "_RL_PFLOG=" + zq(pflog), "_RL_PFPID=" + zq(pfpid), "_RL_PF=",
        # vong tu chay lai port-forward; ghi PID cua kubectl de chi tat dung tien trinh minh mo
        "_rl_pf_start() { ( while :; do print -r -- \"[pf $(date +%T)] start\" >>| $_RL_PFLOG;"
        " kubectl -n kagent port-forward svc/kagent-controller 8083:8083 >>| $_RL_PFLOG 2>&1 & print -r -- $! >| $_RL_PFPID;"
        " wait $!; print -r -- \"[pf $(date +%T)] exit $?\" >>| $_RL_PFLOG; sleep 2; done ) & _RL_PF=$!; sleep 3; }",
        "_rl_pf_stop() { [[ -n $_RL_PF ]] || return 0; kill $_RL_PF 2>/dev/null; sleep 0.2;"
        " [[ -s $_RL_PFPID ]] && kill $(<$_RL_PFPID) 2>/dev/null; _RL_PF=; }",
        "_rl_pf_restart() { [[ -n $_RL_PF ]] || return 0; print -r -- '(theo README: chay lai port-forward o Terminal 1)';"
        " _rl_pf_stop; sleep 1; _rl_pf_start; }",
        "trap '_rl_pf_stop' EXIT",
        "print -r -- \"" + MARK + " $(date '+%F %T') · " + rel(readme) + " · zsh $ZSH_VERSION · noclobber=$([[ -o noclobber ]] &&"
        " echo on || echo off) extendedglob=$([[ -o extendedglob ]] && echo on || echo off) · PWD=$PWD\"",
    ]
    n = 0
    for bi, b in enumerate(parse_blocks(readme), 1):
        head = f"[khoi {bi}, dong {b['line']}] {b['heading']}"
        hdr = lambda x: "print -r -- ''; print -r -- " + zq("########## " + x)
        if any(x in b["heading"] for x in skips):
            s.append(hdr(head + "  -> BO QUA (heading nam trong danh sach bo qua)"))
            continue
        if re.search(r"^#\s*Terminal 3", b["text"], re.M):
            s.append(hdr(head + "  -> BO QUA (Terminal 3 / UI)"))
            continue
        if PF_RE.match(b["text"].strip()):
            if use_own_pf:
                s.append(hdr(head + "  -> port-forward chay nen (Terminal 1)"))
                s.append("_rl_pf_start")
            else:
                s.append(hdr(head + "  -> dung port-forward co san tren cong 8083"))
            continue
        if b["pf_restart"]:
            s.append("_rl_pf_restart")
        s.append(hdr(head))
        for kind, c in split_commands(b["text"]):
            n += 1
            d = f"__RL_{n}__"
            s.append(f"_rl_show <<'{d}'\n{c}\n{d}")
            if kind == "cmd":
                s += ["_rl_t0=$EPOCHREALTIME", c, "_rl_rc $? $_rl_t0"]
    s += ["_rl_pf_stop", "print -r -- \"=== lab-check xong: $(date '+%F %T')\""]
    return "\n".join(s) + "\n", n


# ---------------------------------------------------------------- sau khi chay
def secrets_from_env():
    vals, p = [], os.path.join(ROOT, ".env")
    if not os.path.exists(p):
        return vals
    for line in open(p, encoding="utf-8"):
        m = re.match(r"^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$", line.strip())
        if m and re.search(r"KEY|TOKEN|SECRET|PASSWORD", m.group(1), re.I):
            v = m.group(2).strip().strip("'\"")
            if len(v) >= 8:
                vals.append(v)
    return vals


def clean(raw):
    t = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", raw).replace("\r", "")
    i = t.find(MARK)
    return t[i:] if i >= 0 else t


def summarize(text, pflog):
    head, cmd, fails, slow, ncmd, cmd_closed = "", [], [], [], 0, True
    for line in text.split("\n"):
        if line.startswith("########## "):
            head = line[11:]
        elif line.startswith("$ "):
            if cmd_closed:
                cmd = []
            cmd.append(line[2:])
            cmd_closed = False
            continue
        m = re.match(r"^\[exit=(\d+)\s+([\d.]+)s\]$", line)
        if m:
            ncmd += 1
            code, secs = int(m.group(1)), float(m.group(2))
            first = next((c for c in cmd if not c.lstrip().startswith("#")), cmd[0] if cmd else "?")
            if code:
                fails.append((head, first, code))
            if secs >= 60:
                slow.append((head, first, secs))
        cmd_closed = True
    print(f"  so lenh: {ncmd}; thoat khac 0: {len(fails)}")
    for h, c, code in fails:
        print(f"    exit {code:<3} [{h[:45]}] {c[:110]}")
    for h, c, secs in slow:
        print(f"    lau {secs:>6.1f}s [{h[:45]}] {c[:110]}")
    if os.path.exists(pflog):
        pf = open(pflog, encoding="utf-8", errors="replace").read()
        print(f"  port-forward: {pf.count('] start')} lan khoi dong, {pf.count('portforward.go')} dong loi"
              f" 'broken pipe' (vo hai neu lenh van chay dung)")


def versions():
    try:
        out = subprocess.run(["helm", "list", "-A", "-o", "json"], capture_output=True, text=True, timeout=30).stdout
        rel_ = {r["name"]: r["chart"].rsplit("-", 1)[-1] for r in json.loads(out)}
        return f"kagent {rel_.get('kagent', '?')} / Substrate {rel_.get('substrate', '?')}"
    except Exception:
        return ""


def port_open(port):
    with socket.socket() as so:
        so.settimeout(0.5)
        return so.connect_ex(("127.0.0.1", port)) == 0


def main():
    ap = argparse.ArgumentParser(description="Chay nguyen van khoi lenh trong README cua lab (xem docstring).")
    ap.add_argument("labs", nargs="+", help="so lab, vi du 12")
    ap.add_argument("--chi-quet", action="store_true", help="chi quet tinh, khong chay")
    ap.add_argument("--luu", metavar="TEN", help="luu log da lam sach vao labs/<lab>-*/evidence/<ngay>-TEN.log")
    ap.add_argument("--bo-qua", action="append", default=[], metavar="HEADING", help="bo qua khoi duoi heading chua chuoi nay")
    a = ap.parse_args()
    os.chdir(ROOT)
    warn = sum(scan(find_readme(lab)) for lab in a.labs)
    if a.chi_quet:
        return 1 if warn else 0
    if len(a.labs) != 1:
        sys.exit("chay that: moi lan mot lab")
    lab = a.labs[0]
    readme = find_readme(lab)
    if a.luu:
        dst = os.path.join(os.path.dirname(readme), "evidence", f"{datetime.date.today():%Y-%m-%d}-{a.luu}.log")
        if os.path.exists(dst):
            sys.exit(f"da co {rel(dst)} - chon ten khac cho --luu")
    os.makedirs(OUT_DIR, exist_ok=True)
    base = os.path.join(OUT_DIR, f"{lab}-{datetime.datetime.now():%Y%m%d-%H%M%S}")
    own_pf = not port_open(8083)
    if not own_pf:
        print("  cong 8083 dang co port-forward: dung luon (khong mo, khong tat)")
    script, n = gen_script(readme, MAC_DINH_BO_QUA.get(lab, []) + a.bo_qua, base + "-pf.log", base + "-pf.pid", own_pf)
    open(base + ".zsh", "w", encoding="utf-8").write(script)
    print(f"chay lab {lab}: {n} muc -> log {rel(base)}.log (xem dan: tail -f {rel(base)}.log)")
    t0 = time.time()
    with open(base + ".log", "wb") as f:
        rc = subprocess.run(["zsh", "-i", "-c", "source " + zq(base + ".zsh")], stdin=subprocess.DEVNULL,
                            stdout=f, stderr=subprocess.STDOUT, cwd=ROOT).returncode
    text = clean(open(base + ".log", encoding="utf-8", errors="replace").read())
    print(f"== lab {lab} xong sau {time.time() - t0:.0f} s (zsh exit {rc})")
    summarize(text, base + "-pf.log")
    leaked = [v for v in secrets_from_env() if v in text]
    if leaked:
        print("  !!! log chua gia tri bi mat tu .env - KHONG luu evidence; xoa log: rm " + rel(base) + ".log")
        return 2
    print("  bi mat trong log: khong")
    if a.luu:
        title = f"# Lab {lab} — {a.luu} ({datetime.date.today():%Y-%m-%d}), {versions()}".rstrip(", ")
        note = ("# Chạy bằng scripts/lab-check.py: trích nguyên văn mọi khối ```bash của README, tuần tự trong một phiên zsh -i\n"
                "# (rc của người dùng); mỗi lệnh: \"$ lệnh\" → output → [exit=mã thời gian].\n")
        open(dst, "w", encoding="utf-8").write(title + "\n" + note + "\n" + text)
        print(f"  da luu {rel(dst)}")
    print(f"  -> doi chieu tung muc 'Mong đợi' trong {rel(readme)} voi log")
    return 0


if __name__ == "__main__":
    sys.exit(main())
