# Lab 50 — Xác thực và danh tính

> Trạng thái: ✅ xong (2 vòng, vòng 2 sạch; Helm values đã trả nguyên) · Ngày: 2026-12-01 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0, grpcurl 1.9.4 · Harness: `kagent` · Model: **mock LLM của [lab 42](../42-a2a-grpc-api/)** — không gọi model thật · **Lab đổi tạm Helm values của bản cài kagent rồi trả lại** (bước E–G)

## Mục tiêu

- Chế độ mặc định `insecure`: ai cũng tự khai được danh tính; API ghi resource mà không qua RBAC của Kubernetes
- Chế độ `trusted-proxy`: controller đọc danh tính từ bearer token **mà không kiểm chữ ký** — tự ký một token là vào được
- Xác thực bằng ServiceAccount (TokenReview): danh tính được kiểm thật
- Actor token: JWT do Agent Substrate ký, gắn vào request của agent tới dịch vụ khác; tra ngược ra Agent nào đang gọi
- Xem oauth2-proxy của chart nối vào UI ra sao (chỉ render, không cài nhà cung cấp OIDC)

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `SC-01`, `SC-02`, `SC-03`, `SC-04`, `SC-05`, `SC-06` · Use case: UC01, UC05

Thu hẹp tool server (`TL-02`) đã kiểm ở [lab 20](../20-builtin-tools/).

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | `insecure`: danh tính lấy từ header `X-User-Id` hoặc tham số `user_id` trên địa chỉ (tham số thắng); thiếu cả hai là `admin@kagent.dev` | `about/substrate-runtime/identity#controller-authentication-modes` | B | ✅ trừ gRPC-web (`user_id` không tác dụng); `Authorization` bị bỏ qua |
| 2 | Lời gọi chỉ runtime của agent được làm (task state, memory) luôn cần token hợp lệ, kể cả ở `insecure` | `about/substrate-runtime/identity#agent-runtime-calls` | B | ✅ `PermissionDenied` · `runtime actor identity is required` |
| 3 | API ghi Harness, AgentTemplate, EgressPolicy bằng service account của controller — RBAC của Kubernetes không xét người gọi; bộ phân quyền cho phép mọi thao tác | `about/substrate-runtime/identity#resources-that-the-api-writes` | C | ✅ khách can-i `no` vẫn tạo/xoá EgressPolicy, Harness |
| 4 | Actor token cho dịch vụ khác: ES256, `iss` = issuer của Substrate, `sub` = `actor/<atespace>/<actor>`, claim `actor.ate.dev`, sống mặc định 900 s; `actorJwt` loại trừ `apiKeySecret`/`tokenPassthrough`, audience `kagent-runtime` bị cấm, `expirationSeconds` 300–3600 | `about/substrate-runtime/identity#actor-tokens-for-other-services`, `setup/model-providers/about-model-providers` | D | ✅ ES256, `idp.ate-system.svc`, 900 s, đủ 3 luật kiểm |
| 5 | `ResolveAgentIdentity` với token có audience `kagent-agent-info` trả namespace, tên, UID, nhãn, annotation (kể cả `last-applied-configuration`) của Agent, mã Session và revision | `about/substrate-runtime/identity#agent-lookup` | D | ✅ có cả `last-applied-configuration` |
| 6 | `trusted-proxy`: bắt buộc bearer token; danh tính lấy từ claim `userIdClaim` (mặc định `sub`), thiếu claim tuỳ chọn thì về `sub`, không có danh tính thì từ chối; token được giải mã **không kiểm chữ ký, không kiểm hạn** | `about/substrate-runtime/identity#controller-authentication-modes` | E | ❌ một phần: `exp` **có** kiểm; chữ ký, `nbf` không |
| 7 | `trusted-proxy`: ai tới thẳng được cổng 8083 là tự viết token mà vào | `about/substrate-runtime/identity#controller-authentication-modes` | E | ✅ token tự ký đọc được Session của người khác |
| 8 | ServiceAccount: token audience `kagent-invocation`, kiểm bằng TokenReview; sai audience thì từ chối, không lùi về chế độ người dùng; danh tính = authority + UID (mã mờ); kết quả kiểm được nhớ tối đa 30 s; tạo lại ServiceAccount (UID mới) thì mất Session cũ | `about/substrate-runtime/identity#service-account-callers` | F | ✅ đủ cả 5 ý; đệm ~25–30 s |
| 9 | Đăng nhập trình duyệt (oauth2-proxy) và xác thực controller là hai ranh giới riêng; bật cả hai mà không chặn đường thẳng tới 8083 thì vẫn hở | `about/substrate-runtime/identity#controller-authentication-modes`, `ui/reverse-proxy#oauth2-proxy` | H | ✅ (render) oauth2-proxy chuyển token; `kagent-controller` vẫn là cửa riêng |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `about/substrate-runtime/identity`, `about/architecture/kagent#two-authorization-planes`
- `operations/multiple-namespaces#namespace-isolation`
- `ui/reverse-proxy#oauth2-proxy`

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh`, `./scripts/kagent-verify.sh` ra `FAIL: 0`; Helm values hiện tại chưa đặt gì cho `config.server.auth` (bước E lưu lại để trả nguyên). **Không cần key Gemini.**
- grpcurl 1.9.4 (cách cài: [lab 14](../14-vong-doi-session/README.md#chuẩn-bị)), `jq`, `curl`, `python3`, `strings` (gói binutils), Helm (bản có trong PATH).
- **Terminal 1** — **bắt buộc**, để chạy suốt lab. Bước E và G khởi động lại controller: lệnh này sẽ thoát, chạy lại khi lab nhắc:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH
  M=labs/50-auth-identity/manifests
  M42=labs/42-a2a-grpc-api/manifests
  B=.runs/lab50; mkdir -p $B
  C=oci://ghcr.io/kagent-dev/kagent/helm/kagent
  printf '\x00\x00\x00\x00\x00' >| $B/rong.bin
  # jwt '<claims JSON>': token TỰ KÝ (alg none, không có chữ ký thật) — chỉ để thử
  jwt() { python3 -c 'import base64,json,sys; b=lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b"=").decode(); print(b({"alg":"none","typ":"JWT"}) + "." + b(json.loads(sys.argv[1])) + ".khong-ky")' "$1"; }
  # giai <mã>: giải từng phần base64url (cách nhau dấu chấm) của một mã creator
  giai() { python3 -c 'import base64,sys; [print(base64.urlsafe_b64decode(p + "=" * (-len(p) % 4)).decode()) for p in sys.argv[1].split(".")]' "$1"; }
  # gq [grpcurl-args...]: grpcurl, nhưng mọi -H chỉ gắn vào lời gọi (-rpc-header); phần tự liệt kê (reflection) dùng một
  # token tự ký riêng để chạy được ở mọi chế độ. Dùng -H thường thì reflection nhận HAI header Authorization và bị từ chối.
  gq() { local a=(); while [ $# -gt 0 ]; do if [ "$1" = "-H" ]; then a+=(-rpc-header "$2"); shift 2; else a+=("$1"); shift; fi; done; grpcurl -plaintext -reflect-header "Authorization: Bearer $(jwt '{"sub":"reflection@lab50"}')" "${a[@]}"; }
  # ai [-H 'Header: giá trị'...]: hỏi controller "tôi là ai" (SystemService/GetCurrentUser)
  ai() { gq "$@" -d '{}' localhost:8083 kagent.api.v1.SystemService/GetCurrentUser 2>&1 | tr -d '\n' | sed 's/  */ /g'; echo; }
  # cho_api: đợi cổng 8083 trả lời lại (sau khi controller khởi động lại)
  cho_api() { for i in {1..60}; do curl -s -o /dev/null -X POST http://localhost:8083/api/kagent.api.v1.SystemService/GetVersion -H 'Content-Type: application/grpc-web+proto' -H 'X-Grpc-Web: 1' --data-binary @$B/rong.bin && echo "8083 tra loi sau ~$(( i * 2 )) s" && return 0; sleep 2; done; echo "8083 chua tra loi"; }
  ```

