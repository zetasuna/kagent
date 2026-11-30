# 03 — Cài đặt

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết lại 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Cả hai cách — script Helm của repo và CLI `kagent install` — đã cài trọn từ cluster trống, verify 0 FAIL (lab 10 vòng 6).

**Đọc xong chương này bạn trả lời được**

1. Cluster cần gì trước khi cài, kể cả những yêu cầu docs không nhắc.
2. Một bản cài gồm những gì, cài theo thứ tự nào.
3. Cài bằng script Helm của repo và bằng `kagent install` khác nhau ở đâu, mỗi cách cần chuẩn bị gì.
4. Kiểm tra bản cài thế nào, gỡ sạch thế nào.
5. Những bẫy đã gặp trên Talos và cách tránh.

**Cần đọc trước:** [chương 02](02-kien-truc.md) — các thành phần sẽ được cài.

---

<a id="yeu-cau"></a>

## 1. Yêu cầu

```mermaid
flowchart TB
    A["Cluster"] --> B{"Kubernetes ≥ 1.37?<br>PodCertificateRequest, ClusterTrustBundle"}
    B -->|"không"| X1["không cài được"]
    B -->|"có"| C{"Node worker bật user namespace?<br>user.max_user_namespaces > 0"}
    C -->|"không (Talos mặc định)"| X2["agent không bao giờ Ready<br>GoldenActorCrashed"]
    C -->|"có"| D{"Có StorageClass?"}
    D -->|"không"| X3["Postgres, rustfs không có PVC"]
    D -->|"có"| E{"PodSecurity của namespace<br>cho phép privileged?"}
    E -->|"không (Talos: enforce baseline)"| X4["atelet, Worker bị chặn"]
    E -->|"có"| OK["cài được"]
```

| Yêu cầu | Vì sao | Ghi chú |
|---|---|---|
| Kubernetes **≥ 1.37** | Substrate dùng API PodCertificateRequest và ClusterTrustBundle | CI của tag v1.0.1 lại test trên 1.35 |
| **User namespace** trên node worker | gVisor cần; docs **không nhắc** | Talos mặc định tắt → áp [`scripts/talos/userns-patch.yaml`](../scripts/talos/userns-patch.yaml); script kiểm mọi node trước khi cài (✅ lab 10) |
| StorageClass | PostgreSQL và rustfs cần PVC | |
| PodSecurity `privileged` cho `kagent` và `ate-system` | atelet vi phạm `baseline` vì hostPath; Worker gVisor vì AppArmor, capability, hostPath, seccomp (✅ lab 10) | đây là **hạ** chính sách bảo mật của namespace ([chương 10](10-bao-mat.md)) |
| Đúng cặp phiên bản | kagent 1.0.1 đi với **Agent Substrate 1.0.0** (`go.mod` của kagent, docs và `kagent install` đều dùng 1.0.0) | Substrate 1.0.1 chỉ thêm lệnh `kubectl ate install/upgrade/uninstall`; không nâng Substrate tách khỏi kagent |
| Công cụ | `kubectl`, `helm`, `jq`, `openssl`, `curl`; `talosctl` nếu là Talos | CLI `kagent install` cần **Helm 3**; script chạy được với Helm 3 hoặc 4 |

**Kiểm chứng:** docs [`setup/installation`](../upstream/1.0.1/docs/setup/installation.md), [`reference/versions`](../upstream/1.0.1/docs/reference/versions.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/).

---

<a id="cai-gi"></a>

## 2. Một bản cài gồm những gì

Sáu chart Helm và một PostgreSQL, cài theo thứ tự phụ thuộc:

```mermaid
flowchart LR
    PG[("PostgreSQL<br>+ pgvector")] --> CRD["CRD<br>kagent-crds, substrate-crds"]
    CRD --> ID["Danh tính<br>substrate-podcert<br>CA pool, JWT pool, issuer"]
    ID --> SQL["setup.sql<br>schema kagent, substrate"]
    SQL --> SUB["Substrate<br>substrate-atelet, substrate<br>(ate-api, router, egress, rustfs…)"]
    SUB --> K["kagent<br>controller, UI, tool server<br>WorkerPool, Harness, ModelConfig"]
    K --> CLI["CLI kagent + kubectl-ate<br>vào ~/bin"]
```

Kết quả là ba namespace — `kagent`, `ate-system`, `podcertificate-controller-system` — với các thành phần ở [chương 02](02-kien-truc.md).

---

<a id="script"></a>

## 3. Cách 1: script Helm của repo (mặc định)

```bash
cp .env.example .env            # lần đầu: điền GEMINI_API_KEY
source .env
./scripts/kagent-setup.sh       # cluster trống ~1,5 phút; chạy lại an toàn (idempotent)
SMOKE=true ./scripts/kagent-verify.sh
```

