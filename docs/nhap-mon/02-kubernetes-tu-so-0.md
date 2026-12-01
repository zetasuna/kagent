# Nhập môn 2 — Kubernetes từ số 0

> Bài nhập môn cho người chưa từng dùng Kubernetes. Viết 2026-11-30 · Ví dụ là output thật từ cluster homelab của repo (Kubernetes v1.37.1, 3 máy Talos Linux). Không cần đọc tài liệu nào khác trước.

**Đọc xong bài này bạn trả lời được**

1. Kubernetes là gì và vì sao người ta cần nó.
2. Cluster, node, Pod, Deployment, Service, namespace là gì — bằng ví dụ đời thường.
3. "Trạng thái mong muốn" và controller hoạt động thế nào — ý tưởng quan trọng nhất của Kubernetes.
4. Đọc được một file YAML và chạy vài lệnh `kubectl` cơ bản.
5. CRD, Helm, RBAC, PodSecurity là gì — và vì sao kagent cần chúng.

**Cần biết trước:** [nhập môn 1](01-may-tinh-va-container.md) (image, container), và biết gõ lệnh trong terminal (cửa sổ dòng lệnh).

---

<a id="van-de"></a>

## 1. Kubernetes giải quyết vấn đề gì

> **Nói đơn giản.** Một ứng dụng ngày nay thường là **nhiều chương trình nhỏ** chạy trên **nhiều máy**. Phải có ai đó quyết định chương trình nào chạy ở máy nào, chương trình chết thì bật lại, đông khách thì chạy thêm bản sao, cập nhật thì thay dần từng bản để không ai bị gián đoạn. Làm tay những việc này rất mệt và dễ sai. **Kubernetes là "ban quản lý" làm tất cả việc đó tự động**, ngày đêm.

Trước khi có Kubernetes, người vận hành phải tự đăng nhập vào từng máy để cài và chạy phần mềm. Với Kubernetes, bạn chỉ **mô tả** điều mình muốn ("chạy 3 bản sao của chương trình X"), còn Kubernetes tự lo phần thực hiện.

```mermaid
flowchart LR
    subgraph TRUOC["Không có Kubernetes"]
        P1["Người vận hành"] -->|"đăng nhập từng máy,<br>cài, chạy, theo dõi bằng tay"| M1["Máy 1"]
        P1 --> M2["Máy 2"]
        P1 --> M3["Máy 3"]
    end
    subgraph SAU["Có Kubernetes"]
        P2["Người vận hành"] -->|"viết: tôi muốn 3 bản sao<br>của chương trình X"| K["Kubernetes"]
        K -->|"tự xếp chỗ, tự bật lại khi hỏng"| N1["Máy 1"]
        K --> N2["Máy 2"]
        K --> N3["Máy 3"]
    end
```

### Ôn nhanh: container là gì

Kubernetes không chạy chương trình "trần" mà chạy **container**. Nhắc lại hình ảnh ở [nhập môn 1](01-may-tinh-va-container.md):

- **Image** là **thùng hàng đóng gói sẵn** một cỗ máy cùng mọi phụ tùng (chương trình, thư viện, cấu hình mặc định). Thùng được cất trong **registry** — kho hàng như `ghcr.io`, `docker.io`.
- **Container** là **cỗ máy được lắp ra từ thùng đó và đang chạy**, tách biệt với các container khác trên cùng máy (nhưng dùng chung **kernel** — phần lõi hệ điều hành — của máy).

Nhờ đóng gói như vậy, cùng một image chạy giống hệt nhau trên máy bạn, máy chủ hay cluster.

---

<a id="an-du"></a>

## 2. Bảng ẩn dụ: Kubernetes là một khu công nghiệp

Cả bộ tài liệu dùng **một** hình ảnh xuyên suốt để bạn khỏi phải nhớ nhiều kiểu so sánh:

