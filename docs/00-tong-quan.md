# 00 — Tổng quan kagent

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**; nguồn của từng ý nằm ở dòng **"Bằng chứng"** cuối mục — ✅ đã kiểm trên cluster homelab của repo, 📄 chỉ docs chính thức nói, ❌ trái với docs, ❓ chưa rõ (cách chấm ở [`danh-gia/tieu-chi.md`](../danh-gia/tieu-chi.md)).

**Đọc xong chương này bạn trả lời được**

1. kagent là gì, giải quyết vấn đề gì.
2. Bức tranh lớn: những khái niệm nào, chúng nối với nhau ra sao — bằng một bộ hình ảnh đời thường dùng xuyên suốt.
3. Bộ tài liệu gồm những phần nào, nên đọc theo thứ tự nào.
4. Sau 27 lab trên homelab, kagent 1.0.1 mạnh ở đâu, yếu ở đâu.

**Cần đọc trước:** nếu bạn chưa biết container, Kubernetes, AI agent — đọc phần **nhập môn** trước (mục 4). Nếu đã biết, đọc thẳng chương này.

---

<a id="la-gi"></a>

## 1. kagent là gì

> **Nói đơn giản.** kagent là phần mềm giúp bạn **thuê và quản lý "nhân viên ảo"** (AI agent) ngay trong cluster Kubernetes của mình. Bạn mô tả agent cần làm gì bằng vài file YAML; kagent lo phần còn lại: dựng một **sandbox** (môi trường cách ly) an toàn cho mỗi **Session** (một cuộc trò chuyện), giữ **API key** không để lọt vào agent, và **suspend** sandbox khi agent rảnh để đỡ tốn tài nguyên.

### Cụ thể hơn

