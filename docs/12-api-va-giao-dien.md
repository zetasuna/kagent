# 12 — API và giao diện (tra cứu)

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết lại 2026-11-30: chương tra cứu — mỗi tài nguyên tóm mục đích, field chính, trạng thái, ràng buộc đã thấy, ví dụ tối giản (đã qua `kubectl apply --dry-run=server`) và chương giải thích chi tiết. Schema đầy đủ: [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/) hoặc `kubectl explain <kind>.spec --recursive`.

**Dùng chương này để**

1. Tra nhanh field của một CRD và chương nào giải thích nó.
2. Biết một đối tượng là CRD (khai báo được bằng git) hay đối tượng tạo qua API.
3. Chọn giao diện phù hợp: CLI, UI, gRPC, A2A, MCP.

Quy ước chung: mọi CRD của kagent thuộc `api.kagent.dev/v1alpha3` và đều **theo namespace**; trên cluster có cả 0.x thì gọi tên đầy đủ (`agents.api.kagent.dev`). Tên trong tham chiếu (template, Harness, ModelConfig, server, policy…) được tìm trong namespace của tài nguyên tham chiếu, trừ khi CRD có field `namespace`/`allowedNamespaces` riêng.

---

<a id="quan-he"></a>

## 1. Quan hệ giữa các tài nguyên

```mermaid
flowchart LR
    Agent -->|"template.ref"| AgentTemplate
    Agent -->|"harnessRef"| Harness
    Agent -->|"egressPolicyRefs"| EgressPolicy
    AgentTemplate -->|"modelConfig"| ModelConfig
    AgentTemplate -->|"tools.mcp.server"| RemoteMCPServer
    AgentTemplate -->|"tools.subAgent.templateRef"| AT2["AgentTemplate (subagent)"]
    AgentTemplate -->|"skills, plugins"| OCI["Image OCI pin digest"]
    AgentTemplate -->|"systemPromptFrom, outputSchemaFrom"| CM["ConfigMap"]
    Harness -->|"substrate.workerPoolRef"| WorkerPool
    Harness -->|"kagent.memory.modelConfigRef"| MCE["ModelConfig (embedding)"]
    WorkerPool -->|"configRef"| SandboxConfig
    SandboxTemplate -->|"workerPoolRef"| WorkerPool
    SandboxTemplate -->|"egressPolicyRefs"| EgressPolicy
    ModelConfig -->|"apiKeySecret"| Secret
    EgressPolicy -->|"secretKeyRef"| Secret
    RemoteMCPServer -->|"headersFrom"| Secret
```

---

<a id="crd-kagent"></a>

## 2. CRD của kagent (`api.kagent.dev/v1alpha3`)

<a id="harness"></a>

### Harness — agent được chạy thế nào · [chương 01](01-khai-niem-cot-loi.md#harness), [09](09-harness-khac-va-byo.md)

| Field | Ý nghĩa |
|---|---|
| `kagent` \| `codex` \| `claude` \| `byo` | chọn đúng **một** bộ máy; `kagent` có thêm `memory`, `compaction` |
| `workload.image`, `.command`, `.args` | image (pin `@sha256:`) và lệnh; `byo` bắt buộc `image` + `command` |
| `env[]` | biến môi trường giá trị cố định; tên trùng biến CA của gateway bị cấm |
| `substrate.workerPoolRef.name`, `substrate.snapshotPolicy.location` | WorkerPool và nơi lưu snapshot (bắt buộc khối `substrate`) |

Không có status. Ràng buộc đã thấy: image chỉ có tag bị chặn bởi pattern `^[^[:space:]@]+@sha256:[a-f0-9]{64}$`; `byo` thiếu `command`/`image` bị từ chối; 4 luật CEL của `compaction` (✅ lab 12, 27, 32).

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: Harness
metadata:
  name: my-harness
  namespace: kagent
