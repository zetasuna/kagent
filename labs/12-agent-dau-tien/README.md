# Lab 12 — Agent đầu tiên

> Trạng thái: ⬜ hướng dẫn sẵn sàng, chưa chạy · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Tạo Harness + AgentTemplate + Agent bằng YAML và bằng UI
- Hiểu từng condition của Agent kiểm tra gì — cố ý làm hỏng từng tầng để thấy
- Đo thời gian từ `kubectl apply` tới `Ready` và tới câu trả lời đầu tiên

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `AG-01`, `AG-02`, `AG-03`, `AG-04`, `AG-07`, `AG-08`, `RT-08`, `IF-01` · Use case: tất cả

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Agent có **4** condition: Accepted, ResolvedRefs, Compatible, Ready | `operations/debug#read-the-readiness-conditions` | A | 📄 (lab 11 đã thấy thêm `EgressPoliciesApplied`) |
| 2 | Condition là chuỗi: tầng hỏng đầu tiên ghi lý do thật, mọi tầng sau `Blocked` | `operations/debug#read-the-readiness-conditions` | C | 📄 |
| 3 | `Accepted` chỉ bao giờ là `True`; sai cú pháp bị chặn lúc admission | `operations/debug#read-the-readiness-conditions` | D | 📄 |
| 4 | Thiếu WorkerPool → `ResolvedRefs=False`, reason `WorkerPoolNotFound` | `agents/agent-harness#check-that-an-agent-can-run` | C | 📄 |
| 5 | Harness đặt biến dành riêng (`SSL_CERT_FILE`…) → `Compatible=False`, `conflicts with gateway trust` | `agents/agent-harness#environment-variables-on-an-actor` | C | 📄 |
| 6 | `harnessRef` chỉ trỏ tới Harness cùng namespace | CRD `Agent` (chỉ có `name`) | E | 📄 |
| 7 | Biến `spec.env` của Harness có trong Actor | `agents/agent-harness#environment-variables-on-an-actor` | B | 📄 |
| 8 | Mỗi runtime mặc định 1 CPU / 1 GiB | `charts/kagent/values.yaml` (`config.runtimeDefaults`) | B | 📄 (lab 11 đã thấy trong ActorTemplate) |
| 9 | Harness và AgentTemplate không có status riêng — Agent báo thay | `agents/agent-harness#check-that-an-agent-can-run` | A | 📄 |
| 10 | Xoá Agent không xoá Session của nó | `ui/launch-ui#explore-the-ui` | G | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `get-started/your-first-agent`, `agents/declarative-agents`, `agents/agent-harness`, `about/core-concepts`
- `operations/debug#read-the-readiness-conditions`, `ui/launch-ui`

## Chuẩn bị
- kagent đã cài (`./scripts/kagent-setup.sh`), `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/12-agent-dau-tien/manifests
  ms() { date +%s%3N; }    # thời điểm hiện tại (mili giây)
  # In mọi condition của một Agent: cond <ten> [namespace]
  cond() { kubectl -n "${2:-kagent}" get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  # Xoá Session, thử lại vì ngay sau một lượt Session còn bận suspend/checkpoint
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  ```

## Các bước
Chạy **theo thứ tự**: C, G dùng tài nguyên của A.

### A — Tạo bằng YAML, đo tới Ready, đọc condition
```bash
kubectl apply -f $M/01-harness-template-agent.yaml
t=$(ms); kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab12-agent --timeout=300s; echo "Ready sau $(( $(ms) - t )) ms"
cond lab12-agent
kubectl -n kagent get agents.api.kagent.dev lab12-agent -o jsonpath='desired={.status.desiredRevision}{"\n"}latest={.status.latestSuccessfulRevision}{"\n"}warnings={.status.warnings}{"\n"}'
kubectl -n kagent get harnesses.api.kagent.dev lab12-harness -o jsonpath='status={.status}{"\n"}'
```
Mong đợi:
- `condition met`, Ready sau khoảng 4–20 s (lần trước đo được 4,2–20,0 s)
- `cond` in **5** dòng, tất cả `True` — thứ tự Accepted, EgressPoliciesApplied, ResolvedRefs, Compatible, Ready
  (docs nói 4 condition → ghi kết quả cho nhận định 1)
- `desired` = `latest` (cùng một mã revision); `warnings` rỗng
- Harness: `status=` rỗng (nhận định 9)

### B — Câu trả lời đầu tiên, biến môi trường, tài nguyên của Actor
```bash
t=$(ms); SID=$(kagent agent session create --agent lab12-agent -o json | jq -r '.session.id'); echo "Session sau $(( $(ms) - t )) ms: $SID"
t=$(ms); kagent agent invoke --session "$SID" --task "Say hi in Vietnamese"; echo "Luot 1 sau $(( $(ms) - t )) ms"
kagent agent invoke --session "$SID" --task "Run this exact shell command with your bash tool and return only its raw output: printenv LAB12_LOI_CHAO"
T=$(kubectl ate get actor-template --atespace kagent 2>/dev/null | awk '$2 ~ /^lab12-(agent|template)-/ {print $2; exit}'); echo "ActorTemplate: $T"
kubectl ate get actor-template "$T" --atespace kagent -o json 2>/dev/null | jq '{limits: .resources.limits, image: .containers[0].image, env: [.containers[0].env[].name]}'
del "$SID"
```
Mong đợi:
- Session khoảng 100 ms; lượt 1 là một lời chào tiếng Việt sau khoảng 1,5–9 s. Gặp `Error 503 … high demand` thì chạy lại lệnh `invoke`
- `xin chao tu Harness lab12` (nhận định 7)
- `cpuMillicores: "1000"`, `memoryBytes: "1073741824"` = 1 CPU / 1 GiB (nhận định 8); image `golang-adk@sha256:d3b1151d…` (của 1.0.1)
- `env` có `LAB12_LOI_CHAO` cùng các biến kagent tự thêm: `GOOGLE_API_KEY` (placeholder), `SSL_CERT_FILE`…, `KAGENT_BOOTSTRAP_JSON`, `OTEL_RESOURCE_ATTRIBUTES`

