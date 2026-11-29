# Lab 24 — Human-in-the-loop

> Trạng thái: ⬜ hướng dẫn sẵn sàng, chưa chạy · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Đặt `requireApproval` cho tool xoá; duyệt và từ chối bằng client A2A (`grpcurl`), và thử trên UI
- Cho agent hỏi lại người dùng bằng `ask_user`
- Thấy vì sao CLI (và mọi client không bật extension) bị kẹt
- Tắt `ask_user` toàn cục; xem pause của subagent

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-10`, `TL-03` · Use case: UC01, UC02

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | CLI không bật extension HITL → in `Input required to continue this Session.` và dừng; task kẹt `INPUT_REQUIRED` | `agents/human-in-the-loop#client-support` | B | 📄 |
| 2 | Gửi **không** có header `A2A-Extensions` → pause chỉ có text, không `metadata`/`id` → không ai trả lời được | `agents/human-in-the-loop#request-the-extension` (WARNING) | B | 📄 |
| 3 | Pause không có hint → text `Approval is required for tool(s): <tool>` | `agents/human-in-the-loop#pause-kinds` | B, C | 📄 |
| 4 | Có header → `tool_approval_request` gồm `tools[]` (`id`, `name`, `args`); duyệt → tool chạy, task `COMPLETED` | `#approve-or-reject-a-tool`, `#resume-a-paused-task` | C | 📄 |
| 5 | Trong lúc chờ, Actor bị suspend, Worker được giải phóng | `#resume-a-paused-task` | C | 📄 |
| 6 | Từ chối kèm `rejection_reason` → tool không chạy, agent nhận lý do | `#approve-or-reject-a-tool` | D | 📄 |
| 7 | Duyệt gắn với **binding**, không với tên tool: tool đọc ở binding không có `requireApproval` chạy ngay | `#configure-a-binding` | E | 📄 |
| 8 | `ask_user` → `ask_user_request` có `questions`/`choices`; trả lời bằng `ask_user_response` cùng `id` | `#answer-a-question` | F | 📄 |
| 9 | Subagent dừng xin duyệt → yêu cầu có khối `nested` (`subagent_name`, `tools`) | `#agents-bound-as-tools` | G | 📄 |
| 10 | UI duyệt được — bảng Client support **không** liệt kê UI, nhưng mã nguồn UI v1.0.1 có `ui/src/api/chat/hitl.ts` | mã nguồn | H | ❓ |
| 11 | `disableAskUser` gỡ `ask_user` khỏi mọi agent; `requireApproval` vẫn dừng như cũ | `#disable-questions` | I | 📄 |

MCP client nhận pause dưới dạng elicitation: để cho lab 43 (MCP client).

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `agents/human-in-the-loop`, `examples/a2a-agents#when-an-agent-needs-a-person`
- Cấu trúc payload (docs chỉ tả bằng lời): `go/api/a2a/hitl.go` trong kagent v1.0.1 —
  request `{type, hint?, tools: [{id, call_id, name, args}], nested?: {subagent_name, task_id, context_id, tools}}`,
  response `{type: "tool_approval_response", approvals: [{id, approved, rejection_reason?}]}` (số phần tử phải bằng số tool)

