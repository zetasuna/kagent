# Lab 43 — kagent MCP server

> Trạng thái: ✅ xong (4 vòng, vòng 2–4 sạch) · Ngày: 2026-12-01 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: **mock LLM của [lab 42](../42-a2a-grpc-api/)** — không gọi model thật · MCP client: `curl`

## Mục tiêu

- Gọi MCP server của kagent (`/mcp` trên cổng 8083) bằng `curl`: liệt kê tool, gọi agent, tiếp Session
- Gọi không chờ bằng extension tasks của MCP: hỏi lại, huỷ, trả lời agent khi nó dừng hỏi người (elicitation)
- Checkpoint và fork Session qua MCP
- Dùng sandbox tools qua MCP và đo các giới hạn 1 MiB

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IF-07`, `TL-07`, `SB-06`, `RT-03` · Use case: UC03

Lab dùng `curl` làm MCP client để thấy từng request. Claude Code, Cursor hay bất kỳ MCP client nào cũng nối được vào cùng URL `http://localhost:8083/mcp` (cách thêm: docs `examples/agents-via-mcp#connect-a-client`) — client đó tự gọi model của nó, nên lab không chạy phần này. Agent gọi agent khác qua RemoteMCPServer `kagent-api` (TL-07) đã kiểm ở [lab 22](../22-subagent/).

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | MCP server ở `/mcp` cổng 8083, Streamable HTTP, không giữ trạng thái (không cần `initialize`, không có MCP session), quảng bá extension `io.modelcontextprotocol/tasks` | `examples/agents-via-mcp#about-the-kagent-mcp-server` | B | ✅ không có `Mcp-Session-Id`; server `1.0.1` |
| 2 | 14 tool cho agent/Session/checkpoint, 13 sandbox tool, 2 prompt `sandbox-task`, `sandbox-recovery` | `examples/agents-via-mcp#mcp-tool-reference`, `sandboxes/mcp-clients` | B | ✅ 27 tool, 2 prompt |
| 3 | `invoke_agent` chặn tới khi agent xong lượt, trả câu trả lời kèm `session_id`, `task_id`, `context_id`; `session_id` tiếp Session cũ; phải có **đúng một** trong `agent`, `session_id` | `examples/agents-via-mcp#list-and-invoke-an-agent-by-using-curl`, `#mcp-tool-reference` | C | ✅ |
| 4 | `list_sessions` chỉ trả Session của danh tính đang gọi; header `X-User-Id` đổi danh tính | `examples/agents-via-mcp#list-and-invoke-an-agent` | C | ✅ |
| 5 | Khai extension tasks trong `_meta` → `invoke_agent` trả ngay task `v1.…` để hỏi lại; `tasks/get` thiếu khai báo → `-32021`; task đang chạy có `statusMessage` là bản ghi thô của task; `tasks/cancel` dừng task | `examples/agents-via-mcp#invoke-without-waiting` | D | ✅ trừ `statusMessage` = `null` khi đang chạy |
| 6 | Agent dừng hỏi người → task `input_required`, `inputRequests` là một `elicitation/create` (trường `response`, có `enum` theo lựa chọn); `tasks/update` `accept` → agent chạy tiếp; `decline` → agent được báo người từ chối; sai khoá → `-32602` | `examples/agents-via-mcp#answer-an-agents-question-by-using-curl`, `agents/human-in-the-loop#client-support` | E | ✅ cả `accept`, `decline`, sai khoá |
| 7 | `invoke_agent` chặn không hiện được câu hỏi: agent dừng thì lời gọi đó **chờ mãi** | `examples/agents-via-mcp#answer-an-agents-question` | E | ❌ trả ngay câu hỏi với `INPUT_REQUIRED`, không chờ; không trả lời được |
| 8 | Checkpoint ghim Session ở một turn: `expected_head_task_id` phải là turn mới nhất (Session đã đi tiếp, hoặc dùng ID `v1.` của tasks → `conversation advanced beyond the expected task`); `request_id` chống tạo trùng; fork tạo Session mới chạy lại transcript tới turn đã ghim | `examples/agents-via-mcp#checkpoint-a-session-by-using-curl` | F | ✅ cần chờ snapshot của lượt (~1 s) |
| 9 | Dọn dẹp: xoá checkpoint bằng `delete_session_checkpoint` | `examples/agents-via-mcp#clean-up` | F | ❌ còn fork thì báo `Checkpoint not found`; xoá fork trước |
| 10 | Sandbox tools: ghi file tối đa 1 MiB mỗi lần; đọc output tối đa 1 MiB mỗi lần (kèm offset để đọc tiếp); đọc file text 2.000 dòng hoặc 32 KiB mỗi trang; dòng dài quá 2.000 byte bị cắt `[line cut]` | `sandboxes/mcp-clients#limits` | G | ✅ đủ cả bốn giới hạn |
| 11 | File còn sau suspend/resume, còn handle của process thì không | `sandboxes/mcp-clients` (instructions của server) | G | ✅ |
| 12 | `list_sandboxes` chỉ trả Sandbox của người gọi | `sandboxes/mcp-clients#about-the-sandbox-tools-and-prompts` | G | ✅ |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `examples/agents-via-mcp`
- `sandboxes/mcp-clients`
- `agents/human-in-the-loop#client-support`

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh`, `./scripts/kagent-verify.sh` ra `FAIL: 0`. **Không cần key Gemini**: agent dùng mock LLM của lab 42 (bước A dựng lại nếu chưa có).
- `curl`, `jq`, `uuidgen`.
- **Terminal 1** — **bắt buộc** (curl gọi thẳng `localhost:8083`). Để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/43-kagent-mcp-server/manifests
  M42=labs/42-a2a-grpc-api/manifests
  B=.runs/lab43; mkdir -p $B
  AG='{"namespace":"kagent","name":"lab43-agent"}'
  META='{"io.modelcontextprotocol/clientCapabilities":{"extensions":{"io.modelcontextprotocol/tasks":{}}}}'
  # mcp_raw <json hoặc @file> [tham số curl...]: gửi một request JSON-RPC tới /mcp, in phần "data:" của phản hồi
  mcp_raw() { local d=$1; shift; curl -sS -X POST http://localhost:8083/mcp -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' "$@" -d "$d" | sed -n 's/^data: //p'; }
  # mcp: như mcp_raw nhưng chỉ in result; lỗi JSON-RPC hoặc tool báo lỗi (isError) thì in lỗi và thoát khác 0
  mcp() { mcp_raw "$@" | jq -e 'if .error then error("JSON-RPC \(.error.code): \(.error.message)") elif .result.isError then error([.result.content[]? | select(.type == "text") | .text] | join("\n")) else .result end'; }
  # tool <tên> <arguments JSON> [tham số curl...]: tools/call chặn (không khai extension tasks)
  tool() { local n=$1 a=$2; shift 2; mcp "$(jq -nc --arg n "$n" --argjson a "$a" '{jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: $n, arguments: $a}}')" "$@"; }
  # ttool <tên> <arguments JSON>: tools/call có khai extension tasks → nhận task để hỏi lại
  ttool() { mcp "$(jq -nc --arg n "$1" --argjson a "$2" --argjson m "$META" '{jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: $n, arguments: $a, _meta: $m}}')"; }
  # tget <taskId>: tasks/get · tupd <taskId> <inputResponses JSON>: tasks/update · tcancel <taskId>: tasks/cancel
  tget() { mcp "$(jq -nc --arg t "$1" --argjson m "$META" '{jsonrpc: "2.0", id: 1, method: "tasks/get", params: {taskId: $t, _meta: $m}}')"; }
  tupd() { mcp "$(jq -nc --arg t "$1" --argjson r "$2" --argjson m "$META" '{jsonrpc: "2.0", id: 1, method: "tasks/update", params: {taskId: $t, inputResponses: $r, _meta: $m}}')"; }
  tcancel() { mcp "$(jq -nc --arg t "$1" --argjson m "$META" '{jsonrpc: "2.0", id: 1, method: "tasks/cancel", params: {taskId: $t, _meta: $m}}')"; }
  # cho <taskId>: hỏi lại mỗi giây tới khi task hết "working" (tối đa 60 s), in lần hỏi cuối
  cho() { local r i; for i in {1..60}; do r=$(tget "$1"); [ "$(printf '%s' "$r" | jq -r .status)" != "working" ] && break; sleep 1; done; printf '%s\n' "$r"; }
  # mock [khoảng thời gian]: các lần gọi model mà mock LLM nhận
  mock() { kubectl -n lab42 logs deploy/mock-llm --since=${1:-2m} | grep '"loai": "chat"' | jq -c '{auth, lich_su, tra}'; }
  # xoa_s <session>: xoá Session qua MCP, thử lại khi Session còn đang dọn sau một lượt
  xoa_s() { local i; for i in 1 2 3 4 5; do tool delete_session '{"session_id":"'$1'"}' >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  ```