## Các bước

Chạy **theo thứ tự**: E đổi chế độ xác thực, G trả lại. Nếu dừng giữa chừng, chạy phần **Dọn dẹp** — nó tự trả Helm values nếu chưa trả.

### A — Mock LLM và hai agent

```bash
kubectl create namespace lab42 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n lab42 create configmap mock-llm --from-file=labs/42-a2a-grpc-api/mock-llm.py --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f $M42/01-mock-llm.yaml -f $M42/02-model.yaml
kubectl -n lab42 rollout status deploy/mock-llm --timeout=180s
kubectl apply -f $M/01-agents.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab50-agent agents.api.kagent.dev/lab50-danh-tinh --timeout=300s
```

Mong đợi: hai agent `Ready`. `lab50-danh-tinh` dùng ModelConfig `lab50-actorjwt` (có `actorJwt`, không có API key).

### B — `insecure`: danh tính do người gọi tự khai

```bash
ai
ai -H 'x-user-id: alice@example.com'
ai -H "Authorization: Bearer $(jwt '{"sub":"mallory@evil.example"}')"
R=$(curl -s -X POST 'http://localhost:8083/mcp?user_id=bob@example.com' -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -H 'X-User-Id: alice@example.com' -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"create_session","arguments":{"agent":{"namespace":"kagent","name":"lab50-agent"}}}}' | sed -n 's/^data: //p')
SB=$(printf '%s' "$R" | jq -r '.result.structuredContent.session.id'); echo "SB=$SB"
gq -H 'x-user-id: bob@example.com' -d '{"sessionId":"'$SB'"}' localhost:8083 kagent.api.v1.SessionService/GetSession | jq -c '.session | {creator}'
curl -s -X POST 'http://localhost:8083/api/kagent.api.v1.SystemService/GetCurrentUser?user_id=bob@example.com' -H 'Content-Type: application/grpc-web+proto' -H 'X-Grpc-Web: 1' -H 'X-User-Id: alice@example.com' --data-binary @$B/rong.bin | strings -n 3 | tr '\n' ' '; echo
gq -H 'x-user-id: khach@example.com' -d '{}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -c '[.sessions[]?.creator] | unique'
gq -H 'x-user-id: khach@example.com' -d '{"allCreators":true}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -c '[.sessions[]?.creator] | unique'
gq -d '{}' localhost:8083 kagent.runtime.v1.MemoryService/AddSession
```