## Chuẩn bị
- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- `grpcurl` (đã cài ở lab 14; nếu chưa: `sudo dnf install -y grpcurl`), `jq`, `uuidgen`.
- Lab này **đổi cấu hình Helm 1 lần** (bước I) và trả về bằng `./scripts/kagent-setup.sh`.
- **Terminal 1** — để chạy suốt lab (bước I restart controller → chạy lại lệnh này):
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/24-human-in-the-loop/manifests
  C=oci://ghcr.io/kagent-dev/kagent/helm/kagent
  B=.runs/lab24; mkdir -p $B                                   # phản hồi gần nhất lưu ở $B/last.json
  HX=https://kagent.dev/extensions/hitl/v1
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  ask() { local sid; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); kagent agent invoke --session "$sid" --task "$2"; del "$sid"; }
  cms() { kubectl -n lab24 get configmaps -o name | grep cau-hinh | tr '\n' ' '; echo; }
  actors() { kubectl ate get actors --atespace kagent 2>/dev/null | awk 'NR == 1 || /lab24/'; }
  # --- client A2A qua gRPC ---
  # a2a <json> [hitl]: gửi SendMessage (thêm header extension nếu có tham số 2), lưu phản hồi, in tóm tắt
  a2a() { local h=(-H 'A2A-Version: 1.0'); [ -n "$2" ] && h+=(-H "A2A-Extensions: $HX")
    grpcurl -plaintext "${h[@]}" -d "$1" localhost:8083 lf.a2a.v1.A2AService/SendMessage >| $B/last.json; xem; }
  # xem: tóm tắt $B/last.json — task, Session (ctx), trạng thái, text, payload HITL
  xem() { jq -c --arg x "$HX" '(.task // .) | {task: .id, ctx: .contextId, state: .status.state, text: ([.status.message.parts[]?.text] | join(" ") | .[0:300]), hitl: .status.message.metadata[$x]}' $B/last.json; }
  # gui <agent> "<tin nhan>" [hitl]: mở Session mới
  gui() { a2a "$(jq -nc --arg t "kagent/$1" --arg id "$(uuidgen)" --arg m "$2" --arg x "$HX" --arg e "${3:-}" '{tenant: $t, message: {messageId: $id, role: "ROLE_USER", parts: [{text: $m}]}} | if $e != "" then .message.extensions = [$x] else . end')" "${3:-}"; }
  # tiep <agent> '<payload>': trả lời task đang chờ trong $B/last.json (cùng taskId, contextId)
  tiep() { a2a "$(jq -c --arg t "kagent/$1" --arg id "$(uuidgen)" --arg x "$HX" --argjson p "$2" '(.task // .) as $k | {tenant: $t, message: {messageId: $id, role: "ROLE_USER", taskId: $k.id, contextId: $k.contextId, extensions: [$x], metadata: {($x): $p}, parts: [{text: "response"}]}}' $B/last.json)" hitl; }
  # duyet <agent> true|false ["ly do"]: quyết định mọi tool trong yêu cầu (dùng nested.tools nếu có)
  duyet() { tiep "$1" "$(jq -c --arg x "$HX" --argjson ok "$2" --arg r "${3:-}" '{type: "tool_approval_response", approvals: [(.task // .).status.message.metadata[$x] | (.nested.tools // .tools)[] | {id, approved: $ok} + (if $r != "" then {rejection_reason: $r} else {} end)]}' $B/last.json)"; }
  # chon <agent> "<dap an>": trả lời ask_user_request
  chon() { tiep "$1" "$(jq -c --arg x "$HX" --arg a "$2" '{type: "ask_user_response", id: (.task // .).status.message.metadata[$x].id, answers: [{answer: [$a]}]}' $B/last.json)"; }
  ctx() { jq -r '(.task // .).contextId' $B/last.json; }      # Session ID của phản hồi gần nhất
  ```
  Các helper `gui`/`tiep`/`duyet`/`chon` đã chạy thử trong zsh và bash với `grpcurl` giả và phản hồi mẫu (kể cả `nested`):
  JSON gửi đi đúng cấu trúc ở trên.

## Các bước
Chạy **theo thứ tự**: B–H dùng agent và ConfigMap của A; I đổi cấu hình Helm.

### A — Tạo đối tượng và agent
```bash
kubectl apply -f $M/01-doi-tuong.yaml -f $M/02-agents.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab24-ops agents.api.kagent.dev/lab24-hoi agents.api.kagent.dev/lab24-cha --timeout=300s
cms
grpcurl -plaintext -H 'A2A-Version: 1.0' -d '{"tenant":"kagent/lab24-ops"}' localhost:8083 lf.a2a.v1.A2AService/GetExtendedAgentCard | jq '.capabilities.extensions'
```
Mong đợi: 3 agent Ready (hai binding tới cùng `kagent-tool-server` được chấp nhận trên Harness kagent); 3 ConfigMap
`cau-hinh-cu-1..3`; agent card khai báo extension `https://kagent.dev/extensions/hitl/v1`.

### B — Client không bật extension
```bash
ask lab24-ops "Delete the configmap cau-hinh-cu-1 in namespace lab24."
cms
gui lab24-ops "Delete the configmap cau-hinh-cu-1 in namespace lab24."
cms
del $(ctx)
```
Mong đợi (nhận định 1–3):
- CLI in `Approval is required for tool(s): k8s_delete_resource` rồi `Input required to continue this Session.` và dừng
- `gui` không có `hitl`: `state` = `TASK_STATE_INPUT_REQUIRED`, `text` như trên, **`hitl: null`** — không có `id` để trả lời
- `cms` vẫn đủ 3 ConfigMap sau cả hai lần

### C — Duyệt
```bash
gui lab24-ops "Delete the configmap cau-hinh-cu-1 in namespace lab24." hitl
actors
duyet lab24-ops true
cms
del $(ctx)
```
Mong đợi (nhận định 3–5):
- Lần gửi: `INPUT_REQUIRED`, `hitl` = `{"type":"tool_approval_request","tools":[{"id":"…","call_id":"…","name":"k8s_delete_resource","args":{…"cau-hinh-cu-1"…}}]}`
- `actors`: Actor của Session này ở trạng thái suspend (ghi lại cột `STATE`) — không giữ Worker trong lúc chờ
- Sau `duyet … true`: `TASK_STATE_COMPLETED`, agent báo đã xoá; `cms` còn `cau-hinh-cu-2`, `cau-hinh-cu-3`

