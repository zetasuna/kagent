# Lab 33 — Sandbox

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (4 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier) (bước H)

## Mục tiêu

- Tạo SandboxTemplate; dùng CLI `kagent sandbox`: create, exec, upload/download, process chạy nền, suspend/resume
- Kiểm giới hạn: CPU/RAM, mạng ra ngoài, kích thước file, thời gian sống
- Ai sở hữu Sandbox; cho agent dùng sandbox tools để chạy code nó viết

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `SB-01`, `SB-02`, `SB-03`, `SB-04` · Use case: UC03

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Thiếu `config.sandboxes.guestImage` thì SandboxTemplate không bao giờ Ready; chart không có giá trị mặc định | `_assets/snippets/sandbox-config-step.md` | A | ✅ script đặt `guestImage` pin digest; template của lab Ready (không thử trường hợp thiếu — xem lab 10: bản cài CLI không đặt) |
| 2 | Docs ghim guest image của bản trước (`…sandbox-guest@sha256:3548…`), khác digest của 1.0.1 | `_assets/versions/sandbox-guest-image.md` | A | ✅ bản cài dùng `…16e84a22…`, docs ghim `…35482570…` |
| 3 | API chặn image chỉ có tag và `env` lấy từ Secret | `sandboxes/templates#create-a-sandboxtemplate` | B | ✅ image chỉ có tag bị từ chối; `env` từ Secret: `strict decoding error` |
| 4 | Template `Ready [Prepared]` sau khi dựng golden snapshot; image hỏng → `ActorTemplateRetrying` kèm số lần thử | `sandboxes/templates` | B, I | ✅ `Ready=True [Prepared]` sau 19 s; image digest giả → `ActorTemplateRetrying` `golden build failed … could not pull image` |
| 5 | Lệnh bắt đầu ở `/data/workspace`; process chạy nền được, nối lại bằng `wait`, dừng bằng `kill` | `sandboxes/cli` | C | ✅ `pwd` = `/data/workspace`; env của template có; process nền chạy, `wait` nối lại, `kill` → mã 137 |
| 6 | Mặc định 1 CPU / 1 GiB, áp cho mọi Sandbox, template không đổi được | `sandboxes/about#interfaces-and-limits` | D | ✅ `nproc` = 2 (gVisor), không có file cgroup; vượt 1Gi làm **hỏng cả Sandbox** (lệnh sau treo `DeadlineExceeded`), không chỉ giết tiến trình |
| 7 | Không có mạng ra ngoài nếu template không gắn EgressPolicy (`Name or service not known`) | `sandboxes/about#network-access` | D | ✅ `Name or service not known` |
| 8 | Suspend/resume: giữ `/data`, mất file chỗ khác và mọi process; resume không kéo dài `expires_at` | `sandboxes/about#files-and-processes-across-suspension` | E | ✅ `ben` (trong `/data`) còn, `/tmp` mất, process biến mất; `EXPIRES` không đổi |
| 9 | TTL mặc định 1 giờ, tối đa 24 giờ; hết hạn thì bị xoá | `sandboxes/about#expiration` | F | ✅ `ttl` 25 giờ → `ttl must be between 1s and 24h`; Sandbox 2 phút → `RUNTIME_STATE_DELETED` |
| 10 | CLI chuyển file tối đa 64 MiB | `sandboxes/about#interfaces-and-limits` | F | ✅ 63 MiB lên được, 65 MiB → `upload requires a regular file of at most 64 MiB` |
| 11 | Sandbox thuộc về người tạo; người khác `list` không thấy, `get` báo không tìm thấy (ở `insecure` chỉ là phân vùng, không phải ranh giới bảo mật) | `sandboxes/about#ownership-and-access` | G | ✅ `khach` thấy danh sách trống, `get` → `NotFound` |
| 12 | Agent dùng sandbox tools của `kagent-api` chạy code trong Sandbox riêng; Sandbox không thuộc Session của agent | `sandboxes/agent-sandbox-tools` | H | ✅ agent chạy code trong Sandbox riêng, tự xoá hoặc giữ theo yêu cầu; Sandbox giữ lại hiện trong `list` của admin. Lượt hỏng vẫn để lại Sandbox |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `sandboxes/about`, `sandboxes/templates`, `sandboxes/cli`, `sandboxes/agent-sandbox-tools`

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh` (đã đặt `config.sandboxes.guestImage`), `FAIL: 0` ở verify. Bước H cần key Gemini.
- Worker kéo được `docker.io/library/python` (khoảng 40 MB, lần đầu mất chừng 1 phút).
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/33-sandbox/manifests
  B=.runs/lab33; mkdir -p $B
  KHACH=khach@example.com
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent trong Session mới rồi xoá Session. Gặp 429 (key free tier: 15 request/phút, agent dùng tool gọi model nhiều lần
  # mỗi lượt) hoặc 503 (Google quá tải) thì chờ 60 s (hết một cửa sổ quota) rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  tcond() { kubectl -n kagent get sandboxtemplates.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  # tao <ten> [ttl]: tạo Sandbox từ lab33-python, in ID
  tao() { kagent sandbox create lab33-python --request-id "lab33-$1-$(uuidgen | cut -c1-8)" --name "lab33-$1" ${2:+--ttl=$2} -o json | jq -er '.id | select(length > 0)'; }
  # Worker homelab chỉ chạy được 2 Actor cùng lúc (1 CPU / 1Gi mỗi Actor) và lượt hỏng vẫn để lại Sandbox do agent tạo →
  # ask_sb: như ask, nhưng xoá mọi Sandbox còn sống trước mỗi lần thử
  don_sb() { for s in $(kagent sandbox list -o json | jq -r '.sandboxes[]? | select(.state != "RUNTIME_STATE_DELETED") | .id'); do kagent sandbox delete $s >/dev/null 2>&1; done; }
  ask_sb() { local sid out i; for i in 1 2 3 4; do don_sb; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  sx() { local id=$1; shift; kagent sandbox exec "$id" -- "$@"; }     # sx <id> lenh...
  ```

