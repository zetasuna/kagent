# Lab 35 — WorkerPool và sandbox class

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (4 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

## Mục tiêu

- Đọc trạng thái runtime: WorkerPool, Worker (capacity), Actor (snapshot) qua `SystemService`
- Đổi số Worker: 2 Worker → Actor bám node cũ; ép sang node khác → resume từ snapshot bền; 0 Worker → lỗi chung chung
- Vị trí snapshot trong bucket; sandbox class: node có KVM không, lỗi khi pool chọn class chưa có SandboxConfig

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `RT-04`, `RT-05`, `RT-06` · Use case: tất cả

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Bản cài tạo một pool `kagent-default`, 1 Worker, class `gvisor`; mỗi Worker nhận tối đa 1000 Actor | `operations/tune-agent-substrate` | A | ✅ pool `kagent-default` 1 Worker, class `gvisor` (`gvisor-default`, DEFAULT `v7`), `capacity.actors: 1000` |
| 2 | Pod Worker không đặt request/limit → Worker báo toàn bộ tài nguyên của node là của mình | `#set-resource-requests-on-workers` | A | ✅ `resources: {}`, `grace: 3600`; Worker báo `cpuMillicores` = allocatable CPU (2950), `memoryBytes` = allocatable − 64 MiB |
| 3 | Chưa có autoscaling chính thức, chart không kèm HPA; số replica là thiết lập capacity duy nhất | `#size-a-workerpool`, REVIEW trong `about/architecture/agent-substrate` | A | ✅ `kubectl get hpa -A` trống; WorkerPool có scale subresource |
| 4 | `snapshotUri` = `s3://…/atespaces/<atespace>/actors/<actor-uid>/snapshots/<snapshot-uid>`, `<actor-uid>` là `metadata.uid`, không phải Session ID | `#snapshot-layout-in-the-bucket` | B | ✅ `s3://ate-snapshots/kagent/atespaces/kagent/actors/<uid>/snapshots/<uid>`, `<uid>` = `metadata.uid` ≠ Session ID |
| 5 | Resume lên Worker nào còn chỗ, không nhất thiết Worker cũ | `about/substrate-runtime/suspend-and-resume` | C | ✅ có, nhưng không tự nhiên: pool 2 Worker thì mọi lượt về Worker cũ (bám node còn checkpoint cục bộ); chỉ khi node đó bị cordon + xoá Worker, Actor mới restore ở node kia từ snapshot bền (0,21–0,22 s; 7,1 s nếu node phải kéo image) |
| 6 | Pool thiếu Worker: lượt hỏi chờ rồi lỗi timeout chung chung, không nhắc tới capacity | `#recognize-an-undersized-pool` | D | ✅ chờ 60–71 s rồi `input was not accepted; retry after the session becomes available` — không nhắc capacity, khác câu `request timed out` của docs; log controller 0 dòng |
| 7 | microVM cần node có KVM và device plugin của atelet | `charts/kagent/values.yaml` (`substrateWorkerPool.sandboxClass`) | E | ✅ 2 worker: `vmx` (6 nhân), `/dev/kvm`, `ate.dev/kvm: 4096` |
| 8 | Pool chọn class không có SandboxConfig → `Resolved=False` (`DefaultConfigNotFound` / `SandboxConfigNotFound`) | `#diagnose-a-class-mismatch` | E | ✅ `DefaultConfigNotFound` → đặt `configRef` → `SandboxConfigNotFound`; 0 pod; API cho thêm `configRef` |
| 9 | Số liệu sizing trong docs chỉ minh hoạ (REVIEW ẩn) | `#set-resource-requests-on-workers` (REVIEW) | — | 📄 (không đo trong lab này) |
| 10 | **Docs mâu thuẫn**: `about/architecture/agent-substrate` nói mọi ActorTemplate có giới hạn CPU/RAM cho một Actor (`config.runtimeDefaults`, mặc định 1 CPU / 1Gi); `operations/tune-agent-substrate` nói ActorTemplate do controller biên dịch **không** ghi CPU/RAM | hai trang trên | B | ✅ xem lại: `resources.limits.cpuMillicores 1000`, `memoryBytes 1073741824` |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `operations/tune-agent-substrate`, `about/substrate-runtime/sandboxing`, `about/architecture/agent-substrate`

## Chuẩn bị

- kagent đã cài, `FAIL: 0` ở verify. Chỉ cần key Gemini. `grpcurl` (lab 14), `talosctl` (bước E).
- Bước C, D **đổi số Worker** của pool `kagent-default` (dùng chung cho mọi agent) và trả về 1 ở cuối. Bước C còn cordon tạm node worker đang giữ Session (uncordon ngay trong bước) và xoá một pod Worker. Bước D làm mọi lượt hỏi của mọi agent bị từ chối trong lúc pool có 0 Worker — chỉ làm khi không có việc khác đang chạy.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH      # grpcurl tải ở lab 14 (vô hại nếu đã cài bằng dnf)
  M=labs/35-workerpool-sandbox-class/manifests
  ms() { date +%s%3N; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  moi() { kagent agent session create --agent "$1" -o json | jq -r '.session.id'; }
  # noi $S "cau hoi": hỏi tiếp trong Session có sẵn; gặp 429/503 thì chờ 60 s rồi hỏi lại (tối đa 4 lần)
  noi() { local out i; for i in 1 2 3 4; do out=$(kagent agent invoke --session "$1" --task "$2" 2>&1); printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  sys() { grpcurl -plaintext -d "$2" localhost:8083 kagent.api.v1.SystemService/$1; }
  wp() { kubectl -n kagent get workerpools.ate.dev; }
  # theo_worker <sid>: mỗi pod Worker đã restore Actor của Session bao nhiêu lần
  theo_worker() { local p; for p in $(kubectl -n kagent get pods -l ate.dev/worker-pool=kagent-default -o name); do
    printf '%s %s: ' "$p" "$(kubectl -n kagent get $p -o jsonpath='{.spec.nodeName}')"
    kubectl -n kagent logs $p --all-containers --tail=-1 2>/dev/null | jq -cR --arg a "session-$1" 'fromjson? | objects | select(.labels["ate.actor.name"] == $a and .message == "Actor restoring")' | wc -l; done; }
  # restore <sid>: mọi lần restore Actor của Session theo atelet (mỗi node một pod): loại snapshot, tổng thời gian và thời gian
  #   giải nén image (giây)
  #   kind local = checkpoint còn trên node, latest = snapshot bền tải từ object storage
  restore() { kubectl -n ate-system logs -l app=atelet --all-containers --since=30m --tail=-1 --prefix 2>/dev/null | grep -F "session-$1" | grep -F 'Restore timing breakdown' |
    sed -E 's/^\[pod\/([^/]+)\/[^]]*\] /\1 /' | while read -r pod json; do printf '%s %s ' "$pod" "$(kubectl -n ate-system get pod $pod -o jsonpath='{.spec.nodeName}')"
    printf '%s' "$json" | jq -c '{t: .time[11:23], kind: .["ate.snapshot.kind"], total: .["ate.actor.restore.duration.total"], oci_unpack: .["ate.actor.restore.duration.oci_unpack"]}'; done; }
  # cho_ready <n>: chờ tối đa 3 phút tới khi pool có n Worker READY; cho_het_pod: chờ tới khi pool không còn pod Worker
  cho_ready() { local t=$(ms) i; for i in $(seq 1 90); do [ "$(kubectl -n kagent get workerpools.ate.dev kagent-default -o jsonpath='{.status.readyReplicas}')" = "$1" ] && break; sleep 2; done; echo "READY=$1 sau $(( ($(ms) - t) / 1000 )) s"; wp; }
  cho_het_pod() { local t=$(ms) i; for i in $(seq 1 90); do [ -z "$(kubectl -n kagent get pods -l ate.dev/worker-pool=kagent-default -o name)" ] && break; sleep 2; done; echo "het pod Worker sau $(( ($(ms) - t) / 1000 )) s"; wp; }
  ```

## Các bước

Chạy **theo thứ tự**; cuối bước D pool trở về 1 Worker.

### A — Trạng thái runtime

```bash
wp
kubectl get sandboxconfigs
sys GetSubstrateSummary '{"namespace":"kagent","atespace":"kagent"}' | jq '{workerPools: [.workerPools[].resource.value | {name: .metadata.name, workerImage: .spec.workerImage, readyReplicas: .status.readyReplicas}], actorCount, workerCount, actorStatusCounts}'
sys ListSubstrateWorkers '{"namespace":"kagent"}' | jq -c '.workers[] | {workerPod, nodeName, state: .status.state, capacity: .status.capacity}'
kubectl get nodes -o json | jq -c '.items[] | {node: .metadata.name, cpu: .status.allocatable.cpu, memory: .status.allocatable.memory}'
kubectl -n kagent get pods -l ate.dev/worker-pool=kagent-default -o json | jq -c '.items[] | {pod: .metadata.name, resources: .spec.containers[0].resources, grace: .spec.terminationGracePeriodSeconds}'
kubectl get hpa -A
```

Mong đợi (nhận định 1–3): `kagent-default` `DESIRED=1 REPLICAS=1 READY=1`, `SANDBOXCONFIG=gvisor-default`, `RESOLVED=True`; chỉ có SandboxConfig `gvisor-default`; Worker `capacity.actors: 1000`, `cpuMillicores` bằng allocatable CPU của node chứa nó, `memoryBytes` bằng allocatable bộ nhớ trừ đúng 64 MiB (vòng 1: `2984382464` = `2979972Ki` − 64 MiB); pod Worker `resources: {}`, `grace: 3600`; không có HPA nào.

### B — Actor và vị trí snapshot

```bash
kubectl apply -f $M/01-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab35-agent --timeout=300s
S=$(moi lab35-agent); noi $S "Reply with just: OK 1"; echo "S=$S"
sleep 5; sys ListSubstrateActors '{"atespace":"kagent"}' | jq -c --arg n "session-$S" '.actors[] | select(.metadata.name == $n) | {name: .metadata.name, uid: .metadata.uid, state: .status.state, snapshotUri: .status.snapshots[-1].durableSnapshot.object.snapshotUri}'
kubectl -n kagent get harnesses.api.kagent.dev kagent-default -o jsonpath='{.spec.substrate.snapshotPolicy.location}{"\n"}'
T=$(kubectl ate get actor-template --atespace kagent 2>/dev/null | awk '$2 ~ /^lab35-agent-/ {print $2; exit}'); echo "T=$T"
kubectl ate get actor-template "$T" --atespace kagent -o json 2>/dev/null | jq -c '[paths(scalars) as $p | ($p | map(tostring) | join(".")) as $k | select($k | test("cpu|memory|resources"; "i")) | {($k): getpath($p)}]'
```

Mong đợi (nhận định 4): `ACTOR_STATE_SUSPENDED`; `snapshotUri` bắt đầu bằng location của Harness (`s3://ate-snapshots/kagent/`), tiếp theo `atespaces/kagent/actors/<uid>/snapshots/…` với `<uid>` **trùng** `uid` in ra, khác Session ID `$S`. Lệnh cuối (nhận định 10): có trường CPU/RAM (kiểu `cpu: 1`, `memory: 1Gi`) → trang kiến trúc đúng; mảng rỗng `[]` → trang tune-agent-substrate đúng. Ghi nguyên văn output.

### C — Hai Worker, rồi ép Actor sang node khác

```bash
kubectl -n kagent scale workerpools.ate.dev kagent-default --replicas=2
cho_ready 2
sys ListSubstrateWorkers '{"namespace":"kagent"}' | jq -c '.workers[] | {workerPod, nodeName, state: .status.state}'
for i in $(seq 2 6); do noi $S "Reply with just: OK $i" >/dev/null; done
theo_worker $S
# Ép Actor sang node khác: cordon node đang giữ Session rồi xoá pod Worker ở đó (Session đang suspend nên không mất gì)
CU=$(theo_worker $S | awk '$NF > 0 {print $1; exit}'); NODE=$(kubectl -n kagent get $CU -o jsonpath='{.spec.nodeName}'); echo "CU=$CU NODE=$NODE"
kubectl cordon $NODE; kubectl -n kagent delete $CU --wait=false
noi $S "Reply with just: OK tren node khac"
kubectl uncordon $NODE
theo_worker $S
restore $S
```

Mong đợi (nhận định 5): `READY=2` sau 2–12 s (image Worker đã có trên node), hai Worker trên hai node worker. 5 lượt **dồn hết** vào Worker cũ (một số > 0, số kia 0): Substrate ưu tiên node còn checkpoint cục bộ của Actor (`restore`: `kind: local`, thường ~0,2 s, đôi khi tới 1 s). Lượt hỏng vì 429/503 cũng là một lần restore nên số đếm có thể lớn hơn 5. Sau cordon + xoá Worker cũ: lượt kế tiếp chạy trên node kia (`theo_worker`: một pod ở node kia > 0) và `restore` có dòng mới ở atelet của node kia với `kind: latest` (snapshot bền từ object storage): ~0,2 s nếu node đó đã có image runtime của agent (vòng 2: 0,21 s, `oci_unpack` 0,0006 s); node chưa từng chạy image đó thì thêm thời gian kéo image (thử tay 30/11: 7,1 s, `oci_unpack` 6,6 s). Chỉ xoá Worker cũ mà không cordon thì Actor chờ pod thay thế **trên cùng node** (thử tay: 12 s), không sang Worker rảnh ở node kia. Lượt này có thể chậm vì Gemini (vòng 2: 179 s — log egress ghi request `streamGenerateContent` 168 s), không phải vì restore; gặp 429/503 thì `noi` hỏi lại — restore đã xong, không ảnh hưởng kết quả.

### D — Không còn Worker

```bash
kubectl -n kagent scale workerpools.ate.dev kagent-default --replicas=0
cho_het_pod
t=$(ms); timeout 600 kagent agent invoke --session $S --task "Reply with just: OK khi khong co worker"; echo "ma thoat: $? sau $(( ($(ms) - t) / 1000 )) s"
kubectl -n kagent logs deploy/kagent-controller --since=5m | grep -i -E 'capacity|no_capacity|worker' | grep -v 'ListSubstrateWorkers' | wc -l
kubectl -n kagent scale workerpools.ate.dev kagent-default --replicas=1
cho_ready 1
noi $S "Reply with just: OK sau khi co lai worker"
restore $S | tail -1
```

Mong đợi (nhận định 6): hết pod Worker sau vài giây; lượt hỏi chờ **60–71 s** rồi lỗi `Error: invoke Session: input was not accepted; retry after the session becomes available` (`ma thoat: 1`) — không nhắc tới capacity hay WorkerPool, cũng khác câu `actor "…" request timed out` mà docs tả; log controller có `0` dòng về capacity/worker (bỏ dòng RPC `ListSubstrateWorkers` do chính lab gọi). Có lại 1 Worker: Session chạy tiếp bình thường; dòng `restore` cuối là `kind: local` nếu Worker mới nằm trên node đang giữ checkpoint, `latest` nếu khác node. (Pod Worker có `terminationGracePeriodSeconds: 3600`: nếu pod cũ ở `Terminating` lâu, đó là do đang chờ lượt chạy dở.) Chỉ scale-down khi không có lượt nào đang chạy: scale-down xoá pod mà **không** suspend Actor đang thức, các Actor đó crash (docs `operations/operational-considerations#workerpool-scale-down`). Session `$S` ở đây đang suspend nên không bị ảnh hưởng.

### E — Sandbox class

```bash
for n in 192.168.1.202 192.168.1.203; do printf '%s vmx/svm=' $n; talosctl -n $n read /proc/cpuinfo | grep -c -E '\b(vmx|svm)\b'; talosctl -n $n ls /dev/kvm | tail -1; done
kubectl get nodes -o json | jq -c '.items[] | {node: .metadata.name, kvm: .status.allocatable["ate.dev/kvm"]}'
kubectl apply -f $M/02-workerpool-microvm.yaml
sleep 10; kubectl -n kagent get workerpools.ate.dev lab35-microvm -o json | jq -c '.status.sandboxClasses[]?.conditions[]? | {type, status, reason, message}'
kubectl -n kagent patch workerpools.ate.dev lab35-microvm --type json -p '[{"op": "add", "path": "/spec/sandboxClasses/0/configRef", "value": {"name": "microvm"}}]'
sleep 10; kubectl -n kagent get workerpools.ate.dev lab35-microvm -o json | jq -c '.status.sandboxClasses[]?.conditions[]? | {type, status, reason, message}'
kubectl -n kagent get pods -l ate.dev/worker-pool=lab35-microvm --no-headers | wc -l
```

Mong đợi (nhận định 7, 8): hai worker có `vmx`, `/dev/kvm`, `kvm: "4096"` (device plugin của atelet) — phần cứng sẵn cho microVM; pool `lab35-microvm`: `Resolved=False [DefaultConfigNotFound]`, sau khi đặt `configRef`: `[SandboxConfigNotFound]`; `0` pod (replicas 0). Nếu API từ chối sửa `sandboxClasses` (docs: "names cannot change") → ghi lại. Muốn chạy microVM thật cần tạo SandboxConfig `microvm` bằng `ate-setup` của repo Substrate — ngoài phạm vi lab này.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), model `gemini-3.1-flash-lite` — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log), [vòng 3](evidence/2026-11-30-vong3.log), [vòng 4](evidence/2026-11-30-vong4.log) (không phải sửa hướng dẫn; Gemini hết quota ngày nên các câu trả lời lỗi 429).

| Bước | Thấy gì (vòng 3) | Khớp mong đợi? |
|---|---|:---:|
| A | 1 Worker `capacity` 2950m / 2984382464 B / 1000 Actor; `resources: {}`, grace 3600; không có HPA | ✅ |
| B | `ACTOR_STATE_SUSPENDED`, `snapshotUri` theo `metadata.uid`; ActorTemplate có limits 1 CPU / 1Gi | ✅ |
| C | `READY=2` sau 12 s; 10 lần restore đều ở Worker cũ (`local`); cordon + xoá → node kia, `latest` 0,22 s | ✅ |
| D | hết pod sau 2 s; lỗi `input was not accepted` sau 71 s (vòng 1, 2: 60 s); `READY=1` sau 2 s, Session chạy tiếp | ✅ (đã nới khoảng thời gian) |
| E | KVM sẵn trên 2 worker; `DefaultConfigNotFound` → `SandboxConfigNotFound`, 0 pod | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| vòng 1 | A | `memoryBytes` của Worker nhỏ hơn allocatable đúng 64 MiB, README ghi "bằng" | Worker giữ lại 64 MiB | sửa Mong đợi | hướng dẫn (mong đợi) |
| vòng 1 | C | 11 lượt đều chạy trên Worker cũ, Worker mới 0 lượt — không thấy nhận định 5 | Substrate bám node còn checkpoint cục bộ (`kind: local` trong log atelet) | thêm phép ép sang node khác (cordon + xoá pod Worker) và hàm `restore` đọc log atelet | hướng dẫn · sản phẩm (docs) |
| vòng 1 | C, D | `sleep 60` / `sleep 30` không đo được thời gian lên/xuống | — | hàm `cho_ready`, `cho_het_pod` (có giới hạn 3 phút) | hướng dẫn |
| vòng 1 | D | lỗi là `input was not accepted; retry after the session becomes available` sau 60 s, không phải `request timed out` | khác docs | sửa Mong đợi | hướng dẫn (mong đợi) · sản phẩm (docs) |
| vòng 1 | D | `grep` log controller ra dòng RPC `ListSubstrateWorkers` do chính lab gọi | bộ lọc rộng | loại dòng đó, đếm bằng `wc -l` | hướng dẫn |
| thử tay | C | xoá Worker cũ (không cordon): Actor chờ pod thay thế **trên cùng node** (12 s), không sang Worker rảnh ở node kia | checkpoint cục bộ nằm ở `/var/lib/ate` của node | cordon node trước khi xoá | hướng dẫn |
| thử tay | C | restore ở node kia mất 7,1 s | node chưa có image runtime: `oci_unpack` 6,6 s (`Image cache miss`) | ghi vào Mong đợi (node đã có image: 0,2 s) | môi trường |
| vòng 2 | C | Mong đợi ghi restore ở node kia "vài giây", đo được 0,21 s; `READY=2` sau 12 s | lần thử tay trước đó đã kéo image về node | sửa Mong đợi theo hai trường hợp; `restore` in thêm `oci_unpack` | hướng dẫn (mong đợi) |
| vòng 2 | C | lượt sau khi chuyển node mất 179 s | request `streamGenerateContent` tới Gemini mất 168 s (log egress); restore chỉ 0,21 s | không cần sửa, ghi chú trong Mong đợi | môi trường |
| vòng 3 | D | lượt bị từ chối sau 71 s (Mong đợi: 60 s) | thời gian chờ không cố định | nới thành 60–71 s | hướng dẫn (mong đợi) |
| vòng 4 | B–D | mọi lượt hỏi lỗi 429 `requests per day limit exceeded on Free Tier` (limit 500) — không có câu `OK n`; lượt thành công cuối cùng trả lời **dồn** mọi tin nhắn của các lượt hỏng (`OK 6` ×4, `OK tren node khac` ×4…) | `gemini-3.1-flash-lite` hết quota ngày; lượt hỏng vẫn để tin nhắn người dùng lại trong lịch sử Session | không sửa hướng dẫn: phần runtime vẫn khớp hết (bám node: 19 restore ở Worker cũ; sang node kia `latest` 0,27 s; lỗi sau 60 s; E) | môi trường |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Session sống qua mất Worker/node khi đang suspend; restore ở node khác từ snapshot bền ~0,2 s (node có image)
- Scale Worker nhanh (2–12 s), trạng thái runtime đọc được qua `SystemService` và log atelet (`Restore timing breakdown`)

**Nhược điểm / giới hạn**

- Thiếu Worker chỉ hiện ra là lượt bị từ chối sau 60–71 s, không nhắc capacity; không có autoscaling
- Actor bám node có checkpoint: thêm Worker không tự san tải cho Session cũ; dời Actor phải cordon node
- microVM cần SandboxConfig tạo bằng công cụ ngoài (`ate-setup`), chart không có

**Tradeoff**

- Suspend mọi lượt cho phép ít Worker phục vụ nhiều Session, nhưng thiếu Worker chỉ hiện ra dưới dạng timeout chung chung
- Không đặt request/limit: Worker "thấy" cả node, Kubernetes không chặn được việc xếp quá nhiều Worker lên một node

**Nên dùng khi / Không nên dùng khi**

- Nên: tính số Worker theo số lượt chạy đồng thời, cordon node trước khi bảo trì để dời Actor
- Không nên: kỳ vọng thêm Worker là Session cũ tự chia tải; scale-down khi đang có lượt chạy

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 3 | 3 | 4 | 3 | 3 | 3 | 3 | — |

- T1 = 3: 9/9 nhận định đo được khớp về bản chất; docs sai câu lỗi thiếu Worker và glossary "1 Actor/Worker"
- T2 = 3: Worker không có request/limit, thấy cả node
- T3 = 3: scale nhanh, Session sống qua mất Worker; nhưng thiếu Worker không báo rõ, không autoscaling
- T4 = 4: restore 0,15–0,22 s, cả khi sang node khác (node có image)
- T5 = 3: WorkerPool + SandboxConfig mở rộng được, microVM cần công cụ ngoài
- T6 = 3: phải đọc log atelet mới biết Actor ở đâu, restore từ đâu
- T7 = 3: `SystemService`, log `Restore timing breakdown` có số liệu chi tiết
- T8 = 3: Worker giữ chỗ cả node; Actor suspend không tốn gì

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian tới khi lượt hỏi lỗi lúc pool có 0 Worker | bước D | 3 | 60 s · 60 s · 71 s | Talos homelab |
| Thời gian scale 1 → 2 Worker tới `READY=2` | bước C, `cho_ready` | 3 | 2 s (thử tay) · 12 s · 12 s | image Worker đã có trên node |
| Thời gian scale 1 → 0 (hết pod) và 0 → 1 (`READY=1`) | bước D | 2 | 2 s và 2 s (cả hai vòng) | không có lượt đang chạy |
| Restore từ checkpoint cục bộ (`kind: local`) | log atelet, bước C | 20 | 0,15–0,21 s (1 lần 0,96 s) | gVisor |
| Restore ở node khác từ snapshot bền (`kind: latest`) | cordon + xoá Worker, bước C | 3 | 0,21 s · 0,22 s (node có image); 7,08 s (thử tay, node chưa có image: `oci_unpack` 6,64 s) | RustFS trong cluster |

## Rút ra

- Cập nhật ma trận (RT-04, RT-05, RT-06), `docs/troubleshooting.md` (timeout do thiếu Worker), checklist vận hành (request/limit cho Worker)

## Câu hỏi mở

- Chạy class `microvm` thật trên 2 worker có KVM (cần `ate-setup deploy sandboxconfig --sandbox-classes=microvm`)
- Snapshot không chuyển được giữa class: cần pool riêng cho microvm thay vì đổi `kagent-default`

## Dọn dẹp

```bash
kubectl -n kagent scale workerpools.ate.dev kagent-default --replicas=1      # nếu dừng giữa chừng
[ -n "$NODE" ] && kubectl uncordon $NODE                                     # nếu dừng giữa bước C
del $S
kubectl delete -f $M/02-workerpool-microvm.yaml -f $M/01-agent.yaml --ignore-not-found
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
