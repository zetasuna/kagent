# Lab 40 — UI

> Trạng thái: ✅ phần lệnh A–H (vòng 1 và 2 sạch) · 📝 phần trình duyệt I chưa chạy · Ngày: 2026-12-01 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: **mock LLM của [lab 42](../42-a2a-grpc-api/)** — không gọi model thật · Trình duyệt: **phần I chưa chạy** (cần người ngồi trước trình duyệt)

## Mục tiêu

- Hiểu UI được dựng thế nào: một pod nginx phục vụ trang tĩnh và chuyển tiếp API tới controller — kiểm bằng `curl`, không cần trình duyệt
- Kiểm các giới hạn và đường đi của file đính kèm tới model (đúng đường UI dùng: A2A)
- Phục vụ UI dưới sub-path (`ui.basePath`) và qua Gateway API (`ui.httpRoute`) — kiểm bằng `helm template`, không đổi cluster
- Hướng dẫn xem UI bằng trình duyệt với agent dùng mock (không tốn token)

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IF-01`, `IF-02`, `EG-04` (phần trình duyệt) · Use case: UC01, UC04

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | UI là bundle tĩnh do nginx phục vụ trên cổng 8080 trong pod; service `kagent-ui` kiểu `ClusterIP` | `ui/reverse-proxy`, `ui/launch-ui#open-the-dashboard` | B | ✅ |
| 2 | URL API của trình duyệt (`ui.publicBackendUrl`, mặc định `/api`) tới trình duyệt lúc chạy qua khoá `apiBaseUrl` của `/config.json` | `reference/helm` (`ui.publicBackendUrl`) | C | ❌ không có `/config.json`; dùng `/env-config.js` (`API_BASE_URL`) |
| 3 | Giới hạn: nginx của UI nhận body tối đa `ui.nginx.clientMaxBodySize` (mặc định `20m`); gRPC của kagent nhận tối đa 16 MiB một message | `ui/launch-ui#attach-files-to-a-message` | E | ✅ `413` ở 21 MB; `Grpc-Status: 8` ở 17 MiB |
| 4 | File text tới model dưới dạng chữ; đọc tối đa 200.000 ký tự mỗi file, dài hơn thì thêm `[truncated]` | `ui/launch-ui#attach-files-to-a-message` | F | ✅ tin dài 200.060 ký tự, đuôi `[truncated]` |
| 5 | PDF/Word/Excel/PowerPoint với model không dùng `apiFormat: responses` → ghi chú `[Uploaded file "…" (…) could not be read as text.]`; file rỗng/toàn khoảng trắng → `[… contained no extractable text.]` | `ui/launch-ui#attach-files-to-a-message` | F | ✅ đúng nguyên văn hai ghi chú |
| 6 | Ảnh tới provider nhận ảnh; link tới file: model không dùng `responses` (và không phải Gemini) nhận link dạng chữ | `ui/launch-ui#attach-files-to-a-message` | F | ✅ ảnh → `image_url`; link → chữ |
| 7 | `ui.basePath` đặt `<base href>`, đường dẫn API… và nginx trong pod tự bỏ tiền tố; giá trị sai dạng hoặc trùng đường nginx dùng (`api`, `a2a`, `assets`, `health`, `env-config.js`, `index.html`, `mockServiceWorker.js`) bị từ chối lúc render | `ui/reverse-proxy` | G | ✅ (`/assets2`, `/ui/` vẫn render được) |
| 8 | `ui.httpRoute`: `parentRefs` bắt buộc khi bật; ví dụ trong docs (chỉ `parentRefs` + `hostnames`) phơi UI qua Gateway API | `ui/launch-ui#gateway-api-httproute`, `charts/kagent/values.yaml` | H | ❌ không kiểm `parentRefs`; ví dụ docs ra `rules:` rỗng, không có backend |
| 9 | Đính kèm file chỉ có với agent harness `kagent` | `ui/launch-ui#attach-files-to-a-message` | I | 📝 cần trình duyệt |
| 10 | UI: dashboard, trang Agents (3 tab), checkpoint hiện là **Snapshot** với Fork/Rename/Delete, chuông task notifications, trang Substrate, trang Policies | `ui/launch-ui` | I | 📝 cần trình duyệt |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `ui/launch-ui`, `ui/reverse-proxy`
- `reference/helm` (các khoá `ui.*`)

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh`, `./scripts/kagent-verify.sh` ra `FAIL: 0`. **Không cần key Gemini.**
- grpcurl 1.9.4 (cách cài: [lab 14](../14-vong-doi-session/README.md#chuẩn-bị)), `jq`, `curl`, `strings` (gói binutils), `python3`, Helm (bước G, H chỉ **render** chart, không cài gì).
- **Terminal 1** — để chạy suốt lab (bước F gọi A2A thẳng vào controller):
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH
  M=labs/40-ui/manifests
  M42=labs/42-a2a-grpc-api/manifests
  B=.runs/lab40; mkdir -p $B
  C=oci://ghcr.io/kagent-dev/kagent/helm/kagent
  U=http://localhost:8082
  printf '\x00\x00\x00\x00\x00' >| $B/rong.bin
  # gw <Service/Method> [header...]: gọi API của controller qua UI bằng gRPC-web (đúng cách trình duyệt gọi), message rỗng; in các chuỗi đọc được
  gw() { local m=$1; shift; curl -s -X POST $U/api/kagent.api.v1.$m -H 'Content-Type: application/grpc-web+proto' -H 'X-Grpc-Web: 1' "$@" --data-binary @$B/rong.bin | strings -n 3 | tr '\n' ' '; echo; }
  ```