Mong đợi (nhận định 1, 2):

- Không header → `sub admin@kagent.dev`; `x-user-id: alice@…` → `alice@example.com`; một `Authorization` tự ký bị **bỏ qua** (vẫn `admin@kagent.dev`).
- MCP với cả `?user_id=bob@…` lẫn `X-User-Id: alice@…` → Session có `creator` `bob@example.com`: tham số trên địa chỉ thắng (đúng docs, cũng đúng với A2A qua HTTP).
- Cùng cặp đó qua gRPC-web (`/api`, đường của UI) → `sub alice@example.com`: ở đường này tham số `user_id` **không** có tác dụng.
- `khach@…` không có Session nào (`[]`), nhưng thêm `allCreators: true` là thấy Session của `bob@example.com` (và của mọi người khác trong namespace).
- Ghi memory như một Actor mà không có Actor token → `Code: PermissionDenied` · `runtime actor identity is required`.

### C — API ghi resource mà RBAC không xét

```bash
kubectl create --dry-run=client -o json -f $M/02-egresspolicy-qua-api.yaml | jq -c '{ref: {namespace: .metadata.namespace, name: .metadata.name}, resource: {apiVersion: .apiVersion, kind: .kind, value: .}}' | gq -H 'x-user-id: khach@example.com' -d @ localhost:8083 kagent.api.v1.EgressPolicyService/CreateEgressPolicy | jq -c '{ref: .egressPolicy.ref, ghi_boi: ([.egressPolicy.resource.value.metadata.managedFields[]?.manager] | unique)}'
kubectl create --dry-run=client -o json -f $M/03-harness-qua-api.yaml | jq -c '{ref: {namespace: .metadata.namespace, name: .metadata.name}, resource: {apiVersion: .apiVersion, kind: .kind, value: .}}' | gq -H 'x-user-id: khach@example.com' -d @ localhost:8083 kagent.api.v1.HarnessService/CreateHarness | jq -c '{ref: .harness.ref, ghi_boi: ([.harness.resource.value.metadata.managedFields[]?.manager] | unique)}'
kubectl auth can-i create egresspolicies.api.kagent.dev -n kagent --as=khach@example.com
kubectl auth can-i create harnesses.api.kagent.dev -n kagent --as=khach@example.com
kubectl -n kagent get egresspolicies.api.kagent.dev/lab50-qua-api harnesses.api.kagent.dev/lab50-qua-api
gq -H 'x-user-id: khach@example.com' -d '{"ref":{"namespace":"kagent","name":"lab50-qua-api"}}' localhost:8083 kagent.api.v1.EgressPolicyService/DeleteEgressPolicy
gq -H 'x-user-id: khach@example.com' -d '{"ref":{"namespace":"kagent","name":"lab50-qua-api"}}' localhost:8083 kagent.api.v1.HarnessService/DeleteHarness
```

Mong đợi (nhận định 3): `khach@example.com` tạo được EgressPolicy và Harness thật (field manager `app` — controller ghi), dù `kubectl auth can-i` trả `no` cho cả hai; rồi xoá được (`{}`). EgressPolicy cấp đích mạng ra ngoài cho agent — ở chế độ này, ai tới được cổng 8083 là tự cấp được.

### D — Actor token: agent tự giới thiệu với dịch vụ nó gọi

```bash
kubectl apply --dry-run=server -f $M/04-actorjwt-sai.yaml
S=$(kagent agent session create --agent lab50-danh-tinh -o json | jq -r .session.id); echo "S=$S"
kagent agent invoke --session $S -t "ban la ai?"
kubectl -n lab42 logs deploy/mock-llm --since=1m | grep '"loai": "chat"' | tail -1 | jq -c '{auth, jwt: (.jwt | del(.danh_tinh))}'
kubectl -n lab42 logs deploy/mock-llm --since=1m | grep '"loai": "chat"' | tail -1 | jq -c '.jwt.danh_tinh'
kubectl -n kagent get cm kagent-controller -o jsonpath='{.data.controller\.yaml}' | grep actorJwtIssuer
```

