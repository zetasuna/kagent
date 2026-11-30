# 02 — Kiến trúc

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết lại 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Bảng thành phần đối chiếu với cluster homelab đang chạy (bản cài bằng script của repo).

**Đọc xong chương này bạn trả lời được**

1. Một bản cài kagent gồm những thành phần nào, chạy ở namespace nào, mỗi cái làm gì.
2. Một tin nhắn đi qua những chặng nào từ CLI tới model rồi quay lại.
3. Vì sao không ai kết nối thẳng được vào Worker, và mọi kết nối đi ra phải qua đâu.
4. Dữ liệu nằm ở đâu: PostgreSQL, object storage, đĩa của node.
5. Các thành phần tin nhau bằng cách nào (bức tranh chung; chi tiết ở [chương 10](10-bao-mat.md)).

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md) — Harness, AgentTemplate, Agent, revision, Session, Actor.

---

<a id="tong-the"></a>

## 1. Bức tranh tổng thể

Một bản cài kagent có ba tầng:

- **kagent** — mặt điều khiển cho agent và cuộc hội thoại: đọc CRD, biên dịch revision, giữ Session, mở API cho người dùng.
- **Agent Substrate** — runtime chạy sandbox: giữ Worker sẵn sàng, đặt Actor lên Worker, cho Actor ngủ và thức, kiểm soát mạng ra vào.
- **Hạ tầng lưu trữ** — PostgreSQL (dữ liệu của kagent và Substrate), object storage (snapshot), đĩa node (cache).

```mermaid
flowchart LR
    U["Người dùng<br>CLI, UI, A2A, MCP client"]
    subgraph K["namespace kagent"]
        CTRL["kagent-controller<br>cổng 8083"]
        UI["kagent-ui"]
        TOOLS["kagent-tools<br>MCP, 126 tool"]
        PG[("PostgreSQL")]
        subgraph WP["WorkerPool kagent-default"]
            W["Pod Worker<br>chứa các Actor"]
        end
    end
    subgraph S["namespace ate-system"]
        API["ate-api-server"]
        ROUTER["atenet-router<br>lối vào Actor"]
        EGRESS["atenet-egress<br>lối ra của Actor"]
        CRED["k8s-credential-provider"]
        IDP["ate-idp-server"]
        ATELET["atelet<br>DaemonSet trên node"]
        RUSTFS[("rustfs<br>object storage")]
    end
    OUT["Model provider<br>MCP server bên ngoài"]
    U --> CTRL
    U --> UI
    UI --> CTRL
    CTRL --> PG
    CTRL --> API
    CTRL --> ROUTER
    ROUTER --> W
    W --> EGRESS
    EGRESS --> OUT
    EGRESS --> TOOLS
    EGRESS --> CTRL
    CRED -.-> EGRESS
    IDP -.-> EGRESS
    ATELET -.-> W
    W -.->|"snapshot"| RUSTFS
```

Ba điều cần nhớ từ sơ đồ:

1. **Người dùng chỉ nói chuyện với `kagent-controller`.** Mọi chặng sau đó nằm trong runtime; không ai cần biết Actor đang ở Worker nào.
2. **Vào và ra tách hẳn nhau:** vào Actor chỉ qua **router**, ra khỏi Actor chỉ qua **egress gateway**. Hai cổng này là chỗ áp mọi chính sách mạng.
3. **Kể cả lời gọi ngược của agent về kagent** (ghi trạng thái task, đọc Session của mình) cũng đi qua egress gateway rồi mới tới controller.

