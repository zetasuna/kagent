# 02 — Kiến trúc

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Bảng thành phần đối chiếu với cluster homelab đang chạy.

**Đọc xong chương này bạn trả lời được**

1. Một bản cài kagent gồm những chương trình nào, chạy ở namespace (phân khu) nào, mỗi cái làm gì.
2. Một tin nhắn đi qua những chặng nào từ máy bạn tới model AI rồi quay lại.
3. Vì sao không ai đi thẳng vào được Worker chứa agent, và mọi chuyến đi ra ngoài phải qua đâu.
4. Dữ liệu nằm ở đâu: cơ sở dữ liệu, object storage, ổ đĩa của máy.
5. Các thành phần tin nhau bằng cách nào.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md) (các khái niệm và bảng hình ảnh), [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md) (DNS, TLS, gateway), [nhập môn 5](nhap-mon/05-luu-tru-can-ban.md) (database, object storage).

---

<a id="tong-the"></a>

## 1. Bức tranh tổng thể

> **Nói đơn giản.** Một bản cài kagent có ba tầng. Tầng **kagent** (hình dung: văn phòng công ty) nhận các resource cấu hình, giữ dữ liệu các Session trong PostgreSQL và tiếp người dùng. Tầng **Agent Substrate** (hình dung: ban quản lý toà nhà) giữ các **Worker** luôn sẵn sàng, xếp **Actor** vào Worker, suspend/resume Actor, và đặt **router** ở cửa vào cùng **egress gateway** ở cửa ra. Tầng **lưu trữ** gồm PostgreSQL và object storage.

```mermaid
flowchart LR
    U["Người dùng<br>CLI, giao diện web, chương trình khác"]
    subgraph K["namespace kagent — văn phòng công ty"]
        CTRL["kagent-controller<br>cổng 8083"]
        UI["kagent-ui<br>giao diện web"]
        TOOLS["kagent-tools<br>126 tool (MCP)"]
        PG[("PostgreSQL<br>sổ sách")]
        subgraph WP["WorkerPool kagent-default"]
            W["Pod Worker<br>chứa các Actor"]
        end
    end
    subgraph S["namespace ate-system — Agent Substrate"]
        API["ate-api-server<br>xếp Actor"]
        ROUTER["atenet-router<br>lễ tân cổng vào"]
        EGRESS["atenet-egress<br>egress gateway"]
        CRED["k8s-credential-provider<br>đọc Secret"]
        IDP["ate-idp-server<br>cấp JWT"]
        ATELET["atelet<br>người trực mỗi nhà xưởng"]
        RUSTFS[("rustfs<br>object storage")]
    end
    OUT["Model AI, MCP server bên ngoài"]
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
    W -.->|"cất snapshot"| RUSTFS
```

Ba điều cần nhớ từ sơ đồ:

1. **Người dùng chỉ nói chuyện với `kagent-controller`.** Mọi chặng sau đó nằm bên trong; không ai cần biết Actor của mình đang ở Worker nào.
2. **Vào và ra tách hẳn nhau:** vào Actor chỉ qua **router**, ra khỏi Actor chỉ qua **egress gateway**. Hai cửa này là chỗ áp mọi quy định về mạng.
3. **Kể cả khi agent gọi ngược về controller** (ghi kết quả, đọc thông tin Session của mình) cũng phải đi qua egress rồi mới tới controller.

**Bằng chứng:** ✅ lab 10 (kiểm tra sau cài) — đủ các thành phần như sơ đồ; ✅ lab 11 — lời gọi ngược của agent về controller đi qua egress gateway.