## Các bước

Chạy **theo thứ tự**: các bước sau dùng biến của bước trước (`$S`, `$H`…).

### A — Mock LLM, Agent và SandboxTemplate

```bash
kubectl create namespace lab42 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n lab42 create configmap mock-llm --from-file=labs/42-a2a-grpc-api/mock-llm.py --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f $M42/01-mock-llm.yaml -f $M42/02-model.yaml
kubectl -n lab42 rollout status deploy/mock-llm --timeout=180s
kubectl apply -f $M/01-agent.yaml -f $M/02-sandbox-template.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab43-agent --timeout=300s
kubectl -n kagent wait --for=condition=Ready sandboxtemplates.api.kagent.dev/lab43-python --timeout=300s
kubectl -n kagent get remotemcpservers.api.kagent.dev kagent-api -o json | jq -c '.spec | {url, protocol, timeout}'
```

Mong đợi: mock chạy, Agent và SandboxTemplate `Ready`. RemoteMCPServer `kagent-api` (Helm tạo sẵn để agent dùng chính MCP server này) trỏ `http://kagent-controller.kagent.svc.cluster.local:8083/mcp`, `STREAMABLE_HTTP`, `timeout` `30s`.

### B — Kết nối: không cần MCP session

```bash
curl -s -i -X POST http://localhost:8083/mcp -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"curl","version":"0"}}}' | grep -i -E '^(HTTP/|content-type|mcp-session-id)'
mcp '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"curl","version":"0"}}}' | jq -c '{serverInfo, protocolVersion, capabilities}'
mcp '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' | jq -c '{so_tool: (.tools|length), tools: [.tools[].name]}'
mcp '{"jsonrpc":"2.0","id":3,"method":"prompts/list","params":{}}' | jq -c '[.prompts[] | {name, arguments: [.arguments[]?.name]}]'
```