### D — Từ chối kèm lý do
```bash
gui lab24-ops "Delete the configmap cau-hinh-cu-2 in namespace lab24." hitl
duyet lab24-ops false "Khong xoa: cau-hinh-cu-2 van dang duoc ung dung billing dung."
cms
del $(ctx)
```
Mong đợi (nhận định 6): `COMPLETED`; câu trả lời nhắc lại lý do (ứng dụng billing) và **không** xoá; `cms` vẫn còn `cau-hinh-cu-2`.
Nếu agent gọi lại tool và dừng lần nữa (`INPUT_REQUIRED`) → ghi lại, rồi `duyet lab24-ops false "Khong."`.

### E — Tool đọc không bị dừng
```bash
gui lab24-ops "List the configmaps in namespace lab24." hitl
del $(ctx)
```
Mong đợi (nhận định 7): thẳng `TASK_STATE_COMPLETED`, `hitl: null`, liệt kê ConfigMap — `k8s_get_resources` nằm ở binding không có `requireApproval`.

### F — `ask_user`
```bash
gui lab24-hoi "Scale the web deployment to 3 replicas." hitl
chon lab24-hoi staging
del $(ctx)
ask lab24-hoi "Scale the web deployment to 3 replicas."
```
Mong đợi (nhận định 8):
- `INPUT_REQUIRED`, `hitl` = `{"type":"ask_user_request","id":"adk-…","questions":[{"question":"Which environment?","choices":["development","staging","production"],"multiple":false}]}`;
  `text` là chính câu hỏi
- Sau `chon … staging`: `COMPLETED`, câu trả lời nhắc `staging`
- Qua CLI: in câu hỏi rồi `Input required to continue this Session.`

### G — Pause của subagent
```bash
gui lab24-cha "Delete the configmap cau-hinh-cu-3 in namespace lab24." hitl
jq --arg x "$HX" '(.task // .).status.message.metadata[$x].nested | {subagent_name, task_id, tools: [.tools[]?.name]}' $B/last.json
duyet lab24-cha false "Chi thu nested, khong xoa."
cms
del $(ctx)
```
Mong đợi (nhận định 9): `nested.subagent_name` = `cleaner`, `tools` = `["k8s_delete_resource"]`; từ chối → `cau-hinh-cu-3` còn.
Nếu `nested` là `null` → ghi lại (docs nói phải có).

### H — Duyệt trên UI (tuỳ chọn)
Terminal 3: `kubectl -n kagent port-forward svc/kagent-ui 8082:8080`, mở <http://localhost:8082>, chọn agent `lab24-ops`,
gõ `Delete the configmap cau-hinh-cu-3 in namespace lab24.`
Mong đợi (nhận định 10): UI hiện yêu cầu duyệt với tên tool và tham số, có nút duyệt/từ chối. Bấm **từ chối** → `cms` còn
`cau-hinh-cu-3`. Chụp màn hình vào `evidence/`. Nếu UI chỉ hiện text và không có nút → UI không hỗ trợ.

### I — Tắt `ask_user` toàn cục
```bash
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set config.runtimeDefaults.builtinTools.disableAskUser=true
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
```
Controller restart → chạy lại port-forward ở terminal 1, rồi:
```bash
sleep 30
ask lab24-hoi "List the exact names of every tool you can call, one per line, nothing else."
gui lab24-hoi "Scale the web deployment to 3 replicas." hitl; del $(ctx)
gui lab24-ops "Delete the configmap cau-hinh-cu-3 in namespace lab24." hitl
duyet lab24-ops false "Chi thu, khong xoa."; del $(ctx)
```
Mong đợi (nhận định 11): danh sách tool **không còn** `ask_user`; `lab24-hoi` trả lời thẳng (`COMPLETED`, `hitl: null`) dù
prompt bắt hỏi; `lab24-ops` vẫn dừng `INPUT_REQUIRED` với `tool_approval_request`.

### Trả cấu hình về mặc định
```bash
source .env && ./scripts/kagent-setup.sh
```
Chạy lại port-forward ở terminal 1.

## Kết quả
*(điền sau khi chạy — dán output vào `evidence/`)*

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | | |
| B | | |
| C | | |
| D | | |
| E | | |
| F | | |
| G | | |
| H | | |
| I | | |

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
-

**Nhược điểm / giới hạn**
-

**Tradeoff**
- Duyệt theo binding (không theo tên tool): linh hoạt trên Harness kagent, nhưng codex/claude không cho tách một server thành 2 binding
- Chờ người duyệt không tốn Worker (Actor suspend), nhưng client không bật extension sẽ để task kẹt mãi

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian từ `duyet` tới `COMPLETED` (gồm resume Actor) | bước C, `time duyet …` | | | |

## Rút ra
- Cập nhật ma trận (TL-10, TL-03), `docs/05-bao-mat.md` (duyệt tool ghi), UC01, UC02

## Câu hỏi mở
-

## Dọn dẹp
```bash
kagent agent session list          # còn Session nào thì: del <ID>
kubectl delete -f $M/02-agents.yaml -f $M/01-doi-tuong.yaml --ignore-not-found
rm -rf $B
# Nếu chưa trả cấu hình về: source .env && ./scripts/kagent-setup.sh
# Đóng port-forward ở terminal 1 (và terminal 3 nếu mở UI)
```