ModelConfig `lab50-actorjwt` đặt `actorJwt.audiences: [lab50-mock, kagent-agent-info]` thay cho API key: egress gateway chèn một Actor token vào request tới mock. Mock ghi các claim (không ghi token, không kiểm chữ ký) và dùng chính token đó gọi `AgentIdentityService/ResolveAgentIdentity` của controller.

Mong đợi (nhận định 4, 5):

- Dry-run: 3 lỗi — `at most one of the fields in [actorJwt apiKeySecret tokenPassthrough] may be set`, `the runtime control-plane audience is reserved`, `expirationSeconds … should be greater than or equal to 300`.
- `auth` `jwt`; token: `alg` `ES256`, `iss` `https://idp.ate-system.svc`, `sub` `actor/kagent/session-<S>`, `aud` `["kagent-agent-info","lab50-mock"]`, `actor` `{"atespace":"kagent","actorName":"session-<S>","actorUID":"…"}`, `song_giay` `900`.
- `danh_tinh`: `kagent`, `lab50-danh-tinh`, UID của Agent, nhãn `team` = `lab50`, annotation `kubectl.kubernetes.io/last-applied-configuration` kèm **toàn bộ manifest** của Agent (bị cắt 120 ký tự), mã Session `<S>`, revision, `grpc-status: 0`.
- Controller tin issuer `actorJwtIssuer: https://idp.ate-system.svc` — trùng `iss` của token.

### E — Bật `trusted-proxy`: token tự ký vẫn vào được

Lưu Helm values hiện tại (để bước G trả **nguyên**) rồi bật `trusted-proxy`, đọc danh tính từ claim `email`, và bật xác thực ServiceAccount (dùng ở bước F):

```bash
helm get values kagent -n kagent -o yaml >| $B/kagent-values-goc.yaml
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set config.server.auth.mode=trusted-proxy --set config.server.auth.userIdClaim=email --set config.server.auth.serviceAccount.authority=homelab --wait --timeout 5m | tail -1
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
kubectl -n kagent get cm kagent-controller -o jsonpath='{.data.controller\.yaml}' | grep -A5 '  auth:'
```

Mong đợi: `auth` có `mode: trusted-proxy`, `serviceAccount.authority: homelab`, `userIdClaim: email`.

Controller vừa khởi động lại nên lệnh ở Terminal 1 đã thoát: **chạy lại port-forward** ở Terminal 1, rồi:

```bash
cho_api
ai
ai -H 'x-user-id: alice@example.com'
ai -H "Authorization: Bearer $(jwt '{"sub":"mallory@evil.example"}')"
ai -H "Authorization: Bearer $(jwt '{"sub":"s1","email":"eve@evil.example"}')"
ai -H "Authorization: Bearer $(jwt '{"sub":"old@evil.example","exp":978307200}')"
ai -H "Authorization: Bearer $(jwt '{"sub":"future@evil.example","nbf":4102444800}')"
ai -H "Authorization: Bearer $(jwt '{"name":"khong-co-danh-tinh"}')"
ai -H "Authorization: Bearer $(jwt '{"email":"eve@evil.example"}')" -H 'x-user-id: alice@example.com'
tao() { gq -H "Authorization: Bearer $(jwt "$1")" -d '{"requestId":"'$(uuidgen)'","agent":{"namespace":"kagent","name":"lab50-agent"}}' localhost:8083 kagent.api.v1.SessionService/CreateSession | jq -r .session.creator; }
CE=$(tao '{"sub":"s1","email":"eve@evil.example"}'); echo "creator=$CE"; giai $CE
giai $(tao '{"sub":"chi-sub@evil.example"}')
gq -H "Authorization: Bearer $(jwt '{"email":"eve@evil.example"}')" -d '{}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -c '[.sessions[]?.creator] | unique'
gq -H "Authorization: Bearer $(jwt '{"email":"admin@kagent.dev"}')" -d '{}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -c '[.sessions[]?.creator] | unique'
gq -H 'A2A-Version: 1.0' -H "Authorization: Bearer $(jwt '{"email":"eve@evil.example"}')" -d '{"tenant":"kagent/lab50-agent","message":{"messageId":"'$(uuidgen)'","role":"ROLE_USER","parts":[{"text":"token gia van chay?"}]}}' localhost:8083 lf.a2a.v1.A2AService/SendMessage | jq -c '.task | {state: .status.state, tra_loi: [.artifacts[]?.parts[]?.text]}'
curl -s -o /dev/null -w 'MCP khong token -> %{http_code}\n' -X POST http://localhost:8083/mcp -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}'
curl -s -X POST http://localhost:8083/mcp -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -H "Authorization: Bearer $(jwt '{"email":"eve@evil.example"}')" -d '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}' | sed -n 's/^data: //p' | jq -c '{so_tool: (.result.tools | length)}'
curl -s -o /dev/null -w 'agent card khong token -> %{http_code}\n' http://localhost:8083/agents/kagent/lab50-agent/.well-known/agent-card.json
kagent agent list
curl -s -X POST http://localhost:8083/api/kagent.api.v1.SystemService/GetVersion -H 'Content-Type: application/grpc-web+proto' -H 'X-Grpc-Web: 1' --data-binary @$B/rong.bin | strings -n 3 | tr '\n' ' '; echo
curl -s -D - -o /dev/null -X POST http://localhost:8083/api/kagent.api.v1.SystemService/ListNamespaces -H 'Content-Type: application/grpc-web+proto' -H 'X-Grpc-Web: 1' --data-binary @$B/rong.bin | tr -d '\r' | grep -i '^grpc-'
```