**Kiểm chứng:** docs [`about/architecture/kagent`](../upstream/1.0.1/docs/about/architecture/kagent.md), [`about/substrate-runtime/sandboxing#how-traffic-reaches-a-sandboxed-actor`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md#how-traffic-reaches-a-sandboxed-actor) · lab [10](../labs/10-cai-dat-helm-vs-cli/) (verify), [11](../labs/11-modelconfig/).

---

<a id="thanh-phan-kagent"></a>

## 2. Thành phần của kagent (namespace `kagent`)

| Thành phần | Loại · image | Việc nó làm |
|---|---|---|
| `kagent-controller` | Deployment ×1 · `kagent/controller:1.0.1` | Theo dõi CRD, biên dịch Agent thành revision và ActorTemplate; mở API HTTP, gRPC, A2A, MCP trên **cùng cổng 8083**; chạy lịch của scheduled run; xoá Session nhàn rỗi |
| `kagent-ui` | Deployment ×1 · `kagent/ui:1.0.1` | Giao diện web (Service cổng 8080), gọi controller |
| `kagent-tools` | Deployment ×1 · `kagent/tools:0.3.0` | kagent-tool-server: một MCP server với 126 tool — Cilium 58, Kubernetes 23, Istio 13, Kubescape 10, Argo 8, Helm 6, Prometheus 5, cùng `shell` (cổng 8084, metrics 8085) |
| `kagent-default` | Deployment ×1 do WorkerPool sinh ra · `substrate/ateworker-gvisor:v1.0.0` | Pod **Worker** chứa các Actor. Bạn không sửa Deployment này mà đổi số Worker trên WorkerPool |
| `kagent-postgres` | StatefulSet ×1 · `pgvector/pgvector:pg16` | PostgreSQL **thử nghiệm** do script của repo dựng, không HA; bản cài thật nên dùng DB ngoài |
| RemoteMCPServer `kagent-api` | tài nguyên, trỏ về `kagent-controller:8083/mcp` | MCP server của chính kagent: agent dùng nó để tạo Session, checkpoint, sandbox, gọi agent khác (`invoke_agent`) |
| Harness `kagent-default`, `codex-default`, `claude-default` | tài nguyên | ba cách chạy dựng sẵn (có khi bật `harnesses.enabled`) |

(✅ đối chiếu trên homelab 2026-11-30; số tool đo ở lab 10, 20.)

Bên trong controller có nhiều việc chạy song song. Nhìn theo đầu vào và đầu ra:

```mermaid
flowchart LR
    subgraph IN["Đầu vào"]
        CRD["CRD trong Kubernetes<br>Agent, Harness, template…"]
        CALL["Lời gọi API ở cổng 8083<br>người dùng và Actor"]
        CLOCK["Đồng hồ<br>lịch chạy, hết hạn Session"]
    end
    C["kagent-controller"]
    subgraph OUT["Đầu ra"]
        AT["ActorTemplate, Actor<br>trên Substrate"]
        DB[("Dòng dữ liệu trong PostgreSQL<br>Session, task, schedule")]
        MSG["Tin nhắn chuyển tới Actor<br>qua router"]
        ST["Status của Agent<br>condition, revision"]
    end
    CRD --> C
    CALL --> C
    CLOCK --> C
    C --> AT
    C --> DB
    C --> MSG
    C --> ST
```

**Kiểm chứng:** docs [`about/architecture/kagent`](../upstream/1.0.1/docs/about/architecture/kagent.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [20](../labs/20-builtin-tools/), [22](../labs/22-subagent/) (`kagent-api`).

---

<a id="thanh-phan-substrate"></a>

## 3. Thành phần của Agent Substrate

Substrate gồm chart riêng (bản 1.0.0, image `v1.0.0`; gateway dùng agentgateway `v1.7.0`, object store rustfs `1.0.3`). Chia theo vai trò:

```mermaid
flowchart TB
    subgraph CP["Điều khiển"]
        API["ate-api-server ×2<br>API của Substrate, quyết định đặt Actor"]
        AC["ate-controller<br>dựng Worker cho WorkerPool"]
    end
    subgraph NODE["Trên từng node worker"]
        ATELET["atelet — DaemonSet<br>dựng sandbox, kéo image, cache /var/lib/ate"]
    end
    subgraph NET["Mạng"]
        R["atenet-router<br>lối vào Actor"]
        E["atenet-egress<br>lối ra, chèn credential"]
    end
    subgraph ID["Danh tính và bí mật"]
        IDP["ate-idp-server ×2<br>ký JWT cho Actor"]
        PC["podcertificate-controller<br>ký chứng chỉ cho pod"]
        KCP["k8s-credential-provider<br>đọc Secret cho gateway"]
    end
    subgraph ST["Lưu trữ"]
        FS[("rustfs<br>bucket ate-snapshots")]
    end
    AC --> API
    R --> API
    E --> KCP
    E --> IDP
    ATELET --> API
```

| Namespace · thành phần | Loại | Việc nó làm |
|---|---|---|
| `ate-system` · `ate-api-server` | Deployment ×2 | API trung tâm của Substrate: ActorTemplate, Actor, Tag, policy; quyết định Actor chạy trên Worker nào |
| `ate-system` · `ate-controller` | Deployment ×1 | Dựng Worker theo WorkerPool, nối với `ate-api-server`. Chạy với cờ `--dns-egress-policy=enforce-in-atunnel` (chặn tên miền không được phép ngay ở bước phân giải, xem mục 5) và bật hai tính năng preview `PerTemplateSnapshotLocation`, `GoldenEgressPolicy` ✅ |
| `ate-system` · `atelet` | DaemonSet trên 2 node worker | Tác tử trên node: dựng sandbox, kéo image vào cache `/var/lib/ate`, cung cấp thiết bị `ate.dev/kvm` cho microVM |
| `ate-system` · `atenet-router` | Deployment ×1 (agentgateway) | Lối vào duy nhất tới Actor |
| `ate-system` · `atenet-egress` | Deployment ×1 (agentgateway, container `agentgateway`) | Lối ra duy nhất: xác định Actor bằng chứng chỉ, áp policy, giải mã HTTPS để đọc request, chèn credential |
| `ate-system` · `k8s-credential-provider` | Deployment ×1 | Đọc Secret Kubernetes khi gateway cần chèn credential (`ate-secret://…`); chỉ phục vụ đúng danh tính của `atenet-egress` ✅ |
| `ate-system` · `ate-idp-server` | Deployment ×2 | Nhà cấp token `https://idp.ate-system.svc`, ký **Actor JWT** ✅ |
| `ate-system` · `rustfs` | Deployment ×1 | Object store S3 chạy trong cluster, giữ snapshot (bucket `ate-snapshots`) |
| `podcertificate-controller-system` · `podcertificate-controller` | Deployment ×1 | Ký PodCertificateRequest, công bố CA |

Các CA được công bố dưới dạng **ClusterTrustBundle** (✅): `servicedns.podcert.ate.dev`, `postgres.podcert.ate.dev`, `podidentity.podcert.ate.dev` và `egress-mitm.ate.dev` — CA mà egress gateway dùng để tự ký chứng chỉ cho đích khi giải mã HTTPS. Gỡ bằng Helm không xoá các bundle này (✅ lab 10). Vì cần PodCertificateRequest và ClusterTrustBundle nên Kubernetes phải từ 1.37.

**Kiểm chứng:** docs [`about/architecture/agent-substrate`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md), [`about/substrate-runtime/identity#the-agent-substrate-plane`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md#the-agent-substrate-plane) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [34](../labs/34-egress-policy/) (cờ DNS).

---

<a id="duong-di-tin-nhan"></a>

## 4. Đường đi của một tin nhắn

```mermaid
sequenceDiagram
    autonumber
    participant U as Người dùng (kagent CLI)
    participant C as kagent-controller
    participant R as atenet-router
    participant A as ate-api-server
    participant W as Worker → Actor
    participant E as atenet-egress
    participant M as API model
    U->>C: tin nhắn tới Agent, contextId = ID Session
    C->>C: xác thực người gọi, kiểm Session thuộc về ai
    C->>R: chuyển tới session-ID.kagent.actors.resources.substrate.ate.dev
    R->>A: khôi phục Actor này, nó đang ở Worker nào?
    A-->>R: Worker X (Actor đã RUNNING)
    R->>W: nối qua mTLS tới listener của Worker X
    W->>E: Actor gọi model (header giữ chỗ)
    E->>M: request đã chèn key thật
    M-->>W: câu trả lời của model
    W-->>U: kết quả đi ngược về qua router và controller
    W->>W: hết lượt: kagent cho Actor ngủ, snapshot ghi ra rustfs
```

1. Người gọi gửi tin tới controller, nhắm vào **Agent**, kèm `contextId` = ID Session.
2. Controller xác thực người gọi theo chế độ đang bật (mặc định `insecure`: tin header `X-User-Id`) và kiểm Session có thuộc người đó không.
3. Controller tìm Actor của Session (`session-<id>` trong atespace trùng namespace) và chuyển request vào Substrate theo địa chỉ `<actor>.<atespace>.actors.resources.substrate.ate.dev`. DNS riêng của Substrate trả địa chỉ đó về **router**, không về Worker nào.
4. Router hỏi `ate-api-server`: khôi phục Actor này và cho biết nó đang ở Worker nào. Vì router hỏi lại **mỗi lần**, Actor giữ nguyên địa chỉ dù ngủ, thức hay chuyển Worker.
5. Router nối tới listener của Worker đó bằng **mTLS**. Listener chỉ nhận kết nối từ router và chỉ chuyển cho Actor đang gán cho Worker này.
6. Engine trong Actor gọi model. Kết nối ra đi qua **egress gateway**; gateway thay header giữ chỗ bằng key thật lấy từ Secret.
7. Câu trả lời quay về người dùng theo đường cũ.
8. Hết lượt, kagent cho Actor ngủ: snapshot ghi ra object storage, chỗ trên Worker được trả lại; Session vẫn `READY`.

Trên homelab, một lượt hỏi đơn giản mất khoảng 1,3 s cả đường đi, trong đó khôi phục Actor ~0,17 s; phần còn lại chủ yếu là thời gian của model (✅ lab 12, 30).

### Lời gọi ngược của Actor về kagent

Trong lúc chạy, engine của agent còn gọi về controller để ghi trạng thái task, lưu memory, đọc Agent và Session của chính nó. Các lời gọi này vào cùng cổng 8083 nhưng được xác thực khác hẳn người dùng:

```mermaid
sequenceDiagram
    participant W as Actor (engine kagent)
    participant E as atenet-egress
    participant I as ate-idp-server
    participant C as kagent-controller
    W->>E: gọi controller, Authorization = token giữ chỗ
    E->>I: xin JWT cho Actor này (theo chứng chỉ)
    I-->>E: JWT sống 5 phút, audience kagent-runtime
    E->>C: request đã thay token giữ chỗ bằng JWT
    C->>C: kiểm chữ ký, issuer, audience, hạn dùng
    C-->>W: chỉ cho đụng tới Agent, Session, task, memory của chính Actor này
```

Actor đã xác thực **không** tạo hay xoá được Session, không dùng được share, không chạm Session khác — kể cả Session khác của cùng Agent. Lab 11 thấy đúng policy của Actor thay header `authorization` gửi tới `kagent-controller:8083` bằng Actor JWT hạn `300s` (✅ lab 11). JWT không nằm trong snapshot.

**Kiểm chứng:** docs [`about/substrate-runtime/sandboxing#how-traffic-reaches-a-sandboxed-actor`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md#how-traffic-reaches-a-sandboxed-actor), [`about/substrate-runtime/identity#agent-runtime-calls`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md#agent-runtime-calls) · lab [11](../labs/11-modelconfig/), [12](../labs/12-agent-dau-tien/), [30](../labs/30-suspend-checkpoint-fork/).

---

<a id="mang"></a>

## 5. Mạng: vào qua router, ra qua egress gateway

### Chiều vào

Substrate tạo một **NetworkPolicy cho mỗi WorkerPool**, chỉ cho router mở kết nối tới pod Worker. Không pod nào khác trong cluster nói chuyện thẳng được với Worker, nên không ai vòng qua được đường định tuyến để chạm vào Actor. Bên trong Worker, mỗi Actor đang chạy có một mạng ảo điểm-điểm riêng, không dùng chung vị trí mạng của pod Worker.

### Chiều ra

Mọi kết nối Actor mở ra ngoài đều đi qua **egress gateway**, và mặc định **chặn hết** — Actor chỉ tới được đích có luật cho phép. Luật không cần viết tay: kagent suy ra từ revision.

```mermaid
flowchart LR
    subgraph W["Pod Worker"]
        A["Actor"]
        T["atunnel<br>phân giải tên cho Actor"]
    end
    A -->|"1. tra tên đích"| T
    T -->|"tên không được phép"| X["Name or service not known<br>request không bao giờ rời Worker"]
    T -->|"tên được phép"| E["atenet-egress"]
    E -->|"2. xác định Actor bằng chứng chỉ<br>3. lấy policy của Actor<br>4. chọn đúng một luật"| D["Đích: model, MCP server…"]
```

1. **Phân giải tên.** Bản cài này bật `--dns-egress-policy=enforce-in-atunnel`: tên miền không được phép bị chặn ngay ở bộ phận atunnel trong pod Worker — chương trình trong Actor thấy `Name or service not known`, request không bao giờ tới gateway (✅ lab 34).
2. **Xác định Actor.** Gateway đọc danh tính SPIFFE từ chứng chỉ client của kết nối, không tin bất cứ thứ gì trong request; không có chứng chỉ thì từ chối.
3. **Lấy policy.** Mỗi Actor có một policy của Substrate do kagent biên dịch (không phải tài nguyên EgressPolicy). Gateway cache policy 10 giây.
4. **Chọn luật.** Đúng một luật áp cho một cặp tên + cổng; tên cụ thể thắng wildcard, cổng cụ thể thắng "mọi cổng"; không luật nào khớp thì chặn.

Tập đích suy ra từ revision gồm: endpoint model (từ ModelConfig), mọi RemoteMCPServer và tool HTTP/SSE mà AgentTemplate gắn, nguồn của skill, collector OpenTelemetry. Agent chỉ có model và MCP mặc định thì policy có đúng hai đích: `kagent-controller:8083` và `generativelanguage.googleapis.com:443` (✅ lab 11). Muốn thêm đích thì dùng **EgressPolicy** — [chương 08](08-sandbox-va-egress.md) nói đầy đủ về luật, wildcard, chèn credential và chẩn đoán.

> **Docs nói khác:** docs tả request bị chặn để lại dòng `http.status=403 … reason=Authorization` trong log gateway. Trên bản cài này, đích không được phép bị chặn từ bước DNS nên **không có dòng log nào** — lần bị chặn không được ghi ở đâu cả (✅ lab 34).

**Kiểm chứng:** docs [`about/substrate-runtime/sandboxing#default-network-posture`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md#default-network-posture), [`about/substrate-runtime/networking-and-egress`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md) · lab [11](../labs/11-modelconfig/), [34](../labs/34-egress-policy/) bước G.

---

<a id="luu-tru"></a>

## 6. Dữ liệu nằm ở đâu

```mermaid
flowchart LR
    subgraph PG["PostgreSQL"]
        K["schema kagent — 25 bảng<br>session, session_task, session_task_event<br>session_share, session_checkpoint<br>agent_revision, scheduled_run, sandbox, memory…"]
        SB["schema substrate — 23 bảng<br>trạng thái của Substrate"]
        X["schema extensions<br>pgvector cho memory"]
    end
    subgraph OS["Object storage — rustfs, bucket ate-snapshots"]
        G["golden snapshot của từng ActorTemplate"]
        L["snapshot gần nhất của từng Actor"]
        T["snapshot được Tag giữ lại<br>(checkpoint)"]
    end
    subgraph N["Đĩa node worker — /var/lib/ate"]
        C["cache image, sandbox assets<br>checkpoint cục bộ của Actor"]
    end
```

- **PostgreSQL** giữ mọi thứ không phải CRD: Session, task và sự kiện của task, share, checkpoint, revision, schedule, sandbox, memory (schema `kagent`, 25 bảng) cùng trạng thái của Substrate (schema `substrate`, 23 bảng); pgvector nằm ở schema `extensions`. Controller dùng hai role tách biệt: một role chủ sở hữu để chạy migration và một role đọc/ghi để phục vụ (✅ homelab).
- **Object storage** giữ snapshot theo đường dẫn `s3://ate-snapshots/kagent/atespaces/<atespace>/actors/<actor-uid>/snapshots/<snapshot-uid>`, trong đó `<actor-uid>` là `metadata.uid` của Actor chứ không phải ID Session (✅ lab 35). Snapshot được checkpoint giữ lại nằm ở `…/atespaces/<atespace>/tags/<tag-uid>` (📄). `helm uninstall substrate` không xoá PVC `rustfs-data`.
- **Đĩa node** (`/var/lib/ate`) giữ cache image, các bản chạy gVisor và checkpoint cục bộ — chính bản này khiến Actor ưu tiên thức dậy trên node cũ ([chương 07](07-runtime.md)). Khoảng 480 MB vẫn còn trên node sau khi gỡ cài đặt; script dọn của repo có `PURGE_NODE_DATA=true` để xoá (✅ lab 10).

**Kiểm chứng:** docs [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục bố cục snapshot), [`about/substrate-runtime/suspend-and-resume#golden-and-per-actor-snapshots`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#golden-and-per-actor-snapshots) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [35](../labs/35-workerpool-sandbox-class/) bước B.

---

<a id="tin-nhau"></a>

## 7. Các thành phần tin nhau bằng cách nào

Có ba vùng tin cậy, mỗi vùng một cơ chế:

```mermaid
flowchart TB
    subgraph K8S["Mặt phẳng Kubernetes"]
        RBAC["RBAC<br>ai được apply Harness, AgentTemplate, Agent"]
    end
    subgraph KA["Mặt phẳng kagent (cổng 8083)"]
        USER["Người dùng: chế độ insecure / trusted-proxy<br>mặc định insecure — tự khai X-User-Id"]
        RT["Actor gọi về: Actor JWT do gateway gắn"]
    end
    subgraph SUB["Mặt phẳng Substrate"]
        SA["ate-api-server nhận token ServiceAccount"]
        MTLS["router ↔ Worker, controller ↔ router: mTLS"]
        CERT["mỗi Actor một chứng chỉ, gateway xác định Actor bằng nó"]
    end
```

- **Kubernetes:** RBAC quyết định ai được tạo/sửa các CRD.
- **kagent:** chế độ xác thực người dùng đặt bằng `config.server.auth.mode` — `insecure` (mặc định: mọi request được nhận, danh tính lấy từ header `X-User-Id`, thiếu thì là `admin@kagent.dev`) hoặc `trusted-proxy` (đọc danh tính từ bearer token mà proxy phía trước đã kiểm). Bản mã nguồn mở có bộ phân quyền **cho phép mọi thao tác** của người dùng đã xác thực. Lời gọi của Actor đi đường riêng bằng Actor JWT như mục 4.
- **Substrate:** xác thực các thành phần của chính nó (token ServiceAccount cho API, mTLS giữa router, Worker và controller), không xác thực người dùng cuối — và chỉ xác thực, **không phân quyền**: ai được cấu hình là người gọi hợp lệ thì gọi được mọi RPC.

Hệ quả bảo mật quan trọng nhất: API gRPC của kagent ghi được cả các CRD, nên ai tới được cổng 8083 ở chế độ `insecure` là chạm được cả hai mặt phẳng. [Chương 10](10-bao-mat.md) phân tích rủi ro và cách cứng hoá.

**Kiểm chứng:** docs [`about/architecture/kagent#two-authorization-planes`](../upstream/1.0.1/docs/about/architecture/kagent.md#two-authorization-planes), [`about/substrate-runtime/identity`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md) (các mục *Controller authentication modes*, *The Agent Substrate plane*) · lab [14](../labs/14-vong-doi-session/) (insecure).

---

<a id="cong"></a>

## 8. Cổng và điểm truy cập

| Điểm | Cổng | Dùng để |
|---|---|---|
| `kagent-controller` | 8083 | **Một cổng cho mọi giao diện**: REST và A2A qua HTTP (`/agents/{namespace}/{name}`), gRPC (`kagent.api.v1.*`, `lf.a2a.v1.A2AService`), MCP (`/mcp`) |
| `kagent-ui` | 8080 | giao diện web (repo mở bằng port-forward) |
| `kagent-tools` | 8084 (`/mcp`), 8085 (metrics) | kagent-tool-server |
| `kagent-postgres` | 5432 | PostgreSQL thử nghiệm |

Lệnh mở nhanh từ máy bạn:

```bash
kubectl -n kagent port-forward svc/kagent-controller 8083:8083   # grpcurl, A2A; CLI kagent tự mở nếu cổng trống
kubectl -n kagent port-forward svc/kagent-ui 8082:8080           # rồi mở http://localhost:8082
```

---

## Tóm tắt

- Ba tầng: **kagent** (controller, UI, tool server — namespace `kagent`), **Agent Substrate** (API, controller, atelet, router, egress gateway, nhà cấp danh tính, rustfs — namespace `ate-system`), **lưu trữ** (PostgreSQL, object storage, đĩa node).
- Người dùng chỉ nói chuyện với `kagent-controller` ở cổng 8083; controller chuyển tin vào Substrate, router hỏi `ate-api-server` để khôi phục Actor và tìm Worker, rồi nối mTLS tới Worker.
- Vào Actor chỉ qua router (NetworkPolicy theo WorkerPool); ra khỏi Actor chỉ qua egress gateway, mặc định chặn, luật suy ra từ revision; bản cài này chặn tên miền không được phép ngay ở bước DNS.
- Actor gọi ngược về kagent bằng Actor JWT do gateway gắn, chỉ chạm được tài nguyên của chính nó.
- Session, task, schedule, memory nằm trong PostgreSQL; snapshot nằm trong object storage; cache và checkpoint cục bộ nằm ở `/var/lib/ate` của node.

**Đọc tiếp:** [chương 03](03-cai-dat.md) — Cài đặt; hoặc đi thẳng vào cách dùng: [chương 04](04-model-va-provider.md) — Model và provider.
