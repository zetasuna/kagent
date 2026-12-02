# 07 — Runtime: suspend và resume, checkpoint, fork, Worker

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Số đo lấy từ lab 30, 33, 35 trên homelab (2 node worker ~3 CPU / 3 GB).

**Đọc xong chương này bạn trả lời được**

1. Snapshot có mấy loại, nằm ở đâu, giữ được gì.
2. Một Actor resume mất bao lâu, ở Worker nào, và vì sao nó hay quay về node cũ.
3. Checkpoint và fork dùng để làm gì, giới hạn ra sao.
4. Cần bao nhiêu Worker; thiếu Worker thì người dùng thấy gì.
5. Worker sập khi đang có lượt chạy thì sao, gỡ thế nào.
6. Sandbox class `gvisor` và `microvm` khác gì, homelab chạy được kiểu nào.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md#actor) (Actor, vòng đời), [chương 02](02-kien-truc.md) (thành phần Agent Substrate), [nhập môn 5](nhap-mon/05-luu-tru-can-ban.md#snapshot) (snapshot, object storage).

> **Nói đơn giản.** Đây là chương về **cách Agent Substrate quản lý Actor**. Mỗi Session có một Actor riêng (hình dung: phòng riêng có khoá) nhưng **không giữ Actor suốt ngày**: hết mỗi lượt, thư mục `/data` được lưu thành snapshot vào object storage và Actor được **suspend** (trả phòng); tin nhắn sau tới thì Actor được **resume** (thường trong 0,2 giây). Chương này đo cái giá thật của việc đó, giải thích Actor được resume ở đâu, và chuyện gì xảy ra khi Worker thiếu hoặc sập.

---

<a id="snapshot"></a>

## 1. Ba loại snapshot

> **Nói đơn giản.** Có **golden snapshot** (hình dung: phòng mẫu) — chụp một lần cho mỗi revision, mọi Actor mới bắt đầu từ đó; có **snapshot gần nhất** của từng Actor — chụp `/data` mỗi lần suspend; và **checkpoint cục bộ** — bản sao để ở cache của node nơi Actor vừa chạy, để resume nhanh ngay tại chỗ. Khi bạn tạo **checkpoint**, snapshot gần nhất được **gắn Tag** để không bị dọn.

```mermaid
flowchart LR
    AT["ActorTemplate — khuôn phòng<br>(một revision)"] -->|"chụp một lần khi tạo"| G[("Golden snapshot<br>trong object storage")]
    G -->|"mọi Actor mới bắt đầu từ đây"| A["Actor session-…"]
    A -->|"mỗi lần suspend"| L[("Snapshot gần nhất của Actor<br>trong object storage")]
    A -->|"mỗi lần suspend"| C["Checkpoint cục bộ<br>/var/lib/ate trên node"]
    L -->|"checkpoint của kagent gắn Tag"| T[("Snapshot được Tag giữ<br>không bị dọn")]
```

| Loại | Của ai | Khi nào ghi | Dùng để |
|---|---|---|---|
| Golden snapshot | một ActorTemplate | một lần, lúc tạo ActorTemplate (khởi động tạm chương trình rồi chụp) | Actor mới khởi động nhanh; Agent chỉ `Ready` khi có nó |
| Snapshot gần nhất | một Actor | mỗi lần Actor suspend | Actor resume tiếp tục từ đó; bản cũ bị dọn khi có bản mới |
| Checkpoint cục bộ | một Actor, trên node | mỗi lần suspend | resume nhanh trên cùng node (`kind: local`) |
| Snapshot có Tag | một Actor | khi bạn tạo checkpoint | giữ lại một thời điểm để fork |

Snapshot nằm trong object storage theo đường dẫn `s3://ate-snapshots/kagent/atespaces/<atespace>/actors/<actor-uid>/snapshots/<snapshot-uid>` — `<actor-uid>` là `metadata.uid` của Actor, không phải mã Session. Harness chọn nơi lưu bằng `substrate.snapshotPolicy.location`.

### Snapshot giữ gì: phạm vi `Data`