Mong đợi (nhận định 6, 7):

- Không token, hoặc chỉ `x-user-id` → `Code: Unauthenticated` · `invalid credentials`.
- Token **tự ký** `sub: mallory@…` → được nhận (`claims` `{"sub":"mallory@evil.example"}`): chữ ký không được kiểm.
- Token có cả `sub` lẫn `email` → nhận; token chỉ có `name` → từ chối; `x-user-id` đi kèm token bị bỏ qua.
- **Khác docs**: token đã hết hạn (`exp` năm 2001) **bị từ chối** — hạn có được kiểm; `nbf` ở tương lai thì vẫn nhận.
- `creator` của Session thành mã mờ `dHJ1c3RlZC1wcm94eTo.ZXZl…`: giải ra `trusted-proxy:` và `eve@evil.example` — danh tính lấy theo `email`; token chỉ có `sub` thì lùi về `sub` (`chi-sub@evil.example`).
- Token tự ký `email: eve@…` liệt kê được Session của eve; token `email: admin@kagent.dev` ra `[]` — Session tạo ở bước B, D (creator `admin@kagent.dev` dạng chữ thường) **không còn ai thấy** sau khi đổi chế độ.
- A2A với token tự ký: `TASK_STATE_COMPLETED`, `mock tra loi #1: token gia van chay?` — lời gọi của runtime vẫn được xác thực riêng bằng Actor token.
- MCP không token → `401`; có token tự ký → 27 tool. Agent card không token → `401`.
- CLI `kagent agent list` → `Unauthenticated`: CLI **không có chỗ khai bearer token** (`ConnectionConfig` chỉ có `api_url`, `user_id`, `ca_file`…), nên không dùng được ở chế độ này.
- `GetVersion` vẫn trả `1.0.1 … grpc-status: 0` khi không có token (method công khai); `ListNamespaces` qua gRPC-web (đường của UI) → `Grpc-Status: 16` · `invalid credentials` — UI không qua oauth2-proxy thì không dùng được.

### F — ServiceAccount: danh tính được kiểm thật

```bash
kubectl create namespace lab50 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n lab50 create serviceaccount bot --dry-run=client -o yaml | kubectl apply -f -
SA=$(kubectl -n lab50 create token bot --audience kagent-invocation --duration 10m)
ai -H "Authorization: Bearer $SA"
R=$(gq -H "Authorization: Bearer $SA" -d '{"requestId":"'$(uuidgen)'","agent":{"namespace":"kagent","name":"lab50-agent"}}' localhost:8083 kagent.api.v1.SessionService/CreateSession)
SID=$(printf '%s' "$R" | jq -r .session.id); CS=$(printf '%s' "$R" | jq -r .session.creator); echo "creator=$CS"; giai $CS
kubectl -n lab50 get serviceaccount bot -o jsonpath='{.metadata.uid}'; echo
ai -H "Authorization: Bearer $(kubectl -n lab50 create token bot --duration 10m)"
ai -H "Authorization: Bearer $(jwt '{"sub":"system:serviceaccount:lab50:bot","email":"bot@gia.example"}')"
doc() { gq -H "Authorization: Bearer $1" -d '{"sessionId":"'$SID'"}' localhost:8083 kagent.api.v1.SessionService/GetSession 2>&1 | grep -o -E '"creator"|Unauthenticated|NotFound' | head -1; }
kubectl -n lab50 delete serviceaccount bot
for i in 0 5 10 15 20 25 30 35 40; do printf '%2s s sau khi xoa: ' $i; doc $SA; sleep 5; done
kubectl -n lab50 create serviceaccount bot
kubectl -n lab50 get serviceaccount bot -o jsonpath='{.metadata.uid}'; echo
doc $(kubectl -n lab50 create token bot --audience kagent-invocation --duration 10m)
```

Mong đợi (nhận định 8):