## Các bước

Chạy **theo thứ tự**: C–G dùng Sandbox `$SB` và template của B.

### A — Cấu hình sandbox của bản cài

```bash
helm get values kagent -n kagent -a -o json | jq -c '.config.sandboxes'
sed -n '1,20p' upstream/1.0.1/docs/_assets/versions/sandbox-guest-image.md; echo
```

Mong đợi (nhận định 1, 2, 6): `guestImage` = `ghcr.io/kagent-dev/kagent/sandbox-guest@sha256:16e8…` (script tra theo 1.0.1), `cpu: "1"`, `memory: 1Gi`, `defaultTtl: 3600s`, `maxTtl: 86400s`; docs ghim digest khác (`…3548…`).

### B — SandboxTemplate

```bash
kubectl apply --dry-run=server -f $M/03-api-tu-choi.yaml
kubectl apply -f $M/01-template.yaml
kubectl -n kagent wait --for=condition=Ready sandboxtemplates.api.kagent.dev/lab33-python --timeout=300s; tcond lab33-python
kagent sandbox templates
```

Mong đợi (nhận định 3, 4): dry-run: `spec.workload.image in body should match '^[^[:space:]@]+@sha256:[a-f0-9]{64}$'` và `unknown field "spec.env[0].valueFrom"`; template `Ready=True [Prepared] Sandbox runtime is prepared`; CLI liệt kê `kagent lab33-python`.

### C — CLI: exec, file, process chạy nền

```bash
SB=$(tao chinh 30m); echo "SB=$SB"
kagent sandbox get $SB
sx $SB pwd
sx $SB sh -c 'python --version; echo "LAB33=$LAB33"; id'
printf 'import json\nprint(json.dumps({"tong": sum(range(101))}))\n' >| $B/tinh.py
kagent sandbox upload $SB $B/tinh.py tinh.py
sx $SB sh -c 'python tinh.py > ket-qua.json; cat ket-qua.json'
kagent sandbox download $SB ket-qua.json $B/ket-qua.json; sed -n '1,40p' $B/ket-qua.json
P=$(kagent sandbox exec $SB --wait=false -o json -- sh -c 'for i in $(seq 1 30); do echo "nhip $i"; sleep 1; done' | jq -r 'select(.event == "started").process_id'); echo "P=$P"
sleep 3; kagent sandbox process $SB $P
kagent sandbox kill $SB $P; kagent sandbox wait $SB $P
```

