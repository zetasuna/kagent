# 02 — Kiến trúc

> Trạng thái: ⬜ dàn ý · Nguồn chính: `about/architecture/*`, `about/substrate-runtime/*`

## Sơ đồ tổng thể
- (sơ đồ: UI/CLI/A2A/MCP → controller → Substrate API → atenet-router → Actor trên worker → atenet-egress → LLM / MCP)

## Thành phần kagent (namespace `kagent`)
- `kagent-controller` — reconcile CRD, biên dịch revision, API (HTTP/gRPC, cổng 8083), scheduler, push
- `kagent-ui` — giao diện web
- `kagent-tools` — kagent-tool-server (MCP) chứa tool có sẵn; RemoteMCPServer `kagent-tool-server`
- RemoteMCPServer `kagent-api` — MCP server của chính kagent
- WorkerPool `kagent-default` — worker chạy Actor (gVisor)
- Harness `kagent-default`, `codex-default`, `claude-default` (khi `harnesses.enabled=true`)
- PostgreSQL — schema `kagent`

## Thành phần Agent Substrate (namespace `ate-system`) — đối chiếu `rendered/substrate.default.yaml`
- `ate-api-server`, `ate-controller`, `ate-idp-server`
- `atelet` (DaemonSet trên mỗi node)
- `atenet-router` (ingress tới Actor), `atenet-egress` (gateway đi ra)
- `k8s-credential-provider`
- `rustfs` — object store S3 lưu snapshot (bucket `ate-snapshots`)
- PodCertificate controller (namespace `podcertificate-controller-system`)

## Khái niệm của Substrate (📄 `about/architecture/agent-substrate`)
- ActorTemplate, Worker và WorkerPool, Atespace, sandboxing, suspend/snapshot/resume

## Luồng một request
- Từ lúc người dùng gửi tin nhắn tới khi agent trả lời: xác thực → Session → resume Actor → model/tool qua egress → suspend

## Luồng egress (📄 `about/substrate-runtime/networking-and-egress`)
- Gateway cho phép kết nối thế nào, khớp rule, sinh policy từ AgentTemplate, chèn credential

## Lưu trữ
- Postgres: schema `kagent` (Session, schedule, memory…), schema `substrate`
- rustfs: golden snapshot và snapshot của từng Actor

## Tham khảo
- [01 — Khái niệm cốt lõi](01-khai-niem-cot-loi.md)
