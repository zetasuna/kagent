# 06 — Hành vi agent: prompt, duyệt tool, output, memory, nén ngữ cảnh, chạy định kỳ

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Số đo lấy từ lab 13, 14, 24–28 trên homelab (model Gemini).

**Đọc xong chương này bạn trả lời được**

1. Viết system prompt dùng chung, ghép mảnh từ ConfigMap thế nào, và lỗi prompt hiện ra ở đâu.
2. Bắt agent dừng chờ người duyệt trước khi gọi tool nguy hiểm: cấu hình, giao thức, client nào làm được.
3. Ép agent trả lời đúng một JSON schema, và những ràng buộc riêng của Gemini.
4. Memory dài hạn nhớ gì, của ai, xoá thế nào.
5. Nén ngữ cảnh tiết kiệm được bao nhiêu token, và cái giá của nó.
6. Chạy agent theo lịch cron: hành vi khi lỡ giờ, khi Actor chết, khi agent bị xoá.
7. Chia sẻ một cuộc hội thoại cho người khác đọc.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md) (revision, Session, Actor), [chương 05](05-tool-mcp-subagent-skill.md) (tool binding).

Tất cả các tính năng dưới đây khai báo ở **AgentTemplate** (prompt, duyệt tool, output) hoặc **Harness** (memory, nén ngữ cảnh), nên đổi chúng sinh **revision mới** và chỉ áp cho Session tạo sau. Hai thứ cuối — lịch chạy và share — là đối tượng tạo qua API, nằm trong PostgreSQL.

```mermaid
flowchart LR
    subgraph AT["AgentTemplate"]
        P["systemPrompt / systemPromptFrom<br>+ promptTemplate"]
        R["tools[].mcp.requireApproval"]
        O["outputSchema / outputSchemaFrom"]
    end
    subgraph H["Harness (spec.kagent)"]
        M["memory"]
        C["compaction"]
    end
    subgraph API["Tạo qua API — PostgreSQL"]
        S["ScheduledRun"]
        SH["Session share"]
    end
    AT -->|"đổi → revision mới"| REV["Session tạo sau"]
    H -->|"đổi → revision mới"| REV
```

---

<a id="prompt"></a>

## 1. System prompt và prompt template

### Hai cách viết prompt

- `spec.systemPrompt` — chuỗi viết thẳng trong AgentTemplate.
- `spec.systemPromptFrom` — lấy từ một key trong ConfigMap, để đổi prompt mà không sửa AgentTemplate.

Hai field loại trừ nhau; đặt cả hai thì API server từ chối: `at most one of the fields in [systemPrompt systemPromptFrom] may be set` (✅ lab 13).

### Prompt là Go template

Prompt được render bằng Go template trước khi tới model. Có sẵn các biến `.AgentTemplateName`, `.AgentTemplateNamespace`, `.Description`, và hàm `include "<configmap>/<key>"` để ghép mảnh dùng chung — ConfigMap phải được khai trong `promptTemplate.dataSources`:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: lab13-prompts
  namespace: kagent
data:
  dinh-dang: |-
    Answer in at most two short sentences.
---
apiVersion: api.kagent.dev/v1alpha3
kind: AgentTemplate
metadata:
  name: lab13-tpl-prompt
  namespace: kagent
spec:
  description: Tro ly thu nghiem Go template cua lab 13
  modelConfig:
    name: default-model-config
  systemPrompt: |-
    Your name is {{ .AgentTemplateName }} and you live in the Kubernetes namespace {{ .AgentTemplateNamespace }}.
    Your job: {{ .Description }}.
    {{ include "lab13-prompts/dinh-dang" }}
  promptTemplate:
    dataSources:
      - name: lab13-prompts          # ConfigMap được phép include
```

Agent này trả lời đúng tên `lab13-tpl-prompt`, namespace `kagent` và mô tả của nó (✅ lab 13).

```mermaid
flowchart LR
    CM[("ConfigMap lab13-prompts")] -->|"include"| T["Go template trong systemPrompt"]
    META["tên, namespace, description<br>của AgentTemplate"] --> T
    T -->|"render lúc biên dịch"| P["Prompt cuối cùng<br>nằm trong revision"]
    CM -.->|"sửa ConfigMap → revision mới"| P