- Token của ServiceAccount (audience `kagent-invocation`) → `claims` có `username` `system:serviceaccount:lab50:bot` và `groups` `system:serviceaccounts`, `system:serviceaccounts:lab50`, `system:authenticated`.
- `creator` `a3ViZXJuZXRlczpob21lbGFi.…` giải ra `kubernetes:homelab` và đúng UID của ServiceAccount.
- Token sai audience (audience mặc định của API server) → `Unauthenticated`; token tự ký giả `sub: system:serviceaccount:…` → `Unauthenticated` (phải qua TokenReview, không lùi về `trusted-proxy`).
- Xoá ServiceAccount: token cũ vẫn đọc được Session thêm khoảng 25–30 s (`"creator"`), sau đó `Unauthenticated`.
- Tạo lại ServiceAccount cùng tên → UID mới → token mới nhận `NotFound` với Session cũ.

### G — Trả lại cấu hình xác thực

```bash
helm upgrade kagent $C --version 1.0.1 -n kagent --reset-values -f $B/kagent-values-goc.yaml --wait --timeout 5m | tail -1
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
helm get values kagent -n kagent -o yaml | diff - $B/kagent-values-goc.yaml && echo "Helm values giong het ban goc"
```

Controller lại khởi động lại: **chạy lại port-forward** ở Terminal 1, rồi:

```bash
cho_api
ai
gq -H "x-user-id: eve@evil.example" -d '{}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -c '[.sessions[]?.creator] | unique'
gq -H "x-user-id: $CE" -d '{}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -c '[.sessions[]?.creator] | unique'
```

Mong đợi: `Helm values giong het ban goc`; `ai` lại là `admin@kagent.dev`. Session tạo lúc `trusted-proxy` không hiện với `x-user-id: eve@…`, nhưng hiện khi khai đúng mã mờ `$CE` — ở `insecure`, danh tính là nguyên chuỗi header.

### H — oauth2-proxy của chart (chỉ render)

```bash
helm template kagent $C --version 1.0.1 -n kagent --set oauth2-proxy.enabled=true --set config.server.auth.mode=trusted-proxy 2>/dev/null >| $B/oauth2.yaml
grep -E '^ +- --(upstream|provider|pass-authorization-header|set-authorization-header|skip-jwt-bearer-tokens)' $B/oauth2.yaml
awk '/^kind: Service$/{f=1} f && /^  name: /{print $2; f=0}' $B/oauth2.yaml
```

Mong đợi (nhận định 9): các Service `kagent-controller`, `kagent-ui`, `kagent-oauth2-proxy` (và các Service khác của chart); oauth2-proxy `--provider=oidc`, `--upstream=$(UPSTREAM_URL)` (UI), `--pass-authorization-header=true`, `--set-authorization-header=true`, `--skip-jwt-bearer-tokens=true` — nó kiểm token OIDC rồi chuyển tiếp cho UI, UI chuyển tiếp tới controller. Nhưng Service `kagent-controller` vẫn là một cửa riêng: ai tới thẳng được nó là bỏ qua oauth2-proxy và tự ký token như bước E. Phải chặn bằng NetworkPolicy.

## Kết quả

Chạy 2026-12-01 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) với mock LLM — evidence: [vòng 1](evidence/2026-12-01-vong1.log), [vòng 2](evidence/2026-12-01-vong2.log). Mỗi vòng ~2 phút 15 giây, gồm 2 lần `helm upgrade` và 45 giây chờ bộ nhớ đệm của TokenReview. 5 lệnh thoát khác 0 ở vòng 2 đều là lỗi lab cố ý gây ra; cuối vòng `Helm values giong het ban goc`.

| Bước | Thấy gì (vòng 2) | Khớp mong đợi? |
|---|---|:---:|
| A | mock và 2 agent `Ready` | ✅ |
| B | không header → `admin@kagent.dev`; `x-user-id` đổi danh tính; `Authorization` bị bỏ qua; `?user_id=` thắng header trên MCP nhưng **không** có tác dụng trên gRPC-web; `allCreators` thấy Session người khác; ghi memory không Actor token → `PermissionDenied` | ✅ |
| C | `khach@…` (can-i `no`) tạo/xoá được EgressPolicy và Harness, field manager `app` | ✅ |
| D | 3 lỗi `actorJwt`; Actor token ES256 từ `https://idp.ate-system.svc`, sống 900 s; `ResolveAgentIdentity` trả Agent, nhãn, manifest, Session, revision | ✅ |
| E | token tự ký được nhận; claim `email` thắng `sub`; **token hết hạn bị từ chối**; `creator` thành `base64("trusted-proxy:").base64(danh tính)`; Session cũ của admin không ai thấy; A2A vẫn chạy; MCP, card `401`; CLI không dùng được; `GetVersion` công khai | ✅ |
| F | ServiceAccount → `username`/`groups`; creator = `kubernetes:homelab` + UID; sai audience và token giả SA đều bị từ chối; token của SA đã xoá còn dùng được 25 s, bị từ chối ở 30 s; SA tạo lại → `NotFound` | ✅ |
| G | values trả nguyên; Session của eve chỉ thấy khi khai đúng mã mờ | ✅ |
| H | oauth2-proxy `--pass-authorization-header`, `--skip-jwt-bearer-tokens`, `--upstream` (UI); Service `kagent-controller` vẫn là cửa riêng | ✅ |