Script bám theo cách cài bằng Helm của docs, thêm các bước kiểm tra và sửa những chỗ docs thiếu:

| Bước | Làm gì |
|---|---|
| 0 | kiểm công cụ, kết nối cluster, API key của provider, StorageClass, API PodCertificateRequest/ClusterTrustBundle |
| 1 | tạo namespace, gắn nhãn `ate.dev/api-access=true` và PodSecurity `privileged`; kiểm `user.max_user_namespaces` trên mọi node bằng pod busybox tạm — bằng 0 thì dừng |
| 2 | PostgreSQL thử nghiệm (`pgvector/pgvector:pg16`) + extension `vector` trong schema `extensions` |
| 3 | CRD `kagent-crds`, `substrate-crds` |
| 4 | chứng chỉ và danh tính: `kubectl ate`, CA pool, JWT pool, **tự nhận issuer** dạng in-cluster hay external |
| 5 | `setup.sql` của kagent và Substrate, Secret kết nối DB |
| 6 | Agent Substrate (atelet, substrate, rustfs) |
| 7 | kagent với values trong [`scripts/values/kagent.yaml`](../scripts/values/kagent.yaml) + Secret API key `kagent-gemini`; tự khởi động lại egress gateway khi key đổi |
| 8 | CLI `kagent` và `kubectl-ate` vào `~/bin` (kiểm sha256; đúng phiên bản thì không tải lại) |

Các giá trị Helm script bật thêm và lý do:

| Value | Vì sao |
|---|---|
| `harnesses.enabled=true` | có sẵn ba Harness để tạo Agent ngay (chart 1.0.1 mặc định tắt) |
| `config.database.vectorEnabled=true` | memory dài hạn cần pgvector |
| `config.sandboxes.guestImage` (tra digest đúng release) | thiếu thì SandboxTemplate không Ready; chart không có mặc định |
| `config.server.grpcReflection=true` | dùng grpcurl cho Session share, schedule, sandbox, checkpoint |
| `providers.default=gemini` + `GEMINI_MODEL` | ModelConfig mặc định trỏ Gemini (mặc định `gemini-3.5-flash-lite`; đổi model: `GEMINI_MODEL=… ./scripts/kagent-setup.sh`) |

Số đo trên homelab (✅ lab 10, nhiều vòng): cài trên cluster trống 81–140 s (vòng 6: 83 s), chạy lại 40–60 s, gỡ ~54 s (114–120 s khi xoá cả cache node); agent đầu tiên `Ready` sau 9,6–35,7 s.

**Kiểm chứng:** docs [`setup/installation`](../upstream/1.0.1/docs/setup/installation.md) (mục cài bằng Helm) · [`scripts/kagent-setup.sh`](../scripts/kagent-setup.sh) · lab [10](../labs/10-cai-dat-helm-vs-cli/) bước E.

---

<a id="cli"></a>

## 4. Cách 2: CLI `kagent install`

`kagent install` cài cùng các chart nhưng tự chọn nhiều thứ: bật sẵn Harness, WorkerPool, gRPC reflection, và dùng một **dev DB** riêng. Trên Talos, chạy thẳng thì **thất bại**; cần ba bước chuẩn bị:

```mermaid
flowchart TB
    S["Muốn chạy kagent install trên Talos"] --> P1["1. Dùng Helm 3<br>(Helm 4 → invalid Helm values or chart input)"]
    P1 --> P2["2. Tạo namespace kagent, ate-system<br>và gắn PodSecurity privileged TRƯỚC"]
    P2 --> P3["3. Tạo sẵn ConfigMap ate-api-authentication<br>dạng in-cluster"]
    P3 --> I["kagent install — cài trọn ~1,5 phút"]
    P1 -.->|"bỏ qua"| F1["dry-run báo lỗi, không nói gì về Helm"]
    P2 -.->|"bỏ qua"| F2["atelet bị chặn, treo ~5 phút rồi<br>failed to install substrate-atelet"]
    P3 -.->|"bỏ qua"| F3["CLI ghi issuer dạng external<br>token ServiceAccount bị từ chối: invalid bearer token"]
```

Lệnh đã chạy được ở lab 10 (bước C):

```bash
source .env && export GOOGLE_API_KEY="$GEMINI_API_KEY"
for ns in kagent ate-system; do kubectl create namespace $ns --dry-run=client -o yaml | kubectl apply -f - && kubectl label namespace $ns pod-security.kubernetes.io/enforce=privileged --overwrite; done
kubectl -n ate-system create configmap ate-api-authentication --from-file=authentication.yaml=/dev/stdin <<EOF
jwtProviders:
- name: kubernetes
  issuer: $(kubectl get --raw /.well-known/openid-configuration | jq -r .issuer)
  audiences: [api.ate-system.svc]
  certificateAuthorityFile: /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
  discoveryTokenFile: /var/run/secrets/kubernetes.io/serviceaccount/token
EOF
PATH=$PWD/.runs/helm3:$PATH kagent --config labs/10-cai-dat-helm-vs-cli/manifests/kagent-config.yaml install --provider Gemini --namespace kagent
SMOKE=true ./scripts/kagent-verify.sh          # tự nhận bản cài CLI (INSTALL_MODE=cli)
```