```

### Đổi prompt và lỗi prompt

- Sửa ConfigMap chứa prompt → kagent theo dõi được, dựng **revision mới** (13,9 s); Session cũ vẫn trả lời theo prompt cũ, Session mới theo prompt mới. Trả ConfigMap về như cũ → mã revision quay về đúng bản cũ, dùng lại trong 62 ms (✅ lab 13).
- Lỗi prompt (ConfigMap không tồn tại, key không có, `include` sai, template hỏng) hiện ở `ResolvedRefs=False [ReferenceResolutionFailed]`; với `include` sai, thông báo còn liệt kê các key có thật (✅ lab 13).

**Kiểm chứng:** docs [`agents/system-prompts`](../upstream/1.0.1/docs/agents/system-prompts.md) · lab [13](../labs/13-prompt-va-template/) bước A–E.

---

<a id="hitl"></a>

## 2. Duyệt tool và hỏi lại người dùng (human-in-the-loop)

### Hai kiểu dừng

| Kiểu | Khi nào | Agent gửi | Client trả lời |
|---|---|---|---|
| Duyệt tool | agent muốn gọi tool của binding có `requireApproval: true` | `tool_approval_request` | `tool_approval_response` |
| Hỏi lại | agent gọi tool built-in `ask_user` vì cần thông tin chỉ người biết | `ask_user_request` | `ask_user_response` |

```yaml
spec:
  tools:
    - mcp:                           # binding cần duyệt: tool ghi
        server: {kind: RemoteMCPServer, name: kagent-tool-server}
        tools: [k8s_delete_resource]
        requireApproval: true
    - mcp:                           # binding không cần duyệt: tool đọc
        server: {kind: RemoteMCPServer, name: kagent-tool-server}
        tools: [k8s_get_resources]
```

Duyệt gắn với **binding**, không với tên tool: tool đọc ở binding không có `requireApproval` chạy thẳng (✅ lab 24). Muốn một server có tool cần duyệt và tool không cần thì tách thành hai binding như trên.

### Vòng đời một lần dừng

```mermaid
stateDiagram-v2
    [*] --> WORKING: tin nhắn tới
    WORKING --> COMPLETED: xong lượt
    WORKING --> INPUT_REQUIRED: cần người duyệt / trả lời
    INPUT_REQUIRED --> WORKING: client gửi response (cùng task, cùng context)
    note right of INPUT_REQUIRED
        Actor đã ngủ, Worker được trả
        Session vẫn READY
    end note
```

Trong lúc chờ người, Actor **ngủ** như mọi ranh giới lượt khác — chờ cả ngày cũng không tốn tài nguyên (✅ lab 24: Actor `ACTOR_STATE_SUSPENDED`, `WORKER POD <none>`). Câu hỏi đang chờ được cất trong `/data` nên vẫn còn khi Actor thức lại.

### Giao thức: phải xin extension

Client phải gửi header **`A2A-Extensions: https://kagent.dev/extensions/hitl/v1`** khi gửi tin nhắn. Không có header thì khi dừng, task chỉ có một câu chữ, **không có `id`** để trả lời — không ai duyệt được nữa (✅ lab 24: `hitl: null`).

```mermaid
sequenceDiagram
    participant C as Client (grpcurl, UI)
    participant K as kagent
    participant A as Actor
    C->>K: SendMessage + header A2A-Extensions hitl/v1
    K->>A: lượt mới
    A-->>K: dừng: tool_approval_request (tools[]: id, call_id, name, args)
    K-->>C: task INPUT_REQUIRED + payload trong metadata
    Note over A: Actor ngủ
    C->>K: tool_approval_response (approvals: id, approved, rejection_reason)
    K->>A: khôi phục, tiếp tục lượt
    A-->>C: task COMPLETED
```

Hai payload trả lời:

```json
{
  "type": "tool_approval_response",
  "approvals": [
    { "id": "<tool-id>", "approved": true },
    { "id": "<other-tool-id>", "approved": false, "rejection_reason": "Deleting that namespace is out of scope." }
  ]
}
```

```json
{
  "type": "ask_user_response",
  "id": "<request-id>",
  "answers": [ { "answer": ["us-east-1"] } ]
}
```