Mong đợi (nhận định 5): `RUNTIME_STATE_READY`/`RUNTIME_OPERATION_NONE`; `pwd` = `/data/workspace`; `LAB33=co-env-tu-template`; `{"tong": 5050}` cả trong Sandbox lẫn file tải về; process nền đang chạy, sau `kill` thì `wait` in các `nhip …` đã chạy và mã thoát khác 0.

### D — Tài nguyên và mạng

```bash
sx $SB sh -c 'nproc; cat /sys/fs/cgroup/cpu.max /sys/fs/cgroup/memory.max 2>&1; free -m 2>&1 | head -2'
sx $SB python -c 'import urllib.request; urllib.request.urlopen("https://pypi.org", timeout=10); print("CO MANG")'; echo "ma thoat: $?"
# Vượt RAM (1.5 GiB > giới hạn 1Gi) làm hỏng cả Sandbox — thử trên một Sandbox riêng để $SB còn dùng được ở các bước sau
OOM=$(tao oom 10m); sx $OOM python -c 'b = bytearray(1536 * 1024 * 1024); print("cap phat 1.5 GiB OK")'; echo "ma thoat: $?"
sleep 20; kagent sandbox get $OOM; sx $OOM echo con-song; kagent sandbox delete $OOM >/dev/null
```

Mong đợi (nhận định 6, 7): ghi lại `nproc`/giới hạn cgroup thấy được (gVisor: `nproc` = 2, không có file cgroup, không có `free`); gọi pypi lỗi (không có egress — muốn mở mạng xem lab 34). Cấp phát 1.5 GiB **không** chỉ làm tiến trình chết: lệnh báo `interrupted … rpc error` (`Unavailable` hoặc `DeadlineExceeded`), sau đó cả Sandbox hỏng — lệnh mới treo `DeadlineExceeded`, suspend/resume kẹt `Runtime operation is pending` (đã gặp 30/11 trên `$SB`; giờ thử trên Sandbox `oom` riêng rồi xoá).

### E — Suspend và resume

```bash
sx $SB sh -c 'echo ben > /data/workspace/ben.txt; echo tam > /tmp/tam.txt'
P=$(kagent sandbox exec $SB --wait=false -o json -- sleep 600 | jq -r 'select(.event == "started").process_id')
kagent sandbox get $SB | tee $B/truoc.txt
kagent sandbox suspend $SB; sleep 5; kagent sandbox get $SB
kagent sandbox resume $SB; sleep 5; kagent sandbox get $SB | tee $B/sau.txt
sx $SB sh -c 'cat /data/workspace/ben.txt /tmp/tam.txt 2>&1'
kagent sandbox process $SB $P
```

Mong đợi (nhận định 8): sau suspend `RUNTIME_STATE_SUSPENDED`; sau resume `READY`; `ben` còn, `/tmp/tam.txt` mất; process `sleep 600` không còn chạy; cột `EXPIRES` trong `truoc.txt` và `sau.txt` **giống nhau**. (Nếu `get` còn `OPERATION` khác `NONE`, chờ vài giây rồi `get` lại.)

### F — Thời gian sống và kích thước file

```bash
tao qua-24h 25h
NGAN=$(tao ngan 2m); echo "NGAN=$NGAN"; kagent sandbox get $NGAN
head -c $((63 * 1024 * 1024)) /dev/zero >| $B/63m; head -c $((65 * 1024 * 1024)) /dev/zero >| $B/65m
kagent sandbox upload $SB $B/63m 63m; echo "ma thoat 63 MiB: $?"
kagent sandbox upload $SB $B/65m 65m; echo "ma thoat 65 MiB: $?"
sleep 150; kagent sandbox get $NGAN; sx $NGAN echo con-song
```