**Kiểm chứng:** docs [`about/architecture/kagent`](../upstream/1.0.1/docs/about/architecture/kagent.md), [`about/substrate-runtime/sandboxing#how-traffic-reaches-a-sandboxed-actor`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md#how-traffic-reaches-a-sandboxed-actor) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [11](../labs/11-modelconfig/).

---

<a id="thanh-phan-kagent"></a>

## 2. Thành phần của kagent (namespace `kagent`)

> **Nói đơn giản.** Phần kagent (hình dung: văn phòng công ty) có: **controller** làm gần như mọi việc (vừa là quản đốc vừa là tiếp tân), một giao diện web, một **tool server** cho agent mượn tool, **PostgreSQL** (cơ sở dữ liệu), và **WorkerPool** chứa các Worker — nơi các Actor của agent chạy.

| Thành phần | Loại · image | Việc nó làm |
|---|---|---|
| `kagent-controller` | Deployment ×1 · `kagent/controller:1.0.1` | Theo dõi các resource (CRD), biên dịch Agent thành revision; mở mọi cửa giao tiếp — web, gRPC, A2A, MCP — trên **cùng cổng 8083**; chạy scheduled run; xoá Session bỏ quên |
| `kagent-ui` | Deployment ×1 · `kagent/ui:1.0.1` | Giao diện web (Service cổng 8080), gọi controller |
| `kagent-tools` | Deployment ×1 · `kagent/tools:0.3.0` | Tool server **kagent-tool-server**: một MCP server có 126 tool — Cilium 58, Kubernetes 23, Istio 13, Kubescape 10, Argo 8, Helm 6, Prometheus 5, cùng `shell` (cổng 8084, số liệu ở 8085) |
| `kagent-default` | Deployment ×1 do WorkerPool sinh ra · `substrate/ateworker-gvisor:v1.0.0` | Pod **Worker** chứa các Actor. Bạn không sửa Deployment này mà đổi số Worker trên WorkerPool |
| `kagent-postgres` | StatefulSet ×1 · `pgvector/pgvector:pg16` | Cơ sở dữ liệu PostgreSQL **thử nghiệm** do script của repo dựng, không có dự phòng; dùng thật thì nên dùng database bên ngoài |
| RemoteMCPServer `kagent-api` | resource, trỏ về `kagent-controller:8083/mcp` | MCP server của chính kagent: agent dùng nó để mở Session, tạo checkpoint, tạo Sandbox, gọi agent khác (`invoke_agent`) |
| Harness `kagent-default`, `codex-default`, `claude-default` | resource | ba Harness dựng sẵn (có khi bật `harnesses.enabled`) |

Bên trong controller có nhiều việc chạy song song. Nhìn theo đầu vào và đầu ra:

```mermaid
flowchart LR
    subgraph IN["Đầu vào"]
        CRD["Resource trong Kubernetes<br>Agent, Harness, AgentTemplate…"]
        CALL["Lời gọi ở cổng 8083<br>từ người dùng và từ agent"]
        CLOCK["Đồng hồ<br>scheduled run, hạn của Session"]
    end
    C["kagent-controller"]
    subgraph OUT["Đầu ra"]
        AT["ActorTemplate, Actor<br>trên Agent Substrate"]
        DB[("Dòng mới trong PostgreSQL<br>Session, câu hỏi, schedule")]
        MSG["Tin nhắn chuyển tới Actor<br>qua router"]
        ST["Trạng thái của Agent<br>condition, revision"]
    end
    CRD --> C
    CALL --> C
    CLOCK --> C
    C --> AT
    C --> DB
    C --> MSG
    C --> ST
```

**Bằng chứng:** ✅ 2026-11-30 — bảng thành phần, số replica và image đọc từ cluster đang chạy; ✅ lab 10, 20 — 126 tool chia theo nhóm; ✅ lab 22 — `kagent-api` trỏ về `:8083/mcp`, có `invoke_agent`.

**Kiểm chứng:** docs [`about/architecture/kagent`](../upstream/1.0.1/docs/about/architecture/kagent.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [20](../labs/20-builtin-tools/), [22](../labs/22-subagent/).

---

<a id="thanh-phan-substrate"></a>

## 3. Thành phần của Agent Substrate

> **Nói đơn giản.** Agent Substrate (hình dung: ban quản lý toà nhà) chia thành năm nhóm: **điều phối** (`ate-api-server` quyết định Actor đặt ở Worker nào), **atelet** trên mỗi node (dựng sandbox, tải image), **router và egress gateway** (cửa vào, cửa ra), **nhóm danh tính** (cấp chứng chỉ, cấp JWT, đọc Secret), và **object storage** (lưu snapshot của các Actor).

```mermaid
flowchart TB
    subgraph CP["Điều phối"]
        API["ate-api-server ×2<br>trung tâm, quyết định đặt Actor"]
        AC["ate-controller<br>dựng Worker theo WorkerPool"]
    end
    subgraph NODE["Ở mỗi node worker"]
        ATELET["atelet — DaemonSet<br>dựng sandbox, tải image, cache /var/lib/ate"]
    end
    subgraph NET["Cửa ra vào"]
        R["atenet-router — lễ tân cổng vào"]
        E["atenet-egress — egress gateway<br>chèn credential"]
    end
    subgraph ID["Nhóm danh tính"]
        IDP["ate-idp-server ×2<br>cấp JWT cho Actor"]
        PC["podcertificate-controller<br>cấp thẻ (chứng chỉ) cho Pod"]
        KCP["k8s-credential-provider<br>đọc Secret cho egress gateway"]
    end
    subgraph ST["Object storage"]
        FS[("rustfs<br>bucket ate-snapshots")]
    end
    AC --> API
    R --> API
    E --> KCP
    E --> IDP
    ATELET --> API
```

Agent Substrate cài bằng các chart riêng (bản 1.0.0, image `v1.0.0`; router và egress gateway dùng phần mềm agentgateway `v1.7.0`, object storage rustfs `1.0.3`).

| Namespace · thành phần | Loại | Việc nó làm |
|---|---|---|
| `ate-system` · `ate-api-server` | Deployment ×2 | Trung tâm của Agent Substrate: giữ ActorTemplate, Actor, Tag, quy định mạng; quyết định Actor đặt ở Worker nào |
| `ate-system` · `ate-controller` | Deployment ×1 | Dựng Worker theo WorkerPool. Chạy với cờ `--dns-egress-policy=enforce-in-atunnel` — chặn tên miền không được phép ngay ở bước phân giải DNS (mục 5) — và bật hai tính năng thử nghiệm `PerTemplateSnapshotLocation`, `GoldenEgressPolicy` |
| `ate-system` · `atelet` | DaemonSet — mỗi node worker một bản | Atelet: dựng sandbox, tải image về cache `/var/lib/ate`, cung cấp thiết bị `ate.dev/kvm` cho máy ảo nhỏ (microVM) |
| `ate-system` · `atenet-router` | Deployment ×1 (phần mềm agentgateway) | Router: cửa vào duy nhất tới các Actor |
| `ate-system` · `atenet-egress` | Deployment ×1 (agentgateway, container tên `agentgateway`) | Egress gateway: nhận diện Actor bằng chứng chỉ, áp quy định, giải mã HTTPS để đọc yêu cầu, chèn credential |
| `ate-system` · `k8s-credential-provider` | Deployment ×1 | Đọc Secret (Secret của Kubernetes, gọi bằng đường dẫn dạng `ate-secret://…`) khi egress gateway cần chèn credential; chỉ phục vụ đúng egress gateway `atenet-egress` |
| `ate-system` · `ate-idp-server` | Deployment ×2 | Cấp **Actor JWT** cho các Actor; issuer là `https://idp.ate-system.svc` |
| `ate-system` · `rustfs` | Deployment ×1 | Object storage kiểu S3 chạy ngay trong cluster, cất snapshot (bucket `ate-snapshots`) |
| `podcertificate-controller-system` · `podcertificate-controller` | Deployment ×1 | Ký chứng chỉ cho Pod, công bố danh sách nơi cấp (CA) |

Danh sách các **CA** (nơi cấp chứng chỉ — [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#tls)) được công bố dưới dạng **ClusterTrustBundle** (bó tin cậy dùng chung cho cả cluster): `servicedns.podcert.ate.dev`, `postgres.podcert.ate.dev`, `podidentity.podcert.ate.dev` và `egress-mitm.ate.dev` — CA mà egress gateway dùng để tự ký chứng chỉ khi giải mã HTTPS. Gỡ cài đặt bằng Helm không xoá các bó này. Vì Agent Substrate cần chứng chỉ cho Pod và ClusterTrustBundle nên Kubernetes phải từ bản 1.37.

**Bằng chứng:** ✅ 2026-11-30 — bảng thành phần đọc từ cluster; cờ `--dns-egress-policy=enforce-in-atunnel` và hai tính năng thử nghiệm đọc từ tham số chạy của `ate-controller`; `k8s-credential-provider` chỉ phục vụ `atenet-egress` và nơi cấp JWT `https://idp.ate-system.svc` đọc từ tham số chạy; 4 ClusterTrustBundle. ✅ lab 10 — gỡ bằng Helm để lại các bó này. ✅ lab 34 — tác dụng của cờ DNS.

**Kiểm chứng:** docs [`about/architecture/agent-substrate`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md), [`about/substrate-runtime/identity#the-agent-substrate-plane`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md#the-agent-substrate-plane) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [34](../labs/34-egress-policy/).

---

<a id="duong-di-tin-nhan"></a>

## 4. Đường đi của một tin nhắn

> **Nói đơn giản.** Bạn gửi tin nhắn cho một **Agent**. Controller kiểm bạn là ai, tìm **Actor** của Session, rồi chuyển tin cho **router**. Router hỏi `ate-api-server` "Actor này đang ở Worker nào" — nếu Actor đang suspend thì `ate-api-server` resume nó — rồi đưa tin tận nơi. Agent trong sandbox suy nghĩ, cần gọi model thì đi qua **egress gateway** (egress gateway chèn API key thật vào). Trả lời xong, Actor được suspend.

```mermaid
sequenceDiagram
    autonumber
    participant U as Bạn (kagent CLI)
    participant C as kagent-controller
    participant R as atenet-router (lễ tân)
    participant A as ate-api-server (điều phối)
    participant W as Worker → Actor
    participant E as atenet-egress (egress gateway)
    participant M as API model
    U->>C: tin nhắn tới Agent, contextId = mã Session
    C->>C: kiểm người gọi là ai, Session có phải của họ
    C->>R: chuyển tới session-ID.kagent.actors.resources.substrate.ate.dev
    R->>A: resume Actor này, nó đang ở Worker nào?
    A-->>R: Worker X (Actor đã chạy)
    R->>W: nối mTLS tới cửa của Worker X
    W->>E: agent gọi model, kèm placeholder
    E->>M: yêu cầu đã gắn key thật
    M-->>W: câu trả lời của model
    W-->>U: kết quả đi ngược về qua router và controller
    W->>W: hết lượt: ghi snapshot `/data` lưu vào object storage, suspend Actor
```

1. Bạn gửi tin tới controller, nhắm vào **Agent**, kèm `contextId` = mã Session (cuộc trò chuyện).
2. Controller **xác thực** bạn theo chế độ đang bật — mặc định `insecure`: tin luôn tên bạn tự khai trong dòng `X-User-Id` — và kiểm Session có thuộc về bạn không.
3. Controller tìm Actor của Session (`session-<id>`, với `<id>` là mã Session, trong atespace trùng tên namespace) và chuyển tin vào Agent Substrate theo địa chỉ `<actor>.<atespace>.actors.resources.substrate.ate.dev` (`<actor>` là tên Actor). DNS riêng của Agent Substrate trả địa chỉ đó về **router**, không về Worker nào.
4. Router hỏi ate-api-server: resume Actor này và cho biết nó ở Worker nào. Vì router hỏi lại **mỗi lần**, Actor giữ nguyên "địa chỉ" dù được suspend, resume hay chuyển Worker.
5. Router nối tới cửa của Worker bằng **mTLS** (hai bên cùng trình chứng chỉ — [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#tls)). Cửa Worker chỉ nhận người từ router và chỉ chuyển cho đúng Actor đang ở đó.
6. Harness trong sandbox gọi model. Yêu cầu đi ra qua **egress gateway**; egress gateway thay placeholder bằng key thật lấy từ Secret.
7. Câu trả lời quay về bạn theo đường cũ.
8. Hết lượt, kagent suspend Actor: ghi snapshot `/data` vào object storage, trả chỗ trong Worker; Session vẫn `READY`.

Trên homelab, một câu hỏi đơn giản mất khoảng 1,3 giây cả đường đi, trong đó resume Actor khoảng 0,17 giây; phần còn lại chủ yếu là thời gian model suy nghĩ.

### Khi agent gọi ngược về controller

> **Nói đơn giản.** Trong lúc làm việc, agent còn phải gọi về controller để ghi kết quả, lưu memory, đọc thông tin Session của mình. Nó không có ServiceAccount — nên egress gateway **cấp cho nó một JWT sống 5 phút**, chỉ có giá trị cho đúng Actor đó.

```mermaid
sequenceDiagram
    participant W as Actor agent (harness kagent)
    participant E as atenet-egress (egress gateway)
    participant I as ate-idp-server (phòng cấp vé)
    participant C as kagent-controller
    W->>E: gọi controller, kèm token giả
    E->>I: xin token cho Actor này (dựa trên chứng chỉ của Actor)
    I-->>E: JWT sống 5 phút, ghi "dành cho kagent-runtime"
    E->>C: yêu cầu đã thay token giả bằng token thật
    C->>C: kiểm chữ ký, nơi cấp, người nhận, hạn dùng
    C-->>W: chỉ cho đụng tới Agent, Session, câu hỏi, memory của chính Actor này
```

Actor đã có token **không** mở hay xoá được Session, không dùng được đường chia sẻ, không chạm Session khác — kể cả của cùng Agent. Token không nằm trong snapshot của Actor.

**Bằng chứng:** ✅ lab 12, 30 — câu hỏi đơn giản 1,3 s, resume Actor ~0,17 s; ✅ lab 11 — policy của Actor thay header `authorization` gửi tới `kagent-controller:8083` bằng Actor JWT hạn `300s`. 📄 — các chặng router/DNS/mTLS và giới hạn của token theo docs.

**Kiểm chứng:** docs [`about/substrate-runtime/sandboxing#how-traffic-reaches-a-sandboxed-actor`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md#how-traffic-reaches-a-sandboxed-actor), [`about/substrate-runtime/identity#agent-runtime-calls`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md#agent-runtime-calls) · lab [11](../labs/11-modelconfig/), [12](../labs/12-agent-dau-tien/), [30](../labs/30-suspend-checkpoint-fork/).

---

<a id="mang"></a>

## 5. Mạng: vào qua router, ra qua egress gateway

> **Nói đơn giản.** **Chiều vào:** chỉ **router** được mở kết nối tới Worker; Pod khác trong cluster có muốn cũng không vào được. **Chiều ra:** mặc định **cấm đi đâu cả**; chỉ những đích có trong danh sách mới được đi. Danh sách đó không cần viết tay — kagent tự lập từ AgentTemplate (model nào, tool nào thì cho tới đúng đích đó). Ở bản cài này, đích không có trong danh sách bị chặn ngay ở bước **phân giải DNS**: agent không tra ra địa chỉ, nên yêu cầu không bao giờ tới egress gateway.

### Chiều vào

Agent Substrate tạo một **NetworkPolicy** (hàng rào — [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#tai-nguyen-khac)) cho mỗi WorkerPool, chỉ cho router mở kết nối tới Worker. Bên trong Worker, mỗi Actor đang chạy có một mạng ảo riêng, không dùng chung vị trí mạng của Pod Worker.

### Chiều ra

```mermaid
flowchart LR
    subgraph W["Pod Worker (toà nhà)"]
        A["Actor"]
        T["atunnel<br>phân giải DNS cho Actor"]
    end
    A -->|"1. phân giải tên nơi muốn tới"| T
    T -->|"tên không được phép"| X["Name or service not known<br>yêu cầu không bao giờ rời Worker"]
    T -->|"tên được phép"| E["atenet-egress (egress gateway)"]
    E -->|"2. nhận diện Actor bằng chứng chỉ<br>3. lấy egress policy của Actor<br>4. chọn đúng một quy tắc"| D["Nơi tới: model, MCP server…"]
```

1. **Phân giải DNS.** Bản cài bật chế độ `enforce-in-atunnel`: tên miền không được phép bị chặn ngay ở bộ phận **atunnel** trong Worker — chương trình trong sandbox thấy lỗi `Name or service not known` (không tra ra tên), yêu cầu không bao giờ tới egress gateway.
2. **Nhận diện Actor.** Egress gateway đọc danh tính trên chứng chỉ của kết nối, không tin bất cứ lời khai nào trong yêu cầu; không có chứng chỉ thì từ chối.
3. **Lấy policy.** Mỗi Actor có một egress policy do kagent lập (không phải resource EgressPolicy). Egress gateway cache policy trong 10 giây.
4. **Chọn quy tắc.** Đúng một quy tắc áp cho một cặp tên + cổng; tên cụ thể thắng tên có dấu `*`, cổng cụ thể thắng "mọi cổng"; không quy tắc nào khớp thì chặn.

Danh sách tự lập gồm: địa chỉ model (từ ModelConfig), mọi MCP server và tool web mà AgentTemplate gắn, nơi tải skill, nơi nhận số liệu giám sát. Agent chỉ có model và tool mặc định thì danh sách có đúng hai đích: `kagent-controller:8083` và `generativelanguage.googleapis.com:443`. Muốn thêm đích thì dùng resource **EgressPolicy** — chương 08.

> **Docs nói khác:** docs tả yêu cầu bị chặn để lại dòng nhật ký `http.status=403 … reason=Authorization` ở egress gateway. Trên bản cài này, nơi không được phép bị chặn từ bước phân giải DNS nên **không có dòng nhật ký nào** — lần bị chặn không được ghi ở đâu cả.

**Bằng chứng:** ✅ lab 34 — chặn ở bước DNS, `Name or service not known`, không có dòng 403 ở gateway; ✅ lab 11 — danh sách của agent mặc định có đúng 2 nơi. 📄 — hàng rào chiều vào, cách chọn quy tắc, thời gian nhớ 10 giây.

**Kiểm chứng:** docs [`about/substrate-runtime/sandboxing#default-network-posture`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md#default-network-posture), [`about/substrate-runtime/networking-and-egress`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md) · lab [11](../labs/11-modelconfig/), [34](../labs/34-egress-policy/) bước G.

---

<a id="luu-tru"></a>

## 6. Dữ liệu nằm ở đâu

> **Nói đơn giản.** Có ba chỗ cất: **PostgreSQL** (hình dung: sổ sách) cho mọi thứ dạng bản ghi — Session, câu hỏi, scheduled run, memory; **object storage** (hình dung: nhà kho) cho snapshot của các Actor; và **cache trên ổ đĩa mỗi node** để resume Actor nhanh hơn.

```mermaid
flowchart LR
    subgraph PG["PostgreSQL — sổ sách"]
        K["schema kagent — 25 bảng<br>session, câu hỏi và sự kiện, chia sẻ,<br>checkpoint, revision, schedule, sandbox, memory"]
        SB["schema substrate — 23 bảng<br>trạng thái của Agent Substrate"]
        X["schema extensions<br>pgvector cho memory"]
    end
    subgraph OS["Object storage — rustfs, bucket ate-snapshots"]
        G["golden snapshot của từng ActorTemplate"]
        L["snapshot gần nhất của từng Actor"]
        T["snapshot được giữ lại bằng Tag<br>(checkpoint)"]
    end
    subgraph N["Ổ đĩa mỗi node worker — /var/lib/ate"]
        C["cache image, runtime gVisor,<br>checkpoint cục bộ của snapshot"]
    end
```

- **PostgreSQL** giữ mọi thứ không phải resource: Session, câu hỏi và sự kiện, chia sẻ, checkpoint, revision, schedule, sandbox, memory (schema `kagent`, 25 bảng) cùng trạng thái của Agent Substrate (schema `substrate`, 23 bảng); pgvector nằm ở schema `extensions`. Controller dùng hai tài khoản tách biệt: một tài khoản **chủ** để tạo/sửa bảng và một tài khoản **đọc/ghi** để làm việc hằng ngày.
- **Object storage** giữ snapshot theo đường dẫn `s3://ate-snapshots/kagent/atespaces/<atespace>/actors/<actor-uid>/snapshots/<snapshot-uid>`, trong đó `<actor-uid>` là mã riêng của Actor (`metadata.uid`), **không phải** mã Session. Snapshot được checkpoint giữ lại nằm ở `…/atespaces/<atespace>/tags/<tag-uid>`. `helm uninstall substrate` không xoá ổ đĩa `rustfs-data`.
- **Ổ đĩa của node** (`/var/lib/ate`) giữ cache image, runtime gVisor và checkpoint cục bộ của snapshot — chính checkpoint cục bộ này khiến Actor hay được resume ở node cũ (chương 07). Khoảng 480 MB vẫn còn trên node sau khi gỡ cài đặt; script dọn của repo có `PURGE_NODE_DATA=true` để xoá.

**Bằng chứng:** ✅ homelab — 25 + 23 bảng, schema `extensions`, hai tài khoản database; ✅ lab 35 — đường dẫn snapshot và `<actor-uid>` khác mã Session; ✅ lab 10 — ~480 MB còn lại trên node, `PURGE_NODE_DATA`. 📄 — đường dẫn của snapshot có Tag.

**Kiểm chứng:** docs [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục bố cục snapshot), [`about/substrate-runtime/suspend-and-resume#golden-and-per-actor-snapshots`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#golden-and-per-actor-snapshots) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [35](../labs/35-workerpool-sandbox-class/) bước B.

---

<a id="tin-nhau"></a>

## 7. Các thành phần tin nhau bằng cách nào

> **Nói đơn giản.** Có ba "cửa kiểm soát" khác nhau. **Cửa Kubernetes** kiểm ai được apply resource (bằng **RBAC**). **Cửa kagent** kiểm ai được nói chuyện với agent — và ở bản cài mặc định, cửa này **mở toang**: ai cũng tự khai mình là ai được. **Cửa Agent Substrate** chỉ cho các thành phần nội bộ có chứng chỉ hợp lệ nói chuyện với nhau.

```mermaid
flowchart TB
    subgraph K8S["Cửa Kubernetes"]
        RBAC["RBAC — thẻ ra vào<br>ai được apply Harness, AgentTemplate, Agent"]
    end
    subgraph KA["Cửa kagent (cổng 8083)"]
        USER["Người dùng: chế độ insecure hoặc trusted-proxy<br>mặc định insecure — tự khai X-User-Id"]
        RT["Agent gọi về: Actor JWT do egress gateway cấp"]
    end
    subgraph SUB["Cửa Agent Substrate"]
        SA["ate-api-server nhận token ServiceAccount của Kubernetes"]
        MTLS["router ↔ Worker, controller ↔ router: mTLS"]
        CERT["mỗi Actor một chứng chỉ, egress gateway nhận diện Actor bằng nó"]
    end
```

- **Kubernetes:** RBAC quyết định ai được tạo/sửa các resource.
- **kagent:** chế độ xác thực người dùng đặt bằng `config.server.auth.mode` — `insecure` (mặc định: nhận mọi yêu cầu, tên lấy từ dòng `X-User-Id`, thiếu thì là `admin@kagent.dev`) hoặc `trusted-proxy` (đọc tên từ token mà một cổng đăng nhập phía trước đã kiểm). Bản mã nguồn mở **cho phép mọi thao tác** của người đã xác thực. Agent gọi về thì đi đường riêng bằng JWT như mục 4.
- **Agent Substrate:** chỉ kiểm danh tính của các thành phần nội bộ (token ServiceAccount, mTLS), không kiểm người dùng cuối — và chỉ **kiểm danh tính, không phân quyền**: ai được cấu hình là người gọi hợp lệ thì gọi được mọi chức năng.

Hệ quả bảo mật lớn nhất: API của kagent ghi được cả các resource, nên ai tới được cổng 8083 ở chế độ `insecure` là chạm được cả hai cửa. Chương 10 phân tích và đưa cách siết.

**Bằng chứng:** ✅ lab 14 — chế độ `insecure` tin lời tự khai. 📄 — các chế độ xác thực, bộ phân quyền "cho phép tất cả", cách Agent Substrate xác thực theo docs.

**Kiểm chứng:** docs [`about/architecture/kagent#two-authorization-planes`](../upstream/1.0.1/docs/about/architecture/kagent.md#two-authorization-planes), [`about/substrate-runtime/identity`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md) (các mục *Controller authentication modes*, *The Agent Substrate plane*) · lab [14](../labs/14-vong-doi-session/).

---

<a id="cong"></a>

## 8. Cổng và điểm truy cập

| Điểm | Cổng | Dùng để |
|---|---|---|
| `kagent-controller` | 8083 | **Một cổng cho mọi cách giao tiếp**: web và A2A qua HTTP (`/agents/{namespace}/{name}`), gRPC (`kagent.api.v1.*`, `lf.a2a.v1.A2AService`), MCP (`/mcp`) |
| `kagent-ui` | 8080 | giao diện web |
| `kagent-tools` | 8084 (`/mcp`), 8085 (số liệu) | tool server kagent-tool-server |
| `kagent-postgres` | 5432 | PostgreSQL thử nghiệm |

Mở port-forward từ máy bạn ([nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#service)):

```bash
kubectl -n kagent port-forward svc/kagent-controller 8083:8083   # cho grpcurl, A2A; CLI kagent tự mở nếu cổng trống
kubectl -n kagent port-forward svc/kagent-ui 8082:8080           # rồi mở http://localhost:8082 trên trình duyệt
```

**Bằng chứng:** ✅ 2026-11-30 — cổng của các Service đọc từ cluster; ✅ lab 11–14 — CLI tự mở port-forward tạm khi cổng 8083 trống.

---

## Tóm tắt

- Ba tầng: **kagent** (controller, giao diện, tool server — namespace `kagent`), **Agent Substrate** (ate-api-server, atelet, router, egress gateway, nhóm danh tính, object storage — namespace `ate-system`), **lưu trữ** (PostgreSQL, object storage, ổ đĩa node).
- Bạn chỉ nói chuyện với `kagent-controller` ở cổng 8083; controller chuyển tin cho router, router hỏi ate-api-server để resume Actor và tìm Worker, rồi nối mTLS tới đó.
- Vào Actor chỉ qua router; ra khỏi Actor chỉ qua egress gateway, mặc định cấm, danh sách tự lập từ AgentTemplate; bản cài này chặn ngay ở bước phân giải DNS và không để lại dấu vết.
- Agent gọi về controller bằng JWT 5 phút do egress gateway cấp, chỉ chạm được việc của chính nó.
- Session, schedule, memory ở PostgreSQL; snapshot Actor ở object storage; cache ở `/var/lib/ate` của node.

**Đọc tiếp:** [chương 03 — Cài đặt](03-cai-dat.md); hoặc đi thẳng vào cách dùng: [chương 04 — Model và provider](04-model-va-provider.md).