Tin nhắn trả lời phải khai URI extension **cả** trong mảng `extensions` lẫn trong `metadata`, gửi đúng `taskId` và `contextId` của task đang chờ; nếu không engine coi nó là tin nhắn chữ thường.

### Thực tế đo được (✅ lab 24)

- Duyệt → tool chạy, task `COMPLETED`. Từ chối kèm lý do → tool không chạy, task vẫn `COMPLETED`.
- `ask_user_request` có `id` dạng `adk-…` và `questions[{question, choices, multiple}]`; trả lời đúng `id` → `COMPLETED`.
- Phản hồi `SendMessage` của task `COMPLETED` có phần chữ **rỗng** — muốn đọc câu trả lời phải đọc lịch sử task.
- **CLI `kagent` không bật extension:** nó in câu dừng rồi `Input required to continue this Session.`, task kẹt `INPUT_REQUIRED` — CLI không duyệt được. Client làm được: grpcurl/A2A tự viết (đã thử); UI có mã xử lý HITL nhưng bảng hỗ trợ của docs không liệt kê (❓, lab 40).
- `config.runtimeDefaults.builtinTools.disableAskUser` gỡ `ask_user` khỏi **mọi** agent (revision mới cho tất cả); `requireApproval` vẫn dừng như cũ.

> **Docs nói khác:** docs nói khi không có gợi ý, câu dừng là `Approval is required for tool(s): <tool>`; thực tế là câu mặc định của ADK: `Please approve or reject the tool call k8s_delete_resource() by responding with a FunctionResponse with an expected ToolConfirmation payload.` Docs cũng nói subagent xin duyệt thì payload có khối `nested` (`subagent_name`, `tools`); thực tế **không có** (❌ lab 24).

**Kiểm chứng:** docs [`agents/human-in-the-loop`](../upstream/1.0.1/docs/agents/human-in-the-loop.md) · lab [24](../labs/24-human-in-the-loop/) bước A–I.

---

<a id="structured-output"></a>

## 3. Structured output: ép câu trả lời theo JSON schema

### Khai báo

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: AgentTemplate
metadata:
  name: lab25-so-hoc
  namespace: kagent
spec:
  description: Tra loi phep tinh bang JSON.
  modelConfig:
    name: default-model-config
  systemPrompt: Answer arithmetic questions. Reply with JSON that has an integer answer and a one-sentence explanation.
  outputSchema:                      # hoặc outputSchemaFrom: {name: <ConfigMap>, key: <key>} — không đặt cả hai
    type: object
    properties:
      answer:
        type: integer
      explanation:
        type: string
    required: [answer, explanation]
    additionalProperties: false
```

Câu trả lời trở thành một **DataPart** `application/json`, metadata mang mã sha của schema; agent card khai `defaultOutputModes: application/json` (✅ lab 25). Chỉ harness `kagent` hỗ trợ: `codex`, `claude`, `byo` báo `Harness runtime "…" does not support structured output` (✅ lab 25, 31, 32).

### Schema bị kiểm hai lần

```mermaid
flowchart TB
    S["Schema trong AgentTemplate<br>hoặc ConfigMap"] --> A{"API server<br>(lúc apply)"}
    A -->|"đặt cả outputSchema và outputSchemaFrom"| X1["từ chối"]
    A --> B{"Controller<br>(lúc biên dịch)"}
    B -->|"ngoài portable profile: oneOf, minimum, gốc không phải object"| X2["Compatible=False"]
    B -->|"luật riêng gemini-*: property thiếu type, anyOf, mảng thiếu items"| X3["Compatible=False"]
    B -->|"luật strict: gốc phải additionalProperties false"| X4["Compatible=False"]
    B -->|"hợp lệ"| R["revision mới"]
    R --> RUN{"Lúc chạy: câu trả lời<br>khớp schema?"}
    RUN -->|"khớp"| OK["DataPart application/json"]
    RUN -->|"không khớp"| F["task FAILED<br>output_validation_failed"]