| Thuật ngữ | Hình dung đời thường | Nghĩa kỹ thuật | Trên homelab |
|---|---|---|---|
| **Cluster** | một **khu công nghiệp** | một nhóm máy được quản lý chung | 3 máy |
| **Node** | một **nhà xưởng** trong khu | một máy (thật hoặc ảo) thuộc cluster | `talos-h2s-2pa`, `talos-aoa-pf2`, `talos-6db-877` |
| **Control plane** | **ban quản lý** khu công nghiệp | các thành phần điều khiển cả cluster | chạy trên node `talos-h2s-2pa` |
| **Pod** | một **phòng máy** trong nhà xưởng | đơn vị nhỏ nhất Kubernetes chạy: một hoặc vài container dùng chung mạng và ổ đĩa | `kagent-controller-5cfcd699db-cjmjj` |
| **Container** | **cỗ máy** đặt trong phòng | chương trình đang chạy từ một image | |
| **Deployment** | **đơn đặt hàng** "luôn giữ N phòng máy làm việc X" | giữ đủ số Pod mong muốn, thay Pod hỏng | `kagent-controller` |
| **Service** | **số tổng đài** cố định | địa chỉ ổn định trỏ tới các Pod đang chạy | `kagent-controller` cổng 8083 |
| **Namespace** | **phân khu** có biển tên | nhóm tài nguyên theo tên; ranh giới phân quyền | `kagent`, `ate-system` |
| **YAML manifest** | **phiếu yêu cầu** điền theo mẫu | file văn bản mô tả tài nguyên bạn muốn có | |
| **kubectl** | **bộ đàm** gọi ban quản lý | công cụ dòng lệnh nói chuyện với Kubernetes | |
| **Controller** | **quản đốc đi tuần** | chương trình liên tục so thực tế với phiếu yêu cầu và sửa cho khớp | |
| **CRD** | **mẫu phiếu mới** | thêm một loại tài nguyên mới vào Kubernetes | `Agent`, `Harness` của kagent |
| **Helm** | **bộ lắp đặt trọn gói** | công cụ cài cả bộ tài nguyên một lần | 6 gói của kagent |
| **RBAC** | **thẻ ra vào** có ghi quyền | quy định ai được làm gì với loại tài nguyên nào | |
| **Secret** | **két sắt** | nơi cất mật khẩu, API key | `kagent-gemini` |

---

<a id="cau-truc"></a>

## 3. Từ ngoài vào trong: cluster → node → Pod → container

> **Nói đơn giản.** Khu công nghiệp (cluster) có nhiều nhà xưởng (node). Mỗi nhà xưởng có nhiều phòng máy (Pod). Mỗi phòng có một hoặc vài cỗ máy (container). Ban quản lý (control plane) quyết định phòng nào đặt ở xưởng nào.

```mermaid
flowchart TB
    subgraph CL["Cluster homelab"]
        subgraph N1["Node talos-h2s-2pa — ban quản lý (control plane)"]
            API["API server<br>văn phòng tiếp nhận yêu cầu"]
            ETCD[("etcd<br>sổ cái ghi mọi yêu cầu")]
            SCH["scheduler<br>xếp phòng vào xưởng"]
        end
        subgraph N2["Node talos-aoa-pf2 — worker"]
            P1["Pod kagent-controller"]
            P2["Pod kagent-ui"]
        end
        subgraph N3["Node talos-6db-877 — worker"]
            P3["Pod kagent-default<br>(Worker của kagent)"]
            P4["Pod kagent-postgres"]
        end
    end
```

1. **Node điều khiển** (control plane) chứa "ban quản lý": **API server** nhận mọi yêu cầu, **etcd** là cuốn sổ cái lưu mọi thứ đã được yêu cầu, **scheduler** chọn node cho từng Pod mới.
2. **Node worker** là nơi các Pod của ứng dụng thật sự chạy. Trên mỗi node có một chương trình trực tên **kubelet**, nhận lệnh từ ban quản lý và bật/tắt container.
3. Bạn hầu như không bao giờ chọn tay node cho Pod — scheduler làm việc đó.