Mong đợi (nhận định 1, 2):

- `HTTP/1.1 200 OK`, `Content-Type: text/event-stream`, **không** có header `Mcp-Session-Id`: server không giữ trạng thái, `tools/list` gọi thẳng không cần `initialize` trước.
- `serverInfo` `{"name":"kagent","version":"1.0.1"}` (docs ví dụ `v1.0.0`); `capabilities` có `extensions.io.modelcontextprotocol/tasks`, `prompts`, `tools`.
- **27** tool: 14 cho agent/Session/checkpoint (`list_agents`, `invoke_agent`, `create_session`, `list_sessions`, `get_session`, `rename_session`, `delete_session`, `list_tasks`, `get_task`, `create_session_checkpoint`, `list_session_checkpoints`, `get_session_checkpoint`, `delete_session_checkpoint`, `fork_session`) và 13 sandbox tool; prompt `sandbox-recovery` (`sandbox_id`) và `sandbox-task` (`task`, `namespace`, `template`).

### C — Gọi agent và tiếp Session (chặn)

```bash
tool list_agents '{"namespace":"kagent"}' | jq -c '.structuredContent'
R=$(tool invoke_agent '{"agent":'$AG',"message":"xin chao qua MCP"}'); printf '%s' "$R" | jq -c '{content, structuredContent}'
S=$(printf '%s' "$R" | jq -r .structuredContent.session_id); echo "S=$S"
tool invoke_agent '{"session_id":"'$S'","message":"luot hai"}' | jq -c '.structuredContent | {cung_session: (.session_id == "'$S'"), text}'
tool invoke_agent '{"agent":'$AG',"session_id":"'$S'","message":"ca hai"}'
tool list_sessions '{"agent":'$AG'}' | jq -c '[.structuredContent.sessions[] | {id, state}]'
tool get_session '{"session_id":"'$S'"}' | jq -c '.structuredContent | {total_turns, turns: [.turns[] | {user, reply, state}]}'
tool rename_session '{"session_id":"'$S'","name":"phien MCP lab 43"}' | jq -c '.structuredContent.session | {id, name}'
tool list_sessions '{}' -H 'X-User-Id: khach@example.com' | jq -c '.structuredContent'
tool invoke_agent '{"session_id":"'$S'","message":"toi la khach"}' -H 'X-User-Id: khach@example.com'
```

Mong đợi (nhận định 3, 4):

- `list_agents` → `{"agents":[{"name":"lab43-agent","namespace":"kagent"}]}`.
- `invoke_agent` trả `content` `[{"type":"text","text":"mock tra loi #1: xin chao qua MCP"}]` và `structuredContent` có `session_id` = `context_id`, `task_id`, `state` `TASK_STATE_COMPLETED`, `text`.
- Gọi lại với `session_id` → cùng Session, `mock tra loi #3: luot hai` (như lab 42: câu trả lời cũ được gửi lại cho model dưới vai `user`).
- Truyền cả `agent` lẫn `session_id` → `jq: error … provide exactly one of session_id or agent`.
- `list_sessions` thấy `$S` (`RUNTIME_STATE_READY`); `get_session` có 2 turn; `rename_session` trả tên mới.
- Danh tính `khach@example.com`: `{"sessions":[]}`, và gọi vào `$S` → `Session not found`.

### D — Gọi không chờ: extension tasks, hỏi lại, huỷ

```bash
R=$(ttool invoke_agent '{"session_id":"'$S'","message":"dem den ba"}'); printf '%s' "$R" | jq -c '{status, pollIntervalMs, resultType, taskId: (.taskId[0:16] + "…")}'
TD=$(printf '%s' "$R" | jq -r .taskId); printf '"%s"' "${TD#v1.}" | jq -r '@base64d'
mcp_raw "$(jq -nc --arg t "$TD" '{jsonrpc: "2.0", id: 1, method: "tasks/get", params: {taskId: $t}}')" | jq -c '.error | {code, message}'
R=$(cho "$TD"); printf '%s' "$R" | jq -c '{status, statusMessage, resultType, structuredContent: .result.structuredContent}'
H=$(printf '%s' "$R" | jq -r .result.structuredContent.task_id); echo "H=$H"
TC=$(ttool invoke_agent '{"agent":'$AG',"message":"viec CHAM se bi huy"}' | jq -r .taskId); sleep 3
tget "$TC" | jq -c '{status, statusMessage}'
S2=$(printf '"%s"' "${TC#v1.}" | jq -r '@base64d | fromjson | .sessionId')
tool invoke_agent '{"session_id":"'$S2'","message":"chen ngang"}'
tool delete_session '{"session_id":"'$S2'"}'
tcancel "$TC" | jq -c '.'
tget "$TC" | jq -c '{status, result}'
```

