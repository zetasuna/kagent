# 10 — Bảo mật

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Phần đã kiểm ở lab 10–14, 20–28, 30–35, 40–44, 50–51; đăng nhập OIDC thật chưa thử (chỉ render chart).

**Đọc xong chương này bạn trả lời được**

1. Ai có thể làm gì với một bản cài mặc định, và vì sao cổng 8083 là điểm nhạy cảm nhất.
2. Agent bị dụ dỗ (prompt injection) thì chạm được tới đâu: mạng, bí mật, Kubernetes.
3. Các lớp cách ly (gVisor, NetworkPolicy, egress gateway) đổi lại những gì.
4. Dữ liệu nhạy cảm nằm ở đâu: Session, memory, đầu ra của Sandbox.
5. Một bản cài dùng chung cho nhiều đội (mỗi đội một namespace) tách được tới đâu.
6. Cần làm gì trước khi đưa kagent vào môi trường nhiều người dùng chung.

**Cần đọc trước:** [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md) (xác thực ≠ phân quyền, token, TLS, quyền tối thiểu), [nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md#rui-ro) (prompt injection), [chương 02](02-kien-truc.md#tin-nhau) (các cửa kiểm soát), [chương 05](05-tool-mcp-subagent-skill.md#tool-server) (tool server), [chương 08](08-sandbox-va-egress.md) (egress).

---

<a id="moi-de-doa"></a>

## 1. Mô hình mối đe doạ: kẻ xấu vào bằng cửa nào, lấy được gì

> **Nói đơn giản.** Nghĩ về bảo mật bằng ba câu hỏi: **ai có thể vào** (cửa nào), **họ chạm được gì** (tài sản nào), và **lớp nào chặn họ**. Với kagent có ba kiểu kẻ xấu chính: người tới được **cổng 8083** của controller; **tài liệu có lệnh độc** mà agent đọc phải (**prompt injection** — [nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md#rui-ro)); và người được phép sửa cấu hình agent trong một namespace.

```mermaid
flowchart LR
    subgraph AT["Kẻ tấn công"]
        X1["Người tới được cổng 8083<br>(trong cluster, qua port-forward)"]
        X2["Nội dung độc trong dữ liệu agent đọc<br>(prompt injection)"]
        X3["Người sửa được Agent/SandboxTemplate<br>trong một namespace"]
    end
    subgraph ASSET["Tài sản"]
        A1["Cluster Kubernetes<br>(qua tool server)"]
        A2["API key của model, credential MCP"]
        A3["Session, memory của người khác"]
        A4["Mạng nội bộ, Internet"]
    end
    X1 -->|"insecure: tự khai danh tính"| A3
    X1 -->|"gRPC ghi được resource CRD"| A4
    X2 -->|"agent gọi tool cluster-admin"| A1
    X2 -.->|"bị chặn: key nằm ở egress gateway"| A2
    X3 -->|"chọn mọi EgressPolicy cùng namespace"| A2
```

Ba câu hỏi định hướng:

- **Ai tới được API của controller (cổng 8083)?** Ở cấu hình mặc định, người tới được cổng là làm được mọi thứ (mục 2).
- **Agent chạm được gì?** Mạng: chỉ những đích tự lập từ revision + EgressPolicy. Bí mật: không — key nằm ở egress gateway. Kubernetes API: không trực tiếp — nhưng **tool** của agent thì có thể (tool server cluster-admin).
- **Dữ liệu nằm đâu?** Secret trong Kubernetes; Session, memory, câu trả lời trong PostgreSQL; `/data` (kể cả đầu ra của Sandbox) trong snapshot ở object storage.

Prompt injection là rủi ro chính của agent có tool ghi: mọi lớp bên dưới nhằm **giới hạn thiệt hại** khi agent bị dắt mũi.

---

<a id="mat-phang-nguoi-dung"></a>

## 2. Phía người dùng: cổng 8083

> **Nói đơn giản.** Cổng 8083 của controller giống **quầy tiếp tân** của kagent. Ở chế độ mặc định `insecure`, ai tới quầy cũng **tự xưng tên** và được phục vụ như người đó — không kiểm tra gì. Tệ hơn, quầy này **làm mọi việc cho bất kỳ ai**, kể cả sửa AgentTemplate và EgressPolicy — **không qua RBAC** của Kubernetes. Chế độ `trusted-proxy` thì đòi **vé** (token) nhưng chỉ đọc tên ghi trên vé, **không kiểm con dấu** (chữ ký) — tự viết vé là vào được; nó chỉ an toàn khi đứng sau một **người soát vé thật** (cổng đăng nhập) và không ai đi vòng được tới quầy.

### Xác thực — "bạn là ai"

**Xác thực** (authentication) là kiểm "bạn là ai"; **phân quyền** (authorization) là kiểm "bạn được làm gì" ([nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#xac-thuc)). Chế độ xác thực đặt bằng `config.server.auth.mode`:

| Chế độ | Danh tính lấy từ đâu | An toàn khi |
|---|---|---|
| `insecure` (**mặc định**) | header `X-User-Id` hoặc tham số `user_id` trên địa chỉ (tham số thắng ở `/mcp` và A2A qua HTTP; gRPC-web của giao diện chỉ đọc header); không có thì là `admin@kagent.dev`; header `Authorization` bị bỏ qua — **người gọi tự chọn danh tính** | chỉ homelab |
| `trusted-proxy` | một trường (claim) trong bearer token (`userIdClaim`, mặc định `sub`; thiếu claim đó thì lùi về `sub`) — **không kiểm chữ ký**: token tự viết cũng được nhận; **có** kiểm hạn `exp` (docs nói không), không kiểm `nbf`; thiếu token → `Unauthenticated` | mọi đường vào đều qua một cổng đăng nhập đã kiểm token (ví dụ oauth2-proxy) |
| ServiceAccount (đặt thêm `config.server.auth.serviceAccount.authority`; đã thử cùng `trusted-proxy`) | token ServiceAccount có audience `kagent-invocation`; controller hỏi Kubernetes (TokenReview), lấy `username` và `groups` | chương trình tự động trong cluster |

Bật oauth2-proxy của chart **không** tự đổi `auth.mode`: đăng nhập trình duyệt và xác thực controller là hai ranh giới riêng. oauth2-proxy của chart chỉ đứng trước **giao diện web** (kiểm đăng nhập, chuyển token đã kiểm vào trong, cho token có sẵn đi qua) — Service `kagent-controller` vẫn là một cửa riêng mà mọi Pod trong cluster tới được, phải chặn bằng NetworkPolicy:

```mermaid
flowchart LR
    B["Trình duyệt"] -->|"đăng nhập OIDC"| P["oauth2-proxy<br>soát vé thật"]
    P -->|"token đã kiểm"| UI["kagent-ui"]
    UI --> C["kagent-controller :8083<br>trusted-proxy: chỉ đọc tên trên vé"]
    X["Pod bất kỳ trong cluster"] -->|"token tự viết<br>vẫn được nhận"| C
    NP["NetworkPolicy:<br>chỉ cho UI vào 8083"] -.->|"phải chặn đường này"| X
```

Token ServiceAccount được kiểm thật: sai audience hay token giả đều bị từ chối. Controller **nhớ kết quả TokenReview ~25–30 s** — token của ServiceAccount vừa xoá vẫn dùng được chừng ấy thời gian.

Ở `trusted-proxy`, CLI `kagent` **không dùng được** (không có chỗ khai bearer token); gRPC reflection cũng đòi token (token tự viết là đủ); `SystemService/GetVersion` vẫn trả lời khi không có token.

### Phân quyền: cho phép tất cả

Bản mã nguồn mở cài bộ phân quyền **cho phép mọi thao tác** của người đã xác thực, ở cả hai chế độ. Thêm nữa, API gRPC của kagent **ghi được** Harness, AgentTemplate, EgressPolicy (trang Policies của giao diện web dùng đường này) mà không qua RBAC của Kubernetes:

```mermaid
flowchart LR
    U["Người dùng thường<br>không có quyền RBAC nào"] -->|"kubectl apply Agent"| K8S["Kubernetes API<br>RBAC: từ chối"]
    U -->|"gRPC tới cổng 8083<br>X-User-Id: bất kỳ"| C["kagent-controller<br>phân quyền: cho phép tất cả"]
    C -->|"ghi resource bằng quyền của controller"| CRD[("AgentTemplate<br>EgressPolicy, Harness")]
    C --> S[("Session, share,<br>memory của mọi người")]
```

Hệ quả: ai tới được 8083 là tự cấp quyền ra mạng, đổi AgentTemplate của agent, đọc Session của người khác được.

### "Người tạo" không phải ranh giới bảo mật

Session, Sandbox, checkpoint, schedule gắn với người tạo; người khác đọc nhận `NotFound`. Nhưng ở `insecure`:

- `kagent agent session list --user-id khach@example.com` trống — nhưng `ListSessions` với `allCreators: true` dưới danh tính `khach` **thấy Session của admin**.
- Gửi `x-user-id: admin@kagent.dev` là đọc được task của admin, không cần token; schedule và Sandbox cũng vậy.

Ở `trusted-proxy` và ServiceAccount, người tạo được lưu dạng **mã mờ** `base64(chế độ).base64(danh tính)` — ví dụ `base64("trusted-proxy:")` + email, hay `base64("kubernetes:<authority>")` + UID của ServiceAccount; ở `insecure` là nguyên chuỗi tự khai. Hệ quả: **đổi chế độ xác thực là mọi người mất quyền với Session cũ** (không ai thấy nữa); quay về `insecure` thì ai khai đúng mã mờ là đọc được Session tạo ở `trusted-proxy`.

Cửa MCP của kagent (`/mcp`, cùng cổng) dùng chung cách xác thực: ở `insecure` gọi được `invoke_agent`, mở Session, tạo checkpoint, Sandbox với danh tính tự khai. Giao diện web cũng không chặn được: nginx của nó xoá các header `x-auth-request-*` giả mạo nhưng để `X-User-Id` đi qua.

API còn để lộ nhiều hơn docs kể (23 service gRPC): người dùng bất kỳ tạo/xoá được SandboxTemplate, liệt kê **mọi** namespace của cluster (`ListNamespaces`) và thấy Actor — tức mã Session — của người khác (`ListSubstrateActors`). Phần được bảo vệ: service riêng của runtime (`kagent.runtime.v1.BootstrapService` đòi credential của Actor), và `GetModelConfig` không trả giá trị key. **Đừng mở cổng 8083 (và giao diện web) ra ngoài cluster.**

**Bằng chứng:** ✅ lab 14 — `allCreators` lộ Session của admin, khai `x-user-id` là đọc được; ✅ lab 28 — schedule; ✅ lab 33 — Sandbox; ✅ lab 41 — `kagent apply --user-id khach@…` sửa được AgentTemplate dù `kubectl auth can-i` trả `no` (ghi bằng field manager `app` của controller); ✅ lab 42 — tạo/xoá SandboxTemplate qua gRPC, `ListNamespaces` và `ListSubstrateActors` dưới danh tính khác, `BootstrapService` từ chối người gọi thường; ✅ lab 43 — `/mcp` với `X-User-Id` tự khai; ✅ lab 40 — `X-User-Id` đi qua giao diện web; ✅ lab 50 — `insecure` bỏ qua `Authorization`, `user_id` thắng ở `/mcp` nhưng không ở gRPC-web; `trusted-proxy` nhận token tự viết, từ chối token hết hạn, claim `email` thắng `sub`, Session cũ mất chủ khi đổi chế độ, CLI không dùng được, `GetVersion` công khai; ServiceAccount: audience `kagent-invocation`, đệm 25–30 s; oauth2-proxy (render chart, không cài IdP) chỉ đứng trước giao diện. 📄 — đăng nhập OIDC thật.

**Kiểm chứng:** docs [`about/substrate-runtime/identity#the-kagent-control-plane`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md#the-kagent-control-plane), [`#creator-ownership`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md#creator-ownership), [`ui/reverse-proxy#oauth2-proxy`](../upstream/1.0.1/docs/ui/reverse-proxy.md#oauth2-proxy) · lab [14](../labs/14-vong-doi-session/) bước B, [28](../labs/28-scheduled-runs/) bước E, [33](../labs/33-sandbox/) bước G, [50](../labs/50-auth-identity/) bước B, E, F, H.

---

<a id="runtime"></a>

## 3. Phía runtime: Actor gọi về controller

> **Nói đơn giản.** Khi agent gọi về controller (ghi kết quả, lưu memory), nó cầm một **JWT sống 5 phút** do egress gateway cấp. JWT này chỉ mở được **dữ liệu của chính Actor đó** — không mở được Session khác, kể cả của cùng Agent.

Lời gọi của agent về controller dùng **Actor JWT** do egress gateway chèn: sống 5 phút, ghi "dành cho" (audience) `kagent-runtime`, buộc vào Session hiện tại của Actor. Actor chỉ chạm được Agent, Session, task, memory của **chính nó** — không tạo/xoá Session, không dùng share, không chạm Session khác kể cả của cùng Agent. Controller kiểm chữ ký, issuer, người nhận, hạn dùng và không lùi về cách xác thực người dùng.

Issuer phải khớp giữa hai chart: `config.substrate.actorJwtIssuer` của kagent và `ateApi.actorJWTIssuer` của Agent Substrate, mặc định `https://idp.ate-system.svc` — đổi thì đổi cùng nhau. Nâng cấp phải nâng controller và image runtime cùng lúc.

Ngoài JWT cho controller, egress gateway còn cấp **Actor token cho dịch vụ khác** khi ModelConfig, RemoteMCPServer hay EgressPolicy đặt `actorJwt` ([chương 04](04-model-va-provider.md#credential)): ký ES256, `iss` `https://idp.ate-system.svc`, `sub` `actor/<atespace>/session-<mã>`, claim `actor.ate.dev` (atespace, tên và UID của Actor), mặc định sống 900 s. Dịch vụ nhận token hỏi được "agent nào đang gọi" qua `AgentIdentityService/ResolveAgentIdentity` (token phải có audience `kagent-agent-info`): câu trả lời gồm namespace, tên, UID, nhãn, Session, revision — **và cả annotation `kubectl.kubernetes.io/last-applied-configuration`**, tức toàn bộ manifest của Agent. Đừng để gì nhạy cảm trong manifest Agent.

**Bằng chứng:** ✅ lab 11 — policy của Actor thay header `authorization` gửi tới `kagent-controller:8083` bằng Actor JWT `300s`; ✅ lab 50 — gọi dịch vụ chỉ dành cho runtime (`MemoryService/AddSession`) không có Actor token → `PermissionDenied … runtime actor identity is required`, kể cả ở `insecure`; Actor token cho dịch vụ khác (mock LLM nhận được): ES256, issuer, `sub`, 900 s; `ResolveAgentIdentity` trả cả manifest. 📄 — phạm vi chi tiết của JWT runtime, các bước kiểm, issuer phải khớp.

**Kiểm chứng:** docs [`about/substrate-runtime/identity#agent-runtime-calls`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md#agent-runtime-calls) · lab [11](../labs/11-modelconfig/), [50](../labs/50-auth-identity/) bước B, D.

---

<a id="danh-tinh"></a>

## 4. Danh tính trong Agent Substrate

> **Nói đơn giản.** Mỗi Actor có **chứng chỉ** riêng (hình dung: chứng minh thư điện tử). Egress gateway nhận diện Actor bằng chứng chỉ đó, **không tin lời tự khai** trong yêu cầu — nên agent không giả làm agent khác được. Nhưng Agent Substrate chỉ **xác thực**, không **phân quyền**: thành phần nào có chứng chỉ hay token hợp lệ là gọi được mọi chức năng.

- Mỗi Actor có chứng chỉ riêng (danh tính theo chuẩn **SPIFFE** — một chuẩn đặt "số căn cước" cho chương trình) gắn với atespace; egress gateway xác định Actor bằng chứng chỉ, không tin nội dung yêu cầu.
- Các CA được công bố dưới dạng ClusterTrustBundle: `servicedns.podcert.ate.dev`, `postgres.podcert.ate.dev`, `podidentity.podcert.ate.dev`, `egress-mitm.ate.dev`; `ate-idp-server` ký JWT bằng bộ khoá `actor-id-jwt-pool`, issuer `https://idp.ate-system.svc`.
- `k8s-credential-provider` (thành phần đọc Secret) chỉ phục vụ đúng danh tính SPIFFE của `atenet-egress`, có chính sách theo namespace (`credentialProvider.namespacePolicies`): atespace nào được đọc Secret của namespace nào. Thiếu chính sách thì Agent Substrate từ chối **cả Secret của chính namespace đó** — agent vẫn `Ready` nhưng mọi lượt gọi model lỗi `403 Forbidden`, log của `k8s-credential-provider` ghi `credential request denied: atespace not permitted for namespace` ([mục 11](#nhieu-doi)).
- API của Agent Substrate xác thực bằng token ServiceAccount theo cấu hình issuer. Controller kagent nói chuyện bằng mTLS nên vẫn chạy khi issuer cấu hình sai; chỉ chương trình dùng token như `kubectl ate` bị từ chối.
- Agent Substrate **chỉ xác thực, không phân quyền**: ai được cấu hình là người gọi hợp lệ thì gọi được mọi chức năng, kể cả chức năng phá huỷ.

**Bằng chứng:** ✅ 2026-11-30 — bốn ClusterTrustBundle; `actor-id-jwt-pool`, issuer và phạm vi của `k8s-credential-provider` đọc từ tham số chạy. ✅ lab 10 — sai issuer chỉ làm `kubectl ate` bị từ chối. ✅ lab 51 — chính sách theo namespace: thiếu là `403`, log từ chối nêu atespace và namespace. 📄 — SPIFFE, không phân quyền.

**Kiểm chứng:** docs [`about/substrate-runtime/identity#the-agent-substrate-plane`](../upstream/1.0.1/docs/about/substrate-runtime/identity.md#the-agent-substrate-plane) · lab [10](../labs/10-cai-dat-helm-vs-cli/).

---

<a id="co-lap"></a>

## 5. Cách ly thực thi

> **Nói đơn giản.** Mỗi Session một Actor chạy trong **sandbox gVisor** (hình dung: phòng có vách ngăn); trong sandbox, agent là một tài khoản thường, **không có token Kubernetes nào**. Cái giá: để dựng được sandbox gVisor, node phải bật **user namespace** và hai namespace `kagent`, `ate-system` phải được phép chạy Pod đặc quyền (`privileged`) — hai điều này **nới** an toàn của máy chủ, nên cần khoanh vùng.

```mermaid
flowchart TB
    subgraph NODE["Node worker — namespace cần PodSecurity privileged"]
        subgraph POD["Pod Worker — NetworkPolicy: chỉ router vào được"]
            subgraph SB1["Sandbox gVisor — Actor A"]
                P1["chương trình agent<br>uid 65532, không token SA, không kubectl"]
                F1["ổ đĩa riêng + /data riêng"]
            end
            subgraph SB2["Sandbox gVisor — Actor B"]
                P2["…"]
            end
        end
    end
    K["kernel của node"]
    SB1 -.->|"system call qua kernel giả<br>của gVisor, không chạm thẳng"| K
```

- Mỗi Actor một sandbox: chương trình chạy trên kernel giả của gVisor (hoặc kernel riêng của microVM), ổ đĩa là lớp trên image cộng ổ `/data` riêng, mạng là mạng ảo riêng trong Pod Worker. Hai Session của cùng một Agent không thấy file của nhau.
- Tool built-in (`bash`, tool file) chạy **trong** sandbox, uid 65532, không có token ServiceAccount, không có `kubectl`.
- **Đánh đổi user namespace:** gVisor cần node bật user namespace; Talos tắt sẵn theo khuyến nghị KSPP (bộ khuyến nghị cứng hoá nhân Linux) vì nhiều lỗ hổng leo thang đặc quyền đi qua user namespace. Homelab đã bật (`user.max_user_namespaces=11255`, chỉ 2 node worker). Dùng thật: dành **nhóm node riêng** cho WorkerPool và chỉ bật ở đó.
- **Đánh đổi PodSecurity:** namespace `kagent` và `ate-system` phải `privileged` (atelet gắn thư mục của máy chủ — hostPath; Worker cần AppArmor, capability, seccomp riêng). Hạn chế ai được tạo Pod trong hai namespace này.
- microVM cách ly mạnh hơn (kernel riêng) nhưng cần KVM và SandboxConfig tạo ngoài chart ([chương 07](07-runtime.md#sandbox-class)).

**Bằng chứng:** ✅ lab 20 — `bash` uid 65532, không token, không `kubectl`; ✅ lab 10 — bật user namespace trên 2 node worker, PodSecurity `privileged` cần cho atelet và Worker. 📄 — cấu tạo sandbox và lý do Talos tắt user namespace.

**Kiểm chứng:** docs [`about/substrate-runtime/sandboxing#what-the-sandbox-separates`](../upstream/1.0.1/docs/about/substrate-runtime/sandboxing.md#what-the-sandbox-separates) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [20](../labs/20-builtin-tools/) bước G.

---

<a id="mang"></a>

## 6. Mạng

> **Nói đơn giản.** Chiều vào chỉ qua router; chiều ra mặc định cấm. Nhưng có ba điều cần biết: egress gateway **giải mã TLS** mọi yêu cầu HTTPS (hình dung: mở phong bì) để kiểm và chèn credential, nên egress gateway là chỗ nhạy cảm; **namespace là ranh giới chia sẻ** EgressPolicy; và lần bị chặn **không để lại dấu vết**.

- **Vào:** NetworkPolicy theo WorkerPool, chỉ `atenet-router` mở được kết nối tới Worker.
- **Ra:** mặc định chặn; đích tự lập từ revision + EgressPolicy. Agent chỉ có model và MCP mặc định thì có đúng 2 đích.
- **Egress gateway giải mã TLS mọi yêu cầu HTTPS** để kiểm và chèn credential (dùng CA `egress-mitm.ate.dev` để tự ký — kiểu "người đứng giữa", MITM — [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#tls)) — nội dung nằm hở ở egress gateway trong lúc kiểm; egress gateway là điểm nhạy cảm cần bảo vệ.
- **Namespace là ranh giới chia sẻ EgressPolicy:** EgressPolicy theo namespace và kagent không kiểm ai được chọn nó — ai sửa được Agent/SandboxTemplate trong một namespace dùng được mọi EgressPolicy và credential trong namespace đó.
- **EgressPolicy lỗi không làm agent hết `Ready`** — chỉ hiện ở `EgressPoliciesApplied`; một tên sai định dạng thu hồi **mọi** quyền.
- **Lần bị chặn không để lại nhật ký:** đích không được phép bị chặn ngay ở bước phân giải tên (`--dns-egress-policy=enforce-in-atunnel`), không có dòng 403 nào như docs tả — không kiểm tra lại được ai đã cố ra đâu.
- **Câu hỏi mở:** MCP server khai trong `mcp.json` của plugin không nằm trong danh sách nguồn tự lập — có bị chặn không.

**Bằng chứng:** ✅ lab 11 — đúng 2 đích; ✅ lab 34 — lỗi EgressPolicy chỉ ở `EgressPoliciesApplied`, một tên sai thu hồi mọi quyền, chặn ở DNS không có nhật ký. 📄 — NetworkPolicy chiều vào, giải mã TLS, namespace là ranh giới. ❓ lab 23 — `mcp.json`.

**Kiểm chứng:** docs [`about/substrate-runtime/networking-and-egress`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md), [`agents/egress-policies#access-control`](../upstream/1.0.1/docs/agents/egress-policies.md#access-control) · lab [11](../labs/11-modelconfig/), [34](../labs/34-egress-policy/).

---

<a id="bi-mat"></a>

## 7. Bí mật

> **Nói đơn giản.** API key thật **không bao giờ vào Actor** — agent chỉ cầm **placeholder** (hình dung: chìa giả), egress gateway thay key thật ở cổng ra. Kể cả agent bị dụ dỗ cũng không lấy được key theo đường thường. **Nhưng** nếu đích **gửi lại** key trong câu trả lời và chương trình in câu trả lời ra, key sẽ nằm lại trong log của Sandbox — được lưu bền.

```mermaid
flowchart LR
    S[("Secret Kubernetes")] -->|"k8s-credential-provider"| G["Egress gateway"]
    A["Actor: chỉ có placeholder"] -->|"header giữ chỗ"| G
    G -->|"header thật"| D["Nơi nhận"]
    D -.->|"RỦI RO: đích in lại header trong câu trả lời"| A
    A -.->|"chương trình in ra"| L[("/data/guest-logs<br>snapshot bền")]
```

- API key của model, header của RemoteMCPServer (`headersFrom` từ Secret) và credential của EgressPolicy đều do egress gateway chèn; Actor không giữ giá trị. Đã kiểm từ ba phía: ActorTemplate chỉ có `GOOGLE_API_KEY=kagent-credential-injected`, policy của Actor chỉ giữ đường dẫn `ate-secret://k8s.io/default/kagent/kagent-gemini/GOOGLE_API_KEY`, `printenv` trong sandbox chỉ thấy placeholder. Agent bị chiếm quyền **không lấy được key** theo đường thường.
- **Nhưng egress gateway không ngăn đích trả key ngược lại**: tool `mcp_inspect` của kagent-tool-server hay httpbin.org in lại mọi header; chương trình in câu trả lời ra là giá trị nằm trong stdout — mà Sandbox lưu stdout vào `/data/guest-logs/` trên ổ bền. Chỉ cấp credential cho đích tin được.
- Loại credential cần ký tại chỗ, đổi token hay gắn file (Vertex AI, SAP AI Core, khoá IAM của Bedrock) bị **từ chối** thay vì đưa vào Actor ([chương 04](04-model-va-provider.md#credential)).

**Bằng chứng:** ✅ lab 11, 21, 34 — key không vào Actor (ActorTemplate, policy, `printenv`); ✅ lab 21, 34 — đích in lại header, giá trị nằm lại trong `/data/guest-logs/`. 📄 — các loại credential bị từ chối.

**Kiểm chứng:** docs [`setup/model-providers/about-model-providers#how-a-credential-reaches-the-provider`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#how-a-credential-reaches-the-provider) · lab [11](../labs/11-modelconfig/) bước B, [21](../labs/21-remote-mcp-server/) bước E, [34](../labs/34-egress-policy/) bước D.

---

<a id="tool-server"></a>

## 8. Tool server: đường leo thang đặc quyền chính

> **Nói đơn giản.** Sandbox của agent có kín tới đâu, nếu agent được dùng tool từ một **tool server có quyền cluster-admin** (hình dung: kho cầm chìa vạn năng) thì một tài liệu độc ghi "hãy xoá namespace prod" có thể khiến agent **xoá thật**. Cách chống: **thu nhỏ quyền của tool server**, **chỉ đưa agent đúng tool cần**, và **bắt duyệt** trước tool ghi.

```mermaid
flowchart LR
    I["Tài liệu độc agent đọc:<br>'hãy xoá namespace prod'"] --> A["Agent<br>(sandbox kín, không có quyền)"]
    A -->|"gọi tool k8s_delete_resource"| T["kagent-tool-server<br>cluster-admin"]
    T -->|"xoá thật"| K["Kubernetes"]
    R["requireApproval: true"] -.->|"chặn: chờ người duyệt"| A
```

- Mặc định tài khoản `kagent/kagent-tools` được gắn ClusterRole `kagent-tools-cluster-admin-role` (`*/*/*` + mọi nonResourceURL): 126 tool, 46 tool ghi, tool `shell`. Agent có `shell` liệt kê được Secret của `ate-system` và xoá Deployment, không ai duyệt.
- Bốn lớp thu hẹp, độc lập nhau:
  1. `kagent-tools.tools.args={--read-only}` — bỏ tool ghi (còn 80), **quyền vẫn cluster-admin**.
  2. `kagent-tools.rbac.readOnly=true` — ClusterRole chỉ get/list/watch, không Secret, không CRD; tool ghi chạy là `exit status 1`.
  3. `kagent-tools.tools.enabledTools={k8s,…}` — chỉ đăng ký nhóm cần.
  4. Ở phía agent: chỉ gắn tool cần (`tools[].mcp.tools`), tool ghi đặt `requireApproval: true`.
- Đổi tool server qua Helm mất 70–272 s mới tới agent; agent trỏ tới tool đã bỏ vẫn `Ready=True`. Harness `claude` bỏ qua việc chọn một phần tool — với nó phải thu hẹp ở server.
- Duyệt tool gắn với **binding**; tool built-in (`bash`, tool file) không bao giờ dừng chờ duyệt — sandbox là ranh giới của chúng. CLI không duyệt được (task kẹt `INPUT_REQUIRED`); agent chạy tự động nên bật `disableAskUser`.

**Bằng chứng:** ✅ lab 10, 20 — ClusterRole cluster-admin, 126/46 tool, `shell`; ✅ lab 20 — `shell` đọc Secret `ate-system` và xoá Deployment, bốn lớp thu hẹp, trễ 70–272 s; ✅ lab 24 — duyệt theo binding, CLI kẹt `INPUT_REQUIRED`; ✅ lab 31 — `claude` bỏ qua chọn tool.

**Kiểm chứng:** docs [`reference/tools-ecosystem`](../upstream/1.0.1/docs/reference/tools-ecosystem.md), [`agents/human-in-the-loop`](../upstream/1.0.1/docs/agents/human-in-the-loop.md) · lab [20](../labs/20-builtin-tools/), [24](../labs/24-human-in-the-loop/), [31](../labs/31-harness-claude-codex/).

---

<a id="du-lieu"></a>

## 9. Dữ liệu agent sinh ra

> **Nói đơn giản.** Agent để lại dấu vết ở nhiều nơi hơn bạn nghĩ — kể cả lượt hỏng, câu trả lời sai schema, và đầu ra của Sandbox. Bảng dưới liệt kê từng nơi và điều cần biết khi có yêu cầu xoá dữ liệu.

| Dữ liệu | Nằm ở | Cần biết |
|---|---|---|
| Lịch sử hội thoại | PostgreSQL | Session hết hạn (`idleTtl`) **không** xoá context A2A, task, sự kiện, checkpoint; lượt hỏng vẫn để tin nhắn lại trong lịch sử |
| Memory dài hạn | bảng `kagent.memory` (chữ + vector), theo agent + người dùng | chỉ xoá được cả cụm agent + người dùng qua `MemoryService/Delete`; thiếu namespace thì báo `deleted` mà không xoá |
| Câu trả lời sai schema (Gemini) | lịch sử Session | đi qua `set_model_response`, được ghi trước khi kiểm — vẫn lưu dù task lỗi |
| Skill | `/skills` trong sandbox | **ghi được** — chỉ dẫn của một skill sửa được file của skill khác; xem kỹ skill trước khi gắn |
| Đầu ra của Sandbox | `/data/guest-logs/` trong snapshot | có thể chứa giá trị bí mật mà dịch vụ ngoài trả lại |
| Sandbox do agent tạo | thuộc danh tính kết nối MCP của agent | không thuộc người đang trò chuyện; `config.runtimeDefaults.tokenPropagation.enabled` chuyển danh tính + token của người gọi tới **mọi** MCP server agent gọi — chỉ bật khi tin các server đó |

**Bằng chứng:** ✅ lab 35 — lượt hỏng để lại tin nhắn; ✅ lab 26 — xoá memory; ✅ lab 25 — câu sai schema vẫn lưu; ✅ lab 23 — `/skills` ghi được; ✅ lab 34 — giá trị bí mật trong `/data/guest-logs/`. 📄 — `idleTtl` không xoá task/sự kiện; `tokenPropagation`.

---

<a id="chia-se"></a>

## 10. Chia sẻ và gọi ngược (callback)

- `shareMaxTtl` mặc định `0s` — share token không hết hạn. Share chỉ cho đọc; người cầm share token gửi tin bị `PermissionDenied`; thu hồi hoặc hết hạn → `invalid or expired share token`. Ở `insecure`, share vô nghĩa vì ai cũng khai được là chủ.
- **Gọi ngược** (push callback — kagent báo về một địa chỉ của bạn khi task đổi trạng thái) mặc định chặn HTTP thường và mạng nội bộ; chữ ký số Ed25519 là tuỳ chọn — `controller.push.signing.secretName` trống mặc định nên lời gọi ngược không có header `Authorization`: bên nhận **không phân biệt được** callback thật với một người gọi bất kỳ. Bật ký: tự tạo khoá Ed25519 (PKCS#8, Secret có `private-key.pem`), kagent công bố khoá công khai ở `/.well-known/jwks.json` và gắn vào mỗi lần giao một JWT EdDSA sống 5 phút, `aud` = đúng URL callback, claim `taskId` = task trong thân. Bên nhận phải **tự kiểm** chữ ký theo JWKS, issuer, `aud`, hạn, `taskId` — token giả đúng mọi claim chỉ bị lộ ở chữ ký. kagent không tự tạo hay xoay khoá; JWKS ở cổng 8083 của controller, giao diện web không chuyển tiếp đường này.
- Database: tách tài khoản chủ và tài khoản đọc/ghi; TLS `verify-full` (kiểm đủ chứng chỉ của database); Agent Substrate chưa gắn được CA riêng cho database.

**Bằng chứng:** ✅ lab 14 — chia sẻ (chỉ đọc, thu hồi, `0s`); ✅ lab 42 bước J, O — chặn HTTP/mạng nội bộ, không ký mặc định, ký Ed25519 + JWKS, bên nhận bắt được token giả. 📄 — xoay khoá, database.

---

<a id="nhieu-doi"></a>

## 11. Một bản cài cho nhiều đội: namespace tách được gì

> **Nói đơn giản.** Mỗi đội một **phân khu** (namespace) trong cùng khu công nghiệp. kagent và Agent Substrate dựng **ba lớp rào** giữa các phân khu: **thẻ ra vào** của Kubernetes (RBAC) quyết định ai sửa được tài nguyên của phân khu; `allowedNamespaces` quyết định phân khu khác có được **mượn** ModelConfig hay tool server không; credential policy của Agent Substrate quyết định phân khu nào được mở **két sắt** (Secret) của phân khu nào. Nhưng **quầy tiếp tân** (cổng 8083) vẫn là chung: ai tới được quầy là trò chuyện được với agent của mọi phân khu.

```mermaid
flowchart TB
    subgraph A["namespace team-a"]
        AG["Agent team-a-chung"]
        WP["WorkerPool riêng của team-a"]
    end
    subgraph K["namespace kagent"]
        MC["ModelConfig dùng chung"]
        SEC[("Secret: API key")]
        TS["kagent-tool-server"]
    end
    D["Người của đội khác<br>dùng kubectl"] -->|"rào 1: RBAC"| A
    AG -->|"rào 2: allowedNamespaces<br>thiếu → ResolvedRefs=False"| MC
    AG -->|"rào 2: allowedNamespaces của tool server<br>(Helm value)"| TS
    MC -.->|"rào 3: credential policy<br>thiếu → Ready nhưng 403"| SEC
    U["Người gọi API bất kỳ"] -->|"cổng 8083: KHÔNG tách theo namespace"| AG
```

- **Chuẩn bị một namespace chạy agent:** gắn nhãn `ate.dev/api-access=true` và PodSecurity `privileged` (pod Worker cần `SYS_ADMIN`, `NET_ADMIN`, seccomp/AppArmor `Unconfined`, hostPath — docs không nói); ServiceAccount và WorkerPool **trong chính namespace đó** (Harness trỏ pool namespace khác → `WorkerPoolNotFound`; Agent trỏ Harness namespace khác → `resolve Harness … not found`); thêm credential policy; rồi Harness, ModelConfig riêng hoặc mượn. Pool mới sẵn sàng ~12 s.
- **Credential policy là một danh sách thay thế toàn bộ** trong values của Agent Substrate (`credentialProvider.namespacePolicies`): thêm một đội phải chép lại danh sách cũ, sót là đội khác bị `403` ngay — gỡ policy có hiệu lực sau vài giây. `helm upgrade` đổi policy mất ~4 s.
- **Mượn ModelConfig của namespace khác** cần đủ bốn điều kiện ([chương 04](04-model-va-provider.md#chia-se)). Thu hẹp `allowedNamespaces` **không** cắt agent đang dùng: Agent `Ready=False` nhưng Session mới vẫn chạy bằng revision cũ — muốn cắt hẳn phải gỡ cả quyền Secret.
- **Mượn `kagent-tool-server`:** mặc định chỉ cùng namespace; mở bằng Helm value `kagent-tools.remoteMCPServer.allowedNamespaces`. Không cần quyền Secret — nhưng tool server có quyền admin, mở cho đội khác là cho đội đó dùng quyền ấy ([mục 8](#tool-server)).
- **`global.watchNamespaces`** giới hạn controller vào danh sách namespace (tự thêm namespace cài đặt): ClusterRole của controller **và** của tool server được thay bằng Role trong từng namespace đó — tool server thành admin của từng namespace được liệt kê thay vì cả cluster. Agent ở namespace ngoài danh sách bị bỏ mặc: không có status, không chạy. Khi đó `allowedNamespaces.from: Selector` cần thêm ClusterRole list/watch Namespace (`requires Namespace list/watch access`); cấp vào là chạy, không cần khởi động lại.
- **Namespace không tách người gọi API:** người không có quyền RBAC nào trong `team-a` (`kubectl auth can-i` → `no`) vẫn mở Session và trò chuyện với agent của `team-a` qua cổng 8083. Bộ phân quyền của bản mã nguồn mở cho phép mọi thao tác ([mục 2](#mat-phang-nguoi-dung)) — muốn tách hẳn người dùng giữa các đội thì mỗi đội một bản cài.

**Bằng chứng:** ✅ lab 51 — pool riêng (`WorkerPoolNotFound`, `resolve Harness … not found`), nhãn `privileged`; thiếu policy → `403` với log từ chối; `denied by allowedNamespaces` cho ModelConfig và tool server; thu hẹp vẫn chạy bằng revision cũ; `watchNamespaces` → 0 ClusterRole, Role từng namespace, Agent ngoài danh sách không có status; `Selector` cần quyền Namespace; người không có RBAC trò chuyện được với agent của `team-a` (thử ở `insecure`). 📄 — các điểm trên ở `trusted-proxy`.

**Kiểm chứng:** docs [`operations/multiple-namespaces`](../upstream/1.0.1/docs/operations/multiple-namespaces.md), [`reference/tools-ecosystem#reach-kagent-tool-server-from-another-namespace`](../upstream/1.0.1/docs/reference/tools-ecosystem.md#reach-kagent-tool-server-from-another-namespace) · lab [51](../labs/51-multi-namespace/).

---

<a id="checklist"></a>

## 12. Danh sách việc cần làm trước khi dùng thật

> **Nói đơn giản.** Homelab chấp nhận được cấu hình mặc định; môi trường nhiều người dùng thì không. Danh sách dưới là những việc tối thiểu — mỗi dòng ứng với một lỗ hổng đã nói ở trên.

- [ ] Đặt API sau lớp xác thực thật (`trusted-proxy` + cổng đăng nhập kiểm token); chặn truy cập thẳng cổng 8083 bằng NetworkPolicy, gồm cả `/mcp` — `trusted-proxy` nhận cả token tự viết. Chọn chế độ xác thực từ đầu: đổi chế độ làm Session cũ mất chủ.
- [ ] Chỉ ghi Harness/AgentTemplate/EgressPolicy qua Kubernetes (RBAC) — không để người dùng thường tới API gRPC.
- [ ] Tool server: `--read-only` + `rbac.readOnly` + `enabledTools`; agent chỉ gắn tool cần; tool ghi có `requireApproval`.
- [ ] Mỗi đội một namespace riêng (EgressPolicy và Secret dùng chung trong namespace); credential policy chỉ cho đọc Secret cần; `global.watchNamespaces` nếu không cần cả cluster — và nhớ namespace **không** tách người gọi API ([mục 11](#nhieu-doi)).
- [ ] Đặt `config.sessions.shareMaxTtl` dương; chọn `idleTtl` theo chính sách lưu dữ liệu; có quy trình xoá memory.
- [ ] Agent chạy tự động: `disableAskUser`.
- [ ] Không cấp credential cho đích có thể gửi lại header; xem kỹ skill/plugin trước khi gắn.
- [ ] Nhóm node riêng cho Worker, chỉ bật user namespace ở đó; hạn chế ai tạo Pod trong `kagent`, `ate-system`.
- [ ] Database bên ngoài, có TLS, không dùng database thử nghiệm.
- [ ] Có cách quan sát đường ra thay cho nhật ký từ chối (bản cài này không có).

---

## Tóm tắt

- Mặc định `insecure` + phân quyền cho phép tất cả: ai tới được cổng 8083 là tự khai danh tính, đọc Session của người khác, ghi được cả resource (vòng qua RBAC). "Người tạo" không phải ranh giới bảo mật.
- Actor gọi về kagent bằng Actor JWT, chỉ chạm việc của chính nó; Agent Substrate xác thực thành phần nhưng không phân quyền.
- Cách ly: gVisor theo từng Session (đổi lại phải bật user namespace và PodSecurity `privileged`), NetworkPolicy chỉ cho router vào, egress mặc định chặn — nhưng lần bị chặn không có nhật ký và namespace là ranh giới chia sẻ credential.
- Key không vào agent, nhưng đích có thể trả key ngược lại và đầu ra của Sandbox lưu bền.
- Tool server cluster-admin là đường leo thang chính: thu hẹp ở server và bắt duyệt tool ghi.
- `trusted-proxy` không kiểm chữ ký token (chỉ kiểm hạn): chỉ an toàn khi không ai đi vòng qua cổng đăng nhập; đổi chế độ xác thực làm Session cũ mất chủ.
- Namespace tách được resource (RBAC), tham chiếu chéo (`allowedNamespaces`) và Secret (credential policy của Agent Substrate), nhưng không tách người gọi API.

**Đọc tiếp:** [chương 11 — Vận hành](11-van-hanh.md).