Xem các node của homelab — lệnh **chỉ đọc**, không thay đổi gì:

```bash
kubectl get nodes
```

```text
NAME            STATUS   ROLES           VERSION
talos-6db-877   Ready    <none>          v1.37.1
talos-aoa-pf2   Ready    <none>          v1.37.1
talos-h2s-2pa   Ready    control-plane   v1.37.1
```

- `STATUS Ready` — node khoẻ, nhận việc được.
- `ROLES control-plane` — đây là node điều khiển; `<none>` là node worker bình thường.
- `VERSION` — phiên bản Kubernetes trên node.

Xem các Pod của kagent:

```bash
kubectl get pods -n kagent        # -n kagent: chỉ xem trong namespace (phân khu) "kagent"
```

```text
NAME                                 READY   STATUS    RESTARTS   AGE
kagent-controller-5cfcd699db-cjmjj   1/1     Running   0          4h35m
kagent-default-679c58c6cb-hvjxk      1/1     Running   0          4h7m
kagent-postgres-0                    1/1     Running   0          13h
kagent-tools-5b7c6fbcc5-fd6vr        1/1     Running   0          12h
kagent-ui-5999c9c797-v86kw           1/1     Running   0          13h
```

- `READY 1/1` — Pod có 1 container và cả 1 đều sẵn sàng.
- `STATUS Running` — đang chạy. Các trạng thái khác hay gặp: `Pending` (đang chờ chỗ hoặc chờ tải image), `CrashLoopBackOff` (chương trình cứ chết rồi bị bật lại), `Error`.
- `RESTARTS` — số lần container bị khởi động lại; tăng liên tục là có vấn đề.
- Tên Pod có đuôi ngẫu nhiên (`-5cfcd699db-cjmjj`) vì nó do Deployment tạo ra; Pod chết thì Pod mới mang tên khác.

---

<a id="trang-thai-mong-muon"></a>

## 4. Ý tưởng quan trọng nhất: trạng thái mong muốn và controller

> **Nói đơn giản.** Với Kubernetes, bạn **không** ra lệnh từng bước ("bật máy A, rồi chạy B"). Bạn viết một **manifest** (hình dung: phiếu yêu cầu) mô tả kết quả muốn có ("luôn có 3 Pod chạy chương trình X"). Sau đó **controller** (hình dung: quản đốc đi tuần) liên tục so sánh: thấy thực tế khác manifest là sửa ngay — thiếu Pod thì tạo thêm, thừa thì xoá bớt, Pod hỏng thì thay. Bạn chỉ lo manifest, controller lo thực tế.

```mermaid
flowchart LR
    W["Manifest (YAML)<br>trạng thái mong muốn<br>replicas: 3"] --> C{"Controller so sánh<br>mong muốn và thực tế"}
    R["Thực tế<br>đang có 2 Pod chạy"] --> C
    C -->|"thiếu 1"| A["tạo thêm 1 Pod"]
    A --> R
    C -->|"khớp rồi"| OK["không làm gì,<br>vài giây sau kiểm lại"]
    OK --> C
```

Vòng lặp "so sánh → sửa → so sánh lại" này gọi là **reconcile** (đối chiếu), và chương trình làm việc đó gọi là **controller** (bộ điều khiển). Kubernetes có sẵn rất nhiều controller, mỗi cái trông coi một loại tài nguyên.

Điều gì xảy ra khi bạn apply một manifest:

```mermaid
sequenceDiagram
    autonumber
    participant B as Bạn (kubectl)
    participant A as API server
    participant E as etcd (sổ cái)
    participant D as Controller của Deployment
    participant S as Scheduler
    participant K as kubelet trên node worker
    B->>A: kubectl apply -f deployment.yaml
    A->>E: ghi resource: Deployment xin-chao, replicas 3
    D->>A: thấy resource mới, đang có 0 Pod
    D->>A: tạo 3 Pod
    S->>A: chọn node cho từng Pod
    K->>K: tải image, chạy container
    K->>A: báo Pod Running
```

