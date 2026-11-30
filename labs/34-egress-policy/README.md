# Lab 34 — EgressPolicy

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (4 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

## Mục tiêu

- Xác nhận default-deny cho Agent và Sandbox; cấp đích bằng EgressPolicy, thấy áp dụng ngay cho Session/Sandbox đang chạy
- Chèn credential từ Secret vào request đi ra (không vào sandbox); wildcard
- Chẩn đoán: condition `EgressPoliciesApplied`, log của egress gateway; luật origin của API

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `EG-01`, `EG-02`, `EG-03`, `EG-04`, `EG-05`, `MD-04` · Use case: UC03

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | API chặn origin là IP, có path, `*`, `https://*.com`; wildcard không được kèm credential; header `Host` không chở được credential | `agents/egress-policies#origin-format`, `#inject-a-credential` | A | ✅ 6 lỗi admission (IP, path, `*`, `https://*.com`, wildcard kèm credential, header `Host`) |
| 2 | Đích chưa cấp thì không ra được (Agent: `blocked`; Sandbox: lỗi phân giải tên) | `#grant-access-to-a-destination` | B, C | ✅ Agent `blocked`; Sandbox `pip` lỗi `NameResolutionError` / `No matching distribution` |
| 3 | Cấp qua `egressPolicyRefs` áp dụng cho Session/Sandbox **đang chạy**, không cần tạo lại | `#grant-access-to-a-destination` | B, C | ✅ sau `egressPolicyRefs` (5 s): Agent `reachable`, Sandbox `pip install` được — không tạo lại Session/Sandbox |
| 4 | Gateway thay header có sẵn bằng `prefix` + giá trị Secret; **không** thêm header client không gửi; giá trị không vào sandbox | `#inject-a-credential` | D | ✅ `Bearer token-gia-lab34` khi có header placeholder; không có header thì gateway không thêm; env không có giá trị. Giá trị có trong `/data/guest-logs/proc-….stdout` vì chương trình in lại phản hồi — Sandbox lưu stdout vào volume bền |
| 5 | Wildcard chỉ thay nhãn trái cùng: `*.github.com` khớp `api.github.com`, không khớp `github.com` | `#origin-format` | E | ✅ `api.github.com` reachable, `github.com` blocked |
| 6 | Policy thiếu/sai không làm Agent hết `Ready`; lỗi chỉ ở `EgressPoliciesApplied` (`EgressPolicyNotFound`, `InvalidEgressPolicy`, `EgressGrantConflict`) | `#troubleshoot-a-grant` | F | ✅ `EgressPolicyNotFound` / `InvalidEgressPolicy` (thiếu Secret) / `EgressGrantConflict`, Agent vẫn `Ready=True`; tên sai định dạng → **mọi** grant bị thu hồi |
| 7 | Agent chỉ chọn được EgressPolicy cùng namespace | `#access-control` | F | ✅ policy ở `lab34-khac` → `EgressPolicyNotFound` |
| 8 | Log `atenet-egress` (container `agentgateway`) ghi request bị chặn với `http.status=403`, `reason=Authorization` và host | `about/substrate-runtime/networking-and-egress#diagnose-a-denied-request` | G | ❌ không có dòng 403: đích không được phép bị chặn ở DNS (`enforce-in-atunnel`), request không tới gateway; được phép thì gateway có ~57 dòng về host đó |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/egress-policies`, `about/substrate-runtime/networking-and-egress`

## Chuẩn bị

- kagent đã cài, `FAIL: 0` ở verify (cần `config.sandboxes.guestImage` — script đã đặt). Chỉ cần key Gemini.
- Cluster ra được Internet: `pypi.org`, `httpbin.org` (trả lại header nhận được), `api.github.com`.
- `01-doi-tuong.yaml` tạo Secret `lab34-token` chứa token **giả** — httpbin.org sẽ thấy và in lại giá trị này.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/34-egress-policy/manifests
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # noi $S "cau hoi": hỏi tiếp trong Session có sẵn; gặp 429/503 thì chờ 60 s rồi hỏi lại (tối đa 4 lần)
  noi() { local out i; for i in 1 2 3 4; do out=$(kagent agent invoke --session "$1" --task "$2" 2>&1); printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  econd() { kubectl -n kagent get "$1" -o jsonpath='{range .status.conditions[?(@.type=="EgressPoliciesApplied")]}{.status} [{.reason}] {.message}{end}{"\n"}'; }
  rdy() { kubectl -n kagent get "$1" -o jsonpath='{range .status.conditions[?(@.type=="Ready")]}Ready={.status} [{.reason}]{end}{"\n"}'; }
  # refs <kind/ten> [policy...]: đặt egressPolicyRefs (không có policy = danh sách rỗng)
  refs() { local t=$1 j='[]'; shift; [ $# -gt 0 ] && j="[$(printf '{"name":"%s"},' "$@" | sed 's/,$//')]"
    kubectl -n kagent patch "$t" --type merge -p "{\"spec\":{\"egressPolicyRefs\":$j}}"; }
  # mo <host>: nhờ lab34-agent (Session $S) mở TCP tới host:443
  mo() { noi $S "Use your bash tool to run exactly this command, then reply with only its output: bash -c 'exec 3<>/dev/tcp/$1/443 && echo reachable || echo blocked'"; }
  # py '<code>': chạy Python trong Sandbox $SB
  py() { kagent sandbox exec $SB -- python -c "$1"; }
  AG=agents.api.kagent.dev/lab34-agent
  TP=sandboxtemplates.api.kagent.dev/lab34-python
  ```

## Các bước

Chạy **theo thứ tự**: B–G dùng Agent, Session `$S`, Sandbox `$SB` của các bước trước.

### A — Luật origin của API

```bash
kubectl apply --dry-run=server -f $M/03-api-tu-choi.yaml
```

Mong đợi (nhận định 1): 4 origin đầu lỗi `origin in body should match '^https?://…'`; wildcard kèm credential: `authentication requires an exact HTTP(S) origin`; header `Host`: `this header cannot carry an egress credential`.

### B — Agent: default-deny rồi cấp đích

```bash
kubectl apply -f $M/01-doi-tuong.yaml -f $M/02-policies.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab34-agent sandboxtemplates.api.kagent.dev/lab34-python --timeout=300s
S=$(kagent agent session create --agent lab34-agent -o json | jq -r '.session.id'); echo "S=$S"
mo pypi.org
refs $AG lab34-pypi; sleep 5; econd $AG
mo pypi.org
mo files.pythonhosted.org
```

Mong đợi (nhận định 2, 3): lần đầu `blocked`; sau khi chọn policy: `True [Applied] All requested egress grants are admitted`, và **cùng Session** `$S` giờ ra `reachable` cho cả hai host (nếu còn `blocked`, chờ vài giây rồi thử lại).

### C — Sandbox: default-deny rồi cấp đích

```bash
SB=$(kagent sandbox create lab34-python --request-id "lab34-$(uuidgen | cut -c1-8)" --ttl=30m -o json | jq -er '.id'); echo "SB=$SB"
kagent sandbox exec $SB -- pip install --quiet --target /data/pkgs six; echo "ma thoat: $?"
refs $TP lab34-pypi; sleep 5; econd $TP
kagent sandbox exec $SB -- pip install --quiet --target /data/pkgs six; echo "ma thoat: $?"
py 'import sys; sys.path.insert(0, "/data/pkgs"); import six; print("six", six.__version__)'
```

Mong đợi (nhận định 2, 3): lần đầu `pip` lỗi kiểu `Name or service not known`, mã thoát khác 0; sau khi template chọn policy, **cùng Sandbox** cài được `six` (không tạo lại Sandbox).

### D — Chèn credential từ Secret

```bash
refs $TP lab34-pypi lab34-httpbin; sleep 5; econd $TP
py 'import urllib.request, json
r = urllib.request.Request("https://httpbin.org/headers", headers={"X-Lab34-Token": "kagent-credential-injected"})
h = json.load(urllib.request.urlopen(r, timeout=20))["headers"]; print("co gui header:", h.get("X-Lab34-Token"))'
py 'import urllib.request, json
h = json.load(urllib.request.urlopen("https://httpbin.org/headers", timeout=20))["headers"]; print("khong gui header:", h.get("X-Lab34-Token"))'
kagent sandbox exec $SB -- sh -c 'env | grep -i -c token-gia-lab34; grep -r -l token-gia-lab34 /data 2>/dev/null; echo "so file: $(grep -r -l token-gia-lab34 /data 2>/dev/null | wc -l)"'
```

Mong đợi (nhận định 4): `co gui header: Bearer token-gia-lab34` (gateway thay placeholder bằng prefix + Secret); `khong gui header: None` (gateway không tự thêm); env đếm `0`. Trong `/data` có thể có file chứa giá trị — ghi lại đường dẫn: httpbin trả lại header đã chèn và chương trình in nó ra, nên giá trị nằm trong `/data/guest-logs/proc-….stdout` — Sandbox lưu stdout của mọi tiến trình vào volume bền; gateway không ghi gì vào Sandbox (vòng 2: `so file: 1`, đúng file log đó). Nếu Python lỗi chứng chỉ: client chưa tin CA của gateway — ghi lại (docs nói kagent cấp CA cho mọi Actor qua biến môi trường).

### E — Wildcard

```bash
refs $AG lab34-pypi lab34-wildcard; sleep 5; econd $AG
mo api.github.com
mo github.com
```

Mong đợi (nhận định 5): `api.github.com` → `reachable`; `github.com` → `blocked` (wildcard không khớp tên gốc).

### F — Lỗi chỉ lộ ở `EgressPoliciesApplied`

```bash
kubectl apply -f $M/04-loi.yaml
refs $AG lab34-khong-ton-tai; sleep 5; econd $AG; rdy $AG
refs $AG lab34-thieu-secret;  sleep 5; econd $AG; rdy $AG
refs $AG lab34-httpbin lab34-xung-dot; sleep 5; econd $AG
refs $AG lab34-o-namespace-khac; sleep 5; econd $AG
refs $AG lab34-pypi Node-Deps; sleep 5; econd $AG
mo pypi.org
```

Mong đợi (nhận định 6, 7):

- policy không tồn tại: `False [EgressPolicyNotFound]` nhưng `Ready=True`
- thiếu Secret: `False [InvalidEgressPolicy]`, message nêu Secret
- hai policy khác prefix cho cùng origin + header: `False [EgressGrantConflict]`
- policy ở namespace `lab34-khac`: `EgressPolicyNotFound` (chỉ tìm theo tên trong `kagent`)
- danh sách có tên sai định dạng `Node-Deps`: ghi lại — API từ chối patch, hoặc `False [InvalidEgressPolicy]` và **mọi** grant bị thu hồi (docs) → `mo pypi.org` ra `blocked`

### G — Log của egress gateway

```bash
# Được phép: request đi qua gateway, gateway có dòng log về pypi.org (DNS + kết nối)
refs $TP lab34-pypi; sleep 5; T=$(date -u +%Y-%m-%dT%H:%M:%SZ); py 'import urllib.request; urllib.request.urlopen("https://pypi.org", timeout=10); print("CO MANG")' 2>&1 | tail -2
sleep 2; kubectl -n ate-system logs deploy/atenet-egress -c agentgateway --since-time=$T | grep -c 'pypi.org'
# Bị chặn: không có dòng nào — chặn ở bước phân giải DNS (atunnel), request không tới gateway
refs $TP; sleep 5; T=$(date -u +%Y-%m-%dT%H:%M:%SZ); py 'import urllib.request; urllib.request.urlopen("https://pypi.org", timeout=10); print("CO MANG")' 2>&1 | tail -2
sleep 2; kubectl -n ate-system logs deploy/atenet-egress -c agentgateway --since-time=$T | grep -c 'pypi.org'
```

Mong đợi (nhận định 8): lần 1 `CO MANG` và hàng chục dòng (gateway phân giải DNS rồi chuyển tiếp; không có dòng HTTP vì không chèn credential); lần 2 tiến trình lỗi (`Error: sandbox process exited with code 1` — traceback đầy đủ là `Name or service not known`) và `0` dòng. Docs tả dòng `http.status=403 … reason=Authorization` ở gateway — trên bản cài này (`--dns-egress-policy=enforce-in-atunnel`) đích không được phép bị chặn từ DNS nên không có dòng 403 (kiểm 30/11; atelet/Worker cũng không ghi lần từ chối). Kiểu kiểm `bash /dev/tcp/…` của `mo` không để lại dòng log nào có tên host.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), model `gemini-3.1-flash-lite` — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log), [vòng 3](evidence/2026-11-30-vong3.log), [vòng 4](evidence/2026-11-30-vong4.log).

