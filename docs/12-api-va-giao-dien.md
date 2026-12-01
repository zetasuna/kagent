# 12 — API và giao diện (tra cứu)

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): chương tra cứu — mỗi loại resource có một câu **"Nói đơn giản"**, bảng field chính, trạng thái, ràng buộc đã thấy, ví dụ tối giản (đã qua `kubectl apply --dry-run=server`) và chương giải thích chi tiết; nguồn ở dòng **"Bằng chứng"**. Schema đầy đủ: [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/) hoặc `kubectl explain <kind>.spec --recursive`.

**Dùng chương này để**

1. Tra nhanh field của một loại resource (CRD) và chương nào giải thích nó.
2. Biết một thứ là resource Kubernetes (khai được bằng file trong git) hay bản ghi tạo qua API.
3. Chọn cách giao tiếp phù hợp: CLI, giao diện web, gRPC, A2A, MCP.

**Cần đọc trước:** [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#yaml) (YAML, CRD, `kubectl`), [chương 01](01-khai-niem-cot-loi.md) (các khái niệm).

### Cách đọc các bảng

> **Nói đơn giản.** Mỗi loại resource có phần **`spec`** — điều bạn muốn (bạn viết) — và phần **`status`** — tình trạng thực tế (kagent viết, bạn chỉ đọc). Trong `status` thường có các **condition** (hình dung: ô kiểm) như `Ready=True`; condition nào `False` thì kèm **reason** (mã lý do) và **message** (thông báo).

| Từ trong bảng | Nghĩa |
|---|---|
| field | một ô trong resource, ví dụ `spec.harnessRef.name` |
| `a` \| `b` | chọn đúng một trong hai |
| condition, reason | dòng trạng thái và mã lý do ngắn, ví dụ `Compatible=False [UnsupportedConfiguration]` |
| luật CEL, pattern | quy tắc Kubernetes kiểm **ngay lúc apply**; sai là bị từ chối, resource không được lưu |
| enum | danh sách giá trị được phép |
| tên ngắn | tên gõ tắt cho `kubectl get`, ví dụ `kubectl get mc` |
| theo namespace / cấp cluster | resource nằm trong một namespace / dùng chung cả cluster |

Quy ước chung: mọi CRD của kagent thuộc `api.kagent.dev/v1alpha3` và đều **theo namespace**; trên cluster có cả kagent 0.x thì gọi tên đầy đủ (`agents.api.kagent.dev`). Tên trong các tham chiếu (template, Harness, ModelConfig, server, EgressPolicy…) được tìm trong namespace của resource tham chiếu, trừ khi CRD có field `namespace`/`allowedNamespaces` riêng.

---

<a id="quan-he"></a>

## 1. Quan hệ giữa các loại resource

> **Nói đơn giản.** **Agent** ghép **AgentTemplate** (agent làm gì) với **Harness** (agent chạy thế nào). AgentTemplate gọi tới ModelConfig, MCP server, subagent, skill; Harness gọi tới WorkerPool; nhiều resource gọi tới Secret. Mũi tên dưới đây là "resource này gọi tên resource kia ở field nào".

```mermaid
flowchart LR
    Agent -->|"template.ref"| AgentTemplate
    Agent -->|"harnessRef"| Harness
    Agent -->|"egressPolicyRefs"| EgressPolicy
    AgentTemplate -->|"modelConfig"| ModelConfig
    AgentTemplate -->|"tools.mcp.server"| RemoteMCPServer
    AgentTemplate -->|"tools.subAgent.templateRef"| AT2["AgentTemplate (subagent)"]
    AgentTemplate -->|"skills, plugins"| OCI["Image OCI ghim digest"]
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

> **Nói đơn giản.** Harness (hình dung: quy chế làm việc): harness nào chạy agent, ở WorkerPool nào, snapshot lưu ở đâu.

| Field | Ý nghĩa |
|---|---|
| `kagent` \| `codex` \| `claude` \| `byo` | chọn đúng **một** harness; `kagent` có thêm `memory`, `compaction` |
| `workload.image`, `.command`, `.args` | image (ghim `@sha256:`) và lệnh chạy; `byo` bắt buộc `image` + `command` |
| `env[]` | biến môi trường giá trị cố định; tên trùng biến CA của egress gateway bị cấm |
| `substrate.workerPoolRef.name`, `substrate.snapshotPolicy.location` | WorkerPool và nơi cất snapshot (bắt buộc khối `substrate`) |

Không có status. Ràng buộc đã thấy: image chỉ có tag bị chặn bởi pattern `^[^[:space:]@]+@sha256:[a-f0-9]{64}$`; `byo` thiếu `command`/`image` bị từ chối; 4 luật CEL của `compaction`.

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

**Bằng chứng:** ✅ lab 12, 27, 32 — pattern digest, `byo` thiếu `command`/`image`, 4 luật CEL của `compaction`.

<a id="agenttemplate"></a>

### AgentTemplate — agent làm gì · [chương 01](01-khai-niem-cot-loi.md#agenttemplate), [05](05-tool-mcp-subagent-skill.md), [06](06-hanh-vi-agent.md)

> **Nói đơn giản.** AgentTemplate (hình dung: bản mô tả công việc): dùng model nào, system prompt gì, tool nào, subagent nào, skill nào, trả lời theo schema nào.

| Field | Ý nghĩa |
|---|---|
| `description` | mô tả; hiện ở agent card, dùng được trong system prompt |
| `modelConfig.name` | ModelConfig (tuỳ chọn với `byo`) |
| `systemPrompt` \| `systemPromptFrom` | system prompt viết thẳng hoặc lấy từ ConfigMap (chọn một) |
| `promptTemplate.dataSources[]` | ConfigMap được phép `include` trong system prompt |
| `tools[]` | mỗi mục đúng một trong `mcp {server {kind: RemoteMCPServer, name}, tools[] (≤ 50), requireApproval}` và `subAgent {name, description, templateRef}` |
| `skills[]` | `name`, `source.oci` \| `git` \| `bucket.s3`, `source.path` (≤ 50 skill) |
| `plugins[]` | `source`, `skills[]` (allowlist, ≤ 20 plugin) |
| `outputSchema` \| `outputSchemaFrom`, `outputSchemaStrict` | JSON schema của câu trả lời |

Không có status (Agent báo thay). Kubernetes chặn ngay: `tools[].mcp.server` có `apiGroup`; nguồn OCI không ghim digest, mã commit git viết tắt, một skill hai nguồn, trùng tên skill; đặt cả hai field system prompt hoặc cả hai field schema. Kubernetes **không** chặn — controller mới chặn qua condition của Agent: tên skill có `/`, cây subagent sai luật, schema ngoài bộ luật chung.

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

**Bằng chứng:** ✅ lab 13, 21, 22, 23, 25 — những gì Kubernetes chặn và những gì chỉ controller chặn.

<a id="agent"></a>

### Agent — ghép AgentTemplate với Harness · [chương 01](01-khai-niem-cot-loi.md#agent)

> **Nói đơn giản.** Agent (hình dung: vị trí công việc): một AgentTemplate + một Harness (+ EgressPolicy nếu cần). Đây là thứ người dùng nói chuyện với.

| Field | Ý nghĩa |
|---|---|
| `template.ref.name` \| `template.inline` | AgentTemplate có sẵn hoặc viết thẳng đầy đủ |
| `harnessRef.name` | bắt buộc, không có dạng viết thẳng |
| `egressPolicyRefs[].name` | ≤ 16 EgressPolicy cùng namespace |

Status: `desiredRevision`, `latestSuccessfulRevision`, `warnings`, `workloadImage`, `conditions` — 5 condition `Accepted`, `EgressPoliciesApplied`, `ResolvedRefs`, `Compatible`, `Ready`. Lý do hay gặp: `ReferenceResolutionFailed`, `WorkerPoolNotFound`, `UnsupportedConfiguration`, `ActorTemplateInvalid`, `Blocked`, `ActorTemplatePending`, `ActorTemplateRetrying`.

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

**Bằng chứng:** ✅ lab 11, 12 — các field status và 5 condition.

<a id="modelconfig"></a>

### ModelConfig — model và credential · [chương 04](04-model-va-provider.md)

> **Nói đơn giản.** Tờ thông tin "dùng model nào, của provider nào, credential nằm ở Secret nào".

| Field | Ý nghĩa |
|---|---|
| `provider` | OpenAI (mặc định), Anthropic, AzureOpenAI, Ollama, Gemini, Bedrock, Foundry, Mistral; `AnthropicVertexAI`, `GeminiVertexAI`, `SAPAICore` có trong enum nhưng bị từ chối khi dùng credential |
| `model` | bắt buộc; tên sai **không** bị phát hiện tới lúc gọi |
| `apiKeySecret` + `apiKeySecretKey` \| `tokenPassthrough` \| `actorJwt` | đúng một cách chứng minh danh tính |
| khối riêng (`gemini`, `openAI.baseUrl`, `openAI.apiFormat`…) | tuỳ chọn theo provider |
| `stream`, `defaultHeaders`, `tls`, `allowedNamespaces` | trả lời chảy dần, header thêm, TLS, chia sẻ giữa namespace |

Status: `Accepted`, `ResolvedRefs`, `secretHash`. Tên ngắn `mc`. 4 luật CEL lúc apply.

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

**Bằng chứng:** ✅ lab 11 — status, 4 luật CEL, tên model sai không bị phát hiện.

<a id="modelproviderconfig"></a>

### ModelProviderConfig — chưa có phần xử lý ở 1.0.1 · [chương 04](04-model-va-provider.md#modelproviderconfig)

> **Nói đơn giản.** CRD "tự liệt kê model của một provider" — đã có CRD nhưng chưa có controller xử lý.

Field: `type` (chỉ `OpenAI`), `endpoint`, `discoveryAuth.secretRef`, `modelConfigTemplate`. Thực tế: resource được nhận, `status` mãi `null`, không sinh ModelConfig nào. Tên ngắn `mprov`. Ví dụ: [`labs/11-modelconfig/manifests/05-modelproviderconfig.yaml`](../labs/11-modelconfig/manifests/05-modelproviderconfig.yaml).

**Bằng chứng:** ❌ lab 11 — `status` mãi `null`.

<a id="remotemcpserver"></a>

### RemoteMCPServer — MCP server agent gọi tới · [chương 05](05-tool-mcp-subagent-skill.md#mcp)

> **Nói đơn giản.** Khai báo một MCP server ở xa: địa chỉ, kiểu kết nối, header cần gửi kèm.

| Field | Ý nghĩa |
|---|---|
| `url`, `description` | bắt buộc; URL dùng tên miền đầy đủ của Service |
| `protocol` | `STREAMABLE_HTTP` (mặc định) hoặc `SSE` |
| `timeout`, `sseReadTimeout`, `terminateOnClose` | thời gian chờ, cách giữ kết nối |
| `headersFrom[]` | header giá trị cố định hoặc từ Secret/ConfigMap (từ Secret thì egress gateway chèn) |
| `tls`, `tokenPassthrough` \| `actorJwt`, `allowedNamespaces` | TLS, cách chứng minh danh tính, chia sẻ |

Status: `Accepted` (lý do `DiscoverySucceeded`), `discoveredTools[]`. Có sẵn sau khi cài: `kagent-tool-server` (126 tool), `kagent-api` (MCP của controller). Tên ngắn `rmcps`.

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

**Bằng chứng:** ✅ lab 10, 20, 21, 22 — `discoveredTools`, hai server có sẵn.

<a id="egresspolicy"></a>

### EgressPolicy — cấp thêm đích · [chương 08](08-sandbox-va-egress.md#egresspolicy)

> **Nói đơn giản.** EgressPolicy (hình dung: giấy phép ra cổng): danh sách đích được đi thêm, có thể kèm credential để egress gateway chèn hộ.

| Field | Ý nghĩa |
|---|---|
| `destinations[]` (1–64) | mỗi mục một `origin` `http(s)://host[:port]`; dấu `*` chỉ thay phần tên ngoài cùng bên trái |
| `destinations[].authentication` | `header`, `prefix`, đúng một trong `secretKeyRef` và `actorJwt {audiences, expirationSeconds}` |

Kubernetes chặn: origin là IP, có đường dẫn, `*`, `https://*.com`; `*` kèm credential (`authentication requires an exact HTTP(S) origin`); header `Host` (`this header cannot carry an egress credential`).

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

**Bằng chứng:** ✅ lab 34 — các trường hợp bị chặn và thông báo.

<a id="sandboxtemplate"></a>

### SandboxTemplate — mẫu cho Sandbox · [chương 08](08-sandbox-va-egress.md#template)

> **Nói đơn giản.** SandboxTemplate: dùng image công cụ nào, chạy ở WorkerPool nào, được đi đâu.

| Field | Ý nghĩa |
|---|---|
| `workload.image` | bắt buộc, ghim digest |
| `env[]` | chỉ `value`; `valueFrom` bị từ chối (`unknown field`) |
| `substrate.workerPoolRef`, `substrate.snapshotPolicy` | WorkerPool, nơi cất snapshot |
| `egressPolicyRefs[]` | ≤ 16 |

CPU, RAM, TTL do bản cài đặt chung (`config.sandboxes.*`), SandboxTemplate không đổi được. Status: `Ready` (lý do `Preparing`, `Prepared`, `ActorTemplateRetrying`), `EgressPoliciesApplied`.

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

**Bằng chứng:** ✅ lab 33, 34 — `valueFrom` bị từ chối, các lý do của `Ready`, `EgressPoliciesApplied`.

---

<a id="crd-substrate"></a>

## 3. CRD của Agent Substrate (`ate.dev/v1`)

<a id="workerpool"></a>

### WorkerPool (theo namespace) · [chương 07](07-runtime.md#worker)

> **Nói đơn giản.** WorkerPool (hình dung: khu nhà): giữ bao nhiêu Worker, Worker dùng sandbox class nào.

| Field | Ý nghĩa |
|---|---|
| `replicas` | số Worker; co giãn được bằng `kubectl scale` (có scale subresource) |
| `workerImage` | `ateworker-gvisor` hoặc `ateworker-microvm`, phải khớp sandbox class |
| `sandboxClasses[]` | đúng một mục; tên không đổi được sau khi tạo; `configRef` trỏ SandboxConfig |
| `template` | metadata, ServiceAccount, tài nguyên, nodeSelector, tolerations… của Pod Worker |

Status: `replicas`, `readyReplicas`, `sandboxClasses[].conditions` (`Resolved`). Cột khi `kubectl get`: DESIRED, REPLICAS, READY, SANDBOXCONFIG, RESOLVED. Chart kagent tạo `kagent-default`.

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

**Bằng chứng:** ✅ lab 35 — status, cột, `kagent-default`.

### SandboxConfig (cấp cluster)

> **Nói đơn giản.** SandboxConfig (hình dung: bản vẽ kỹ thuật) của một sandbox class — các file cần để chạy gVisor hay microVM.

Mô tả file runtime cho một sandbox class (`sandboxClass`, `versions`, `defaultVersion`). Chart Agent Substrate tạo `gvisor-default` (DEFAULT `v7`); `microvm` phải tạo bằng `ate-setup` của repo Agent Substrate.

**Bằng chứng:** ✅ lab 35.

### CSIDriverConfig (cấp cluster)

> **Nói đơn giản.** Khai báo một trình điều khiển ổ đĩa CSI (chuẩn cắm ổ lưu trữ vào Kubernetes) để Actor dùng.

Khai báo một CSI driver (`driverName`, `controllerEndpoint`, `tls`) để ActorTemplate dùng ổ CSI. kagent không dùng trong cấu hình mặc định; docs kagent không nhắc tới.

**Bằng chứng:** ❓ — chưa thử.

---

<a id="imperative"></a>

## 4. Bản ghi tạo qua API (không phải CRD)

> **Nói đơn giản.** Những thứ dưới đây **không phải resource Kubernetes**: chúng là dòng trong PostgreSQL, tạo bằng lệnh hay lời gọi API lúc dùng. Vì vậy **không lưu được thành file trong git** (không GitOps được).

| Bản ghi | Tạo/quản lý qua | Chương · lab |
|---|---|---|
| Session | giao diện web, CLI `kagent agent session …`, gRPC `SessionService`, A2A, MCP (`create_session`, `invoke_agent`) | [01](01-khai-niem-cot-loi.md#session) · lab 14 |
| Chia sẻ (share) | gRPC `SessionService` (`CreateSessionShare`, `ListSessionShares`, `RevokeSessionShare`); CLI không có lệnh | [06](06-hanh-vi-agent.md#share) · lab 14 |
| Checkpoint, fork | gRPC `CheckpointService` (`CreateCheckpoint`, `ForkSession`, `ListCheckpoints`, `DeleteCheckpoint`), MCP; chưa có lệnh CLI | [07](07-runtime.md#checkpoint-fork) · lab 30 |
| Sandbox | CLI `kagent sandbox …`, gRPC `SandboxService`, MCP (sandbox tools của `kagent-api`) | [08](08-sandbox-va-egress.md#dung-sandbox) · lab 33 |
| Schedule (ScheduledRun) | giao diện web, gRPC `ScheduledRunService`; CLI không quản lý | [06](06-hanh-vi-agent.md#scheduled-runs) · lab 28 |
| Memory | agent tự ghi (`save_memory`); đọc/xoá qua gRPC `kagent.runtime.v1.MemoryService` | [06](06-hanh-vi-agent.md#memory) · lab 26 |
| Gọi ngược (push callback) | CLI (`kagent agent invoke` có cấu hình push), thông báo đẩy của A2A | lab 42 |
| Actor, ActorTemplate, Tag (của Agent Substrate) | chỉ đọc: `kubectl ate get actor / actor-template / tag`, gRPC `SystemService` của controller | [07](07-runtime.md#quan-sat) · lab 30, 35 |

---

<a id="giao-dien"></a>

## 5. Giao diện

> **Nói đơn giản.** Có năm cách nói chuyện với kagent — gõ lệnh (CLI), giao diện web, gọi gRPC, A2A (agent nói với agent), MCP (cho các công cụ AI khác) — và **tất cả đi qua một cổng**: `kagent-controller:8083`.

```mermaid
flowchart LR
    CLI["CLI kagent<br>(tự port-forward nếu 8083 trống)"] --> P
    UI["Giao diện web (kagent-ui :8080)"] --> P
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
| Giao diện web | Service `kagent-ui` (8080) | repo mở bằng `kubectl -n kagent port-forward svc/kagent-ui 8082:8080`; đính kèm file chỉ với harness `kagent` | 40 |
| CLI / TUI | `kagent` | mặc định gọi `http://localhost:8083`; cổng trống thì tự mở port-forward tạm cho từng lệnh; `--api-url` để trỏ nơi khác; `--user-id` đổi danh tính khi `insecure`; không bật extension HITL nên không duyệt tool được | 41 |
| gRPC API | `kagent.api.v1.*` trên 8083: `SessionService`, `CheckpointService`, `SandboxService`, `SandboxTemplateService`, `ScheduledRunService`, `SystemService`, `AgentIdentityService`; `kagent.runtime.v1.MemoryService` | tính năng tự liệt kê (reflection) **tắt** mặc định (`config.server.grpcReflection`) — script cài bật, nên `grpcurl` liệt kê được các dịch vụ | 42 |
| A2A | HTTP JSON-RPC `/agents/{namespace}/{name}`, agent card `/.well-known/agent-card.json`; gRPC `lf.a2a.v1.A2AService` (`SendMessage`, `SendStreamingMessage`, `GetTask`, `ListTasks`, `GetExtendedAgentCard`) với `tenant: <ns>/<name>` | `contextId` = mã Session; HITL cần header `A2A-Extensions: https://kagent.dev/extensions/hitl/v1` | 14, 24, 42 |
| MCP server của kagent | `http://localhost:8083/mcp`; RemoteMCPServer `kagent-api` cho agent | tool: Session, checkpoint, Sandbox, `invoke_agent`; ghi file Sandbox tối đa 1 MiB mỗi lần | 22, 33, 43 |

Ví dụ gọi gRPC (repo đặt `grpcurl` ở `.runs/grpcurl/`; hai lệnh chỉ đọc):

```bash
grpcurl -plaintext -H 'x-user-id: admin@kagent.dev' localhost:8083 list                      # liệt kê dịch vụ (cần reflection)
grpcurl -plaintext -d '{"sessionId": "<sid>"}' localhost:8083 kagent.api.v1.SessionService/GetSession
```

**Bằng chứng:** ✅ lab 11–14 — CLI tự mở port-forward tạm; ✅ lab 14, 24, 28, 30, 33 — các dịch vụ gRPC và A2A đã gọi. 📄 — các giao diện còn chờ lab 40–43.

**Kiểm chứng:** docs [`reference/api-ref`](../upstream/1.0.1/docs/reference/api-ref.md) · [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/) · các lab ghi ở từng mục.

---

## Tóm tắt

- 8 CRD của kagent (`api.kagent.dev/v1alpha3`, theo namespace) + 3 CRD của Agent Substrate (`ate.dev/v1`): khai báo được bằng file trong git.
- Session, share, checkpoint, Sandbox, scheduled run, memory là bản ghi tạo qua API, nằm trong PostgreSQL — không GitOps được.
- Mọi giao diện (CLI, giao diện web, gRPC, A2A, MCP) đi qua cổng 8083 của controller.

**Đọc tiếp:** [từ điển](glossary.md) để tra thuật ngữ, [troubleshooting](troubleshooting.md) để tra lỗi.