> **Nói đơn giản.** Snapshot **chỉ chụp thư mục `/data`** (hình dung: ngăn kéo cất đồ) — không chụp chương trình đang chạy, không chụp file ở ngoài `/data`. Resume Actor = chạy container mới từ image rồi khôi phục `/data`.

kagent đặt mọi ActorTemplate ở phạm vi **`Data`**: chỉ giữ ổ bền `/data`; bộ nhớ RAM của chương trình và mọi thay đổi khác trên ổ đĩa bị bỏ. Harness `kagent` cất lịch sử hội thoại ở `/data/sessions.db` nên Session nối tiếp được.

> **Docs nói khác:** release notes 1.0 viết snapshot "ghi bộ nhớ và filesystem của Actor"; trang suspend-and-resume nói kagent dùng phạm vi `Data`. Thực tế là `Data`. Trang BYO còn nói snapshot giữ "toàn bộ trạng thái Actor" — agent BYO cũng chỉ giữ được `/data` ([chương 09](09-harness-khac-va-byo.md)).

**Bằng chứng:** ✅ lab 35 — đường dẫn snapshot, `<actor-uid>` khác mã Session; ✅ lab 30 — file trong `/data` còn, `/tmp` mất, `/proc/uptime` về gần 0; ✅ lab 32 — BYO chỉ giữ `/data`. 📄 — bảng bốn loại snapshot theo docs.