Vì sao bước 3 cần: Substrate xác thực token ServiceAccount theo cấu hình JWT trong ConfigMap đó. CLI luôn ghi dạng "external" (kiểm token với issuer qua mạng); trên Talos issuer là `https://<ip>:6443`, phải dùng dạng "in-cluster" (CA và token gắn trong pod). CLI **giữ nguyên** ConfigMap đã có, nên tạo trước là đủ (✅ lab 10).

Vòng 6 (✅ lab 10): `kagent install` 86 s, verify 82 OK / 0 FAIL. CLI còn xuất được cấu hình thành Helm: `kagent install --dry-run --output-dir <thư-mục>` cho ra `install.sh`, `README.md` và 6 file values, không chứa key (cần Helm 3; thư mục đích phải chưa tồn tại).

### So sánh hai cách

| | `kagent install` | Script Helm của repo |
|---|---|---|
| Helm | **Helm 3** | 3 hoặc 4 |
| Database | dev DB `kagent-postgresql` (`postgres:18-alpine` ghim digest), xác thực bằng Pod Certificate, **không có pgvector** → không có memory | PostgreSQL `pgvector/pgvector:pg16`, mật khẩu, có pgvector |
| PodSecurity | **không gắn** — phải tự gắn trước | tự gắn `privileged` |
| Issuer JWT | luôn ghi dạng external | tự nhận dạng đúng |
| Harness, gRPC reflection | bật | script bật (chart mặc định tắt) |
| Guest image của Sandbox | để trống | tra digest đúng release |
| Kiểm tra trước khi cài | không | user namespace, issuer, StorageClass, API certificates |
| Gỡ | `kagent uninstall`: release, CRD, dev DB, `ate-system`, `podcertificate-controller-system`, cả ClusterTrustBundle `*.ate.dev`; giữ namespace `kagent` (41 s sau bản cài trọn) | `kagent-cleanup.sh` |

Trên Talos, script là đường ít bẫy hơn; CLI hợp để thử nhanh trên cluster đã nới PodSecurity.

**Kiểm chứng:** docs [`setup/installation`](../upstream/1.0.1/docs/setup/installation.md) (mục `kagent install`), [`operations/export-to-helm`](../upstream/1.0.1/docs/operations/export-to-helm.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/) bước B, C, D.

---

<a id="kiem-tra"></a>

## 5. Kiểm tra sau khi cài

[`scripts/kagent-verify.sh`](../scripts/kagent-verify.sh) chỉ đọc (trừ khi `SMOKE=true`). Nó chờ tối đa 180 s cho pod ổn định rồi kiểm 16 nhóm:

```mermaid
flowchart LR
    V["kagent-verify.sh"] --> M{"Bản cài nào?<br>INSTALL_MODE=auto"}
    M -->|"có Deployment kagent-postgresql<br>không có StatefulSet kagent-postgres"| CLI["mode cli<br>bỏ qua kiểm pgvector, PodSecurity…"]
    M -->|"còn lại"| SC["mode script"]
    CLI --> G["16 nhóm kiểm"]
    SC --> G
    G --> SM{"SMOKE=true?"}
    SM -->|"có"| T["tạo agent tạm, hỏi 2 lượt,<br>đo ngủ/thức, rồi xoá"]
```

Các nhóm: cluster và API certificates · namespace và PodSecurity · 6 Helm release đúng phiên bản · 11 CRD · Secret/ConfigMap · Deployment/DaemonSet · WorkerPool · Pod · PostgreSQL (role, schema, pgvector, đăng nhập bằng từng Secret) · cấu hình controller (guest image, `vectorEnabled`, gRPC reflection; thông tin về auth, share, tool server) · log controller **sau khi Ready** (bỏ qua 30 s đầu) · Warning event · ModelConfig/Harness/MCP server/Agent · UI qua port-forward · CLI kagent · `kubectl ate` (xác thực token ServiceAccount với Substrate API).

Mã thoát: 0 = không FAIL, 1 = có FAIL, 2 = thiếu công cụ hoặc không tới được cluster. Kết quả vòng 6: script 91 OK / 0 FAIL, CLI 82 OK / 0 FAIL (✅ lab 10).

Log controller có `connection refused` tới `kagent-api`/`kagent-tool-server` trong khoảng 15 s đầu là bình thường: controller reconcile trước khi chính nó và `kagent-tools` mở cổng.

