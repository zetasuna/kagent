# Lab 30 — Suspend/resume, checkpoint và fork

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (2 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

## Mục tiêu

- Quan sát Actor suspend sau mỗi lượt và resume khi có tin nhắn; Session vẫn `READY` suốt
- Xác định resume khôi phục gì: chỉ volume bền `/data` hay cả trạng thái tiến trình
- Đo độ trễ restore và checkpoint (p50/p95) từ log của worker — docs không công bố con số
- Checkpoint một Session, fork thành Session thứ hai, xem hai nhánh tách nhau thế nào

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `RT-01`, `RT-02`, `RT-03` · Use case: tất cả

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Tạo Session không chạy Actor: Actor được tạo ở trạng thái suspended, tin nhắn đầu tiên mới resume | `about/substrate-runtime/suspend-and-resume#suspension-between-turns` | A | ✅ Session mới: Actor `ACTOR_STATE_SUSPENDED <none>`, chưa giữ Worker |
| 2 | Actor suspend ở **mọi** ranh giới lượt; Session vẫn `READY`; suspended thì không giữ Worker (`<none>`) | `#suspension-between-turns`, `examples/agent-substrate` | B | ✅ trong lượt `RUNNING` trên Worker, sau lượt `SUSPENDED <none>`, version tăng; Session vẫn `READY` |
| 3 | kagent dùng snapshot scope `Data`: giữ volume `/data`, bỏ bộ nhớ tiến trình và thay đổi rootfs → resume là khởi động lại container | `#what-a-snapshot-captures` | C | ✅ `/data/workspace/ben.txt` còn; `/tmp/tam.txt` mất; `/proc/uptime` về gần 0 sau resume (tiến trình mới) |
| 4 | Không có số liệu độ trễ chính thức (mục tiêu 100 ms p95 đã bị gỡ khỏi docs) — đo bằng `Actor restoring` → `Actor restored` | `#resuming-on-demand` (REVIEW), `observability/substrate-telemetry#suspend-and-resume-records` | D | ✅ đo từ log: restore p50 160–170 ms, p95 184 ms; checkpoint p50 51–55 ms, p95 60–62 ms (≥ 24 lượt mỗi vòng) |
| 5 | Checkpoint chỉ tạo được ở ranh giới lượt và đúng task đầu; sai task → `conversation advanced beyond the expected task` | `examples/agent-substrate#pin-the-conversation-with-a-checkpoint` | E | ✅ đúng task đầu → `CHECKPOINT_STATE_READY`; task cũ sau khi đi tiếp → `conversation advanced beyond the expected task` (`KAGENT_CHECKPOINT_CONVERSATION_ADVANCED`) |
| 6 | Checkpoint gắn Tag `checkpoint-<id>` vào snapshot; xoá checkpoint thì gỡ Tag | `examples/agent-substrate` | E, G | ✅ Tag `checkpoint-<id>` (`TAG_SCOPE_ATESPACE`) xuất hiện, xoá checkpoint thì biến mất |
| 7 | Fork phát lại hội thoại tới lượt được ghim rồi đi riêng: có ID, task ID riêng; nhánh gốc và nhánh fork không thấy tin nhắn của nhau | `examples/agent-substrate#fork-the-checkpoint-into-a-second-session` | F | ✅ fork có ID riêng, `contextId` = chính nó, tên theo checkpoint; fork nhớ `ALPHA-7`, không biết `99`; gốc không biết `GREEN` |
| 8 | File trong `/data/workspace` có theo sang fork không — docs chỉ nói fork "replays the conversation" và cần snapshot có dữ liệu bền | `#checkpoints` | F | ✅ **có**: fork đọc được `/data/workspace/ben.txt` — fork khôi phục cả volume `/data`, không chỉ phát lại hội thoại |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `about/substrate-runtime/suspend-and-resume`, `examples/agent-substrate`, `observability/substrate-telemetry`
- Script tính độ trễ: [`do-tre.jq`](do-tre.jq) — ghép từng cặp record liền nhau, in n, p50, p95, max và từng giá trị (ms)

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- `grpcurl` (đã cài ở lab 14), `kubectl ate` (script cài đã đặt ở `~/bin`).
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH      # grpcurl tải ở lab 14 (vô hại nếu đã cài bằng dnf)
  M=labs/30-suspend-checkpoint-fork/manifests
  B=.runs/lab30; mkdir -p $B
  ms() { date +%s%3N; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  moi() { kagent agent session create --agent "$1" -o json | jq -r '.session.id'; }
  # noi $S "cau hoi": hỏi tiếp trong Session có sẵn; gặp 429/503 thì chờ 60 s rồi hỏi lại (tối đa 4 lần)
  noi() { local out i; for i in 1 2 3 4; do out=$(kagent agent invoke --session "$1" --task "$2" 2>&1); printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  # noi_j: như noi, nhưng lưu task ID của lượt vào $B/task (cho checkpoint); lượt FAILED (429/503, Google chậm) thì chờ 60 s,
  # gửi lại (tối đa 4 lần) — checkpoint phải đặt ở một lượt thành công
  noi_j() { local i; for i in 1 2 3 4; do kagent agent invoke --session "$1" --task "$2" -o json >| $B/last.json 2>/dev/null
    [ "$(jq -r '.task.status.state' $B/last.json 2>/dev/null)" = "TASK_STATE_COMPLETED" ] && break; echo "(luot FAILED - cho 60 s roi gui lai)"; sleep 60; done
    jq -r '[.task.artifacts[]?.parts[]?.text // empty] | join("") | if . == "" then "(khong co text)" else . end' $B/last.json; jq -r '.task.id' $B/last.json >| $B/task; }
  # actor <sid>: trạng thái, Worker đang giữ Actor, VERSION
  actor() { kubectl ate get actor --atespace kagent 2>/dev/null | awk -v n="session-$1" '$2 == n {print $4, $5, "version=" $(NF-1)}'; }
  # chu_ky <sid>: thời gian restore/checkpoint của Actor, lấy từ log worker
  chu_ky() { kubectl -n kagent logs -l ate.dev/worker-pool=kagent-default --tail=-1 --all-containers 2>/dev/null \
    | jq -cR --arg a "session-$1" 'fromjson? | objects | select(.labels["ate.actor.name"] == $a and .labels["ate.actor.container.name"] == null) | {time, message}' \
    | tee $B/$1.records | jq -s -r -f labs/30-suspend-checkpoint-fork/do-tre.jq; }
  # CheckpointService (gRPC)
  ck() { grpcurl -plaintext -d "$(jq -nc --arg s "$1" --arg t "$2" --arg r "$(uuidgen)" '{sessionId: $s, expectedHeadTaskId: $t, requestId: $r}')" localhost:8083 kagent.api.v1.CheckpointService/CreateCheckpoint; }
  ck_list() { grpcurl -plaintext -d '{"sessionId":"'"$1"'"}' localhost:8083 kagent.api.v1.CheckpointService/ListCheckpoints | jq -c '.checkpoints[]? | {id, headTaskId, state, name}'; }
  ck_del() { grpcurl -plaintext -d '{"checkpointId":"'"$1"'"}' localhost:8083 kagent.api.v1.CheckpointService/DeleteCheckpoint; }
  fork_s() { grpcurl -plaintext -d "$(jq -nc --arg c "$1" --arg r "$(uuidgen)" '{checkpointId: $c, requestId: $r}')" localhost:8083 kagent.api.v1.CheckpointService/ForkSession; }
  tags() { kubectl ate get tag --atespace kagent 2>/dev/null; }
  ```

## Các bước

Chạy **theo thứ tự** trên cùng một Session `$S` (A–E), fork ở F.

### A — Session mới: Actor chưa chạy

```bash
kubectl apply -f $M/01-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab30-agent --timeout=300s
S=$(moi lab30-agent); echo "S=$S"
actor $S
kagent agent session list
```

Mong đợi (nhận định 1): `actor` in `ACTOR_STATE_SUSPENDED <none> version=…` (Actor có sẵn nhưng không giữ Worker) — nếu không in gì, Actor chỉ được tạo khi có tin nhắn đầu (ghi lại); Session `READY`.

### B — Suspend giữa các lượt

```bash
( noi $S 'Run with bash: for i in 1 2 3 4 5; do echo $i; sleep 1; done' >| $B/b.out 2>&1 & )
for i in 1 2 3 4 5 6 7; do actor $S; sleep 1; done
sleep 5; actor $S; sed -n '1,40p' $B/b.out           # không dùng cat: máy này alias cat=bat (có pager)
kagent agent session list
```

Mong đợi (nhận định 2): trong lúc lượt chạy: `ACTOR_STATE_RUNNING kagent/kagent-default-… version=…`; sau lượt: `ACTOR_STATE_SUSPENDED <none>` với `version` cao hơn; Session vẫn `READY`. Lệnh đầu dùng nháy đơn để `$i` không bị shell của bạn thay trước khi gửi.

### C — Resume khôi phục gì

```bash
noi $S 'Run with bash: echo ben > /data/workspace/ben.txt; echo tam > /tmp/tam.txt; (echo goc > /root/goc.txt) 2>&1; cat /proc/uptime; ls /data'
sleep 5; actor $S
noi $S 'Run with bash: cat /data/workspace/ben.txt /tmp/tam.txt /root/goc.txt 2>&1; cat /proc/uptime'
```

Mong đợi (nhận định 3): lượt 2 in `ben` nhưng `/tmp/tam.txt` báo `No such file` và `/root/goc.txt` báo `Permission denied` (uid 65532 không ghi/đọc được `/root`, nên file đó vốn không được tạo); số đầu của `/proc/uptime` ở lượt 2 **nhỏ** (vài giây) — container khởi động lại, chỉ `/data` được giữ.

### D — Độ trễ restore và checkpoint

```bash
t=$(ms); for i in $(seq 20); do noi $S "Reply with just: OK $i" >/dev/null; done; echo "20 luot: trung binh $(( ($(ms) - t) / 20 )) ms/luot (phia client)"
chu_ky $S
```

Mong đợi (nhận định 4): `restore (ms): n=≥23 p50=… p95=…` và `checkpoint (ms): …` — ghi vào bảng Số đo. Lúc soạn, log cũ cho restore 129–305 ms, checkpoint ~45 ms; thời gian mỗi lượt phía client (gồm cả gọi Gemini) sẽ lớn hơn nhiều.

### E — Checkpoint

```bash
noi_j $S "Remember the code ALPHA-7. Reply with just: OK"; T1=$(cat $B/task); echo "T1=$T1"
sleep 3; ck $S $T1 | tee $B/ck.json
CK=$(jq -r '.checkpoint.id' $B/ck.json); echo "CK=$CK"
ck_list $S
tags
noi_j $S "Now remember the number 99. Reply with just: OK"
ck $S $T1
```

Mong đợi (nhận định 5, 6):

- `ck` lần 1: `"state": "CHECKPOINT_STATE_READY"`. Nếu lỗi `snapshot for the expected task is not ready` → chạy lại đúng lệnh `ck $S $T1 | tee $B/ck.json`
- `tags`: có Tag `checkpoint-<CK>`
- `ck` lần 2 với `T1` cũ (Session đã đi tiếp): lỗi `conversation advanced beyond the expected task`

### F — Fork

```bash
fork_s $CK | tee $B/fork.json; F=$(jq -r '.session.id' $B/fork.json); echo "F=$F"
noi $F "What code did I ask you to remember, and what number? Answer briefly."
noi $S "What code did I ask you to remember, and what number? Answer briefly."
noi $F 'Run with bash: cat /data/workspace/ben.txt 2>&1; ls /data/workspace'
noi $F "Remember the colour GREEN. Reply with just: OK"
noi $S "What colour did I ask you to remember?"
```

Mong đợi (nhận định 7, 8):

- `fork.json`: Session mới, `contextId` = ID của chính nó, `name` lấy theo checkpoint
- Fork biết `ALPHA-7` nhưng **không** biết `99`; Session gốc biết cả hai
- Ghi lại fork có `ben.txt` không (nhận định 8)
- Session gốc không biết `GREEN` — hai nhánh độc lập

### G — Xoá checkpoint

```bash
del $F
ck_del $CK
ck_list $S
tags
del $S
```

Mong đợi (nhận định 6): `ck_list` trống; Tag `checkpoint-<CK>` biến mất.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), model `gemini-3.1-flash-lite` — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log).

| Bước | Thấy gì (vòng 2) | Khớp mong đợi? |
|---|---|:---:|
| A | Session mới, Actor `SUSPENDED <none>` | ✅ |
| B | `RUNNING` trong lượt, `SUSPENDED` sau lượt, version tăng | ✅ |
| C | `ben` còn; `/tmp/tam.txt` `No such file`; `/root/goc.txt` `Permission denied` (uid 65532) | ✅ (Mong đợi đã sửa) |
| D | restore p50 170 / p95 184 ms; checkpoint p50 55 / p95 62 ms; một lượt phía client trung bình 9,4 s | ✅ |
| E | checkpoint `READY`, Tag `checkpoint-…`; checkpoint task cũ → `conversation advanced` | ✅ |
| F | fork biết `ALPHA-7`, không biết `99`, có `ben.txt`; nhánh gốc không biết `GREEN` | ✅ |
| G | xoá checkpoint → hết trong danh sách và hết Tag | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| trước vòng 1 | B | `cat $B/b.out` — máy này `cat`=`bat` có pager | alias của shell | `sed -n '1,40p'` | hướng dẫn |
| vòng 1 | C | `/root/goc.txt` báo `Permission denied`, README ghi `No such file` | sandbox chạy uid 65532, không ghi được `/root` | sửa Mong đợi | hướng dẫn (mong đợi) |
| vòng 1 | E | lượt ghi nhớ `ALPHA-7` (`noi_j`) `FAILED` sau 106 s, checkpoint đặt vào lượt hỏng | Google chậm/quá tải; `noi_j` không gửi lại | `noi_j` gửi lại khi lượt không `COMPLETED` (tối đa 4 lần) | hướng dẫn |
| vòng 2 | — | không gặp lỗi (một lượt 429/503 được tự hỏi lại) | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Suspend/resume ở mọi ranh giới lượt, restore ~170 ms p50, checkpoint ~55 ms — rất nhỏ so với thời gian model (vài giây)
- Checkpoint + fork chạy đúng, fork mang theo cả volume `/data`; Session không giữ Worker khi nhàn rỗi

**Nhược điểm / giới hạn**

- Mọi thứ ngoài `/data` (tiến trình, `/tmp`, rootfs) mất sau mỗi lượt — tool cần trạng thái phải ghi vào `/data`
- Checkpoint chỉ đặt được ở task đầu hiện tại; docs không có số liệu độ trễ chính thức

**Tradeoff**

- Suspend ở mọi ranh giới lượt: Session nhàn rỗi không tốn tài nguyên, nhưng lượt nào cũng trả thêm thời gian restore
- Snapshot `Data`: rẻ, nhưng mọi thứ ngoài `/data` (tiến trình nền, file tạm, cache) mất sau mỗi lượt

**Nên dùng khi / Không nên dùng khi**

- Nên: nhiều Session nhàn rỗi dùng chung ít Worker; thử nghiệm nhánh hội thoại bằng fork
- Không nên: agent giữ tiến trình nền giữa các lượt (bị dừng khi suspend)

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 4 | 4 | 4 | 5 | 4 | 4 | — | 5 | — |

- T1 = 4: 8/8 nhận định khớp; fork mang theo volume (docs không nói)
- T2 = 4: mỗi Session một sandbox, trạng thái tách giữa nhánh
- T3 = 4: checkpoint/fork/xoá qua API, Tag nhìn thấy được
- T4 = 5: restore ~170 ms, checkpoint ~55 ms
- T5 = 4: checkpoint + fork qua gRPC và MCP
- T6 = 4: dùng qua API rõ ràng; cần hiểu chỉ `/data` được giữ
- T8 = 5: Session nhàn rỗi không giữ Worker

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Restore p50 / p95 | `chu_ky` ở bước D | 24 + 25 | 160 / 184 ms · 170 / 184 ms | 1 Worker, gVisor, Talos homelab |
| Checkpoint (suspend) p50 / p95 | `chu_ky` ở bước D | 24 + 25 | 51 / 60 ms · 55 / 62 ms | |
| Thời gian một lượt phía client | bước D | 20 × 2 | trung bình 5,3 s · 9,4 s (gồm model, có lượt 429/503) | `gemini-3.1-flash-lite` |

## Rút ra

- Cập nhật ma trận (RT-01, RT-02, RT-03), `danh-gia/ket-luan.md` (số đo độ trễ), docs nội bộ về giới hạn của snapshot `Data`

## Câu hỏi mở

- Resume lên Worker khác: WorkerPool `kagent-default` hiện chỉ có 1 Worker nên không quan sát được (xem lab 35)

## Dọn dẹp

```bash
kagent agent session list          # còn Session nào thì: del <ID>
kubectl delete -f $M/01-agent.yaml --ignore-not-found
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
