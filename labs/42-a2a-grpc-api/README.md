# Lab 42 — A2A và gRPC API

> Trạng thái: ✅ xong (6 vòng, vòng 2–4 và 6 sạch; bước O thêm ở vòng 5) · Ngày: 2026-12-01 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0, grpcurl 1.9.4 · Harness: `kagent` · Model: **mock LLM tương thích OpenAI chạy trong cluster** ([`mock-llm.py`](mock-llm.py)) — không gọi model thật, không tốn token · **Bước O đổi tạm Helm values của kagent rồi trả lại (người dùng cho phép)**

## Mục tiêu

- A2A qua gRPC và HTTP JSON-RPC: agent card, gửi tin, stream, đọc/liệt kê/huỷ task, nối lại luồng, token usage, hỏi người (HITL)
- Đăng ký task callback (push) và xem kagent chặn địa chỉ nào
- Giao callback thật tới bên nhận trong cluster, ký callback bằng Ed25519 và kiểm chữ ký ở bên nhận; bên nhận lỗi, chuyển hướng, trả lời chậm (bước O — đổi tạm Helm values)
- Gọi gRPC API của kagent bằng grpcurl: danh sách service, `SystemService`, Sandbox API; xem ai gọi được gì ở chế độ mặc định

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IF-05`, `IF-06`, `SE-04`, `OB-05`, `SB-05`, `MD-02`, `MD-04` (thêm bằng chứng), `OP-04` · Use case: UC02, UC06

## Vì sao dùng mock LLM

Mọi bước cần agent trả lời. Thay vì gọi Gemini (tốn quota, trả lời không cố định), lab dựng một máy chủ Python nhỏ nói giao thức OpenAI Chat Completions ([`mock-llm.py`](mock-llm.py)) và trỏ ModelConfig vào đó (`provider: OpenAI` + `openAI.baseUrl`). Mock trả lời theo từ khoá trong tin nhắn:

| Tin nhắn có | Mock làm gì |
|---|---|
| `HOI_NGUOI` | gọi tool `ask_user` → agent dừng hỏi người |
| `CHAM` | chờ 30 giây rồi mới trả lời (để thử huỷ, nối lại luồng) |
| (khác) | `mock tra loi #<số tin nhắn vai user>: <tin nhắn>` |

