# 01 — Khái niệm cốt lõi

> Trạng thái: ⬜ dàn ý · Nguồn chính: `about/core-concepts`, `reference/glossary`, `reference/faq`

## Ba tài nguyên định nghĩa một agent (📄 `about/core-concepts`)

| Tài nguyên | Trả lời câu hỏi | Field tiêu biểu | Lab |
|---|---|---|:---:|
| Harness | Agent chạy *thế nào*: runtime `kagent`/`codex`/`claude`/`byo`, WorkerPool, snapshot, env | `spec.kagent`, `spec.substrate.workerPoolRef` | 12, 31, 32 |
| AgentTemplate | Agent làm *gì*: model, prompt, tools, skills, plugins, output schema | `spec.modelConfig`, `spec.tools` | 12, 13 |
| Agent | Ghép một template (`ref` hoặc `inline`) với một Harness | `spec.harnessRef` | 12 |

- Vì sao tách Harness khỏi AgentTemplate: cùng một "việc" chạy được trên nhiều runtime — `reference/faq`
- Ràng buộc: `harnessRef` chỉ trong cùng namespace

## Revision
- Mỗi lần biên dịch tạo một revision bất biến → ActorTemplate; Session ghim revision lúc tạo
- Hệ quả: sửa cấu hình không ảnh hưởng Session đang chạy (`operations/debug#an-edit-to-an-agenttemplate-has-no-effect`) → lab 13

## Session và Actor
- Session = một cuộc hội thoại; mỗi Session chạy trong một Actor (sandbox gVisor mặc định)
- Actor suspend sau mỗi lượt, resume khi có tin nhắn mới (`about/substrate-runtime/suspend-and-resume`) → lab 30
- Checkpoint và fork Session → lab 30

## Subagent
- `tools[].subAgent`: lồng 1 cấp, cả cây chạy trong một Actor; subagent nhận luôn lượt hội thoại
  (`about/core-concepts#subagent-tools`, `examples/agent-delegation`) → lab 22

## Khai báo (CRD) và imperative

| Loại | Danh sách | Quản lý bằng |
|---|---|---|
| CRD kagent `api.kagent.dev/v1alpha3` | Agent, AgentTemplate, Harness, ModelConfig, ModelProviderConfig, RemoteMCPServer, EgressPolicy, SandboxTemplate | kubectl, GitOps |
| CRD Substrate `ate.dev/v1` | WorkerPool (namespaced), SandboxConfig, CSIDriverConfig (cluster) | kubectl, GitOps |
| Đối tượng imperative (lưu Postgres) | Session, Checkpoint/Fork, Sandbox, ScheduledRun, Share, Memory | UI, CLI, gRPC, A2A, MCP |

- Hệ quả: phần imperative không quản lý bằng GitOps được (ví dụ schedule — UC02)
- Schema đầy đủ: [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/)

## Hai mặt phẳng phân quyền
- Mặt phẳng người dùng (API controller) và mặt phẳng runtime (Actor JWT) — `about/architecture/kagent#two-authorization-planes`
- Chi tiết và rủi ro: [05 — Bảo mật](05-bao-mat.md)

## Câu hỏi mở
-