spec:
  kagent: {}
  substrate:
    workerPoolRef:
      name: kagent-default
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/
```

<a id="agenttemplate"></a>

### AgentTemplate — agent làm gì · [chương 01](01-khai-niem-cot-loi.md#agenttemplate), [05](05-tool-mcp-subagent-skill.md), [06](06-hanh-vi-agent.md)

| Field | Ý nghĩa |
|---|---|
| `description` | mô tả; hiện ở agent card, dùng được trong prompt |
| `modelConfig.name` | ModelConfig (tuỳ chọn với `byo`) |
| `systemPrompt` \| `systemPromptFrom` | prompt viết thẳng hoặc từ ConfigMap (loại trừ nhau) |
| `promptTemplate.dataSources[]` | ConfigMap được phép `include` trong prompt |
| `tools[]` | mỗi mục đúng một trong `mcp {server {kind: RemoteMCPServer, name}, tools[] (≤ 50), requireApproval}` và `subAgent {name, description, templateRef}` |
| `skills[]` | `name`, `source.oci` \| `git` \| `bucket.s3`, `source.path` (≤ 50 skill) |
| `plugins[]` | `source`, `skills[]` (allowlist, ≤ 20 plugin) |
| `outputSchema` \| `outputSchemaFrom`, `outputSchemaStrict` | JSON schema của câu trả lời |

Không có status (Agent báo thay). API chặn: `tools[].mcp.server` có `apiGroup`; nguồn OCI không pin digest, commit git viết tắt, một skill hai nguồn, trùng tên skill; đặt cả hai field prompt hoặc cả hai field schema. API **không** chặn — controller mới chặn qua condition của Agent: tên skill có `/`, cây subagent sai luật, schema ngoài portable profile (✅ lab 13, 21, 22, 23, 25).

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: AgentTemplate
metadata:
  name: my-template
  namespace: kagent
spec:
  description: Tra loi ngan gon.
  modelConfig:
    name: default-model-config
  systemPrompt: You are a concise assistant.
  tools:
    - mcp:
        server:
          kind: RemoteMCPServer
          name: kagent-tool-server
        tools: [k8s_get_resources]
```

<a id="agent"></a>

### Agent — ghép template với Harness · [chương 01](01-khai-niem-cot-loi.md#agent)

| Field | Ý nghĩa |
|---|---|
| `template.ref.name` \| `template.inline` | template có sẵn hoặc spec đầy đủ viết thẳng |
| `harnessRef.name` | bắt buộc, không có dạng inline |
| `egressPolicyRefs[].name` | ≤ 16 policy cùng namespace |

Status: `desiredRevision`, `latestSuccessfulRevision`, `warnings`, `workloadImage`, `conditions` — 5 condition `Accepted`, `EgressPoliciesApplied`, `ResolvedRefs`, `Compatible`, `Ready` (✅ lab 11, 12). Reason hay gặp: `ReferenceResolutionFailed`, `WorkerPoolNotFound`, `UnsupportedConfiguration`, `ActorTemplateInvalid`, `Blocked`, `ActorTemplatePending`, `ActorTemplateRetrying`.

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: Agent
metadata:
  name: my-agent
  namespace: kagent
spec:
  template:
    ref:
      name: my-template
  harnessRef:
    name: kagent-default
```

<a id="modelconfig"></a>

### ModelConfig — model và credential · [chương 04](04-model-va-provider.md)

| Field | Ý nghĩa |
|---|---|
| `provider` | OpenAI (mặc định), Anthropic, AzureOpenAI, Ollama, Gemini, Bedrock, Foundry, Mistral; `AnthropicVertexAI`, `GeminiVertexAI`, `SAPAICore` có trong enum nhưng bị từ chối khi dùng credential |
| `model` | bắt buộc; tên sai **không** bị phát hiện tới lúc gọi |
| `apiKeySecret` + `apiKeySecretKey` \| `tokenPassthrough` \| `actorJwt` | đúng một kiểu xác thực |
| khối riêng (`gemini`, `openAI.baseUrl`, `openAI.apiFormat`…) | tuỳ chọn theo provider |
| `stream`, `defaultHeaders`, `tls`, `allowedNamespaces` | stream, header thêm, TLS, chia sẻ giữa namespace |

Status: `Accepted`, `ResolvedRefs`, `secretHash`. Tên ngắn `mc`. 4 luật CEL lúc apply (✅ lab 11).

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig
metadata:
  name: my-gemini
  namespace: kagent
spec:
  provider: Gemini
  model: gemini-3.5-flash-lite
  apiKeySecret: kagent-gemini
  apiKeySecretKey: GOOGLE_API_KEY
```