1. `kubectl apply` gửi manifest tới **API server**; resource được ghi vào **etcd**.
2. **Controller** của Deployment thấy resource mới, so với thực tế (0 Pod) và tạo 3 Pod.
3. **Scheduler** chọn node cho từng Pod.
4. **kubelet** trên node đó tải image từ registry và chạy container, rồi báo lại trạng thái.
5. Một Pod chết sau đó? Controller thấy chỉ còn 2, tạo Pod thứ ba mới — không cần ai can thiệp.

Đây cũng chính là cách **kagent** hoạt động: bạn viết manifest "tôi muốn có agent này", controller của kagent lo phần còn lại (chương 01).

---

<a id="yaml"></a>

## 5. Đọc một manifest (file YAML)

> **Nói đơn giản.** YAML là một định dạng văn bản dễ đọc: mỗi dòng là `tên: giá trị`, thụt lề bằng dấu cách để thể hiện "cái này nằm trong cái kia". Mọi manifest gửi Kubernetes đều có cùng bốn phần: **loại** (`kind`), **tên** (`metadata`), **nội dung yêu cầu** (`spec`) và (do Kubernetes tự ghi) **tình trạng thực tế** (`status`).

```yaml
apiVersion: apps/v1          # nhóm và phiên bản API — Deployment thuộc nhóm apps, bản v1
kind: Deployment             # loại resource: Deployment (giữ N Pod)
metadata:                    # thông tin nhận dạng resource
  name: xin-chao             # tên, duy nhất trong namespace
  namespace: default         # namespace chứa resource này
  labels:
    app: xin-chao            # nhãn — như dán sticker để tìm và nhóm tài nguyên
spec:                        # NỘI DUNG YÊU CẦU (trạng thái mong muốn)
  replicas: 3                # luôn giữ 3 Pod
  selector:
    matchLabels:
      app: xin-chao          # Deployment quản lý các Pod mang nhãn này
  template:                  # khuôn để đúc ra từng Pod
    metadata:
      labels:
        app: xin-chao
    spec:
      containers:
        - name: web                                  # tên container trong Pod
          image: docker.io/library/nginx:1.29        # image (hộp cơm) dùng để chạy
          ports:
            - containerPort: 80                      # chương trình nghe ở cổng 80
```

- `apiVersion` + `kind` cho biết đây là **loại resource nào**. kagent thêm các loại resource mới (CRD) như `kind: Agent` với `apiVersion: api.kagent.dev/v1alpha3` — đọc theo đúng cách trên (mục 9).
- `metadata` là phần nhận dạng: `name`, `namespace`, `labels`.
- `spec` là **điều bạn muốn**. Sau khi gửi, Kubernetes ghi thêm phần `status` là **điều đang thật sự xảy ra** — bạn đọc `status` để biết tài nguyên khoẻ không.
- Thụt lề rất quan trọng: lệch một dấu cách là YAML hiểu sai cấu trúc.

---

<a id="kubectl"></a>

## 6. Vài lệnh kubectl đầu tiên

`kubectl` là công cụ dòng lệnh để nói chuyện với Kubernetes. Lệnh có dạng `kubectl <động từ> <loại tài nguyên> [tên] [tuỳ chọn]`.

| Lệnh | Làm gì | Thay đổi cluster? |
|---|---|---|
| `kubectl get pods -n kagent` | liệt kê Pod trong namespace `kagent` | không |
| `kubectl get pods -A` | liệt kê Pod ở **mọi** namespace | không |
| `kubectl describe pod <tên> -n kagent` | xem chi tiết một Pod, kèm các sự kiện gần đây (lý do không chạy được thường nằm ở đây) | không |
| `kubectl logs <tên-pod> -n kagent` | đọc log (nhật ký) chương trình trong Pod | không |
| `kubectl get events -n kagent` | xem sự kiện: Pod được tạo, tải image lỗi, bị chặn… | không |
| `kubectl explain agents.spec` | đọc giải thích từng field của một loại tài nguyên | không |
| `kubectl apply -f file.yaml --dry-run=server` | gửi thử manifest để API server kiểm, **không** tạo gì | không |
| `kubectl apply -f file.yaml` | tạo hoặc cập nhật resource theo manifest | **có** |
| `kubectl delete -f file.yaml` | xoá resource trong manifest | **có** |
| `kubectl port-forward svc/<tên> 8083:8083 -n kagent` | mở đường từ máy bạn vào một Service (mục 7) | không (chỉ mở kết nối tạm) |

