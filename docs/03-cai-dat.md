# 03 — Cài đặt

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Cả hai cách — script Helm của repo và lệnh `kagent install` — đã cài trọn từ cluster trống, bài kiểm tra sau cài không lỗi nào (lab 10 vòng 6).

**Đọc xong chương này bạn trả lời được**

1. Cluster cần có gì trước khi cài, kể cả những yêu cầu docs không nhắc.
2. Một bản cài gồm những gì, cài theo thứ tự nào.
3. Cài bằng script của repo và bằng `kagent install` khác nhau ở đâu, mỗi cách cần chuẩn bị gì.
4. Kiểm tra bản cài thế nào, gỡ sạch thế nào.
5. Những bẫy đã gặp trên Talos và cách tránh.

**Cần đọc trước:** [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md) (Helm, namespace, PodSecurity, StorageClass), [chương 02](02-kien-truc.md) (các thành phần sẽ được cài).

---

<a id="yeu-cau"></a>

## 1. Yêu cầu

> **Nói đơn giản.** Trước khi cài, phải chắc cluster đủ điều kiện: **đủ mới** (Kubernetes 1.37 trở lên), các node **cho phép dựng sandbox** (bật user namespace), có **StorageClass** để cấp ổ đĩa bền, và **PodSecurity** của hai namespace `kagent`, `ate-system` cho phép những việc "đặc quyền" mà sandbox cần làm.

```mermaid
flowchart TB
    A["Cluster"] --> B{"Kubernetes ≥ 1.37?<br>(cần API chứng chỉ cho Pod)"}
    B -->|"không"| X1["không cài được"]
    B -->|"có"| C{"Node worker bật user namespace?<br>user.max_user_namespaces > 0"}
    C -->|"không (Talos mặc định)"| X2["agent không bao giờ Ready<br>GoldenActorCrashed"]
    C -->|"có"| D{"Có StorageClass (kho cho thuê)?"}
    D -->|"không"| X3["PostgreSQL, object storage không có ổ đĩa"]
    D -->|"có"| E{"PodSecurity của namespace<br>cho phép privileged?"}
    E -->|"không (Talos: baseline)"| X4["atelet, Worker bị chặn"]
    E -->|"có"| OK["cài được"]
```