```

Ràng buộc riêng khi model là `gemini-*` (✅ lab 25): mỗi property phải có **đúng một** `type` (`enum` không có `type` hay `anyOf` đều bị từ chối: `must have exactly one type`); mảng phải có `items`. Luật strict (`outputSchemaStrict`) vẫn được kiểm dù provider Gemini bỏ qua nó: `the root object must set additionalProperties to false`.

Schema đặt cùng nội dung ở YAML inline hay JSON trong ConfigMap cho ra **cùng** mã sha — digest tính sau khi chuẩn hoá (✅ lab 25).

### Khi câu trả lời sai schema

- Task `FAILED` với `processor failed: output_validation_failed: root agent output does not conform to its schema`; không có đường lui về câu trả lời chữ (✅ lab 25).
- **Ngoại lệ của Gemini:** câu trả lời đi qua tool `set_model_response` và được ghi vào lịch sử **trước** khi kiểm — nên câu sai schema vẫn nằm trong lịch sử Session dù task lỗi (✅ lab 25). Nếu dữ liệu sai schema là dữ liệu nhạy cảm, nó vẫn bị lưu.
- Agent có schema mà chuyển lượt cho subagent → `root agent produced no result artifact`: đừng gắn subagent nhận hội thoại cho agent có schema (✅ lab 25).

### Đổi schema

- Đổi ConfigMap chứa schema → revision mới, trong khi `metadata.generation` của Agent vẫn là 1; Session cũ không có field mới, Session mới có (✅ lab 25).
- Schema mới hỏng → `Compatible=False` nhưng `latestSuccessfulRevision` giữ bản cũ; Session mới vẫn chạy schema tốt gần nhất (✅ lab 25).

**Kiểm chứng:** docs [`agents/structured-output`](../upstream/1.0.1/docs/agents/structured-output.md) · lab [25](../labs/25-structured-output/) bước A–G.

---

<a id="memory"></a>

## 4. Memory dài hạn

### Nhớ gì, của ai

Memory cho agent nhớ thông tin **qua các Session**: hôm nay người dùng nói "tôi deploy vào thứ Sáu", tuần sau mở Session mới hỏi lại vẫn được trả lời. Mỗi mẩu nhớ là một dòng trong PostgreSQL kèm vector embedding (pgvector), gắn với **cặp agent + người dùng**.

```mermaid
flowchart LR
    subgraph S1["Session 1"]
        U1["Người dùng: tôi deploy thứ Sáu"] --> A1["agent gọi save_memory<br>ngay trong lượt"]
    end
    A1 --> DB[("PostgreSQL + pgvector<br>agent_name = kagent/lab26-a<br>user_id = admin@kagent.dev<br>vector 768 chiều, hạn 30 ngày")]
    subgraph S2["Session 2 — lịch sử trống"]
        U2["Người dùng: tôi deploy hôm nào?"] --> A2["agent gọi load_memory"]
    end
    DB --> A2
    A2 --> R["trả lời: Fridays"]
    DB -.-x B["agent khác hoặc user khác:<br>I don't know"]
```

### Bật memory

Cần ba thứ: pgvector trong schema `extensions` của PostgreSQL, giá trị Helm `config.database.vectorEnabled: true` (script của repo bật sẵn), và khối `memory` trong Harness trỏ tới một ModelConfig embedding ([chương 04](04-model-va-provider.md)):

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: Harness
metadata:
  name: lab26-memory
  namespace: kagent
spec:
  kagent:
    memory:
      modelConfigRef:
        name: lab26-embedding        # ModelConfig gemini-embedding-001
      ttlDays: 30
  substrate:
    workerPoolRef:
      name: kagent-default
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/
```

Memory nằm ở **Harness**, nên sửa Harness sinh revision mới; Session tạo khi chưa bật memory không có tool memory (✅ lab 26).

### Thực tế đo được (✅ lab 26)

- Agent có thêm tool `save_memory`, `load_memory` và **tự** gọi `save_memory` ngay trong lượt. Docs nhắc thêm `prefetch_memory`, nhưng không thấy trong danh sách tool.
- Session mới (lịch sử trống) trả lời "Fridays"; agent không bật memory trả "I don't know".
- **Tách theo agent:** agent khác dùng cùng Harness, cùng user vẫn "I don't know". **Tách theo user:** `khach@example.com` không đọc được memory của admin.
- `access_count` tăng 1 → 2 sau mỗi lần đọc.
- `ttlDays` chỉ áp cho memory do Session tạo **sau** khi đổi: Session tạo trước vẫn ghi hạn 30 ngày, Session tạo sau ghi 1 ngày.