Thói quen tốt của người làm DevOps: **đọc trước, sửa sau**. Dùng `get`, `describe`, `logs` để hiểu tình hình; thử `--dry-run=server` trước khi `apply` thật.

---

<a id="service"></a>

## 7. Service và port-forward: gọi vào một chương trình trong cluster

> **Nói đơn giản.** Pod có thể chết và được thay bằng Pod mới ở địa chỉ khác. Nếu ai cũng gọi thẳng địa chỉ Pod thì mỗi lần thay Pod là đứt liên lạc. **Service** giống **số tổng đài cố định**: bạn gọi số tổng đài, tổng đài nối tới phòng máy nào đang trực. Còn từ máy tính của bạn (nằm ngoài khu công nghiệp) muốn gọi vào thì dùng **port-forward** — một đường dây nóng tạm thời.

```mermaid
flowchart LR
    L["Máy tính của bạn<br>localhost:8083"] -->|"kubectl port-forward<br>(đường dây nóng tạm)"| S["Service kagent-controller<br>cổng 8083<br>(số tổng đài cố định)"]
    S --> P["Pod kagent-controller-…<br>(phòng máy đang trực)"]
    O["Pod khác trong cluster"] -->|"gọi tên<br>kagent-controller.kagent.svc.cluster.local"| S
```

- Bên trong cluster, chương trình gọi Service bằng **tên miền** dạng `<tên-service>.<namespace>.svc.cluster.local`, ví dụ `kagent-controller.kagent.svc.cluster.local`. Tên đầy đủ này quan trọng: chương 05 kể chuyện dùng tên ngắn làm agent mất tool.
- **Cổng** (port) là số phân biệt các dịch vụ trên cùng một địa chỉ — giống số máy lẻ của tổng đài. Controller của kagent nghe ở cổng 8083, giao diện web ở 8080.
- Lệnh mở port-forward tới kagent (các lab dùng suốt):

```bash
kubectl -n kagent port-forward svc/kagent-controller 8083:8083
# giữ cửa sổ này mở; ở cửa sổ khác, gọi http://localhost:8083 là tới controller
```

---

<a id="namespace"></a>

## 8. Namespace: chia khu công nghiệp thành phân khu

> **Nói đơn giản.** Namespace là **phân khu có biển tên**. Mỗi phân khu có danh sách tài nguyên riêng, nên hai đội có thể cùng đặt tên `web` mà không đụng nhau. Quyền cũng hay được cấp theo phân khu: người của đội A chỉ được vào phân khu A.

- Tên tài nguyên chỉ cần duy nhất **trong** một namespace.
- Hầu hết lệnh cần `-n <namespace>`; quên thì `kubectl` dùng namespace `default`.
- Bản cài kagent dùng 3 namespace: `kagent` (controller, giao diện, các Worker chạy agent), `ate-system` (Agent Substrate — lớp chạy sandbox), `podcertificate-controller-system` (cấp chứng chỉ).
- Namespace **không** phải bức tường kín tuyệt đối — nó là ranh giới để đặt tên và phân quyền. Mạng giữa các namespace vẫn thông nhau trừ khi có NetworkPolicy (mục 12) chặn.

---

<a id="crd"></a>

## 9. Mở rộng Kubernetes: CRD và controller riêng

