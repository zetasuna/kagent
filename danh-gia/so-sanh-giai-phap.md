# So sánh với giải pháp khác

> Trạng thái: ⬜ khung — mới điền cột kagent (📄). Mọi ô của giải pháp khác phải có nguồn (link docs/repo,
> phiên bản, ngày đọc) như cột kagent; chưa có nguồn thì để `—`.

## Ứng viên và lý do so sánh

| Ứng viên | So với use case | Vì sao đưa vào |
|---|---|---|
| kagent 0.10.x | tất cả | Kiến trúc trước của chính kagent — hiểu bản 1.0 đánh đổi những gì |
| HolmesGPT | UC01 | Công cụ AI chẩn đoán sự cố K8s chuyên biệt |
| k8sgpt | UC01, UC02 | Công cụ phân tích cluster bằng LLM, có operator |
| Tự dựng: LangGraph/ADK + Deployment | UC04, UC06 | Phương án "không dùng nền tảng" |
| Claude Code / Codex headless trong Job | UC03 | Coding agent chạy một lần, không cần nền tảng |

## Bảng so sánh

| Tiêu chí | kagent 1.0.1 (📄) | kagent 0.10.x | HolmesGPT | k8sgpt | Tự dựng | Claude Code/Codex trong Job |
|---|---|---|---|---|---|---|
| Mục tiêu chính | Nền tảng chạy agent trên K8s, nhiều runtime | — | — | — | — | — |
| Mô hình chạy agent | Mỗi Session là một Actor trong sandbox, suspend sau mỗi lượt (`about/core-concepts`) | — | — | — | — | — |
| Cô lập | gVisor/microVM, egress default-deny, credential ở gateway (`about/substrate-runtime/*`) | — | — | — | — | — |
| State/Session | Session, checkpoint, fork, memory (pgvector) trong Postgres | — | — | — | — | — |
| Giao thức | MCP (tool + MCP server của kagent), A2A (HTTP, gRPC) | — | — | — | — | — |
| Đa người dùng | Có danh tính nhưng authorizer OSS cho phép mọi thao tác (`operations/multiple-namespaces`) | — | — | — | — | — |
| Provider model | 8 provider trên harness `kagent`; `claude`/`codex` hẹp hơn (`agents/agent-harness`) | — | — | — | — | — |
| Observability | OTel trace/metrics, telemetry Substrate, audit prompt | — | — | — | — | — |
| Độ trưởng thành | API `v1alpha3`, 1.0 là bản "clean break" từ 0.10.x (`reference/versions`) | — | — | — | — | — |
| Chi phí vận hành | 6 chart, 3 namespace, Postgres, object store, K8s ≥ 1.37 (`setup/installation`) | — | — | — | — | — |
| Giấy phép | — | — | — | — | — | — |

## Nguồn đã đọc

| Ứng viên | Nguồn | Phiên bản | Ngày đọc |
|---|---|---|---|
| kagent 1.0.1 | [`upstream/1.0.1/NGUON.md`](../upstream/1.0.1/NGUON.md) | 1.0.1 | 2026-11-26 |
