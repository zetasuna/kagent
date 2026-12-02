# Mock LLM tuong thich OpenAI Chat Completions cho lab 42-44: khong goi model that, khong ton token.
# Chi dung thu vien chuan cua Python. Chay: python3 mock-llm.py  (cong 8080, doi bang bien PORT)
#
# Tra loi theo tu khoa trong tin nhan cuoi cua nguoi dung:
#   HOI_NGUOI -> goi tool ask_user: agent dung lai hoi nguoi (human-in-the-loop)
#   CHAM      -> doi 30 giay roi moi tra loi (de thu huy task)
#   (khac)    -> "mock tra loi #<so tin nhan nguoi dung>: <tin nhan>"
# Sau khi tool tra ket qua -> "mock nhan ket qua tool <ten>: <ket qua>"
# Moi lan goi bao usage co dinh: prompt 1000 (200 cached), completion 50, total 1050.
#
# POST /webhook: nhan callback (push notification) va ghi lai. Tham so tren URL de gia ben nhan:
#   ?ma=<so>   -> tra ma HTTP do (3xx kem Location: /webhook?bi-chuyen=1)   ?cham=<giay> -> doi roi moi tra loi
# Callback co "Authorization: Bearer <JWT>" (controller dat khoa ky) -> kiem nhu docs dan ben nhan: chu ky Ed25519
# theo JWKS lay tu issuer tin cay (bien PUSH_ISSUER), iss, aud = dung URL da dang ky, con han, claim taskId = taskId
# trong body. Sai bat ky dieu nao -> 401. Chi ghi ket qua kiem va cac claim, KHONG ghi token.
# Moi request ghi mot dong JSON ra stdout (xem bang kubectl logs). Khong ghi gia tri API key: chi ghi header
# Authorization thuoc loai nao - "placeholder" (agent tu gui), "key-gia" (dung bang bien KEY_MONG_DOI, tuc egress
# gateway da thay placeholder bang key trong Secret), "jwt", "khac" hoac "khong-co".
# Header la JWT (vd. Actor token khi ModelConfig dat actorJwt - lab 50): ghi cac claim (KHONG ghi token, KHONG kiem
# chu ky); neu audience co "kagent-agent-info" thi goi AgentIdentityService/ResolveAgentIdentity cua controller bang
# gRPC-web (HTTP/1.1) voi chinh token do va ghi cac chuoi doc duoc cua ket qua.
import base64
import hashlib
import json
import os
import signal
import sys
import time
import uuid
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MODEL_TRA_VE = "mock-model-1-2026"     # ten model bao trong phan hoi (khac ten trong request)
USAGE = {"prompt_tokens": 1000, "completion_tokens": 50, "total_tokens": 1050,
         "prompt_tokens_details": {"cached_tokens": 200},
         "completion_tokens_details": {"reasoning_tokens": 0}}


PUSH_ISSUER = os.environ.get("PUSH_ISSUER", "http://kagent-controller.kagent.svc.cluster.local:8083")