> **Nói đơn giản.** Kubernetes biết sẵn các loại resource như Pod, Deployment, Service — nhưng không biết "Agent" là gì. **CRD** (Custom Resource Definition — định nghĩa tài nguyên tuỳ chỉnh) là cách **thêm một loại resource mới** vào Kubernetes (hình dung: in thêm một mẫu phiếu mới). Có CRD rồi thì cần một **controller chuyên trách** đọc loại resource đó và làm việc: đó là controller riêng của phần mềm. kagent = một bộ CRD mới + controller của kagent.

```mermaid
flowchart LR
    CRD["CRD: dạy Kubernetes<br>loại resource Agent"] --> API["API server<br>giờ hiểu kind: Agent"]
    U["Bạn: kubectl apply<br>manifest Agent"] --> API
    API --> E[("etcd")]
    KC["kagent controller<br>(quản đốc chuyên trách)"] -->|"theo dõi resource Agent"| API
    KC -->|"làm việc thật:<br>dựng agent, báo trạng thái"| OUT["agent chạy được"]
```

Sau khi cài kagent, Kubernetes biết thêm 8 loại tài nguyên — lệnh chỉ đọc:

```bash
kubectl api-resources --api-group=api.kagent.dev
```

```text
NAME                   SHORTNAMES   APIVERSION                NAMESPACED   KIND
agents                              api.kagent.dev/v1alpha3   true         Agent
agenttemplates                      api.kagent.dev/v1alpha3   true         AgentTemplate
egresspolicies                      api.kagent.dev/v1alpha3   true         EgressPolicy
harnesses                           api.kagent.dev/v1alpha3   true         Harness
modelconfigs           mc           api.kagent.dev/v1alpha3   true         ModelConfig
modelproviderconfigs   mprov        api.kagent.dev/v1alpha3   true         ModelProviderConfig
remotemcpservers       rmcps        api.kagent.dev/v1alpha3   true         RemoteMCPServer
sandboxtemplates                    api.kagent.dev/v1alpha3   true         SandboxTemplate
```

- `APIVERSION api.kagent.dev/v1alpha3` — nhóm API (CRD) của kagent, bản `v1alpha3`. Chữ **alpha** nghĩa là CRD vẫn có thể còn thay đổi ở các bản sau.
- `NAMESPACED true` — mỗi resource nằm trong một namespace.
- `SHORTNAMES` — tên viết tắt: `kubectl get mc` = `kubectl get modelconfigs`.

Tài nguyên tạo từ CRD gọi là **custom resource** (tài nguyên tuỳ chỉnh). Bạn dùng chúng y như tài nguyên có sẵn: `kubectl get agents.api.kagent.dev`, `kubectl apply -f agent.yaml`, `kubectl describe`… Chương 01 giải thích từng loại của kagent.

---

<a id="helm"></a>

## 10. Helm: cài cả bộ một lần

> **Nói đơn giản.** Một phần mềm như kagent gồm hàng chục resource (Deployment, Service, CRD, quyền…). Apply từng manifest bằng tay thì quá mệt. **Helm** là **bộ lắp đặt trọn gói**: gói sẵn tất cả manifest thành một **chart**, bạn chỉ cần chọn vài tuỳ chọn (**values**) rồi bấm cài. Mỗi lần cài là một **release**, có thể nâng cấp hoặc gỡ cả bộ.

```mermaid
flowchart LR
    CH["Chart kagent<br>(gói chứa mọi manifest mẫu)"] --> H["helm install / upgrade"]
    V["values.yaml<br>(tuỳ chọn của bạn:<br>bật Harness, chọn model…)"] --> H
    H -->|"điền values vào template,<br>apply mọi manifest cùng lúc"| K["Kubernetes"]
    K --> R["Release kagent<br>(một lần cài, nâng cấp/gỡ được)"]
```

Các release đang cài trên homelab — lệnh chỉ đọc:

```bash
helm list -A        # -A: ở mọi namespace
```