## Các bước

### A — Mock LLM và agent

```bash
kubectl create namespace lab42 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n lab42 create configmap mock-llm --from-file=labs/42-a2a-grpc-api/mock-llm.py --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f $M42/01-mock-llm.yaml -f $M42/02-model.yaml
kubectl -n lab42 rollout status deploy/mock-llm --timeout=180s
kubectl apply -f $M/01-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab40-agent --timeout=300s
```

Mong đợi: Agent `lab40-agent` `Ready`. Agent này trả lời bằng mock: câu trả lời **phản chiếu** đúng tin nhắn model nhận được (tối đa 200 ký tự), nên thấy ngay file đính kèm tới model ra sao.

### B — UI gồm những gì

```bash
kubectl -n kagent get svc kagent-ui
kubectl -n kagent get deploy kagent-ui -o json | jq -c '{containers: [.spec.template.spec.containers[] | {name, image, ports: [.ports[]?.containerPort]}], configmap: [.spec.template.spec.volumes[]? | .configMap.name // empty]}'
kubectl -n kagent get cm kagent-ui-config -o jsonpath='{.data.nginx\.conf}' | grep -E '^\s*(location|proxy_pass|client_max_body_size|server [a-z])' | sed 's/^ *//'
kubectl -n kagent get cm kagent-ui-config -o jsonpath='{.data.nginx\.conf}' | grep -c 'proxy_set_header x-auth-request-user ""'
```

Mong đợi (nhận định 1):

- Service `kagent-ui` kiểu `ClusterIP`, cổng `8080`; một container `ui` (`ghcr.io/kagent-dev/kagent/ui:1.0.1`), nginx đọc cấu hình từ ConfigMap `kagent-ui-config`.
- nginx: `client_max_body_size 20m`; chuyển tiếp `/api/`, `/a2a/`, `/mcp`, `/.well-known/jwks.json` tới `kagent-controller.kagent.svc.cluster.local:8083`; tự trả `/health`, `/env-config.js`, `/index.html`, `/assets/`; mọi đường khác trả `index.html` (ứng dụng một trang).
- 3 khối chuyển tiếp xoá header `x-auth-request-user` (và các header `x-auth-request-*`, `x-forwarded-*` khác) do trình duyệt gửi — nhưng **không** xoá `X-User-Id` (bước D).

### C — UI qua port-forward

```bash
kubectl -n kagent port-forward svc/kagent-ui 8082:8080 >/dev/null 2>&1 &
sleep 3
curl -s -o /dev/null -w 'GET / -> %{http_code} %{content_type}\n' $U/
curl -s $U/ | grep -o -E '<base[^>]*>|<title>[^<]*</title>|src="[^"]*"'
curl -s $U/health; echo
curl -s $U/env-config.js
curl -s -o /dev/null -w 'GET /config.json -> %{http_code} %{content_type}\n' $U/config.json
```

Mong đợi (nhận định 2):

