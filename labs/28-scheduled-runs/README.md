# Lab 28 — Scheduled runs

> Trạng thái: ✅ xong (bản sửa `request_id`/`phien` chưa được xác nhận bằng một vòng chạy — vòng 3 chưa chạy) · Ngày: 2026-11-30 (2 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

## Mục tiêu

- Tạo schedule bằng gRPC (`ScheduledRunService`), xem lịch sử execution và Session mà mỗi execution tạo
- Kiểm các luật cấu hình, `etag`, pause, trigger thủ công
- Tắt controller qua các mốc giờ; execution quá hạn; kill Actor giữa execution; Agent bị xoá
- Ownership khi auth `insecure`

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-14`, `IF-06` · Use case: UC02

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Schedule lưu trong database, không phải tài nguyên Kubernetes; CLI không quản lý được | `agents/scheduled-runs` | A | ✅ không có CRD (chỉ `priorityclasses` khớp `schedul`); quản lý qua gRPC |
| 2 | Mỗi execution tạo một Session mới | `agents/scheduled-runs` | A | ✅ mỗi execution một Session riêng (cột cuối của `ex`), Session **còn lại** sau khi chạy xong — phải tự dọn (`phien` liệt kê) |
| 3 | `request_id` giúp gọi lại an toàn: trigger lặp cùng `request_id` trả cùng execution | `#manage-schedules-with-the-api` | B | ✅ hai lần `TriggerScheduledRun` cùng `request_id` → cùng `id`; lịch sử một dòng `manual:tay-1`; **kể cả sau khi xoá**: tạo lại cùng `request_id` trả về schedule đã xoá (`next: null`) thay vì tạo mới (vòng 2) |
| 4 | Từ chối macro (`@daily`), time zone `Local`, prompt rỗng; Agent không tồn tại → `FailedPrecondition` | `#schedule-configuration` | C | ✅ `@daily`, `Local` → `Invalid schedule`; prompt rỗng → `validation error … \S`; agent không tồn tại → `FailedPrecondition` |
| 5 | `UpdateScheduledRun` thay **toàn bộ** config: bỏ `time_zone` thì về UTC; `etag` cũ → `Aborted`; pause thì không có `nextExecutionTime` nhưng trigger thủ công vẫn chạy | `#manage-schedules-with-the-api` | D | ✅ bỏ `time_zone` → `UTC`; etag cũ → `Aborted … changed; reload before updating`; pause → `next` null, trigger tay vẫn chạy |
| 6 | Người khác gọi → `NotFound`; nhưng ở `insecure` ai cũng khai mình là người tạo được | `#schedule-ownership` (WARNING) | E | ✅ `khach@example.com`: `NotFound`, danh sách trống — nhưng chỉ cần khai `x-user-id` của admin là đọc được |
| 7 | Lỡ giờ quá 30 giây thì bỏ qua, không chạy bù khi controller quay lại | `#execution-behavior` | F | ✅ controller tắt 01:25–01:28 → 4 mốc bị bỏ qua, chạy tiếp từ 01:29, không chạy bù |
| 8 | Quá `execution_timeout` → `TIMED_OUT`, `failure_reason` = `Execution deadline elapsed` | `#execution-behavior` | G | ✅ `TIMED_OUT`, `Execution deadline elapsed` |
| 9 | Actor crash giữa execution: execution có thể kẹt `RUNNING` quá hạn (REVIEW ẩn, tái hiện ở rc1); Actor `ACTOR_STATE_CRASHED` không tự hồi phục, phải gọi `SessionService/RevertSession` | `#execution-behavior` (REVIEW), `operations/operational-considerations#node-operations` | H | ✅ **lỗi vẫn còn**: xoá cưỡng bức pod Worker → Actor `CRASHED`, execution **kẹt `RUNNING`** sau 90 s (hạn 60 s); `RevertSession` đưa Session về `READY`, Actor chạy lại |
| 10 | Agent bị xoá → execution chờ `PENDING` tới hạn rồi `TIMED_OUT` | `#execution-behavior` | I | ✅ `PENDING` → `TIMED_OUT` (`Execution deadline elapsed`), không có Session |
| 11 | Xoá schedule: có `deletedAt`, `List` không trả nữa, `Get` và lịch sử vẫn còn; trigger mới → `FailedPrecondition` | `#manage-schedules-with-the-api` | J | ✅ `deletedAt`; `List` không còn; `Get` còn đọc được; trigger → `FailedPrecondition … was deleted`; lịch sử 7 dòng vẫn còn |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/scheduled-runs`; trường của message lấy từ `proto/kagent/api/v1/scheduled_runs.proto` (kagent v1.0.1)

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0` (script đã bật `config.server.grpcReflection=true`). Chỉ cần key Gemini.
- `grpcurl` (đã cài ở lab 14).
- Lab mất khoảng 15 phút vì phải chờ các mốc giờ. Bước F **tắt controller** khoảng 3 phút; bước H **xoá cưỡng bức pod Worker** (mọi Actor đang chạy lượt trên Worker đó bị crash — chỉ làm khi không có việc khác đang chạy).
- **Terminal 1** — để chạy suốt lab (bước F restart controller → chạy lại lệnh này):
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH      # grpcurl tải ở lab 14 (vô hại nếu đã cài bằng dnf)
  M=labs/28-scheduled-runs/manifests
  mkdir -p .runs
  AG='{"namespace":"kagent","name":"lab28-agent"}'
  # request_id idempotent kể cả sau khi schedule bị xoá → mỗi lần chạy lab gắn hậu tố riêng, nếu không sẽ nhận lại schedule cũ
  RUN=$(date +%H%M%S); echo "RUN=$RUN"
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # sr <Method> '<json>' [user]: gọi ScheduledRunService với danh tính user (mặc định admin@kagent.dev)
  sr() { grpcurl -plaintext -H "x-user-id: ${3:-admin@kagent.dev}" -d "$2" localhost:8083 kagent.api.v1.ScheduledRunService/$1; }
  # tao <request_id> <cron> <time_zone> <prompt> [timeout] [paused]: tạo schedule cho lab28-agent
  tao() { sr CreateScheduledRun "$(jq -nc --arg r "$1" --arg run "$RUN" --arg s "$2" --arg z "$3" --arg p "$4" --arg t "${5:-900s}" --argjson pa "${6:-false}" --argjson ag "$AG" \
    '{agent: $ag, request_id: ($r + "-" + $run), config: {name: ("lab28 " + $r), schedule: $s, time_zone: $z, prompt: $p, execution_timeout: $t, paused: $pa}}')"; }
  info() { sr GetScheduledRun '{"scheduled_run_id":"'"$1"'"}' | jq -c '.scheduledRun | {schedule: .config.schedule, tz: .config.timeZone, paused: .config.paused, next: .nextExecutionTime, deleted: .deletedAt, etag}'; }
  etag() { sr GetScheduledRun '{"scheduled_run_id":"'"$1"'"}' | jq -r '.scheduledRun.etag'; }
  # ex <id>: lịch sử execution — mốc giờ (hoặc manual:<request_id>), trạng thái, lý do lỗi, Session
  ex() { sr ListScheduledRunExecutions '{"scheduled_run_id":"'"$1"'"}' | jq -r '.executions[]? | [(.scheduledTime // ("manual:" + .manualRequestId)), .state, (.failureReason // "-"), (.sessionId // "-")] | @tsv' | sort; }
  chay() { sr TriggerScheduledRun '{"scheduled_run_id":"'"$1"'","request_id":"'"$2-$RUN"'"}' | jq -c '.execution | {id, state}'; }
  phien() { kagent agent session list -o json | jq -r '.sessions[]? | select(.agent.ref.name == "lab28-agent") | .id'; }
  ```

## Các bước

Chạy **theo thứ tự**: các bước dùng schedule `$ID` tạo ở A (G–J tạo thêm schedule riêng).

### A — Schedule mỗi phút

```bash
kubectl apply -f $M/01-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab28-agent --timeout=300s
tao moi-phut '* * * * *' Asia/Ho_Chi_Minh 'Say exactly: scheduled ping' | tee .runs/lab28-a.json | jq -c '.scheduledRun | {id, creator, next: .nextExecutionTime}'
ID=$(jq -r '.scheduledRun.id' .runs/lab28-a.json); echo "ID=$ID"
kubectl api-resources | grep -i schedul || echo "khong co CRD schedule"
sleep 150; ex $ID
phien
```

Mong đợi (nhận định 1, 2): `creator` = `admin@kagent.dev`; không có CRD nào cho schedule; sau 150 s có 2–3 execution theo mốc phút, `SCHEDULED_RUN_EXECUTION_STATE_SUCCEEDED`, mỗi execution một `sessionId` khác nhau — và `phien` liệt kê đúng các Session đó.

### B — Trigger thủ công, idempotent

```bash
chay $ID tay-1; chay $ID tay-1
sleep 20; ex $ID | grep manual
```

Mong đợi (nhận định 3): hai lần gọi trả **cùng** `id`; lịch sử có đúng một dòng `manual:tay-1-<RUN>`.

### C — Cấu hình bị từ chối

```bash
tao sai-macro '@daily' UTC 'x'
tao sai-tz '0 9 * * *' Local 'x'
tao sai-prompt '0 9 * * *' UTC '   '
sr CreateScheduledRun '{"agent":{"namespace":"kagent","name":"khong-co"},"request_id":"sai-agent","config":{"schedule":"0 9 * * *","prompt":"x"}}'
```

Mong đợi (nhận định 4): cả 4 lỗi — 3 lỗi đầu kiểu `InvalidArgument` (ghi lại câu lỗi), lỗi cuối `FailedPrecondition`.

### D — Update thay toàn bộ config, etag, pause

```bash
E1=$(etag $ID)
sr UpdateScheduledRun '{"scheduled_run_id":"'"$ID"'","etag":"'"$E1"'","config":{"name":"lab28 moi-phut","schedule":"* * * * *","prompt":"Say exactly: scheduled ping"}}' | jq -c '.scheduledRun.config'
sr UpdateScheduledRun '{"scheduled_run_id":"'"$ID"'","etag":"'"$E1"'","config":{"schedule":"* * * * *","prompt":"x"}}'
sr UpdateScheduledRun '{"scheduled_run_id":"'"$ID"'","etag":"'"$(etag $ID)"'","config":{"name":"lab28 moi-phut","schedule":"* * * * *","prompt":"Say exactly: scheduled ping","paused":true}}' >/dev/null
info $ID
chay $ID tay-khi-pause; sleep 20; ex $ID | grep tay-khi-pause
```

Mong đợi (nhận định 5): lần 1: `timeZone` **mất** (về UTC, vì không gửi `time_zone`); lần 2 với `E1` cũ: lỗi `Aborted`; sau khi pause: `paused: true`, `next: null`; trigger thủ công khi pause vẫn `SUCCEEDED`.

### E — Ownership với auth `insecure`

```bash
sr GetScheduledRun '{"scheduled_run_id":"'"$ID"'"}' khach@example.com
sr ListScheduledRuns '{}' khach@example.com
sr GetScheduledRun '{"scheduled_run_id":"'"$ID"'"}' admin@kagent.dev | jq -c '.scheduledRun | {id, creator}'
```

Mong đợi (nhận định 6): với `khach@example.com`: `NotFound` (không phải lỗi quyền) và danh sách trống; ai cũng có thể gửi header `x-user-id: admin@kagent.dev` và đọc/sửa được schedule — bảo vệ chỉ có thật khi bật xác thực (lab 50).

### F — Controller tắt qua các mốc giờ

```bash
sr UpdateScheduledRun '{"scheduled_run_id":"'"$ID"'","etag":"'"$(etag $ID)"'","config":{"name":"lab28 moi-phut","schedule":"* * * * *","prompt":"Say exactly: scheduled ping","paused":false}}' | jq -c '.scheduledRun.nextExecutionTime'
date -u +%H:%M:%S; kubectl -n kagent scale deploy/kagent-controller --replicas=0
sleep 180
date -u +%H:%M:%S; kubectl -n kagent scale deploy/kagent-controller --replicas=1
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
```

Controller restart → chạy lại port-forward ở terminal 1, rồi:

```bash
sleep 90; ex $ID | tail -8
```

Mong đợi (nhận định 7): không có execution nào cho các mốc phút giữa hai giờ in ra (khoảng 3 mốc bị **bỏ qua**); không có loạt execution chạy bù khi controller lên lại — chỉ các mốc sau đó chạy bình thường.

```bash
sr UpdateScheduledRun '{"scheduled_run_id":"'"$ID"'","etag":"'"$(etag $ID)"'","config":{"name":"lab28 moi-phut","schedule":"* * * * *","prompt":"Say exactly: scheduled ping","paused":true}}' >/dev/null
```

### G — Quá hạn execution

```bash
tao qua-han '0 0 1 1 *' UTC 'Run with bash: sleep 60; echo done' 20s true | tee .runs/lab28-g.json >/dev/null
G=$(jq -r '.scheduledRun.id' .runs/lab28-g.json); chay $G lan-1
sleep 45; ex $G
```

Mong đợi (nhận định 8): `SCHEDULED_RUN_EXECUTION_STATE_TIMED_OUT`, lý do `Execution deadline elapsed`.

### H — Kill Actor giữa execution

```bash
tao kill-actor '0 0 1 1 *' UTC 'Run with bash: sleep 40; echo done' 60s true | tee .runs/lab28-h.json >/dev/null
H=$(jq -r '.scheduledRun.id' .runs/lab28-h.json); chay $H lan-1
sleep 10; kubectl ate get actor --atespace kagent 2>/dev/null | grep RUNNING
kubectl -n kagent delete pod -l ate.dev/worker-pool=kagent-default --grace-period=0 --force
sleep 90; ex $H
kubectl ate get actor --atespace kagent 2>/dev/null | grep -E 'CRASHED|RUNNING' || echo "khong co Actor CRASHED/RUNNING"
```

Mong đợi (nhận định 9): ghi lại trạng thái sau 90 s (quá hạn 60 s): **`RUNNING`** → lỗi trong REVIEW vẫn còn ở 1.0.1; `TIMED_OUT`/`FAILED` → đã sửa. Actor của Session đó ở `ACTOR_STATE_CRASHED`; pod Worker mới tự được tạo lại. Phải xoá **cưỡng bức** (`--grace-period=0 --force`) mới giả lập được mất node: xoá thường là graceful, Worker được drain tới 30 phút nên lượt `sleep 40` vẫn chạy xong (docs `operations/operational-considerations#graceful-pod-deletion`). Thử hồi phục Session bị crash (Session ID là cột cuối của `ex $H`):

```bash
SH=$(ex $H | awk -F'\t' '$4 != "-" {print $4}' | tail -1); echo "SH=$SH"
grpcurl -plaintext -d '{"sessionId":"'"$SH"'"}' localhost:8083 kagent.api.v1.SessionService/RevertSession
sleep 10; kubectl ate get actor --atespace kagent 2>/dev/null | grep "$SH"
```

Mong đợi: Session `RUNTIME_STATE_READY`; Actor hết `CRASHED` — 10 s sau thấy `ACTOR_STATE_RUNNING` trên Worker mới (khôi phục từ snapshot bền gần nhất rồi chạy tiếp; đo 30/11); nếu báo `FAILED_PRECONDITION` thì Actor đã mất hẳn, chỉ còn cách tạo Session mới.

### I — Agent bị xoá

```bash
tao mat-agent '0 0 1 1 *' UTC 'Say hi' 30s true | tee .runs/lab28-i.json >/dev/null
I=$(jq -r '.scheduledRun.id' .runs/lab28-i.json)
kubectl delete -f $M/01-agent.yaml
chay $I lan-1; sleep 10; ex $I
sleep 35; ex $I
kubectl apply -f $M/01-agent.yaml
```

Mong đợi (nhận định 10): sau 10 s: `PENDING`; sau 45 s: `TIMED_OUT` với `Execution deadline elapsed`.

### J — Xoá schedule

```bash
sr DeleteScheduledRun '{"scheduled_run_id":"'"$ID"'"}' | jq -c '.scheduledRun.deletedAt // .'
sr ListScheduledRuns '{}' | jq -r '.scheduledRuns[]?.id' | grep -c "$ID"
info $ID
chay $ID sau-khi-xoa
ex $ID | wc -l
```

Mong đợi (nhận định 11): có `deletedAt`; `List` không còn `$ID` (`0`); `info` vẫn đọc được, `deleted` có giá trị; trigger mới → `FailedPrecondition`; lịch sử execution vẫn đủ.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), model `gemini-3.1-flash-lite` — [evidence vòng 1](evidence/2026-11-30-vong1.log); [vòng 2](evidence/2026-11-30-vong2.log) chạy nhầm trên schedule cũ (xem bảng lỗi), không dùng làm kết quả.

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | schedule mỗi phút, creator admin; 3 execution `SUCCEEDED` sau 150 s; không có CRD; `phien` in trống (lỗi lọc, xem bảng lỗi) | ✅ |
| B | trigger lặp cùng `request_id` → cùng execution | ✅ |
| C | 3 `InvalidArgument` + 1 `FailedPrecondition` | ✅ |
| D | update thay toàn bộ config (mất `timeZone`); etag cũ → `Aborted`; pause; trigger tay khi pause vẫn chạy | ✅ |
| E | người khác → `NotFound`, danh sách trống | ✅ |
| F | controller tắt 3 phút → bỏ 4 mốc, không chạy bù | ✅ |
| G | `TIMED_OUT` sau hạn 20 s | ✅ |
| H | Actor `CRASHED`, execution **kẹt `RUNNING`**; `RevertSession` → Session `READY`, Actor `RUNNING` | ✅ (sửa câu Mong đợi sau revert) |
| I | agent bị xoá → `PENDING` → `TIMED_OUT` | ✅ |
| J | xoá mềm: `deletedAt`, không còn trong `List`, trigger bị từ chối, lịch sử còn | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| 29/11 (soạn) | H | xoá pod Worker kiểu thường không làm Actor crash | xoá graceful → Worker được drain tới 30 phút | xoá cưỡng bức `--grace-period=0 --force`, thêm bước `RevertSession` | hướng dẫn |
| trước vòng 1 | H | khối `RevertSession` có chỗ giữ chỗ `<SESSION_ID>` phải điền tay | — | tự lấy Session ID từ `ex $H` | hướng dẫn |
| trước vòng 1 | Chuẩn bị | `grpcurl` không có trong `PATH` của terminal mới | tải ở lab 14 | thêm `export PATH` | hướng dẫn |
| vòng 1 | H | sau `RevertSession` Actor `RUNNING`, README ghi `SUSPENDED` | Actor khôi phục rồi chạy tiếp | sửa Mong đợi | hướng dẫn (mong đợi) |
| vòng 1 (lộ ra ở lab 30) | A, Dọn dẹp | `phien` in trống, Dọn dẹp không xoá được Session nào → sót 9 Session `lab28-agent` | `phien` lọc `.agent.name`, JSON thật là `.agent.ref.name` | sửa `phien`; xoá tay 9 Session sót | hướng dẫn |
| vòng 2 (xác nhận `phien`) | A–J | `tao moi-phut` trả lại schedule **đã xoá** của vòng 1 (`next: null`), `chay` trả lại execution cũ; không có execution mới nên `phien` vẫn trống — cả vòng chạy trên dữ liệu cũ | `CreateScheduledRun`/`TriggerScheduledRun` idempotent theo `request_id` **kể cả sau khi schedule bị xoá mềm** | thêm hậu tố `RUN=$(date +%H%M%S)` vào mọi `request_id` (`tao`, `chay`) | hướng dẫn · sản phẩm (ghi chú) |
| sau vòng 2 | — | chưa chạy lại được: `gemini-3.1-flash-lite` hết quota 500 request/ngày (hồi lúc 15:00 giờ VN) | quota free tier | vòng 3 chưa chạy (người dùng dừng job chờ quota); chạy `./scripts/lab-check.py 28 --luu vong3` khi cần xác nhận | môi trường |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- API đầy đủ: idempotent bằng `request_id`, etag chống ghi đè, pause, xoá mềm giữ lịch sử
- Quá hạn và mất agent đều kết thúc rõ ràng (`TIMED_OUT` + lý do)