Mỗi lần gọi, mock báo usage cố định — prompt 1000 (trong đó 200 cached), completion 50, total 1050 — và ghi một dòng JSON vào log: ai gọi (`tu`), có stream không, header `Authorization` thuộc loại nào (`placeholder` / `key-gia` / `khac` / `khong-co`, **không** ghi giá trị), lịch sử tin nhắn model nhận (`lich_su`, 48 ký tự đầu mỗi tin), và với tin cuối của người dùng: loại từng phần (`phan_tin_cuoi`), độ dài (`dai_tin_cuoi`), 60 ký tự cuối (`duoi_tin_cuoi`) — lab 40 dùng ba trường này để xem file đính kèm tới model ra sao.

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Agent card: `name` lấy từ AgentTemplate, gạch ngang đổi thành gạch dưới; `description` giữ nguyên văn; giao diện JSON-RPC trước, gRPC sau (có `tenant`); khai báo streaming, push, extension HITL và usage; không có `skills` | `examples/a2a-agents#read-the-agent-card` | B | ✅ trừ host URL dài hơn, mô tả HITL khác |
| 2 | Mọi lời gọi A2A phải gửi `A2A-Version: 1.0`, thiếu thì bị từ chối; card của Agent không tồn tại → `404` | `examples/a2a-agents#about-the-kagent-a2a-service` | B, D | ✅ `FailedPrecondition` / `-32009`; `404` |
| 3 | Không gửi `contextId` → Session mới; gửi lại `contextId` → tiếp Session đó; `contextId` là Session ID; câu trả lời nằm trong `artifacts` | `examples/a2a-agents#send-a-message` | C | ✅ |
| 4 | HTTP JSON-RPC ở `POST /agents/{namespace}/{name}`; `tenant` trong request HTTP phải khớp URL | `examples/a2a-agents#about-the-kagent-a2a-service` | D | ✅ `-32600` khi lệch |
| 5 | Stream: task `SUBMITTED` → `WORKING` → mỗi mẩu câu trả lời một artifact update, cùng `artifactId` | `examples/a2a-agents#stream-a-reply` | D, E | ✅ `SUBMITTED` lặp 2 lần; mẩu cuối chứa cả câu |
| 6 | `ListTasks`: `pageSize` mặc định 50, trên 100 thì lỗi; có `totalSize`; mặc định không kèm artifact; `historyLength: 0` bỏ hết tin nhắn; task không tồn tại → `NOT_FOUND` | `examples/a2a-agents#list-tasks` | F | ✅ |
| 7 | Extension usage cộng mọi lần gọi model trong task: `inputTokens`, `outputTokens`, `reasoningTokens`, `cachedInputTokens`, `totalTokens` và danh sách `models` theo từng model | `examples/a2a-agents#read-token-usage` | G, H | ❌ một phần: cộng đúng 2 lần gọi, nhưng `cachedInputTokens` 0 và không có `models` |
| 8 | Usage của từng phản hồi (`kagent.dev/a2a/usage`) nằm trên task event "chứ không trên artifact" | `examples/a2a-agents#send-a-message`, `reference/a2a-metadata` | G | ❌ nằm trên artifact |
| 9 | HITL: client xin extension → task `INPUT_REQUIRED` kèm yêu cầu có `id` (`adk-…`), trả lời bằng `ask_user_response` thì task chạy tiếp; không xin extension → vẫn dừng nhưng không có `id`, không trả lời được | `examples/a2a-agents#when-an-agent-needs-a-person` | H | ✅ cả hai trường hợp |
| 10 | Runtime chỉ cầm placeholder `kagent-credential-injected`; egress gateway ghi `authorization: Bearer <key>` vào request ra ngoài | `setup/model-providers/about-model-providers#how-a-credential-reaches-the-provider` | C | ✅ mock nhận key thật, request đi từ `atenet-egress` |
| 11 | Model tự host trong cluster dùng được qua `openAI.baseUrl` (ví dụ `http://…svc.cluster.local:…/v1`) | `setup/model-providers/byo-openai#self-hosted-vllm-behind-a-gateway` | A, C | ✅ `http://mock-llm.lab42.svc.cluster.local:8080/v1` |
| 12 | Huỷ task bằng `CancelTask`; lần gọi model bị cắt ngang không được tính usage | `examples/a2a-agents#read-a-task-later`, `#read-token-usage` | I | ✅ usage `null`; gateway cắt kết nối tới model |
| 13 | Task callback: URL phải HTTPS, không trỏ vào địa chỉ nội bộ/loopback; không đăng ký được trên task đã kết thúc; mặc định không ký → `/.well-known/jwks.json` trả `404`; không có chỗ xem kết quả giao | `examples/a2a-agents#task-callbacks` | J | ✅ nhưng IP nội bộ chỉ bị chặn lúc giao; log controller có lỗi giao |
| 14 | Đổi `stream` của ModelConfig tạo revision mới; phải tạo Session mới mới dùng được thay đổi | `setup/model-providers/about-model-providers#turn-off-model-streaming` | K | ✅ phải chờ revision mới (~3 s) |
| 15 | API của kagent ghi được Harness, AgentTemplate, EgressPolicy; chế độ `insecure` mặc định cho phép mọi lời gọi | `about/substrate-runtime/identity#resources-that-the-api-writes` | L, M | ✅ thêm: tạo/xoá SandboxTemplate, xem mọi namespace và Actor |
| 16 | Sandbox API: `request_id` chống tạo trùng (cùng input → cùng Sandbox, khác input → `AlreadyExists`); gọi file/process thiếu `kagent-sandbox-id` → lỗi; Sandbox đã xoá thì gửi lại `CreateSandbox` cũ → `FailedPrecondition` | `sandboxes/grpc` | M | ✅ |
| 17 | gRPC reflection tắt mặc định | `charts/kagent/values.yaml` (`config.server.grpcReflection`) | N | ✅ chart `false`, repo bật `true` |
| 18 | Bật `config.push.allowHttp` + `allowPrivateNetworks` thì callback tới được bên nhận HTTP trong cluster; thân là `StreamResponse` chứa `statusUpdate` (`taskId`, `contextId`, `status`); chỉ trạng thái cần người (`INPUT_REQUIRED`) và trạng thái kết thúc mới gửi, tiến trình thường thì không; chưa có khoá ký → không có header `Authorization` | `examples/a2a-agents#handle-deliveries`, `#secure-callback-deliveries` | O | ✅ 1 callback mỗi trạng thái, không có `WORKING`; không `Authorization` |
| 19 | Đặt `controller.push.signing.secretName` (Secret có `private-key.pem`, khoá Ed25519 PKCS#8): `/.well-known/jwks.json` công bố khoá công khai; mỗi lần giao kèm `Authorization: Bearer` là JWT EdDSA mới, sống 5 phút, `aud` = đúng URL callback kể cả query, claim `taskId` = `taskId` trong thân; issuer không đặt thì lấy từ `ui.externalUrl`, rồi tới địa chỉ A2A trong cluster | `operations/operational-considerations#sign-push-notification-callbacks`, `examples/a2a-agents#secure-callback-deliveries` | O | ✅ `aud` là danh sách; thêm claim `jti`, `nbf`; `kid` = sha256 của khoá |
| 20 | Bên nhận kiểm chữ ký theo JWKS thì phân biệt được callback giả (đúng mọi claim nhưng ký bằng khoá khác) | `examples/a2a-agents#secure-callback-deliveries` | O | ✅ token giả đúng mọi claim → chỉ chữ ký bắt được, `401` |
| 21 | Chỉ phản hồi `2xx` mới tính là giao xong; chuyển hướng (redirect) là lần thử hỏng, không đi theo; mỗi lần thử chờ tối đa `config.push.sendTimeout` (mặc định `5s`); hỏng thì thử lại (tối đa 10 lần) | `examples/a2a-agents#handle-deliveries`, `operations/operational-considerations#tune-push-notification-delivery` | O | ✅ `302`, `500`, quá hạn 2 s đều thử lại; không đi theo redirect |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `examples/a2a-agents`, `reference/a2a-metadata`
- `sandboxes/grpc`
- `setup/model-providers/byo-openai`, `setup/model-providers/about-model-providers`
- `about/substrate-runtime/identity`

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh`, `./scripts/kagent-verify.sh` ra `FAIL: 0` (script bật `grpcReflection` cho grpcurl). **Không cần key Gemini.**
- grpcurl 1.9.4 (cách cài: [lab 14](../14-vong-doi-session/README.md#chuẩn-bị)), `jq`, `curl`, `uuidgen`.
- Cluster kéo được image `docker.io/library/python:3.13-slim` (mock LLM và SandboxTemplate dùng chung image này).
- **Terminal 1** — **bắt buộc** cho grpcurl và curl (gọi thẳng `localhost:8083`). Để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH
  M=labs/42-a2a-grpc-api/manifests
  B=.runs/lab42; mkdir -p $B
  A=kagent/lab42-agent
  HITL=https://kagent.dev/extensions/hitl/v1
  USAGE=https://kagent.dev/extensions/usage/v1
  # a2a <method> <json> [header...]: gọi lf.a2a.v1.A2AService qua gRPC, luôn kèm A2A-Version: 1.0
  a2a() { local m=$1 d=$2; shift 2; grpcurl -plaintext -H 'A2A-Version: 1.0' "$@" -d "$d" localhost:8083 lf.a2a.v1.A2AService/$m; }
  # tin <chữ> [contextId]: JSON của một tin nhắn gửi lab42-agent
  tin() { jq -nc --arg a "$A" --arg t "$1" --arg c "${2:-}" --arg m "$(uuidgen)" '{tenant: $a, message: ({messageId: $m, role: "ROLE_USER", parts: [{text: $t}]} + (if $c != "" then {contextId: $c} else {} end))}'; }
  # mock [khoảng thời gian]: các lần gọi model mà mock LLM nhận (mặc định 2 phút gần nhất)
  mock() { kubectl -n lab42 logs deploy/mock-llm --since=${1:-2m} | grep '"loai": "chat"' | jq -c '{tu, stream, auth, lich_su, tra}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # --- dùng ở bước O ---
  C=oci://ghcr.io/kagent-dev/kagent/helm/kagent
  W=http://mock-llm.lab42.svc.cluster.local:8080/webhook
  # cho_api: đợi cổng 8083 trả lời lại (sau khi controller khởi động lại)
  cho_api() { for i in {1..60}; do curl -s -o /dev/null http://localhost:8083/.well-known/jwks.json && echo "8083 tra loi sau ~$(( i * 2 )) s" && return 0; sleep 2; done; echo "8083 chua tra loi"; }
  # goi <câu> <url callback>: Session mới, gửi một lượt kèm callback (lệnh trả ngay); ghi mã Session để xoá sau
  goi() { local s; s=$(kagent agent session create --agent lab42-agent -o json | jq -r .session.id) && echo $s >> $B/push-sessions && kagent agent invoke --session $s -t "$1" --push-url "$2" -o json | jq -c '{state: .task.status.state, task: .task.id}'; }
  # wh [khoảng]: các callback mock nhận được — đường, có chữ ký không, kết quả mock tự kiểm, trạng thái task trong thân
  wh() { kubectl -n lab42 logs deploy/mock-llm --since=${1:-2m} | grep '"loai": "webhook"' | jq -c '{t, duong, co_chu_ky, kiem, trang_thai: (.body.statusUpdate?.status?.state? // null)}'; }
  # cho_wh <chuỗi>: đợi tới khi mock nhận callback có đường chứa chuỗi đó (tối đa 60 s)
  cho_wh() { for i in {1..30}; do kubectl -n lab42 logs deploy/mock-llm --since=5m | grep '"loai": "webhook"' | grep -q -- "$1" && echo "callback $1 toi sau ~$(( i * 2 )) s" && return 0; sleep 2; done; echo "chua thay callback $1"; }
  # jwt_gia <aud> <taskId>: JWT cùng kiểu controller ký (kid thật, iss, aud, hạn, taskId đúng) nhưng ký bằng khoá KHÁC
  jwt_gia() { local hp; hp=$(python3 -I -c 'import base64,json,sys,time; b=lambda d: base64.urlsafe_b64encode(json.dumps(d,separators=(",",":")).encode()).rstrip(b"=").decode(); n=int(time.time()); print(b({"alg":"EdDSA","kid":sys.argv[1],"typ":"JWT"})+"."+b({"iss":sys.argv[2],"aud":sys.argv[3],"iat":n,"exp":n+300,"taskId":sys.argv[4]}))' "$KID" http://kagent-controller.kagent.svc.cluster.local:8083 "$1" "$2") && printf '%s' "$hp" >| $B/hp.txt && printf '%s.%s' "$hp" "$(openssl pkeyutl -sign -rawin -inkey $B/khoa-gia.pem -in $B/hp.txt | basenc --base64url | tr -d '=\n')"; }
  ```

## Các bước

Chạy **theo thứ tự**: các bước sau dùng biến của bước trước (`$T1`, `$C1`…).

### A — Dựng mock LLM, ModelConfig và agent

```bash
kubectl create namespace lab42 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n lab42 create configmap mock-llm --from-file=labs/42-a2a-grpc-api/mock-llm.py --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f $M/01-mock-llm.yaml
kubectl -n lab42 rollout status deploy/mock-llm --timeout=180s
kubectl apply -f $M/02-model.yaml -f $M/03-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab42-agent --timeout=300s
kubectl -n kagent get modelconfigs.api.kagent.dev lab42-mock -o json | jq -c '[.status.conditions[] | {type, status}]'
kubectl -n lab42 logs deploy/mock-llm | head -1
```

Mong đợi (nhận định 11): mock chạy (`{"loai": "khoi-dong", "cong": 8080, "python": "3.13…"}`), ModelConfig `Accepted` và `ResolvedRefs` = `True`, Agent `Ready` sau vài giây. Secret `lab42-mock-key` chứa key **giả**; mock dùng cùng giá trị đó (biến `KEY_MONG_DOI`) để nhận ra key được chèn đúng.

### B — Agent card

```bash
a2a GetExtendedAgentCard '{"tenant":"'$A'"}' | jq -c '{name, description, interfaces: [.supportedInterfaces[] | {protocolBinding, url, tenant}], capabilities}'
curl -s http://localhost:8083/agents/kagent/lab42-agent/.well-known/agent-card.json | jq -c '{name, skills}'
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8083/agents/kagent/khong-co/.well-known/agent-card.json
grpcurl -plaintext -d '{"tenant":"'$A'"}' localhost:8083 lf.a2a.v1.A2AService/GetExtendedAgentCard
```

Mong đợi (nhận định 1, 2):

- `name` `lab42_agent`; `description` đúng nguyên văn tiếng Việt của AgentTemplate; `JSONRPC` (URL `http://kagent-controller.kagent.svc.cluster.local:8083/agents/kagent/lab42-agent`) rồi `GRPC` (`tenant` `kagent/lab42-agent`) — docs ghi host ngắn hơn (`kagent-controller.kagent.svc`); `streaming`, `pushNotifications`, `extendedAgentCard` = `true`; hai extension `…/hitl/v1` (mô tả `Human approval and user input`, docs ghi khác) và `…/usage/v1`.
- Card qua HTTP cùng nội dung, `skills` là mảng rỗng `[]` (gRPC bỏ hẳn trường này); Agent không tồn tại → `404`.
- Thiếu header `A2A-Version` → `Code: FailedPrecondition` · `this version is not supported: requested "0.3", served "1.0"`.

### C — Gửi tin qua gRPC: Session, artifact, và model thấy gì

```bash
R=$(a2a SendMessage "$(tin 'xin chao mock')")
printf '%s' "$R" | jq -c '.task | {id, contextId, state: .status.state, tra_loi: [.artifacts[]?.parts[]?.text], status_text: .status.message}'
T1=$(printf '%s' "$R" | jq -r .task.id); C1=$(printf '%s' "$R" | jq -r .task.contextId)
a2a SendMessage "$(tin 'luot hai' $C1)" | jq -c '.task | {cung_session: (.contextId == "'$C1'"), tra_loi: [.artifacts[]?.parts[]?.text]}'
kagent agent session get $C1 -o json | jq -c '.session | {id, agent: .agent.ref.name}'
a2a GetTask '{"tenant":"'$A'","id":"'$T1'"}' | jq -c '{id, state: .status.state, tra_loi: [.artifacts[]?.parts[]?.text], history: [.history[].role]}'
kubectl -n lab42 logs deploy/mock-llm | grep '"loai": "chat"' | head -1 | jq -c '{model, stream, system, tools}'
mock
IP=$(kubectl -n lab42 logs deploy/mock-llm | grep '"loai": "chat"' | tail -1 | jq -r .tu); kubectl get pods -A -o wide | grep -w "$IP" | awk '{print $1, $2}'
```

Mong đợi (nhận định 3, 10):

- Lượt 1: `TASK_STATE_COMPLETED`, câu trả lời `mock tra loi #1: xin chao mock` nằm trong `artifacts`, `status.message` = `null`. `contextId` chính là ID của Session (CLI `session get` thấy Session đó của `lab42-agent`); `GetTask` trả lại đúng task, `history` chỉ có tin nhắn `ROLE_USER`.
- Lượt 2 cùng `contextId` → cùng Session; câu trả lời `mock tra loi #3: luot hai` — **#3** vì model nhận **3** tin nhắn vai `user`.
- Lần gọi model đầu: `model` `mock-model-1`, `stream` `true`, system prompt bắt đầu bằng `You are the lab 42 mock assistant.` rồi tới phần runtime tự thêm, 7 built-in tool `read_file`, `write_file`, `edit_file`, `list_files`, `grep_file`, `bash`, `ask_user`.
- Dòng `mock`: `auth` = `key-gia` — mock nhận key thật trong Secret, không phải placeholder. Lượt 2 có `lich_su` = `["user: xin chao mock","user: mock tra loi #1: xin chao mock","user: luot hai"]`: **câu trả lời trước của agent được gửi lại cho model dưới vai `user`**, không phải `assistant`.
- IP gọi mock là pod `atenet-egress-…` trong `ate-system`: request tới model đi qua egress gateway, không đi thẳng từ Actor.

### D — A2A qua HTTP JSON-RPC

```bash
U=http://localhost:8083/agents/kagent/lab42-agent
rpc() { curl -s $U -H 'Content-Type: application/json' -H 'A2A-Version: 1.0' -d "$(jq -nc --arg m "$1" --argjson p "$2" '{jsonrpc: "2.0", id: 1, method: $m, params: $p}')"; }
rpc SendMessage "$(tin 'qua JSON-RPC')" | jq -c '{error, state: .result.task.status.state, tra_loi: [.result.task.artifacts[]?.parts[]?.text]}'
rpc GetTask '{"id":"'$T1'"}' | jq -c '{error, state: .result.status.state}'
rpc message/send "$(tin 'ten phuong thuc cua A2A 0.3')" | jq -c '.error | {code, message}'
rpc SendMessage "$(tin 'sai tenant' | jq -c '.tenant = "kagent/khong-khop"')" | jq -c '.error | {code, message}'
curl -s $U -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"GetTask","params":{"id":"'$T1'"}}' | jq -c '.error | {code, message}'
curl -sN $U -H 'Content-Type: application/json' -H 'A2A-Version: 1.0' -d "$(jq -nc --argjson p "$(tin 'stream qua HTTP')" '{jsonrpc: "2.0", id: 2, method: "SendStreamingMessage", params: $p}')" | grep '^data:' | sed 's/^data: //' | jq -c '.result | {task: (.task.status.state // null), st: (.statusUpdate.status.state // null), manh: (.artifactUpdate.artifact.parts[0].text // null)} | del(..|nulls)'
```

Mong đợi (nhận định 2, 4, 5):

- `SendMessage` (tên phương thức của A2A 1.0) chạy: `TASK_STATE_COMPLETED`, `mock tra loi #1: qua JSON-RPC` (Session mới); `GetTask` đọc được `$T1`.
- Tên cũ của A2A 0.3 `message/send` → `-32601` `method not found`; `tenant` không khớp URL → `-32600` `tenant does not match the Agent URL`; thiếu `A2A-Version` → `-32009` `this version is not supported: requested "0.3", served "1.0"`.
- Stream qua HTTP là Server-Sent Events: `SUBMITTED` (2 lần), `WORKING`, từng mẩu `mock tra loi `, `#1: stream qua `, `HTTP`, mẩu cuối chứa **cả câu**, rồi `COMPLETED`.

### E — Stream qua gRPC

```bash
a2a SendStreamingMessage "$(tin 'dem mot hai ba bon nam sau bay tam' $C1)" | jq -c '{task: (.task.status.state // null), st: (.statusUpdate.status.state // null), manh: (.artifactUpdate | if . then {id: .artifact.artifactId[-6:], text: .artifact.parts[0].text, append, lastChunk} else null end)} | del(..|nulls)'
```

Mong đợi (nhận định 5): `SUBMITTED` hai lần, `WORKING`, rồi các mẩu cùng một `id` (mẩu đầu không có `append`, các mẩu sau `append: true`), một mẩu cuối `lastChunk: true` **không** có `append` chứa cả câu `mock tra loi #5: …`, rồi `COMPLETED`. Client nối mẩu phải coi mẩu cuối là **thay thế**, không nối tiếp — nếu không sẽ in câu trả lời hai lần.

### F — Liệt kê và đọc task

```bash
a2a ListTasks '{"tenant":"'$A'","contextId":"'$C1'"}' | jq -c '{so_task: (.tasks|length), totalSize, pageSize, nextPageToken, co_artifact: [.tasks[] | has("artifacts")]}'
a2a ListTasks '{"tenant":"'$A'","contextId":"'$C1'","pageSize":1,"includeArtifacts":true,"historyLength":0}' | jq -c '{so_task: (.tasks|length), totalSize, co_token: (.nextPageToken != null), history: [.tasks[] | (.history // [] | length)], tra_loi: [.tasks[].artifacts[]?.parts[]?.text]}'
a2a ListTasks '{"tenant":"'$A'","pageSize":101}'
a2a GetTask '{"tenant":"'$A'","id":"01a00000-0000-7000-8000-000000000000"}'
```

Mong đợi (nhận định 6): Session `$C1` có 3 task (`totalSize` 3, `pageSize` 50, không có `nextPageToken`, không task nào kèm artifact); trang 1 phần tử có token trang sau, `history` rỗng, kèm artifact của task **cũ nhất** (`#1: xin chao mock`); `pageSize` 101 → `InvalidArgument` · `page size must be between 1 and 100`; task không tồn tại → `NotFound` · `task not found`.

### G — Token usage

```bash
a2a GetTask '{"tenant":"'$A'","id":"'$T1'"}' | jq -c --arg u $USAGE '{usage_task: .metadata[$u], usage_tung_phan_hoi: [.artifacts[].metadata["kagent.dev/a2a/usage"]]}'
```

Mong đợi (nhận định 7, 8): `usage_task` = `{"cachedInputTokens":0,"inputTokens":1000,"outputTokens":50,"reasoningTokens":0,"totalTokens":1050}` — khớp số mock báo, **trừ** `cachedInputTokens`: mock báo 200 cached mà kagent ghi 0; **không có** danh sách `models` (lab 27 với Gemini cũng không có). Usage từng phản hồi nằm **trên artifact**, kiểu tên Gemini: `{"candidatesTokenCount":50,"promptTokenCount":1000,"totalTokenCount":1050}`.

### H — Hỏi người (HITL) qua A2A

```bash
hitl() { jq -nc --arg a "$A" --arg x "$HITL" --arg t "$1" --arg m "$(uuidgen)" '{tenant: $a, message: {messageId: $m, role: "ROLE_USER", extensions: [$x], parts: [{text: $t}]}}'; }
R=$(a2a SendMessage "$(hitl 'HOI_NGUOI truoc khi lam')" -H "A2A-Extensions: $HITL")
printf '%s' "$R" | jq -c --arg x $HITL '.task | {state: .status.state, cau_hoi: [.status.message.parts[]?.text], yeu_cau: .status.message.metadata[$x]}'
T2=$(printf '%s' "$R" | jq -r .task.id); C2=$(printf '%s' "$R" | jq -r .task.contextId); RID=$(printf '%s' "$R" | jq -r --arg x $HITL '.task.status.message.metadata[$x].id')
TL=$(jq -nc --arg a "$A" --arg x "$HITL" --arg t "$T2" --arg c "$C2" --arg r "$RID" --arg m "$(uuidgen)" '{tenant: $a, message: {messageId: $m, taskId: $t, contextId: $c, role: "ROLE_USER", extensions: [$x], parts: [{text: "staging"}], metadata: {($x): {type: "ask_user_response", id: $r, answers: [{answer: ["staging"]}]}}}}')
a2a SendMessage "$TL" -H "A2A-Extensions: $HITL" | jq -c --arg u $USAGE '.task | {state: .status.state, loai_phan: [.artifacts[].parts[] | (.metadata["kagent.dev/a2a/part-type"] // "text")], tra_loi: [.artifacts[].parts[].text // empty], usage: .metadata[$u]}'
mock 1m | tail -2
R=$(a2a SendMessage "$(tin 'HOI_NGUOI khong xin extension')")
printf '%s' "$R" | jq -c --arg x $HITL '.task | {state: .status.state, cau_hoi: [.status.message.parts[]?.text], co_id: (.status.message.metadata[$x].id != null)}'
a2a CancelTask '{"tenant":"'$A'","id":"'$(printf '%s' "$R" | jq -r .task.id)'"}' | jq -c '{state: .status.state}'
```

Mong đợi (nhận định 7, 9):

- Có extension: `TASK_STATE_INPUT_REQUIRED`, câu hỏi `Moi truong nao?`, yêu cầu `{"id":"adk-…","questions":[{"choices":["dev","staging","prod"],"multiple":false,…}],"type":"ask_user_request"}`.
- Trả lời → `TASK_STATE_COMPLETED`; artifact gồm `function_call`, `function_response` (chờ), `function_response` (có câu trả lời), rồi `text` `mock nhan ket qua tool ask_user: [{"answer":["staging"],…}]`; usage `inputTokens` 2000, `outputTokens` 100, `totalTokens` 2100 — cộng **hai** lần gọi model.
- Hai dòng `mock`: lần 1 `tra` = `tool`; lần 2 `lich_su` có `assistant: (tool_calls)` và `tool: [{"answer":["staging"]…` — **trong một lượt** vai trò đúng chuẩn OpenAI.
- Không xin extension: vẫn `INPUT_REQUIRED` với câu hỏi dạng chữ, `co_id` = `false` → không trả lời được; `CancelTask` → `TASK_STATE_CANCELED`.

### I — Huỷ task, Session bận, nối lại luồng

```bash
nhanh() { jq -nc --argjson t "$(tin "$1" ${2:-})" '$t + {configuration: {returnImmediately: true}}'; }
R=$(a2a SendMessage "$(nhanh 'viec CHAM se bi huy')"); printf '%s' "$R" | jq -c '.task | {state: .status.state}'
T3=$(printf '%s' "$R" | jq -r .task.id); C3=$(printf '%s' "$R" | jq -r .task.contextId); sleep 3
a2a GetTask '{"tenant":"'$A'","id":"'$T3'"}' | jq -c '{state: .status.state}'
a2a SendMessage "$(tin 'chen ngang' $C3)"
a2a CancelTask '{"tenant":"'$A'","id":"'$T3'"}' | jq -c --arg u $USAGE '{state: .status.state, usage: .metadata[$u]}'
a2a CancelTask '{"tenant":"'$A'","id":"'$T3'"}' | jq -c '{state: .status.state}'
R=$(a2a SendMessage "$(nhanh 'viec CHAM de theo doi')"); T4=$(printf '%s' "$R" | jq -r .task.id); sleep 2
a2a SubscribeToTask '{"tenant":"'$A'","id":"'$T4'"}' | jq -c '{task: (.task.status.state // null), manh: (.artifactUpdate.artifact.parts[0].text // null)} | del(..|nulls)'
kubectl -n lab42 logs deploy/mock-llm --since=2m | grep '"loai": "ben-goi-dong-ket-noi"' | jq -c '{loai, tu}'
```

Mong đợi (nhận định 12):

- `returnImmediately: true` → trả về ngay với `TASK_STATE_SUBMITTED`; 3 giây sau `TASK_STATE_WORKING`.
- Gửi tin khác vào Session đang chạy task → `Code: FailedPrecondition` · `resource conflict` (lý do `UNSUPPORTED_OPERATION`): **một Session chỉ chạy một task một lúc**.
- `CancelTask` → `TASK_STATE_CANCELED`, `usage` = `null` (lần gọi model bị cắt không được tính); huỷ lần hai vẫn trả task `CANCELED`, không lỗi.
- `SubscribeToTask` nối vào task đang chạy: `TASK_STATE_WORKING`, các mẩu câu trả lời, `COMPLETED` (chờ ~30 giây).
- Log mock có `ben-goi-dong-ket-noi` từ IP của egress gateway: huỷ task cắt luôn kết nối tới model.

### J — Task callback (push)

```bash
curl -s -o /dev/null -w 'jwks: %{http_code}\n' http://localhost:8083/.well-known/jwks.json
S=$(kagent agent session create --agent lab42-agent -o json | jq -r .session.id)
kagent agent invoke --session $S -t "xin chao" --push-url http://mock-llm.lab42.svc.cluster.local:8080/webhook
kagent agent invoke --session $S -t "xin chao" --push-url 'https://u:p@receiver.example/cb'
R=$(kagent agent invoke --session $S -t "viec CHAM co callback" --push-url https://10.0.0.1/callback --push-id cb-mot -o json); printf '%s' "$R" | jq -c '{state: .task.status.state, pushConfig}'
T5=$(printf '%s' "$R" | jq -r .task.id)
kagent agent session push create $S $T5 --id cb-hai --url https://receiver.example/audit
kagent agent session push list $S $T5
kagent agent session push get $S $T5 cb-hai -o json
kagent agent session push delete $S $T5 cb-hai
sleep 35
kagent agent session push create $S $T5 --id cb-ba --url https://receiver.example/muon
kagent agent session push list $S $T5 -o json
kubectl -n kagent logs deploy/kagent-controller --since=2m | grep 'push delivery attempt failed' | jq -c '{time: .time[11:19], error}' | head -3
```

Mong đợi (nhận định 13):

- `jwks: 404`: bản cài mặc định không ký callback.
- URL `http://` → `push URL must be an absolute HTTPS URL without credentials (HTTP requires push.allowHttp)` (server từ chối); URL có user/mật khẩu → CLI tự từ chối (`… without credentials`).
- URL `https://10.0.0.1/…` (địa chỉ nội bộ) **vẫn đăng ký được**: lệnh trả ngay `TASK_STATE_SUBMITTED` và `pushConfig` `cb-mot`.
- `push create/list/get/delete` chạy trên task đang chạy; sau khi task xong: `cannot register a callback on a terminal task`, nhưng `cb-mot` vẫn còn trong danh sách.
- Log controller (mức `ERROR`): `push delivery attempt failed` · `push notification target resolves to a blocked address range: 10.0.0.1` — địa chỉ nội bộ bị chặn **lúc giao**, không phải lúc đăng ký; các lần thử lại cách nhau tăng dần. Kết quả giao không xem được qua API, nhưng **có** trong log controller.

### K — Đổi `stream`: revision mới, Session mới

```bash
R0=$(kubectl -n kagent get agents.api.kagent.dev lab42-agent -o jsonpath='{.status.latestSuccessfulRevision}'); echo "revision cu: ${R0:0:12}"
kubectl -n kagent patch modelconfigs.api.kagent.dev lab42-mock --type merge -p '{"spec":{"stream":false}}'
for i in {1..90}; do R1=$(kubectl -n kagent get agents.api.kagent.dev lab42-agent -o jsonpath='{.status.latestSuccessfulRevision}'); [ "$R1" != "$R0" ] && break; sleep 1; done; echo "revision moi ${R1:0:12} sau ~$i s"
S6=$(kagent agent session create --agent lab42-agent -o json | jq -r .session.id)
for s in $C1 $S6; do kagent agent session get $s -o json | jq -c '.session | {id: .id[-6:], revision: .preparedRevision[0:12]}'; kagent agent invoke --session $s -t "thu stream" >/dev/null; done
mock 1m | tail -2 | jq -c '{stream}'
kubectl -n kagent patch modelconfigs.api.kagent.dev lab42-mock --type merge -p '{"spec":{"stream":true}}'
```

Mong đợi (nhận định 14): sau vài giây Agent có `latestSuccessfulRevision` mới. Session cũ `$C1` vẫn ghim revision cũ → model nhận `stream: true`; Session `$S6` tạo sau khi revision mới sẵn sàng → `stream: false`. Tạo Session **ngay** sau khi sửa (trước khi revision mới xong) vẫn nhận revision cũ — khi soạn lab đã gặp: Session tạo 5 giây sau khi sửa vẫn stream.

### L — gRPC API: có những gì, ai gọi được gì

```bash
grpcurl -plaintext localhost:8083 list
grpcurl -plaintext localhost:8083 describe kagent.api.v1.SandboxTemplateService | grep rpc | sed 's/ returns.*//'
grpcurl -plaintext -d '{}' localhost:8083 kagent.api.v1.SystemService/GetVersion | jq -c '.'
grpcurl -plaintext -H 'x-user-id: khach@example.com' -d '{}' localhost:8083 kagent.api.v1.SystemService/GetCurrentUser | jq -c '.'
grpcurl -plaintext -H 'x-user-id: khach@example.com' -d '{}' localhost:8083 kagent.api.v1.SystemService/ListNamespaces | jq -c '[.namespaces[].name]'
grpcurl -plaintext -H 'x-user-id: khach@example.com' -d '{}' localhost:8083 kagent.api.v1.SystemService/ListSubstrateActors | jq -c '{so_actor: (.actors|length), co_session_cua_admin: ([.actors[].metadata.name] | index("session-'$C1'") != null)}'
grpcurl -plaintext -d '{}' localhost:8083 kagent.runtime.v1.BootstrapService/GetBootstrapConfig
grpcurl -plaintext -d '{"ref":{"namespace":"kagent","name":"lab42-mock"}}' localhost:8083 kagent.api.v1.ModelService/GetModelConfig | grep -q 'lab42-khong-phai-key-that' && echo "LO KEY" || echo "GetModelConfig khong tra gia tri key"
```

Mong đợi (nhận định 15):

- `list` in **23** service: ngoài các service docs nhắc (`SessionService`, `CheckpointService`, `SandboxService`, `SandboxTemplateService`, `ScheduledRunService`, `SystemService`, `AgentIdentityService`, `lf.a2a.v1.A2AService`, hai service guest `ateenv.v1alpha.*`) còn `AgentService`, `AgentTemplateService`, `HarnessService`, `ModelService`, `EgressPolicyService`, `PromptTemplateService`, `ToolService` và ba service của runtime `kagent.runtime.v1.*` (`BootstrapService`, `MemoryService`, `TaskStoreService`).
- `SandboxTemplateService` có cả `CreateSandboxTemplate`, `DeleteSandboxTemplate` (docs chỉ nhắc `ListSandboxTemplates`).
- `GetVersion` → `1.0.1`; `GetCurrentUser` trả đúng danh tính tự khai trong `x-user-id` (`khach@example.com`).
- Với danh tính `khach@example.com`: `ListNamespaces` liệt kê **mọi** namespace của cluster; `ListSubstrateActors` thấy cả Actor của Session thuộc `admin@kagent.dev` (`co_session_cua_admin` = `true`).
- `BootstrapService` (của runtime) từ chối: `Code: Unauthenticated` · `One bootstrap credential is required`. `GetModelConfig` không trả giá trị key.

### M — Sandbox qua gRPC

```bash
kubectl create --dry-run=client -o json -f $M/04-sandbox-template.yaml | jq -c '{ref: {namespace: .metadata.namespace, name: .metadata.name}, resource: {apiVersion: .apiVersion, kind: .kind, value: .}}' | grpcurl -plaintext -d @ localhost:8083 kagent.api.v1.SandboxTemplateService/CreateSandboxTemplate | jq -c '{ref: .sandboxTemplate.ref, ghi_boi: ([.sandboxTemplate.resource.value.metadata.managedFields[]?.manager] | unique)}'
kubectl -n kagent wait --for=condition=Ready sandboxtemplates.api.kagent.dev/lab42-python --timeout=300s
grpcurl -plaintext -d '{"namespace":"kagent"}' localhost:8083 kagent.api.v1.SandboxTemplateService/ListSandboxTemplates | jq -c '.sandboxTemplates[] | {ref, workloadImage}'
RQ="lab42-$(uuidgen)"
sb_tao() { grpcurl -plaintext -d "$(jq -nc --arg r "$RQ" --arg n "$1" '{sandbox_template: {namespace: "kagent", name: "lab42-python"}, request_id: $r, name: $n, ttl: "900s"}')" localhost:8083 kagent.api.v1.SandboxService/CreateSandbox; }
SB=$(sb_tao grpc-demo | jq -r .sandbox.id); echo "SB=$SB"
sb_tao grpc-demo | jq -c '{cung_id: (.sandbox.id == "'$SB'"), state: .sandbox.state}'
sb_tao ten-khac
grpcurl -plaintext -d '{"path":"input.json","mode":420,"chunk":"'$(printf '[2,3,5]\n' | base64)'"}' localhost:8083 ateenv.v1alpha.FileSystemService/WriteFile
grpcurl -plaintext -H "kagent-sandbox-id: $SB" -d '{"path":"input.json","mode":420,"chunk":"'$(printf '[2,3,5]\n' | base64)'"}' localhost:8083 ateenv.v1alpha.FileSystemService/WriteFile | jq -c '.'
P=$(grpcurl -plaintext -H "kagent-sandbox-id: $SB" -d '{"command":["python3","-c","import json; v = json.load(open(\"input.json\")); print(json.dumps({\"count\": len(v), \"sum\": sum(v)}))"]}' localhost:8083 ateenv.v1alpha.ProcessService/StartProcess | jq -r .processId); echo "P=$P"
grpcurl -plaintext -H "kagent-sandbox-id: $SB" -d '{"process_id":"'$P'","follow":true}' localhost:8083 ateenv.v1alpha.ProcessService/StreamProcessOutput >| $B/out.json
jq -r '.stdout // empty' $B/out.json | base64 -d
grpcurl -plaintext -H "kagent-sandbox-id: $SB" -d '{"path":"input.json"}' localhost:8083 ateenv.v1alpha.FileSystemService/ReadFile | jq -r .chunk | base64 -d
grpcurl -plaintext -H 'x-user-id: khach@example.com' -H "kagent-sandbox-id: $SB" -d '{"path":"input.json"}' localhost:8083 ateenv.v1alpha.FileSystemService/ReadFile
grpcurl -plaintext -d '{"sandbox_id":"'$SB'"}' localhost:8083 kagent.api.v1.SandboxService/DeleteSandbox | jq -c '.sandbox | {state, operation}'
sb_tao grpc-demo
grpcurl -plaintext -d '{"ref":{"namespace":"kagent","name":"lab42-python"}}' localhost:8083 kagent.api.v1.SandboxTemplateService/DeleteSandboxTemplate | jq -c '.'
kubectl -n kagent get sandboxtemplates.api.kagent.dev lab42-python
```

Mong đợi (nhận định 15, 16):

- `CreateSandboxTemplate` tạo SandboxTemplate thật trong cluster, ghi bằng field manager `app` (controller) — một người gọi API không cần quyền Kubernetes nào; template `Ready` sau vài giây (image đã có sẵn trên node).
- `CreateSandbox` trả ngay Sandbox `RUNTIME_STATE_READY`; gọi lại cùng `request_id` cùng input → cùng ID; khác input (`name`) → `AlreadyExists` · `request_id was used for different input`.
- `WriteFile` thiếu header → `InvalidArgument` · `exactly one kagent-sandbox-id metadata value is required`; có header → `{"bytesWritten":"8"}`; chương trình in `{"count": 3, "sum": 10}`; đọc lại được `[2,3,5]`.
- Người khác (`khach@example.com`) dù biết ID: `NotFound` · `Sandbox or process not found`.
- `DeleteSandbox` → `RUNTIME_STATE_DELETED`; gửi lại `CreateSandbox` cũ → `FailedPrecondition` · `Sandbox is expired, deleted, suspended, or unavailable for this operation`; `DeleteSandboxTemplate` xoá luôn resource trong cluster (`kubectl get` → `NotFound`).

### N — Reflection mặc định

```bash
grep -n -B2 -A1 'grpcReflection' upstream/1.0.1/charts/kagent/values.yaml
helm get values kagent -n kagent -o json | jq '.config.server.grpcReflection'
```

Mong đợi (nhận định 17): chart mặc định `grpcReflection: false`; bản cài của repo đặt `true` (nên grpcurl mới liệt kê được service ở bước L). Không có reflection thì grpcurl cần file `.proto` của kagent.

### O — Giao callback thật và ký callback (đổi tạm Helm values)

Bước này đổi Helm values của kagent hai lần rồi trả lại; mỗi lần controller khởi động lại. Mock (bên nhận) tự kiểm callback đúng như docs dặn: chữ ký theo JWKS lấy từ issuer tin cậy, `iss`, `aud`, hạn, `taskId` — sai một điều là trả `401`. Mock không ghi token.

Lần 1 — cho giao tới địa chỉ HTTP trong cluster, chưa ký:

```bash
helm get values kagent -n kagent -o yaml >| $B/kagent-values-goc.yaml
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set config.push.allowHttp=true --set config.push.allowPrivateNetworks=true --wait --timeout 5m | tail -1
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
```

Controller vừa khởi động lại nên lệnh ở Terminal 1 đã thoát: **chạy lại port-forward** ở Terminal 1, rồi:

```bash
cho_api
: >| $B/push-sessions
goi "callback chua ky" "$W?lan=1"
goi "HOI_NGUOI ban thich mau gi" "$W?lan=2"
cho_wh 'lan=1'
cho_wh 'lan=2'
sleep 5
wh 2m
```

Lần 2 — tạo khoá Ed25519, bật ký callback, rút `sendTimeout` xuống 2 giây:

```bash
openssl genpkey -algorithm ed25519 -out $B/private-key.pem
kubectl -n kagent create secret generic kagent-push-signing --from-file=private-key.pem=$B/private-key.pem
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set controller.push.signing.secretName=kagent-push-signing --set config.push.sendTimeout=2s --wait --timeout 5m | tail -1
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
kubectl -n kagent get cm kagent-controller -o jsonpath='{.data.controller\.yaml}' | grep -A7 '^push:'
```

Controller lại khởi động lại: **chạy lại port-forward** ở Terminal 1, rồi:

```bash
cho_api
curl -s http://localhost:8083/.well-known/jwks.json | jq -c .
X=$(openssl pkey -in $B/private-key.pem -pubout -outform DER | tail -c 32 | basenc --base64url | tr -d '=')
KID=$(curl -s http://localhost:8083/.well-known/jwks.json | jq -r '.keys[0].kid')
curl -s http://localhost:8083/.well-known/jwks.json | jq -r --arg x "$X" '"x trung khoa cong khai cua private-key.pem: \(.keys[0].x == $x)"'
[ "$KID" = "$(openssl pkey -in $B/private-key.pem -pubout -outform DER | tail -c 32 | openssl dgst -sha256 -binary | basenc --base64url | tr -d =)" ] && echo "kid = sha256 cua khoa cong khai (base64url)" || echo "kid tinh cach khac"
goi "callback co ky" "$W?lan=3&nhom=a"
cho_wh 'lan=3'
wh 1m | grep 'lan=3'
```

Callback giả: đúng `kid`, `iss`, `aud`, hạn, `taskId` của task vừa rồi, nhưng ký bằng khoá khác — gửi thẳng vào mock từ trong pod của nó:

```bash
T3=$(kubectl -n lab42 logs deploy/mock-llm --since=2m | grep '"loai": "webhook"' | grep 'lan=3' | tail -1 | jq -r .body.statusUpdate.taskId)
openssl genpkey -algorithm ed25519 -out $B/khoa-gia.pem
TOK=$(jwt_gia "http://localhost:8080/webhook?lan=gia" "$T3")
kubectl -n lab42 exec deploy/mock-llm -- python3 -I -c 'import http.client as h,json,sys; c=h.HTTPConnection("localhost",8080); c.request("POST","/webhook?lan=gia",body=json.dumps({"statusUpdate":{"taskId":sys.argv[2],"contextId":"gia","status":{"state":"TASK_STATE_COMPLETED"}}}),headers={"Authorization":"Bearer "+sys.argv[1],"Content-Type":"application/json"}); print("mock tra ma", c.getresponse().status)' "$TOK" "$T3"
wh 1m | grep 'lan=gia'
```

Bên nhận trả lỗi, chuyển hướng, trả lời chậm hơn `sendTimeout`:

```bash
goi "ben nhan tra 500" "$W?lan=4&ma=500"
goi "ben nhan tra 302" "$W?lan=5&ma=302"
goi "ben nhan cham 3 giay" "$W?lan=6&cham=3"
sleep 45
wh 3m | jq -r '"\(.t) \(.duong)"' | grep -E 'lan=[456]|bi-chuyen'
kubectl -n kagent logs deploy/kagent-controller --since=2m | grep 'push delivery attempt failed' | jq -r '.error' | sed -E 's/[0-9a-f-]{36}/<id>/g' | sort | uniq -c
```

Trả lại cấu hình:

```bash
for s in $(<$B/push-sessions); do del $s; done
helm upgrade kagent $C --version 1.0.1 -n kagent --reset-values -f $B/kagent-values-goc.yaml --wait --timeout 5m | tail -1
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
helm get values kagent -n kagent -o yaml | diff - $B/kagent-values-goc.yaml && echo "kagent: values giong het ban goc"
kubectl -n kagent delete secret kagent-push-signing
rm -f $B/private-key.pem $B/khoa-gia.pem $B/hp.txt
```

Controller lại khởi động lại: **chạy lại port-forward** ở Terminal 1, rồi:

```bash
cho_api
curl -s -o /dev/null -w 'jwks: %{http_code}\n' http://localhost:8083/.well-known/jwks.json
```

Mong đợi (nhận định 18–21):

- **Lần 1 (chưa ký):** callback `lan=1` (`TASK_STATE_COMPLETED`) và `lan=2` (`TASK_STATE_INPUT_REQUIRED` — agent dừng hỏi người) tới mock sau vài giây; mỗi task đúng **một** callback (không có `WORKING`); `co_chu_ky` `false`, `kiem` `null` — bên nhận không phân biệt được với một người gọi bất kỳ.
- **Cấu hình lần 2:** mục `push:` có `issuer: http://kagent-controller.kagent.svc.cluster.local:8083` (có sẵn cả khi chưa ký — lấy từ địa chỉ trong cluster vì không đặt `ui.externalUrl`), `sendTimeout: 2s`, `signingPrivateKeyFile: /etc/kagent/secrets/push-private-key.pem`.
- **JWKS:** một khoá `OKP`/`Ed25519`, `alg` `EdDSA`, `use` `sig`; `x trung khoa cong khai cua private-key.pem: true`; `kid = sha256 cua khoa cong khai (base64url)` — không phải thumbprint RFC 7638 (docs không nói cách tính).
- **`lan=3` (có ký):** `co_chu_ky` `true`, mock kiểm `hop_le` `true`: `alg` `EdDSA`, `kid` như JWKS, `iss` = issuer trên, `aud` là **danh sách** một phần tử = đúng URL đã đăng ký kể cả query (`…/webhook?lan=3&nhom=a`), `song_giay` `300`, claim `aud, exp, iat, iss, jti, nbf, taskId` (không có `sub`), `taskId` trùng thân.
- **Callback giả:** `mock tra ma 401`; `chu_ky` `false` trong khi `iss_dung`, `aud_dung`, `con_han`, `taskId_dung` đều `true` — chỉ chữ ký phân biệt được thật/giả.
- **Bên nhận hỏng:** `500`, `302` và trả lời chậm 3 s (quá `sendTimeout` 2 s) đều tính là lần thử hỏng và được thử lại — trong 45 s mỗi callback 4 lần, cách nhau ~8, ~12, ~22 s; `302` không được đi theo (không có lần gọi `bi-chuyen`). Log controller: `push notification endpoint returned non-success status: 302 Found` / `500 Internal Server Error`, `send push notification: Post "…cham=3": context deadline exceeded`. Có thể thấy thêm lần giao tới `https://10.0.0.1/callback` của bước J: callback đăng ký từ trước, nay `allowPrivateNetworks` mở nên controller thử giao thật (hết giờ) — lượt giao chờ được giữ qua các lần controller khởi động lại.
- **Trả lại:** `kagent: values giong het ban goc`; `jwks: 404`.

## Kết quả

Chạy 2026-12-01 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) với mock LLM — evidence: [vòng 1](evidence/2026-12-01-vong1.log), [vòng 2](evidence/2026-12-01-vong2.log), [vòng 3](evidence/2026-12-01-vong3.log) — vòng 3 chạy lại sau khi mock ghi thêm 3 trường log cho lab 40, kết quả như vòng 2; [vòng 4](evidence/2026-12-01-vong4.log) — vòng 4 chạy lại sau khi mock thêm phần giải JWT cho lab 50, kết quả như vòng 3 (chỉ khác mã và thời gian); [vòng 5](evidence/2026-12-01-vong5.log), [vòng 6](evidence/2026-12-01-vong6.log) — thêm bước O (callback thật, có ký; đổi tạm Helm values rồi trả lại), vòng 6 sạch. Mỗi vòng ~2 phút, phần lớn là chờ ba việc `CHAM` (30 giây mỗi việc). 13 lệnh thoát khác 0 ở mỗi vòng đều là lỗi lab cố ý gây ra để kiểm.