- `/` → `200 text/html`, `<base href="/" />`, `<title>kagent</title>`, script `./assets/index-….js` và `env-config.js`; `/health` → `OK`.
- `/env-config.js` → `window.environmentVariables = {"API_BASE_URL": "/api", "SSO_REDIRECT_PATH": "/oauth2/start", "STREAM_TIMEOUT_MS": "1800000", "BASE_PATH": "", "ENABLE_MOCK_UI": "false"}`: URL API tới trình duyệt qua **`env-config.js`** (khoá `API_BASE_URL`), luồng trả lời dài tối đa 30 phút.
- **Khác docs**: `/config.json` không tồn tại — nginx trả `index.html` (`200 text/html`).

### D — Trình duyệt gọi controller bằng gì

```bash
gw SystemService/GetVersion
gw SystemService/GetCurrentUser
gw SystemService/GetCurrentUser -H 'X-User-Id: khach@example.com'
curl -s -X POST $U/mcp -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"curl","version":"0"}}}' | sed -n 's/^data: //p' | jq -c '.result.serverInfo'
curl -s -o /dev/null -w 'POST /a2a/kagent/lab40-agent -> %{http_code}, %{size_download} byte\n' -X POST $U/a2a/kagent/lab40-agent -H 'Content-Type: application/json' -H 'A2A-Version: 1.0' -d '{"jsonrpc":"2.0","id":1,"method":"SendMessage","params":{"message":{"messageId":"m1","role":"ROLE_USER","parts":[{"text":"x"}]}}}'
curl -s -o /dev/null -w 'GET /agents/kagent/lab40-agent/.well-known/agent-card.json -> %{http_code} %{content_type}\n' $U/agents/kagent/lab40-agent/.well-known/agent-card.json
```

Mong đợi (nhận định 1):

- Trình duyệt gọi controller bằng **gRPC-web** (protobuf nhị phân) ở `/api/<service>/<method>` — cùng các service của lab 42 (`GetVersion` → `1.0.1 558e3d7 2026-11-12 grpc-status: 0`); trò chuyện đi qua `lf.a2a.v1.A2AService/SendStreamingMessage` theo đường này.
- `GetCurrentUser` → `sub admin@kagent.dev`; kèm `X-User-Id: khach@example.com` → `sub khach@example.com`: qua UI vẫn tự khai được danh tính (chế độ `insecure` mặc định).
- `/mcp` qua UI cũng dùng được (`{"name":"kagent","version":"1.0.1"}`).
- `/a2a/…` (đường kiểu cũ) qua UI → `200` nhưng **0 byte** — controller không phục vụ đường này nữa mà vẫn trả 200; `/agents/…` (đường A2A HTTP mới) **không** đi qua UI — nginx trả trang `index.html`.

### E — Giới hạn kích thước request

```bash
python3 -c "import struct,sys; n=int(sys.argv[1]); sys.stdout.buffer.write(b'\x00' + struct.pack('>I', n) + b'x' * n)" 17825792 >| $B/17mib.bin
python3 -c "import struct,sys; n=int(sys.argv[1]); sys.stdout.buffer.write(b'\x00' + struct.pack('>I', n) + b'x' * n)" 21000000 >| $B/21mb.bin
for f in 17mib 21mb; do curl -s -D $B/h.txt -o $B/o.txt -X POST $U/api/kagent.api.v1.SystemService/GetVersion -H 'Content-Type: application/grpc-web+proto' -H 'X-Grpc-Web: 1' --data-binary @$B/$f.bin; echo "$f: $(grep -i -E '^(HTTP/1.1 [0-9]{3} [A-Z]|grpc-status|grpc-message)' $B/h.txt | tr -d '\r' | tr '\n' ' ')"; done
```

Mong đợi (nhận định 3): 17 MiB qua được nginx, controller từ chối `Grpc-Status: 8` · `grpc: received message larger than max (17825792 vs. 16777216)`; 21 MB bị nginx chặn `413 Request Entity Too Large` trước khi tới controller.

### F — File đính kèm tới model ra sao

UI gửi file bằng A2A (`SendStreamingMessage`, mỗi file là một `part` có `raw`, `filename`, `mediaType`). Bước này gửi đúng dạng đó qua gRPC, với agent mock.

