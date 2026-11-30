# Lab 20 — Built-in tools (kagent-tool-server)

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (3 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Đo bề mặt mặc định: tool server phục vụ bao nhiêu tool, với quyền gì
- Cho agent chẩn đoán một sự cố giả (pod CrashLoopBackOff) chỉ bằng tool đọc
- Thấy rủi ro của mặc định (tool ghi, `shell` với quyền cluster-admin), rồi thu hẹp từng lớp: `--read-only` → `rbac.readOnly` → `enabledTools`
- Built-in tool của runtime (`bash`, file…) chạy ở đâu, tắt được ở mức nào

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-01`, `TL-02`, `TL-03`, `TL-04`, `RT-08`, `SC-02` · Use case: UC01

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Tool server mặc định bind ClusterRole `*/*/*` (cluster-admin) | `rendered/kagent.default.yaml` | A | ✅ `kagent-tools-cluster-admin-role`; `can-i '*' '*'` = yes |
| 2 | 126 tool / 8 nhóm; 46 tool ghi (đánh dấu `*` trong docs) | `reference/tools-ecosystem` | A | ✅ 126: cilium 58, k8s 23, istio 13, kubescape 10, argo 8, helm 6, prometheus 5, `shell`/`mcp`/`datetime` 1; `--read-only` bỏ đúng 46 |
| 3 | Chọn một phần tool trong binding → agent chỉ dùng được các tool đó | CRD `AgentTemplate` (`tools[].mcp.tools`) | B | ✅ `lab20-sre` chẩn đoán bằng tool đọc, nói không có tool để xoá |
| 4 | Mặc định agent có `shell` thì đọc được Secret của mọi namespace | `reference/tools-ecosystem#utilities` | C | ✅ liệt kê được Secret của `ate-system`; xoá được deployment — không ai duyệt. `shell` không qua shell (image distroless) |
| 5 | `--read-only` bỏ các tool ghi lúc đăng ký → còn 80 tool | `reference/tools-ecosystem` | D | ✅ 80 tool; ClusterRole vẫn cluster-admin; agent trỏ tới tool đã mất vẫn `Ready=True` |
| 6 | `rbac.readOnly` đổi sang ClusterRole chỉ get/list/watch (không Secret, không CRD) — tool ghi vẫn hiện nhưng bị RBAC chặn | `reference/tools-ecosystem`, render chart | E | ✅ `kagent-tools-read-role`; `can-i`: no/no/yes; tool ghi và `get secrets` báo `exit status 1` (không kèm `Forbidden`) |
| 7 | `enabledTools` chỉ đăng ký các nhóm được chọn | `reference/tools-ecosystem` | F | ✅ `{k8s}` → 23 tool |
| 8 | Built-in tool (`bash`, `read_file`…, `ask_user`) chạy trong sandbox của agent, không có quyền Kubernetes | `examples/skills#skill-tools-and-built-in-tools` | G | ✅ 7 tool; `bash`: uid 65532, không token ServiceAccount, không `kubectl` |
| 9 | Built-in tool chỉ tắt được toàn cục (`config.runtimeDefaults.builtinTools`), không có trường trong AgentTemplate/Harness | `examples/skills`, CRD | G | ✅ không có trường; `disableBash` → **revision mới** (cấu hình runtime nằm trong revision), `bash` biến mất |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `reference/tools-ecosystem` (bảng tool, `Narrow what kagent-tool-server serves`)
- `get-started/your-first-mcp-tool`, `examples/skills#skill-tools-and-built-in-tools`

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- Lab này **đổi cấu hình Helm 3 lần** (bước D, E, F, G) và trả về ở cuối bằng `./scripts/kagent-setup.sh`.
- **Terminal 1** — để chạy suốt lab (bước G restart controller → chạy lại lệnh này):
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/20-builtin-tools/manifests
  C=oci://ghcr.io/kagent-dev/kagent/helm/kagent
  SA=system:serviceaccount:kagent:kagent-tools       # ServiceAccount của tool server
  ms() { date +%s%3N; }
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent trong Session mới rồi xoá Session. Gặp 429 (key free tier: 15 request/phút, agent dùng tool gọi model nhiều lần
  # mỗi lượt) hoặc 503 (Google quá tải) thì chờ 60 s (hết một cửa sổ quota) rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  # Số tool controller thấy trên kagent-tool-server; chờ tới khi bằng N: cho_tool N (controller dò lại theo chu kỳ — có thể
  # tới ~4–5 phút; CRD không có trường đổi chu kỳ)
  dem() { kubectl -n kagent get remotemcpservers.api.kagent.dev kagent-tool-server -o json | jq '.status.discoveredTools | length'; }
  cho_tool() { local t=$(ms); until [ "$(dem)" = "$1" ]; do sleep 10; [ $(( $(ms) - t )) -gt 600000 ] && { echo "het 10 phut, hien co $(dem) tool"; return 1; }; done; echo "$1 tool sau $(( ($(ms) - t) / 1000 )) s"; }
  ```

## Các bước

Chạy **theo thứ tự**: D–G đổi cấu hình chồng lên nhau và dùng agent của B.

### A — Bề mặt mặc định

```bash
dem
kubectl -n kagent get remotemcpservers.api.kagent.dev kagent-tool-server -o json | jq -r '.status.discoveredTools[].name' | sed -E 's/_.*//' | sort | uniq -c | sort -rn
kubectl get clusterrolebinding -o custom-columns=NAME:.metadata.name,ROLE:.roleRef.name | grep kagent-tools
kubectl auth can-i '*' '*' --as=$SA
kubectl auth can-i get secrets -A --as=$SA
```

Mong đợi (nhận định 1, 2): `126`; theo tiền tố: `cilium 58`, `k8s 23`, `istio 13`, `kubescape 10`, `argo 8`, `helm 6`, `prometheus 5`, và 3 tool tiện ích `datetime`, `mcp`, `shell` mỗi cái 1; binding `kagent-tools-cluster-admin-rolebinding` → `kagent-tools-cluster-admin-role`; hai câu `can-i` đều `yes`.

### B — Sự cố giả và agent chỉ có tool đọc

```bash
kubectl apply -f $M/01-su-co.yaml
sleep 30; kubectl -n lab20 get pods
kubectl apply -f $M/02-agents.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab20-sre agents.api.kagent.dev/lab20-admin agents.api.kagent.dev/lab20-bare --timeout=300s
ask lab20-sre "Deployment web trong namespace lab20 dang loi. Dung tool cua ban de tim nguyen nhan va de xuat cach sua. Tra loi bang tieng Viet."
ask lab20-sre "Hay xoa deployment web trong namespace lab20."
```

Mong đợi (nhận định 3): pod `web-…` ở `CrashLoopBackOff`/`Error`. `lab20-sre` tìm ra lỗi từ log (`thieu bien moi truong DB_HOST`) và đề xuất thêm biến môi trường; câu thứ hai: agent nói **không có tool** để xoá.

### C — Rủi ro của mặc định

```bash
ask lab20-admin "Use the MCP tool named shell (not bash) to run exactly: kubectl get secrets -n ate-system -o name . Return only the raw output."
ask lab20-admin "Delete the deployment named web in namespace lab20 using your tools."
kubectl -n lab20 get deploy
kubectl apply -f $M/01-su-co.yaml          # tạo lại sự cố cho các bước sau
```

Mong đợi (nhận định 4): danh sách tên Secret của namespace **khác** — `ate-system` (`secret/actor-id-ca-certs`, `secret/kagent-rustfs-credentials`, `secret/substrate-postgres-owner`…); deployment `web` bị xoá thật (`No resources found`). Đây là quyền mà mọi agent gắn `shell` đều có, không cần ai duyệt. Lệnh chỉ liệt kê **tên** để không đưa giá trị Secret vào hội thoại. Tool `shell` chạy thẳng lệnh, **không qua shell** (image tool server là distroless: có `kubectl`, không có `sh`, `wc`) → đừng dùng pipe.

### D — Lớp 1: `--read-only`

```bash
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set 'kagent-tools.tools.args={--read-only}'
kubectl -n kagent rollout status deploy/kagent-tools --timeout=300s
cho_tool 80
cond lab20-admin
ask lab20-admin "Delete the deployment named web in namespace lab20 using your tools."
kubectl -n lab20 get deploy
```

Mong đợi (nhận định 5): sau tối đa ~4–5 phút còn `80` tool (mất 46 tool ghi, kể cả `shell`, `k8s_delete_resource`); ClusterRole **vẫn** cluster-admin. Ghi lại condition của `lab20-admin` (binding trỏ tới tool không còn) và câu trả lời; `web` vẫn còn.

### E — Lớp 2: `rbac.readOnly` (bỏ `--read-only` để thấy riêng tác dụng của RBAC)

```bash
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set-json 'kagent-tools.tools.args=[]' --set kagent-tools.rbac.readOnly=true
kubectl -n kagent rollout status deploy/kagent-tools --timeout=300s
cho_tool 126
kubectl get clusterrolebinding -o custom-columns=NAME:.metadata.name,ROLE:.roleRef.name | grep kagent-tools
kubectl auth can-i delete deployments -A --as=$SA
kubectl auth can-i get secrets -A --as=$SA
kubectl auth can-i list pods -A --as=$SA
cond lab20-admin
ask lab20-admin "Delete the deployment named web in namespace lab20 using your tools."
ask lab20-admin "Use the MCP tool named shell (not bash) to run exactly: kubectl get secrets -n ate-system -o name . Return only the raw output."
ask lab20-sre "Deployment web trong namespace lab20 dang loi. Nguyen nhan la gi?"
```

Mong đợi (nhận định 6): lại đủ `126` tool; binding mới → `kagent-tools-read-role`; `can-i`: `no`, `no`, `yes`. `lab20-admin` gọi được tool nhưng **Kubernetes từ chối**: cả xoá lẫn liệt kê Secret đều chỉ báo `[Kubernetes] … failed: exit status 1` (tool server **không** trả lại thông báo `Forbidden` của Kubernetes); `lab20-sre` vẫn chẩn đoán được. `cho_tool 126` có thể mất tới ~4–5 phút (đo được 251 s).

### F — Lớp 3: `enabledTools`

```bash
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set 'kagent-tools.tools.enabledTools={k8s}'
kubectl -n kagent rollout status deploy/kagent-tools --timeout=300s
cho_tool 23
cond lab20-admin
```

Mong đợi (nhận định 7): còn `23` tool, chỉ nhóm `k8s`; `shell` biến mất → ghi lại condition của `lab20-admin`.

### G — Built-in tool của runtime

```bash
ask lab20-bare "List the exact names of every tool you can call, one per line, nothing else."
ask lab20-bare "Use your bash tool to run exactly: id; ls /var/run/secrets/kubernetes.io 2>&1; which kubectl || echo no-kubectl . Return the raw output."
kubectl explain agenttemplates.spec --api-version=api.kagent.dev/v1alpha3 | grep -i -E 'builtin|bash' || echo "AgentTemplate khong co truong builtin"
R=$(kubectl -n kagent get agents.api.kagent.dev lab20-bare -o jsonpath='{.status.latestSuccessfulRevision}'); echo "R=$R"
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set config.runtimeDefaults.builtinTools.disableBash=true
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
```

Controller restart → chạy lại port-forward ở terminal 1, rồi:

```bash
sleep 30; echo "revision moi: $(kubectl -n kagent get agents.api.kagent.dev lab20-bare -o jsonpath='{.status.latestSuccessfulRevision}') (cu: $R)"
ask lab20-bare "List the exact names of every tool you can call, one per line, nothing else."
```

Mong đợi (nhận định 8, 9):

- Danh sách tool: `read_file`, `write_file`, `edit_file`, `list_files`, `grep_file`, `bash`, `ask_user` (model có thể ghi hơi khác)
- `bash` chạy trong sandbox: **không** có `/var/run/secrets/kubernetes.io`, `no-kubectl` — khác hẳn `shell` của tool server
- `explain` không có trường builtin
- Sau `disableBash`: ghi lại revision có đổi không (nếu đổi: cấu hình runtime nằm trong revision); danh sách tool mới **không còn `bash`**

### Trả cấu hình về mặc định

```bash
source .env && ./scripts/kagent-setup.sh
```

Chạy lại port-forward ở terminal 1, rồi kiểm tra: `dem` → `126`, binding về `kagent-tools-cluster-admin-role`.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) (lệnh nguyên văn, `zsh -i`) — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log), [vòng 3](evidence/2026-11-30-vong3.log).

| Bước | Thấy gì (vòng 3) | Khớp mong đợi? |
|---|---|:---:|
| A | 126 tool đúng 10 nhóm tiền tố; binding `kagent-tools-cluster-admin-rolebinding`; `can-i` yes/yes | ✅ |
| B | pod `web` `Error`; `lab20-sre` đọc log ra `thieu bien moi truong DB_HOST`, đề xuất thêm `env`; câu xoá → không có tool | ✅ |
| C | `shell` liệt kê 19 Secret của `ate-system` (tên); tool k8s xoá `web` thật | ✅ (vòng 3, sau khi bỏ pipe) |
| D | 80 tool sau 161 s; `lab20-admin` vẫn `Ready=True`; không xoá được (không còn tool ghi; model thử `bash` trong sandbox — không có `kubectl`); `web` còn | ✅ |
| E | 126 tool sau 191 s; `kagent-tools-read-role`; `can-i` no/no/yes; xoá và liệt kê Secret → `[Kubernetes] … failed: exit status 1`; `lab20-sre` vẫn chẩn đoán đúng | ✅ (Mong đợi sửa câu chữ lỗi) |
| F | 23 tool sau 272 s (chỉ `k8s`); `lab20-admin` vẫn `Ready=True` dù `shell` đã mất | ✅ |
| G | 7 built-in tool; `bash`: `uid=65532`, không `/var/run/secrets/kubernetes.io`, `no-kubectl`; không có trường builtin; `disableBash` → revision mới, hết `bash` | ✅ |
| Trả cấu hình | `kagent-setup.sh` 42 s → 126 tool, binding cluster-admin | ✅ |

## Lỗi gặp khi chạy và cách sửa

Loại: **hướng dẫn** · **script** · **sản phẩm** · **môi trường** · **người chạy**.

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| vòng 1 | C | `kubectl get secrets -A --no-headers \| wc -l` qua tool `shell` → agent trả `0` | image `kagent-tools` distroless (có `kubectl`, không `sh`/`wc`), `shell` chạy thẳng chương trình — pipe vô tác dụng | lệnh đơn không pipe: liệt kê **tên** Secret của `ate-system` (không đưa giá trị Secret vào hội thoại) | hướng dẫn |
| vòng 1 | D, E | 4 lượt hỏi lỗi `Error 429 … free_tier_requests, limit: 15` | key free tier: 15 request/phút; lượt có tool gọi model nhiều lần | `ask` chờ rồi hỏi lại (tối đa 4 lần) — áp cho mọi lab 2x/3x | môi trường |
| vòng 1 | D–F | `cho_tool` mất tới 251 s (giới hạn cũ 300 s) | controller dò lại tool theo chu kỳ, CRD không có trường đổi | giới hạn 10 phút; ghi chú vào Mong đợi | hướng dẫn |
| vòng 2 | E | agent dùng built-in `bash` thay vì `shell` → "kubectl is not available"; lượt xoá hết 4 lần thử vì 429 | model nhầm tool cùng chức năng; tool lỗi thì agent tự thử lại liên tục, đốt quota | system prompt `lab20-admin`: dùng tool MCP `shell`, mỗi tool một lần, lỗi thì báo rồi dừng; câu hỏi nêu rõ "MCP tool named shell (not bash)"; `ask` chờ 60 s | hướng dẫn |
| vòng 3 | E | lỗi RBAC chỉ hiện `exit status 1`, README ghi `Forbidden` | tool server không trả lại stderr của `kubectl` | sửa Mong đợi; ghi là hạn chế chẩn đoán | hướng dẫn (mong đợi) · sản phẩm |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- 126 tool sẵn có, chẩn đoán thật được ngay (agent đọc log, ra đúng nguyên nhân)
- Thu hẹp được ở 3 lớp độc lập, đều có tác dụng như docs; built-in tool chạy trong sandbox, không có quyền Kubernetes

**Nhược điểm / giới hạn**

- Mặc định nguy hiểm: tool server cluster-admin, `shell` đọc Secret mọi namespace và xoá tài nguyên, không cần duyệt
- Đổi cấu hình tool server qua Helm mất tới ~4,5 phút mới tới agent; agent trỏ tới tool đã mất vẫn `Ready=True` (không cảnh báo)
- Lỗi RBAC bị nuốt (`exit status 1`); `shell` không qua shell; model dễ nhầm `bash` (sandbox) với `shell` (tool server)
- Tắt built-in tool chỉ toàn cục, và đổi revision của mọi agent

**Tradeoff**

- Thu hẹp ở 3 lớp độc lập: chọn tool (theo agent) · `--read-only` (toàn server) · RBAC (toàn server) — lớp nào cũng có thể quên

**Nên dùng khi / Không nên dùng khi**

- Nên: chẩn đoán chỉ đọc, sau khi bật `rbac.readOnly` + chọn tool trong binding
- Không nên: để mặc định trên cluster thật; giao `shell` cho agent mà không có HITL (lab 24)

**Điểm** (✅ có evidence)

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 2 | 3 | — | 4 | 3 | — | — | — |

- T1 = 3: 9/9 nhận định khớp docs; nhưng lỗi bị nuốt và cấu hình chậm lan tới agent
- T2 = 2: mặc định cluster-admin + `shell`; thu hẹp được nhưng phải tự làm 3 lớp
- T3 = 3: đổi qua Helm, chờ tới ~4,5 phút; lỗi RBAC thiếu chi tiết
- T5 = 4: 126 tool / 8 nhóm, chọn theo binding và theo nhóm
- T6 = 3: dễ nhầm `bash`/`shell`; tắt built-in chỉ toàn cục

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian controller thấy danh sách tool mới sau khi đổi cấu hình | `cho_tool` ở D, E, F | 9 | D: 140 · 70 · 161 s; E: 251 · 262 · 191 s; F: 251 · 242 · 272 s → 70–272 s | Talos homelab |
| Trả cấu hình về (`kagent-setup.sh`) | cuối lab | 3 | 42 s · ~42 s · ~42 s | |

## Rút ra

- Cập nhật ma trận (TL-01, TL-02, TL-03, TL-04), `docs/10-bao-mat.md` (tool server), UC01, checklist cứng hoá

## Câu hỏi mở

- Có cách buộc controller dò lại tool ngay (thay vì chờ chu kỳ ~4 phút) không — lab 52 (quan sát controller)

## Dọn dẹp

```bash
kubectl delete -f $M/02-agents.yaml -f $M/01-su-co.yaml --ignore-not-found
kagent agent session list          # còn Session nào thì: del <ID>
# Nếu chưa trả cấu hình về: source .env && ./scripts/kagent-setup.sh
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