| Yêu cầu | Vì sao | Ghi chú |
|---|---|---|
| Kubernetes **≥ 1.37** | Agent Substrate dùng hai tính năng mới: cấp chứng chỉ cho từng Pod (PodCertificateRequest) và bó CA dùng chung (ClusterTrustBundle) | bộ kiểm thử tự động (CI) của tag v1.0.1 lại chạy trên 1.35 |
| **User namespace** trên node worker | gVisor (công nghệ sandbox — [nhập môn 1](nhap-mon/01-may-tinh-va-container.md#cach-ly)) cần; **docs không nhắc** | Talos tắt sẵn → áp [`scripts/talos/userns-patch.yaml`](../scripts/talos/userns-patch.yaml); script kiểm mọi node trước khi cài |
| StorageClass | PostgreSQL và object storage rustfs cần ổ đĩa bền (PVC — [nhập môn 5](nhap-mon/05-luu-tru-can-ban.md#volume)) | |
| PodSecurity `privileged` cho `kagent` và `ate-system` | atelet cần gắn thư mục của máy chủ; Worker gVisor cần quyền đặc biệt (AppArmor, capability, seccomp) | đây là **nới** quy định an toàn của namespace — chương 10 |
| Đúng cặp phiên bản | kagent 1.0.1 đi với **Agent Substrate 1.0.0** | Substrate 1.0.1 chỉ thêm lệnh `kubectl ate install/upgrade/uninstall`; không nâng Substrate riêng lẻ |
| Công cụ | `kubectl`, `helm`, `jq`, `openssl`, `curl`; `talosctl` nếu dùng Talos | lệnh `kagent install` cần **Helm 3**; script dùng được Helm 3 hoặc 4 |

**Bằng chứng:** ✅ lab 10 — thiếu user namespace thì agent kẹt `GoldenActorCrashed`; atelet vi phạm `baseline` vì gắn thư mục máy chủ, Worker vì AppArmor/capability/seccomp; kagent 1.0.1 build trên Substrate 1.0.0 (`go.mod`, docs, `kagent install`). 📄 — mức Kubernetes tối thiểu, CI chạy 1.35.

**Kiểm chứng:** docs [`setup/installation`](../upstream/1.0.1/docs/setup/installation.md), [`reference/versions`](../upstream/1.0.1/docs/reference/versions.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/).

---

<a id="cai-gi"></a>

## 2. Một bản cài gồm những gì

> **Nói đơn giản.** Cài kagent là cài **sáu chart Helm** (gói cài trọn bộ — [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#helm)) cùng một PostgreSQL, theo đúng thứ tự: CRD trước, rồi nhóm danh tính, rồi Agent Substrate, rồi mới tới kagent.

```mermaid
flowchart LR
    PG[("PostgreSQL<br>+ pgvector")] --> CRD["CRD<br>kagent-crds, substrate-crds"]
    CRD --> ID["Nhóm danh tính<br>substrate-podcert, CA, token, issuer"]
    ID --> SQL["Tạo bảng trong database<br>schema kagent, substrate"]
    SQL --> SUB["Agent Substrate<br>substrate-atelet, substrate"]
    SUB --> K["kagent<br>controller, giao diện, tool server,<br>WorkerPool, Harness, cấu hình model"]
    K --> CLI["Công cụ dòng lệnh<br>kagent + kubectl-ate vào ~/bin"]
```

Kết quả là ba namespace — `kagent`, `ate-system`, `podcertificate-controller-system` — với các thành phần ở [chương 02](02-kien-truc.md).

---

<a id="script"></a>

## 3. Cách 1: script Helm của repo (mặc định)

> **Nói đơn giản.** Repo có sẵn một script làm hết các bước theo đúng thứ tự, **kiểm tra điều kiện trước khi cài** và tự sửa những chỗ docs thiếu. Bạn chỉ cần điền API key Gemini vào file `.env` rồi chạy một lệnh.

```bash
cp .env.example .env            # lần đầu: mở .env, điền GEMINI_API_KEY
source .env                     # nạp biến môi trường vào cửa sổ dòng lệnh hiện tại
./scripts/kagent-setup.sh       # cài trên cluster trống mất khoảng 1,5 phút; chạy lại nhiều lần vẫn an toàn
SMOKE=true ./scripts/kagent-verify.sh   # kiểm tra toàn bộ và thử một agent thật
```

Các bước script làm:

| Bước | Làm gì |
|---|---|
| 0 | kiểm công cụ, kết nối cluster, API key, StorageClass, hai API chứng chỉ của Kubernetes |
| 1 | tạo namespace, gắn nhãn `ate.dev/api-access=true` và PodSecurity `privileged`; chạy một Pod tạm trên mọi node để kiểm `user.max_user_namespaces` — bằng 0 thì dừng |
| 2 | PostgreSQL thử nghiệm (`pgvector/pgvector:pg16`) và extension `vector` trong schema `extensions` |
| 3 | CRD `kagent-crds`, `substrate-crds` |
| 4 | chứng chỉ và danh tính: `kubectl ate`, các bó CA, issuer, và **tự nhận dạng issuer** của cluster (mục 4 giải thích) |
| 5 | chạy `setup.sql` để tạo bảng trong database cho kagent và Agent Substrate, kèm Secret chứa cách kết nối |
| 6 | Agent Substrate (atelet, substrate, object storage rustfs) |
| 7 | kagent theo tuỳ chọn trong [`scripts/values/kagent.yaml`](../scripts/values/kagent.yaml), kèm Secret `kagent-gemini` chứa API key; tự khởi động lại egress gateway khi key đổi |
| 8 | công cụ `kagent` và `kubectl-ate` vào `~/bin` (kiểm sha256; đúng phiên bản thì không tải lại) |

Các giá trị Helm (values) script bật thêm và lý do:

| Value | Vì sao |
|---|---|
| `harnesses.enabled=true` | có sẵn ba Harness để tạo agent ngay (chart 1.0.1 mặc định tắt) |
| `config.database.vectorEnabled=true` | memory dài hạn cần pgvector |
| `config.sandboxes.guestImage` (tra đúng digest của bản phát hành) | thiếu thì SandboxTemplate không bao giờ sẵn sàng; chart không có giá trị mặc định |
| `config.server.grpcReflection=true` | để `grpcurl` tự liệt kê được các chức năng — các lab dùng cho share, scheduled run, Sandbox, checkpoint |
| `providers.default=gemini` + `GEMINI_MODEL` | cấu hình model mặc định trỏ Gemini (mặc định `gemini-3.5-flash-lite`; đổi bằng `GEMINI_MODEL=… ./scripts/kagent-setup.sh`) |

**Bằng chứng:** ✅ lab 10 (nhiều vòng) — cài trên cluster trống 81–140 s (vòng 6: 83 s), chạy lại 40–60 s, gỡ ~54 s (114–120 s khi xoá cả cache node); agent đầu tiên `Ready` sau 9,6–35,7 s.

**Kiểm chứng:** docs [`setup/installation`](../upstream/1.0.1/docs/setup/installation.md) (mục cài bằng Helm) · [`scripts/kagent-setup.sh`](../scripts/kagent-setup.sh) · lab [10](../labs/10-cai-dat-helm-vs-cli/) bước E.

---

<a id="cli"></a>

## 4. Cách 2: lệnh `kagent install`

> **Nói đơn giản.** kagent có sẵn lệnh `kagent install` cài cả bộ trong một lệnh. Tiện, nhưng trên Talos nó **thất bại** nếu không chuẩn bị ba việc: dùng **Helm bản 3**, **nới PodSecurity** của hai namespace trước, và **tạo sẵn một ConfigMap** để Agent Substrate kiểm đúng **token ServiceAccount** của Kubernetes.

```mermaid
flowchart TB
    S["Muốn chạy kagent install trên Talos"] --> P1["1. Dùng Helm 3<br>(Helm 4 → invalid Helm values or chart input)"]
    P1 --> P2["2. Tạo namespace kagent, ate-system<br>và gắn PodSecurity privileged TRƯỚC"]
    P2 --> P3["3. Tạo sẵn ConfigMap ate-api-authentication<br>dạng in-cluster"]
    P3 --> I["kagent install — cài trọn khoảng 1,5 phút"]
    P1 -.->|"bỏ qua"| F1["lỗi khó hiểu, không nhắc gì tới Helm"]
    P2 -.->|"bỏ qua"| F2["atelet bị chặn, treo khoảng 5 phút rồi<br>failed to install substrate-atelet"]
    P3 -.->|"bỏ qua"| F3["token ServiceAccount bị từ chối:<br>invalid bearer token"]
```

Lệnh đã chạy được ở lab 10 (bước C) — các lệnh này **thay đổi cluster**:

```bash
source .env && export GOOGLE_API_KEY="$GEMINI_API_KEY"           # đưa key cho kagent install (không in ra màn hình)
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
SMOKE=true ./scripts/kagent-verify.sh          # tự nhận ra đây là bản cài bằng kagent install
```

Vì sao cần bước 3: Agent Substrate kiểm **token ServiceAccount** (token Kubernetes cấp cho chương trình chạy trong Pod — [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#quyen)) theo một ConfigMap nói "token do ai cấp (**issuer**) và kiểm bằng cách nào". Có hai kiểu: **external** (kiểm token qua mạng với issuer) và **in-cluster** (dùng CA và token gắn sẵn trong Pod). `kagent install` luôn ghi kiểu external; trên Talos issuer là `https://<ip>:6443` (`<ip>` là địa chỉ máy control plane), phải dùng kiểu in-cluster. Lệnh **giữ nguyên** ConfigMap nếu đã có, nên tạo trước là đủ.

`kagent install` còn **xuất được cấu hình thành bộ Helm**: `kagent install --dry-run --output-dir <thư-mục>` sinh ra `install.sh`, `README.md` và 6 file values, không chứa key (cần Helm 3; thư mục đích phải chưa tồn tại).

### So sánh hai cách

| | `kagent install` | Script Helm của repo |
|---|---|---|
| Helm | **bản 3** | bản 3 hoặc 4 |
| Database | dev DB `kagent-postgresql` (`postgres:18-alpine` ghim digest), đăng nhập bằng chứng chỉ Pod, **không có pgvector** → không có memory dài hạn | PostgreSQL `pgvector/pgvector:pg16`, mật khẩu, có pgvector |
| PodSecurity | **không gắn** — phải tự gắn trước | tự gắn `privileged` |
| Issuer | luôn ghi kiểu external | tự nhận đúng kiểu |
| Harness mặc định, gRPC reflection | bật | script bật (chart mặc định tắt) |
| Image guest của Sandbox | để trống | tra đúng digest của bản phát hành |
| Kiểm tra trước khi cài | không | user namespace, issuer, StorageClass, API chứng chỉ |
| Gỡ | `kagent uninstall`: gỡ các chart, CRD, dev DB, `ate-system`, `podcertificate-controller-system`, cả các bó CA `*.ate.dev`; giữ namespace `kagent` | `kagent-cleanup.sh` |

Trên Talos, script là đường ít bẫy hơn; `kagent install` hợp để thử nhanh trên cluster đã nới PodSecurity.

**Bằng chứng:** ✅ lab 10 — Helm 4 làm dry-run lỗi `invalid Helm values or chart input`; không gắn PodSecurity → treo ~5 phút rồi `failed to install substrate-atelet: … context deadline exceeded` (lần cài lỗi kéo dài 339 s); kiểu external → `kubectl ate` báo `invalid bearer token`; chuẩn bị đủ ba việc → vòng 6 `kagent install` 86 s, kiểm tra 82 OK / 0 FAIL; xuất Helm cho `install.sh` + `README.md` + 6 file values, không chứa key, lỗi `export directory already exists` nếu thư mục đã có; dev DB không có `vector`; `kagent uninstall` 41 s sau bản cài trọn (12 s sau lần cài lỗi), giữ namespace `kagent`.

**Kiểm chứng:** docs [`setup/installation`](../upstream/1.0.1/docs/setup/installation.md) (mục `kagent install`), [`operations/export-to-helm`](../upstream/1.0.1/docs/operations/export-to-helm.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/) bước B, C, D.

---

<a id="kiem-tra"></a>

## 5. Kiểm tra sau khi cài

> **Nói đơn giản.** Sau khi cài, chạy một script **chỉ xem, không sửa** để đi một vòng kiểm mọi thứ: đủ chương trình chưa, chạy khoẻ chưa, database đúng chưa, log có lỗi không. Thêm `SMOKE=true` thì nó còn tạo một agent tạm, hỏi thử hai câu, đo thời gian suspend/resume rồi tự xoá.

```mermaid
flowchart LR
    V["kagent-verify.sh"] --> M{"Bản cài nào?<br>INSTALL_MODE=auto"}
    M -->|"có Deployment kagent-postgresql<br>không có StatefulSet kagent-postgres"| CLI["kiểu cli<br>bỏ qua các mục chỉ script mới có"]
    M -->|"còn lại"| SC["kiểu script"]
    CLI --> G["16 nhóm kiểm"]
    SC --> G
    G --> SM{"SMOKE=true?"}
    SM -->|"có"| T["tạo agent tạm, hỏi 2 lượt,<br>đo suspend/resume, rồi xoá"]
```

[`scripts/kagent-verify.sh`](../scripts/kagent-verify.sh) chờ tối đa 180 giây (`WAIT_SECONDS`) cho các Pod ổn định rồi kiểm 16 nhóm: cluster và API chứng chỉ · namespace và PodSecurity · 6 chart đúng phiên bản · 11 CRD · Secret/ConfigMap · Deployment/DaemonSet · WorkerPool · Pod · PostgreSQL (tài khoản, schema, pgvector, đăng nhập bằng từng Secret) · cấu hình controller (image guest của Sandbox, `vectorEnabled`, gRPC reflection; thông tin về xác thực, share, tool server) · log controller **sau khi sẵn sàng** (bỏ qua 30 giây đầu) · sự kiện cảnh báo · cấu hình model, Harness, MCP server, agent · giao diện web · công cụ `kagent` · `kubectl ate`.

Mã thoát: 0 = không lỗi, 1 = có lỗi, 2 = thiếu công cụ hoặc không tới được cluster. Log controller có `connection refused` tới `kagent-api`/`kagent-tool-server` (tool server `kagent-tools`) trong khoảng 15 giây đầu là bình thường: controller bắt đầu làm việc trước khi chính nó và tool server kịp mở cổng.

**Bằng chứng:** ✅ lab 10 vòng 6 — script 91 OK / 0 FAIL, `kagent install` 82 OK / 0 FAIL; `connection refused` lúc khởi động (2026-11-26).

---

<a id="go"></a>

## 6. Gỡ cài đặt

> **Nói đơn giản.** Gỡ là làm ngược thứ tự cài: gỡ kagent trước, rồi Agent Substrate, rồi mới xoá CRD và các thành phần danh tính. Script của repo gỡ sạch cả những thứ Helm hay bỏ sót.

```bash
./scripts/kagent-cleanup.sh                          # hỏi xác nhận trước khi xoá
./scripts/kagent-cleanup.sh -y                       # không hỏi
PURGE_NODE_DATA=true ./scripts/kagent-cleanup.sh -y  # xoá luôn cache /var/lib/ate trên các node
```

```mermaid
flowchart LR
    A["Chart kagent,<br>kagent-crds"] --> B["PostgreSQL thử nghiệm<br>+ Secret"] --> C["CRD kagent<br>(gỡ chốt chặn nếu kẹt)"] --> D["namespace kagent"] --> E["Resource của Agent Substrate"] --> F["Chart Agent Substrate"] --> G["namespace ate-system,<br>podcertificate-controller-system"] --> H["CRD Agent Substrate"] --> I["Quyền sót lại<br>bó CA *.ate.dev"]
```

Tuỳ chọn: `KEEP_SUBSTRATE`, `KEEP_NAMESPACE`, `KEEP_CRDS`, `REMOVE_CLI` (xoá `kagent` và `~/bin/kubectl-ate`), `PURGE_NODE_DATA` (xoá khoảng 480 MB `/var/lib/ate` trên node). Script **không** tắt lại user namespace trên Talos.

Gỡ bằng Helm thường bỏ sót các bó CA `*.ate.dev` và `/var/lib/ate` — script dọn cả hai. Chart Agent Substrate 1.0.0 xoá ổ đĩa `rustfs-data` khi `helm uninstall` (mất snapshot), chart 1.0.1 giữ lại nhờ chú thích `helm.sh/resource-policy: keep`.

**Bằng chứng:** ✅ lab 10 — script đã thử trên cluster trống, bản cài đầy đủ và khi còn agent do người dùng tạo; Helm bỏ sót bó CA và ~480 MB cache. 📄 — chart 1.0.0 xoá, 1.0.1 giữ `rustfs-data` (so bản render của hai chart).

**Kiểm chứng:** docs [`operations/uninstall`](../upstream/1.0.1/docs/operations/uninstall.md) · [`scripts/kagent-cleanup.sh`](../scripts/kagent-cleanup.sh) · lab [10](../labs/10-cai-dat-helm-vs-cli/) bước A.

---

<a id="bay"></a>

## 7. Các bẫy đã gặp

| Bẫy | Triệu chứng | Tránh |
|---|---|---|
| Node tắt user namespace (Talos) | mọi agent kẹt `GoldenActorCrashed` | bật user namespace; script kiểm trước |
| PodSecurity `baseline` | `kagent install` treo ~5 phút rồi `failed to install substrate-atelet: … context deadline exceeded`; sự kiện `violates PodSecurity "baseline:latest": hostPath volumes` | gắn `privileged` cho `kagent` và `ate-system` trước |
| Issuer kiểu external trên Talos | `kubectl ate` báo `invalid bearer token` | script tự nhận; với `kagent install` tạo trước ConfigMap kiểu in-cluster |
| Helm 4 với `kagent install` | `failed to plan Helm export: invalid Helm values or chart input` — không nói gì về Helm | dùng Helm 3 (repo để sẵn ở `.runs/helm3/`) |
| Xuất Helm vào thư mục đã có | `export directory already exists` | xoá thư mục đích trước |
| Thiếu nhãn `ate.dev/api-access=true` | controller lỗi `dial ate-api … context deadline exceeded` | script luôn gắn |
| Model bị ngừng cấp | `gemini-2.5-flash` trả 404 với project mới | mặc định `gemini-3.5-flash-lite` (chương 04) |
| Image guest của Sandbox lệch bản phát hành | docs ghim digest của bản trước | script tra đúng digest |

**Bằng chứng:** ✅ lab 10 — mọi bẫy trong bảng, trừ thiếu nhãn `ate.dev/api-access` (📄, script luôn gắn nên chưa gặp). Bảng "Lỗi gặp khi chạy và cách sửa" của lab 10 ghi chi tiết.

**Kiểm chứng:** lab [10](../labs/10-cai-dat-helm-vs-cli/) · [troubleshooting](troubleshooting.md).

---

## Tóm tắt

- Cần Kubernetes ≥ 1.37, **user namespace** trên node worker (docs không nhắc), StorageClass, PodSecurity `privileged` cho `kagent` và `ate-system`, và đúng cặp kagent 1.0.1 + Agent Substrate 1.0.0.
- Bản cài = PostgreSQL + 6 chart theo thứ tự CRD → danh tính → Agent Substrate → kagent.
- Script của repo kiểm điều kiện trước và tự sửa những chỗ docs thiếu; cài khoảng 1,5 phút.
- `kagent install` trên Talos cần Helm 3, gắn PodSecurity trước và tạo trước ConfigMap issuer kiểu in-cluster; dev DB của nó không có pgvector.
- `kagent-verify.sh` tự nhận kiểu bản cài; `kagent-cleanup.sh` gỡ sạch cả bó CA và (tuỳ chọn) cache node.

**Đọc tiếp:** [chương 04 — Model và provider](04-model-va-provider.md).