| Bước | Thấy gì (vòng 4) | Khớp mong đợi? |
|---|---|:---:|
| A | 6 lỗi admission | ✅ |
| B | Agent `blocked` → gắn policy → `reachable` (Session đang chạy) | ✅ |
| C | Sandbox `pip` lỗi → gắn policy → cài được `six 1.17.0` | ✅ |
| D | header được thay bằng `Bearer token-gia-lab34`; không gửi thì không thêm; env sạch; giá trị nằm trong log stdout ở `/data/guest-logs` | ✅ (Mong đợi đã sửa) |
| E | wildcard khớp `api.github.com`, không khớp `github.com` | ✅ |
| F | 5 lỗi chỉ lộ ở `EgressPoliciesApplied`, Agent vẫn Ready | ✅ |
| G | được phép: 57 dòng log; bị chặn: 0 dòng (chặn ở DNS) | ✅ (đổi cách kiểm) |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| vòng 1 | D | `grep -r token-gia-lab34 /data` đếm `1`, README chờ `0` | Sandbox lưu stdout của tiến trình vào `/data/guest-logs/` — chương trình in lại header do httpbin trả về | in đường dẫn file; sửa Mong đợi | hướng dẫn (mong đợi) · sản phẩm (lưu ý bảo mật) |
| vòng 1 | G | không có dòng `http.status=403` trong log gateway | đích bị chặn ở DNS (`enforce-in-atunnel`), request không tới gateway | đổi bước G: so số dòng log khi được phép / bị chặn; nhận định 8 ❌ | hướng dẫn · sản phẩm (docs) |
| vòng 2 | G | được phép mà vẫn `0` dòng `uri: https://pypi.org` | không chèn credential thì gateway không ghi dòng HTTP | tìm `pypi.org` thay vì `uri: …` | hướng dẫn |
| vòng 3 | G | vẫn `0` khi kiểm bằng agent (`bash /dev/tcp/…`) | kết nối TCP thô của `mo` không để lại dòng log có tên host | kiểm bằng HTTPS từ Sandbox `$SB` (57 so với 0) | hướng dẫn |
| vòng 4 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Default-deny thật (chặn từ DNS); cấp đích bằng EgressPolicy áp ngay cho Session/Sandbox đang chạy
- Chèn credential ở gateway, có xung đột thì giữ grant mới lại; luật origin chặt