Mong đợi (nhận định 9, 10): `--ttl 25h` bị từ chối (hoặc bị cắt về 24 giờ — ghi lại); file 63 MiB lên được, 65 MiB lỗi; sau 150 s Sandbox `NGAN` đã hết hạn: `get` báo `DELETED`/không tìm thấy, `exec` bị từ chối.

### G — Ownership

```bash
kagent sandbox list
kagent sandbox list --user-id $KHACH
kagent sandbox get $SB --user-id $KHACH
```

Mong đợi (nhận định 11): admin thấy `$SB`; `khach@example.com` thấy danh sách trống và `get` báo không tìm thấy.

### H — Agent dùng sandbox tools

```bash
kagent sandbox delete $SB >/dev/null      # giải phóng chỗ: Worker homelab chỉ chạy được 2 Actor cùng lúc
kubectl apply -f $M/02-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab33-code-runner --timeout=300s
ask_sb lab33-code-runner "Write and run a Python program that prints the first 10 prime numbers."
kagent sandbox list
ask_sb lab33-code-runner "Write and run a Python program that prints the Python version. Keep the Sandbox, do not delete it."
kagent sandbox list
```

Mong đợi (nhận định 12): lần 1 in `2 3 5 7 11 13 17 19 23 29`, mã thoát `0`, và Sandbox đã bị agent xoá (`list` trống — `$SB` đã xoá ở đầu bước; Worker homelab chỉ chạy được 2 Actor — Actor của agent + Sandbox của nó; một Sandbox sót là cái mới kẹt `RUNTIME_STATE_CREATING` và agent nói không chạy được Python, nên `ask_sb` xoá Sandbox sót trước mỗi lần thử); lần 2 Sandbox của agent **còn lại** sau khi Session kết thúc, và hiện trong `list` của admin (ở `insecure` agent và CLI cùng danh tính mặc định). Xoá nó bằng `kagent sandbox delete <ID>`.

### I — Template hỏng

```bash
kubectl apply -f $M/04-template-hong.yaml
sleep 60; tcond lab33-hong
```

Mong đợi (nhận định 4): `Ready=False [ActorTemplateRetrying]`, message kiểu `golden build failed (GoldenActorCrashed), retry 1 at …`.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), model `gemini-3.1-flash-lite` — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log), [vòng 3](evidence/2026-11-30-vong3.log), [vòng 4](evidence/2026-11-30-vong4.log).

| Bước | Thấy gì (vòng 4) | Khớp mong đợi? |
|---|---|:---:|
| A | `guestImage` `…16e84a22…` ≠ docs `…35482570…` | ✅ |
| B | 2 lỗi API; template `Ready [Prepared]` | ✅ |
| C | `/data/workspace`, env, upload/download, process nền, `kill` → 137 | ✅ |
| D | `nproc` 2; không có mạng; vượt RAM trên Sandbox `oom` riêng → Sandbox đó hỏng | ✅ (đã tách riêng) |
| E | suspend/resume giữ `/data`, mất `/tmp` và process; `EXPIRES` giữ nguyên | ✅ |
| F | `ttl` > 24 giờ bị từ chối; Sandbox 2 phút hết hạn; giới hạn 64 MiB | ✅ |
| G | người khác không thấy Sandbox | ✅ |
| H | agent chạy code trong Sandbox riêng (tự xoá / giữ lại theo yêu cầu) | ✅ (vòng 4) |
| I | template image giả → `ActorTemplateRetrying` | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| trước vòng 1 | A, C | `cat <file>` in ra terminal — máy này `cat`=`bat` có pager | alias của shell | `sed -n '1,40p'` | hướng dẫn |
| vòng 1 | D → E, F | sau phép thử cấp phát 1,5 GiB, mọi lệnh trên `$SB` treo `DeadlineExceeded`, suspend/resume kẹt `Runtime operation is pending`, upload 63 MiB `ingress failed` | vượt RAM làm hỏng cả Sandbox, không chỉ giết tiến trình | chạy phép thử trên Sandbox `oom` riêng rồi xoá; ghi hành vi vào Mong đợi | hướng dẫn · sản phẩm |
| vòng 2 | H | Sandbox của agent kẹt `RUNTIME_STATE_CREATING`, agent nói không có Python | Worker hết chỗ (tính cả `$SB` và Sandbox sót từ lượt hỏng); lượt 2 hết 4 lần thử vì 429/503 | xoá `$SB` trước bước H | hướng dẫn |
| vòng 3 | H | vẫn kẹt `CREATING` | lượt hỏng (503) để lại Sandbox `READY`; thử tạo 4 Sandbox: Worker homelab chỉ chạy được **2** Actor cùng lúc | `ask_sb`: xoá Sandbox sót trước mỗi lần thử | hướng dẫn · môi trường |
| vòng 4 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Sandbox cô lập (gVisor), mặc định không có mạng; suspend/resume giữ `/data`, không kéo dài hạn dùng
- Agent dùng sandbox tools chạy code thật, giữ hoặc xoá Sandbox theo yêu cầu; giới hạn rõ (TTL ≤ 24 giờ, file ≤ 64 MiB)