```text
NAME               NAMESPACE                          CHART
kagent             kagent                             kagent-1.0.1
kagent-crds        kagent                             kagent-crds-1.0.1
substrate          ate-system                         substrate-1.0.0
substrate-atelet   ate-system                         substrate-atelet-1.0.0
substrate-crds     ate-system                         substrate-crds-1.0.0
substrate-podcert  podcertificate-controller-system   substrate-podcert-1.0.0
```

Bản cài kagent gồm 6 release như trên (kèm `metallb`, `traefik` của chính homelab, không thuộc kagent). Script cài đặt của repo gọi Helm giúp bạn (chương 03).

---

<a id="quyen"></a>

## 11. Ai được làm gì: RBAC, ServiceAccount, PodSecurity

> **Nói đơn giản.** Trong khu công nghiệp, không phải ai cũng được vào mọi nơi. **RBAC** là hệ thống **thẻ ra vào**: thẻ ghi rõ được làm gì (xem, tạo, xoá) với loại resource nào, ở namespace nào. Chương trình chạy trong Pod cũng cần thẻ — gọi là **ServiceAccount**. Còn **PodSecurity** là **quy định an toàn của namespace**: Pod trong namespace đó được phép làm những việc nguy hiểm tới mức nào.

**RBAC** (Role-Based Access Control — phân quyền theo vai trò) gồm hai mảnh:

- **Role / ClusterRole** — danh sách quyền, ví dụ "được xem và tạo Pod". Role chỉ trong một namespace; ClusterRole áp cho cả cluster.
- **RoleBinding / ClusterRoleBinding** — gắn danh sách quyền đó cho một người hay một ServiceAccount.
- `cluster-admin` là **chìa khoá vạn năng**: làm gì cũng được. Tool server cài sẵn của kagent (`kagent-tools`) mặc định được cấp quyền tương đương — chương 05 và 10 nói vì sao đó là rủi ro lớn.

**ServiceAccount** là "thẻ nhân viên" của chương trình: khi một Pod gọi API của Kubernetes, nó trình thẻ này, và RBAC quyết định thẻ được làm gì.

**PodSecurity** đặt mức an toàn cho cả namespace bằng một nhãn:

| Mức | Ý nghĩa |
|---|---|
| `restricted` | chặt nhất: Pod chỉ được làm những việc an toàn |
| `baseline` | chặn các việc nguy hiểm phổ biến (gắn thư mục của máy chủ vào Pod, thêm quyền đặc biệt…) — Talos Linux đặt mặc định mức này |
| `privileged` | không chặn gì |

Một namespace có thể đặt ba mức riêng: **chặn** (`enforce`), **cảnh báo** (`warn`) và **ghi nhận** (`audit`). Ví dụ thật: gửi thử Deployment ở mục 5 vào namespace `default` bằng `--dry-run=server`, API server trả lời `would violate PodSecurity "restricted:latest": allowPrivilegeEscalation != false …` nhưng vẫn nhận phiếu — Talos **cảnh báo** theo mức `restricted` mà chỉ **chặn** theo mức `baseline`.

Kagent cần một số thành phần làm "việc nguy hiểm" hợp lệ (dựng sandbox, đọc thư mục của máy chủ), nên hai namespace `kagent` và `ate-system` phải đặt `privileged`. Đặt sai thì cài đặt treo vài phút rồi thất bại — chương 03.

---

<a id="tai-nguyen-khac"></a>

## 12. Những tài nguyên khác bạn sẽ gặp