```bash
printf 'noi dung file: 42\n' | base64 -w0 >| $B/ghi-chu.b64
printf '%%PDF-1.4\n%%EOF\n' | base64 -w0 >| $B/bao-cao.b64
printf '   \n' | base64 -w0 >| $B/trong.b64
python3 -c "print('a' * 210000, end='')" | base64 -w0 >| $B/dai.b64
printf '\x89PNG\r\n\x1a\n' | base64 -w0 >| $B/anh.b64
# gui <chữ> <tên file .b64 trong $B> <tên hiển thị> <mediaType>: gửi chữ + một file; in câu trả lời (mock phản chiếu) và tin cuối model nhận
gui() { jq -nc --arg t "$1" --rawfile d "$B/$2.b64" --arg f "$3" --arg mt "$4" --arg m "$(uuidgen)" '{tenant: "kagent/lab40-agent", message: {messageId: $m, role: "ROLE_USER", parts: [{text: $t}, {raw: $d, filename: $f, mediaType: $mt}]}}' >| $B/req.json; grpcurl -plaintext -H 'A2A-Version: 1.0' -d @ localhost:8083 lf.a2a.v1.A2AService/SendMessage < $B/req.json | jq -c '.task | {state: .status.state, tra_loi: ([.artifacts[]?.parts[]?.text] | join("") | .[0:120])}'; kubectl -n lab42 logs deploy/mock-llm --since=30s | grep '"loai": "chat"' | tail -1 | jq -c '{phan_tin_cuoi, dai_tin_cuoi, duoi_tin_cuoi}'; }
gui "doc file nay" ghi-chu ghi-chu.md text/markdown
gui "file pdf" bao-cao bao-cao.pdf application/pdf
gui "file rong" trong trong.txt text/plain
gui "file dai" dai dai.txt text/plain
gui "xem anh" anh anh.png image/png
jq -nc --arg m "$(uuidgen)" '{tenant: "kagent/lab40-agent", message: {messageId: $m, role: "ROLE_USER", parts: [{text: "doc link"}, {url: "https://example.com/q3-report.pdf", filename: "q3-report.pdf", mediaType: "application/pdf"}]}}' | grpcurl -plaintext -H 'A2A-Version: 1.0' -d @ localhost:8083 lf.a2a.v1.A2AService/SendMessage | jq -c '.task | {state: .status.state, tra_loi: [.artifacts[]?.parts[]?.text]}'
```

Mong đợi (nhận định 4, 5, 6) — mọi lượt `TASK_STATE_COMPLETED`:

- File text → model nhận `doc file nay` + `Contents of uploaded file "ghi-chu.md":` + nội dung.
- PDF (provider `OpenAI`, không `apiFormat: responses`) → `[Uploaded file "bao-cao.pdf" (application/pdf) could not be read as text.]`; file toàn khoảng trắng → `[Uploaded file "trong.txt" (text/plain) contained no extractable text.]`.
- File 210.000 ký tự → tin model nhận dài 200.060 ký tự, kết thúc bằng `[truncated]`: runtime chỉ đọc 200.000 ký tự đầu.
- Ảnh PNG → tin cuối gồm hai phần `["text","image_url"]`: ảnh tới provider như ảnh (mock chỉ in phần chữ `xem anh`).
- Link tới PDF → model nhận link dạng chữ ngay sau câu hỏi.

### G — `ui.basePath`: phục vụ UI dưới sub-path

Chỉ **render** chart (`helm template`) — không cài, không đổi gì trên cluster.

```bash
helm template kagent $C --version 1.0.1 -n kagent --set ui.basePath=/ui 2>/dev/null | grep -E 'KAGENT_UI_BASE_PATH|rewrite \^/ui'
for v in /api /a2a/x /health /env-config.js /mockServiceWorker.js ui /x/../y /assets2 /ui/; do helm template kagent $C --version 1.0.1 -n kagent --set ui.basePath=$v >| $B/r.yaml 2>| $B/r.err && echo "$v -> render duoc" || echo "$v -> $(grep -o 'ui.basePath [a-z].*' $B/r.err)"; done
```

Mong đợi (nhận định 7):

- `/ui` → ConfigMap `kagent-ui` có `KAGENT_UI_BASE_PATH: "/ui"`, nginx có `rewrite ^/ui$ / last;` và `rewrite ^/ui(/.*)$ $1 last;` — bỏ tiền tố khi proxy phía trước không bỏ.
- `/api`, `/a2a/x`, `/health`, `/env-config.js`, `/mockServiceWorker.js` → `ui.basePath cannot start with a path nginx serves, such as /api or /assets`; `ui`, `/x/../y` → `ui.basePath must be a path like /ui`.
- `/assets2` render được (chỉ chặn khi **cả đoạn đầu** trùng); `/ui/` (có `/` cuối) cũng render được.