Mong đợi (nhận định 5):

- Có khai tasks: trả ngay `{"status":"working","pollIntervalMs":1000,"resultType":"task",…}`. Phần sau `v1.` của `taskId` là base64 của `{"sessionId":"…","taskId":"…"}` — Session ID và task ID của A2A.
- `tasks/get` không khai → `-32021` · `tasks capability required but not declared by client`.
- Hỏi lại tới khi `completed`: `statusMessage` `mock tra loi #5: dem den ba`, `resultType` `complete`, `structuredContent` giống lời gọi chặn.
- Task `CHAM` đang chạy: `status` `working`, `statusMessage` = `null` (docs nói là bản ghi thô của task). Gửi tin vào Session đó → `resource conflict`; xoá Session đó → `session has an active task or checkpoint: resource conflict`.
- `tasks/cancel` trả `{"resultType":"complete"}`, rồi `tasks/get` → `status` `cancelled`, `result` = `null`.

### E — Agent dừng hỏi người: elicitation qua MCP

```bash
TID=$(ttool invoke_agent '{"agent":'$AG',"message":"HOI_NGUOI qua MCP"}' | jq -r .taskId)
G=$(cho "$TID"); printf '%s' "$G" | jq -c '{status, statusMessage, resultType, inputRequests}'
K=$(printf '%s' "$G" | jq -r '.inputRequests | keys[0]'); echo "K=$K"
mcp_raw "$(jq -nc --arg t "$TID" --argjson m "$META" '{jsonrpc: "2.0", id: 1, method: "tasks/update", params: {taskId: $t, inputResponses: {"khoa-sai": {action: "accept", content: {response: "dev"}}}, _meta: $m}}')" | jq -c '.error | {code, message}'
tupd "$TID" "$(jq -nc --arg k "$K" '{($k): {action: "accept", content: {response: "staging"}}}')" | jq -c '.'
cho "$TID" | jq -c '{status, statusMessage}'
TID=$(ttool invoke_agent '{"agent":'$AG',"message":"HOI_NGUOI lan nay tu choi"}' | jq -r .taskId); K=$(cho "$TID" | jq -r '.inputRequests | keys[0]')
tupd "$TID" "$(jq -nc --arg k "$K" '{($k): {action: "decline"}}')" | jq -c '.'
cho "$TID" | jq -c '{status, statusMessage}'
R=$(tool invoke_agent '{"agent":'$AG',"message":"HOI_NGUOI ma khong khai tasks"}'); printf '%s' "$R" | jq -c '{content, state: .structuredContent.state}'
S3=$(printf '%s' "$R" | jq -r .structuredContent.session_id)
tool invoke_agent '{"session_id":"'$S3'","message":"staging"}' | jq -c '.structuredContent.text'
tool list_tasks '{"session_id":"'$S3'"}' | jq -c '[.structuredContent.tasks[] | {state, user, reply}]'
T0=$(tool list_tasks '{"session_id":"'$S3'"}' | jq -r '.structuredContent.tasks[0].task_id')
tool get_task '{"session_id":"'$S3'","task_id":"'$T0'","tool_call":0}' | jq -c '.structuredContent.tool_call | {name, args: .call.data.args, ket_qua: .result.data.response}'
mock 1m | tail -1
```

Mong đợi (nhận định 6, 7):

- `status` `input_required`, `statusMessage` `Moi truong nao?`, `resultType` `complete`; `inputRequests` có một khoá (UUID) → `{"method":"elicitation/create","params":{"mode":"form","message":"Moi truong nao?","requestedSchema":{… "response":{"enum":["dev","staging","prod"],"type":"string",…},"required":["response"]}}}`.
- Sai khoá → `-32602` · `input response "<khoá đúng>" is required`.
- `accept` → `{"resultType":"complete"}`, task `completed` với `mock nhan ket qua tool ask_user: [{"answer":["staging"],…}]`.
- `decline` → agent nhận câu trả lời `The user declined the request.`.
- **Khác docs**: `invoke_agent` chặn **không** chờ mãi — trả ngay câu hỏi dạng chữ với `TASK_STATE_INPUT_REQUIRED`, nhưng không có cách trả lời. Gửi tiếp `staging` vào Session đó **không** trả lời câu hỏi: nó mở lượt mới (`mock tra loi #2: staging`), task cũ nằm lại `TASK_STATE_INPUT_REQUIRED` mãi.
- `get_task` với `tool_call: 0` trả đúng lời gọi `ask_user` (`args.questions`) và kết quả đang chờ (`status: pending`). Dòng `mock` cuối: model nhận `assistant: (tool_calls)`, `tool: {"questions":…` (kết quả "đang chờ") rồi `user: staging`.

### F — Checkpoint và fork