**Nhược điểm / giới hạn**

- Lỗi policy không làm Agent hết Ready — phải nhìn `EgressPoliciesApplied`; một tên sai làm mất **mọi** grant
- Lần từ chối không được ghi log ở đâu (chặn ở DNS) → khó điều tra
- Stdout lưu trong `/data/guest-logs` có thể giữ giá trị bí mật mà dịch vụ ngoài trả lại

**Tradeoff**

- Default-deny + credential ở gateway: an toàn, nhưng mọi đích mới (kể cả host redirect) phải khai báo
- Lỗi policy không làm agent hết `Ready`: agent vẫn phục vụ, nhưng dễ không ai thấy grant không được áp dụng
- Namespace là ranh giới: ai sửa được Agent trong namespace là dùng được mọi policy (và credential) trong đó

**Nên dùng khi / Không nên dùng khi**

- Nên: mở đúng vài đích cho agent/sandbox, chèn API key ở gateway
- Không nên: cần audit mọi lần bị chặn (không có log từ chối)

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 4 | 2 | — | 4 | 3 | 2 | — | — |

- T1 = 3: 7/8 nhận định khớp; docs tả log 403 không có trên bản cài này
- T2 = 4: default-deny từ DNS, credential không vào Sandbox; lưu ý stdout lưu bền
- T3 = 2: lỗi chỉ ở một condition; không có log từ chối
- T5 = 4: origin + wildcard + chèn header từ Secret
- T6 = 3: khai báo gọn; dễ quên kiểm `EgressPoliciesApplied`
- T7 = 2: không quan sát được lần bị chặn

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian từ patch `egressPolicyRefs` tới khi Session đang chạy ra được | bước B, C (`sleep 5` rồi thử) | 8 | ≤ 5 s (lần thử ngay sau đều thành công) | Talos homelab |

## Rút ra

- Cập nhật ma trận (EG-01…EG-05, MD-04), `docs/10-bao-mat.md` (credential injection, ranh giới namespace), UC03

## Câu hỏi mở

- `actorJwt` cho đích nội bộ (cần một dịch vụ kiểm JWT — để lab 50)

## Dọn dẹp

```bash
kagent sandbox delete $SB
del $S
kubectl delete -f $M/04-loi.yaml -f $M/02-policies.yaml -f $M/01-doi-tuong.yaml --ignore-not-found
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