**Nhược điểm / giới hạn**

- Vượt RAM làm hỏng cả Sandbox (không tự hồi phục); tài nguyên 1 CPU / 1Gi áp toàn cục
- Sandbox không thuộc vòng đời Session: lượt hỏng để lại Sandbox chiếm chỗ; Worker nhỏ chỉ chạy được vài Actor
- Docs ghim guest image của bản trước

**Tradeoff**

- CPU/RAM/TTL đặt chung cho cả bản cài: đơn giản, nhưng không có Sandbox "to" cho việc nặng
- Suspend không chờ process: rẻ, nhưng việc đang chạy dở bị cắt ngang

**Nên dùng khi / Không nên dùng khi**

- Nên: chạy code do agent sinh ra trong môi trường cô lập, không mạng (UC03)
- Không nên: tải nặng về bộ nhớ trên Worker nhỏ; để agent tạo Sandbox mà không có cơ chế dọn

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 4 | 2 | 3 | 4 | 3 | — | 3 | — |

- T1 = 3: 12/12 nhận định đúng; nhưng vượt RAM làm hỏng Sandbox, docs ghim image cũ
- T2 = 4: gVisor, không mạng mặc định, ownership theo người tạo
- T3 = 2: Sandbox hỏng/kẹt `CREATING` khó chẩn đoán, phải tự dọn Sandbox sót
- T4 = 3: Worker 3 CPU chạy 2 Actor; tạo Sandbox ~vài giây
- T5 = 4: CLI + API + sandbox tools cho agent
- T6 = 3: CLI dễ dùng; phải hiểu giới hạn tài nguyên
- T8 = 3: mỗi Sandbox giữ 1 CPU / 1Gi khi chạy

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Template tới `Ready` lần đầu (gồm kéo image) | bước B | 4 | 19,2 s (vòng 1); các vòng sau image đã có sẵn | python:3.13-slim |
| Số Actor chạy cùng lúc trên 1 Worker | tạo 4 Sandbox liên tiếp (30/11) | 1 | 2 (cái thứ 3, 4 kẹt `CREATING`) | node ~2,95 CPU / 2,9 GB |
| Agent chạy code trong Sandbox (một lượt) | bước H | 2 | 23,6 s · 30,6 s | `gemini-3.1-flash-lite` |

## Rút ra

- Cập nhật ma trận (SB-01…SB-04), UC03 (agent chạy code)

## Câu hỏi mở

- `config.runtimeDefaults.tokenPropagation.enabled`: Sandbox do agent tạo thuộc về người gọi agent (cần auth thật — lab 50)

## Dọn dẹp

```bash
for s in $(kagent sandbox list -o json | jq -r '.sandboxes[]?.id'); do kagent sandbox delete $s; done
kagent sandbox list                  # mong đợi: trống (nếu còn: kagent sandbox delete <ID>)
kagent agent session list            # còn Session nào thì: del <ID>
kubectl delete -f $M/02-agent.yaml -f $M/04-template-hong.yaml -f $M/01-template.yaml --ignore-not-found
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