```bash
ck() { local i r; for i in {1..20}; do r=$(tool create_session_checkpoint "$(jq -nc --arg s "$1" --arg t "$2" --arg r "$3" '{session_id: $s, expected_head_task_id: $t, request_id: $r}')" 2>&1) && { printf '%s\n' "$r"; return 0; }; printf '%s' "$r" | grep -q 'not ready' || { printf '%s\n' "$r"; return 1; }; sleep 1; done; printf '%s\n' "$r"; return 1; }
CK=$(ck $S $H lab43-ck-$S | jq -r .structuredContent.checkpoint.id); echo "CK=$CK"
ck $S $H lab43-ck-$S | jq -c '.structuredContent.checkpoint | {cung_id: (.id == "'$CK'"), state, cung_head: (.head_task_id == "'$H'")}'
ck $S "$TD" lab43-ck-v1-$S
tool invoke_agent '{"session_id":"'$S'","message":"sau checkpoint"}' | jq -c '.structuredContent.text'
ck $S $H lab43-ck2-$S
tool list_session_checkpoints '{"session_id":"'$S'"}' | jq -c '[.structuredContent.checkpoints[] | {id, state}]'
F=$(tool fork_session '{"checkpoint_id":"'$CK'","request_id":"lab43-fork-'$S'"}' | jq -r .structuredContent.session.id); echo "F=$F"
tool fork_session '{"checkpoint_id":"'$CK'","request_id":"lab43-fork-'$S'"}' | jq -c '.structuredContent.session | {cung_id: (.id == "'$F'"), agent, state}'
tool get_session '{"session_id":"'$F'"}' | jq -c '.structuredContent | {total_turns, users: [.turns[].user]}'
tool invoke_agent '{"session_id":"'$F'","message":"tren nhanh fork"}' | jq -c '.structuredContent.text'
tool delete_session_checkpoint '{"checkpoint_id":"'$CK'"}'
xoa_s $F
tool delete_session_checkpoint '{"checkpoint_id":"'$CK'"}' | jq -c '.structuredContent'
tool get_session_checkpoint '{"checkpoint_id":"'$CK'"}'
```

`ck` thử lại khi gặp `snapshot for the expected task is not ready` (snapshot của lượt vừa xong chưa ghi xong — lúc soạn lab cần ~1 giây).

Mong đợi (nhận định 8, 9):

- Checkpoint `CHECKPOINT_STATE_READY`; gọi lại cùng `request_id` → cùng checkpoint, cùng `head_task_id`.
- Dùng ID `v1.…` của tasks → `conversation advanced beyond the expected task` (đúng docs).
- Session đi tiếp (`mock tra loi #7: sau checkpoint`) rồi checkpoint lại với `$H` cũ → `conversation advanced beyond the expected task`; danh sách chỉ có checkpoint đầu.
- `fork_session` → Session mới của `kagent/lab43-agent`, `RUNTIME_STATE_READY`; gọi lại cùng `request_id` → cùng Session. Fork có 3 turn (`xin chao qua MCP`, `luot hai`, `dem den ba`) và trả lời `mock tra loi #7: tren nhanh fork` — model nhận lại đủ transcript tới turn đã ghim, không có `sau checkpoint`.
- **Khác docs**: xoá checkpoint khi Session fork từ nó còn tồn tại → `Checkpoint not found` (thông báo sai: checkpoint vẫn còn). Xoá fork trước thì xoá được; sau đó `get_session_checkpoint` → `Checkpoint not found` thật. Làm theo phần Clean up của docs (chỉ xoá checkpoint) sẽ gặp lỗi này.

### G — Sandbox tools và giới hạn 1 MiB

