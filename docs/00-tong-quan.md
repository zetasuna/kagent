# 00 — Tổng quan kagent

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết lại 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Mọi nhận định gắn mức bằng chứng theo [`danh-gia/tieu-chi.md`](../danh-gia/tieu-chi.md): ✅ đã kiểm trên homelab, 📄 chỉ docs nói, ❌ trái docs, ❓ chưa rõ.

**Đọc xong chương này bạn trả lời được**

1. kagent là gì, giải quyết vấn đề gì so với tự chạy agent trong một Deployment.
2. Bức tranh lớn: những khái niệm nào, chúng nối với nhau ra sao.
3. Bộ tài liệu này gồm những chương nào, đọc theo thứ tự nào.
4. Sau 25 lab trên homelab, kagent 1.0.1 mạnh ở đâu, yếu ở đâu.

---

<a id="la-gi"></a>

## 1. kagent là gì

kagent là nền tảng mã nguồn mở chạy **trên Kubernetes** để vận hành AI agent:

- Hành vi và cách chạy của agent được khai báo bằng **custom resource** bình thường — quản lý bằng `kubectl`, GitOps, theo dõi như mọi workload khác.
- Mỗi cuộc hội thoại chạy trong **Agent Substrate**: một lớp tính toán có sandbox, cho agent **ngủ** giữa các lượt và thức dậy khi có tin nhắn — vì agent phần lớn thời gian chỉ ngồi chờ người hoặc chờ model.
- Do Solo.io tạo năm 2025, là dự án **CNCF sandbox**, giấy phép Apache 2.0. Có bản thương mại "Solo Enterprise for kagent" (nhiều cluster, observability, công cụ debug).
- Bản đang học: **1.0.1**, đi với Agent Substrate **1.0.0** (nguồn cố định trong [`upstream/1.0.1/NGUON.md`](../upstream/1.0.1/NGUON.md)). API vẫn là `v1alpha3`: cam kết tương thích bắt đầu từ 1.0 (migration chỉ thêm, mỗi minor tương thích với dòng trước) nhưng chưa phải API ổn định `v1`.

Docs nêu các việc kagent hướng tới: tự động hoá vận hành và xử lý sự cố thường ngày trên hạ tầng cloud-native, đóng gói kinh nghiệm vận hành thành agent dùng chung — ví dụ chẩn đoán lỗi kết nối qua nhiều service, debug Gateway/HTTPRoute, điều khiển rollout của Argo Rollouts.

**Kiểm chứng:** docs [`about/what-is-kagent`](../upstream/1.0.1/docs/about/what-is-kagent.md).

---

<a id="khac-gi"></a>

## 2. Khác gì so với tự chạy agent trong một Deployment

```mermaid
flowchart LR
    subgraph OLD["Agent trong một Deployment (kiểu 0.x)"]
        D["Pod chạy suốt ngày<br>mọi cuộc hội thoại chung pod<br>lệnh của model chạy chung kernel<br>API key nằm trong pod"]
    end
    subgraph NEW["kagent 1.0"]
        A1["Mỗi cuộc hội thoại một sandbox gVisor"]
        A2["Sandbox ngủ giữa các lượt<br>không giữ CPU/RAM khi nhàn rỗi"]
        A3["API key nằm ở egress gateway<br>agent chỉ có giá trị giữ chỗ"]
        A4["Mạng ra mặc định chặn<br>đích suy ra từ cấu hình agent"]
    end
    OLD -->|"1.0 làm lại từ đầu"| NEW
```

| Điểm | kagent 1.0 làm gì | Đã kiểm |
|---|---|---|
| Cô lập | mỗi cuộc hội thoại một sandbox (gVisor mặc định) — không cần viết `securityContext` cho từng agent | ✅ lab 10, 30 |
| Chi phí nhàn rỗi | ngủ ở mọi ranh giới lượt; thức dậy p50 160–170 ms | ✅ lab 30 |
| Bí mật | key API không vào agent; gateway chèn khi request đi qua | ✅ lab 11, 34 |
| Mạng | đi ra mặc định chặn, đích suy ra từ AgentTemplate | ✅ lab 11, 34 |

---

<a id="mo-hinh"></a>

## 3. Mô hình cốt lõi trong một hình