- Hành vi và cách chạy của agent được khai báo bằng **custom resource** (loại tài nguyên mới mà kagent thêm vào Kubernetes — [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#crd)): quản lý bằng `kubectl`, lưu trong git, theo dõi như mọi ứng dụng khác.
- Mỗi Session chạy trong **Agent Substrate** — một lớp phần mềm đi kèm, dựng **sandbox** (môi trường cách ly — [nhập môn 1](nhap-mon/01-may-tinh-va-container.md#cach-ly)) cho từng Session, **suspend** nó khi rảnh và **resume** khi có tin nhắn. Lý do: agent phần lớn thời gian chỉ ngồi chờ người hoặc chờ model trả lời.
- Do công ty Solo.io tạo năm 2025, là dự án **CNCF sandbox** (giai đoạn đầu trong quỹ phần mềm mã nguồn mở CNCF), giấy phép Apache 2.0 (dùng tự do, kể cả thương mại). Có bản thương mại "Solo Enterprise for kagent".
- Bản đang học: **1.0.1**, đi với Agent Substrate **1.0.0**. Các CRD vẫn ở mức `v1alpha3` — chữ **alpha** nghĩa là có thể còn thay đổi; từ 1.0 có cam kết nâng cấp không phá vỡ, nhưng chưa phải bản ổn định `v1`.

Docs của kagent nêu các việc nó hướng tới: tự động hoá vận hành và xử lý sự cố thường ngày trên hạ tầng cloud-native, đóng gói kinh nghiệm vận hành thành agent dùng chung — ví dụ chẩn đoán lỗi kết nối qua nhiều dịch vụ, gỡ rối cấu hình định tuyến, điều khiển việc triển khai dần (rollout).

**Bằng chứng:** 📄 — nguồn gốc, giấy phép, mục tiêu, phiên bản API theo docs và mã nguồn ghim trong [`upstream/1.0.1/NGUON.md`](../upstream/1.0.1/NGUON.md). ✅ lab 10 — kagent 1.0.1 đi với Substrate 1.0.0 (`go.mod`, docs và `kagent install` đều dùng 1.0.0).

**Kiểm chứng:** docs [`about/what-is-kagent`](../upstream/1.0.1/docs/about/what-is-kagent.md).

---

<a id="khac-gi"></a>

## 2. Khác gì so với tự chạy agent theo cách thường

> **Nói đơn giản.** Cách thường là chạy agent như mọi ứng dụng: một chương trình chạy suốt ngày, mọi Session ở chung một chỗ, API key nằm ngay trong chương trình. kagent làm khác ở bốn điểm: **mỗi Session một Actor riêng** (hình dung: một phòng riêng có khoá), **suspend Actor khi rảnh**, **credential nằm ở egress gateway chứ không ở agent** (hình dung: chìa khoá do phòng bảo vệ cổng ra giữ), và **mặc định không cho agent ra mạng** trừ những đích được phép.

```mermaid
flowchart LR
    subgraph OLD["Cách thường (và kagent bản 0.x)"]
        D["Một Pod chạy suốt ngày<br>mọi Session chung chỗ<br>lệnh của AI chạy chung kernel<br>API key nằm trong Pod"]
    end
    subgraph NEW["kagent 1.0"]
        A1["Mỗi Session một Actor riêng (sandbox gVisor)"]
        A2["Suspend Actor khi rảnh,<br>không giữ CPU/RAM"]
        A3["Credential nằm ở egress gateway,<br>agent chỉ cầm placeholder"]
        A4["Ra mạng: mặc định chặn,<br>chỉ tới nơi được phép"]
    end
    OLD -->|"1.0 làm lại từ đầu"| NEW
```

| Điểm | kagent 1.0 làm gì | Đọc ở |
|---|---|---|
| Cách ly | mỗi Session một sandbox gVisor — không phải tự viết `securityContext` (phần cấu hình bảo mật của Pod) cho từng agent | chương 01, 07 |
| Chi phí khi rảnh | suspend Actor sau mỗi lượt; resume mất khoảng 0,2 giây | chương 07 |
| Credential | API key không vào agent; egress gateway gắn vào khi yêu cầu đi qua | chương 04 |
| Mạng | đi ra mặc định bị chặn, chỉ những nơi suy ra từ cấu hình agent mới được phép | chương 08 |

**Bằng chứng:** ✅ lab 10, 30 — mỗi Session một sandbox; ✅ lab 30 — resume Actor p50 160–170 ms; ✅ lab 11, 34 — credential không vào agent; ✅ lab 11, 34 — mạng đi ra mặc định chặn.

---

<a id="mo-hinh"></a>

## 3. Bức tranh lớn và bộ hình ảnh dùng xuyên suốt

> **Nói đơn giản.** Hãy hình dung Kubernetes là một **khu công nghiệp** (cluster), còn kagent là một **công ty dịch vụ** thuê nhân viên ảo trong khu đó. Công ty có **AgentTemplate** (bản mô tả công việc) và **Harness** (quy chế làm việc); mỗi **Agent** (một vị trí công việc) ghép một AgentTemplate với một Harness. Mỗi **Session** (một khách tới trò chuyện) được xếp vào một **Actor** (phòng riêng có khoá) trong một **Worker** (toà nhà); agent muốn ra ngoài phải qua **egress gateway** (phòng bảo vệ cổng ra).

```mermaid
flowchart LR
    H["Harness<br>quy chế làm việc"] --> A["Agent<br>vị trí đã giao việc"]
    T["AgentTemplate<br>bản mô tả công việc:<br>model, system prompt, tool"] --> A
    A -->|"controller của kagent biên dịch"| R["Revision<br>bản in đóng dấu + golden snapshot"]
    R -->|"mỗi khách một Session"| S["Session<br>cuộc trò chuyện"]
    S -->|"diễn ra trong"| X["Actor<br>phòng riêng có khoá, suspend khi rảnh"]
    X -->|"nằm trong"| W["Worker<br>toà nhà"]
    X -->|"đi ra qua"| E["Egress gateway<br>phòng bảo vệ cổng ra"]
```

1. Bạn apply ba resource: **Harness** (quy chế: harness nào, WorkerPool nào, lưu snapshot ở đâu), **AgentTemplate** (bản mô tả công việc: model, system prompt, tool) và **Agent** (ghép hai thứ thành một vị trí công việc).
2. Controller của kagent biên dịch Agent thành một **revision** — bản cấu hình đã khoá, không sửa được — và dựng một **golden snapshot** (phòng mẫu để Actor mới khởi động nhanh).
3. Mỗi cuộc trò chuyện là một **Session**; nó diễn ra trong một **Actor** — sandbox riêng, được **suspend** khi rảnh.
4. Actor nằm trong một **Worker** (Pod dựng sẵn, dùng chung); mọi chuyến đi ra ngoài phải qua **egress gateway**.

### Bảng hình ảnh của cả bộ tài liệu

| Thuật ngữ | Hình dung | Giải thích ở |
|---|---|---|
| Cluster · node · Pod · container | khu công nghiệp · nhà xưởng · phòng máy · cỗ máy | nhập môn 2 |
| Image · registry · digest | thùng hàng đóng sẵn · kho hàng · dấu vân tay của thùng | nhập môn 1 |
| YAML · CRD · controller | phiếu yêu cầu · mẫu phiếu mới · quản đốc đi tuần | nhập môn 2 |
| Namespace · RBAC · Secret | phân khu · thẻ ra vào · két sắt | nhập môn 2 |
| Model · tool · system prompt | bộ não · dụng cụ · lời dặn đầu ca | nhập môn 3 |
| MCP · A2A | ổ cắm chuẩn cho dụng cụ · ngôn ngữ chung giữa các agent | nhập môn 3 |
| DNS · TLS · chứng chỉ | danh bạ · phong bì niêm phong · chứng minh thư | nhập môn 4 |
| Egress · mặc định chặn | cổng ra · chỉ ai có tên trong danh sách mới được đi | nhập môn 4 |
| PostgreSQL · object storage · snapshot | sổ sách có bảng · nhà kho có kệ · ảnh chụp để khôi phục | nhập môn 5 |
| AgentTemplate · Harness · Agent | bản mô tả công việc · quy chế làm việc · vị trí đã giao việc | chương 01 |
| Revision · golden snapshot | bản in đóng dấu · phòng mẫu | chương 01 |
| Session · Actor · Worker | cuộc trò chuyện · phòng riêng có khoá · toà nhà | chương 01, 07 |
| Suspend · resume | cất đồ ngăn kéo vào kho, trả phòng · lấy đồ ra, mở phòng | chương 07 |
| Egress gateway · API key · placeholder | phòng bảo vệ cổng ra · chìa khoá thật · chìa giả agent cầm | chương 04, 08 |
| Subagent · `invoke_agent` | chuyên gia ngồi chung phòng · gọi điện sang phòng khác | chương 05 |

**Bằng chứng:** ✅ lab 12, 13, 30 — chuỗi resource → revision → Session → Actor chạy đúng như trên.

---

<a id="ban-do"></a>

## 4. Bản đồ bộ tài liệu

```mermaid
flowchart TB
    subgraph NM["Nhập môn — cho người chưa biết gì"]
        N1["1 Máy chủ và container"] --> N2["2 Kubernetes từ số 0"] --> N3["3 AI agent từ số 0"] --> N4["4 Mạng và bảo mật"] --> N5["5 Lưu trữ"]
    end
    N5 --> C00["00 Tổng quan"] --> C01["01 Khái niệm cốt lõi"] --> C02["02 Kiến trúc"]
    C02 --> C03["03 Cài đặt"]
    C02 --> C04["04 Model và provider"]
    C04 --> C05["05 Tool, MCP, subagent, skill"] --> C06["06 Hành vi agent"]
    C06 --> C07["07 Runtime"] --> C08["08 Sandbox và egress"] --> C09["09 Harness khác và BYO"]
    C09 --> C10["10 Bảo mật"] --> C11["11 Vận hành"]
    C12["12 API và giao diện — tra cứu"]
    G["Từ điển · Troubleshooting — tra cứu"]
```

| Phần | Trả lời câu hỏi | Lab kiểm chứng |
|---|---|---|
| [Nhập môn 1 — Máy chủ và container](nhap-mon/01-may-tinh-va-container.md) | chương trình, image, container, digest, sandbox là gì | — |
| [Nhập môn 2 — Kubernetes từ số 0](nhap-mon/02-kubernetes-tu-so-0.md) | cluster, Pod, Deployment, Service, YAML, controller, CRD, Helm, RBAC | — |
| [Nhập môn 3 — AI agent từ số 0](nhap-mon/03-ai-agent-tu-so-0.md) | model, prompt, token, quota, tool, MCP, A2A, prompt injection | — |
| [Nhập môn 4 — Mạng và bảo mật](nhap-mon/04-mang-va-bao-mat-can-ban.md) | DNS, HTTP, TLS, chứng chỉ, egress, xác thực, token | — |
| [Nhập môn 5 — Lưu trữ](nhap-mon/05-luu-tru-can-ban.md) | volume, PostgreSQL, object storage, snapshot | — |
| [01 — Khái niệm cốt lõi](01-khai-niem-cot-loi.md) | Harness, AgentTemplate, Agent, revision, Session, Actor | 12, 13, 14, 30 |
| [02 — Kiến trúc](02-kien-truc.md) | các thành phần, một tin nhắn đi qua những chặng nào, dữ liệu nằm đâu | 10, 11, 34 |
| [03 — Cài đặt](03-cai-dat.md) | cài thế nào, cần chuẩn bị gì, kiểm tra và gỡ | 10 |
| [04 — Model và provider](04-model-va-provider.md) | kết nối model, credential đi đường nào, Gemini thực tế | 11, 26, 31 |
| [05 — Tool, MCP, subagent, skill](05-tool-mcp-subagent-skill.md) | agent có những tool nào, quyền nằm ở đâu | 20–23 |
| [06 — Hành vi agent](06-hanh-vi-agent.md) | system prompt, duyệt tool (HITL), structured output, memory, compaction, scheduled run, share | 13, 14, 24–28 |
| [07 — Runtime](07-runtime.md) | suspend/resume, checkpoint, fork, Worker, sức chứa | 30, 33, 35 |
| [08 — Sandbox và egress](08-sandbox-va-egress.md) | Sandbox cho code, quyền ra mạng, chèn credential | 33, 34 |
| [09 — Harness khác và BYO](09-harness-khac-va-byo.md) | Claude Code, Codex, agent tự viết | 31, 32 |
| [10 — Bảo mật](10-bao-mat.md) | ai làm được gì, agent bị dụ dỗ chạm được tới đâu, việc cần làm | 11, 14, 20, 34 |
| [11 — Vận hành](11-van-hanh.md) | nâng cấp, sao lưu, hết hạn, đổi cấu hình, gỡ rối | 10, 11, 14, 28, 35 |
| [12 — API và giao diện](12-api-va-giao-dien.md) | tra nhanh mọi loại resource và giao diện | tất cả |
| [Từ điển](glossary.md) · [Troubleshooting](troubleshooting.md) | tra thuật ngữ · tra lỗi | tất cả |

**Ba cách đọc:**

- **Chưa biết gì:** nhập môn 1 → 5 → 00 → 01 → 02 → 07, rồi các chương còn lại khi cần.
- **Đã biết Kubernetes và AI agent:** 00 → 01 → 02 → 07; dùng nhập môn để tra khi gặp từ lạ.
- **Muốn dùng thật:** thêm 03 → 04 → 05 → 06 → 08, và **bắt buộc** 10 trước khi cho người khác dùng.

---

<a id="tinh-nang"></a>

## 5. Tính năng chính

| Tính năng | Nói đơn giản | Tên kỹ thuật | Chương |
|---|---|---|---|
| Agent khai báo bằng resource | viết file cấu hình, lưu git, `kubectl apply` | Harness, AgentTemplate, Agent; GitOps được | 01 |
| Sandbox mặc định | mỗi Session một sandbox gVisor; tuỳ chọn máy ảo nhỏ (microVM) | gVisor cho mọi Session; microVM cần KVM + SandboxConfig | 07 |
| Suspend/resume, checkpoint, fork | Session rảnh không tốn tài nguyên; lưu lại một thời điểm và rẽ nhánh từ đó | suspend/resume, checkpoint, fork — fork mang theo cả `/data` | 07 |
| Nhiều harness chạy agent | harness của kagent, Claude Code, Codex, agent tự viết | harness `kagent`, `codex`, `claude`, `byo` | 09 |
| Tool qua MCP | bộ 126 tool cài sẵn (docs ghi 124) và MCP của chính kagent | kagent-tool-server, RemoteMCPServer | 05 |
| Agent gọi agent | subagent chạy chung Actor, hoặc gọi Agent khác ở Actor riêng | subagent chung Actor (nhận luôn Session) hoặc `invoke_agent` (Actor riêng, trả kết quả) | 05 |
| Memory dài hạn | nhớ qua nhiều Session, theo từng agent + người dùng | memory, pgvector | 06 |
| Xin duyệt, hỏi lại | dừng chờ người trước việc nguy hiểm | `requireApproval`, `ask_user`, extension A2A `hitl/v1` | 06 |
| Structured output | ép trả lời đúng một JSON schema | structured output: JSON schema kiểm lúc biên dịch và lúc chạy | 06 |
| Compaction | tóm tắt phần cũ của Session dài, giảm 34 % token qua 10 lượt | compaction: cửa sổ trượt hoặc giữ đuôi | 06 |
| Chạy định kỳ | hẹn giờ gửi một câu hỏi cố định, mỗi lần một Session mới | scheduled run (cron) | 06 |
| Sandbox chạy code | tạo, dùng, xoá sandbox qua lệnh hoặc để agent tự tạo | SandboxTemplate; Sandbox qua CLI/gRPC/MCP | 08 |
| Quyền ra mạng | cho phép thêm địa chỉ, chèn credential từ Secret | EgressPolicy: key từ Secret hoặc Actor JWT | 08 |
| A2A | mọi agent nói "ngôn ngữ chung" — web và gRPC | mỗi Agent có điểm A2A qua HTTP và gRPC | 12 |
| Skill và plugin | gói hướng dẫn và script | chỉ nguồn OCI chạy được ở 1.0.1 (git/S3 hỏng — kagent#3435) | 05 |

Toàn bộ 95 tính năng, mỗi tính năng một dòng kèm nguồn, lab và mức bằng chứng: [`danh-gia/ma-tran-tinh-nang.md`](../danh-gia/ma-tran-tinh-nang.md).

**Bằng chứng:** ✅ lab 10, 20 — 126 tool (docs ghi 124); ✅ lab 27 — compaction giảm 34 % token qua 10 lượt; ✅ lab 23 — chỉ nguồn OCI chạy được, nguồn git hỏng (kagent#3435).

---

<a id="khac-0x"></a>

## 6. Khác gì so với kagent 0.x

> **Nói đơn giản.** Bản 1.0 là bản **làm lại từ đầu**: không nâng cấp thẳng từ 0.x được, phải cài mới và tạo lại cấu hình. Nếu bạn chưa từng dùng 0.x thì có thể bỏ qua mục này.

- Không nâng cấp tại chỗ từ 0.10.x: cần cơ sở dữ liệu mới, lịch sử hội thoại không mang sang; không chạy song song hai bản trên một cluster; không hạ cấp được.
- Agent không còn chạy thành một Deployment: mỗi Session là một Actor trên Agent Substrate.
- Nhóm resource đổi từ `kagent.dev/v1alpha2` sang `api.kagent.dev/v1alpha3`, không tự chuyển đổi.
- Resource `Agent` cũ tách thành AgentTemplate + Harness + `Agent` mới (trùng tên, khác hoàn toàn); ToolServer → RemoteMCPServer; Memory → khối `memory` trong Harness (`Harness.spec.kagent.memory`); ModelConfig giữ lại (`apiKeyPassthrough` đổi thành `tokenPassthrough`).
- Bỏ hẳn: SandboxAgent (mọi agent 1.0 đều chạy trong sandbox), MCPServer/kmcp (lệnh `kagent mcp`), AgentHarness, MCP server Grafana đi kèm.
- A2A luôn bật: `/agents/{namespace}/{name}` qua HTTP, field `tenant` qua gRPC.

**Bằng chứng:** 📄 — toàn bộ mục này theo release notes 1.0 và trang nâng cấp từ 0.x (repo không có bản 0.x để thử).

**Kiểm chứng:** [`upstream/1.0.1/release-notes/`](../upstream/1.0.1/release-notes/), docs [`operations/upgrade-from-0x`](../upstream/1.0.1/docs/operations/upgrade-from-0x.md).

---

<a id="danh-gia"></a>

## 7. Đánh giá sau 27 lab

Tới 2026-12-01 đã chạy lab 10–14, 20–28, 30–35, 40–44, 50–51. Mỗi lab có một vòng chạy nguyên văn không phải sửa hướng dẫn, trừ lab 28: bản sửa cuối (`request_id` mới cho mỗi vòng chạy lab) chưa được chạy lại để xác nhận. Chưa chạy: phần trình duyệt của lab 40, lab 52–54 (observability, nâng cấp, sự cố). Kết luận đầy đủ và giả thuyết H1–H16: [`danh-gia/ket-luan.md`](../danh-gia/ket-luan.md).

> **Nói đơn giản.** Sau khi tự tay chạy 27 bài lab, kết luận ngắn: kagent **làm rất tốt phần sandbox và giữ credential**, chi phí suspend/resume nhỏ; nhưng **cấu hình mặc định chưa an toàn cho nhiều người dùng chung**, nhiều lỗi cấu hình **không báo gì cả**, và một số yêu cầu cài đặt **docs không nhắc tới**.

```mermaid
flowchart LR
    subgraph PLUS["Mạnh"]
        P1["Cách ly theo từng Session"]
        P2["Suspend/resume rẻ: khoảng 0,2 giây"]
        P3["Credential không vào agent"]
        P4["Revision không sửa được:<br>đổi cấu hình không ảnh hưởng Session đang chạy"]
    end
    subgraph MINUS["Yếu"]
        M1["Mặc định không an toàn:<br>tự khai danh tính, cho phép tất cả"]
        M2["Lỗi cấu hình không báo gì"]
        M3["Bị chặn ra mạng mà không để lại dấu vết"]
        M4["Yêu cầu cài đặt docs không nhắc"]
    end
```

- **Cài đặt:** hai cách cài đều mất khoảng 1,5 phút, nhưng cần bật **user namespace** trên máy (docs không nhắc); trên Talos, cách cài bằng lệnh `kagent install` còn cần Helm 3, PodSecurity `privileged` (nới chính sách an toàn của namespace) và tạo trước một cấu hình issuer.
- **Cách ly:** API key không vào agent; đi ra mặc định bị chặn ngay ở bước phân giải DNS — nhưng lần bị chặn **không để lại dấu vết** nào; Sandbox không có mạng, nhưng dùng quá bộ nhớ là hỏng cả Sandbox.
- **Suspend/resume:** mỗi lượt resume Actor p50 160–170 mili giây; Session đang suspend sống sót khi mất Worker, sang máy khác khoảng 0,2 giây. Mỗi Actor đang chạy giữ 1 CPU và 1 GiB RAM — máy 3 CPU chỉ chạy được 2 Actor cùng lúc.
- **Tính năng agent:** tool, subagent, skill, duyệt tool, structured output, memory, compaction, scheduled run đều chạy. Điểm yếu chung: **lỗi lặng lẽ** — tool viết sai tên thì biến mất, địa chỉ không tra được vẫn báo `Accepted` (lab 21), quyền mạng sai vẫn `Ready` (lab 34); schedule kẹt `RUNNING` khi Actor sập (lab 28). Tính năng tự khám phá model (ModelProviderConfig) có tên mà chưa chạy.
- **Model Gemini** (key miễn phí): 15 lần gọi/phút và 500 lần/ngày mỗi model; harness `kagent` gửi một lần gọi mỗi lượt và **không tự thử lại** khi gặp lỗi 429/503.
- **Giao diện và API:** CLI, A2A, gRPC, MCP và giao diện web đều chạy; API làm được nhiều hơn docs kể (23 service gRPC, docs nhắc ~8) — người lạ tạo/xoá được SandboxTemplate, thấy mọi namespace; với provider OpenAI, câu trả lời cũ của agent được gửi lại cho model dưới vai `user` (lab 42).
- **Bảo mật mặc định:** chế độ `insecure` + bộ phân quyền cho phép tất cả: ai tới được cổng 8083 của controller là tự khai mình là ai và làm được mọi thứ — chỉ hợp với homelab. Bật `trusted-proxy` cũng chưa đủ: controller không kiểm chữ ký token, nên phải chặn mọi đường vào trừ cổng đăng nhập; đổi chế độ xác thực làm Session cũ mất chủ (lab 50).
- **Nhiều đội trên một bản cài:** namespace tách được tài nguyên (RBAC), tham chiếu chéo (`allowedNamespaces`) và Secret (credential policy của Agent Substrate), nhưng **không** tách người gọi API; mỗi namespace chạy agent cần WorkerPool riêng và PodSecurity `privileged` (lab 51).
- **Docs có 13 chỗ sai hoặc tự mâu thuẫn** đã được lab xác nhận — ví dụ subagent (lab 22), skill "chỉ đọc" (lab 23), nhật ký 403 khi bị chặn (lab 34), câu lỗi khi thiếu Worker (lab 35), kiểm hạn token ở `trusted-proxy` (lab 50).
- **Use case đã có kết luận:** [UC03](../danh-gia/use-cases/uc03-coding-agent-sandbox.md) — agent viết và chạy code trong Sandbox: 🟡 dùng có điều kiện (3,3/5); [UC05](../danh-gia/use-cases/uc05-nen-tang-nhieu-team.md) — nền tảng cho nhiều đội: 🔴 nếu các đội không tin nhau, 🟡 nếu tin nhau (2,6/5).

| Use case | Câu hỏi |
|---|---|
| [UC01](../danh-gia/use-cases/uc01-sre-chan-doan-su-co.md) | Agent chẩn đoán sự cố trên cluster có an toàn không? |
| [UC02](../danh-gia/use-cases/uc02-bao-cao-dinh-ky.md) | Chạy báo cáo định kỳ bằng scheduled run |
| [UC03](../danh-gia/use-cases/uc03-coding-agent-sandbox.md) | Agent viết code cần chỗ chạy code cách ly |
| [UC04](../danh-gia/use-cases/uc04-hoi-dap-tai-lieu-noi-bo.md) | Hỏi đáp tài liệu nội bộ |
| [UC05](../danh-gia/use-cases/uc05-nen-tang-nhieu-team.md) | Nền tảng agent cho nhiều đội dùng chung |
| [UC06](../danh-gia/use-cases/uc06-byo-tu-framework-khac.md) | Mang agent viết bằng framework khác vào |

**Bằng chứng:** ✅ lab 10 (cài đặt, user namespace, `kagent install` trên Talos), lab 11, 34 (credential), lab 34 (chặn ở DNS, không có nhật ký), lab 33 (Sandbox, quá bộ nhớ, 2 Actor/máy 3 CPU), lab 30 (p50 160–170 ms), lab 35 (sang máy khác ~0,2 s), lab 20–28 (tính năng agent, lỗi lặng lẽ, kẹt `RUNNING`), lab 11 (ModelProviderConfig ❌), lab 14 (bảo mật mặc định), lab 20, 24, 35 (quota Gemini), lab 40–44 (giao diện, API), lab 50 (xác thực), lab 51 (nhiều namespace). Danh sách 13 chỗ docs sai: giả thuyết H16 trong [`danh-gia/ket-luan.md`](../danh-gia/ket-luan.md).

---

## Tóm tắt

- kagent chạy AI agent trên Kubernetes bằng các resource; mỗi Session một Actor trong sandbox, được suspend khi rảnh (Agent Substrate).
- Năm khái niệm chính: Harness, AgentTemplate, Agent → revision → Session → Actor.
- Mạnh ở cách ly, chi phí khi rảnh, giữ credential, revision không sửa được; yếu ở bảo mật mặc định, lỗi lặng lẽ, thiếu dấu vết khi bị chặn và yêu cầu cài đặt docs không nhắc.
- Chưa biết gì thì bắt đầu ở nhập môn 1; đã biết thì sang chương 01.

**Đọc tiếp:** [Nhập môn 1 — Máy chủ và container](nhap-mon/01-may-tinh-va-container.md) hoặc [chương 01 — Khái niệm cốt lõi](01-khai-niem-cot-loi.md).