```bash
tool list_sandbox_templates '{"namespace":"kagent"}' | jq -c '.structuredContent'
RQ="lab43-$(uuidgen)"
SB=$(tool create_sandbox '{"namespace":"kagent","template":"lab43-python","request_id":"'$RQ'","name":"mcp-demo","ttl_seconds":900}' | jq -r .structuredContent.id); echo "SB=$SB"
tool write_sandbox_file '{"sandbox_id":"'$SB'","path":"input.json","data_base64":"WzIsMyw1XQo="}' | jq -c .structuredContent
ghi_lon() { head -c $1 /dev/zero | tr '\0' 'a' | base64 -w0 >| $B/lon.b64; jq -nc --arg s "$SB" --rawfile d $B/lon.b64 '{jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: "write_sandbox_file", arguments: {sandbox_id: $s, path: "lon.txt", data_base64: $d}}}' >| $B/req.json; mcp_raw @$B/req.json | jq -c '{isError: .result.isError, structuredContent: .result.structuredContent, text: .result.content[0].text}'; }
ghi_lon 1048576
ghi_lon 1048577
xong_p() { local i st; for i in {1..30}; do st=$(tool get_sandbox_process '{"sandbox_id":"'$SB'","process_id":"'$1'"}' | jq -c .structuredContent); printf '%s' "$st" | grep -q EXITED && break; sleep 1; done; printf '%s\n' "$st"; }
P=$(tool start_sandbox_process '{"sandbox_id":"'$SB'","command":["python3","-c","import sys, json; v = json.load(open(\"input.json\")); print(json.dumps({\"count\": len(v), \"sum\": sum(v)})); sys.stdout.write(\"x\" * 1572864); sys.stderr.write(\"xong\")"]}' | jq -r .structuredContent.process_id); echo "P=$P"
xong_p $P
O=$(tool read_sandbox_outputs '{"sandbox_id":"'$SB'","process_id":"'$P'"}')
printf '%s' "$O" | jq -c '.structuredContent | {stdout_bytes: (.stdout_base64 | @base64d | length), dau: (.stdout_base64 | @base64d | .[0:24]), stdout_offset, stderr_offset, truncated}'
tool read_sandbox_outputs "$(printf '%s' "$O" | jq -c --arg s "$SB" --arg p "$P" '{sandbox_id: $s, process_id: $p, stdout_offset: .structuredContent.stdout_offset, stderr_offset: .structuredContent.stderr_offset}')" | jq -c '.structuredContent | {stdout_bytes: ((.stdout_base64 // "") | @base64d | length), stderr: ((.stderr_base64 // "") | @base64d), stdout_offset, stderr_offset}'
P2=$(tool start_sandbox_process '{"sandbox_id":"'$SB'","command":["python3","-c","open(\"dong.txt\",\"w\").write(\"\".join(\"dong %d\\n\" % i for i in range(1, 2501))); open(\"dai.txt\",\"w\").write(\"y\" * 3000 + \"\\n\")"]}' | jq -r .structuredContent.process_id)
xong_p $P2
tool read_sandbox_file '{"sandbox_id":"'$SB'","path":"dong.txt"}' | jq -r '.content[0].text' | sed -n '1p;2000,$p'
tool read_sandbox_file '{"sandbox_id":"'$SB'","path":"dong.txt","offset":2499}' | jq -r '.content[0].text'
tool read_sandbox_file '{"sandbox_id":"'$SB'","path":"dai.txt"}' | jq -r '.content[0].text' | grep -o '.\{6\}\[line cut\]'
P3=$(tool start_sandbox_process '{"sandbox_id":"'$SB'","command":["sleep","300"]}' | jq -r .structuredContent.process_id)
tool kill_sandbox_process '{"sandbox_id":"'$SB'","process_id":"'$P3'"}' | jq -c .structuredContent
xong_p $P3
tool suspend_sandbox '{"sandbox_id":"'$SB'"}' | jq -c '.structuredContent | {state, operation}'
tool resume_sandbox '{"sandbox_id":"'$SB'"}' | jq -c '.structuredContent | {state, operation}'
tool read_sandbox_file '{"sandbox_id":"'$SB'","path":"input.json"}' | jq -r '.content[0].text'
tool get_sandbox_process '{"sandbox_id":"'$SB'","process_id":"'$P'"}'
tool list_sandboxes '{}' -H 'X-User-Id: khach@example.com' | jq -c .structuredContent
tool get_sandbox '{"sandbox_id":"'$SB'"}' -H 'X-User-Id: khach@example.com'
mcp '{"jsonrpc":"2.0","id":1,"method":"prompts/get","params":{"name":"sandbox-task","arguments":{"task":"Tinh tong [2,3,5]","namespace":"kagent","template":"lab43-python"}}}' | jq -c '{description, so_tin: (.messages|length), dau: .messages[0].content.text[0:100]}'
tool delete_sandbox '{"sandbox_id":"'$SB'"}' | jq -c '.structuredContent | {state}'
```

Mong đợi (nhận định 10, 11, 12):

- `list_sandbox_templates` thấy `lab43-python`; `create_sandbox` trả ID ngay; ghi `input.json` → `{"bytes_written":8}`.
- Ghi đúng 1 MiB → `{"bytes_written":1048576}`; 1 MiB + 1 byte → `isError: true`, `file exceeds MCP 1 MiB limit`, `bytes_written` 0.
- Process in 1,5 MiB: lần đọc 1 trả **đúng 1 MiB** stdout (bắt đầu bằng `{"count": 3, "sum": 10}`), `stdout_offset` 1048576, `stderr_offset` 0, `truncated: true` — stderr chưa được đọc vì đã hết 1 MiB chung; lần đọc 2 (truyền offset) trả 524312 byte còn lại (1,5 MiB + 24 byte dòng JSON − 1 MiB) và stderr `xong`.
- `read_sandbox_file`: dòng có số thứ tự (`1	dong 1`), trang đầu dừng ở dòng 2000 kèm `(lines 1–2000; continue with offset=2001)`; `offset` 2499 trả 2 dòng cuối; dòng 3.000 byte bị cắt, kết thúc bằng `yyyyy [line cut]`.
- `kill` → process `EXITED`, `exit_code` 137. Suspend rồi resume: mỗi lời gọi trả về khi đã xong (`SUSPENDED`, rồi `READY`); `input.json` còn; `get_sandbox_process` với process cũ → `process "…" not found`.
- Danh tính khác: `{"sandboxes":[]}`, `get_sandbox` → `Sandbox or process not found`.
- Prompt `sandbox-task` trả 2 tin nhắn hướng dẫn model (`Complete the supplied task using the available sandbox tools…`), không tự gọi tool nào. Xoá Sandbox → `RUNTIME_STATE_DELETED`.

## Kết quả

Chạy 2026-12-01 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) với mock LLM — evidence: [vòng 1](evidence/2026-12-01-vong1.log), [vòng 2](evidence/2026-12-01-vong2.log), [vòng 3](evidence/2026-12-01-vong3.log) — vòng 3 chạy lại sau khi mock ghi thêm 3 trường log cho lab 40, kết quả như vòng 2; [vòng 4](evidence/2026-12-01-vong4.log) — vòng 4 chạy lại sau khi mock thêm phần giải JWT cho lab 50, kết quả như vòng 3 (chỉ khác mã và thời gian). Mỗi vòng ~50 giây. 10 lệnh thoát khác 0 ở mỗi vòng đều là lỗi lab cố ý gây ra để kiểm.