```mermaid
flowchart LR
    H["Harness<br>chạy thế nào"] --> A["Agent<br>ghép một cặp"]
    T["AgentTemplate<br>làm gì: model, prompt, tool, skill"] --> A
    A -->|"controller biên dịch"| R["Revision<br>ActorTemplate bất biến + golden snapshot"]
    R -->|"mỗi cuộc hội thoại"| S["Session<br>(PostgreSQL)"]
    S -->|"chạy trên"| X["Actor<br>sandbox, ngủ giữa các lượt"]
    X -->|"đặt lên"| W["Worker<br>(WorkerPool)"]
    X -->|"đi ra qua"| E["Egress gateway<br>chèn key, chặn đích lạ"]
```

1. Bạn khai báo **Harness** (bộ máy, image, WorkerPool, nơi lưu snapshot), **AgentTemplate** (model, prompt, tool, skill) và **Agent** (ghép hai thứ).
2. Controller biên dịch Agent thành **revision** — mã băm của cấu hình — và một ActorTemplate bất biến; Substrate chụp golden snapshot.
3. Mỗi cuộc hội thoại là một **Session** (lưu trong PostgreSQL) chạy trên một **Actor** (sandbox) của riêng nó. Session ghim revision lúc tạo, nên sửa cấu hình không làm hỏng cuộc hội thoại đang chạy.
4. Actor chạy trên **Worker** dựng sẵn, ngủ khi hết lượt; mọi kết nối ra ngoài đi qua **egress gateway**.

Chi tiết từng khái niệm ở [chương 01](01-khai-niem-cot-loi.md).

---

<a id="ban-do"></a>

## 4. Bản đồ bộ tài liệu

```mermaid
flowchart TB
    C00["00 Tổng quan"] --> C01["01 Khái niệm cốt lõi"] --> C02["02 Kiến trúc"]
    C02 --> C03["03 Cài đặt"]
    C02 --> C04["04 Model và provider"]
    C04 --> C05["05 Tool, MCP, subagent, skill"] --> C06["06 Hành vi agent"]
    C06 --> C07["07 Runtime"] --> C08["08 Sandbox và egress"] --> C09["09 Harness khác và BYO"]
    C09 --> C10["10 Bảo mật"] --> C11["11 Vận hành"]
    C12["12 API và giao diện<br>(tra cứu)"]
    G["glossary · troubleshooting<br>(tra cứu)"]
```

| Chương | Trả lời câu hỏi | Lab kiểm chứng |
|---|---|---|
| [01 — Khái niệm cốt lõi](01-khai-niem-cot-loi.md) | Harness, AgentTemplate, Agent, revision, Session, Actor là gì, nối nhau thế nào | 12, 13, 14, 30 |
| [02 — Kiến trúc](02-kien-truc.md) | thành phần nào, một tin nhắn đi qua những chặng nào, dữ liệu nằm đâu | 10, 11, 34 |
| [03 — Cài đặt](03-cai-dat.md) | cài bằng script Helm hay `kagent install`, cần chuẩn bị gì, kiểm tra và gỡ ra sao | 10 |
| [04 — Model và provider](04-model-va-provider.md) | ModelConfig, key đi đường nào, Gemini thực tế (quota, lỗi) | 11, 26, 31 |
| [05 — Tool, MCP, subagent, skill](05-tool-mcp-subagent-skill.md) | agent có những "tay chân" nào, quyền nằm ở đâu, hỏng trông ra sao | 20–23 |
| [06 — Hành vi agent](06-hanh-vi-agent.md) | prompt, duyệt tool, structured output, memory, nén ngữ cảnh, chạy định kỳ, chia sẻ | 13, 14, 24–28 |
| [07 — Runtime](07-runtime.md) | ngủ/thức, checkpoint, fork, Worker, sức chứa, sandbox class | 30, 33, 35 |
| [08 — Sandbox và egress](08-sandbox-va-egress.md) | Sandbox, EgressPolicy, chèn credential, chẩn đoán lần bị chặn | 33, 34 |
| [09 — Harness khác và BYO](09-harness-khac-va-byo.md) | `claude`, `codex`, `byo`: ràng buộc và hợp đồng A2A | 31, 32 |
| [10 — Bảo mật](10-bao-mat.md) | ai làm được gì, agent bị dắt mũi chạm được tới đâu, checklist cứng hoá | 11, 14, 20, 34 |
| [11 — Vận hành](11-van-hanh.md) | nâng cấp, DB, snapshot, hết hạn Session, đổi cấu hình, debug | 10, 11, 14, 28, 35 |
| [12 — API và giao diện](12-api-va-giao-dien.md) | tra nhanh CRD, đối tượng tạo qua API, CLI/UI/gRPC/A2A/MCP | tất cả |
| [glossary](glossary.md) · [troubleshooting](troubleshooting.md) | thuật ngữ · lỗi → nguyên nhân → cách sửa | tất cả |

