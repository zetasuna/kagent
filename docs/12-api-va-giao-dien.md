# 12 — API và giao diện (tra cứu)

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30), cập nhật sau lab 40–44 (2026-12-01): chương tra cứu — mỗi loại resource có một câu **"Nói đơn giản"**, bảng field chính, trạng thái, ràng buộc đã thấy, ví dụ tối giản (đã qua `kubectl apply --dry-run=server`) và chương giải thích chi tiết; nguồn ở dòng **"Bằng chứng"**. Schema đầy đủ: [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/) hoặc `kubectl explain <kind>.spec --recursive`.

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
| Checkpoint, fork | gRPC `CheckpointService` (`CreateCheckpoint`, `ForkSession`, `ListCheckpoints`, `DeleteCheckpoint`), MCP; chưa có lệnh CLI | [07](07-runtime.md#checkpoint-fork) · lab 30, 43 |
| Sandbox | CLI `kagent sandbox …`, gRPC `SandboxService`, MCP (sandbox tools của `kagent-api`) | [08](08-sandbox-va-egress.md#dung-sandbox) · lab 33, 42, 43 |
| Schedule (ScheduledRun) | giao diện web, gRPC `ScheduledRunService`; CLI không quản lý | [06](06-hanh-vi-agent.md#scheduled-runs) · lab 28 |
| Memory | agent tự ghi (`save_memory`); đọc/xoá qua gRPC `kagent.runtime.v1.MemoryService` | [06](06-hanh-vi-agent.md#memory) · lab 26 |
| Gọi ngược (push callback) | CLI (`kagent agent invoke --push-url`, `kagent agent session push …`), A2A `CreateTaskPushNotificationConfig`, giao diện web (chuông trên tin nhắn) | [mục 5.2](#a2a) · lab 42 |
| Actor, ActorTemplate, Tag (của Agent Substrate) | chỉ đọc: `kubectl ate get actor / actor-template / tag`, gRPC `SystemService` của controller | [07](07-runtime.md#quan-sat) · lab 30, 35 |

---

<a id="giao-dien"></a>

## 5. Giao diện

> **Nói đơn giản.** Có năm cách nói chuyện với kagent — gõ lệnh (CLI/TUI), giao diện web, gọi gRPC, A2A (agent nói với agent), MCP (cho các công cụ AI khác) — và **tất cả đi qua một cổng**: `kagent-controller:8083`. Giao diện web cũng chỉ là một pod nginx chuyển tiếp về cổng đó. Hệ quả: ai tới được cổng 8083 (hoặc giao diện web) là dùng được **toàn bộ** API; ở chế độ mặc định (`insecure`), danh tính chỉ là một header tự khai.

```mermaid
flowchart LR
    CLI["CLI / TUI kagent<br>(tự port-forward nếu 8083 trống)"] --> P
    BR["Trình duyệt"] --> UI["kagent-ui :8080 (nginx)<br>/api = gRPC-web · /mcp"]
    UI --> P
    GR["grpcurl / ứng dụng gRPC"] --> P
    A2A["Agent khác, client A2A"] --> P
    MCPC["MCP client<br>Claude Code, Cursor, curl…"] --> P
    P["kagent-controller :8083"]
    P --> R1["A2A HTTP JSON-RPC<br>/agents/{ns}/{name}"]
    P --> R2["gRPC: 23 service<br>kagent.api.v1.*, lf.a2a.v1.A2AService…"]
    P --> R3["MCP /mcp<br>(Streamable HTTP, stateless)"]
```

| Giao diện | Điểm truy cập | Ghi chú chính | Lab |
|---|---|---|---|
| Giao diện web | Service `kagent-ui` (8080); repo mở bằng `kubectl -n kagent port-forward svc/kagent-ui 8082:8080` | nginx phục vụ trang tĩnh, chuyển `/api/` (gRPC-web), `/mcp`, `/.well-known/jwks.json` tới controller; URL API tới trình duyệt qua `/env-config.js` | 40 |
| CLI / TUI | `kagent` | gọi `http://localhost:8083`, cổng trống thì tự port-forward cho từng lệnh; `--api-url` để trỏ nơi khác; `--user-id` đổi danh tính khi `insecure`; `kagent` không tham số mở TUI | 41 |
| gRPC API | 23 service trên 8083 (`kagent.api.v1.*`, `lf.a2a.v1.A2AService`, `ateenv.v1alpha.*`, `kagent.runtime.v1.*`) | tự liệt kê (reflection) **tắt** mặc định (`config.server.grpcReflection`) — script cài của repo bật, nên `grpcurl` liệt kê được | 14, 28, 30, 42 |
| A2A | HTTP JSON-RPC `/agents/{namespace}/{name}`, card `/.well-known/agent-card.json`; gRPC `lf.a2a.v1.A2AService` với `tenant: <ns>/<name>` | bắt buộc header `A2A-Version: 1.0`; `contextId` = mã Session; HITL cần header `A2A-Extensions: https://kagent.dev/extensions/hitl/v1` | 14, 24, 42 |
| MCP server của kagent | `http://localhost:8083/mcp`; RemoteMCPServer `kagent-api` cho agent | 27 tool + 2 prompt; extension tasks cho gọi không chờ và trả lời HITL | 22, 33, 43 |

Ví dụ gọi gRPC (repo đặt `grpcurl` ở `.runs/grpcurl/`; hai lệnh chỉ đọc):

```bash
grpcurl -plaintext -H 'x-user-id: admin@kagent.dev' localhost:8083 list                      # liệt kê dịch vụ (cần reflection)
grpcurl -plaintext -d '{"sessionId": "<sid>"}' localhost:8083 kagent.api.v1.SessionService/GetSession
```

**Bằng chứng:** ✅ lab 11–14, 41 — CLI tự mở port-forward tạm; ✅ lab 40 — nginx và gRPC-web; ✅ lab 42 — 23 service, A2A qua HTTP và gRPC; ✅ lab 43 — MCP. Chi tiết ở các mục dưới.

<a id="cli"></a>

### 5.1 CLI và TUI

> **Nói đơn giản.** CLI làm tốt việc hằng ngày với Session và Sandbox, nhưng **không** làm được mọi thứ: không checkpoint, fork, schedule, share, không trả lời HITL, không quản lý Harness hay ModelConfig. Những việc đó đi đường khác.

| Việc | CLI | Đường thay thế |
|---|---|---|
| Agent, AgentTemplate | `kagent apply -f` (chỉ hai kiểu này), `kagent agent list/get`, `kagent agent template list/get` | xoá: `kubectl delete` |
| Harness, ModelConfig, EgressPolicy, RemoteMCPServer, SandboxTemplate | không — `kagent apply` báo lỗi sai hướng `parse Agent manifest … unknown field` | `kubectl apply`, Helm, GitOps |
| Session | `kagent agent session create/get/list/delete`; `--request-id` chống tạo trùng; `--page-size`, `--page-token` | đổi tên, share: gRPC `SessionService` (lab 14) |
| Gửi tin, callback | `kagent agent invoke` (`-S` để stream, `--push-url`), `kagent agent session push …` | — |
| Checkpoint, fork, schedule | không | gRPC (lab 28, 30), MCP (lab 43) |
| Trả lời HITL | không (CLI không xin extension HITL) | giao diện web, client A2A tự viết, MCP client có extension tasks |
| Sandbox | `kagent sandbox …` (13 lệnh) | — |
| Database | `kagent db migrate status/version/up…` (cần `--db-role` và chuỗi kết nối của owner) | — |
| Gom thông tin báo lỗi | `kagent bug-report` (chỉ ghi tên Secret, không ghi giá trị) | gom thêm log `ate-system` bằng tay |

Những điểm hay vấp:

- `-o yaml` hỏng: lệnh báo `unsupported output format "yaml": must be table or json` trong khi phần kiểm cấu hình lại liệt kê `yaml` là hợp lệ. Dùng `-o json`.
- `kagent dashboard` chỉ mở trình duyệt trên macOS; trên Linux in lệnh port-forward rồi thoát.
- `kagent bug-report` còn gọi kiểu tài nguyên của 0.x (`toolserver`, `mcpserver`) và in lỗi — vô hại; nhưng không lấy gì của Agent Substrate.
- `kagent` không tham số mở **TUI**: 4 khung (Chat, Namespaces, Agents, Sessions), cần terminal thật — trong script thì báo `kagent requires a terminal`.

**Bằng chứng:** ✅ lab 41 (5 vòng). 📄 — trò chuyện trong TUI (cần model).

<a id="a2a"></a>

### 5.2 A2A

> **Nói đơn giản.** A2A là "ngôn ngữ chung" để chương trình khác (hoặc agent khác) nhắn cho agent của kagent. Mỗi tin tạo một **task** (một lượt); các task cùng `contextId` thuộc một Session.

- **Header bắt buộc** `A2A-Version: 1.0`; thiếu thì gRPC báo `FailedPrecondition`, JSON-RPC báo `-32009` — cả hai cùng câu `this version is not supported: requested "0.3", served "1.0"`. Tên phương thức JSON-RPC theo bản 1.0 (`SendMessage`, `GetTask`…); tên cũ `message/send` → `-32601`. Trên HTTP, `tenant` (nếu gửi) phải khớp URL, sai → `-32600`.
- **Agent card**: `name` = tên AgentTemplate với `-` đổi thành `_`; `description` nguyên văn; giao diện JSON-RPC trước, gRPC sau (có `tenant`); khai extension HITL và usage; không có `skills`.
- **Một Session chạy một task một lúc**: gửi tin khi task trước chưa xong → `FailedPrecondition` `resource conflict`. `returnImmediately: true` trả ngay task `SUBMITTED`; `SubscribeToTask` nối lại luồng của task đang chạy; `CancelTask` huỷ, và egress gateway cắt luôn kết nối tới model.
- **Stream**: `SUBMITTED` (lặp hai lần) → `WORKING` → các mẩu cùng `artifactId` (`append: true`) → **mẩu cuối chứa cả câu** (`lastChunk`, client phải thay chứ không nối) → `COMPLETED`.
- **ListTasks**: mặc định 50 task mỗi trang, tối đa 100 (`page size must be between 1 and 100`), có `totalSize`; mặc định không kèm artifact.
- **Token usage** (extension `https://kagent.dev/extensions/usage/v1`, trong metadata của task): cộng mọi lần gọi model trong task; task bị huỷ giữa lần gọi thì không có usage.
- **Callback (push)**: URL `http://` bị từ chối ngay lúc đăng ký (trừ khi bật `config.push.allowHttp`); URL trỏ IP nội bộ **vẫn đăng ký được** và chỉ bị chặn lúc giao; giao lỗi thì thử lại với khoảng cách gấp đôi (+5, +10, +25, +44, +84, +161 s…) và dừng khi Session bị xoá; mặc định không ký (`/.well-known/jwks.json` → `404`). Bật `config.push.allowHttp` + `allowPrivateNetworks` thì giao được tới webhook trong cluster; thân là `{"statusUpdate": {taskId, contextId, status}}`, chỉ gửi khi task cần người (`INPUT_REQUIRED`) hoặc kết thúc. Chỉ `2xx` là giao xong: `302` (không đi theo), `500`, trả lời chậm quá `config.push.sendTimeout` đều thử lại. Ký callback: [chương 10](10-bao-mat.md#chia-se) (lab 42 bước O).

> **Docs nói khác:** usage của từng phản hồi (`kagent.dev/a2a/usage`) nằm **trên artifact**, không phải "trên task event"; extension usage **không có** danh sách `models` (cả Gemini ở lab 27) và `cachedInputTokens` luôn 0 với provider `OpenAI` dù provider báo số cache; docs nói kết quả giao callback "không có gì báo" — log controller có dòng `push delivery attempt failed` mức `ERROR`.

**Bằng chứng:** ✅ lab 42 (mock LLM, 3 vòng); ✅ lab 14, 24 — A2A qua gRPC với Gemini. 📄 — giao callback thật và ký (cần đổi Helm values).

<a id="grpc"></a>

### 5.3 gRPC API

> **Nói đơn giản.** Đây là cánh cửa đầy đủ nhất: mọi việc CLI, giao diện web và MCP làm được đều đi qua các service này — và còn nhiều hơn những gì docs kể.

`grpcurl -plaintext localhost:8083 list` (cần reflection) liệt kê 23 service. Ngoài các service docs nhắc (`SessionService`, `CheckpointService`, `SandboxService`, `SandboxTemplateService`, `ScheduledRunService`, `SystemService`, `AgentIdentityService`, A2A, guest `ateenv.v1alpha.*`) còn `AgentService`, `AgentTemplateService`, `HarnessService`, `ModelService`, `EgressPolicyService`, `PromptTemplateService`, `ToolService` và ba service của runtime (`kagent.runtime.v1.BootstrapService`, `MemoryService`, `TaskStoreService`).

Ở chế độ `insecure` mặc định:

| Ai gọi | Thấy / làm được | Lab |
|---|---|---|
| bất kỳ ai tới được cổng 8083 | tự khai danh tính bằng `x-user-id`; tạo, sửa, xoá Agent, AgentTemplate, Harness, EgressPolicy, SandboxTemplate… bằng quyền của controller — người không có quyền RBAC nào vẫn làm được | 41, 42 |
| một danh tính khác (`khach@…`) | `ListNamespaces` ra **mọi** namespace của cluster; `ListSubstrateActors` thấy Actor của Session người khác | 42 |
| một danh tính khác | **không** đọc được Session, task, Sandbox của người khác (`NotFound`) | 41, 42, 43 |
| người gọi API thường | `BootstrapService` của runtime từ chối (`Unauthenticated`); `GetModelConfig` không trả giá trị key | 42 |
| người gọi API thường | service chỉ dành cho runtime (`MemoryService/AddSession`…) đòi Actor token: `PermissionDenied … runtime actor identity is required` | 50 |

Đổi sang `trusted-proxy` ([chương 10](10-bao-mat.md#mat-phang-nguoi-dung)): mọi lời gọi cần bearer token, kể cả reflection — nhưng token tự viết là đủ; `SystemService/GetVersion` vẫn trả lời khi không có token; `/mcp` và agent card không token → `401`; CLI `kagent` không dùng được (không có chỗ khai token); gRPC-web của giao diện không qua cổng đăng nhập → `invalid credentials`. Dịch vụ bên ngoài nhận Actor token của agent hỏi được "agent nào đang gọi" qua `AgentIdentityService/ResolveAgentIdentity` ([chương 10](10-bao-mat.md#runtime)).

Sandbox qua gRPC: `CreateSandbox` có `request_id` chống tạo trùng (cùng input → cùng Sandbox, khác input → `AlreadyExists`); file và process chọn Sandbox bằng header `kagent-sandbox-id`; Sandbox `READY` trong ~0,2 s. Docs chỉ nhắc `ListSandboxTemplates`, nhưng `SandboxTemplateService` có cả `Create` và `Delete`.

**Bằng chứng:** ✅ lab 42; ✅ lab 14, 28, 30, 33 — các service khác đã gọi; ✅ lab 41 — `kagent apply` dưới danh tính không có RBAC; ✅ lab 50 — `MemoryService/AddSession` không Actor token bị từ chối, hành vi API ở `trusted-proxy`, `ResolveAgentIdentity`. Phân tích bảo mật: [chương 10](10-bao-mat.md#mat-phang-nguoi-dung).

<a id="mcp-server"></a>

### 5.4 MCP server của kagent

> **Nói đơn giản.** Cho các công cụ AI khác (Claude Code, Cursor…) "cầm lái" kagent: liệt kê agent, nhắn tin, checkpoint, fork, dùng Sandbox — mỗi việc là một tool.

- Không giữ trạng thái: không cần `initialize`, không có header `Mcp-Session-Id`; 27 tool (14 cho agent/Session/checkpoint, 13 cho Sandbox) và 2 prompt (`sandbox-task`, `sandbox-recovery`).
- Khai extension `io.modelcontextprotocol/tasks` trong `_meta` của **mỗi** request → `invoke_agent` trả ngay task `v1.…` (base64 của Session ID và task ID); hỏi lại mà thiếu khai báo → `-32021`.
- Agent dừng hỏi người → task `input_required` kèm một `elicitation/create` (trường `response`, `enum` theo lựa chọn); trả lời bằng `tasks/update` (`accept` hoặc `decline`; sai khoá → `-32602`).
- Sandbox tools: ghi file tối đa 1 MiB mỗi lần, đọc output 1 MiB mỗi lần (stdout và stderr chung, đọc tiếp bằng offset), đọc file 2.000 dòng mỗi trang.
- Sau mỗi lượt, client phải tự thử lại: checkpoint có thể báo `snapshot for the expected task is not ready` (~1 s), xoá Session có thể báo `runtime cleanup or lifecycle work is not yet settled`.

> **Docs nói khác:** `invoke_agent` **không** khai tasks, gặp agent dừng hỏi người, **không** chờ mãi như docs viết — nó trả ngay câu hỏi với `TASK_STATE_INPUT_REQUIRED` nhưng không có cách trả lời; tin nhắn tiếp theo mở lượt mới và bỏ lại task cũ. Xoá checkpoint khi còn Session fork từ nó báo `Checkpoint not found` (checkpoint vẫn còn) — phải xoá fork trước; phần Clean up của docs không nói.

**Bằng chứng:** ✅ lab 43 (3 vòng); ✅ lab 22 — `kagent-api` cho agent gọi agent; ✅ lab 33 — sandbox tools cho agent.

<a id="ui"></a>

### 5.5 Giao diện web

> **Nói đơn giản.** Giao diện web là một trang tĩnh do nginx phục vụ; trình duyệt nói chuyện với controller qua nginx bằng **gRPC-web** — tức cùng API ở mục 5.3. Giao diện không thêm lớp bảo vệ nào.

- nginx chuyển `/api/` (gRPC-web), `/mcp`, `/.well-known/jwks.json` và cả `/a2a/` (đường kiểu cũ, controller trả `200` rỗng) tới controller; xoá các header `x-auth-request-*`, `x-forwarded-*` do trình duyệt gửi, nhưng **không** xoá `X-User-Id`.
- Giới hạn file: giao diện nhận tối đa 10 MB mỗi tin, nginx 20 MB (`ui.nginx.clientMaxBodySize`, vượt → `413`), gRPC 16 MiB (vượt → `received message larger than max`), runtime đọc tối đa 200.000 ký tự mỗi file (vượt → `[truncated]`). PDF/Office với model không dùng `apiFormat: responses` → ghi chú `could not be read as text`; ảnh tới provider dưới dạng ảnh.
- `ui.basePath` (ví dụ `/ui`) được kiểm lúc render chart (trùng `api`, `a2a`, `assets`, `health`… → lỗi), nginx trong pod tự bỏ tiền tố.

> **Docs nói khác:** `reference/helm` nói URL API tới trình duyệt qua `/config.json` — thực tế là `/env-config.js` (khoá `API_BASE_URL`). Ví dụ `ui.httpRoute` trong docs (chỉ `parentRefs` + `hostnames`) render ra HTTPRoute có `rules:` rỗng — không có backend nào; phải khai ít nhất một rule.

**Bằng chứng:** ✅ lab 40 (phần lệnh). 📄 — các trang trên trình duyệt (dashboard, checkpoint "Snapshot", trang Substrate) chưa chạy.

**Kiểm chứng:** docs [`reference/cli`](../upstream/1.0.1/docs/reference/cli/_index.md) · [`examples/a2a-agents`](../upstream/1.0.1/docs/examples/a2a-agents.md) · [`sandboxes/grpc`](../upstream/1.0.1/docs/sandboxes/grpc.md) · [`examples/agents-via-mcp`](../upstream/1.0.1/docs/examples/agents-via-mcp.md) · [`ui/launch-ui`](../upstream/1.0.1/docs/ui/launch-ui.md) · [`reference/api-ref`](../upstream/1.0.1/docs/reference/api-ref.md) · các lab ghi ở từng mục.

---

## Tóm tắt

- 8 CRD của kagent (`api.kagent.dev/v1alpha3`, theo namespace) + 3 CRD của Agent Substrate (`ate.dev/v1`): khai báo được bằng file trong git.
- Session, share, checkpoint, Sandbox, scheduled run, memory là bản ghi tạo qua API, nằm trong PostgreSQL — không GitOps được.
- Mọi giao diện (CLI, giao diện web, gRPC, A2A, MCP) đi qua cổng 8083 của controller; giao diện web chỉ là nginx chuyển tiếp bằng gRPC-web.
- Ở chế độ `insecure` mặc định, ai tới được cổng 8083 là có toàn quyền API (danh tính tự khai); chỉ dữ liệu theo người tạo (Session, task, Sandbox) được tách.
- Mỗi giao diện có giới hạn riêng: CLI không checkpoint/fork/HITL; một Session chạy một task một lúc; MCP ghi/đọc 1 MiB mỗi lần; giao diện web 10 MB mỗi tin.

**Đọc tiếp:** [từ điển](glossary.md) để tra thuật ngữ, [troubleshooting](troubleshooting.md) để tra lỗi.