| Bước | Thấy gì (vòng 2) | Khớp mong đợi? |
|---|---|:---:|
| A | mock chạy; ModelConfig `Accepted`, `ResolvedRefs`; Agent `Ready` | ✅ |
| B | card đúng docs trừ host URL dài hơn và mô tả extension HITL khác; HTTP có `skills: []`; `404`; thiếu header → `FailedPrecondition` | ✅ |
| C | `contextId` là Session ID; trả lời nằm trong artifact; model nhận key thật từ egress gateway `atenet-egress`; **câu trả lời cũ gửi lại cho model dưới vai `user`** | ✅ (phát hiện mới) |
| D | JSON-RPC `SendMessage`, `GetTask`; mã lỗi `-32601`, `-32600`, `-32009`; stream SSE | ✅ |
| E | `SUBMITTED` ×2, `WORKING`, 5 mẩu nối + 1 mẩu cuối thay thế cả câu, `COMPLETED` | ✅ |
| F | 3 task, `totalSize` 3, `pageSize` 50; `pageSize` 101 → lỗi; task lạ → `NotFound` | ✅ |
| G | usage khớp số mock, trừ `cachedInputTokens` 0 (mock báo 200) và không có `models`; usage từng phản hồi nằm trên artifact | ✅ (2 điểm khác docs) |
| H | HITL đủ vòng: `INPUT_REQUIRED` → trả lời → `COMPLETED`, usage cộng 2 lần gọi; không xin extension → không có `id` | ✅ |
| I | `returnImmediately` 0,4 s; Session bận → `resource conflict`; huỷ → `CANCELED`, usage `null`; `SubscribeToTask` nối được; gateway cắt kết nối tới model | ✅ |
| J | `jwks` `404`; URL `http://` và URL có mật khẩu bị từ chối; IP nội bộ đăng ký được, bị chặn lúc giao; quản lý callback bằng CLI; task xong → không đăng ký thêm | ✅ |
| K | revision mới sau ~3 s; Session cũ vẫn stream, Session mới không | ✅ |
| L | 23 service; `khach@example.com` thấy mọi namespace và Actor của admin; `BootstrapService` → `Unauthenticated`; không lộ key | ✅ |
| M | SandboxTemplate tạo/xoá qua gRPC (field manager `app`); Sandbox `READY` 0,2 s; `request_id` chống trùng; thiếu header → lỗi; người khác `NotFound` | ✅ |
| N | chart mặc định `false`; bản cài của repo `true` | ✅ |
| O (vòng 6) | chưa ký: 2 callback (`COMPLETED`, `INPUT_REQUIRED`), không `Authorization`; có ký: JWKS khớp khoá, JWT EdDSA 300 s, `aud` đúng URL kể cả query, mock kiểm `hop_le: true`; token giả → `401` chỉ vì chữ ký; `500`/`302`/chậm 3 s → 4 lần thử trong 45 s, không đi theo redirect; values trả nguyên, `jwks: 404` | ✅ |