### H — `ui.httpRoute`: phơi UI qua Gateway API

```bash
helm template kagent $C --version 1.0.1 -n kagent --set ui.httpRoute.enabled=true >| $B/r.yaml 2>| $B/r.err; echo "khong co parentRefs -> exit $?"; awk '/kind: HTTPRoute/{f=1} f&&/^---/{exit} f' $B/r.yaml | sed -n '/^spec:/,$p'
helm template kagent $C --version 1.0.1 -n kagent --set ui.httpRoute.enabled=true --set 'ui.httpRoute.parentRefs[0].name=gw' --set 'ui.httpRoute.hostnames[0]=kagent.example.com' 2>/dev/null | awk '/kind: HTTPRoute/{f=1} f&&/^---/{exit} f' | sed -n '/^spec:/,$p'
helm template kagent $C --version 1.0.1 -n kagent --set ui.httpRoute.enabled=true --set 'ui.httpRoute.parentRefs[0].name=gw' --set 'ui.httpRoute.rules[0].matches[0].path.type=PathPrefix' --set 'ui.httpRoute.rules[0].matches[0].path.value=/' 2>/dev/null | awk '/kind: HTTPRoute/{f=1} f&&/^---/{exit} f' | sed -n '/^spec:/,$p'
kubectl api-resources | grep -c -i httproutes || true
```

Mong đợi (nhận định 8):

- Bật mà không có `parentRefs` vẫn render được (`exit 0`), HTTPRoute chỉ có `spec:` + `rules:` rỗng — chart **không** kiểm `parentRefs` như docs nói.
- Đúng ví dụ của docs (`parentRefs` + `hostnames`): HTTPRoute có `parentRefs`, `hostnames` nhưng `rules:` **rỗng** — không có `backendRefs` nào trỏ về `kagent-ui`, nên Gateway không có đích để chuyển request tới UI.
- Thêm một rule (dù không ghi `backendRefs`) thì chart tự điền `backendRefs` → Service `kagent-ui` cổng `8080`.
- Homelab chưa cài Gateway API (`0` dòng `httproutes`) nên lab chỉ dừng ở mức render.

```bash
pkill -f 'port-forward svc/kagent-u[i] 8082'
```

### I — Xem bằng trình duyệt (chưa chạy)

Phần này cần người ngồi trước trình duyệt nên chưa chạy; lab-check bỏ qua khối dưới. Agent `lab40-agent` dùng mock nên trò chuyện không tốn token.

```bash
# Terminal 3 — mở UI cho trình duyệt, để chạy trong lúc xem
kubectl -n kagent port-forward svc/kagent-ui 8082:8080
```

Mở `http://localhost:8082` rồi xem theo thứ tự (nhận định 9, 10):

1. **Dashboard**: số agent, ModelConfig, MCP server, tool; các cuộc trò chuyện gần đây.
2. **Agents**: ba tab **Agents**, **Templates**, **Harnesses**; mở `lab40-agent`.
3. Gửi `xin chao` → mock trả `mock tra loi #1: xin chao`. Đính kèm một file `.md` bằng nút kẹp giấy (hoặc kéo thả) → câu trả lời chứa `Contents of uploaded file "…"`. Thử file lớn hơn 10 MB → UI báo từ chối khi đặt file.
4. Bấm biểu tượng lưu cạnh ô nhập → checkpoint hiện trong hội thoại dưới tên **Snapshot**, có **Fork**, **Rename**, **Delete**; Fork → hội thoại mới.
5. Chuông trên tin nhắn cuối → **Task notifications**: thêm `http://…` sẽ bị từ chối như lab 42 (chỉ HTTPS).
6. **Substrate**: các ô **Worker pools**, **Templates ready**, **Actors running**, **Workers busy** — cùng dữ liệu `SystemService` của lab 42.
7. **Policies** → tab **Egress Policies** (EG-04).
8. So với agent harness khác (`claude-default`/`codex-default` nếu có): nút kẹp giấy không có (nhận định 9).

Ghi lại ảnh chụp vào `evidence/` nếu chạy phần này.

## Kết quả

Chạy 2026-12-01 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) với mock LLM — evidence: [vòng 1](evidence/2026-12-01-vong1.log) (52 giây, 0 lệnh lỗi; khối trình duyệt bị bỏ qua đúng thiết kế), [vòng 2](evidence/2026-12-01-vong2.log) (chạy lại sau khi mock thêm phần giải JWT cho lab 50: 57 giây, kết quả như vòng 1).

