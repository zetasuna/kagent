# Lab 41 — CLI và TUI

> Trạng thái: ✅ xong (5 vòng, vòng 5 sạch) · Ngày: 2026-12-01 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: **không gọi model** (lab chỉ dùng lệnh quản lý; gửi tin nhắn đã kiểm ở lab 12, 14, 24)

## Mục tiêu

- Dùng CLI `kagent` cho agent, AgentTemplate, Session, sandbox, cấu hình, database, dashboard, bug-report — mọi lệnh **không cần gọi model**
- Xem TUI (`kagent` không tham số) làm được gì
- Lập danh sách việc CLI **không** làm được, và việc đó phải làm bằng đường nào

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IF-03`, `IF-04`, `OP-06`, `SB-04` · Use case: UC01

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | CLI có các nhóm lệnh `agent` (gồm `session`, `template`), `apply`, `sandbox`, `config`, `db`, `dashboard`, `bug-report` | `reference/cli/_index` | A–H | ✅ có thêm `completion`, `install`, `uninstall`, `version` |
| 2 | `kagent apply` tạo hoặc cập nhật Agent, AgentTemplate (chỉ hai kiểu này); API của kagent ghi các resource này (không qua kubectl) | `reference/cli/kagent-apply`, `about/substrate-runtime/identity#resources-that-the-api-writes` | B, D | ✅ field manager `app`; kiểu khác → `parse Agent manifest … unknown field` (sai hướng) |
| 3 | `--request-id` của `session create` là khoá chống tạo trùng (idempotency key) | `reference/cli/kagent-agent-session-create` | C | ✅ cùng ID |
| 4 | `--user-id` chọn phân vùng dữ liệu phía server: người khác không thấy Session của bạn | `reference/cli/_index` (global flags), `about/substrate-runtime/identity#creator-ownership` | C | ✅ người khác nhận `NotFound` (không phải `PermissionDenied`) |
| 5 | CLI không có lệnh checkpoint, fork, schedule | `reference/cli/*` | D | ✅ cũng không có share, đổi tên, xoá Agent |
| 6 | CLI không trả lời được yêu cầu HITL | `agents/human-in-the-loop#client-support` | — | ✅ lab 24 (không chạy lại: cần model) |
| 7 | `kagent db migrate` chạy bằng owner login, xem/áp migration | `reference/cli/kagent-db-migrate` | F | ✅ `--db-role` bắt buộc; phải tự port-forward và lấy owner URL |
| 8 | `kagent bug-report` gom thông tin để báo lỗi; phải tự xoá thông tin nhạy cảm trước khi gửi | `reference/cli/kagent-bug-report` | G | ✅ chỉ tên Secret; nhưng gọi kiểu 0.x (`toolserver`, `mcpserver`) và bỏ sót `ate-system` |
| 9 | `kagent dashboard` mở giao diện web | `reference/cli/kagent-dashboard` | H | ❌ trên Linux: không mở, chỉ in lệnh port-forward |
| 10 | Chạy `kagent` không tham số mở "không gian làm việc tương tác" trong terminal: duyệt Session và trò chuyện | `get-started/your-first-agent` | I | ✅ 4 khung, tự mở Session (chưa thử chat: cần model) |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `reference/cli/_index` và các trang `reference/cli/kagent-*`
- `get-started/your-first-agent`

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh`, `./scripts/kagent-verify.sh` ra `FAIL: 0`. **Không cần key Gemini**: lab không gửi tin nhắn nào cho agent.
- Bước F dùng Secret `kagent-postgres-owner` của bản cài bằng script trong repo này; bản cài của bạn không có Secret đó thì bỏ qua bước F.
- **Terminal 1** — để chạy suốt lab (thiếu nó, CLI tự mở port-forward tạm cho từng lệnh rồi đóng — chậm hơn):
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/41-cli-tui/manifests
  B=.runs/lab41; mkdir -p $B
  KHACH=khach@example.com
  ```

## Các bước

Chạy **theo thứ tự**: C–I dùng agent của B và Session `$S1` của C.

### A — Phiên bản, cấu hình CLI, định dạng đầu ra

