# Lab 26 — Memory dài hạn

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (1 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

## Mục tiêu

- Bật memory với embedding của Gemini (`gemini-embedding-001`) trên một Harness riêng
- Kiểm chứng agent nhớ thông tin qua nhiều Session của cùng user, và **không** nhớ sang agent khác hay user khác
- Xem dữ liệu trong bảng `kagent.memory`; liệt kê/xoá bằng `MemoryService`
- Đổi `ttlDays`: chỉ áp dụng cho Session mới

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-12`, `MD-01` · Use case: UC04

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Cần pgvector trong schema `extensions` + `config.database.vectorEnabled=true` | `agents/agent-memory#before-you-begin` | A | ✅ `vectorEnabled: true`, `vectorSchema: extensions`, `extensions.vector 0.8.7` |
| 2 | Embedding Gemini dùng được — docs không có ví dụ | mã nguồn `go/adk/pkg/embedding/embedding.go` (`case "gemini"`) | B, C | ✅ ModelConfig `gemini-embedding-001` được nhận; vector 768 chiều |
| 3 | Bật memory thêm 3 tool `save_memory`, `load_memory`, `prefetch_memory` | `#how-an-agent-uses-memory` | B | ✅ một phần: có `save_memory`, `load_memory` — **không** thấy `prefetch_memory` trong danh sách tool |
| 4 | Sửa Harness → revision mới; Session cũ không có memory | `#enable-memory` | B | ✅ mỗi lần sửa Harness → `latest` mới; Session tạo khi chưa có memory không có tool memory |
| 5 | Sự kiện ở Session 1 tới được Session 2 (transcript trống) | `#verify-that-memory-works` | C | ✅ Session mới trả lời "Fridays"; agent không memory trả "I don't know" |
| 6 | Mỗi memory một dòng: `agent_name` = `kagent/<agent>`, `user_id`, vector 768 chiều, `expires_at` = `created_at` + `ttlDays` | `#what-kagent-stored`, `#choose-an-embedding-model` | C | ✅ dòng có ngay sau lượt (agent tự gọi `save_memory`): `kagent/lab26-a`, `admin@kagent.dev`, 30 ngày, 768 chiều; `access_count` 1 → 2 sau lượt đọc |
| 7 | Memory không chia sẻ giữa agent, kể cả cùng Harness, cùng user | `#known-limitations` | D | ✅ `lab26-b` (cùng Harness, cùng user) → "I don't know" |
| 8 | Memory theo user: user khác không đọc được | `#how-an-agent-uses-memory` | D | ✅ `khach@example.com` → "I don't know"; memory của khách lưu dòng riêng |
| 9 | `MemoryService/Delete` xoá toàn bộ memory của cặp agent + user đang gọi, không đụng user khác | `#manage-memories`, `#known-limitations` | E | ✅ `kagent/lab26-a` → mất dòng của admin, còn dòng của khách |
| 10 | `agent_name` sai → lỗi im lặng | `#manage-memories` | E | ✅ `agent_name` thiếu namespace → `{"status":"deleted"}` nhưng không xoá gì |
| 11 | Đổi `ttlDays` chỉ áp dụng cho memory do Session tạo **sau** khi đổi | `#memory-lifetime` | F | ✅ Session tạo trước khi đổi → 30 ngày; Session tạo sau → 1 ngày |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/agent-memory`
- `go/adk/pkg/embedding/embedding.go` (kagent v1.0.1): provider `gemini` gọi `EmbedContent` với `OutputDimensionality: 768`, dùng biến `GOOGLE_API_KEY`

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh` (mặc định `ENABLE_MEMORY=true`: Postgres `pgvector/pgvector:pg16`, extension `vector` trong schema `extensions`, `vectorEnabled=true`), `./scripts/kagent-verify.sh` ra `FAIL: 0`.
- `grpcurl` (đã cài ở lab 14) cho bước E.
- Lab này **không** đụng `kagent-default`: memory bật trên Harness riêng `lab26-memory` (cùng WorkerPool).
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH      # grpcurl tải ở lab 14 (vô hại nếu đã cài bằng dnf)
  M=labs/26-memory/manifests
  KHACH=khach@example.com                                     # user thứ hai (auth insecure: CLI đổi danh tính bằng --user-id)
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  rev() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='desired={.status.desiredRevision} latest={.status.latestSuccessfulRevision}{"\n"}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force "${@:2}" >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # ask <agent> "<cau>" [--user-id X]: một Session mới, một lượt, rồi xoá Session. Gặp 429 (quota free tier) hoặc 503 (Google
  # quá tải) thì chờ 60 s rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json "${@:3}" | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" "${@:3}" 2>&1); del "$sid" "${@:3}"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  moi() { kagent agent session create --agent "$1" -o json "${@:2}" | jq -r '.session.id'; }
  # noi $S "cau" [--user-id X]: hỏi tiếp trong Session có sẵn; gặp 429/503 thì chờ 60 s rồi hỏi lại (tối đa 4 lần)
  noi() { local out i; for i in 1 2 3 4; do out=$(kagent agent invoke --session "$1" --task "$2" "${@:3}" 2>&1); printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  # sql "<cau lenh>": chạy trên Postgres test của script cài (user/db kagent)
  sql() { kubectl -n kagent exec -i kagent-postgres-0 -- psql -U kagent -d kagent -At -F ' | ' -c "$1"; }
  mem() { sql "select agent_name, user_id, left(content, 90), created_at::timestamp(0), expires_at - created_at, access_count, extensions.vector_dims(embedding) from kagent.memory order by created_at"; }
  # mlist <agent> [user]: MemoryService/List với danh tính user (mặc định admin@kagent.dev)
  mlist() { grpcurl -plaintext -H "x-user-id: ${2:-admin@kagent.dev}" -d '{"agent_name": "kagent/'"$1"'"}' localhost:8083 kagent.runtime.v1.MemoryService/List; }
  ```

## Các bước

Chạy **theo thứ tự**: C–F dùng agent và memory tạo ở các bước trước.

### A — Điều kiện của database

```bash
helm get values kagent -n kagent -a -o json | jq -c '.config.database | {vectorEnabled, vectorSchema}'
sql "select n.nspname || '.' || e.extname || ' ' || e.extversion from pg_extension e join pg_namespace n on n.oid = e.extnamespace"
sql "select count(*) from kagent.memory"
```

Mong đợi (nhận định 1): `{"vectorEnabled":true,"vectorSchema":"extensions"}`; có `extensions.vector 0.8.7`; bảng có `0` dòng.

### B — Bật memory trên Harness riêng

```bash
kubectl apply -f $M/01-memory.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab26-a agents.api.kagent.dev/lab26-b agents.api.kagent.dev/lab26-khong-nho --timeout=300s
cond lab26-a
ask lab26-a "List the exact names of every tool you can call, one per line, nothing else."
ask lab26-khong-nho "List the exact names of every tool you can call, one per line, nothing else."
```

Mong đợi (nhận định 2–4): 3 agent Ready (ModelConfig embedding Gemini được chấp nhận); `lab26-a` có thêm `save_memory`, `load_memory`, `prefetch_memory` (tên có thể khác chút); `lab26-khong-nho` không có.

Thử thêm (nhận định 4) — Session tạo **trước** khi Harness có memory không có tool memory:

```bash
kubectl -n kagent patch harnesses.api.kagent.dev lab26-memory --type json -p '[{"op": "remove", "path": "/spec/kagent/memory"}]'
sleep 15; rev lab26-a
S_CU=$(moi lab26-a)
kubectl apply -f $M/01-memory.yaml
sleep 15; rev lab26-a
noi $S_CU "List the exact names of every tool you can call, one per line, nothing else."
del $S_CU
```

Mong đợi: `latest` đổi sau mỗi lần sửa Harness; `S_CU` (tạo lúc chưa có memory) **không** có tool memory.

### C — Nhớ qua Session

```bash
S1=$(moi lab26-a); noi $S1 "Remember that I deploy to the staging cluster on Fridays."
mem
del $S1
sleep 10; mem
ask lab26-a "When do I deploy to staging?"
ask lab26-khong-nho "When do I deploy to staging?"
mem
```

Mong đợi (nhận định 5, 6):

- Sau lượt nhớ: có ít nhất 1 dòng — ghi lại dòng xuất hiện **ngay sau lượt** (agent gọi `save_memory`) hay **sau khi xoá Session** (tự lưu khi Session kết thúc, có tóm tắt thành nhiều dòng ngắn)
- Dòng: `kagent/lab26-a | admin@kagent.dev | …staging…Fridays… | … | 30 days | … | 768`
- Session mới của `lab26-a` trả lời **Fridays**; `lab26-khong-nho` trả lời `I don't know`
- `access_count` của dòng đó tăng sau lượt hỏi

### D — Không chia sẻ giữa agent và giữa user

```bash
ask lab26-b "When do I deploy to staging?"
ask lab26-a "When do I deploy to staging?" --user-id $KHACH
ask lab26-a "Remember that my favourite region is Singapore." --user-id $KHACH
sleep 10; mem
```

Mong đợi (nhận định 7, 8): `lab26-b` (cùng Harness, cùng user) → `I don't know`; `lab26-a` với user `khach@example.com` → `I don't know`; có thêm dòng `kagent/lab26-a | khach@example.com | …Singapore…`.

### E — Liệt kê và xoá bằng `MemoryService`

```bash
mlist lab26-a | jq -c '.memories[]? | {content, accessCount, expiresAt}'
mlist lab26-a $KHACH | jq -c '.memories[]? | {content, accessCount, expiresAt}'
grpcurl -plaintext -d '{"agent_name": "lab26-a"}' localhost:8083 kagent.runtime.v1.MemoryService/Delete
mem
grpcurl -plaintext -d '{"agent_name": "kagent/lab26-a"}' localhost:8083 kagent.runtime.v1.MemoryService/Delete
mem
ask lab26-a "When do I deploy to staging?"
```

Mong đợi (nhận định 9, 10):

- `mlist` của admin chỉ có memory về staging; của khách chỉ có Singapore
- `Delete` với `agent_name` thiếu namespace (`lab26-a`): **không lỗi**, `mem` không đổi
- `Delete` đúng tên: các dòng `kagent/lab26-a | admin@kagent.dev` biến mất; dòng của `khach@example.com` **còn**
- Session mới → `I don't know` (ghi lại nếu memory được lưu lại ngay từ chính lượt hỏi này)

### F — `ttlDays` chỉ áp dụng cho Session mới

```bash
S_30=$(moi lab26-a)
kubectl -n kagent patch harnesses.api.kagent.dev lab26-memory --type merge -p '{"spec": {"kagent": {"memory": {"ttlDays": 1}}}}'
sleep 15; rev lab26-a
S_1=$(moi lab26-a)
noi $S_30 "Remember that my on-call week is week 12."
noi $S_1 "Remember that my laptop is a ThinkPad."
del $S_30; del $S_1
sleep 10
sql "select left(content, 60), expires_at - created_at from kagent.memory where agent_name = 'kagent/lab26-a' and user_id = 'admin@kagent.dev' order by created_at"
```

Mong đợi (nhận định 11): dòng về `week 12` (Session tạo trước khi đổi) có `30 days`; dòng về `ThinkPad` có `1 day`.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), model chat `gemini-3.1-flash-lite`, embedding `gemini-embedding-001` — [evidence](evidence/2026-11-30-vong1.log).

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | `vectorEnabled`/`extensions`, `vector 0.8.7`, bảng rỗng | ✅ |
| B | 3 agent Ready sau 7 s; `lab26-a` có `save_memory`, `load_memory`; agent không memory không có; Session cũ không có tool memory | ✅ (không có `prefetch_memory`) |
| C | dòng memory có ngay sau lượt nhớ; Session mới nhớ "Fridays"; `access_count` tăng | ✅ |
| D | khác agent / khác user → "I don't know"; memory của khách lưu riêng | ✅ |
| E | `mlist` theo user; `Delete` thiếu namespace không xoá gì; đúng tên xoá đúng phần của admin | ✅ |
| F | 30 ngày vs 1 ngày theo thời điểm tạo Session | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| trước vòng 1 | Chuẩn bị | `grpcurl` không có trong `PATH` của terminal mới; `ask`/`noi` không tự hỏi lại khi 429/503 | — | thêm `export PATH`; `ask`/`noi` chờ 60 s rồi hỏi lại (giữ tham số `--user-id`) | hướng dẫn |
| vòng 1 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Memory tách theo agent + user, có hạn dùng; agent tự lưu ngay trong lượt
- Embedding Gemini chạy được dù docs không có ví dụ; quản lý được qua `MemoryService`

**Nhược điểm / giới hạn**

- Cần pgvector + `vectorEnabled` (dev DB của CLI không có)
- `Delete` với tên sai báo thành công mà không xoá; không chia sẻ được giữa agent (kể cả cùng Harness)
- Đổi `ttlDays` không áp cho Session đang mở

**Tradeoff**

- Memory gắn với Harness (mọi agent trên Harness đều có), nhưng lưu riêng theo từng Agent + user
- Chỉ xoá được cả cụm agent + user, không xoá được từng memory; nội dung memory là dữ liệu người dùng nằm trong Postgres

**Nên dùng khi / Không nên dùng khi**

- Nên: nhớ sở thích/ngữ cảnh của từng người dùng qua nhiều Session
- Không nên: làm kho tri thức dùng chung cho nhiều agent (UC04) — memory gắn với một agent

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 4 | 3 | 3 | — | 3 | 4 | — | — | — |

- T1 = 4: 10/11 nhận định khớp (không thấy `prefetch_memory`)
- T2 = 3: tách theo user; nhưng ở `insecure` ai tự khai danh tính là đọc được
- T3 = 3: xem được trong DB và qua API; `Delete` sai tên im lặng
- T5 = 3: chỉ pgvector; không chia sẻ giữa agent
- T6 = 4: bật bằng một khối trong Harness, agent tự dùng

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian từ lượt "Remember…" tới khi có dòng trong `kagent.memory` | bước C, `mem` | 1 | có ngay sau lượt (lượt 7,4 s) | Gemini |

## Rút ra

- Cập nhật ma trận (TL-12, MD-01), `docs/10-bao-mat.md` (memory chứa dữ liệu người dùng; xoá theo agent + user), UC04

## Câu hỏi mở

- Nếu đổi model embedding (vector của model khác vẫn 768 chiều), memory cũ còn tìm được không?

## Dọn dẹp

```bash
kagent agent session list; kagent agent session list --user-id $KHACH     # còn Session nào thì: del <ID> [--user-id $KHACH]
grpcurl -plaintext -d '{"agent_name": "kagent/lab26-a"}' localhost:8083 kagent.runtime.v1.MemoryService/Delete
grpcurl -plaintext -H "x-user-id: $KHACH" -d '{"agent_name": "kagent/lab26-a"}' localhost:8083 kagent.runtime.v1.MemoryService/Delete
grpcurl -plaintext -d '{"agent_name": "kagent/lab26-b"}' localhost:8083 kagent.runtime.v1.MemoryService/Delete
mem                                  # mong đợi: trống
kubectl delete -f $M/01-memory.yaml --ignore-not-found
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