Đọc nhanh để nắm lõi: 00 → 01 → 02 → 07. Đọc để dùng: thêm 03 → 04 → 05 → 06 → 08. Trước khi đưa vào môi trường dùng chung: 10 → 11.

---

<a id="tinh-nang"></a>

## 5. Tính năng chính

| Tính năng | Tóm tắt | Chương |
|---|---|---|
| Vòng đời agent bằng CRD | Harness, AgentTemplate, Agent; GitOps được | 01 |
| Sandbox mặc định | gVisor cho mọi Session; microVM tuỳ chọn (cần KVM + SandboxConfig) | 07 |
| Ngủ/thức, checkpoint, fork | Session nhàn rỗi không tốn tài nguyên; fork mang theo cả `/data` | 07 |
| Nhiều harness | `kagent`, `codex`, `claude`, `byo` | 09 |
| Tool qua MCP | cài sẵn kagent-tool-server (126 tool — docs ghi 124) và MCP của chính kagent | 05 |
| Agent làm tool cho agent | subagent chung Actor (nhận luôn hội thoại) hoặc `invoke_agent` (Actor riêng, trả kết quả) | 05 |
| Memory dài hạn | pgvector, theo agent + user | 06 |
| Duyệt tool, hỏi lại người dùng | `requireApproval`, `ask_user`, extension A2A `hitl/v1` | 06 |
| Structured output | JSON schema, kiểm lúc biên dịch và lúc chạy | 06 |
| Nén ngữ cảnh | cửa sổ trượt hoặc giữ đuôi; −34 % token qua 10 lượt | 06 |
| Chạy định kỳ | cron, mỗi lần một Session mới | 06 |
| Sandbox cho code | SandboxTemplate, CLI/gRPC/MCP, agent tự tạo Sandbox | 08 |
| EgressPolicy | cấp đích, chèn credential từ Secret hoặc Actor JWT | 08 |
| A2A | mọi Agent có endpoint A2A (HTTP và gRPC) | 12 |
| Skill và plugin | chỉ nguồn OCI chạy được ở 1.0.1 (git/S3 hỏng — kagent#3435) | 05 |

Toàn bộ 95 tính năng, mỗi tính năng một dòng kèm nguồn, lab và mức bằng chứng: [`danh-gia/ma-tran-tinh-nang.md`](../danh-gia/ma-tran-tinh-nang.md).

---

<a id="khac-0x"></a>

## 6. Khác gì so với 0.x

- 1.0 là bản "làm lại từ đầu": **không** nâng cấp tại chỗ từ 0.10.x, cần database mới, lịch sử Session không mang sang; không chạy song song 0.10.x và 1.0 trên một cluster (trùng ClusterRole); không hạ cấp được.
- Runtime rời khỏi Deployment: mỗi Session là một Actor trên Agent Substrate.
- API group `kagent.dev/v1alpha2` → `api.kagent.dev/v1alpha3`, không chuyển đổi tự động.
- `Agent` cũ → AgentTemplate + Harness + `Agent` mới (trùng tên, khác hoàn toàn); ToolServer → RemoteMCPServer; Memory → `Harness.spec.kagent.memory`; ModelConfig giữ lại (`apiKeyPassthrough` đổi thành `tokenPassthrough`).
- Bỏ hẳn: SandboxAgent (mọi agent 1.0 đều chạy trong sandbox), MCPServer/kmcp (lệnh `kagent mcp` cũng bỏ), AgentHarness, MCP server Grafana đi kèm.
- A2A luôn bật: `/agents/{namespace}/{name}` qua HTTP, field `tenant` qua gRPC.

**Kiểm chứng:** [`upstream/1.0.1/release-notes/`](../upstream/1.0.1/release-notes/), docs [`operations/upgrade-from-0x`](../upstream/1.0.1/docs/operations/upgrade-from-0x.md).

---

<a id="danh-gia"></a>

## 7. Đánh giá sau 25 lab

Tới 2026-11-30 đã chạy lab 10–14, 20–28, 30–35 — mỗi lab có một vòng chạy nguyên văn không phải sửa hướng dẫn; lab 4x (giao diện) và 5x (bảo mật, vận hành) chưa chạy. Kết luận đầy đủ và giả thuyết H1–H16: [`danh-gia/ket-luan.md`](../danh-gia/ket-luan.md).

```mermaid
flowchart LR
    subgraph PLUS["Mạnh"]
        P1["Cô lập theo từng hội thoại"]
        P2["Ngủ/thức rẻ: ~0,2 s"]
        P3["Key không vào agent"]
        P4["Revision bất biến"]
    end
    subgraph MINUS["Yếu"]
        M1["Mặc định không an toàn<br>insecure + cho phép tất cả"]
        M2["Lỗi cấu hình lặng lẽ"]
        M3["Không có log khi bị chặn egress"]
        M4["Cài đặt có yêu cầu docs không nhắc"]
    end
```

- **Cài đặt:** script Helm và `kagent install` đều ~1,5 phút, nhưng có yêu cầu node docs **không nhắc** — user namespace cho gVisor; trên Talos, CLI còn cần Helm 3, PodSecurity `privileged` và ConfigMap issuer tạo trước (✅ lab 10).
- **Cô lập:** key API không vào Actor (✅ lab 11, 34); egress mặc định chặn ngay ở bước DNS — nhưng lần bị chặn **không để lại log** nào (✅ lab 34); sandbox gVisor không có mạng, nhưng vượt RAM làm hỏng cả Sandbox (✅ lab 33).
- **Runtime:** ngủ ở mọi ranh giới lượt, thức p50 160–170 ms (✅ lab 30); Session đang ngủ sống qua mất Worker, sang node khác từ snapshot bền ~0,2 s (✅ lab 35). Actor đang chạy giữ 1 CPU / 1Gi — node ~3 CPU chạy được 2 Actor (✅ lab 33).
- **Tính năng agent** (lab 20–28): tool MCP, subagent, skill OCI, duyệt tool, structured output, memory, nén ngữ cảnh, chạy định kỳ đều chạy. Điểm yếu chung: lỗi cấu hình **lặng lẽ** (tool sai tên biến mất, URL không phân giải vẫn `Accepted` — lab 21; policy sai vẫn `Ready` — lab 34) và scheduled run kẹt `RUNNING` khi Actor crash (lab 28). ModelProviderConfig chưa có phần xử lý (❌ lab 11).
- **Model Gemini** (free tier): 15 request/phút và 500 request/ngày cho mỗi model; engine `kagent` gửi một request mỗi lượt và **không** thử lại 429/503 (✅).
- **Bảo mật mặc định:** chế độ `insecure` + bộ phân quyền cho phép tất cả: ai tới được cổng 8083 là làm được mọi thứ (✅ lab 14) — chỉ hợp homelab.
- **Docs có chỗ sai hoặc tự mâu thuẫn:** 10 chỗ đã xác nhận bằng lab (H16 trong kết luận) — ví dụ subagent (lab 22), skill "read-only" (lab 23), log 403 của egress (lab 34), câu lỗi khi thiếu Worker (lab 35).
- **Use case đã có kết luận:** [UC03](../danh-gia/use-cases/uc03-coding-agent-sandbox.md) coding agent trong sandbox — 🟡 dùng có điều kiện (3,3/5).

### Đánh giá theo tình huống

| Use case | Câu hỏi |
|---|---|
| [UC01](../danh-gia/use-cases/uc01-sre-chan-doan-su-co.md) | Agent SRE chẩn đoán sự cố trên cluster có an toàn không? |
| [UC02](../danh-gia/use-cases/uc02-bao-cao-dinh-ky.md) | Chạy báo cáo định kỳ bằng scheduled run |
| [UC03](../danh-gia/use-cases/uc03-coding-agent-sandbox.md) | Coding agent cần chỗ chạy code cô lập |
| [UC04](../danh-gia/use-cases/uc04-hoi-dap-tai-lieu-noi-bo.md) | Hỏi đáp tài liệu nội bộ |
| [UC05](../danh-gia/use-cases/uc05-nen-tang-nhieu-team.md) | Nền tảng agent cho nhiều team |
| [UC06](../danh-gia/use-cases/uc06-byo-tu-framework-khac.md) | Mang agent viết bằng framework khác vào |

---

## Tóm tắt

- kagent chạy AI agent trên Kubernetes bằng CRD; mỗi cuộc hội thoại một sandbox ngủ giữa các lượt (Agent Substrate).
- Năm khái niệm: Harness, AgentTemplate, Agent → revision → Session → Actor.
- Mạnh ở cô lập, chi phí nhàn rỗi, giữ key khỏi agent, revision bất biến; yếu ở bảo mật mặc định, lỗi cấu hình lặng lẽ, quan sát egress và các yêu cầu cài đặt docs không nhắc.
- Đọc tiếp theo bản đồ ở mục 4 — bắt đầu với [chương 01](01-khai-niem-cot-loi.md).

**Đọc tiếp:** [chương 01 — Khái niệm cốt lõi](01-khai-niem-cot-loi.md).