<a id="modelproviderconfig"></a>

### ModelProviderConfig — chưa có phần xử lý ở 1.0.1 · [chương 04](04-model-va-provider.md#modelproviderconfig)

Field: `type` (chỉ `OpenAI`), `endpoint`, `discoveryAuth.secretRef`, `modelConfigTemplate`. Thực tế: object được nhận, `status` mãi `null`, không sinh ModelConfig nào (❌ lab 11). Tên ngắn `mprov`. Ví dụ: [`labs/11-modelconfig/manifests/05-modelproviderconfig.yaml`](../labs/11-modelconfig/manifests/05-modelproviderconfig.yaml).

<a id="remotemcpserver"></a>

### RemoteMCPServer — MCP server agent gọi tới · [chương 05](05-tool-mcp-subagent-skill.md#mcp)

| Field | Ý nghĩa |
|---|---|
| `url`, `description` | bắt buộc; URL dùng tên miền đầy đủ của Service |
| `protocol` | `STREAMABLE_HTTP` (mặc định) hoặc `SSE` |
| `timeout`, `sseReadTimeout`, `terminateOnClose` | thời gian chờ, kết nối |
| `headersFrom[]` | header giá trị cố định hoặc từ Secret/ConfigMap (từ Secret thì gateway chèn) |
| `tls`, `tokenPassthrough` \| `actorJwt`, `allowedNamespaces` | TLS, xác thực, chia sẻ |

Status: `Accepted` (reason `DiscoverySucceeded`), `discoveredTools[]`. Có sẵn sau khi cài: `kagent-tool-server` (126 tool), `kagent-api` (MCP của controller) (✅). Tên ngắn `rmcps`.

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: RemoteMCPServer
metadata:
  name: my-mcp
  namespace: kagent
spec:
  description: MCP server cua toi
  url: http://my-mcp.my-ns.svc.cluster.local:8000/mcp
  protocol: STREAMABLE_HTTP
```

<a id="egresspolicy"></a>

### EgressPolicy — cấp thêm đích đi ra · [chương 08](08-sandbox-va-egress.md#egresspolicy)

| Field | Ý nghĩa |
|---|---|
| `destinations[]` (1–64) | mỗi mục một `origin` `http(s)://host[:port]`; wildcard chỉ nhãn trái cùng |
| `destinations[].authentication` | `header`, `prefix`, đúng một trong `secretKeyRef` và `actorJwt {audiences, expirationSeconds}` |

API chặn: origin là IP, có path, `*`, `https://*.com`; wildcard kèm credential (`authentication requires an exact HTTP(S) origin`); header `Host` (`this header cannot carry an egress credential`) (✅ lab 34).

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: EgressPolicy
metadata:
  name: pypi
  namespace: kagent
spec:
  destinations:
    - origin: https://pypi.org
    - origin: https://files.pythonhosted.org
```

<a id="sandboxtemplate"></a>

### SandboxTemplate — môi trường cho Sandbox · [chương 08](08-sandbox-va-egress.md#template)

| Field | Ý nghĩa |
|---|---|
| `workload.image` | bắt buộc, pin digest |
| `env[]` | chỉ `value`; `valueFrom` bị từ chối (`unknown field`) |
| `substrate.workerPoolRef`, `substrate.snapshotPolicy` | WorkerPool, nơi lưu snapshot |
| `egressPolicyRefs[]` | ≤ 16 |

CPU, RAM, TTL do bản cài đặt chung (`config.sandboxes.*`), template không đổi được. Status: `Ready` (reason `Preparing`, `Prepared`, `ActorTemplateRetrying`), `EgressPoliciesApplied` (✅ lab 33, 34).

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: SandboxTemplate
metadata:
  name: python
  namespace: kagent
spec:
  workload:
    image: docker.io/library/python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7
  substrate:
    workerPoolRef:
      name: kagent-default
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/
```