**Docs nói khác hoặc không nói** (chi tiết trong evidence):

| Điểm | Docs | Thực tế |
|---|---|---|
| Host trong agent card | `kagent-controller.kagent.svc:8083` | `kagent-controller.kagent.svc.cluster.local:8083` |
| Mô tả extension HITL | `Human in the loop for tool approval, ask user, and nested subagents` | `Human approval and user input` |
| Usage của từng phản hồi | trên task event, "không trên artifact" | trên artifact (`kagent.dev/a2a/usage`) |
| `cachedInputTokens` | phần input do cache của provider phục vụ | luôn `0` với provider `OpenAI` dù endpoint báo `cached_tokens` 200 (stream lẫn không stream) |
| `models` trong usage | danh sách theo từng model | không có (lab 27 với Gemini cũng không) |
| Thứ tự sự kiện stream | `SUBMITTED` → `WORKING` → các mẩu | `SUBMITTED` lặp hai lần; mẩu cuối (`lastChunk`) chứa cả câu, phải thay chứ không nối |
| Lịch sử gửi cho model | không nói | câu trả lời trước của agent gửi dưới vai `user` (provider `OpenAI`); trong một lượt thì `assistant`/`tool` đúng chuẩn |
| Session đang chạy task | không nói | tin thứ hai → `FailedPrecondition` `resource conflict` |
| Callback tới địa chỉ nội bộ | URL không được trỏ vào địa chỉ nội bộ | đăng ký vẫn nhận; chặn lúc giao, thử lại theo lịch gấp đôi, dừng khi xoá Session |
| Kết quả giao callback | "không có gì báo giao lỗi" | API không báo, nhưng log controller có `push delivery attempt failed` mức `ERROR` |
| gRPC API | các trang docs nhắc ~8 service | 23 service, gồm `AgentService`, `HarnessService`, `ModelService`, `EgressPolicyService`, `ToolService`, `PromptTemplateService` và 3 service của runtime |
| Đổi `stream` | tạo Session mới để dùng | phải chờ revision mới sẵn sàng (~3 s); Session tạo sớm hơn vẫn nhận revision cũ |
| `kid` của JWKS callback | không nói cách tính | base64url(sha256(khoá công khai 32 byte)) — không phải thumbprint RFC 7638 |
| Claim của JWT callback | `aud` = URL callback, `taskId` | `aud` là **danh sách** một phần tử; thêm `jti`, `nbf`; không có `sub` |
| Issuer khi không đặt `config.push.issuer` | lấy từ `ui.externalUrl`, rồi địa chỉ A2A trong cluster | `http://kagent-controller.kagent.svc.cluster.local:8083` — có trong cấu hình cả khi chưa bật ký |
| Lượt giao chờ khi đổi cấu hình | số lần thử giữ qua lần khởi động lại | đúng: callback tới `10.0.0.1` đăng ký ở bước J được giao thử lại ngay khi bật `allowPrivateNetworks` |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| khi soạn | A, C | sau `rollout restart`, request tới model vẫn vào pod mock cũ đang `Terminating`; `kubectl logs deploy/mock-llm` đọc nhầm pod cũ, không thấy lượt gọi mới | mock chạy là PID 1, không cài handler SIGTERM nên bỏ qua tín hiệu, sống thêm 30 giây và giữ kết nối keep-alive của egress gateway | mock thoát ngay khi nhận SIGTERM; Deployment `terminationGracePeriodSeconds: 5` | hướng dẫn |
| khi soạn | I | log mock lẫn traceback `BrokenPipeError` sau khi huỷ task, `jq` báo lỗi đọc log | egress gateway đóng kết nối khi task bị huỷ, mock vẫn ghi tiếp | bắt `BrokenPipeError`/`ConnectionResetError`, ghi một dòng `ben-goi-dong-ket-noi` — và dùng chính dòng đó làm bằng chứng ở bước I | hướng dẫn |
| khi soạn | K | Session tạo 5 giây sau khi sửa `stream: false` vẫn gọi model với `stream: true` | Session ghim revision lúc tạo; revision mới chưa xong | chờ `latestSuccessfulRevision` đổi rồi mới tạo Session (vòng chờ ở bước K) | hướng dẫn · docs |
| vòng 1 | B | card HTTP có `skills: []`, Mong đợi ghi `null` | gRPC bỏ trường rỗng, JSON của HTTP giữ mảng rỗng | sửa Mong đợi | hướng dẫn |
| vòng 1 | I, M | Mong đợi thiếu lý do `UNSUPPORTED_OPERATION` và thông báo `FailedPrecondition` của `CreateSandbox` | thiếu sót khi viết | bổ sung | hướng dẫn |
| vòng 2 | — | không gặp lỗi | | | |
| vòng 3 | — | không gặp lỗi (chạy lại với mock mới) | | | |
| vòng 4 | — | không gặp lỗi (chạy lại với mock có phần giải JWT của lab 50) | | | |
| vòng 5 | O | `grep -A7 ' push:'` không ra gì (thoát 1) | mục `push:` nằm ở cấp ngoài cùng của `controller.yaml`, không thụt lề | đổi thành `grep -A7 '^push:'` | hướng dẫn |
| vòng 5 | O | lệnh kiểm in `kid khong phai thumbprint RFC 7638` | đoán sai cách tính `kid` (docs không nói) | tính thử: `kid` = base64url(sha256(khoá công khai)); sửa lệnh kiểm | hướng dẫn · docs |
| vòng 6 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- A2A 1.0 đầy đủ trên cả gRPC lẫn HTTP JSON-RPC: card, gửi, stream (SSE), đọc/liệt kê/huỷ task, nối lại luồng, HITL; lỗi trả đúng mã chuẩn
- Credential injection chạy cả với endpoint tự host trong cluster: agent chỉ cầm placeholder, model nhận key qua egress gateway
- Token usage theo task cộng đúng mọi lần gọi model; callback mặc định chặn HTTP và địa chỉ nội bộ; Sandbox API chống tạo trùng và cô lập theo người tạo
- Ký callback theo chuẩn (Ed25519, JWKS, JWT ngắn hạn ghim đúng URL và `taskId`): bên nhận kiểm được bằng thư viện JWT thông thường, token giả bị lộ ở chữ ký; thử lại có lịch giãn dần, không đi theo redirect
- Endpoint tương thích OpenAI cho phép thử mọi luồng (kể cả HITL) mà không tốn token