| Tài nguyên | Hình dung | Dùng để | Ví dụ trong kagent |
|---|---|---|---|
| **DaemonSet** | mỗi nhà xưởng **một người trực** | chạy đúng một Pod trên mỗi node | `atelet` — dựng sandbox trên từng node |
| **StatefulSet** | phòng máy có **số hiệu cố định**, giữ hồ sơ riêng | Pod cần tên cố định và ổ đĩa riêng (database) | `kagent-postgres-0` |
| **PersistentVolumeClaim (PVC)** | **đơn thuê kho** | xin một ổ đĩa không mất khi Pod chết | ổ đĩa của PostgreSQL, của kho snapshot |
| **StorageClass** | **loại kho** cho thuê | cách cluster cấp ổ đĩa | cần có để cài kagent |
| **ConfigMap** | **bảng thông báo** | cấu hình dạng văn bản cho chương trình | prompt dùng chung của agent |
| **Secret** | **két sắt** | mật khẩu, API key | `kagent-gemini` giữ API key Gemini |
| **NetworkPolicy** | **hàng rào** giữa các phòng | cho/chặn kết nối mạng giữa các Pod | chỉ router mới vào được Worker |
| **Probe (readiness)** | **hỏi thăm** "sẵn sàng chưa?" | Kubernetes chỉ gửi việc cho Pod trả lời "sẵn sàng" | agent BYO phải trả lời ở cổng 8081 |
| **Label / selector** | **sticker** và cách **lọc theo sticker** | nhóm và tìm tài nguyên | `-l ate.dev/worker-pool=kagent-default` |
| **Event** | **sổ nhật ký** của ban quản lý | ghi lại chuyện vừa xảy ra với tài nguyên | lý do Pod bị chặn |

---

<a id="noi-sang-kagent"></a>

## 13. Nối sang kagent

| Bạn vừa học | kagent dùng nó thế nào | Đọc ở |
|---|---|---|
| CRD + controller | `Agent`, `Harness`, `AgentTemplate`… là CRD; controller của kagent biến chúng thành agent chạy được | chương 01 |
| Trạng thái mong muốn | bạn viết manifest Agent; `status` cho biết agent hỏng ở tầng nào | chương 01 |
| Deployment, Pod | controller, giao diện, tool server, và các **Worker** chứa agent đều là Pod | chương 02 |
| Service, cổng 8083, port-forward | mọi giao diện của kagent đi qua một cổng | chương 02, 12 |
| Namespace | agent chỉ thấy tài nguyên cùng namespace; namespace là ranh giới chia sẻ bí mật | chương 01, 10 |
| Helm, PodSecurity | 6 chart; hai namespace cần `privileged` | chương 03 |
| RBAC, ServiceAccount | tool server có quyền cluster-admin — rủi ro lớn nhất | chương 05, 10 |
| Secret | API key nằm trong Secret, không bao giờ vào agent | chương 04 |

Điều khác biệt lớn: kagent **không** chạy mỗi agent thành một Deployment như ứng dụng thường. Nó dùng một lớp riêng tên **Agent Substrate** để mỗi Session (cuộc trò chuyện) chạy trong một **Actor** riêng (hình dung: phòng có khoá) và được **suspend** khi rảnh — chương 01 giải thích bằng chính hình ảnh khu công nghiệp ở trên.

---

## Tóm tắt

- Kubernetes là **ban quản lý** tự động chạy, theo dõi và sửa ứng dụng trên nhiều máy.
- **Cluster** (khu công nghiệp) → **node** (nhà xưởng) → **Pod** (phòng máy) → **container** (cỗ máy chạy từ image).
- Bạn viết **manifest YAML** (phiếu yêu cầu) mô tả điều muốn có; **controller** liên tục đối chiếu và sửa thực tế cho khớp.
- **Service** là số tổng đài cố định; **port-forward** là đường dây nóng từ máy bạn vào cluster; **namespace** là phân khu.
- **CRD** thêm loại resource mới — kagent dùng cách này; **Helm** cài cả bộ; **RBAC**, **ServiceAccount**, **PodSecurity** quyết định ai và cái gì được làm gì.

**Tham khảo thêm (tiếng Anh):** [Kubernetes concepts](https://kubernetes.io/docs/concepts/) · [kubectl quick reference](https://kubernetes.io/docs/reference/kubectl/quick-reference/) · [Helm](https://helm.sh/docs/intro/using_helm/).

**Đọc tiếp:** [Nhập môn 3 — AI agent từ số 0](03-ai-agent-tu-so-0.md).