---

<a id="crd-substrate"></a>

## 3. CRD của Agent Substrate (`ate.dev/v1`)

<a id="workerpool"></a>

### WorkerPool (theo namespace) · [chương 07](07-runtime.md#worker)

| Field | Ý nghĩa |
|---|---|
| `replicas` | số Worker; có scale subresource (`kubectl scale`) |
| `workerImage` | `ateworker-gvisor` hoặc `ateworker-microvm`, phải khớp class |
| `sandboxClasses[]` | đúng một mục; tên không đổi được sau khi tạo; `configRef` trỏ SandboxConfig |
| `template` | metadata, ServiceAccount, resources, nodeSelector, tolerations… của pod Worker |

Status: `replicas`, `readyReplicas`, `sandboxClasses[].conditions` (`Resolved`). Cột `kubectl get`: DESIRED, REPLICAS, READY, SANDBOXCONFIG, RESOLVED. Chart kagent tạo `kagent-default` (✅ lab 35).

```yaml
apiVersion: ate.dev/v1
kind: WorkerPool
metadata:
  name: kagent-default
  namespace: kagent
spec:
  replicas: 1
  workerImage: ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.0
  sandboxClasses:
    - name: gvisor
      configRef:
        name: gvisor-default
```

### SandboxConfig (cấp cluster)

Mô tả file runtime cho một sandbox class (`sandboxClass`, `versions`, `defaultVersion`). Chart Substrate tạo `gvisor-default` (DEFAULT `v7`); `microvm` phải tạo bằng `ate-setup` của repo Substrate (✅ lab 35).

### CSIDriverConfig (cấp cluster)

Khai báo một CSI driver (`driverName`, `controllerEndpoint`, `tls`) để ActorTemplate dùng volume CSI. kagent không dùng trong cấu hình mặc định; docs kagent không nhắc tới (❓).

---

<a id="imperative"></a>

## 4. Đối tượng tạo qua API (không phải CRD)

Nằm trong PostgreSQL, **không** khai báo bằng git được.