```bash
kagent version
kagent config view | jq -c '{connection, output, logging}'
kagent config validate
kagent config view --component controller
kagent agent list -o json
kagent agent list -o yaml
kagent agent list -o wide
kagent completion zsh | sed -n '1,3p'
```

Mong đợi (nhận định 1):

- `kagent_version` và `backend_version` đều `1.0.1`.
- Cấu hình hiệu lực: `apiUrl` = `gatewayUrl` = `http://localhost:8083`, `namespace` `kagent`, `userId` `admin@kagent.dev`, `timeout` `300s`, `format` `table`; `config validate` in `Configuration is valid`.
- `--component controller` cần file cấu hình của controller: `Error: controller configuration requires --config`.
- `-o json` in nguyên danh sách kiểu Kubernetes (chưa có agent: `{"metadata":{},"items":null}`); `-o yaml` báo `unsupported output format "yaml": must be table or json`, còn `-o wide` báo `invalid configuration: … output.format: must be in list [table, json, yaml]` — **hai thông báo mâu thuẫn**: phần kiểm cấu hình nhận `yaml`, lệnh thì không.
- `completion zsh` in phần đầu script completion của zsh.

### B — Agent và AgentTemplate bằng `kagent apply`

```bash
kagent apply -f $M/01-template.yaml
kagent apply -f $M/02-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab41-agent --timeout=300s
kagent agent list
kagent agent get lab41-agent -o json | jq -c '{name: .metadata.name, ready: ([.status.conditions[]? | select(.type == "Ready") | .status] | first), ghi_boi: ([.metadata.managedFields[]?.manager] | unique)}'
kagent agent template list
kagent agent template get lab41-template -o json | jq -c '{name: .metadata.name, spec}'
# Ai được sửa? Người dùng không có quyền Kubernetes nào vẫn sửa được AgentTemplate qua API của kagent
kagent apply -f $M/01-template.yaml --user-id $KHACH
kubectl auth can-i update agenttemplates.api.kagent.dev -n kagent --as=$KHACH
```

Mong đợi (nhận định 2):