| Bước | Thấy gì (vòng 1) | Khớp mong đợi? |
|---|---|:---:|
| A | Agent mock `Ready` sau 8,3 s | ✅ |
| B | 1 container nginx; chuyển tiếp `/api/`, `/a2a/`, `/mcp`, `/.well-known/jwks.json` tới controller; xoá `x-auth-request-*` ở 3 khối | ✅ |
| C | `<base href="/" />`; `env-config.js` mang `API_BASE_URL`; **không có `/config.json`** | ✅ (khác docs) |
| D | trình duyệt gọi gRPC-web ở `/api`; `X-User-Id` qua UI vẫn đổi được danh tính; `/a2a/…` trả 200 rỗng; `/agents/…` không qua UI | ✅ |
| E | 17 MiB → `Grpc-Status: 8`; 21 MB → `413` | ✅ |
| F | text, `[truncated]` ở 200.000 ký tự, ghi chú PDF và file rỗng, ảnh thành `image_url`, link thành chữ | ✅ |
| G | `/ui` → biến `KAGENT_UI_BASE_PATH` + 2 dòng `rewrite`; 7 giá trị bị từ chối đúng thông báo; `/assets2`, `/ui/` render được | ✅ |
| H | HTTPRoute render được dù thiếu `parentRefs`; ví dụ của docs ra `rules:` rỗng (không có backend); thêm một rule thì tự trỏ `kagent-ui:8080` | ✅ (khác docs) |
| I | — | 📝 chưa chạy |

**Docs nói khác hoặc không nói**:

| Điểm | Docs | Thực tế |
|---|---|---|
| URL API tới trình duyệt | khoá `apiBaseUrl` của `/config.json` (`reference/helm`, `ui.publicBackendUrl`) | `/env-config.js`, khoá `API_BASE_URL`; `/config.json` không tồn tại |
| HTTPRoute theo ví dụ của docs | phơi UI qua Gateway | `rules:` rỗng, không `backendRefs` → Gateway không có đích; phải tự khai ít nhất một rule |
| `parentRefs` của HTTPRoute | bắt buộc khi bật | chart không kiểm, render được HTTPRoute không có `parentRefs` |
| Đường `/a2a/` | đường 0.x đã thay bằng `/agents/…` | nginx của UI vẫn chuyển tiếp `/a2a/`, controller trả `200` rỗng thay vì `404` |
| Cách trình duyệt gọi controller | "REST API" | gRPC-web (protobuf nhị phân) ở `/api/<service>/<method>` — cùng service với gRPC của lab 42 |
| Danh tính qua UI | không nói | nginx xoá `x-auth-request-*`, `x-forwarded-*` nhưng không xoá `X-User-Id` |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| khi soạn | D | gọi `/api/kagent.api.v1.SystemService/GetVersion` bằng JSON (kiểu Connect) → `200`, body rỗng; gửi `grpc-web+json` → `grpc-status 13` `cannot parse invalid wire-format data` | controller chỉ nhận gRPC-web dạng protobuf nhị phân ở `/api` | hàm `gw` gửi khung gRPC-web nhị phân của message rỗng, đọc kết quả bằng `strings` | hướng dẫn |
| khi soạn | F | `jq … --argjson` với file 210.000 ký tự → `argument list too long` | truyền ~280 KB base64 qua tham số dòng lệnh | `jq --rawfile` đọc thẳng file, ghi request ra file rồi `grpcurl -d @ < file` | hướng dẫn |
| khi soạn | G, H | vòng `helm template … 2>&1 >/dev/null \| grep` in cả manifest ra pipe; ghi `> file` lần hai bị từ chối | zsh `MULTIOS` gửi stdout vào cả `/dev/null` lẫn pipe; `noclobber` | ghi stdout/stderr ra file bằng `>|`, `2>|` rồi đọc file | hướng dẫn |
| vòng 1 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md). Phần trình duyệt chưa chạy nên điểm trải nghiệm để trong ngoặc (chỉ dựa trên docs).

**Ưu điểm**

