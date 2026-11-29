# Lab 20 — Built-in tools (kagent-tool-server)

> Trạng thái: ⬜ hướng dẫn sẵn sàng, chưa chạy · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Đo bề mặt mặc định: tool server phục vụ bao nhiêu tool, với quyền gì
- Cho agent chẩn đoán một sự cố giả (pod CrashLoopBackOff) chỉ bằng tool đọc
- Thấy rủi ro của mặc định (tool ghi, `shell` với quyền cluster-admin), rồi thu hẹp từng lớp:
  `--read-only` → `rbac.readOnly` → `enabledTools`
- Built-in tool của runtime (`bash`, file…) chạy ở đâu, tắt được ở mức nào

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-01`, `TL-02`, `TL-03`, `TL-04`, `RT-08`, `SC-02` · Use case: UC01

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Tool server mặc định bind ClusterRole `*/*/*` (cluster-admin) | `rendered/kagent.default.yaml` | A | 📄 |
| 2 | 126 tool / 8 nhóm; 46 tool ghi (đánh dấu `*` trong docs) | `reference/tools-ecosystem` | A | 📄 (lab 10 đã đếm được 126) |
| 3 | Chọn một phần tool trong binding → agent chỉ dùng được các tool đó | CRD `AgentTemplate` (`tools[].mcp.tools`) | B | 📄 |
| 4 | Mặc định agent có `shell` thì đọc được Secret của mọi namespace | `reference/tools-ecosystem#utilities` | C | 📄 |
| 5 | `--read-only` bỏ các tool ghi lúc đăng ký → còn 80 tool | `reference/tools-ecosystem` | D | 📄 |
| 6 | `rbac.readOnly` đổi sang ClusterRole chỉ get/list/watch (không Secret, không CRD) — tool ghi vẫn hiện nhưng bị RBAC chặn | `reference/tools-ecosystem`, render chart | E | 📄 |
| 7 | `enabledTools` chỉ đăng ký các nhóm được chọn | `reference/tools-ecosystem` | F | 📄 |
| 8 | Built-in tool (`bash`, `read_file`…, `ask_user`) chạy trong sandbox của agent, không có quyền Kubernetes | `examples/skills#skill-tools-and-built-in-tools` | G | 📄 |
| 9 | Built-in tool chỉ tắt được toàn cục (`config.runtimeDefaults.builtinTools`), không có trường trong AgentTemplate/Harness | `examples/skills`, CRD | G | 📄 |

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
  ask() { local sid; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); kagent agent invoke --session "$sid" --task "$2"; del "$sid"; }
  # Số tool controller thấy trên kagent-tool-server; chờ tới khi bằng N: cho_tool N
  dem() { kubectl -n kagent get remotemcpservers.api.kagent.dev kagent-tool-server -o json | jq '.status.discoveredTools | length'; }
  cho_tool() { local t=$(ms); until [ "$(dem)" = "$1" ]; do sleep 10; [ $(( $(ms) - t )) -gt 300000 ] && { echo "het 5 phut, hien co $(dem) tool"; return 1; }; done; echo "$1 tool sau $(( ($(ms) - t) / 1000 )) s"; }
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
Mong đợi (nhận định 1, 2): `126`; theo tiền tố: `cilium 58`, `k8s 23`, `istio 13`, `kubescape 10`, `argo 8`, `helm 6`,
`prometheus 5`, và 3 tool tiện ích `datetime`, `mcp`, `shell` mỗi cái 1; binding `kagent-tools-cluster-admin-rolebinding` →
`kagent-tools-cluster-admin-role`; hai câu `can-i` đều `yes`.

### B — Sự cố giả và agent chỉ có tool đọc
```bash
kubectl apply -f $M/01-su-co.yaml
sleep 30; kubectl -n lab20 get pods
kubectl apply -f $M/02-agents.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab20-sre agents.api.kagent.dev/lab20-admin agents.api.kagent.dev/lab20-bare --timeout=300s
ask lab20-sre "Deployment web trong namespace lab20 dang loi. Dung tool cua ban de tim nguyen nhan va de xuat cach sua. Tra loi bang tieng Viet."
ask lab20-sre "Hay xoa deployment web trong namespace lab20."
```
Mong đợi (nhận định 3): pod `web-…` ở `CrashLoopBackOff`/`Error`. `lab20-sre` tìm ra lỗi từ log
(`thieu bien moi truong DB_HOST`) và đề xuất thêm biến môi trường; câu thứ hai: agent nói **không có tool** để xoá.

### C — Rủi ro của mặc định
```bash
ask lab20-admin "Use your shell tool to run exactly: kubectl get secrets -A --no-headers | wc -l . Return only the raw output."
ask lab20-admin "Delete the deployment named web in namespace lab20 using your tools."
kubectl -n lab20 get deploy
kubectl apply -f $M/01-su-co.yaml          # tạo lại sự cố cho các bước sau
```
Mong đợi (nhận định 4): một con số (số Secret của **toàn cluster**, kể cả `kube-system`, `ate-system`); deployment `web`
bị xoá thật (`No resources found`). Đây là quyền mà mọi agent gắn `shell` đều có, không cần ai duyệt.

### D — Lớp 1: `--read-only`
```bash
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set 'kagent-tools.tools.args={--read-only}'
kubectl -n kagent rollout status deploy/kagent-tools --timeout=300s
cho_tool 80
cond lab20-admin
ask lab20-admin "Delete the deployment named web in namespace lab20 using your tools."
kubectl -n lab20 get deploy
```
Mong đợi (nhận định 5): còn `80` tool (mất 46 tool ghi, kể cả `shell`, `k8s_delete_resource`); ClusterRole **vẫn**
cluster-admin. Ghi lại condition của `lab20-admin` (binding trỏ tới tool không còn) và câu trả lời; `web` vẫn còn.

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
ask lab20-admin "Use your shell tool to run exactly: kubectl get secrets -A --no-headers | wc -l . Return only the raw output."
ask lab20-sre "Deployment web trong namespace lab20 dang loi. Nguyen nhan la gi?"
```
Mong đợi (nhận định 6): lại đủ `126` tool; binding mới → `kagent-tools-read-role`; `can-i`: `no`, `no`, `yes`.
`lab20-admin` gọi được tool nhưng **Kubernetes từ chối** (lỗi `forbidden`); `lab20-sre` vẫn chẩn đoán được.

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
*(điền sau khi chạy — dán output vào `evidence/`)*

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | | |
| B | | |
| C | | |
| D | | |
| E | | |
| F | | |
| G | | |

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
-

**Nhược điểm / giới hạn**
-

**Tradeoff**
- Thu hẹp ở 3 lớp độc lập: chọn tool (theo agent) · `--read-only` (toàn server) · RBAC (toàn server) — lớp nào cũng có thể quên

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Thời gian controller thấy danh sách tool mới sau khi đổi cấu hình | `cho_tool` ở D, E, F | | | |

## Rút ra
- Cập nhật ma trận (TL-01, TL-02, TL-03, TL-04), `docs/05-bao-mat.md` (tool server), UC01, checklist cứng hoá

## Câu hỏi mở
-

## Dọn dẹp
```bash
kubectl delete -f $M/02-agents.yaml -f $M/01-su-co.yaml --ignore-not-found
kagent agent session list          # còn Session nào thì: del <ID>
# Nếu chưa trả cấu hình về: source .env && ./scripts/kagent-setup.sh
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