**Docs nói khác hoặc không nói**:

| Điểm | Docs | Thực tế |
|---|---|---|
| `trusted-proxy` kiểm hạn token? | "không kiểm chữ ký, không kiểm hạn" | **có** kiểm `exp` (token hết hạn → `Unauthenticated`); chữ ký và `nbf` thì không |
| Danh tính ở `trusted-proxy` và ServiceAccount | không nói dạng lưu | `creator` là mã mờ `base64(chế độ:…).base64(danh tính)` — ở `insecure` là nguyên chuỗi header. **Đổi chế độ xác thực là mọi người mất quyền với Session cũ** (lấy lại được bằng cách khai đúng mã mờ ở `insecure`) |
| Tham số `user_id` thắng header | mọi đường | đúng với MCP và A2A qua HTTP; **không** có tác dụng trên gRPC-web (`/api`, đường của UI) |
| `Authorization` ở `insecure` | không nói | bị bỏ qua với lời gọi của người dùng |
| CLI ở `trusted-proxy` | không nói | CLI không có chỗ khai bearer token → không dùng được |
| gRPC reflection ở `trusted-proxy` | "phải gửi xác thực" | đúng — và token tự ký cũng đủ để reflection chạy |
| Method công khai | không nói | `SystemService/GetVersion` trả lời cả khi không có token |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| khi soạn | — | hàm tên `g` → `defining function based on alias 'g'` | zsh của người dùng có alias `g` (git) | đặt tên `gq` | hướng dẫn |
| khi soạn | E | lệnh dọn `pkill`/`kill` theo mẫu `port-forward svc/kagent-controller 8083` giết luôn shell đang chạy (exit 144) | dòng lệnh của shell chứa cả lệnh port-forward mới — khớp mẫu | tách lệnh dừng và lệnh mở port-forward ra hai lần chạy | hướng dẫn |
| vòng 1 | E, F | mọi lời gọi kèm token báo `failed to query for service descriptor … invalid credentials`; bước F không tạo được Session | `grpcurl -H` gắn header vào **cả** reflection — reflection nhận hai header `Authorization` (token của reflection + token thử) và bị từ chối | `gq` đổi mọi `-H` thành `-rpc-header`, reflection chỉ dùng `-reflect-header` | hướng dẫn |
| vòng 1 | G | `x-user-id: $CE` liệt kê Session của admin | `$CE` rỗng (bước E hỏng) → header rỗng → danh tính mặc định `admin` | hết khi E chạy đúng | — |
| vòng 1 | H | không thấy Service `kagent-oauth2-proxy` | `grep -A3` sau `kind: Service` quá ngắn (nhãn đứng trước `name`) | `awk` lấy dòng `  name:` đầu tiên sau mỗi `kind: Service` | hướng dẫn |
| vòng 2 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Mặt phẳng runtime được bảo vệ thật: lời gọi chỉ Actor được làm cần Actor token (kể cả ở `insecure`); Actor token ES256 ngắn hạn, egress gateway chèn, không bao giờ vào runtime
- Xác thực ServiceAccount kiểm thật qua TokenReview, đúng audience, không lùi về chế độ người dùng; thu hồi có hiệu lực sau ≤ 30 s
- Actor token + `ResolveAgentIdentity` cho dịch vụ nội bộ biết **agent nào** đang gọi mà không phải cấp key riêng
- `trusted-proxy` có kiểm hạn token (tốt hơn docs nói)

**Nhược điểm / giới hạn**

- Mặc định `insecure`: ai tới được cổng 8083 là tự chọn danh tính và tự cấp mạng ra ngoài (EgressPolicy), Harness, AgentTemplate cho agent — RBAC của Kubernetes không xét
- `trusted-proxy` không kiểm chữ ký: phải bảo đảm **mọi** đường tới 8083 đi qua cổng xác thực, nếu không tự ký token là vào; bộ phân quyền vẫn cho phép mọi thao tác
- CLI không gửi được bearer token → không dùng được với `trusted-proxy`; UI cần oauth2-proxy
- Đổi chế độ xác thực làm danh tính đổi dạng → mọi người mất quyền với Session, Sandbox, schedule cũ
- `ResolveAgentIdentity` trả nguyên annotation (kể cả `last-applied-configuration`) cho bất kỳ dịch vụ nào cầm token có audience `kagent-agent-info`

**Tradeoff**

- `insecure` dễ dùng (CLI, UI chạy ngay) nhưng chỉ an toàn khi cổng 8083 hoàn toàn nội bộ; `trusted-proxy` an toàn hơn nhưng cần oauth2-proxy + NetworkPolicy chặn đường thẳng, và mất CLI
- ServiceAccount là cách duy nhất có danh tính được **kiểm** ngay trong controller — hợp cho tự động hoá; người dùng vẫn phụ thuộc cổng phía trước