| Bước | Thấy gì (vòng 2) | Khớp mong đợi? |
|---|---|:---:|
| A | mock, Agent, SandboxTemplate sẵn sàng; `kagent-api` trỏ `…:8083/mcp`, `timeout` 30s | ✅ |
| B | không có `Mcp-Session-Id`; `kagent` `1.0.1`; 27 tool, 2 prompt | ✅ |
| C | `invoke_agent` chặn trả text + ID; tiếp Session bằng `session_id`; người khác không thấy Session | ✅ |
| D | task `v1.…` (base64 của Session ID + task ID); `-32021`; hỏi lại tới `completed`; Session bận → `resource conflict`; huỷ → `cancelled` | ✅ |
| E | elicitation đúng schema; `accept`/`decline`; sai khoá `-32602`; **lời gọi chặn trả ngay câu hỏi, không chờ** | ✅ (khác docs) |
| F | checkpoint/fork chống trùng; transcript fork đủ 3 turn; ID `v1.` bị từ chối; **xoá checkpoint khi còn fork → `Checkpoint not found`** | ✅ (khác docs) |
| G | 1 MiB ghi đúng, 1 MiB + 1 byte bị từ chối; đọc output 1 MiB rồi tiếp theo offset; 2.000 dòng/trang; `[line cut]`; kill 137; suspend/resume giữ file, mất process; cô lập theo người tạo | ✅ |

**Docs nói khác hoặc không nói**:

| Điểm | Docs | Thực tế |
|---|---|---|
| `invoke_agent` chặn khi agent dừng hỏi người | lời gọi chờ mãi | trả ngay câu hỏi dạng chữ với `TASK_STATE_INPUT_REQUIRED`, không có cách trả lời; tin nhắn tiếp theo mở lượt mới, task cũ nằm lại `INPUT_REQUIRED` mãi |
| `statusMessage` của task đang chạy | bản ghi thô của task | `null` |
| `serverInfo.version` | `v1.0.0` (ví dụ) | `1.0.1` |
| Dọn dẹp checkpoint | chỉ gọi `delete_session_checkpoint` | khi Session fork từ checkpoint còn tồn tại → `Checkpoint not found` (checkpoint vẫn còn); phải xoá fork trước |
| Checkpoint ngay sau một lượt | không nói | có thể `snapshot for the expected task is not ready` (khi soạn: hết sau ~1 s) |
| Xoá Session ngay sau một lượt | không nói | có thể `runtime cleanup or lifecycle work is not yet settled` — phải thử lại |
| Task ID của tasks | "opaque" | `v1.` + base64 của `{"sessionId":…,"taskId":…}` (đọc được Session ID và task ID A2A) |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| khi soạn | F | `create_session_checkpoint` ngay sau lượt → `snapshot for the expected task is not ready: precondition failed` | snapshot của lượt vừa xong chưa ghi xong | hàm `ck` thử lại mỗi giây khi gặp `not ready` (lúc soạn: được ở lần 2, ~1 s) | hướng dẫn · docs |
| khi soạn | E, Dọn dẹp | `delete_session` ngay sau lượt → `runtime cleanup or lifecycle work is not yet settled: precondition failed` | Session còn đang dọn sau lượt (giống `kagent agent session delete` ở lab 11) | hàm `xoa_s` thử lại 5 lần, cách 2 s | hướng dẫn |
| khi soạn | F | `delete_session_checkpoint` → `Checkpoint not found` trong khi `get_session_checkpoint` vẫn thấy checkpoint (gRPC `DeleteCheckpoint` cũng `NotFound`) | còn Session fork từ checkpoint đó; thông báo lỗi sai bản chất | xoá Session fork trước rồi mới xoá checkpoint; đưa cả hai lần xoá vào bước F làm bằng chứng | hướng dẫn · sản phẩm |
| vòng 1 | D, G | Mong đợi ghi `tasks/cancel` trả `{}`, lần đọc output thứ hai 524288 byte, `yyyyyy[line cut]` | thực tế `{"resultType":"complete"}`; quên 24 byte dòng JSON in trước; có dấu cách trước `[line cut]` | sửa Mong đợi | hướng dẫn |
| vòng 2 | — | không gặp lỗi | | | |
| vòng 3 | — | không gặp lỗi (chạy lại với mock mới) | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- MCP server có sẵn trên cổng 8083, không giữ trạng thái, đủ tool cho agent, Session, checkpoint, fork và Sandbox; bất kỳ MCP client nào cũng dùng được
- Extension tasks chạy đúng: gọi không chờ, hỏi lại, huỷ, trả lời agent bằng elicitation (`accept`/`decline`); mã lỗi rõ (`-32021`, `-32602`)
- Sandbox tools có giới hạn rõ ràng (1 MiB), phân trang khi đọc file, offset khi đọc output; server tự gửi hướng dẫn dùng Sandbox an toàn cho model; Session và Sandbox cô lập theo người tạo

