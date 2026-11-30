# Lab 12 — Agent đầu tiên

> Trạng thái: ✅ xong (bước F trên UI chưa làm — phiên chạy tự động không có trình duyệt) · Ngày: 2026-11-29 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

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
| 1 | Agent có **4** condition: Accepted, ResolvedRefs, Compatible, Ready | `operations/debug#read-the-readiness-conditions` | A | ❌ thấy **5**: thêm `EgressPoliciesApplied` (đứng thứ 2) |
| 2 | Condition là chuỗi: tầng hỏng đầu tiên ghi lý do thật, mọi tầng sau `Blocked` | `operations/debug#read-the-readiness-conditions` | C | ✅ `blocked by ResolvedRefs` / `blocked by Compatible` |
| 3 | `Accepted` chỉ bao giờ là `True`; sai cú pháp bị chặn lúc admission | `operations/debug#read-the-readiness-conditions` | D | ✅ cả 4 agent hỏng vẫn `Accepted=True`; 2 lỗi cú pháp bị API chặn |
| 4 | Thiếu WorkerPool → `ResolvedRefs=False`, reason `WorkerPoolNotFound` | `agents/agent-harness#check-that-an-agent-can-run` | C | ✅ `WorkerPool "kagent/pool-khong-ton-tai" not found` |
| 5 | Harness đặt biến dành riêng (`SSL_CERT_FILE`…) → `Compatible=False`, `conflicts with gateway trust` | `agents/agent-harness#environment-variables-on-an-actor` | C | ✅ reason `ActorTemplateInvalid` |
| 6 | `harnessRef` chỉ trỏ tới Harness cùng namespace | CRD `Agent` (chỉ có `name`) | E | ✅ `resolve Harness "default/kagent-default": not found` |
| 7 | Biến `spec.env` của Harness có trong Actor | `agents/agent-harness#environment-variables-on-an-actor` | B | ✅ `printenv` trong sandbox ra đúng giá trị |
| 8 | Mỗi runtime mặc định 1 CPU / 1 GiB | `charts/kagent/values.yaml` (`config.runtimeDefaults`) | B | ✅ ActorTemplate `resources.limits`: `cpuMillicores 1000`, `memoryBytes 1073741824` — trang `operations/tune-agent-substrate` nói ActorTemplate không ghi CPU/RAM là **sai** |
| 9 | Harness và AgentTemplate không có status riêng — Agent báo thay | `agents/agent-harness#check-that-an-agent-can-run` | A | ✅ `status=` rỗng |
| 10 | Xoá Agent không xoá Session của nó | `ui/launch-ui#explore-the-ui` | G | ✅ Session vẫn `READY`, xoá được sau đó |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `get-started/your-first-agent`, `agents/declarative-agents`, `agents/agent-harness`, `about/core-concepts`
- `operations/debug#read-the-readiness-conditions`, `ui/launch-ui`

## Chuẩn bị