- `apply` in bảng `NAME`/`CREATED` (Agent có thêm cột `READY`); Agent `Ready` sau vài giây.
- `agent get -o json` trả **nguyên resource Kubernetes**; `ghi_boi` = `["app"]` — field manager của controller kagent, không phải `kubectl-client-side-apply`: CLI không ghi thẳng vào Kubernetes mà nhờ API của kagent ghi bằng quyền của controller.
- `apply` dưới danh tính `khach@example.com` **thành công**, trong khi `kubectl auth can-i … --as=khach@example.com` trả `no` — API của kagent không kiểm RBAC (chế độ `insecure`, bộ phân quyền cho phép tất cả — [chương 10](../../docs/10-bao-mat.md#mat-phang-nguoi-dung)).

### C — Session: tạo, chống trùng, phân trang, phân vùng theo người dùng, xoá

```bash
R=lab41-$(date +%s)
S1=$(kagent agent session create --agent lab41-agent --request-id $R -o json | jq -r '.session.id')
S2=$(kagent agent session create --agent lab41-agent --request-id $R -o json | jq -r '.session.id')
echo "S1=$S1"; echo "S2=$S2"; [ "$S1" = "$S2" ] && echo "cung request-id -> cung Session"
S3=$(kagent agent session create --agent lab41-agent -o json | jq -r '.session.id'); echo "S3=$S3"
kagent agent session get $S1 -o json | jq -c '.session | {id, creator, state, contextId, a2aAuthority}'
kagent agent session list
P=$(kagent agent session list --page-size 1 -o json | jq -r '.page.nextPageToken'); echo "token=$P -> $(echo $P | base64 -d)"
kagent agent session list --page-size 1 --page-token $P -o json | jq -c '{ids: [.sessions[].id], page}'
kagent agent session list --user-id $KHACH
kagent agent session get $S1 --user-id $KHACH
kagent agent session delete $S1 --user-id $KHACH
kagent agent session delete $S3
kagent agent session list
```

Mong đợi (nhận định 3, 4):

- `S1` = `S2` (cùng `--request-id` → cùng Session); `S3` là Session mới.
- `session get`: `creator` `admin@kagent.dev`, `state` `RUNTIME_STATE_READY`, `contextId` = `id`, `a2aAuthority` = `session-<id>.kagent.actors.resources.substrate.ate.dev`.
- `list` thấy `S1` và `S3` (cùng các Session khác của bạn nếu có). `--page-size 1` trả một Session và `page.nextPageToken`; token chỉ là ID cuối trang mã hoá base64; trang sau trả Session còn lại.
- Dưới danh tính `khach@example.com`: `list` trống, `get` và `delete` `$S1` đều báo không tìm thấy.
- Xoá `S3` in dòng `DELETED`; `list` cuối chỉ còn `S1`.

### D — Những việc CLI không làm được

```bash
{ kagent --help; kagent agent --help; kagent agent session --help; kagent agent template --help; kagent sandbox --help; } 2>&1 | grep -i -E 'checkpoint|fork|schedul|share|rename' || echo "khong co lenh checkpoint/fork/schedule/share/rename"
kagent agent --help | grep -E '^ +(create|delete) ' || echo "khong co lenh tao/xoa Agent rieng (chi co kagent apply; xoa phai dung kubectl)"
kagent agent session --help | sed -n '/Available Commands/,/^$/p'
kagent apply -f $M/03-modelconfig.yaml
kagent apply -f $M/04-harness.yaml
kubectl apply --dry-run=server -f $M/03-modelconfig.yaml -f $M/04-harness.yaml
```

Mong đợi (nhận định 2, 5):

- Không có lệnh checkpoint, fork, schedule, share, đổi tên Session; không có lệnh xoá Agent/AgentTemplate; nhóm `session` chỉ có `create`, `delete`, `get`, `list`, `push`.
- `kagent apply` từ chối ModelConfig và Harness hợp lệ với thông báo **dễ hiểu nhầm**: `Error: parse Agent manifest "…/03-modelconfig.yaml": … unknown field "apiKeySecret"` và `… unknown field "kagent"` — CLI đọc mọi file không phải AgentTemplate như một Agent. Cùng hai file đó, `kubectl apply --dry-run=server` nhận (`created (server dry run)`, không tạo thật).

Bảng "việc CLI không làm được" ở mục Kết quả.

### E — Sandbox trong CLI

```bash
kagent sandbox --help | sed -n '/Available Commands/,/^$/p'
kagent sandbox templates
kagent sandbox list
```

Mong đợi: nhóm `sandbox` có 13 lệnh `create`, `delete`, `download`, `exec`, `get`, `kill`, `list`, `process`, `resume`, `suspend`, `templates`, `upload`, `wait`; chưa có SandboxTemplate nào nên `templates` và `list` trống. Dùng thật các lệnh này: [lab 33](../33-sandbox/) (đã kiểm đủ).

### F — `kagent db migrate`: phiên bản cấu trúc bảng

```bash
kubectl -n kagent port-forward svc/kagent-postgres 15432:5432 >/dev/null 2>&1 &
sleep 3
( umask 077; kubectl -n kagent get secret kagent-postgres-owner -o jsonpath='{.data.ownerConnectionString}' | base64 -d | sed 's#@kagent-postgres.kagent.svc.cluster.local:5432#@127.0.0.1:15432#' >| $B/owner.url )
kagent db migrate status --db-url-file $B/owner.url --db-role kagent_owner
kagent db migrate version --db-url-file $B/owner.url --db-role kagent_owner
rm -f $B/owner.url; pkill -f 'port-forward svc/kagent-postgre[s] 15432'
```

Chuỗi kết nối của owner chứa mật khẩu: lệnh ghi nó vào file chỉ chủ đọc được (`umask 077`), không in ra màn hình, và xoá ngay sau khi dùng.

Mong đợi (nhận định 7): `3 migration(s) applied (at v3), 0 pending` và `3`. Đây là lệnh nên chạy để ghi lại phiên bản trước khi nâng cấp ([chương 11](../../docs/11-van-hanh.md#nang-cap)).

### G — `kagent bug-report`

```bash
( cd $B && kagent bug-report )
D=$(ls -d $B/kagent-bug-report-* | tail -1); ls $D
sed -n '1,8p' $D/secrets.txt
grep -l -E 'AIza[0-9A-Za-z_-]{20}' $D/* || echo "khong thay API key Gemini trong bao cao"
ls $D | grep -E 'ate-|atelet|atenet' || echo "bao cao khong co log nao cua Agent Substrate (ate-system)"
```

Mong đợi (nhận định 8):

- Lệnh in `Error getting toolserver resources: … kubectl get toolserver …` và tương tự với `mcpserver` — hai **kiểu tài nguyên của kagent 0.x**, đã bỏ ở 1.0 — rồi vẫn tạo thư mục `kagent-bug-report-<ngày>-<giờ>`.
- Thư mục có `agent.yaml`, `agenttemplate.yaml`, `harness.yaml`, `modelconfig.yaml`, `remotemcpserver.yaml`, `secrets.txt`, `versions.txt` và log của controller, Worker, PostgreSQL, tool server, giao diện web.
- `secrets.txt` chỉ là **danh sách tên** Secret, không có giá trị; không thấy API key. Log có thể chứa nội dung trò chuyện — vẫn phải tự soát trước khi gửi ra ngoài (CLI cũng nhắc vậy).
- Báo cáo **không** có gì của Agent Substrate (namespace `ate-system`), cũng không có EgressPolicy, SandboxTemplate, WorkerPool.

### H — `kagent dashboard`

```bash
kagent dashboard </dev/null
```

Mong đợi (nhận định 9): trên Linux lệnh **không mở** gì, chỉ in `Dashboard is not available on this platform` kèm lệnh `kubectl port-forward -n kagent service/kagent-ui 8082:8080` để tự mở. Giao diện web: [lab 40](../40-ui/).

### I — TUI

```bash
kagent </dev/null
python3 labs/41-cli-tui/tui-chup.py 10 kagent | sed -n '1,40p'
```

[`tui-chup.py`](tui-chup.py) chạy `kagent` trong một terminal giả 10 giây rồi tắt, in chữ nhìn thấy trên màn hình — để chụp TUI mà không cần gõ phím.

Mong đợi (nhận định 10):

- Không có terminal: ``Error: kagent requires a terminal; use `kagent agent session list` and `kagent agent invoke` for non-interactive use``.
- Màn hình TUI có 4 khung: `[0] Chat`, `[1] Namespaces` (`kagent`), `[2] Agents` (`lab41-agent`), `[3] Sessions` (8 ký tự đầu của `$S1`, `● READY`, `active … ago`). Khung Chat hiện `Select a Session in panel [3] to start chatting.`, hoặc — nếu TUI kịp tự mở Session trong 10 giây chụp — tiêu đề Session (`[0]` `lab41-agent` `·` `<8 ký tự ID>` `● READY`) và ô nhập `Type a message (Enter to send)` (chữ `T` có thể bị tách riêng một dòng vì mã con trỏ). Vòng 2 gặp kiểu trước, vòng 1, 3, 4 kiểu sau; dòng phím tắt: `navigate: ↑↓  focus: click, tab or 0-4  search: /  enter: drill down, open … quit: ctrl+c`.

Tự thử bằng bàn phím (không bắt buộc; lab-check bỏ qua khối này):

```bash
# Terminal 3 — TUI, cần bàn phím
kagent
```

Gõ `3` để vào khung Sessions, `Enter` để mở `$S1`, `ctrl+d` xem chi tiết, `ctrl+c` để thoát. Gõ tin nhắn rồi `Enter` sẽ gọi model (cần key Gemini) — không cần cho lab này.

## Kết quả

Chạy 2026-12-01 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), không gọi model — evidence: [vòng 1](evidence/2026-12-01-vong1.log), [vòng 2](evidence/2026-12-01-vong2.log), [vòng 3](evidence/2026-12-01-vong3.log), [vòng 4](evidence/2026-12-01-vong4.log), [vòng 5](evidence/2026-12-01-vong5.log). Mỗi vòng ~30 giây; mọi lệnh thoát khác 0 (9 lệnh ở vòng 5) đều là lỗi lab cố ý gây ra để kiểm.

| Bước | Thấy gì (vòng 5) | Khớp mong đợi? |
|---|---|:---:|
| A | CLI và backend `1.0.1`; cấu hình hiệu lực đúng mặc định; `-o yaml` và `-o wide` báo hai lỗi mâu thuẫn nhau | ✅ |
| B | `apply` tạo AgentTemplate và Agent; field manager `app` (controller); `khach@example.com` sửa được AgentTemplate dù `kubectl auth can-i` trả `no` | ✅ |
| C | cùng `--request-id` → cùng Session; phân trang bằng token base64 của ID; người khác nhận `NotFound` | ✅ |
| D | không có checkpoint/fork/schedule/share/đổi tên/xoá Agent; `apply` từ chối ModelConfig, Harness với `parse Agent manifest … unknown field` | ✅ |
| E | 13 lệnh sandbox (có `wait`); `templates`, `list` trống | ✅ |
| F | `3 migration(s) applied (at v3), 0 pending` · `3` | ✅ |
| G | lỗi `toolserver`/`mcpserver` (kiểu 0.x); 12 file; không có API key; không có gì của `ate-system` | ✅ |
| H | `Dashboard is not available on this platform` | ✅ |
| I | không có terminal → lỗi rõ ràng; TUI 4 khung, tự mở Session `READY` | ✅ |

Việc CLI không làm được và đường thay thế (đã kiểm ở lab khác):

| Việc | Đường thay thế | Kiểm ở |
|---|---|---|
| Tạo/sửa Harness, ModelConfig, EgressPolicy, RemoteMCPServer, SandboxTemplate | `kubectl apply` / Helm / GitOps | lab 11, 21, 31, 33, 34 |
| Xoá Agent, AgentTemplate | `kubectl delete` | lab này (Dọn dẹp) |
| Checkpoint, fork | gRPC `CheckpointService` hoặc MCP tool của `kagent-api` | lab 30 (gRPC), 43 (MCP) |
| Scheduled run | gRPC `ScheduledRunService` | lab 28 |
| Trả lời HITL | giao diện web hoặc client A2A tự viết | lab 24 |
| Đổi tên, share Session | gRPC `SessionService` | lab 14 |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| trước vòng 1 | F | lệnh dọn `pkill -f 'port-forward svc/kagent-postgres 15432'` khi thử bằng `zsh -c '…'` giết luôn shell đang chạy nó (exit 144) | mẫu của `pkill -f` khớp cả dòng lệnh của shell chứa mẫu | viết mẫu `kagent-postgre[s]` — regex vẫn khớp port-forward, không khớp chữ trong dòng lệnh | hướng dẫn |
| trước vòng 1 | F | quét tĩnh của lab-check cảnh báo `PG=$!` | `!` trong zsh tương tác có `banghist` dễ bị mở rộng lịch sử | bỏ `$!`, dọn bằng `pkill` như trên | hướng dẫn |
| vòng 1 | A | Mong đợi không nói `-o json` in gì khi chưa có agent | thiếu sót khi viết | thêm `{"metadata":{},"items":null}` | hướng dẫn |
| vòng 1 | I | Mong đợi ghi `Select a Session…` nhưng TUI đã tự mở Session (`Type a message`) | TUI tự mở Session khi tải kịp trong 10 giây chụp | Mong đợi chấp nhận cả hai | hướng dẫn |
| vòng 2 | I | lần này lại ra `Select a Session…` | thời điểm tải khác nhau giữa các vòng | như trên (đã sửa đúng ở vòng 1) | — |
| vòng 3 | — | không gặp lỗi mới; sau vòng này thêm vào bước D phép thử `apply` ModelConfig/Harness | | | |
| vòng 1–4 | E | Mong đợi liệt kê 12 lệnh sandbox, thực tế 13 (`wait`) — phát hiện khi soát vòng 4 | đếm thiếu khi viết | thêm `wait` | hướng dẫn |
| vòng 5 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Đủ lệnh cho vòng đời Session và Sandbox; `-o json` cho script; `--request-id` chống tạo trùng; tự port-forward khi thiếu
- `db migrate status` cho biết phiên bản cấu trúc bảng trước khi nâng cấp; `bug-report` chỉ ghi tên Secret, không ghi giá trị
- TUI có sẵn: duyệt Namespace → Agent → Session và trò chuyện ngay trong terminal

**Nhược điểm / giới hạn**

- Không có checkpoint, fork, schedule, share, đổi tên Session, xoá Agent; không trả lời HITL
- `apply` chỉ nhận Agent/AgentTemplate, và với kiểu khác báo lỗi sai hướng (`parse Agent manifest … unknown field`)
- `-o yaml` hỏng (hai thông báo mâu thuẫn); `dashboard` không chạy trên Linux; `bug-report` còn gọi kiểu tài nguyên 0.x và bỏ sót toàn bộ Agent Substrate
- `--user-id` do client tự khai; ở chế độ mặc định ai tới được cổng 8083 cũng giả danh được người khác và sửa AgentTemplate bằng quyền của controller

**Tradeoff**

- CLI đi qua API của kagent, không qua Kubernetes: dùng được khi không có quyền kubectl, nhưng RBAC Kubernetes **không** bảo vệ đường này — phải bật xác thực thật cho API ([chương 10](../../docs/10-bao-mat.md#mat-phang-nguoi-dung), lab 50)
- TUI tiện để thử nhanh; script/CI nên dùng lệnh con với `-o json`

**Nên dùng khi / Không nên dùng khi**

- Nên: thao tác hằng ngày với Session/Sandbox; script tự động; kiểm migration trước nâng cấp; gom thông tin báo lỗi (nhớ gom thêm log `ate-system`)
- Không nên: quản lý Harness/ModelConfig/EgressPolicy (dùng kubectl/GitOps); checkpoint/fork/schedule (gRPC, MCP); trả lời HITL

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 2 | 3 | 4 | 3 | 3 | — | — | — |

- T1 = 3: 8/10 nhận định đúng, 1 sai (dashboard trên Linux), 1 lấy từ lab 24; lỗi nhỏ (`-o yaml`, thông báo của `apply`, `bug-report` gọi kiểu 0.x) không chặn luồng chính
- T2 = 2: mặc định `--user-id` tự khai, `khach@example.com` không có RBAC vẫn sửa được AgentTemplate; điểm cộng: `bug-report` không ghi giá trị Secret
- T3 = 3: `db migrate status` và `bug-report` giúp vận hành, nhưng `db migrate` phải tự port-forward và lấy owner URL, `bug-report` thiếu Substrate
- T4 = 4: ~0,07 s mỗi lệnh qua port-forward cố định, ~0,17 s khi CLI tự port-forward
- T5 = 3: `-o json`, completion, file cấu hình; nhưng chỉ phủ một phần API (thiếu checkpoint/fork/schedule/share)
- T6 = 3: help rõ, TUI tiện, lỗi thiếu terminal chỉ đúng lệnh thay thế; nhưng vài thông báo lỗi sai hướng

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian một lệnh CLI (`session list`) | đo giờ quanh lệnh, port-forward cố định | 3 | 0,064 · 0,066 · 0,067 s | laptop → homelab qua LAN |
| Như trên, không có port-forward (CLI tự mở) | như trên | 3 | 0,173 · 0,168 · 0,168 s | như trên |
| Agent `Ready` sau `kagent apply` | `kubectl wait` ở bước B | 5 | 3,2 · 14,0 · 5,6 · 9,6 · 11,8 s | Harness `kagent-default`, 3 node |
| `kagent bug-report` | bước G | 5 | 1,3 s mỗi lần | 12 file, không gồm `ate-system` |

## Rút ra

- Cập nhật ma trận (IF-03, IF-04, OP-06, SB-04, IN-07), [chương 12](../../docs/12-api-va-giao-dien.md#giao-dien), [chương 11](../../docs/11-van-hanh.md)
- Khi báo lỗi: chạy `kagent bug-report` rồi gom thêm `kubectl -n ate-system logs` (bug-report không lấy) và soát nội dung trò chuyện trong log trước khi gửi

## Câu hỏi mở

- TUI có trả lời được yêu cầu HITL không? Bảng hỗ trợ của docs chỉ nói CLI (không), không nhắc TUI — cần model để thử
- Khi bật xác thực thật cho API (JWT), `--user-id` còn tác dụng không — lab 50
- `kagent install` / `uninstall` chưa chạy lại ở đây (thay đổi cluster; đã thử ở lab 10)

## Dọn dẹp

```bash
kagent agent session delete $S1 --force
kubectl delete -f $M/02-agent.yaml -f $M/01-template.yaml --ignore-not-found
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
