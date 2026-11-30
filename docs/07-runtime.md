# 07 — Runtime: ngủ và thức, checkpoint, fork, Worker

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Số đo lấy từ lab 30, 33, 35 trên homelab (2 node worker ~3 CPU / 3 GB).

**Đọc xong chương này bạn trả lời được**

1. Snapshot có mấy loại, nằm ở đâu, giữ được gì.
2. Một Actor thức dậy mất bao lâu, ở Worker nào, và vì sao nó hay quay về node cũ.
3. Checkpoint và fork dùng để làm gì, giới hạn ra sao.
4. Cần bao nhiêu Worker; thiếu Worker thì người dùng thấy gì.
5. Worker chết khi đang có lượt chạy thì sao, gỡ thế nào.
6. Sandbox class `gvisor` và `microvm` khác gì, homelab chạy được cái nào.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md#actor) (Actor, vòng đời), [chương 02](02-kien-truc.md) (thành phần Substrate).

---

<a id="snapshot"></a>

## 1. Ba loại snapshot

```mermaid
flowchart LR
    AT["ActorTemplate<br>(một revision)"] -->|"chụp một lần khi tạo"| G[("Golden snapshot<br>object storage")]
    G -->|"mọi Actor mới bắt đầu từ đây"| A["Actor session-…"]
    A -->|"mỗi lần ngủ"| L[("Snapshot gần nhất của Actor<br>object storage")]
    A -->|"mỗi lần ngủ"| C["Checkpoint cục bộ<br>/var/lib/ate trên node"]
    L -->|"checkpoint của kagent gắn Tag"| T[("Snapshot được Tag giữ<br>không bị thu dọn")]
```

| Loại | Của ai | Khi nào ghi | Dùng để |
|---|---|---|---|
| Golden snapshot | một ActorTemplate | một lần, lúc tạo ActorTemplate (khởi động tạm workload) | Actor mới khởi động nhanh; Agent chỉ `Ready` khi có nó |
| Snapshot gần nhất | một Actor | mỗi lần Actor ngủ | Actor thức dậy tiếp tục từ đó; bản cũ bị thu dọn khi có bản mới |
| Checkpoint cục bộ | một Actor, trên node | mỗi lần ngủ | thức dậy nhanh trên cùng node (`kind: local`) |
| Snapshot có Tag | một Actor | khi bạn tạo checkpoint | giữ lại một thời điểm để fork |

Snapshot nằm trong object storage theo đường dẫn `s3://ate-snapshots/kagent/atespaces/<atespace>/actors/<actor-uid>/snapshots/<snapshot-uid>` — `<actor-uid>` là `metadata.uid` của Actor, không phải ID Session (✅ lab 35). Harness chọn nơi lưu bằng `substrate.snapshotPolicy.location`.

### Snapshot giữ gì: scope `Data`

kagent đặt mọi ActorTemplate ở scope **`Data`**: chỉ giữ volume bền `/data`; bộ nhớ tiến trình và mọi thay đổi khác trên filesystem bị bỏ. Thức dậy = chạy container mới từ image + khôi phục `/data` (✅ lab 30: file trong `/data` còn, `/tmp` mất, `/proc/uptime` về gần 0). Engine `kagent` cất lịch sử hội thoại ở `/data/sessions.db` nên cuộc hội thoại nối tiếp được.

> **Docs nói khác:** release notes 1.0 viết snapshot "ghi bộ nhớ và filesystem của Actor"; trang suspend-and-resume nói kagent dùng scope `Data`. Thực tế là `Data` (✅ lab 30). Trang BYO còn nói snapshot giữ "toàn bộ trạng thái Actor" — agent BYO cũng chỉ giữ được `/data` (✅ lab 32, [chương 09](09-harness-khac-va-byo.md)).