---

<a id="go"></a>

## 6. Gỡ cài đặt

```bash
./scripts/kagent-cleanup.sh                          # hỏi xác nhận
./scripts/kagent-cleanup.sh -y                       # không hỏi
PURGE_NODE_DATA=true ./scripts/kagent-cleanup.sh -y  # xoá cả cache /var/lib/ate trên node
```

```mermaid
flowchart LR
    A["Helm kagent,<br>kagent-crds"] --> B["Postgres thử nghiệm<br>+ Secret"] --> C["CRD kagent<br>(gỡ finalizer nếu kẹt)"] --> D["namespace kagent"] --> E["CR của Substrate<br>(khi controller còn chạy)"] --> F["Helm Substrate"] --> G["namespace ate-system,<br>podcertificate-controller-system"] --> H["CRD Substrate"] --> I["ClusterRole/Binding sót<br>ClusterTrustBundle *.ate.dev"]
```

Tuỳ chọn: `KEEP_SUBSTRATE`, `KEEP_NAMESPACE`, `KEEP_CRDS`, `REMOVE_CLI` (xoá `kagent` và `~/bin/kubectl-ate`), `PURGE_NODE_DATA` (xoá ~480 MB `/var/lib/ate` trên node). Script **không** hoàn tác patch user namespace của Talos. Đã thử trên cluster trống, trên bản cài đầy đủ và khi còn agent do người dùng tạo (✅ lab 10).

Gỡ bằng Helm thường để lại ClusterTrustBundle `*.ate.dev` và `/var/lib/ate` — script dọn cả hai. Chart Substrate 1.0.0 xoá PVC `rustfs-data` khi `helm uninstall` (mất snapshot), chart 1.0.1 thêm `helm.sh/resource-policy: keep` để giữ (📄, so sánh bản render).

**Kiểm chứng:** docs [`operations/uninstall`](../upstream/1.0.1/docs/operations/uninstall.md) · [`scripts/kagent-cleanup.sh`](../scripts/kagent-cleanup.sh) · lab [10](../labs/10-cai-dat-helm-vs-cli/) bước A.

---

<a id="bay"></a>

## 7. Các bẫy đã gặp

| Bẫy | Triệu chứng | Tránh |
|---|---|---|
| Node tắt user namespace (Talos) | mọi Agent kẹt `GoldenActorCrashed` | bật user namespace; script kiểm trước |
| PodSecurity `baseline` | `kagent install` treo ~5 phút rồi `failed to install substrate-atelet: … context deadline exceeded`; event `violates PodSecurity "baseline:latest": hostPath volumes` | gắn `privileged` cho `kagent` và `ate-system` trước |
| Issuer dạng external trên Talos | `kubectl ate` báo `invalid bearer token` | script tự nhận; với CLI tạo trước ConfigMap dạng in-cluster |
| Helm 4 với CLI | `failed to plan Helm export: invalid Helm values or chart input` — không nói gì về Helm | dùng Helm 3 (repo để sẵn ở `.runs/helm3/`) |
| Dry-run CLI vào thư mục đã có | `export directory already exists` | xoá thư mục đích trước |
| Thiếu nhãn `ate.dev/api-access=true` | controller lỗi `dial ate-api … context deadline exceeded` (📄) | script luôn gắn |
| Model bị ngừng cấp | `gemini-2.5-flash` trả 404 với project mới | mặc định `gemini-3.5-flash-lite` ([chương 04](04-model-va-provider.md)) |
| Guest image lệch release | docs ghim digest của bản trước | script tra digest đúng phiên bản |

**Kiểm chứng:** lab [10](../labs/10-cai-dat-helm-vs-cli/) (bảng "Lỗi gặp khi chạy và cách sửa") · [troubleshooting](troubleshooting.md).

---

## Tóm tắt

- Cần Kubernetes ≥ 1.37, user namespace trên node worker (docs không nhắc), StorageClass, PodSecurity `privileged` cho `kagent` và `ate-system`, và đúng cặp kagent 1.0.1 + Substrate 1.0.0.
- Bản cài = PostgreSQL + 6 chart theo thứ tự CRD → danh tính → Substrate → kagent.
- Script của repo tự kiểm tra và sửa những chỗ docs thiếu (issuer, guest image, PodSecurity), cài trong ~1,5 phút.
- `kagent install` trên Talos cần Helm 3, gắn PodSecurity trước và tạo trước ConfigMap issuer dạng in-cluster; dev DB của nó không có pgvector.
- `kagent-verify.sh` tự nhận bản cài; `kagent-cleanup.sh` gỡ sạch cả ClusterTrustBundle và (tuỳ chọn) cache node.

**Đọc tiếp:** [chương 04](04-model-va-provider.md) — Model và provider.