### C — Làm hỏng từng tầng condition
```bash
kubectl apply -f $M/02-pha-condition.yaml
sleep 20
for a in lab12-thieu-harness lab12-sai-pool lab12-env-cam; do echo "== $a"; cond $a; done
```
Mong đợi (nhận định 2, 4, 5) — tìm dòng `False` **đầu tiên không phải `Blocked`**:
- `lab12-thieu-harness`: `ResolvedRefs=False`, thông báo Harness `harness-khong-ton-tai` không tìm thấy; `Compatible`, `Ready` = `Blocked`
- `lab12-sai-pool`: `ResolvedRefs=False [WorkerPoolNotFound]`
- `lab12-env-cam`: `ResolvedRefs=True`, `Compatible=False` với `runtime environment "SSL_CERT_FILE" conflicts with gateway trust`; `Ready` = `Blocked`
- Cả ba: `Accepted=True`

### D — Sai cú pháp: bị chặn trước khi thành object (không tạo gì)
```bash
kubectl apply --dry-run=server -f $M/04-sai-cu-phap.yaml
```
Mong đợi (nhận định 3) — 2 lỗi `is invalid`:
`spec.template: … exactly one of the fields in [inline ref] must be set` và
`spec: … exactly one of the fields in [kagent codex claude byo] must be set`.

### E — `harnessRef` chỉ trong cùng namespace
```bash
kubectl explain agents.spec.harnessRef --api-version=api.kagent.dev/v1alpha3 | sed -n '/FIELDS/,$p'
kubectl apply -f $M/03-khac-namespace.yaml
sleep 15
cond lab12-khac-namespace default
```
Mong đợi (nhận định 6): `explain` chỉ có trường `name`. Agent ở namespace `default` báo `ResolvedRefs=False` — không tìm thấy
Harness `kagent-default` trong `default` (có thể kèm lỗi ModelConfig khác namespace, vì ModelConfig mặc định chỉ cho phép cùng
namespace — ghi lại nguyên văn).

### F — Tạo agent bằng UI
```bash
# Terminal 3
kubectl -n kagent port-forward svc/kagent-ui 8082:8080     # mở http://localhost:8082
```
Trên UI:
1. Trang **Agents** → xem 3 tab **Agents**, **Templates**, **Harnesses**: phải thấy `lab12-template`, `lab12-harness`, `kagent-default`…
2. Tab **Agents** → tạo Agent mới tên `lab12-ui`, chọn template `lab12-template`, harness `kagent-default`.
3. Mở hội thoại với `lab12-ui`, gửi `Say hi`.

Rồi ở terminal 2:
```bash
kubectl -n kagent get agents.api.kagent.dev lab12-ui -o yaml | yq '.spec'
cond lab12-ui
```
Mong đợi: `spec` có đúng cấu trúc như Agent ở bước A (`template.ref` + `harnessRef`) — UI tạo một Agent CR bình thường. Ghi lại: UI
có hiện condition không, có cho tạo/sửa Template và Harness không, hội thoại trên UI có hiện trong `kagent agent session list` không.

### G — Xoá Agent thì Session còn không
```bash
SID=$(kagent agent session create --agent lab12-agent -o json | jq -r '.session.id'); echo $SID
kubectl -n kagent delete agents.api.kagent.dev lab12-agent
kagent agent session list
del "$SID"
```
Mong đợi (nhận định 10): sau khi xoá Agent, `session list` vẫn còn Session `$SID` của `kagent/lab12-agent`.

## Kết quả
*(điền sau khi chạy — dán output vào `evidence/`, ghi số đo vào bảng dưới)*

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | | |
| B | | |
| C | | |
| D | | |
| E | | |
| F | | |
| G | | |

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
-

**Nhược điểm / giới hạn**
-

**Tradeoff**
-

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| `apply` → Agent Ready | bước A (`kubectl wait`) | | | |
| Tạo Session | bước B | | | |
| Lượt hỏi đầu tiên | bước B | | | Gemini `gemini-3.5-flash-lite` |

## Rút ra
- Cập nhật ma trận (AG-01, AG-03, AG-04, AG-07, AG-08, RT-08, IF-01), `docs/01-khai-niem-cot-loi.md`, `docs/troubleshooting.md`

## Câu hỏi mở
-

## Dọn dẹp
```bash
kubectl delete -f $M/01-harness-template-agent.yaml -f $M/02-pha-condition.yaml -f $M/03-khac-namespace.yaml --ignore-not-found
kubectl -n kagent delete agents.api.kagent.dev lab12-ui --ignore-not-found
kagent agent session list          # còn Session nào (kể cả hội thoại trên UI) thì: del <ID>
# Đóng port-forward ở terminal 1 và 3 (Ctrl-C)
```