**Kiểm chứng:** docs [`about/substrate-runtime/suspend-and-resume#what-a-snapshot-captures`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#what-a-snapshot-captures), [`#golden-and-per-actor-snapshots`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#golden-and-per-actor-snapshots) · lab [30](../labs/30-suspend-checkpoint-fork/) bước C, [35](../labs/35-workerpool-sandbox-class/) bước B.

---

<a id="ngu-thuc"></a>

## 2. Suspend và resume: cái giá thật

> **Nói đơn giản.** kagent **suspend** Actor **sau mọi lượt** (trả lời xong, hoặc dừng chờ người duyệt). Vậy mỗi tin nhắn tốn đúng một lần **resume** và một lần ghi snapshot. Đo thật: resume khoảng **0,16 giây**, ghi snapshot khoảng **0,05 giây** — rất nhỏ so với vài giây model suy nghĩ.

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant S as Agent Substrate
    participant W as Worker (toà nhà)
    U->>S: tin nhắn
    S->>W: resume Actor (p50 160–170 ms)
    W->>W: chạy lượt (model, tool — thường vài giây)
    W->>S: hết lượt
    S->>S: ghi snapshot `/data`, suspend Actor (p50 51–55 ms)
    Note over W: Session vẫn READY, Actor SUSPENDED, không giữ chỗ trong Worker
```

**p50** là **trung vị** — một nửa số lần nhanh hơn con số này; **p95** là mức mà 95 % số lần nhanh hơn. Số đo trên homelab (đọc từ log của Worker, mỗi vòng ít nhất 24 lượt):

| Việc | p50 | p95 |
|---|---|---|
| Resume Actor | 160–170 ms | 184 ms |
| Ghi snapshot `/data` khi suspend | 51–55 ms | 60–62 ms |
| Cả một lượt phía người dùng (có gọi model) | trung bình 9,4 s | — |

Phần runtime nhỏ hơn hẳn thời gian của model. Docs từng ghi mục tiêu "100 ms ở p95" rồi gỡ đi vì chưa phải số đo đã được duyệt — không có con số chính thức nào.

Actor đi qua các trạng thái `SUSPENDED → RESUMING → RUNNING → SUSPENDING → SUSPENDED`; Session nhìn từ phía người dùng luôn là `READY`.

**Bằng chứng:** ✅ lab 30 — số đo từ log `Actor restoring → Actor restored` và `checkpointing → checkpointed` của Worker, ≥ 24 lượt mỗi vòng; trong lượt `RUNNING kagent/kagent-default-…`, sau lượt `SUSPENDED <none>`, version tăng. 📄 — mục tiêu 100 ms đã bị gỡ khỏi docs.

**Kiểm chứng:** docs [`about/substrate-runtime/suspend-and-resume#suspension-between-turns`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#suspension-between-turns), [`#resuming-on-demand`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#resuming-on-demand) · lab [30](../labs/30-suspend-checkpoint-fork/) bước A, B, D.

---

<a id="thuc-o-dau"></a>

## 3. Actor được resume ở đâu

> **Nói đơn giản.** Docs nói Actor được resume ở **bất kỳ Worker nào còn chỗ**. Thực tế đo được: Actor **gần như luôn quay về node cũ** — vì **checkpoint cục bộ** của `/data` nằm ở cache của node đó, resume tại chỗ nhanh nhất. Chỉ khi node cũ không nhận nữa, Actor mới sang node khác và lấy snapshot từ object storage.

### Docs nói gì

Agent Substrate lọc các Worker còn chỗ (còn slot, còn CPU/RAM theo giới hạn của ActorTemplate), **bốc ngẫu nhiên hai Worker và chọn Worker nhẹ tải hơn**. Tải của một Worker là giá trị lớn hơn giữa tỉ lệ slot đã dùng và tỉ lệ CPU/RAM đã hứa cho các Actor.

### Thực tế đo được

```mermaid
flowchart TB
    M["Tin nhắn mới"] --> Q{"Node đang giữ checkpoint cục bộ<br>của Actor còn Worker nhận?"}
    Q -->|"có"| L["Resume trên node đó<br>kind local — 0,15–0,21 s"]
    Q -->|"không (node bị cordon, mất)"| D["Resume ở node khác từ object storage<br>kind latest"]
    D --> I{"Node mới có sẵn<br>image của Worker?"}
    I -->|"có"| F["0,21–0,27 s"]
    I -->|"không"| S["7,1 s — trong đó 6,6 s giải nén image"]
```

- WorkerPool có 2 Worker ở 2 node: 11 lượt liền **đều** chạy ở Worker cũ, Worker mới không nhận lượt nào. Log atelet ghi `ate.snapshot.kind: local` cho mọi lần resume.
- Xoá Pod Worker đang giữ Actor (không cordon): Actor **chờ Pod thay thế trên cùng node** (12 s) rồi resume ở đó, không sang Worker rảnh ở node kia — vì checkpoint cục bộ nằm ở `/var/lib/ate` của node, sống qua việc thay Pod.
- **Cordon** node (treo biển "không nhận thêm" — Kubernetes không đặt Pod mới lên node đó) rồi xoá Worker: Actor resume ở node kia từ snapshot trong object storage (`kind: latest`). Node đã từng chạy image của Worker: 0,21–0,27 s. Node chưa có image: 7,08 s, trong đó `oci_unpack` (giải nén image) 6,64 s (`Image cache miss`); bản thân snapshot tải về chỉ mất ~10 ms vì `/data` nhỏ.

Hệ quả vận hành:

- **Thêm Worker không tự san tải cho Session cũ** — chúng tiếp tục về node có checkpoint cục bộ.
- **Bảo trì node:** cordon trước, rồi mới xoá Worker — Actor sẽ chuyển sang node khác; lượt đầu ở node mới có thể chậm vài giây nếu node chưa có image.

Xem Actor được resume ở đâu: log atelet có dòng `Restore timing breakdown` kèm `ate.snapshot.kind` (`local`/`latest`) và thời gian từng pha (`download`, `oci_unpack`, `worker_restore`, `total`). Lab 35 có hàm `restore <sid>` in các dòng này.

**Bằng chứng:** ✅ lab 35 — 11 lượt ở Worker cũ, `kind: local`; chờ Pod thay thế 12 s; sang node khác 0,21–0,27 s hoặc 7,08 s (`oci_unpack` 6,64 s), tải snapshot ~10 ms. 📄 — thuật toán "bốc hai chọn một" và docs nói "không nhất thiết Worker cũ".

**Kiểm chứng:** docs [`about/architecture/agent-substrate#actor-placement`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md#actor-placement) · lab [35](../labs/35-workerpool-sandbox-class/) bước C.

---

<a id="checkpoint-fork"></a>

## 4. Checkpoint và fork

> **Nói đơn giản.** Giống **lưu game**: đang điều tra sự cố được nửa đường, tới một chỗ đáng giữ, bạn tạo **checkpoint** (điểm lưu). Sau đó bạn có thể **fork** (tách nhánh) — mở một Session thứ hai bắt đầu đúng từ checkpoint đó và thử hướng khác — trong khi Session gốc vẫn đi tiếp độc lập. Hai nhánh không thấy nhau.

```mermaid
flowchart LR
    T1["lượt 1<br>ghi ALPHA-7"] --> T2["lượt 2"] --> CK(["checkpoint<br>Tag checkpoint-…"])
    CK --> T3["lượt 3 — Session gốc<br>ghi 99"]
    CK -->|"ForkSession"| F1["Session fork<br>mã và context riêng<br>biết ALPHA-7, không biết 99"]
    F1 --> F2["lượt tiếp theo của nhánh<br>ghi GREEN"]
    T3 -.-x F2
```

### Dùng qua API

Hai lệnh dưới **tạo** checkpoint và Session fork thật (cần port-forward tới cổng 8083):

```bash
# Tạo checkpoint: phải chỉ đúng task vừa xong (expectedHeadTaskId)
grpcurl -plaintext -d '{"sessionId": "<sid>", "expectedHeadTaskId": "<task-id>", "requestId": "<uuid>"}' \
  localhost:8083 kagent.api.v1.CheckpointService/CreateCheckpoint
# Fork từ checkpoint
grpcurl -plaintext -d '{"checkpointId": "<checkpoint-id>", "requestId": "<uuid>"}' \
  localhost:8083 kagent.api.v1.CheckpointService/ForkSession
# Liệt kê / xoá: ListCheckpoints, DeleteCheckpoint
```

### Cơ chế và giới hạn

- Checkpoint gắn một **Tag** (nhãn giữ lại) `checkpoint-<id>` vào snapshot gần nhất, để Agent Substrate không dọn nó; xoá checkpoint thì gỡ Tag.
- Chỉ tạo được ở **ranh giới lượt** và phải đúng task vừa xong: chỉ vào task cũ sau khi Session đã đi tiếp → `conversation advanced beyond the expected task` (`KAGENT_CHECKPOINT_CONVERSATION_ADVANCED`). Trạng thái tốt là `CHECKPOINT_STATE_READY`.
- Session fork có mã và `contextId` riêng, tên theo checkpoint; hai nhánh không thấy nhau (nhánh biết `ALPHA-7`, không biết `99`; Session gốc không biết `GREEN`).
- Session fork mang theo **cả `/data`** tại thời điểm checkpoint (fork đọc được `/data/workspace/ben.txt`) — docs chỉ nói fork "phát lại hội thoại", không nhắc file.
- Ngay sau một lượt, snapshot của lượt đó có thể chưa ghi xong → `snapshot for the expected task is not ready`; thử lại sau khoảng 1 giây (cùng `requestId`, gọi lặp an toàn).
- Còn Session fork từ một checkpoint thì checkpoint đó **không xoá được** — kagent báo `Checkpoint not found` (sai bản chất, checkpoint vẫn còn). Xoá các Session fork trước.
- Cùng thao tác có qua MCP (`create_session_checkpoint`, `list_session_checkpoints`, `fork_session`, `delete_session_checkpoint`); CLI không có lệnh. Giao diện web gọi checkpoint là **Snapshot**.

**Bằng chứng:** ✅ lab 30 — Tag `checkpoint-<id>`; lỗi khi chỉ task cũ; `CHECKPOINT_STATE_READY`; hai nhánh độc lập (`ALPHA-7`/`99`/`GREEN`); nhánh đọc được `/data/workspace/ben.txt`. ✅ lab 43 — qua MCP: `request_id` chống tạo trùng; fork nhận lại đủ transcript tới lượt đã ghim; `not ready` ngay sau lượt; xoá checkpoint khi còn fork → `Checkpoint not found`. 📄 — tên "Snapshot" trên giao diện web.

**Kiểm chứng:** docs [`about/substrate-runtime/suspend-and-resume#checkpoints`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#checkpoints), [`examples/agent-substrate`](../upstream/1.0.1/docs/examples/agent-substrate.md) · lab [30](../labs/30-suspend-checkpoint-fork/) bước E–G.

---

<a id="worker"></a>

## 5. Worker và WorkerPool

> **Nói đơn giản.** **Worker** (hình dung: toà nhà dựng sẵn) là Pod chứa nhiều Actor cùng lúc; **WorkerPool** (khu nhà) là resource ghi "giữ bao nhiêu Worker, Worker kiểu gì". Worker luôn dựng sẵn để Actor không phải chờ Pod mới. Trên giấy, mỗi Worker nhận tới 1000 Actor; thực tế mỗi Actor **đang chạy** giữ 1 CPU và 1 GiB RAM, nên máy 3 CPU chỉ chạy được **2 Actor cùng lúc** — Actor đang suspend thì không tính.

### Cụ thể hơn

WorkerPool là CRD `ate.dev/v1`, theo namespace, khai giữ bao nhiêu Worker và Worker dùng sandbox class nào. Bạn không tạo Worker trực tiếp; WorkerPool sinh ra một Deployment (bản cài: `kagent-default`) và Agent Substrate giữ Worker luôn sẵn.

```yaml
# WorkerPool mặc định của bản cài (đọc từ cluster)
apiVersion: ate.dev/v1
kind: WorkerPool
metadata:
  name: kagent-default
  namespace: kagent
spec:
  replicas: 1                        # số Worker
  workerImage: ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.0
  sandboxClasses:
    - name: gvisor                   # sandbox class
      configRef:
        name: gvisor-default         # SandboxConfig cấp cluster
  template:
    serviceAccountName: kagent-default
```

### Sức chứa: 1000 là trần, CPU/RAM mới là giới hạn thật

```mermaid
flowchart TB
    subgraph N["Node worker ~2,95 CPU / 2,9 GB"]
        subgraph W["Worker — báo sức chứa: 1000 Actor, 2950m CPU, RAM node − 64 MiB"]
            A1["Actor 1 đang chạy<br>giữ 1 CPU / 1Gi"]
            A2["Actor 2 đang chạy<br>giữ 1 CPU / 1Gi"]
            A3["Actor 3: không còn chỗ<br>kẹt CREATING"]
            Z["Hàng trăm Actor đang suspend<br>không giữ gì"]
        end
    end
```

- Mỗi Worker khai nhận tối đa **1000 Actor** — con số gắn với bản build của Worker, không chỉnh được trên WorkerPool.
- Mỗi ActorTemplate của kagent ghi giới hạn **1 CPU / 1Gi** cho một Actor (giá trị Helm `config.runtimeDefaults.cpu`, `.memory`), nên Agent Substrate kiểm cả CPU/RAM khi xếp Actor.
- Pod Worker **không đặt request/limit** (mức tài nguyên Pod xin và giới hạn — `resources: {}`), nên Worker báo cả node là của mình: `cpuMillicores` = phần CPU dành cho Pod của node (allocatable, 2950), `memoryBytes` = allocatable trừ đúng 64 MiB. Kubernetes vì thế không ngăn được việc xếp quá nhiều Worker lên một node; áp lực lộ ra dưới dạng **eviction** (Kubernetes đuổi Pod khỏi node thiếu tài nguyên) thay vì lỗi xếp lịch.
- Trên node homelab, một Worker chỉ **chạy** được **2** Actor cùng lúc; Sandbox thứ ba báo `Sandbox operation failed` rồi kẹt `RUNTIME_STATE_CREATING`. Actor đang suspend không tính.

> **Docs nói khác:** trang `operations/tune-agent-substrate` nói ActorTemplate do kagent biên dịch **không** ghi CPU/RAM nên chỉ kiểm slot; trang kiến trúc nói **có**. Thực tế có. Bảng thuật ngữ của docs nói mỗi Worker chứa tối đa 1 Actor — sai.

### Tính số Worker

Tính theo **số lượt chạy cùng lúc**, không theo số Agent hay số Session: hàng trăm Session thỉnh thoảng mới dùng cần ít Worker hơn nhiều. Số replica (`replicas`) là thiết lập sức chứa duy nhất. Lệnh này **thay đổi** cluster:

```bash
kubectl -n kagent scale workerpools.ate.dev kagent-default --replicas=2    # hoặc Helm: substrateWorkerPool.replicas
```

Đo trên homelab: 1 → 2 Worker tới `READY=2` trong 2–12 s; 1 → 0 hết Pod trong 2 s; 0 → 1 `READY` trong 2 s (image đã có sẵn trên node). WorkerPool co giãn tay được nhưng **chưa có tự co giãn chính thức**: chart không kèm **HPA** (bộ tự co giãn số replica của Kubernetes — `kubectl get hpa -A` trống); số liệu `ate_workerpool_workers{state="at_capacity"}` có nhưng chưa được xác nhận là tín hiệu chính thức.

### Thiếu Worker thì người dùng thấy gì

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant K as kagent
    participant S as Agent Substrate
    U->>K: tin nhắn
    K->>S: chuyển tới Actor
    S->>S: không có Worker nào nhận được
    Note over S: chờ 60–71 s
    K-->>U: Error: invoke Session: input was not accepted, retry after the session becomes available
```

WorkerPool có 0 Worker: lượt hỏi chờ **60–71 s** rồi lỗi `input was not accepted; retry after the session becomes available` — không nhắc gì tới sức chứa hay WorkerPool; log controller không có dòng nào về sức chứa. Lượt bị **từ chối**, không xếp hàng — người dùng phải tự gửi lại. Có lại Worker thì Session chạy tiếp bình thường.

> **Docs nói khác:** docs tả lỗi thiếu Worker là `actor "…" request timed out`. Câu thật khác, và cũng là câu gặp khi image BYO phục vụ sai cổng — một câu lỗi cho nhiều nguyên nhân.

**Bằng chứng:** ✅ lab 35 — `capacity.actors: 1000`; `resources: {}`, `cpuMillicores` 2950, `memoryBytes` = allocatable − 64 MiB; thời gian co giãn; `kubectl get hpa -A` trống; thiếu Worker 3 lần đo 60 s, 60 s, 71 s. ✅ lab 12 — ActorTemplate có 1 CPU / 1Gi (trái trang tune). ✅ lab 33 — 2 Actor/Worker, Actor thứ ba kẹt `RUNTIME_STATE_CREATING`. ✅ lab 33, 35 — bảng thuật ngữ của docs sai. ✅ lab 32, 35 — cùng câu lỗi cho thiếu Worker và sai cổng BYO.

**Kiểm chứng:** docs [`about/architecture/agent-substrate#worker-capacity`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md#worker-capacity), [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục *Size a WorkerPool*, *Recognize an undersized pool*) · lab [12](../labs/12-agent-dau-tien/), [33](../labs/33-sandbox/), [35](../labs/35-workerpool-sandbox-class/) bước A, C, D.

---

<a id="worker-chet"></a>

## 6. Worker sập khi đang có lượt chạy

> **Nói đơn giản.** Actor **đang suspend** không mất gì khi Worker sập — `/data` đã nằm trong object storage. Actor **đang chạy lượt** dở thì bị đánh dấu **`CRASHED`** và kagent **không tự sửa**: phải có người gọi lệnh khôi phục về snapshot gần nhất. Tắt Worker **đúng cách** thì an toàn — Worker đợi các Actor chạy xong lượt rồi mới tắt.

```mermaid
stateDiagram-v2
    SUSPENDED --> RUNNING: lượt bắt đầu
    RUNNING --> SUSPENDED: lượt xong — bình thường
    RUNNING --> CRASHED: node mất, xoá Pod cưỡng bức,<br>giảm số Worker khi đang chạy
    CRASHED --> RUNNING: RevertSession — khôi phục snapshot gần nhất
    CRASHED --> [*]: Actor mất hẳn → FAILED_PRECONDITION, mở Session mới
```

- Actor **đang chạy lượt** thì `CRASHED`; Agent Substrate từ chối resume/suspend nó, kagent **không tự hồi phục**. Người có quyền sửa Session gọi `SessionService/RevertSession` để khôi phục snapshot bền gần nhất (lượt đang chạy bị đánh dấu thất bại). Actor mất hẳn thì báo `FAILED_PRECONDITION` — chỉ còn cách mở Session mới.
- Xoá Pod Worker **bình thường** (không `--force`) thì an toàn: Worker có `terminationGracePeriodSeconds: 3600` (thời gian ân hạn 1 giờ trước khi bị tắt hẳn) và đợi các lượt đang chạy làm xong.
- **Không an toàn:** node tự nâng cấp, node **spot** (máy thuê giá rẻ, có thể bị thu hồi bất cứ lúc nào) bị thu hồi, giảm số Worker khi đang phục vụ (xoá Pod mà không cho Actor suspend). Schedule đang chạy gặp chuyện này còn **kẹt `RUNNING`** ([chương 06](06-hanh-vi-agent.md#scheduled-runs)).

**Bằng chứng:** ✅ lab 28 — sau `RevertSession` Session `READY`, Actor chạy lại; phải dùng `--grace-period=0 --force` mới làm Actor hỏng được. ✅ lab 35 — grace 3600. 📄 — `FAILED_PRECONDITION` khi Actor mất hẳn, danh sách tình huống không an toàn.

**Kiểm chứng:** docs [`operations/operational-considerations`](../upstream/1.0.1/docs/operations/operational-considerations.md) (mục node operations) · lab [28](../labs/28-scheduled-runs/) bước H.

---

<a id="sandbox-class"></a>

## 7. Sandbox class: gVisor và microVM

> **Nói đơn giản.** Có hai **sandbox class** (kiểu vách ngăn) giữa các Actor. **gVisor**: các Actor dùng chung kernel của máy, nhưng mỗi Actor có một **kernel giả** đứng chắn trước kernel thật ([nhập môn 1](nhap-mon/01-may-tinh-va-container.md#cach-ly)). **microVM**: mỗi Actor là **một máy ảo nhỏ có kernel riêng** (hình dung: căn nhà nhỏ có móng riêng) — chắc hơn, nhưng máy phải hỗ trợ chạy máy ảo. Bản cài mặc định dùng gVisor.

| | `gvisor` (mặc định) | `microvm` |
|---|---|---|
| Cách cách ly | kernel giả chạy ở không gian người dùng (gVisor) xử lý system call của Actor | máy ảo nhỏ: Cloud Hypervisor + kernel và root image của Kata Containers |
| Image Worker | `ateworker-gvisor` | `ateworker-microvm` |
| Ổ bền | tối đa 1 (`/data`) | nhiều (thư mục con của một ổ chung) |
| Yêu cầu node | **user namespace** bật (Talos mặc định tắt) | **KVM** (tính năng phần cứng để chạy máy ảo) + thiết bị `ate.dev/kvm` do atelet cung cấp |
| Trên homelab | chạy (sau khi bật user namespace) | phần cứng sẵn, chưa chạy (thiếu SandboxConfig) |

Ba thứ phải **cùng sandbox class**: class của WorkerPool, image Worker và **SandboxConfig** (resource cấp cluster mô tả cấu hình sandbox). Lệch nhau thì Actor bị từ chối. Bản cài chỉ có SandboxConfig `gvisor-default` (DEFAULT `v7`).

Thử tạo WorkerPool `microvm` trên homelab:

```yaml
apiVersion: ate.dev/v1
kind: WorkerPool
metadata:
  name: lab35-microvm
  namespace: kagent
spec:
  replicas: 0
  workerImage: ghcr.io/kagent-dev/substrate/ateworker-microvm:v1.0.0
  sandboxClasses:
    - name: microvm
```

- 2 node worker có `vmx` (cờ CPU cho máy ảo), `/dev/kvm`, allocatable `ate.dev/kvm: 4096` — phần cứng sẵn cho microVM.
- WorkerPool báo `Resolved=False [DefaultConfigNotFound] no SandboxConfig of sandbox class "microvm" is annotated sandboxconfig.ate.dev/is-class-default=true`; đặt `configRef` tới tên không tồn tại → `[SandboxConfigNotFound]`; không Pod nào được tạo.
- Muốn chạy microVM thật phải tạo SandboxConfig `microvm` bằng công cụ `ate-setup` của repo Agent Substrate — chart không có. Snapshot không chuyển được giữa hai class, nên dùng WorkerPool riêng thay vì đổi class của `kagent-default`.

**Bằng chứng:** ✅ lab 10 — gVisor chạy sau khi bật user namespace; ✅ lab 35 — chỉ có `gvisor-default` (DEFAULT `v7`); `vmx`, `/dev/kvm`, `ate.dev/kvm: 4096`; hai thông báo lỗi của WorkerPool `microvm`, không Pod nào. 📄 — cấu tạo microVM, snapshot không chuyển giữa hai class.

**Kiểm chứng:** docs [`about/substrate-runtime/sandboxing`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md), [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục *Keep pools on the sandbox class that they serve*) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [35](../labs/35-workerpool-sandbox-class/) bước E.

---

<a id="quan-sat"></a>

## 8. Nhìn vào runtime

Các lệnh dưới đều **chỉ đọc**:

| Muốn biết | Lệnh |
|---|---|
| WorkerPool, Worker, sức chứa | `kubectl -n kagent get workerpools.ate.dev`; gRPC `SystemService/ListSubstrateWorkers` (cổng 8083) |
| Actor của một Session đang suspend hay chạy, ở đâu | `kubectl ate get actor --atespace kagent`; gRPC `SystemService/ListSubstrateActors` |
| ActorTemplate của một Agent | `kubectl ate get actor-template --atespace kagent` |
| Mỗi lần resume mất bao lâu, lấy snapshot từ đâu | log atelet: `Restore timing breakdown` (`ate.snapshot.kind`, `ate.actor.restore.duration.*`) |
| Mỗi lượt Actor resume/suspend | log Worker: `Actor restoring`, `Actor restored`, `Actor checkpointing`, `Actor checkpointed` |

`kubectl ate` là phần cắm thêm (plugin) của kubectl do Agent Substrate cung cấp (script của repo cài vào `~/bin`).

**Bằng chứng:** ✅ lab 30, 35 — các lệnh và dòng log trong bảng đã dùng để đo và chẩn đoán.

**Kiểm chứng:** docs [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục *Inspect the runtime*) · lab [30](../labs/30-suspend-checkpoint-fork/), [35](../labs/35-workerpool-sandbox-class/).

---

## Tóm tắt

- Ba loại snapshot: golden snapshot (mỗi ActorTemplate), gần nhất (mỗi Actor, mỗi lần suspend) và checkpoint cục bộ trên node; checkpoint của kagent gắn Tag để giữ một snapshot. Phạm vi `Data`: chỉ `/data` sống qua lần suspend.
- Resume p50 160–170 ms, ghi snapshot p50 51–55 ms — nhỏ so với model. Actor bám node có checkpoint cục bộ; chỉ khi node đó không còn Worker nhận mới sang node khác (0,2 s, hoặc 7 s nếu phải kéo image).
- Fork mở Session mới từ một checkpoint, mang theo cả `/data`; hai nhánh độc lập.
- Worker trần 1000 Actor nhưng mỗi Actor đang chạy giữ 1 CPU / 1Gi — node 3 CPU chạy 2 Actor. Thiếu Worker chỉ hiện ra là lỗi `input was not accepted` sau 60–71 s. Chưa có tự co giãn.
- Worker sập giữa lượt → Actor `CRASHED`, phải `RevertSession`. Bảo trì node: cordon trước.
- Sandbox class mặc định gVisor (cần user namespace); microVM cần SandboxConfig tạo ngoài chart.

**Đọc tiếp:** [chương 08 — Sandbox và egress](08-sandbox-va-egress.md).