- UI gọn: một pod nginx phục vụ trang tĩnh và chuyển tiếp tới controller; dùng chung API gRPC với CLI và lab 42, không có đường riêng
- Giới hạn đặt rõ từng lớp (UI 10 MB mỗi tin, nginx 20 MB, gRPC 16 MiB, runtime 200.000 ký tự mỗi file); file tới model đúng như docs mô tả
- `ui.basePath` được kiểm lúc render, nginx trong pod tự bỏ tiền tố cho cả hai kiểu reverse proxy

**Nhược điểm / giới hạn**

- UI không thêm lớp bảo vệ: qua UI vẫn tự khai được `X-User-Id`; `/api` (toàn bộ API quản trị) và `/mcp` mở như controller
- Docs sai chỗ lấy URL API (`/config.json`); ví dụ HTTPRoute của docs không route tới UI; chart không kiểm `parentRefs`
- Đường `/a2a/` cũ vẫn được chuyển tiếp và trả `200` rỗng — dễ tưởng là chạy

**Tradeoff**

- UI cùng origin với API (`/api`, `/mcp`): không cần CORS, cấu hình đơn giản; đổi lại phơi UI là phơi toàn bộ API — phải có SSO/xác thực trước khi mở ra ngoài

**Nên dùng khi / Không nên dùng khi**

- Nên: xem nhanh trạng thái, thử trò chuyện, checkpoint/fork bằng chuột; dùng `ui.basePath` khi đặt sau reverse proxy
- Không nên: phơi UI ra ngoài khi chưa có SSO; chép nguyên văn ví dụ HTTPRoute của docs

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 2 | 4 | — | 3 | (3) | — | — | — |

- T1 = 3: 6/8 nhận định kiểm được thì đúng, 2 khác docs (`/config.json`, HTTPRoute); 2 nhận định cần trình duyệt chưa kiểm
- T2 = 2: UI không lọc `X-User-Id`, `/api` và `/mcp` mở nguyên; chỉ xoá header `x-auth-request-*` giả mạo
- T3 = 4: một Deployment nginx, cấu hình qua Helm, `basePath` sai bị chặn lúc render
- T5 = 3: LoadBalancer, OpenShift Route, Gateway API, sub-path — nhưng HTTPRoute mặc định thiếu rule
- T6 = (3): theo docs, UI đủ trang cho agent, Session, checkpoint, Substrate; chưa dùng thực tế

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Agent mock `Ready` sau `kubectl apply` | `kubectl wait` ở bước A | 1 | 8,3 s | Harness `kagent-default` |
| Một lượt A2A có file đính kèm (gồm gửi, model trả, đọc log mock) | thời gian lệnh `gui` ở bước F | 5 | 1,1–1,5 s | mock trong cluster |

## Rút ra

- Cập nhật ma trận: IF-01 (phần lệnh ✅, trình duyệt 📄), IF-02 ✅ (render); [chương 12](../../docs/12-api-va-giao-dien.md) (UI dùng gRPC-web, `env-config.js`, giới hạn), [chương 3](../../docs/03-cai-dat.md) nếu bàn chuyện phơi UI ra ngoài, [troubleshooting](../../docs/troubleshooting.md) (HTTPRoute không có backend)
- File đính kèm: ba lớp giới hạn khác nhau (UI 10 MB, nginx 20 MB, gRPC 16 MiB) — file quá lớn sẽ bị chặn ở lớp nào thì thông báo khác nhau

## Câu hỏi mở

- Phần I (trình duyệt): nút kẹp giấy có ẩn với agent harness `claude`/`codex` không; checkpoint "Snapshot" trên UI có gặp lỗi `not ready` như MCP (lab 43) không
- Với SSO (oauth2-proxy), header danh tính tới controller đi đường nào khi nginx của UI xoá `x-auth-request-*` — lab 50

## Dọn dẹp

```bash
for s in $(kagent agent session list -o json | jq -r '.sessions[]? | select(.agent.ref.name == "lab40-agent") | .id'); do for i in 1 2 3 4 5; do kagent agent session delete $s --force >/dev/null 2>&1 && break; sleep 2; done; done
kagent agent session list
kubectl delete -f $M/01-agent.yaml --ignore-not-found
# Mock LLM và ModelConfig của lab 42 — bỏ hai lệnh sau nếu còn chạy lab 42, 43 hoặc 44
kubectl delete -f $M42/02-model.yaml --ignore-not-found
kubectl delete namespace lab42 --ignore-not-found
pkill -f 'port-forward svc/kagent-u[i] 8082' || true
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