**Kiểm chứng:** docs [`about/substrate-runtime/suspend-and-resume#what-a-snapshot-captures`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#what-a-snapshot-captures), [`#golden-and-per-actor-snapshots`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#golden-and-per-actor-snapshots) · lab [30](../labs/30-suspend-checkpoint-fork/) bước C, [35](../labs/35-workerpool-sandbox-class/) bước B.

---

<a id="ngu-thuc"></a>

## 2. Ngủ và thức: cái giá thật

kagent cho Actor ngủ ở **mọi** ranh giới lượt (task xong, hoặc dừng chờ người). Mỗi tin nhắn vì vậy trả đúng một lần thức:

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant S as Substrate
    participant W as Worker
    U->>S: tin nhắn
    S->>W: khôi phục Actor (p50 160–170 ms)
    W->>W: chạy lượt (model, tool — thường vài giây)
    W->>S: hết lượt
    S->>S: ghi snapshot, trả chỗ (p50 51–55 ms)
    Note over W: Session vẫn READY, Actor SUSPENDED, không giữ Worker
```

Số đo trên homelab (✅ lab 30, đo bằng log `Actor restoring → Actor restored` và `checkpointing → checkpointed` của Worker, ≥ 24 lượt mỗi vòng):

| Việc | p50 | p95 |
|---|---|---|
| Khôi phục Actor | 160–170 ms | 184 ms |
| Ghi snapshot khi ngủ | 51–55 ms | 60–62 ms |
| Cả một lượt phía client (có gọi model) | trung bình 9,4 s | — |

Phần runtime nhỏ hơn hẳn thời gian của model. Docs từng ghi mục tiêu "100 ms ở p95" rồi gỡ đi vì chưa phải số đo đã được duyệt — không có con số chính thức nào.

Actor trải qua các trạng thái `SUSPENDED → RESUMING → RUNNING → SUSPENDING → SUSPENDED`; Session đọc từ phía người dùng luôn là `READY` (✅ lab 30: trong lượt `RUNNING kagent/kagent-default-…`, sau lượt `SUSPENDED <none>`, version tăng).

**Kiểm chứng:** docs [`about/substrate-runtime/suspend-and-resume#suspension-between-turns`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#suspension-between-turns), [`#resuming-on-demand`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#resuming-on-demand) · lab [30](../labs/30-suspend-checkpoint-fork/) bước A, B, D.

---

<a id="thuc-o-dau"></a>

## 3. Actor thức dậy ở đâu

### Docs nói gì

Substrate lọc các Worker còn chỗ (còn slot, còn CPU/RAM theo giới hạn của ActorTemplate), **bốc ngẫu nhiên hai Worker và chọn cái tải nhẹ hơn**. Tải của Worker là giá trị lớn hơn giữa tỉ lệ slot đã dùng và tỉ lệ CPU/RAM đã cam kết. Docs nói Actor thức dậy "trên Worker nào còn chỗ, không nhất thiết Worker cũ".

### Thực tế đo được (✅ lab 35)

```mermaid
flowchart TB
    M["Tin nhắn mới"] --> Q{"Node đang giữ checkpoint cục bộ<br>của Actor còn có Worker nhận?"}
    Q -->|"có"| L["Thức trên node đó<br>kind local — 0,15–0,21 s"]
    Q -->|"không (node bị cordon, mất)"| D["Thức ở node khác từ object storage<br>kind latest"]
    D --> I{"Node mới có sẵn<br>image runtime?"}
    I -->|"có"| F["0,21–0,27 s"]
    I -->|"không"| S["7,1 s — trong đó 6,6 s giải nén image"]
```

- Pool có 2 Worker ở 2 node: 11 lượt liền **đều** chạy trên Worker cũ, Worker mới không nhận lượt nào. Log atelet ghi `ate.snapshot.kind: local` cho mọi lần khôi phục.
- Xoá pod Worker đang giữ Actor (không cordon): Actor **chờ pod thay thế trên cùng node** (12 s) rồi thức ở đó, không sang Worker rảnh ở node kia — vì checkpoint cục bộ nằm ở `/var/lib/ate` của node, sống qua việc thay pod.
- Cordon node rồi xoá Worker: Actor thức ở node kia từ snapshot trong object storage (`kind: latest`). Node đã từng chạy image runtime: 0,21–0,27 s. Node chưa có image: 7,08 s, trong đó `oci_unpack` 6,64 s (`Image cache miss`); bản thân snapshot tải về chỉ mất ~10 ms vì `/data` nhỏ.

Hệ quả vận hành:

- **Thêm Worker không tự san tải cho Session cũ** — chúng tiếp tục về node có checkpoint.
- **Bảo trì node:** cordon trước, rồi mới xoá Worker — Actor sẽ chuyển sang node khác; lượt đầu ở node mới có thể chậm vài giây nếu node chưa có image.

Xem nơi Actor thức dậy: log atelet có dòng `Restore timing breakdown` kèm `ate.snapshot.kind` (`local`/`latest`) và thời gian từng pha (`download`, `oci_unpack`, `worker_restore`, `total`). Lab 35 có hàm `restore <sid>` in các dòng này.

**Kiểm chứng:** docs [`about/architecture/agent-substrate#actor-placement`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md#actor-placement) · lab [35](../labs/35-workerpool-sandbox-class/) bước C.

---

<a id="checkpoint-fork"></a>

## 4. Checkpoint và fork

### Ý tưởng

Một cuộc điều tra sự cố đi được nửa đường, đến một trạng thái đáng giữ. **Checkpoint** đánh dấu thời điểm đó; **fork** mở một Session thứ hai bắt đầu từ thời điểm đó rồi đi theo hướng khác, trong khi Session gốc vẫn tiếp tục độc lập.

```mermaid
flowchart LR
    T1["lượt 1<br>ghi ALPHA-7"] --> T2["lượt 2"] --> CK(["checkpoint<br>Tag checkpoint-…"])
    CK --> T3["lượt 3 — Session gốc<br>ghi 99"]
    CK -->|"ForkSession"| F1["Session fork<br>ID và context riêng<br>biết ALPHA-7, không biết 99"]
    F1 --> F2["lượt tiếp theo của fork<br>ghi GREEN"]
    T3 -.-x F2
```

### Dùng qua API

```bash
# Tạo checkpoint: phải chỉ đúng task vừa xong (expectedHeadTaskId)
grpcurl -plaintext -d '{"sessionId": "<sid>", "expectedHeadTaskId": "<task-id>", "requestId": "<uuid>"}' \
  localhost:8083 kagent.api.v1.CheckpointService/CreateCheckpoint
# Fork từ checkpoint
grpcurl -plaintext -d '{"checkpointId": "<checkpoint-id>", "requestId": "<uuid>"}' \
  localhost:8083 kagent.api.v1.CheckpointService/ForkSession
# Liệt kê / xoá: ListCheckpoints, DeleteCheckpoint
```

### Cơ chế và giới hạn (✅ lab 30)

- Checkpoint gắn một **Tag** `checkpoint-<id>` (phạm vi atespace) vào snapshot gần nhất, để Substrate không thu dọn nó; xoá checkpoint thì gỡ Tag.
- Chỉ tạo được ở **ranh giới lượt** và phải đúng task vừa xong: chỉ task cũ sau khi hội thoại đã đi tiếp → `conversation advanced beyond the expected task` (`KAGENT_CHECKPOINT_CONVERSATION_ADVANCED`). Trạng thái tốt là `CHECKPOINT_STATE_READY`.
- Fork có ID và `contextId` riêng, tên theo checkpoint; hai nhánh không thấy nhau (fork biết `ALPHA-7`, không biết `99`; gốc không biết `GREEN`).
- Fork mang theo **cả volume `/data`** của thời điểm checkpoint (fork đọc được `/data/workspace/ben.txt`) — docs chỉ nói fork "phát lại hội thoại", không nhắc file.

**Kiểm chứng:** docs [`about/substrate-runtime/suspend-and-resume#checkpoints`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#checkpoints), [`examples/agent-substrate`](../upstream/1.0.1/docs/examples/agent-substrate.md) · lab [30](../labs/30-suspend-checkpoint-fork/) bước E–G.

---

<a id="worker"></a>

## 5. Worker và WorkerPool

### Worker là gì

**Worker** là pod dựng sẵn, chứa nhiều Actor cùng lúc. **WorkerPool** (CRD `ate.dev/v1`, theo namespace) khai báo giữ bao nhiêu Worker và Worker dùng sandbox class nào. Bạn không tạo Worker trực tiếp; WorkerPool sinh ra một Deployment (bản cài: `kagent-default`) và Substrate giữ Worker luôn sẵn để Actor không phải chờ pod mới.

```yaml
# WorkerPool mặc định của bản cài (đọc từ cluster)
apiVersion: ate.dev/v1
kind: WorkerPool
metadata:
  name: kagent-default
  namespace: kagent
spec:
  replicas: 1
  workerImage: ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.0
  sandboxClasses:
    - name: gvisor
      configRef:
        name: gvisor-default         # SandboxConfig cấp cluster
  template:
    serviceAccountName: kagent-default
```

### Sức chứa: 1000 là trần, CPU/RAM mới là giới hạn thật

```mermaid
flowchart TB
    subgraph N["Node worker ~2,95 CPU / 2,9 GB"]
        subgraph W["Worker — báo capacity: 1000 Actor, 2950m CPU, RAM node − 64 MiB"]
            A1["Actor 1 đang chạy<br>giữ 1 CPU / 1Gi"]
            A2["Actor 2 đang chạy<br>giữ 1 CPU / 1Gi"]
            A3["Actor 3: không còn chỗ<br>kẹt CREATING"]
            Z["Hàng trăm Actor đang ngủ<br>không giữ gì"]
        end
    end
```

- Mỗi Worker khai báo nhận tối đa **1000 Actor** — con số gắn với bản build Worker, không chỉnh được trên pool (✅ lab 35: `capacity.actors: 1000`).
- Mỗi ActorTemplate của kagent ghi giới hạn **1 CPU / 1Gi** cho một Actor (Helm `config.runtimeDefaults.cpu`, `.memory`), nên Substrate kiểm cả CPU/RAM khi đặt Actor (✅ lab 12).
- Pod Worker **không đặt request/limit** (`resources: {}`), nên Worker báo cả node là của mình: `cpuMillicores` = allocatable CPU của node (2950), `memoryBytes` = allocatable trừ đúng 64 MiB (✅ lab 35). Kubernetes vì thế không ngăn được việc xếp quá nhiều Worker lên một node; áp lực node lộ ra dưới dạng eviction thay vì lỗi xếp lịch.
- Trên node homelab, một Worker chỉ **chạy** được **2** Actor cùng lúc; Sandbox thứ ba báo `Sandbox operation failed` rồi kẹt `RUNTIME_STATE_CREATING` (✅ lab 33). Actor đang ngủ không tính.

> **Docs nói khác:** trang `operations/tune-agent-substrate` nói ActorTemplate do kagent biên dịch **không** ghi CPU/RAM nên chỉ kiểm slot; trang kiến trúc nói **có**. Thực tế có (✅ lab 12). Glossary của docs nói mỗi Worker chứa tối đa 1 Actor — sai (✅ lab 33, 35).

### Tính số Worker

Tính theo **số lượt chạy cùng lúc**, không theo số Agent hay Session: hàng trăm Session thỉnh thoảng mới dùng cần ít Worker hơn nhiều. Số replica là thiết lập sức chứa duy nhất:

```bash
kubectl -n kagent scale workerpools.ate.dev kagent-default --replicas=2    # hoặc Helm: substrateWorkerPool.replicas
```

Đo trên homelab (✅ lab 35): 1 → 2 Worker tới `READY=2` trong 2–12 s; 1 → 0 hết pod trong 2 s; 0 → 1 `READY` trong 2 s (image đã có sẵn trên node). WorkerPool có scale subresource nhưng **chưa có autoscaling chính thức**: chart không kèm HPA (`kubectl get hpa -A` trống), metric `ate_workerpool_workers{state="at_capacity"}` có nhưng chưa được xác nhận là tín hiệu chính thức.

### Thiếu Worker thì người dùng thấy gì

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant K as kagent
    participant S as Substrate
    U->>K: tin nhắn
    K->>S: chuyển tới Actor
    S->>S: không có Worker nào nhận được
    Note over S: chờ 60–71 s
    K-->>U: Error: invoke Session: input was not accepted, retry after the session becomes available
```

Pool 0 Worker: lượt hỏi chờ **60–71 s** rồi lỗi `input was not accepted; retry after the session becomes available` — không nhắc gì tới capacity hay WorkerPool; log controller không có dòng nào về capacity. Lượt bị **từ chối**, không xếp hàng — client phải tự gửi lại. Có lại Worker thì Session chạy tiếp bình thường (✅ lab 35, 3 lần đo: 60 s, 60 s, 71 s).

> **Docs nói khác:** docs tả lỗi thiếu Worker là `actor "…" request timed out`. Câu thật khác, và cũng là câu gặp khi image BYO phục vụ sai cổng (✅ lab 32, 35) — một câu lỗi cho nhiều nguyên nhân.

**Kiểm chứng:** docs [`about/architecture/agent-substrate#worker-capacity`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md#worker-capacity), [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục *Size a WorkerPool*, *Recognize an undersized pool*) · lab [12](../labs/12-agent-dau-tien/), [33](../labs/33-sandbox/), [35](../labs/35-workerpool-sandbox-class/) bước A, C, D.

---

<a id="worker-chet"></a>

## 6. Worker mất khi đang có lượt chạy

```mermaid
stateDiagram-v2
    SUSPENDED --> RUNNING: lượt bắt đầu
    RUNNING --> SUSPENDED: lượt xong — bình thường
    RUNNING --> CRASHED: node mất, xoá pod cưỡng bức,<br>scale-down khi đang chạy
    CRASHED --> RUNNING: RevertSession — khôi phục snapshot bền gần nhất
    CRASHED --> [*]: Actor mất hẳn → FAILED_PRECONDITION, tạo Session mới
```

- Actor **đang ngủ** không mất gì khi node chết: snapshot đã nằm trong object storage.
- Actor **đang chạy lượt** thì `CRASHED`; Substrate từ chối resume/suspend nó, kagent **không tự hồi phục**. Người có quyền sửa Session gọi `SessionService/RevertSession` để khôi phục snapshot bền gần nhất (lượt đang chạy bị đánh dấu thất bại) (✅ lab 28: sau revert Session `READY`, Actor chạy lại). Actor mất hẳn thì báo `FAILED_PRECONDITION` — chỉ còn cách tạo Session mới.
- Xoá pod Worker **bình thường** (không `--force`) thì an toàn: Worker có `terminationGracePeriodSeconds: 3600` và được drain cho các lượt đang chạy làm xong (✅ lab 35: grace 3600; lab 28 phải dùng `--grace-period=0 --force` mới làm Actor crash được).
- **Không an toàn:** node tự nâng cấp, node spot bị thu hồi, scale-down pool đang phục vụ (xoá pod mà không cho Actor ngủ). Scheduled run đang chạy gặp chuyện này còn **kẹt `RUNNING`** ([chương 06](06-hanh-vi-agent.md)).

**Kiểm chứng:** docs [`operations/operational-considerations`](../upstream/1.0.1/docs/operations/operational-considerations.md) (mục node operations) · lab [28](../labs/28-scheduled-runs/) bước H.

---

<a id="sandbox-class"></a>

## 7. Sandbox class: gVisor và microVM

| | `gvisor` (mặc định) | `microvm` |
|---|---|---|
| Cách cô lập | kernel chạy ở user-space (gVisor) xử lý system call của Actor | máy ảo nhỏ: Cloud Hypervisor + kernel và root image của Kata Containers |
| Image Worker | `ateworker-gvisor` | `ateworker-microvm` |
| Volume bền | tối đa 1 (`/data`) | nhiều (thư mục con của một filesystem chung) |
| Yêu cầu node | **user namespace** bật (Talos mặc định tắt) | KVM + device plugin `ate.dev/kvm` của atelet |
| Trên homelab | chạy (sau khi bật user namespace, ✅ lab 10) | phần cứng sẵn, chưa chạy (thiếu SandboxConfig) |

Ba thứ phải **cùng class**: class của WorkerPool, image Worker và **SandboxConfig** (tài nguyên cấp cluster). Lệch nhau thì Actor bị từ chối. Bản cài chỉ có SandboxConfig `gvisor-default` (DEFAULT `v7`) (✅ lab 35).

Thử tạo pool `microvm` trên homelab (✅ lab 35):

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

- 2 node worker có `vmx`, `/dev/kvm`, allocatable `ate.dev/kvm: 4096` — phần cứng sẵn cho microVM.
- Pool báo `Resolved=False [DefaultConfigNotFound] no SandboxConfig of sandbox class "microvm" is annotated sandboxconfig.ate.dev/is-class-default=true`; đặt `configRef` tới tên không tồn tại → `[SandboxConfigNotFound]`; không pod nào được tạo.
- Muốn chạy microVM thật phải tạo SandboxConfig `microvm` bằng công cụ `ate-setup` của repo Substrate — chart không có. Snapshot không chuyển được giữa hai class, nên nên dùng pool riêng thay vì đổi class của `kagent-default`.

**Kiểm chứng:** docs [`about/substrate-runtime/sandboxing`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md), [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục *Keep pools on the sandbox class that they serve*) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [35](../labs/35-workerpool-sandbox-class/) bước E.

---

<a id="quan-sat"></a>

## 8. Nhìn vào runtime

| Muốn biết | Lệnh |
|---|---|
| Pool, Worker, sức chứa | `kubectl -n kagent get workerpools.ate.dev`; gRPC `SystemService/ListSubstrateWorkers` (cổng 8083) |
| Actor của một Session đang ngủ hay chạy, ở đâu | `kubectl ate get actor --atespace kagent`; gRPC `SystemService/ListSubstrateActors` |
| ActorTemplate của một Agent | `kubectl ate get actor-template --atespace kagent` |
| Mỗi lần khôi phục mất bao lâu, từ đâu | log atelet: `Restore timing breakdown` (`ate.snapshot.kind`, `ate.actor.restore.duration.*`) |
| Mỗi lượt Actor thức/ngủ | log Worker: `Actor restoring`, `Actor restored`, `Actor checkpointing`, `Actor checkpointed` |

`kubectl ate` là plugin kubectl của Substrate (script của repo cài vào `~/bin`).

**Kiểm chứng:** docs [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục *Inspect the runtime*) · lab [30](../labs/30-suspend-checkpoint-fork/), [35](../labs/35-workerpool-sandbox-class/).

---

## Tóm tắt

- Ba loại snapshot: golden (mỗi ActorTemplate), gần nhất (mỗi Actor, mỗi lần ngủ) và checkpoint cục bộ trên node; checkpoint của kagent gắn Tag để giữ một snapshot. Scope `Data`: chỉ `/data` sống qua giấc ngủ.
- Thức dậy p50 160–170 ms, ngủ p50 51–55 ms — nhỏ so với model. Actor bám node có checkpoint cục bộ; chỉ khi node đó không nhận Worker mới sang node khác (0,2 s, hoặc 7 s nếu phải kéo image).
- Fork mở Session mới từ một checkpoint, mang theo cả `/data`; hai nhánh độc lập.
- Worker trần 1000 Actor nhưng mỗi Actor chạy giữ 1 CPU / 1Gi — node 3 CPU chạy 2 Actor. Thiếu Worker chỉ hiện ra là lỗi `input was not accepted` sau 60–71 s. Chưa có autoscaling.
- Worker mất giữa lượt → Actor `CRASHED`, phải `RevertSession`. Bảo trì node: cordon trước.
- Sandbox class mặc định gVisor (cần user namespace); microVM cần SandboxConfig tạo ngoài chart.

**Đọc tiếp:** [chương 08](08-sandbox-va-egress.md) — Sandbox và egress.