### Xoá memory

`MemoryService/Delete` xoá **toàn bộ** memory của một cặp agent + user (không xoá từng mẩu). `agent_name` phải có namespace (`kagent/lab26-a`); thiếu namespace thì API trả `{"status":"deleted"}` mà **không xoá gì** (✅ lab 26). Memory chứa dữ liệu người dùng — cân nhắc khi có yêu cầu xoá dữ liệu cá nhân ([chương 10](10-bao-mat.md)).

**Kiểm chứng:** docs [`agents/agent-memory`](../upstream/1.0.1/docs/agents/agent-memory.md) · lab [26](../labs/26-memory/) bước A–H.

---

<a id="compaction"></a>

## 5. Nén ngữ cảnh (compaction)

### Vấn đề

Mỗi lượt, model nhận lại **toàn bộ** lịch sử hội thoại. Không nén thì số token đầu vào tăng đều: lab 27 đo +816 token mỗi lượt, từ 1 245 lên 8 591 sau 10 lượt (✅ lab 27). Hội thoại càng dài càng tốn tiền và càng dễ chạm giới hạn ngữ cảnh.

### Hai chiến lược

```mermaid
flowchart TB
    subgraph W["Cửa sổ trượt (compactionInterval)"]
        W1["cứ N lượt"] --> W2["tóm tắt phần cũ<br>(giữ overlapSize lượt gối đầu)"] --> W3["token tụt xuống rồi tăng lại<br>theo chu kỳ"]
    end
    subgraph T["Giữ đuôi (tokenThreshold)"]
        T1["vượt ngưỡng token"] --> T2["tóm tắt phần đầu<br>giữ eventRetentionSize sự kiện cuối"] --> T3["token đứng quanh ngưỡng"]
    end
```

```yaml
spec:
  kagent:
    compaction:                      # cửa sổ trượt
      compactionInterval: 3          # cứ 3 lượt nén một lần
      overlapSize: 1                 # giữ 1 lượt gối đầu
      summarizer:                    # tuỳ chọn: model riêng để tóm tắt
        modelConfigRef:
          name: lab27-tom-tat
        promptTemplate: |
          Summarize the following conversation so the agent can continue it.
          Keep every code, number and name the user asked to remember, verbatim.
          {conversation_history}
```

```yaml
spec:
  kagent:
    compaction:                      # giữ đuôi
      tokenThreshold: 3000
      eventRetentionSize: 4
```

Compaction nằm ở **Harness**: cùng một AgentTemplate chạy dưới ba Harness khác nhau là ba revision, ba cách nén (✅ lab 27). Cấu hình sai (thiếu chiến lược, trộn hai chiến lược…) bị API server từ chối ngay lúc apply — 4/4 trường hợp (✅ lab 27).

### Kết quả 10 lượt (✅ lab 27)

| Cấu hình | Token đầu vào |
|---|---|
| Không nén | tăng đều +816/lượt: 1 245 → 8 591 |
| Cửa sổ 3 lượt, gối 1 | tụt xuống ở lượt 4, 6, 9 (chu kỳ 3 ± 1 vì phần gối), quanh 2–3 nghìn |
| Giữ đuôi, ngưỡng 3 000 | đứng quanh 3 780 |

Tổng 10 lượt giảm **34 %** so với không nén, và agent **vẫn nhớ** thông tin dặn ở lượt 1.

Cần biết:

- Token mà summarizer tiêu **không hiện** trong usage của task — không đo được chi phí thật của việc nén, cũng không xác nhận được model nào đã tóm tắt (❓ lab 27).
- Summarizer trỏ ModelConfig không tồn tại → `ResolvedRefs=False`: `resolve summarizer ModelConfig "lab27-khong-co": … not found` (✅ lab 27).
- Đổi summarizer từ "mặc định" sang trỏ thẳng ModelConfig mặc định **không** sinh revision — vì cấu hình sau khi phân giải không đổi (✅ lab 27).

**Kiểm chứng:** docs [`agents/context-management`](../upstream/1.0.1/docs/agents/context-management.md) · lab [27](../labs/27-context-compaction/) bước A–E.