**Nhược điểm / giới hạn**

- Với provider `OpenAI`, lịch sử gửi cho model ghi câu trả lời cũ của agent dưới vai `user` — model có thể hiểu nhầm câu của chính nó là của người dùng
- Usage thiếu `cachedInputTokens` (provider `OpenAI`) và `models`; một Session chỉ chạy một task một lúc
- Chế độ `insecure` mặc định: danh tính tự khai qua `x-user-id`; người không có quyền Kubernetes nào vẫn tạo/xoá được SandboxTemplate (và Agent, Harness, EgressPolicy… qua các service khác), thấy mọi namespace và Actor của người khác
- Callback nhận đăng ký tới địa chỉ nội bộ rồi mới chặn lúc giao; kết quả giao chỉ có trong log; không ký nếu không tự cấu hình — và khoá ký do người vận hành tự tạo, tự xoay (kagent không làm), JWKS chỉ ở cổng 8083 của controller
- Docs chỉ mô tả một phần API (23 service thực tế)

**Tradeoff**

- Một cổng 8083 phục vụ A2A, gRPC API, MCP và guest protocol của Sandbox: tiện cho client, nhưng ai tới được cổng này là có toàn quyền quản trị cho tới khi bật xác thực thật ([chương 10](../../docs/10-bao-mat.md#mat-phang-nguoi-dung), lab 50)
- `returnImmediately` + callback/`SubscribeToTask`: client không phải giữ kết nối dài, đổi lại phải tự xử lý giao lặp, lệch thứ tự và đọc lại bằng `GetTask`

**Nên dùng khi / Không nên dùng khi**

- Nên: tích hợp agent vào hệ thống khác qua A2A (gRPC cho backend, JSON-RPC/SSE cho web), theo dõi token theo task, chạy code qua Sandbox API, thử nghiệm luồng bằng endpoint giả
- Không nên: mở cổng 8083 ra ngoài khi còn `insecure`; tính chi phí cache dựa vào `cachedInputTokens`; cho nhiều client gửi song song vào cùng một Session

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 2 | 3 | 4 | 5 | 3 | 3 | 3 | 4 |

- T1 = 3: 19/21 nhận định đúng, 2 khác docs (usage trên artifact; thiếu `models`, cached = 0); thêm lỗi vai trò lịch sử với provider `OpenAI`; giao thức A2A đã ở bản 1.0
- T2 = 2: credential injection, chặn callback HTTP/nội bộ, Bootstrap cần credential, Sandbox cô lập — nhưng mặc định danh tính tự khai và API quản trị mở cho mọi người gọi
- T3 = 3: lỗi rõ, push lỗi có log; nhưng không có API xem kết quả giao, phải tự chờ revision sau khi sửa ModelConfig
- T4 = 4: một lượt A2A ~1 s khi model trả ngay, `returnImmediately` 0,4 s, `CreateSandbox` 0,2 s; SandboxTemplate mới mất ~16 s
- T5 = 5: A2A chuẩn (gRPC, JSON-RPC, SSE, push, extension), endpoint OpenAI-compatible tự host, gRPC API phủ gần mọi resource
- T6 = 3: grpcurl + reflection dùng ngay; nhưng header `A2A-Version` bắt buộc, nhiều service không có trong docs, phải tự ghép JSON theo protobuf
- T7 = 3: usage theo task và theo phản hồi, log `ERROR` cho callback; thiếu cached/`models`, không có trạng thái giao callback
- T8 = 3: đo được token từng task; nhưng không thấy phần cache → khó tính tiết kiệm
- T9 = 4: A2A là chuẩn mở; đổi sang bất kỳ endpoint OpenAI-compatible nào (kể cả tự host) không cần sửa agent

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Agent `Ready` sau `kubectl apply` | `kubectl wait` ở bước A | 2 | 2,4 s · 18,1 s | Harness `kagent-default` |
| Một lượt `SendMessage` (1 lần gọi model, mock trả 2 mẩu) | thời gian lệnh ở bước C, D | 6 | 0,8–1,1 s | mock trong cluster |
| `SendMessage` với `returnImmediately` | bước I | 2 | 0,4 s | |
| Revision mới sau khi sửa `stream` | vòng chờ ở bước K | 2 | ~3 s | |
| SandboxTemplate `Ready` (tạo qua gRPC) | bước M | 2 | 15,9 s · 15,8 s | image đã có trên node |
| `CreateSandbox` tới `READY` | bước M | 2 | 0,2 s | |
| Lịch thử lại khi giao callback lỗi | log controller (`push delivery attempt failed`) | 7 lần / đăng ký | sau +5 s, +10 s, +25 s, +44 s, +84 s, +161 s (gấp đôi); dừng khi xoá Session | 4 đăng ký lúc soạn lab |
| Callback tới bên nhận sau khi gửi tin | `cho_wh` ở bước O | 6 | ~2–4 s | mock trong cluster |
| Thử lại khi bên nhận trả `500`/`302`/chậm | giờ mock nhận (bước O) | 2 vòng × 3 | lần 2, 3, 4 sau ~8, ~20, ~42 s | `sendTimeout: 2s` |
| `helm upgrade kagent` đổi `config.push` (gồm controller khởi động lại) | bước O | 6 | 18,5–19,2 s | |

## Rút ra

- Cập nhật ma trận: IF-05, IF-06, SE-04, OB-05, SB-05, MD-02 (lịch sử sai vai, cached = 0), MD-04 (thêm bằng chứng); [chương 12](../../docs/12-api-va-giao-dien.md), [chương 10](../../docs/10-bao-mat.md) (phạm vi API mặc định), [chương 4](../../docs/04-model-va-provider.md) (endpoint tương thích OpenAI)
- Mock LLM ([`mock-llm.py`](mock-llm.py)) dùng lại được cho lab 43, 44 và mọi lab cần agent trả lời cố định mà không tốn token; nó cũng là một bên nhận callback mẫu: kiểm chữ ký Ed25519 bằng Python thuần theo JWKS
- Cập nhật ma trận OP-04 (✅); [chương 10](../../docs/10-bao-mat.md#chia-se) (ký callback), [chương 12](../../docs/12-api-va-giao-dien.md), troubleshooting (callback nhận lặp)

## Câu hỏi mở

- Xoay khoá ký: docs dặn khởi động lại mọi replica controller cùng lúc — homelab chỉ 1 replica, chưa thử; `maxConcurrency`, `recoveryInterval` chưa đo
- Lỗi vai `user` của lịch sử có xảy ra với provider `Gemini` không? Mock chỉ nói giao thức OpenAI; muốn biết cần mock giao thức Gemini (`gemini.baseUrl`) hoặc tốn token Gemini
- `cachedInputTokens` có đúng với Gemini/Anthropic không (lab 27 không in trường này)
- Khi bật xác thực thật, `ListNamespaces`/`ListSubstrateActors`/`CreateSandboxTemplate` bị giới hạn thế nào — lab 50

## Dọn dẹp

```bash
for s in $(kagent agent session list -o json | jq -r '.sessions[]? | select(.agent.ref.name == "lab42-agent") | .id'); do del $s; done
kagent agent session list
kagent sandbox list
# Bước O dừng giữa chừng: trả Helm values và xoá khoá ký (không làm gì nếu values đã như gốc)
helm get values kagent -n kagent -o yaml | diff -q - $B/kagent-values-goc.yaml >/dev/null 2>&1 || { [ -f $B/kagent-values-goc.yaml ] && helm upgrade kagent $C --version 1.0.1 -n kagent --reset-values -f $B/kagent-values-goc.yaml --wait --timeout 5m | tail -1; }
kubectl -n kagent delete secret kagent-push-signing --ignore-not-found
kubectl delete -f $M/03-agent.yaml -f $M/02-model.yaml --ignore-not-found
kubectl delete -f $M/04-sandbox-template.yaml --ignore-not-found
kubectl delete namespace lab42 --ignore-not-found
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