- kagent đã cài (`./scripts/kagent-setup.sh`), `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- **Terminal 1** — port-forward cố định tới controller, để chạy suốt lab. CLI vẫn chạy khi thiếu nó (cổng 8083 trống thì CLI tự mở `kubectl port-forward` tạm cho từng lệnh — `get-started/your-first-agent`), nhưng port-forward cố định giúp mỗi lệnh nhanh hơn và số đo thời gian không lẫn thời gian mở port-forward:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
  Terminal này in nhiều dòng `E… portforward.go… Error copying from remote stream to local connection … broken pipe` — vô hại (CLI/grpcurl đóng kết nối sớm, lệnh vẫn chạy đúng). Chỉ chạy lại khi lệnh port-forward đã **thoát** về dấu nhắc.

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

- `condition met`, Ready sau vài giây (lab 12 đo được 2,2 s, 3,6 s, 3,9 s); nếu đây là agent đầu tiên ngay sau khi cài lại thì có thể 30–40 s (lab 10 đo 29 s và 36 s) — `--timeout=300s` dư sức
- `cond` in **5** dòng, tất cả `True` — thứ tự Accepted, EgressPoliciesApplied, ResolvedRefs, Compatible, Ready (docs nói 4 condition → ghi kết quả cho nhận định 1)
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

- Session khoảng 100 ms; lượt 1 là một lời chào tiếng Việt sau vài giây (đo được 1,1–1,4 s; API Gemini có lúc chậm hơn nhiều). Gặp `Error 503 … high demand` thì chạy lại lệnh `invoke`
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

Mong đợi (nhận định 3) — 2 lỗi `is invalid`: `spec.template: … exactly one of the fields in [inline ref] must be set` và `spec: … exactly one of the fields in [kagent codex claude byo] must be set`.

### E — `harnessRef` chỉ trong cùng namespace

```bash
kubectl explain agents.spec.harnessRef --api-version=api.kagent.dev/v1alpha3 | sed -n '/FIELDS/,$p'
kubectl apply -f $M/03-khac-namespace.yaml
sleep 15
cond lab12-khac-namespace default
```

Mong đợi (nhận định 6): `explain` chỉ có trường `name`. Agent ở namespace `default` báo `ResolvedRefs=False` — không tìm thấy Harness `kagent-default` trong `default` (có thể kèm lỗi ModelConfig khác namespace, vì ModelConfig mặc định chỉ cho phép cùng namespace — ghi lại nguyên văn).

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

Mong đợi: `spec` có đúng cấu trúc như Agent ở bước A (`template.ref` + `harnessRef`) — UI tạo một Agent CR bình thường. Ghi lại: UI có hiện condition không, có cho tạo/sửa Template và Harness không, hội thoại trên UI có hiện trong `kagent agent session list` không.

### G — Xoá Agent thì Session còn không

```bash
SID=$(kagent agent session create --agent lab12-agent -o json | jq -r '.session.id'); echo $SID
kubectl -n kagent delete agents.api.kagent.dev lab12-agent
kagent agent session list
del "$SID"
```

Mong đợi (nhận định 10): sau khi xoá Agent, `session list` vẫn còn Session `$SID` của `kagent/lab12-agent`.

## Kết quả

Chạy 2026-11-29 trên kagent 1.0.1 / Substrate 1.0.0, lệnh nguyên văn — [evidence](evidence/2026-11-29-chay.txt).

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | Ready sau **2 215 ms**; 5 condition đều `True`; `desired` = `latest`; `warnings` rỗng; Harness `status=` rỗng | ✅ (Ready nhanh hơn khoảng ghi trước) |
| B | Session 109 ms; lượt 1 `Xin chào!` sau 1 228 ms; `printenv` ra `xin chao tu Harness lab12`; ActorTemplate 1 CPU / 1 GiB, image `golang-adk@sha256:d3b1151d…`, 11 biến môi trường | ✅ |
| C | thiếu Harness → `ReferenceResolutionFailed`; sai pool → `WorkerPoolNotFound`; biến cấm → `Compatible=False [ActorTemplateInvalid]`; tầng sau đều `Blocked`, `Accepted=True` | ✅ |
| D | 2 lỗi `is invalid`: `exactly one of the fields in [inline ref]`, `exactly one of the fields in [kagent codex claude byo]` | ✅ |
| E | `harnessRef` chỉ có `name`; Agent ở `default` báo `resolve Harness "default/kagent-default": not found` (chỉ lỗi đầu tiên, không kèm lỗi ModelConfig) | ✅ |
| F | UI trả HTTP 200 (`<title>kagent</title>`); thao tác tạo agent trên UI **chưa làm** (không có trình duyệt) | ⏭️ |
| G | Xoá Agent, Session của nó vẫn `READY` trong `session list`, xoá được sau đó | ✅ |

**Vòng kiểm 1 — 2026-11-29**: trình chạy trích **nguyên văn mọi khối lệnh** của README, chạy tuần tự trong `zsh -i` với rc của máy này (noclobber, extendedglob, `cat`=`bat`), port-forward chạy nền — [evidence](evidence/2026-11-29-vong1.log). A–E, G và Dọn dẹp khớp Mong đợi, không phải sửa lệnh nào (F vẫn bỏ qua): Ready 3 643 ms; Session 87 ms; lượt 1 `Xin chào!` sau 1 257 ms; C, D, E cho đúng các thông báo như lần đầu.

**Vòng kiểm 2 — 2026-11-29** (xác nhận, cùng cách chạy; cả chuỗi lab 10 → 14 từ cluster trống) — [evidence](evidence/2026-11-29-vong2.log): A–E, G và Dọn dẹp khớp Mong đợi, không phải sửa lệnh nào: Ready 3 896 ms; Session 93 ms; lượt 1 `Xin chào!` sau 1 424 ms.

**Vòng kiểm 3 — 2026-11-30** (chuỗi xác nhận lab 10 → 14, chạy bằng [`scripts/lab-check.py`](../../scripts/lab-check.py)) — [evidence](evidence/2026-11-30-vong3.log): A–E, G và Dọn dẹp khớp về chức năng: Ready 3 188 ms; Session 84 ms; lượt 1 sau **1 109 ms** — README ghi "khoảng 1,5–9 s", lệch từ các vòng trước (1,2–1,4 s) mà chưa bắt được → sửa.

**Vòng kiểm 4 — 2026-11-30** (vòng cuối của chuỗi xác nhận 10 → 14, `scripts/lab-check.py`) — [evidence](evidence/2026-11-30-vong4.log): A–E, G và Dọn dẹp khớp Mong đợi, không phải sửa gì: Ready 7 641 ms; Session 93 ms; lượt 1 sau 1 335 ms.

## Lỗi gặp khi chạy và cách sửa

Mọi lỗi gặp khi làm theo README, kể cả lỗi của người chạy, kèm cách đã xử lý. Loại: **hướng dẫn** (README sai/thiếu) · **script** · **sản phẩm** (kagent/docs) · **môi trường** (cluster, shell, provider) · **người chạy**.

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| 29/11 lần đầu | A | Ready sau 2,2 s, README ghi "4–20 s" | mong đợi ước lượng từ lab 10, 11 | sửa thành "2–20 s"; vòng kiểm 1 nới thành "2–30 s" vì agent đầu tiên ngay sau khi cài đo được 29 s (lab 10) | hướng dẫn (mong đợi) |
| 29/11 lần đầu | F | không làm được bước UI | phiên chạy tự động không có trình duyệt | để người dùng tự làm, ghi ⏭️ | — (bỏ qua) |
| vòng kiểm 2 | A (Mong đợi) | agent smoke của lab 10 vòng 2 Ready sau 35,7 s, vượt mức "tới 29 s" ghi ở đây | thêm số đo mới | ghi "agent đầu tiên sau khi cài lại: 30–40 s"; agent của lab 12 vẫn vài giây | hướng dẫn (mong đợi) |
| vòng kiểm 1 | Terminal 1 | 14 dòng `E… Error copying from remote stream to local connection … broken pipe` | client (CLI, grpcurl) đóng kết nối sớm — vô hại, lệnh vẫn chạy đúng | ghi chú dưới khối Terminal 1: chỉ chạy lại khi port-forward đã thoát | hướng dẫn (thiếu giải thích) |
| vòng kiểm 2 | Terminal 1 | README ngụ ý lệnh `kagent` cần port-forward ở Terminal 1 | CLI tự mở `kubectl port-forward` tạm khi cổng 8083 trống (docs `get-started/your-first-agent`; thấy khi chạy CLI lúc không có port-forward) | sửa lời giải thích: port-forward cố định để nhanh và để số đo không lẫn thời gian mở port-forward | hướng dẫn (giải thích) |
| vòng kiểm 3 (30/11) | B | lượt 1 sau 1,1 s, README ghi "khoảng 1,5–9 s" (vòng 1, 2 cũng đã 1,2–1,4 s — bỏ sót khi đối chiếu) | khoảng ước lượng từ lab 11 | ghi "vài giây (đo được 1,1–1,4 s)" | hướng dẫn (mong đợi) |
| vòng kiểm 4 (30/11) | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Agent đầu tiên chạy trong vài giây; condition dạng chuỗi chỉ thẳng tầng hỏng (Harness, WorkerPool, biến môi trường)
- Lỗi cú pháp bị chặn ngay ở API; Agent CR bình thường, dễ diff và GitOps
- Tài nguyên Actor (1 CPU / 1 GiB), image, biến môi trường đọc được từ ActorTemplate

**Nhược điểm / giới hạn**

- Docs liệt kê 4 condition, thực tế 5 (`EgressPoliciesApplied`); docs vận hành nói sai về CPU/RAM của ActorTemplate
- Mỗi lần chỉ báo lỗi đầu tiên — sửa xong một tầng mới thấy tầng sau
- `harnessRef` không qua được namespace → mỗi namespace cần Harness riêng

**Tradeoff**

- Tách Harness/AgentTemplate/Agent: linh hoạt (một template nhiều runtime), đổi lại 3 tài nguyên cho một agent

**Nên dùng khi / Không nên dùng khi**

- Nên: quản lý agent bằng YAML/GitOps, cần chẩn đoán qua status như workload Kubernetes khác

**Điểm** (✅ có evidence, phần định nghĩa agent)

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | — | 4 | — | — | 4 | — | — | — |

- T1 = 3: API v1alpha3 nhưng hành vi ổn định, khớp docs trừ số condition và trang vận hành về CPU/RAM
- T3 = 4: condition chỉ đúng tầng hỏng, message rõ (tên Harness/WorkerPool/biến); thiếu là chỉ báo lỗi đầu tiên
- T6 = 4: từ YAML tới câu trả lời đầu tiên trong vài giây, không cần hiểu Substrate

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| `apply` → Agent Ready | bước A (`kubectl wait`) | 5 | 2 215 ms · 3 643 ms · 3 896 ms · 3 188 ms · 7 641 ms | Talos homelab, gVisor |
| Tạo Session | bước B | 5 | 109 ms · 87 ms · 93 ms · 84 ms · 93 ms | |
| Lượt hỏi đầu tiên | bước B | 5 | 1 228 ms · 1 257 ms · 1 424 ms · 1 109 ms · 1 335 ms | Gemini `gemini-3.5-flash-lite` |

## Rút ra

- Cập nhật ma trận (AG-01, AG-03, AG-04, AG-07, AG-08, RT-08, IF-01), `docs/01-khai-niem-cot-loi.md`, `docs/troubleshooting.md`

## Câu hỏi mở

- Bước F (UI): UI có hiện condition, có tạo/sửa Template và Harness được không, hội thoại trên UI có vào `session list` không
- Controller nhận cả Agent ở namespace `default` (đã có condition) — phạm vi namespace mà controller theo dõi: lab 51

## Dọn dẹp

```bash
kubectl delete -f $M/01-harness-template-agent.yaml -f $M/02-pha-condition.yaml -f $M/03-khac-namespace.yaml --ignore-not-found
kubectl -n kagent delete agents.api.kagent.dev lab12-ui --ignore-not-found
kagent agent session list          # còn Session nào (kể cả hội thoại trên UI) thì: del <ID>
# Đóng port-forward ở terminal 1 và 3 (Ctrl-C)
```