---

<a id="scheduled-runs"></a>

## 6. Chạy định kỳ (scheduled runs)

### Mô hình

Một **schedule** gửi một prompt cố định tới một Agent theo biểu thức cron 5 trường. **Mỗi lần chạy (execution) mở một Session mới.** Schedule không phải CRD: nó nằm trong PostgreSQL, tạo bằng UI hoặc gRPC `ScheduledRunService`, nên **không quản lý bằng GitOps được** (✅ lab 28).

```mermaid
sequenceDiagram
    participant CL as Đồng hồ trong controller
    participant DB as PostgreSQL
    participant K as kagent
    participant A as Actor của Session mới
    CL->>DB: tới mốc 09:00 — tạo execution PENDING
    CL->>K: tạo Session mới cho Agent, gửi prompt cố định
    K->>A: lượt duy nhất
    A-->>K: xong
    K->>DB: execution SUCCEEDED (hoặc FAILED / TIMED_OUT)
    Note over A: Session vẫn còn sau khi chạy — phải tự dọn
```

### Tạo bằng API

```bash
grpcurl -plaintext -H 'x-user-id: admin@kagent.dev' -d '{
  "agent": {"namespace": "kagent", "name": "lab28-agent"},
  "request_id": "moi-phut-093000",
  "config": {"name": "lab28 moi-phut", "schedule": "* * * * *", "time_zone": "Asia/Ho_Chi_Minh",
             "prompt": "Say exactly: scheduled ping", "execution_timeout": "900s"}
}' localhost:8083 kagent.api.v1.ScheduledRunService/CreateScheduledRun
```

Các thao tác khác cùng service: `GetScheduledRun`, `ListScheduledRuns`, `UpdateScheduledRun`, `TriggerScheduledRun` (chạy tay), `ListScheduledRunExecutions`, `DeleteScheduledRun`.

### Hành vi đo được (✅ lab 28)

| Tình huống | Kết quả |
|---|---|
| Gọi lại cùng `request_id` | trả về **cùng** schedule / execution — chống tạo trùng; **kể cả sau khi schedule đã bị xoá**: tạo lại cùng `request_id` trả về schedule đã xoá (`next: null`) thay vì tạo mới |
| Cron macro (`@daily`), time zone `Local`, prompt rỗng | `InvalidArgument` |
| Agent không tồn tại | `FailedPrecondition` |
| `UpdateScheduledRun` | thay **toàn bộ** config: bỏ `time_zone` là về `UTC`; `etag` cũ → `Aborted … changed; reload before updating` |
| Pause | `nextExecutionTime` trống; chạy tay vẫn được |
| Người khác gọi | `NotFound`, danh sách trống — nhưng ở chế độ `insecure` chỉ cần khai `x-user-id` của chủ là đọc được |
| Controller tắt 3 phút | **4 mốc bị bỏ qua, không chạy bù** (lỡ quá 30 giây là bỏ) |
| Quá `execution_timeout` | `TIMED_OUT`, `Execution deadline elapsed` |
| Agent bị xoá | execution `PENDING` tới hạn rồi `TIMED_OUT`, không có Session |
| Xoá schedule | xoá mềm: có `deletedAt`, không còn trong `List`, `Get` và lịch sử vẫn đọc được, chạy tay bị từ chối |

### Trạng thái của một execution — và lỗi kẹt RUNNING

```mermaid
stateDiagram-v2
    [*] --> PENDING
    PENDING --> RUNNING: Session và Actor chạy
    PENDING --> TIMED_OUT: agent mất, quá hạn
    RUNNING --> SUCCEEDED
    RUNNING --> FAILED: lỗi model, lỗi agent
    RUNNING --> TIMED_OUT: quá execution_timeout
    RUNNING --> RUNNING: Actor CRASHED giữa chừng → kẹt (lỗi còn ở 1.0.1)
```

Xoá cưỡng bức pod Worker giữa một execution: Actor `CRASHED`, execution **kẹt `RUNNING`** quá hạn (90 s với hạn 60 s) — lỗi docs đã ghi chú vẫn còn ở 1.0.1. `SessionService/RevertSession` đưa Session về `READY` (✅ lab 28).