**Nhược điểm / giới hạn**

- Lỡ giờ là bỏ, không chạy bù; Actor crash làm execution **kẹt `RUNNING`** quá hạn (lỗi còn ở 1.0.1)
- Không phải CRD → không GitOps; ownership ở `insecure` không phải ranh giới
- `Update` thay toàn bộ config — quên trường là mất (vd `time_zone`)

**Tradeoff**

- Không chạy bù, không gửi lại prompt: tránh làm trùng việc, nhưng mất lượt khi controller/Actor gặp sự cố
- Lưu trong database (không phải CRD): không GitOps được, phải quản lý qua UI/gRPC

**Nên dùng khi / Không nên dùng khi**

- Nên: tác vụ định kỳ chịu được bỏ lỡ một lần (báo cáo, kiểm tra sức khoẻ)
- Không nên: việc phải chạy đúng mọi mốc (cần chạy bù), hoặc cần quản lý bằng GitOps

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 2 | 2 | — | 3 | 3 | — | — | — |

- T1 = 3: 11/11 nhận định khớp, nhưng lỗi kẹt `RUNNING` vẫn còn
- T2 = 2: ownership tự khai ở `insecure`
- T3 = 2: không chạy bù, execution kẹt khi Actor crash, không GitOps
- T5 = 3: cron + time zone + timeout + pause, chỉ qua gRPC/UI
- T6 = 3: phải dùng grpcurl, `Update` dễ làm mất trường

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian controller tắt → số mốc bị bỏ | bước F | 1 | 3 phút → bỏ 4 mốc (01:25–01:28) | Talos homelab |
| Execution `TIMED_OUT` sau hạn 20 s | bước G | 1 | thấy ở lần đọc sau 45 s | |

## Rút ra

- Cập nhật ma trận (TL-14, IF-06), `docs/troubleshooting.md` nếu nhận định 9 đúng, UC02

## Câu hỏi mở

-

## Dọn dẹp

```bash
for s in $(sr ListScheduledRuns '{}' | jq -r '.scheduledRuns[]? | select(.agent.name == "lab28-agent") | .id'); do sr DeleteScheduledRun '{"scheduled_run_id":"'"$s"'"}' >/dev/null; done
for s in $(phien); do del $s; done
kubectl delete -f $M/01-agent.yaml --ignore-not-found
rm -f .runs/lab28-*.json
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