**Nên dùng khi / Không nên dùng khi**

- Nên: tự động hoá trong cluster dùng ServiceAccount; dịch vụ nội bộ phân quyền theo Actor token; `trusted-proxy` sau oauth2-proxy **cùng** NetworkPolicy chỉ cho oauth2-proxy tới 8083
- Không nên: để `insecure` khi nhiều người dùng chung; bật `trusted-proxy` mà cổng 8083 còn tới được từ pod khác; đổi chế độ xác thực trên bản cài đang có người dùng mà không tính chuyện Session cũ

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 2 | 3 | — | 3 | 2 | — | — | — |

- T1 = 3: 8/9 nhận định đúng, 1 khác docs theo hướng tốt (`exp` có kiểm); vài chỗ docs không nói (danh tính mờ, CLI không token)
- T2 = 2: runtime plane và ServiceAccount chặt; nhưng mặc định không xác thực, không phân quyền, `trusted-proxy` không kiểm chữ ký — người vận hành phải tự dựng cổng và NetworkPolicy
- T3 = 3: đổi chế độ chỉ là một `helm upgrade` (~20–35 s, controller khởi động lại), nhưng làm mất quyền với dữ liệu cũ
- T5 = 3: OIDC qua oauth2-proxy, ServiceAccount, Actor token cho dịch vụ ngoài; thiếu xác thực OIDC ngay trong controller và thiếu bộ phân quyền thật
- T6 = 2: CLI không dùng được khi bật xác thực; lỗi chung `invalid credentials` cho mọi trường hợp

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| `helm upgrade` đổi chế độ xác thực (gồm controller khởi động lại) | thời gian lệnh ở bước E, G | 4 | 18,3–33,5 s | Helm 4, chart 1.0.1 |
| Cổng 8083 trả lời lại sau khi controller sẵn sàng | `cho_api` | 4 | ~2 s | |
| Token của ServiceAccount đã xoá còn dùng được | gọi mỗi 5 s sau khi xoá (bước F) | 1 | còn ở 25 s, hết ở 30 s | bộ nhớ đệm TokenReview |
| Một lượt agent gọi model bằng Actor token (gồm mock tra danh tính) | `kagent agent invoke` ở bước D | 2 | 1,1 s | mock trong cluster |

## Rút ra

- Cập nhật ma trận: SC-01, SC-02, SC-03, SC-04 (Actor token cho dịch vụ khác ✅; token `kagent-runtime` 5 phút vẫn 📄), SC-05 (một phần), SC-06 (render); [chương 10](../../docs/10-bao-mat.md#mat-phang-nguoi-dung) (danh tính mờ, `exp` có kiểm, CLI, đổi chế độ), troubleshooting
- Muốn bật `trusted-proxy`: oauth2-proxy + NetworkPolicy chỉ cho oauth2-proxy tới cổng 8083 + chấp nhận mất CLI + lên kế hoạch cho Session cũ

## Câu hỏi mở

- Token `kagent-runtime` (5 phút) giữa Actor và controller không quan sát trực tiếp được (gateway chèn, chỉ gửi tới controller)
- Đăng nhập thật qua oauth2-proxy + một nhà cung cấp OIDC (Dex…) chưa làm — cần cài thêm thành phần
- `TaskStoreService` không liệt kê được qua reflection (`File not found: a2a.proto`)

## Dọn dẹp

```bash
helm get values kagent -n kagent -o yaml | diff -q - $B/kagent-values-goc.yaml >/dev/null 2>&1 || { helm upgrade kagent $C --version 1.0.1 -n kagent --reset-values -f $B/kagent-values-goc.yaml --wait --timeout 5m | tail -1; echo "da tra Helm values - chay lai port-forward o Terminal 1"; }
cho_api
for x in $(gq -d '{"allCreators":true}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -r '.sessions[]? | select(.agent.ref.name | startswith("lab50")) | "\(.id)|\(.creator)"'); do s=${x%%|*}; c=${x#*|}; for i in 1 2 3 4 5; do gq -H "x-user-id: $c" -d '{"sessionId":"'$s'"}' localhost:8083 kagent.api.v1.SessionService/DeleteSession >/dev/null 2>&1 && break; sleep 2; done; done
gq -d '{"allCreators":true}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -c '[.sessions[]? | select(.agent.ref.name | startswith("lab50"))] | length'
kubectl delete -f $M/01-agents.yaml --ignore-not-found
kubectl delete namespace lab50 --ignore-not-found
# Mock LLM và ModelConfig của lab 42 — bỏ hai lệnh sau nếu còn chạy lab 40, 42, 43, 44 hoặc 51
kubectl delete -f $M42/02-model.yaml --ignore-not-found
kubectl delete namespace lab42 --ignore-not-found
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