# --- Ed25519 (RFC 8032), chi phan kiem chu ky, thuan Python theo ma tham khao cua RFC ---
_P = 2**255 - 19
_L = 2**252 + 27742317777372353535851937790883648493
_D = -121665 * pow(121666, _P - 2, _P) % _P
_I = pow(2, (_P - 1) // 4, _P)


def _x_tu_y(y, dau):
    xx = (y * y - 1) * pow(_D * y * y + 1, _P - 2, _P) % _P
    x = pow(xx, (_P + 3) // 8, _P)
    if (x * x - xx) % _P:
        x = x * _I % _P
    if (x * x - xx) % _P:
        return None
    if x & 1 != dau:
        x = _P - x
    return x


def _giai_diem(b):
    y = int.from_bytes(b, "little")
    dau = y >> 255
    y &= (1 << 255) - 1
    if y >= _P:
        return None
    x = _x_tu_y(y, dau)
    if x is None or (x == 0 and dau):
        return None
    return (x, y, 1, x * y % _P)


def _cong(a, b):
    x1, y1, z1, t1 = a
    x2, y2, z2, t2 = b
    A = (y1 - x1) * (y2 - x2) % _P
    B = (y1 + x1) * (y2 + x2) % _P
    C = t1 * 2 * _D * t2 % _P
    D = z1 * 2 * z2 % _P
    E, F, G, H = B - A, D - C, D + C, B + A
    return (E * F % _P, G * H % _P, F * G % _P, E * H % _P)


def _nhan(s, a):
    q = (0, 1, 1, 0)
    while s:
        if s & 1:
            q = _cong(q, a)
        a = _cong(a, a)
        s >>= 1
    return q


def _bang(a, b):
    return (a[0] * b[2] - b[0] * a[2]) % _P == 0 and (a[1] * b[2] - b[1] * a[2]) % _P == 0


_GY = 4 * pow(5, _P - 2, _P) % _P
_GX = _x_tu_y(_GY, 0)
_G = (_GX, _GY, 1, _GX * _GY % _P)


def ed25519_kiem(khoa, tin, chu_ky):
    if len(khoa) != 32 or len(chu_ky) != 64:
        return False
    a, r = _giai_diem(khoa), _giai_diem(chu_ky[:32])
    s = int.from_bytes(chu_ky[32:], "little")
    if a is None or r is None or s >= _L:
        return False
    h = int.from_bytes(hashlib.sha512(chu_ky[:32] + khoa + tin).digest(), "little") % _L
    return _bang(_nhan(s, _G), _cong(r, _nhan(h, a)))


def _b64url(s):
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


def lay_jwks():
    # {kid: khoa cong khai 32 byte}; controller chua co khoa ky -> 404 -> {}
    try:
        with urllib.request.urlopen(PUSH_ISSUER.rstrip("/") + "/.well-known/jwks.json", timeout=5) as r:
            ds = json.loads(r.read()).get("keys", [])
        return {k.get("kid"): _b64url(k["x"]) for k in ds if k.get("kty") == "OKP" and k.get("crv") == "Ed25519"}
    except Exception as e:
        return {"_loi": str(e)[:100]}


def kiem_callback(auth, url, body):
    phan = auth[7:].strip().split(".")
    kq = {"hop_le": False}
    try:
        h, p, ck = json.loads(_b64url(phan[0])), json.loads(_b64url(phan[1])), _b64url(phan[2])
    except Exception:
        kq["loi"] = "khong doc duoc JWT"
        return kq
    kq.update(alg=h.get("alg"), kid=h.get("kid"), iss=p.get("iss"), aud=p.get("aud"), sub=p.get("sub"),
              song_giay=(p["exp"] - p["iat"]) if isinstance(p.get("exp"), int) and isinstance(p.get("iat"), int) else None,
              claim=sorted(p))
    jwks = lay_jwks()
    if "_loi" in jwks:
        kq["loi_jwks"] = jwks["_loi"]
    khoa = jwks.get(h.get("kid"))
    kq["chu_ky"] = bool(khoa) and h.get("alg") == "EdDSA" and ed25519_kiem(khoa, (phan[0] + "." + phan[1]).encode(), ck)
    kq["iss_dung"] = p.get("iss") == PUSH_ISSUER
    aud = p.get("aud")
    kq["aud_dung"] = url in (aud if isinstance(aud, list) else [aud])
    kq["con_han"] = isinstance(p.get("exp"), (int, float)) and p["exp"] > time.time()
    tid = (body.get("statusUpdate") or {}).get("taskId") if isinstance(body, dict) else None
    kq["taskId_dung"] = p.get("taskId") is not None and p.get("taskId") == tid
    kq["hop_le"] = all(kq[k] for k in ("chu_ky", "iss_dung", "aud_dung", "con_han", "taskId_dung"))
    return kq


def ghi(**kv):
    kv["t"] = time.strftime("%H:%M:%S")
    print(json.dumps(kv, ensure_ascii=False), flush=True)


def giai_jwt(tok):
    # Tra ve (header, payload) cua JWT; khong kiem chu ky. Khong phai JWT -> (None, None)
    try:
        h, p, _ = tok.split(".")
        f = lambda s: json.loads(base64.urlsafe_b64decode(s + "=" * (-len(s) % 4)))
        return f(h), f(p)
    except Exception:
        return None, None


def _varint(b, i):
    v = s = 0
    while True:
        c = b[i]
        i += 1
        v |= (c & 0x7F) << s
        s += 7
        if c < 0x80:
            return v, i


def pb_chuoi(b, sau=0):
    # Giai protobuf toi thieu, khong can file .proto: tra ve cac chuoi chu trong cac field length-delimited
    # (de quy vao message con). Doan nao khong giai duoc -> None.
    kq, i = [], 0
    try:
        while i < len(b):
            tag, i = _varint(b, i)
            wt = tag & 7
            if wt == 0:
                _, i = _varint(b, i)
            elif wt == 1:
                i += 8
            elif wt == 5:
                i += 4
            elif wt == 2:
                n, i = _varint(b, i)
                phan = b[i:i + n]
                i += n
                try:
                    chu_ = phan.decode("utf-8")
                except UnicodeDecodeError:
                    chu_ = None
                if chu_ is not None and all(c.isprintable() or c in "\n\r\t" for c in chu_):
                    kq.append(chu_.strip()[:120])
                elif sau < 5:
                    kq.extend(pb_chuoi(phan, sau + 1) or [])
            else:
                return None
        return kq if i == len(b) else None
    except IndexError:
        return None


def hoi_danh_tinh(tok):
    # AgentIdentityService/ResolveAgentIdentity qua gRPC-web: message rong = khung 5 byte 0
    url = os.environ.get("KAGENT_API", "http://kagent-controller.kagent.svc.cluster.local:8083")
    req = urllib.request.Request(url + "/api/kagent.api.v1.AgentIdentityService/ResolveAgentIdentity",
                                 data=b"\x00\x00\x00\x00\x00", method="POST",
                                 headers={"Content-Type": "application/grpc-web+proto", "X-Grpc-Web": "1",
                                          "Authorization": "Bearer " + tok})
    try:
        body = urllib.request.urlopen(req, timeout=5).read()
    except Exception as e:
        return {"loi": str(e)[:120]}
    # gRPC-web: chuoi khung [co 1 byte][do dai 4 byte][du lieu]; co 0x80 = trailer (grpc-status...)
    kq, i = [], 0
    while i + 5 <= len(body):
        co, n = body[i], int.from_bytes(body[i + 1:i + 5], "big")
        du_lieu = body[i + 5:i + 5 + n]
        i += 5 + n
        if co & 0x80:
            kq += [d.strip() for d in du_lieu.decode("utf-8", "replace").split("\r\n") if d.strip()]
        else:
            kq += pb_chuoi(du_lieu) or ["(khong giai duoc protobuf)"]
    return kq


def loai_auth(auth):
    if not auth:
        return "khong-co"
    if "kagent-credential-injected" in auth:
        return "placeholder"
    if auth.startswith("Bearer ") and giai_jwt(auth[7:])[1]:
        return "jwt"
    if os.environ.get("KEY_MONG_DOI") and auth == "Bearer " + os.environ["KEY_MONG_DOI"]:
        return "key-gia"
    return "khac"


def chu(content):
    # content cua OpenAI co the la chuoi hoac danh sach phan {type, text}
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return " ".join(p.get("text", "") for p in content if isinstance(p, dict))
    return ""


def tra_loi(req):
    # Quyet dinh phan hoi: ("text", noi_dung) hoac ("tool", ten, arguments_json)
    msgs = req.get("messages") or []
    cuoi = msgs[-1] if msgs else {}
    if cuoi.get("role") == "tool":
        ten = cuoi.get("name") or "tool"
        for m in reversed(msgs):          # tim ten tool trong tool_calls cua assistant truoc do
            for tc in m.get("tool_calls") or []:
                if tc.get("id") == cuoi.get("tool_call_id"):
                    ten = tc.get("function", {}).get("name", ten)
        return ("text", "mock nhan ket qua tool %s: %s" % (ten, chu(cuoi.get("content"))[:120]))
    nguoi = [m for m in msgs if m.get("role") == "user"]
    van = chu(nguoi[-1].get("content")) if nguoi else ""
    ten_tool = [t.get("function", {}).get("name") for t in req.get("tools") or []]
    if "HOI_NGUOI" in van and "ask_user" in ten_tool:
        args = {"questions": [{"question": "Moi truong nao?", "choices": ["dev", "staging", "prod"], "multiple": False}]}
        return ("tool", "ask_user", json.dumps(args))
    if "CHAM" in van:
        time.sleep(30)
    return ("text", "mock tra loi #%d: %s" % (len(nguoi), van[:200]))


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):            # tat log mac dinh cua http.server
        pass

    def gui_json(self, code, obj):
        b = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def doc_body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n) if n else b""

    def do_GET(self):
        if self.path.rstrip("/").endswith("/models"):
            ghi(duong=self.path, loai="models")
            return self.gui_json(200, {"object": "list", "data": [{"id": "mock-model-1", "object": "model", "owned_by": "lab"}]})
        if self.path.startswith("/healthz"):
            return self.gui_json(200, {"ok": True})
        self.gui_json(404, {"error": "khong co " + self.path})

    def do_POST(self):
        try:
            self.xu_ly_post()
        except (BrokenPipeError, ConnectionResetError):
            # Ben goi da dong ket noi giua chung (vd. task bi huy) -> ghi lai thay vi in traceback
            ghi(loai="ben-goi-dong-ket-noi", tu=self.client_address[0], duong=self.path)

    def xu_ly_post(self):
        body = self.doc_body()
        if self.path.startswith("/webhook"):
            try:
                noi_dung = json.loads(body or b"{}")
            except ValueError:
                noi_dung = body.decode("utf-8", "replace")[:300]
            auth = self.headers.get("Authorization") or ""
            q = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
            url = "http://" + (self.headers.get("Host") or "") + self.path
            kiem = kiem_callback(auth, url, noi_dung) if auth.startswith("Bearer ") else None
            ghi(loai="webhook", tu=self.client_address[0], duong=self.path, co_chu_ky=auth.startswith("Bearer "),
                kiem=kiem, body=noi_dung)
            if q.get("cham"):
                time.sleep(float(q["cham"][0]))
            if q.get("ma"):
                ma = int(q["ma"][0])
                self.send_response(ma)
                if 300 <= ma < 400:
                    self.send_header("Location", "/webhook?bi-chuyen=1")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            if kiem is not None and not kiem["hop_le"]:
                return self.gui_json(401, {"error": "callback khong hop le"})
            return self.gui_json(200, {})
        if not self.path.rstrip("/").endswith("/chat/completions"):
            ghi(duong=self.path, loai="khong-ho-tro")
            return self.gui_json(404, {"error": {"message": "mock chi ho tro /chat/completions"}})
        req = json.loads(body or b"{}")
        auth = self.headers.get("Authorization") or ""
        he_thong = [chu(m.get("content")) for m in req.get("messages") or [] if m.get("role") in ("system", "developer")]
        nguoi = [m for m in req.get("messages") or [] if m.get("role") == "user"]
        cuoi = nguoi[-1].get("content") if nguoi else ""
        van_cuoi = chu(cuoi)
        kq = tra_loi(req)
        them = {}
        if loai_auth(auth) == "jwt":
            hd, pl = giai_jwt(auth[7:])
            aud = pl.get("aud") or []
            aud = aud if isinstance(aud, list) else [aud]
            them["jwt"] = {"alg": hd.get("alg"), "iss": pl.get("iss"), "sub": pl.get("sub"), "aud": aud,
                           "actor": pl.get("actor.ate.dev"), "song_giay": pl.get("exp", 0) - pl.get("iat", 0)}
            if "kagent-agent-info" in aud:
                them["jwt"]["danh_tinh"] = hoi_danh_tinh(auth[7:])
        ghi(**them, loai="chat", tu=self.client_address[0], duong=self.path, model=req.get("model"), stream=bool(req.get("stream")),
            so_tin=len(req.get("messages") or []),
            lich_su=[(m.get("role") or "?") + ": " + (chu(m.get("content")) or "(tool_calls)" if m.get("tool_calls") else chu(m.get("content")))[:48]
                     for m in req.get("messages") or [] if m.get("role") not in ("system", "developer")],
            tools=[t.get("function", {}).get("name") for t in req.get("tools") or []],
            system=(he_thong[0][:60] if he_thong else None),
            auth=loai_auth(auth),
            # tin nhan cuoi cua nguoi dung: loai tung phan (text, image_url...), do dai chu, 60 ky tu cuoi
            phan_tin_cuoi=[p.get("type") for p in cuoi if isinstance(p, dict)] if isinstance(cuoi, list) else ["chuoi"],
            dai_tin_cuoi=len(van_cuoi), duoi_tin_cuoi=van_cuoi[-60:],
            tra=kq[0], noi_dung=(kq[1] if kq[0] == "text" else kq[1] + " " + kq[2])[:120])
        cid = "chatcmpl-" + uuid.uuid4().hex[:12]
        now = int(time.time())
        if not req.get("stream"):
            if kq[0] == "text":
                msg = {"role": "assistant", "content": kq[1]}
                fin = "stop"
            else:
                msg = {"role": "assistant", "content": None,
                       "tool_calls": [{"id": "call_" + uuid.uuid4().hex[:8], "type": "function",
                                       "function": {"name": kq[1], "arguments": kq[2]}}]}
                fin = "tool_calls"
            return self.gui_json(200, {"id": cid, "object": "chat.completion", "created": now, "model": MODEL_TRA_VE,
                                       "choices": [{"index": 0, "message": msg, "finish_reason": fin}], "usage": USAGE})
        # Stream: Server-Sent Events, chunked transfer encoding
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()

        def su_kien(obj):
            d = ("data: " + (obj if isinstance(obj, str) else json.dumps(obj)) + "\n\n").encode()
            self.wfile.write(b"%x\r\n%s\r\n" % (len(d), d))
            self.wfile.flush()

        def manh(delta, fin=None):
            return {"id": cid, "object": "chat.completion.chunk", "created": now, "model": MODEL_TRA_VE,
                    "choices": [{"index": 0, "delta": delta, "finish_reason": fin}]}

        if kq[0] == "text":
            tu = kq[1].split(" ")
            phan = [" ".join(tu[i:i + 3]) + (" " if i + 3 < len(tu) else "") for i in range(0, len(tu), 3)]
            su_kien(manh({"role": "assistant", "content": ""}))
            for p in phan:
                su_kien(manh({"content": p}))
                time.sleep(0.2)
            su_kien(manh({}, "stop"))
        else:
            su_kien(manh({"role": "assistant", "content": None, "tool_calls": [
                {"index": 0, "id": "call_" + uuid.uuid4().hex[:8], "type": "function",
                 "function": {"name": kq[1], "arguments": ""}}]}))
            su_kien(manh({"tool_calls": [{"index": 0, "function": {"arguments": kq[2]}}]}))
            su_kien(manh({}, "tool_calls"))
        if (req.get("stream_options") or {}).get("include_usage"):
            su_kien({"id": cid, "object": "chat.completion.chunk", "created": now, "model": MODEL_TRA_VE,
                     "choices": [], "usage": USAGE})
        su_kien("[DONE]")
        self.wfile.write(b"0\r\n\r\n")
        self.wfile.flush()


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    ghi(loai="khoi-dong", cong=port, python=sys.version.split()[0])
    # Tien trinh PID 1 trong container bo qua SIGTERM neu khong co handler -> pod cu song them 30 giay
    # va giu ket noi keep-alive cua egress gateway. Thoat ngay khi nhan SIGTERM.
    signal.signal(signal.SIGTERM, lambda *a: sys.exit(0))
    ThreadingHTTPServer.daemon_threads = True
    ThreadingHTTPServer(("0.0.0.0", port), H).serve_forever()