| Đối tượng | Tạo/quản lý qua | Chương · lab |
|---|---|---|
| Session | UI, CLI `kagent agent session …`, gRPC `SessionService`, A2A, MCP (`create_session`, `invoke_agent`) | [01](01-khai-niem-cot-loi.md#session) · lab 14 |
| Share | gRPC `SessionService` (`CreateSessionShare`, `ListSessionShares`, `RevokeSessionShare`); CLI không có lệnh | [06](06-hanh-vi-agent.md#share) · lab 14 |
| Checkpoint, fork | gRPC `CheckpointService` (`CreateCheckpoint`, `ForkSession`, `ListCheckpoints`, `DeleteCheckpoint`), MCP; chưa có lệnh CLI | [07](07-runtime.md#checkpoint-fork) · lab 30 |
| Sandbox | CLI `kagent sandbox …`, gRPC `SandboxService`, MCP (sandbox tools của `kagent-api`) | [08](08-sandbox-va-egress.md#dung-sandbox) · lab 33 |
| ScheduledRun | UI, gRPC `ScheduledRunService`; CLI không quản lý | [06](06-hanh-vi-agent.md#scheduled-runs) · lab 28 |
| Memory | agent tự ghi (`save_memory`); đọc/xoá qua gRPC `kagent.runtime.v1.MemoryService` | [06](06-hanh-vi-agent.md#memory) · lab 26 |
| Push callback | CLI (`kagent agent invoke` có cấu hình push), A2A push notification | lab 42 |
| Actor, ActorTemplate, Tag (của Substrate) | chỉ đọc: `kubectl ate get actor / actor-template / tag`, gRPC `SystemService` của controller | [07](07-runtime.md#quan-sat) · lab 30, 35 |

---

<a id="giao-dien"></a>

## 5. Giao diện

Mọi giao diện của kagent đi qua **một cổng**: `kagent-controller:8083`.

```mermaid
flowchart LR
    CLI["CLI kagent<br>(tự port-forward nếu 8083 trống)"] --> P
    UI["UI (kagent-ui :8080)"] --> P
    GR["grpcurl / ứng dụng gRPC"] --> P
    A2A["Agent khác, client A2A"] --> P
    MCPC["MCP client<br>Claude Code, Cursor…"] --> P
    P["kagent-controller :8083"]
    P --> R1["REST + A2A HTTP<br>/agents/{ns}/{name}"]
    P --> R2["gRPC kagent.api.v1.*<br>lf.a2a.v1.A2AService"]
    P --> R3["MCP /mcp<br>(Streamable HTTP, stateless)"]
```

| Giao diện | Điểm truy cập | Ghi chú | Lab |
|---|---|---|---|
| UI | Service `kagent-ui` (8080) | repo mở bằng `kubectl -n kagent port-forward svc/kagent-ui 8082:8080`; đính kèm file chỉ với harness `kagent` | 40 |
| CLI / TUI | `kagent` | mặc định gọi `http://localhost:8083`; cổng trống thì tự chạy port-forward tạm cho từng lệnh (✅ lab 11–14); `--api-url` để trỏ nơi khác; `--user-id` đổi danh tính khi `insecure`; không bật extension HITL nên không duyệt tool được | 41 |
| gRPC API | `kagent.api.v1.*` trên 8083: `SessionService`, `CheckpointService`, `SandboxService`, `SandboxTemplateService`, `ScheduledRunService`, `SystemService`, `AgentIdentityService`; `kagent.runtime.v1.MemoryService` | reflection **tắt** mặc định (`config.server.grpcReflection`) — script cài bật, nên `grpcurl` liệt kê được service | 42 |
| A2A | HTTP JSON-RPC `/agents/{namespace}/{name}`, agent card `/.well-known/agent-card.json`; gRPC `lf.a2a.v1.A2AService` (`SendMessage`, `SendStreamingMessage`, `GetTask`, `ListTasks`, `GetExtendedAgentCard`) với `tenant: <ns>/<name>` | `contextId` = ID Session; HITL cần header `A2A-Extensions: https://kagent.dev/extensions/hitl/v1` | 14, 24, 42 |
| MCP server của kagent | `http://localhost:8083/mcp`; RemoteMCPServer `kagent-api` cho agent | tool: Session, checkpoint, sandbox, `invoke_agent`; ghi file sandbox tối đa 1 MiB mỗi lần | 22, 33, 43 |

Ví dụ gọi gRPC (repo đặt `grpcurl` ở `.runs/grpcurl/`):

```bash
grpcurl -plaintext -H 'x-user-id: admin@kagent.dev' localhost:8083 list                      # liệt kê service (cần reflection)
grpcurl -plaintext -d '{"sessionId": "<sid>"}' localhost:8083 kagent.api.v1.SessionService/GetSession
```

**Kiểm chứng:** docs [`reference/api-ref`](../upstream/1.0.1/docs/reference/api-ref.md) · [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/) · các lab ghi ở từng mục.

---

## Tóm tắt

- 8 CRD của kagent (`api.kagent.dev/v1alpha3`, theo namespace) + 3 CRD của Substrate (`ate.dev/v1`): khai báo được bằng git.
- Session, share, checkpoint, sandbox, schedule, memory là đối tượng tạo qua API, nằm trong PostgreSQL — không GitOps được.
- Mọi giao diện (CLI, UI, gRPC, A2A, MCP) đi qua cổng 8083 của controller.

**Đọc tiếp:** [glossary](glossary.md) để tra thuật ngữ, [troubleshooting](troubleshooting.md) để tra lỗi.