**Nhược điểm / giới hạn**

- Client không khai tasks gặp agent dừng hỏi người: nhận câu hỏi nhưng không trả lời được, tin tiếp theo bỏ lại task treo `INPUT_REQUIRED`
- Xoá checkpoint khi còn fork báo `Checkpoint not found` (sai bản chất), làm theo docs sẽ vướng
- Client phải tự thử lại sau mỗi lượt: checkpoint (`not ready`) và xoá Session (`not yet settled`)
- Dữ liệu đi qua context của model nên giới hạn 1 MiB mỗi lần; danh tính `X-User-Id` tự khai ở chế độ `insecure` mặc định

**Tradeoff**

- Không giữ trạng thái: dễ chạy nhiều controller, nhưng mọi request (cả hỏi lại) phải lặp lại khai báo `_meta`
- MCP tiện cho model và coding agent; file lớn hoặc tự động hoá nên dùng CLI/gRPC (64 MiB, stream)

**Nên dùng khi / Không nên dùng khi**

- Nên: cho coding agent (Claude Code, Cursor, Gemini CLI…) điều khiển agent và Sandbox của kagent; agent gọi agent qua `kagent-api` (lab 22)
- Không nên: client không hỗ trợ tasks gọi agent có thể dừng hỏi người; chuyển file trên 1 MiB; mở `/mcp` ra ngoài khi chưa bật xác thực thật

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 2 | 3 | 4 | 5 | 4 | — | — | 4 |

- T1 = 3: 10/12 nhận định đúng, 2 khác docs (lời gọi chặn khi HITL, xoá checkpoint khi còn fork); vài thông báo lỗi gây hiểu nhầm
- T2 = 2: Session và Sandbox cô lập đúng theo người tạo, nhưng danh tính tự khai qua `X-User-Id` ở chế độ mặc định
- T3 = 3: client phải tự thử lại sau mỗi lượt; task HITL bị bỏ lại không tự dọn
- T4 = 4: `invoke_agent` ~1 s khi model trả ngay; checkpoint, fork, `create_sandbox`, suspend, resume 0,1–0,2 s
- T5 = 5: MCP chuẩn (Streamable HTTP, tasks, elicitation, prompts), client nào cũng dùng được
- T6 = 4: tool có schema và hướng dẫn cho model, gọi bằng curl được; phần lớn lỗi nói rõ cách sửa
- T9 = 4: MCP là chuẩn mở; đổi client không cần sửa gì phía kagent

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Agent `Ready` sau `kubectl apply` | `kubectl wait` ở bước A | 2 | 16,6 s · 2,4 s | Harness `kagent-default` |
| `invoke_agent` chặn, Session mới | thời gian lệnh ở bước C | 2 | 1,1 s · 1,1 s | mock trong cluster |
| `invoke_agent` tiếp Session | bước C | 2 | 1,1 s · 1,0 s | |
| `invoke_agent` chặn gặp HITL (trả câu hỏi) | bước E | 2 | 0,5 s · 0,5 s | |
| `create_session_checkpoint` · `fork_session` | bước F | 2 | 0,1 s · 0,1 s | snapshot đã sẵn |
| Chờ snapshot của lượt trước khi checkpoint được | thử lại mỗi giây (khi soạn) | 1 | ~1 s | |
| `create_sandbox` · `suspend_sandbox` · `resume_sandbox` | bước G | 2 | 0,2 s · 0,1 s · 0,1 s | |

## Rút ra

- Cập nhật ma trận: IF-07, SB-06, RT-03 (xoá checkpoint khi còn fork), TL-07 (HITL qua MCP); [chương 12](../../docs/12-api-va-giao-dien.md), [chương 7](../../docs/07-runtime.md) (checkpoint/fork), [chương 6](../../docs/06-hanh-vi-agent.md#hitl) (HITL qua MCP)
- Client MCP nên luôn khai extension tasks khi gọi agent có thể dừng hỏi người

## Câu hỏi mở

- Task `INPUT_REQUIRED` bị bỏ lại có tự hết hạn không (ngoài việc xoá Session hoặc `idleTtl` của Session)?
- Phê duyệt tool (`requireApproval`) qua MCP thành trường `approve_1…` — mock chưa thử vì cần bind tool có `requireApproval`; dùng được cách của lab 24 nếu cần
- Khi bật xác thực thật, `X-User-Id` còn tác dụng không — lab 50

## Dọn dẹp

```bash
for s in $(tool list_sessions '{"agent":'$AG',"all_states":true}' | jq -r '.structuredContent.sessions[]?.id'); do xoa_s $s; done
tool list_sessions '{"agent":'$AG',"all_states":true}' | jq -c '.structuredContent'
tool list_sandboxes '{}' | jq -c '.structuredContent'
kubectl delete -f $M/01-agent.yaml -f $M/02-sandbox-template.yaml --ignore-not-found
# Mock LLM và ModelConfig của lab 42 — bỏ hai lệnh sau nếu còn chạy lab 42 hoặc 44
kubectl delete -f $M42/02-model.yaml --ignore-not-found
kubectl delete namespace lab42 --ignore-not-found
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
