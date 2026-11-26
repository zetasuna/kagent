# 04 — API reference

> Trạng thái: ⬜ dàn ý · Mỗi CRD: mục đích · field quan trọng · ví dụ tối giản · lab.
> Schema đầy đủ: [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/) · trên cluster: `kubectl explain <kind>.spec --recursive`
> · tham chiếu upstream: `reference/api-ref`

## CRD `api.kagent.dev/v1alpha3`
### Harness — lab 12, 31, 32
### AgentTemplate — lab 12, 13
### Agent — lab 12
### ModelConfig — lab 11
### ModelProviderConfig — lab 11
### RemoteMCPServer — lab 21
### EgressPolicy — lab 34
### SandboxTemplate — lab 33

## CRD `ate.dev/v1` (Agent Substrate)
### WorkerPool (namespaced) — lab 35
### SandboxConfig (cluster) — lab 35
### CSIDriverConfig (cluster)

## Đối tượng imperative (không phải CRD)

| Đối tượng | Tạo/quản lý qua | Lab |
|---|---|:---:|
| Session | UI, CLI, gRPC, A2A, MCP | 14 |
| Checkpoint / Fork | gRPC `CheckpointService`, MCP (chưa có lệnh CLI) | 30 |
| Sandbox | CLI, gRPC, MCP | 33 |
| ScheduledRun | UI, gRPC | 28 |
| Share | gRPC (`CreateSessionShareRequest`); UI ❓ | 14 |
| Memory | agent tự ghi; đọc/xoá qua gRPC `MemoryService` (chưa có lệnh CLI) | 26 |
| Actor (Substrate) | `kubectl ate get actors` | 30 |

## Giao diện

| Giao diện | Điểm truy cập | Lab |
|---|---|:---:|
| UI | Service `kagent-ui` | 40 |
| CLI / TUI | `kagent` | 41 |
| gRPC API | `kagent.api.v1.*` (reflection tắt mặc định) | 42 |
| A2A | HTTP `/agents/{namespace}/{name}`, agent card `/.well-known/agent-card.json`; gRPC | 42 |
| MCP server của kagent | RemoteMCPServer `kagent-api` | 43 |

## Quan hệ giữa các tài nguyên
- (sơ đồ: Agent → AgentTemplate → ModelConfig / RemoteMCPServer / skills; Agent → Harness → WorkerPool → SandboxConfig;
  Agent → EgressPolicy)
