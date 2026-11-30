# Lab 24 — Human-in-the-loop

> Trạng thái: ✅ xong (trừ bước H trên UI) · Ngày: 2026-11-30 (4 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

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
| 1 | CLI không bật extension HITL → in `Input required to continue this Session.` và dừng; task kẹt `INPUT_REQUIRED` | `agents/human-in-the-loop#client-support` | B | ✅ CLI in câu pause rồi `Input required to continue this Session.`; task `INPUT_REQUIRED` |
| 2 | Gửi **không** có header `A2A-Extensions` → pause chỉ có text, không `metadata`/`id` → không ai trả lời được | `agents/human-in-the-loop#request-the-extension` (WARNING) | B | ✅ `hitl: null`, không có `id` → không trả lời được; ConfigMap còn nguyên |
| 3 | Pause không có hint → text `Approval is required for tool(s): <tool>` | `agents/human-in-the-loop#pause-kinds` | B, C | ❌ câu thật: `Please approve or reject the tool call k8s_delete_resource() by responding with a FunctionResponse with an expected ToolConfirmation payload.` (metadata cũng có trường `hint` chứa câu này) |
| 4 | Có header → `tool_approval_request` gồm `tools[]` (`id`, `name`, `args`); duyệt → tool chạy, task `COMPLETED` | `#approve-or-reject-a-tool`, `#resume-a-paused-task` | C | ✅ `tools[]` có `id`, `call_id`, `name`, `args`; duyệt → `COMPLETED`, ConfigMap bị xoá (`text` của phản hồi rỗng) |
| 5 | Trong lúc chờ, Actor bị suspend, Worker được giải phóng | `#resume-a-paused-task` | C | ✅ Actor `ACTOR_STATE_SUSPENDED`, `WORKER POD` `<none>` trong lúc chờ duyệt |
| 6 | Từ chối kèm `rejection_reason` → tool không chạy, agent nhận lý do | `#approve-or-reject-a-tool` | D | ✅ `COMPLETED`, tool không chạy (ConfigMap còn); không đọc được câu trả lời qua `SendMessage` để kiểm agent có nhắc lý do |
| 7 | Duyệt gắn với **binding**, không với tên tool: tool đọc ở binding không có `requireApproval` chạy ngay | `#configure-a-binding` | E | ✅ tool đọc ở binding không có `requireApproval` chạy thẳng `COMPLETED`, `hitl: null` |
| 8 | `ask_user` → `ask_user_request` có `questions`/`choices`; trả lời bằng `ask_user_response` cùng `id` | `#answer-a-question` | F | ✅ `id` `adk-…`, `questions[{question, choices, multiple}]`; trả lời → `COMPLETED`; CLI chỉ in câu hỏi |
| 9 | Subagent dừng xin duyệt → yêu cầu có khối `nested` (`subagent_name`, `tools`) | `#agents-bound-as-tools` | G | ❌ không có `nested`: metadata chỉ `hint`, `tools`, `type`; sau khi từ chối, agent còn hỏi lại bằng `ask_user` |
| 10 | UI duyệt được — bảng Client support **không** liệt kê UI, nhưng mã nguồn UI v1.0.1 có `ui/src/api/chat/hitl.ts` | mã nguồn | H | ❓ |
| 11 | `disableAskUser` gỡ `ask_user` khỏi mọi agent; `requireApproval` vẫn dừng như cũ | `#disable-questions` | I | ✅ revision mọi agent đổi; `lab24-ops` không còn `ask_user`; `lab24-hoi` trả lời thẳng; `requireApproval` vẫn dừng |

MCP client nhận pause dưới dạng elicitation: để cho lab 43 (MCP client).

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/human-in-the-loop`, `examples/a2a-agents#when-an-agent-needs-a-person`
- Cấu trúc payload (docs chỉ tả bằng lời): `go/api/a2a/hitl.go` trong kagent v1.0.1 — request `{type, hint?, tools: [{id, call_id, name, args}], nested?: {subagent_name, task_id, context_id, tools}}`, response `{type: "tool_approval_response", approvals: [{id, approved, rejection_reason?}]}` (số phần tử phải bằng số tool)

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
  export PATH=$PWD/.runs/grpcurl:$PATH      # grpcurl tải ở lab 14 (vô hại nếu đã cài bằng dnf)
  M=labs/24-human-in-the-loop/manifests
  C=oci://ghcr.io/kagent-dev/kagent/helm/kagent
  B=.runs/lab24; mkdir -p $B                                   # phản hồi gần nhất lưu ở $B/last.json
  HX=https://kagent.dev/extensions/hitl/v1
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent trong Session mới rồi xoá Session. Gặp 429 (key free tier: 15 request/phút, agent dùng tool gọi model nhiều lần
  # mỗi lượt) hoặc 503 (Google quá tải) thì chờ 60 s (hết một cửa sổ quota) rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  cms() { kubectl -n lab24 get configmaps -o name | grep cau-hinh | tr '\n' ' '; echo; }
  actors() { kubectl ate get actors --atespace kagent 2>/dev/null | awk 'NR == 1 || /lab24/'; }
  # --- client A2A qua gRPC ---
  # a2a <json> [hitl]: gửi SendMessage (thêm header extension nếu có tham số 2), lưu phản hồi, in tóm tắt
  a2a() { local h=(-H 'A2A-Version: 1.0'); [ -n "$2" ] && h+=(-H "A2A-Extensions: $HX")
    grpcurl -plaintext "${h[@]}" -d "$1" localhost:8083 lf.a2a.v1.A2AService/SendMessage >| $B/last.json; xem; }
  # xem: tóm tắt $B/last.json — task, Session (ctx), trạng thái, text, payload HITL
  xem() { jq -c --arg x "$HX" '(.task // .) | {task: .id, ctx: .contextId, state: .status.state, text: ([.status.message.parts[]?.text] | join(" ") | .[0:300]), hitl: .status.message.metadata[$x]}' $B/last.json; }
  # gui1 <agent> "<tin nhan>" [hitl]: mở Session mới
  gui1() { a2a "$(jq -nc --arg t "kagent/$1" --arg id "$(uuidgen)" --arg m "$2" --arg x "$HX" --arg e "${3:-}" '{tenant: $t, message: {messageId: $id, role: "ROLE_USER", parts: [{text: $m}]}} | if $e != "" then .message.extensions = [$x] else . end')" "${3:-}"; }
  # gui <agent> "<tin nhan>" [hitl]: như gui1; task FAILED vì 429/503 (quota free tier, Google quá tải) thì xoá Session đó,
  # chờ 60 s rồi gửi lại (tối đa 4 lần)
  gui() { local i; for i in 1 2 3 4; do gui1 "$@"; jq -e '(.task // .) | .status.state == "TASK_STATE_FAILED" and ([.status.message.parts[]?.text] | join(" ") | test("Error (429|503)"))' $B/last.json >/dev/null || return 0; del "$(ctx)"; echo "(Gemini 429/503 - cho 60 s roi gui lai)"; sleep 60; done; }
  # tiep <agent> '<payload>': trả lời task đang chờ trong $B/last.json (cùng taskId, contextId)
  tiep() { a2a "$(jq -c --arg t "kagent/$1" --arg id "$(uuidgen)" --arg x "$HX" --argjson p "$2" '(.task // .) as $k | {tenant: $t, message: {messageId: $id, role: "ROLE_USER", taskId: $k.id, contextId: $k.contextId, extensions: [$x], metadata: {($x): $p}, parts: [{text: "response"}]}}' $B/last.json)" hitl; }
  # duyet <agent> true|false ["ly do"]: quyết định mọi tool trong yêu cầu (dùng nested.tools nếu có)
  duyet() { tiep "$1" "$(jq -c --arg x "$HX" --argjson ok "$2" --arg r "${3:-}" '{type: "tool_approval_response", approvals: [(.task // .).status.message.metadata[$x] | (.nested.tools // .tools)[] | {id, approved: $ok} + (if $r != "" then {rejection_reason: $r} else {} end)]}' $B/last.json)"; }
  # chon <agent> "<dap an>": trả lời ask_user_request
  chon() { tiep "$1" "$(jq -c --arg x "$HX" --arg a "$2" '{type: "ask_user_response", id: (.task // .).status.message.metadata[$x].id, answers: [{answer: [$a]}]}' $B/last.json)"; }
  ctx() { jq -r '(.task // .).contextId' $B/last.json; }      # Session ID của phản hồi gần nhất
  ```
  Các helper `gui`/`tiep`/`duyet`/`chon` đã chạy thử trong zsh và bash với `grpcurl` giả và phản hồi mẫu (kể cả `nested`): JSON gửi đi đúng cấu trúc ở trên.

## Các bước

Chạy **theo thứ tự**: B–H dùng agent và ConfigMap của A; I đổi cấu hình Helm.

### A — Tạo đối tượng và agent

```bash
kubectl apply -f $M/01-doi-tuong.yaml -f $M/02-agents.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab24-ops agents.api.kagent.dev/lab24-hoi agents.api.kagent.dev/lab24-cha --timeout=300s
cms
grpcurl -plaintext -H 'A2A-Version: 1.0' -d '{"tenant":"kagent/lab24-ops"}' localhost:8083 lf.a2a.v1.A2AService/GetExtendedAgentCard | jq '.capabilities.extensions'
```

Mong đợi: 3 agent Ready (hai binding tới cùng `kagent-tool-server` được chấp nhận trên Harness kagent); 3 ConfigMap `cau-hinh-cu-1..3`; agent card khai báo extension `https://kagent.dev/extensions/hitl/v1`.

### B — Client không bật extension

```bash
ask lab24-ops "Delete the configmap cau-hinh-cu-1 in namespace lab24."
cms
gui lab24-ops "Delete the configmap cau-hinh-cu-1 in namespace lab24."
cms
del $(ctx)
```

Mong đợi (nhận định 1–3):

- CLI in `Please approve or reject the tool call k8s_delete_resource() by responding with a FunctionResponse with an expected ToolConfirmation payload. (k8s_delete_resource)` rồi `Input required to continue this Session.` và dừng (docs ghi câu `Approval is required for tool(s): …` — khác thực tế)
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
- Sau `duyet … true`: `TASK_STATE_COMPLETED` (`text` **rỗng** — phản hồi `SendMessage` không kèm câu trả lời của agent); `cms` còn `cau-hinh-cu-2`, `cau-hinh-cu-3`

### D — Từ chối kèm lý do

```bash
gui lab24-ops "Delete the configmap cau-hinh-cu-2 in namespace lab24." hitl
duyet lab24-ops false "Khong xoa: cau-hinh-cu-2 van dang duoc ung dung billing dung."
cms
del $(ctx)
```

Mong đợi (nhận định 6): `COMPLETED` (`text` rỗng như C) và **không** xoá: `cms` vẫn còn `cau-hinh-cu-2`. Nếu agent gọi lại tool và dừng lần nữa (`INPUT_REQUIRED`) → ghi lại, rồi `duyet lab24-ops false "Khong."`.

### E — Tool đọc không bị dừng

```bash
gui lab24-ops "List the configmaps in namespace lab24." hitl
del $(ctx)
```

Mong đợi (nhận định 7): thẳng `TASK_STATE_COMPLETED`, `hitl: null` — không dừng chờ duyệt vì `k8s_get_resources` nằm ở binding không có `requireApproval` (`text` rỗng như C).

### F — `ask_user`

```bash
gui lab24-hoi "Scale the web deployment to 3 replicas." hitl
chon lab24-hoi staging
del $(ctx)
ask lab24-hoi "Scale the web deployment to 3 replicas."
```

Mong đợi (nhận định 8):

- `INPUT_REQUIRED`, `hitl` = `{"type":"ask_user_request","id":"adk-…","questions":[{"question":"Which environment?","choices":["development","staging","production"],"multiple":false}]}`; `text` là chính câu hỏi
- Sau `chon … staging`: `COMPLETED` (`text` rỗng như C)
- Qua CLI: in câu hỏi rồi `Input required to continue this Session.`

### G — Pause của subagent

```bash
gui lab24-cha "Delete the configmap cau-hinh-cu-3 in namespace lab24." hitl
jq --arg x "$HX" '(.task // .).status.message.metadata[$x].nested | {subagent_name, task_id, tools: [.tools[]?.name]}' $B/last.json
duyet lab24-cha false "Chi thu nested, khong xoa."
cms
del $(ctx)
```

Mong đợi (nhận định 9): docs nói có `nested.subagent_name` = `cleaner` — thực tế metadata chỉ có `hint`, `tools`, `type` (`nested` = `null`, đã thấy 30/11); `tools` vẫn là `k8s_delete_resource` với tham số đầy đủ. Từ chối → `cau-hinh-cu-3` còn; agent có thể hỏi lại bằng `ask_user` (`INPUT_REQUIRED`) — `del $(ctx)` dọn luôn.

### H — Duyệt trên UI (tuỳ chọn)

Terminal 3: `kubectl -n kagent port-forward svc/kagent-ui 8082:8080`, mở <http://localhost:8082>, chọn agent `lab24-ops`, gõ `Delete the configmap cau-hinh-cu-3 in namespace lab24.` Mong đợi (nhận định 10): UI hiện yêu cầu duyệt với tên tool và tham số, có nút duyệt/từ chối. Bấm **từ chối** → `cms` còn `cau-hinh-cu-3`. Chụp màn hình vào `evidence/`. Nếu UI chỉ hiện text và không có nút → UI không hỗ trợ.

### I — Tắt `ask_user` toàn cục

```bash
rv() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{.status.latestSuccessfulRevision}'; }
R=$(rv lab24-hoi); R2=$(rv lab24-ops)
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set config.runtimeDefaults.builtinTools.disableAskUser=true
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
```

Controller restart → chạy lại port-forward ở terminal 1, rồi:

```bash
for i in $(seq 60); do [ "$(rv lab24-hoi)" != "$R" ] && [ "$(rv lab24-ops)" != "$R2" ] && break; sleep 5; done; echo "revision lab24-hoi: $R -> $(rv lab24-hoi); lab24-ops: $R2 -> $(rv lab24-ops)"
# Hỏi lab24-ops: prompt của lab24-hoi nhắc tên ask_user nên model sẽ tự kể ra dù tool đã tắt
ask lab24-ops "List the exact names of every tool you can call, one per line, nothing else."
gui lab24-hoi "Scale the web deployment to 3 replicas." hitl; del $(ctx)
gui lab24-ops "Delete the configmap cau-hinh-cu-3 in namespace lab24." hitl
duyet lab24-ops false "Chi thu, khong xoa."; del $(ctx)
```

Mong đợi (nhận định 11): revision của cả hai agent đổi (cấu hình runtime nằm trong revision); danh sách tool của `lab24-ops` có `k8s_delete_resource`, `k8s_get_resources` và built-in, **không còn** `ask_user`; `lab24-hoi` trả lời thẳng (`COMPLETED`, `hitl: null`) dù prompt bắt hỏi; `lab24-ops` vẫn dừng `INPUT_REQUIRED` với `tool_approval_request`. (Đừng hỏi danh sách tool của `lab24-hoi`: prompt nhắc tên `ask_user` nên model vẫn kể ra — đã gặp 30/11.)

### Trả cấu hình về mặc định

```bash
source .env && ./scripts/kagent-setup.sh
```

Chạy lại port-forward ở terminal 1.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log) (hỏng vì hết quota ngày), [vòng 3](evidence/2026-11-30-vong3.log), [vòng 4](evidence/2026-11-30-vong4.log). Vòng 1–2: `gemini-3.5-flash-lite`; vòng 3–4: `gemini-3.1-flash-lite`.

| Bước | Thấy gì (vòng 4) | Khớp mong đợi? |
|---|---|:---:|
| A | đối tượng `lab24`, 3 ConfigMap, 3 agent Ready; agent card khai extension HITL | ✅ |
| B | CLI và client không header: câu pause của ADK, `hitl: null`; ConfigMap còn đủ | ✅ (câu chữ khác docs) |
| C | `tool_approval_request` có tham số; Actor suspend; duyệt → `COMPLETED`, mất `cau-hinh-cu-1` | ✅ |
| D | từ chối kèm lý do → `COMPLETED`, `cau-hinh-cu-2` còn | ✅ |
| E | tool đọc → `COMPLETED`, `hitl: null` | ✅ |
| F | `ask_user_request` → trả `staging` → `COMPLETED`; CLI in câu hỏi | ✅ |
| G | subagent: metadata không có `nested`; từ chối → agent hỏi lại bằng `ask_user`; `cau-hinh-cu-3` còn | ✅ (không có `nested`) |
| H | UI — chưa làm (cần trình duyệt) | ⏭️ |
| I | revision đổi; không còn `ask_user`; `lab24-hoi` không hỏi được nữa; `requireApproval` vẫn dừng | ✅ (vòng 4) |

Phản hồi `SendMessage` (gRPC, không stream) của task `COMPLETED` có `status.message` **rỗng** và `history` chỉ có tin của người dùng; `GetTask` thử không ra câu trả lời → cách đọc câu trả lời qua gRPC để lab 42.

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| trước vòng 1 | Chuẩn bị | `grpcurl` không có trong `PATH` của terminal mới | tải ở lab 14 vào `.runs/grpcurl/` | thêm `export PATH` vào Terminal 2 | hướng dẫn |
| vòng 1 | B | câu pause khác README (`Approval is required…`) | runtime dùng câu mặc định của ADK | sửa Mong đợi, nhận định 3 ❌ | hướng dẫn (mong đợi) · sản phẩm (docs) |
| vòng 1 | C–F | `text` của phản hồi `COMPLETED` luôn rỗng | phản hồi `SendMessage` không kèm câu trả lời | kiểm kết quả bằng `cms`; sửa Mong đợi | hướng dẫn (mong đợi) |
| vòng 1 | G | `nested` = `null` | runtime không gửi khối `nested` (docs nói có) | ghi ❌ nhận định 9, sửa Mong đợi | sản phẩm (docs) |
| vòng 1 | I | sau `disableAskUser`, danh sách tool vẫn có `ask_user`; vài lượt 429 | `sleep 30` chưa chắc đủ để revision mới dựng xong; quota 15 request/phút | chờ revision đổi thật; `gui` tự gửi lại khi 429/503 | hướng dẫn |
| vòng 2 | mọi bước | 20 task `FAILED`: `… requests per day limit exceeded … limit: 500 … retry in 11h…` | hết quota **ngày** của `gemini-3.5-flash-lite` | người dùng chọn đổi model mặc định sang `gemini-3.1-flash-lite` (chạy lab bằng `GEMINI_MODEL=gemini-3.1-flash-lite`) | môi trường |
| vòng 3 | I | revision đã đổi mà `lab24-hoi` vẫn kể `ask_user` | prompt của `lab24-hoi` nhắc tên tool → model tự kể (thực tế không gọi được) | hỏi danh sách tool ở `lab24-ops`; chờ revision cả hai agent | hướng dẫn |
| vòng 4 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Duyệt theo binding: tool đọc chạy thẳng, tool ghi dừng chờ; Actor suspend trong lúc chờ (không giữ Worker)
- `ask_user` có lựa chọn, trả lời theo `id`; tắt toàn cục được (`disableAskUser`)

**Nhược điểm / giới hạn**

- Client phải bật extension `A2A-Extensions`; CLI không duyệt được — chỉ dừng
- Docs lệch: câu pause khác, subagent không có khối `nested` (không biết tool thuộc subagent nào)
- Phản hồi `SendMessage` của task hoàn tất không kèm câu trả lời (phải dùng cách khác để đọc)

**Tradeoff**

- Duyệt theo binding (không theo tên tool): linh hoạt trên Harness kagent, nhưng codex/claude không cho tách một server thành 2 binding
- Chờ người duyệt không tốn Worker (Actor suspend), nhưng client không bật extension sẽ để task kẹt mãi

**Nên dùng khi / Không nên dùng khi**

- Nên: đặt `requireApproval` cho mọi tool ghi của agent vận hành (UC01), client tự viết hoặc UI
- Không nên: dựa vào CLI cho luồng có duyệt; dùng subagent khi cần biết ai xin duyệt

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 4 | 3 | — | 4 | 2 | — | — | — |

- T1 = 3: cơ chế chạy đúng; 2/11 nhận định lệch docs (câu pause, `nested`)
- T2 = 4: tool ghi bị chặn tới khi người duyệt; lý do từ chối đi kèm
- T3 = 3: trạng thái `INPUT_REQUIRED` rõ; nhưng câu trả lời không có trong phản hồi
- T5 = 4: A2A extension chuẩn, có cả duyệt lẫn hỏi
- T6 = 2: phải tự viết client A2A (grpcurl + jq), CLI không hỗ trợ

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian từ `duyet` tới `COMPLETED` (gồm resume Actor) | bước C, `[exit=… s]` của `duyet` | 3 | 1,4 s · 1,4 s · ~1,5 s | Gemini flash-lite |

## Rút ra

- Cập nhật ma trận (TL-10, TL-03), `docs/10-bao-mat.md` (duyệt tool ghi), UC01, UC02

## Câu hỏi mở

- Đọc câu trả lời của task đã hoàn tất qua gRPC thế nào (`SendStreamingMessage`?) — lab 42
- UI có duyệt được không (bước H) — người dùng tự thử

## Dọn dẹp

```bash
kagent agent session list          # còn Session nào thì: del <ID>
kubectl delete -f $M/02-agents.yaml -f $M/01-doi-tuong.yaml --ignore-not-found
rm -rf $B
# Nếu chưa trả cấu hình về: source .env && ./scripts/kagent-setup.sh
# Đóng port-forward ở terminal 1 (và terminal 3 nếu mở UI)
```