Cần nhớ khi thiết kế việc chạy định kỳ:

- Một lỗi tạm thời của model (429/503) là **mất lượt đó** — engine không thử lại, schedule không chạy bù ([chương 04](04-model-va-provider.md)).
- Mỗi execution để lại một Session; cần việc dọn riêng.
- Đặt `request_id` mới cho mỗi schedule — dùng lại tên cũ sẽ nhận về schedule cũ đã xoá.

**Kiểm chứng:** docs [`agents/scheduled-runs`](../upstream/1.0.1/docs/agents/scheduled-runs.md) · lab [28](../labs/28-scheduled-runs/) bước A–J.

---

<a id="share"></a>

## 7. Chia sẻ một Session

CLI không có lệnh chia sẻ; dùng gRPC `SessionService` (✅ lab 14):

```mermaid
sequenceDiagram
    participant O as Chủ Session
    participant K as kagent
    participant R as Người được chia sẻ
    O->>K: CreateSessionShare(sessionId, ttl)
    K-->>O: share token
    O-->>R: gửi token
    R->>K: đọc task, header x-share-token
    K-->>R: lịch sử hội thoại (chỉ đọc)
    R->>K: gửi tin nhắn
    K-->>R: PermissionDenied
    O->>K: RevokeSessionShare
    R->>K: đọc lại
    K-->>R: invalid or expired share token
```

- Share **chỉ cho đọc**: người cầm token đọc được task, gửi tin nhắn bị `PermissionDenied` (✅ lab 14).
- Thu hồi hoặc hết hạn → `invalid or expired share token`. Share hết hạn vẫn hiện trong `ListSessionShares`, share đã thu hồi thì không (✅ lab 14).
- Giá trị Helm `shareMaxTtl` mặc định `0s` = share **không bao giờ hết hạn** nếu không đặt `ttl`. Đặt dương (ví dụ 5 phút) thì từ chối `ttl` lớn hơn (`share ttl must not exceed 5m0s`) và tự gán 5 phút khi client bỏ trống (✅ lab 14).
- Xoá Session thì share bị xoá theo (✅ lab 14).
- Ở chế độ `insecure`, chỉ cần khai danh tính của chủ Session là đọc được, **không cần token** — share chỉ có nghĩa khi đã bật xác thực thật (✅ lab 14).

Đổi tên Session cũng chỉ làm được qua gRPC (`SessionService/UpdateSessionName`).

**Kiểm chứng:** docs [`agents/share-a-session`](../upstream/1.0.1/docs/agents/share-a-session.md) · lab [14](../labs/14-vong-doi-session/) bước A–C.

---

## Tóm tắt

- **Prompt:** chuỗi cố định hoặc ConfigMap, render bằng Go template (biến tên/namespace/mô tả, `include` mảnh dùng chung); đổi ConfigMap sinh revision mới; lỗi hiện ở `ResolvedRefs`.
- **Duyệt tool:** `requireApproval` trên binding, `ask_user` có sẵn; client phải xin extension `hitl/v1`; Actor ngủ trong lúc chờ; CLI không duyệt được; câu dừng và payload của subagent khác docs.
- **Structured output:** schema kiểm ở API, lúc biên dịch (portable profile + luật Gemini) và lúc chạy; sai schema → task `FAILED` nhưng với Gemini câu sai vẫn vào lịch sử.
- **Memory:** ở Harness, cần pgvector; gắn với cặp agent + user; xoá cả cụm bằng `MemoryService/Delete` (nhớ ghi namespace).
- **Compaction:** ở Harness, cửa sổ trượt hoặc giữ đuôi; giảm 34 % token qua 10 lượt mà vẫn nhớ; chi phí summarizer không hiện.
- **Scheduled run:** nằm trong DB, mỗi lần chạy một Session mới; lỡ giờ không chạy bù; Actor chết làm execution kẹt `RUNNING`; `request_id` không dùng lại được kể cả sau khi xoá.
- **Share:** chỉ đọc, thu hồi được, mặc định không hết hạn; vô nghĩa ở chế độ `insecure`.

**Đọc tiếp:** [chương 07](07-runtime.md) — Runtime: suspend/resume, checkpoint, fork, Worker.
