# 06 — Hành vi agent: system prompt, duyệt tool, structured output, memory, compaction, scheduled run

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Số đo lấy từ lab 13, 14, 24–28 trên homelab (model Gemini).

**Đọc xong chương này bạn trả lời được**

1. Viết system prompt dùng chung, ghép mảnh từ ConfigMap thế nào, lỗi hiện ra ở đâu.
2. Bắt agent dừng chờ người duyệt trước khi dùng tool nguy hiểm: cấu hình, cách trao đổi, công cụ nào làm được.
3. Ép agent trả lời đúng một JSON schema, và những ràng buộc riêng của Gemini.
4. Memory dài hạn nhớ gì, của ai, xoá thế nào.
5. Compaction tiết kiệm được bao nhiêu token, và cái giá của nó.
6. Chạy agent theo lịch (scheduled run): chuyện gì xảy ra khi lỡ giờ, khi Actor sập, khi agent bị xoá.
7. Chia sẻ một Session cho người khác đọc.

**Cần đọc trước:** [nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md) (prompt, token, HITL, structured output, memory, A2A), [chương 01](01-khai-niem-cot-loi.md) (revision, Session, Actor), [chương 05](05-tool-mcp-subagent-skill.md) (gắn tool).

> **Nói đơn giản.** Chương này nói về **tác phong làm việc** của nhân viên ảo: được dặn gì đầu ca (**system prompt**), việc nào phải xin chữ ký trước (**duyệt tool — HITL**), trả lời theo mẫu đơn nào (**structured output**), có sổ ghi nhớ khách hàng không (**memory**), biên bản dài thì tóm tắt ra sao (**compaction**), có hẹn giờ làm việc định kỳ không (**scheduled run**), và cho người khác xem lại Session thế nào (**share**).

Năm tính năng đầu khai ở **AgentTemplate** (system prompt, duyệt tool, structured output) hoặc **Harness** (memory, compaction), nên đổi chúng sinh **revision mới** và chỉ áp cho Session mở sau. Hai tính năng cuối — scheduled run và share — không phải resource Kubernetes mà là bản ghi tạo qua API, nằm trong PostgreSQL.

```mermaid
flowchart LR
    subgraph AT["AgentTemplate — bản mô tả công việc"]
        P["systemPrompt / systemPromptFrom<br>+ promptTemplate"]
        R["tools[].mcp.requireApproval"]
        O["outputSchema / outputSchemaFrom"]
    end
    subgraph H["Harness (spec.kagent)"]
        M["memory"]
        C["compaction"]
    end
    subgraph API["Tạo qua API — nằm trong PostgreSQL"]
        S["ScheduledRun"]
        SH["Session share — chia sẻ"]
    end
    AT -->|"đổi → revision mới"| REV["Session mở sau"]
    H -->|"đổi → revision mới"| REV
```

---

<a id="prompt"></a>

## 1. System prompt và prompt template

> **Nói đơn giản.** **System prompt** (hình dung: lời dặn đầu ca) là đoạn văn đưa cho model trước mọi câu hỏi ([nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md#prompt)): "bạn là ai, làm việc gì, trả lời kiểu gì". kagent cho viết system prompt như một **mẫu có chỗ trống** (prompt template) — tên agent, namespace, mô tả công việc được điền tự động — và cho **ghép các đoạn dùng chung** đặt trong **ConfigMap**, để nhiều agent cùng dùng một đoạn "quy tắc trình bày".

### Hai cách viết

- `spec.systemPrompt` — viết thẳng system prompt trong AgentTemplate.
- `spec.systemPromptFrom` — lấy system prompt từ một key của ConfigMap, để đổi system prompt mà không sửa AgentTemplate.

Chỉ được chọn một; đặt cả hai thì Kubernetes từ chối: `at most one of the fields in [systemPrompt systemPromptFrom] may be set`.

### System prompt là mẫu Go template

**Go template** là kiểu mẫu có chỗ trống viết trong cặp `{{ }}`; kagent điền vào trước khi gửi model. Có sẵn các chỗ trống `.AgentTemplateName`, `.AgentTemplateNamespace`, `.Description`, và hàm `include "<configmap>/<key>"` để chèn một đoạn dùng chung — ConfigMap đó phải được khai trong `promptTemplate.dataSources`:

```yaml
apiVersion: v1
kind: ConfigMap                      # bảng thông báo chứa đoạn dùng chung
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

Agent này trả lời đúng tên `lab13-tpl-prompt`, namespace `kagent` và mô tả của nó.

```mermaid
flowchart LR
    CM[("ConfigMap lab13-prompts<br>bảng thông báo")] -->|"include"| T["Prompt template trong systemPrompt"]
    META["tên, namespace, description<br>của AgentTemplate"] --> T
    T -->|"điền lúc biên dịch"| P["System prompt cuối cùng<br>nằm trong revision"]
    CM -.->|"sửa ConfigMap → revision mới"| P
```

### Đổi system prompt và lỗi system prompt

- Sửa ConfigMap chứa system prompt → kagent nhận ra, dựng **revision mới** (13,9 s); Session cũ vẫn theo system prompt cũ, Session mới theo system prompt mới. Trả ConfigMap về như cũ → mã revision quay về đúng bản cũ, dùng lại trong 62 ms.
- Lỗi system prompt (ConfigMap không tồn tại, key không có, `include` sai, template hỏng) hiện ở condition `ResolvedRefs=False [ReferenceResolutionFailed]`; với `include` sai, thông báo còn liệt kê các key có thật.

**Bằng chứng:** ✅ lab 13 — từ chối khi đặt cả hai field; agent trả đúng tên/namespace/mô tả; revision mới sau 13,9 s và quay về bản cũ trong 62 ms; lỗi ở `ResolvedRefs`, liệt kê ô có thật.

**Kiểm chứng:** docs [`agents/system-prompts`](../upstream/1.0.1/docs/agents/system-prompts.md) · lab [13](../labs/13-prompt-va-template/) bước A–E.

---

<a id="hitl"></a>

## 2. Duyệt tool và hỏi lại người dùng (human-in-the-loop)

> **Nói đơn giản.** Với việc nguy hiểm (xoá tài nguyên, sửa cấu hình), bạn muốn agent **dừng lại xin duyệt** trước khi làm (hình dung: xin chữ ký). Với thông tin chỉ người dùng mới biết ("triển khai vào vùng nào?"), agent **hỏi lại**. Trong lúc chờ, Actor được **suspend** — chờ cả ngày cũng không tốn tài nguyên. Muốn trả lời được, công cụ bạn dùng phải hỗ trợ **extension HITL** của kagent.

### Hai kiểu dừng

| Kiểu | Khi nào | Agent gửi | Người dùng trả lời |
|---|---|---|---|
| Duyệt tool | agent muốn gọi một tool của binding có `requireApproval: true` | `tool_approval_request` | `tool_approval_response` |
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

Duyệt tool gắn với **binding** (một mục trong `tools`), không với tên tool: tool đọc ở binding không có `requireApproval` chạy thẳng. Muốn một server có tool cần duyệt và tool không cần thì tách thành hai binding như trên.

### Vòng đời một lần dừng

```mermaid
stateDiagram-v2
    [*] --> WORKING: tin nhắn tới
    WORKING --> COMPLETED: xong lượt
    WORKING --> INPUT_REQUIRED: cần người duyệt hoặc trả lời
    INPUT_REQUIRED --> WORKING: người dùng gửi câu trả lời (cùng task, cùng context)
    note right of INPUT_REQUIRED
        Actor đã suspend, chỗ trong Worker đã trả
        Session vẫn READY
    end note
```

Trong lúc chờ người, Actor **suspend** như mọi lần hết lượt khác. Câu hỏi đang chờ được cất trong `/data` nên vẫn còn khi Actor resume.

### Giao thức: phải bật extension

Mỗi tin nhắn A2A có thể kèm **header** (dòng ghi chú — [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#http)). Công cụ của bạn phải gửi header **`A2A-Extensions: https://kagent.dev/extensions/hitl/v1`** khi gửi tin nhắn. Không có header thì khi dừng, task chỉ có một câu chữ, **không có `id`** để trả lời — không ai duyệt được nữa.

```mermaid
sequenceDiagram
    participant C as Công cụ của bạn (grpcurl, giao diện web)
    participant K as kagent
    participant A as Actor của agent
    C->>K: SendMessage + header A2A-Extensions hitl/v1
    K->>A: lượt mới
    A-->>K: dừng: tool_approval_request (tools[]: id, call_id, name, args)
    K-->>C: task INPUT_REQUIRED + nội dung trong metadata
    Note over A: Actor suspend
    C->>K: tool_approval_response (approvals: id, approved, rejection_reason)
    K->>A: resume Actor, làm tiếp lượt
    A-->>C: task COMPLETED
```

Hai mẫu câu trả lời (định dạng **JSON** — dữ liệu dạng cặp `"tên": giá trị`):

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

Tin nhắn trả lời phải khai địa chỉ extension **cả** trong mảng `extensions` lẫn trong `metadata`, gửi đúng `taskId` và `contextId` của task đang chờ; nếu không, harness coi nó là tin nhắn chữ thường.

### Thực tế đo được

- Duyệt → tool chạy, task `COMPLETED`. Từ chối kèm lý do → tool không chạy, task vẫn `COMPLETED`.
- `ask_user_request` có `id` dạng `adk-…` và `questions[{question, choices, multiple}]`; trả lời đúng `id` → `COMPLETED`.
- Phản hồi `SendMessage` của task `COMPLETED` có phần chữ **rỗng** — muốn đọc câu trả lời phải đọc lịch sử task.
- **CLI `kagent` không bật extension:** nó in câu dừng rồi `Input required to continue this Session.`, task kẹt `INPUT_REQUIRED` — CLI không duyệt được. Công cụ làm được: grpcurl hoặc chương trình A2A tự viết. Giao diện web có mã xử lý HITL nhưng bảng hỗ trợ của docs không liệt kê.
- `config.runtimeDefaults.builtinTools.disableAskUser` gỡ `ask_user` khỏi **mọi** agent (revision mới cho tất cả); `requireApproval` vẫn dừng như cũ.
- **Qua MCP** (client khai extension `io.modelcontextprotocol/tasks`): lần dừng hiện thành một `elicitation/create` (trường `response`, `enum` theo lựa chọn); trả lời bằng `tasks/update` — `accept` chạy tiếp, `decline` thì agent nhận câu `The user declined the request.`. Client MCP **không** khai tasks: `invoke_agent` trả ngay câu hỏi với `TASK_STATE_INPUT_REQUIRED` nhưng không trả lời được; tin tiếp theo mở lượt mới và bỏ lại lượt đang chờ ([chương 12](12-api-va-giao-dien.md#mcp-server)).
- Một lượt có gọi tool tính token của **mọi** lần gọi model trong lượt: hỏi lại một lần = hai lần gọi model (usage cộng cả hai).

> **Docs nói khác:** docs nói khi không có gợi ý, câu dừng là `Approval is required for tool(s): <tool>`; thực tế là câu mặc định của ADK (bộ thư viện agent bên dưới): `Please approve or reject the tool call k8s_delete_resource() by responding with a FunctionResponse with an expected ToolConfirmation payload.` Docs cũng nói khi subagent xin duyệt, nội dung có khối `nested` (`subagent_name`, `tools`); thực tế **không có**.

**Bằng chứng:** ✅ lab 24 — duyệt gắn với binding; Actor `ACTOR_STATE_SUSPENDED`, `WORKER POD <none>` khi chờ; thiếu header thì `hitl: null`; duyệt/từ chối/hỏi lại đều `COMPLETED`; phần chữ rỗng; CLI kẹt `INPUT_REQUIRED`; `disableAskUser`. ❌ lab 24 — câu dừng và khối `nested` khác docs. ✅ lab 42 — cùng giao thức qua A2A với mock LLM (không tốn token), usage cộng 2 lần gọi; ✅ lab 43 — HITL qua MCP (elicitation, `accept`/`decline`, lời gọi chặn trả ngay câu hỏi). ❓ — giao diện web duyệt được không (lab 40 chưa chạy phần trình duyệt).

**Kiểm chứng:** docs [`agents/human-in-the-loop`](../upstream/1.0.1/docs/agents/human-in-the-loop.md) · lab [24](../labs/24-human-in-the-loop/) bước A–I.

---

<a id="structured-output"></a>

## 3. Structured output: ép trả lời theo JSON schema

> **Nói đơn giản.** Bình thường agent trả lời bằng chữ tự do. Khi một chương trình khác cần đọc câu trả lời, bạn muốn nó **điền đúng mẫu đơn**: ô `answer` là số nguyên, ô `explanation` là chữ, không thêm ô lạ. Mẫu đơn đó viết bằng **JSON schema** ([nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md#output-memory)), và tính năng này gọi là **structured output**. kagent kiểm schema **ba lần**: khi bạn apply resource, khi biên dịch, và khi agent trả lời.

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
        type: integer                # số nguyên
      explanation:
        type: string                 # chữ
    required: [answer, explanation]  # hai ô bắt buộc
    additionalProperties: false      # không cho thêm ô lạ
```

Câu trả lời trở thành một phần dữ liệu (**DataPart**) kiểu `application/json`, phần metadata mang mã sha của schema; agent card (thẻ giới thiệu agent) khai `defaultOutputModes: application/json`. Chỉ harness `kagent` hỗ trợ: `codex`, `claude`, `byo` báo `Harness runtime "…" does not support structured output`.

### Schema bị kiểm ba lần

```mermaid
flowchart TB
    S["Schema trong AgentTemplate<br>hoặc ConfigMap"] --> A{"Kubernetes<br>(lúc apply)"}
    A -->|"đặt cả outputSchema và outputSchemaFrom"| X1["từ chối"]
    A --> B{"Controller<br>(lúc biên dịch)"}
    B -->|"ngoài bộ luật chung: oneOf, minimum, gốc không phải object"| X2["Compatible=False"]
    B -->|"luật riêng gemini-*: ô thiếu type, anyOf, mảng thiếu items"| X3["Compatible=False"]
    B -->|"luật strict: gốc phải additionalProperties false"| X4["Compatible=False"]
    B -->|"hợp lệ"| R["revision mới"]
    R --> RUN{"Lúc chạy: câu trả lời<br>khớp schema?"}
    RUN -->|"khớp"| OK["DataPart application/json"]
    RUN -->|"không khớp"| F["task FAILED<br>output_validation_failed"]
```

Ràng buộc riêng khi model là `gemini-*`: mỗi ô phải có **đúng một** `type` (`enum` không có `type` hay `anyOf` đều bị từ chối: `must have exactly one type`); mảng phải có `items`. Luật strict (`outputSchemaStrict`) vẫn được kiểm dù Gemini bỏ qua nó: `the root object must set additionalProperties to false`.

Cùng một schema viết dạng YAML trong resource hay JSON trong ConfigMap cho ra **cùng** mã sha — digest tính sau khi chuẩn hoá cách viết.

### Khi câu trả lời sai schema

- Task `FAILED` với `processor failed: output_validation_failed: root agent output does not conform to its schema`; không có đường lui về câu trả lời chữ.
- **Ngoại lệ của Gemini:** câu trả lời đi qua tool `set_model_response` và được ghi vào lịch sử **trước** khi kiểm — nên câu sai schema vẫn nằm trong lịch sử Session dù task lỗi. Nếu đó là dữ liệu nhạy cảm, nó vẫn bị lưu.
- Agent có schema mà chuyển lượt cho subagent → `root agent produced no result artifact`: đừng gắn subagent nhận Session cho agent có schema.

### Đổi schema

- Đổi ConfigMap chứa schema → revision mới, trong khi `metadata.generation` của Agent vẫn là 1; Session cũ không có field mới, Session mới có.
- Schema mới hỏng → `Compatible=False` nhưng `latestSuccessfulRevision` giữ bản cũ; Session mới vẫn chạy schema tốt gần nhất.

**Bằng chứng:** ✅ lab 25 — DataPart, sha, `defaultOutputModes`; ràng buộc Gemini và strict; cùng sha cho YAML và ConfigMap; task `FAILED` khi sai schema; câu sai vẫn vào lịch sử với Gemini; `root agent produced no result artifact`; đổi schema qua ConfigMap, `generation` vẫn 1; schema hỏng giữ bản cũ. ✅ lab 25, 31, 32 — `codex`, `claude`, `byo` không hỗ trợ.

**Kiểm chứng:** docs [`agents/structured-output`](../upstream/1.0.1/docs/agents/structured-output.md) · lab [25](../labs/25-structured-output/) bước A–G.

---

<a id="memory"></a>

## 4. Memory dài hạn

> **Nói đơn giản.** Bình thường mỗi Session mới bắt đầu từ trang trắng. **Memory** dài hạn (hình dung: sổ ghi chú khách hàng) giúp agent nhớ qua nhiều Session: hôm nay bạn nói "tôi triển khai vào thứ Sáu", tuần sau mở Session mới hỏi lại, agent vẫn nhớ. Mỗi cuốn sổ dành riêng cho **một cặp agent + người dùng** — agent khác hay người khác không đọc được.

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
    DB -.-x B["agent khác hoặc người khác:<br>I don't know"]
```

### Cụ thể hơn

Mỗi mẩu nhớ là một dòng trong PostgreSQL kèm **vector** — dãy số biểu diễn ý nghĩa của câu, do model embedding tạo ([chương 04](04-model-va-provider.md#embedding)) — để tìm lại "những điều có ý gần với câu hỏi". Extension **pgvector** của PostgreSQL lo việc tìm này ([nhập môn 5](nhap-mon/05-luu-tru-can-ban.md#database)).

### Bật memory

Cần ba thứ: pgvector trong schema `extensions` của PostgreSQL, giá trị Helm `config.database.vectorEnabled: true` (script của repo bật sẵn), và khối `memory` trong Harness trỏ tới một ModelConfig embedding:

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
      ttlDays: 30                    # mỗi mẩu nhớ sống 30 ngày
  substrate:
    workerPoolRef:
      name: kagent-default
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/
```

Memory nằm ở **Harness**, nên sửa Harness sinh revision mới; Session mở khi chưa bật memory không có tool memory.

### Thực tế đo được

- Agent có thêm tool `save_memory`, `load_memory` và **tự** gọi `save_memory` ngay trong lượt. Docs nhắc thêm `prefetch_memory`, nhưng không thấy trong danh sách tool.
- Session mới (lịch sử trống) trả lời "Fridays"; agent không bật memory trả "I don't know".
- **Tách theo agent:** agent khác dùng cùng Harness, cùng người dùng vẫn "I don't know". **Tách theo người dùng:** `khach@example.com` không đọc được memory của admin.
- `access_count` tăng 1 → 2 sau mỗi lần đọc.
- `ttlDays` chỉ áp cho mẩu nhớ do Session mở **sau** khi đổi: Session mở trước vẫn ghi hạn 30 ngày, Session mở sau ghi 1 ngày.

### Xoá memory

`MemoryService/Delete` xoá **toàn bộ** memory của một cặp agent + người dùng (không xoá từng mẩu). `agent_name` phải có namespace (`kagent/lab26-a`); thiếu namespace thì API trả `{"status":"deleted"}` mà **không xoá gì**. Memory chứa dữ liệu người dùng — cân nhắc khi có yêu cầu xoá dữ liệu cá nhân ([chương 10](10-bao-mat.md#du-lieu)).

**Bằng chứng:** ✅ lab 26 — revision mới khi sửa Harness; `save_memory`/`load_memory`, không có `prefetch_memory`; "Fridays" và "I don't know"; tách theo agent và theo người dùng; `access_count` 1 → 2; `ttlDays` 30 → 1 chỉ cho cuộc mở sau; xoá thiếu namespace không xoá gì.

**Kiểm chứng:** docs [`agents/agent-memory`](../upstream/1.0.1/docs/agents/agent-memory.md) · lab [26](../labs/26-memory/) bước A–H.

---

<a id="compaction"></a>

## 5. Compaction (nén ngữ cảnh)

> **Nói đơn giản.** Mỗi lượt, model phải **đọc lại toàn bộ** lịch sử hội thoại từ đầu — như đọc lại cả biên bản cuộc họp trước khi trả lời câu tiếp theo. Session càng dài, biên bản càng dày, càng tốn **token** (đơn vị tính tiền — [nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md#prompt)). **Compaction** là **tóm tắt phần biên bản cũ** thành vài đoạn ý chính, chỉ giữ nguyên vài câu gần nhất.

### Vấn đề

Không có compaction thì số token đầu vào tăng đều: +816 token mỗi lượt, từ 1 245 lên 8 591 sau 10 lượt. Session càng dài càng tốn tiền và càng dễ chạm giới hạn ngữ cảnh (context window).

### Hai chiến lược compaction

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
      tokenThreshold: 3000           # vượt 3000 token thì nén
      eventRetentionSize: 4          # giữ nguyên 4 sự kiện cuối
```

Compaction nằm ở **Harness**: cùng một AgentTemplate chạy dưới ba Harness khác nhau là ba revision, ba cách compaction. Cấu hình sai (thiếu chiến lược, trộn hai chiến lược…) bị Kubernetes từ chối ngay lúc apply.

### Kết quả 10 lượt

| Cấu hình | Token đầu vào |
|---|---|
| Không compaction | tăng đều +816/lượt: 1 245 → 8 591 |
| Cửa sổ 3 lượt, gối 1 | tụt xuống ở lượt 4, 6, 9 (chu kỳ 3 ± 1 vì phần gối), quanh 2–3 nghìn |
| Giữ đuôi, ngưỡng 3 000 | đứng quanh 3 780 |

Tổng 10 lượt giảm **34 %** so với không có compaction, và agent **vẫn nhớ** thông tin dặn ở lượt 1.

Cần biết:

- Token mà summarizer (bộ tóm tắt) tiêu **không hiện** trong số liệu của task — không đo được chi phí thật của compaction, cũng không xác nhận được model nào đã tóm tắt.
- Summarizer trỏ ModelConfig không tồn tại → `ResolvedRefs=False`: `resolve summarizer ModelConfig "lab27-khong-co": … not found`.
- Đổi summarizer từ "mặc định" sang trỏ thẳng ModelConfig mặc định **không** sinh revision — vì cấu hình sau khi phân giải không đổi.

**Bằng chứng:** ✅ lab 27 — +816 token/lượt, 1 245 → 8 591; ba Harness ba revision; 4/4 cấu hình sai bị từ chối; bảng kết quả; giảm 34 % mà vẫn nhớ; lỗi summarizer không tồn tại; đổi sang mặc định không sinh revision. ❓ lab 27 — chi phí của summarizer không đo được.

**Kiểm chứng:** docs [`agents/context-management`](../upstream/1.0.1/docs/agents/context-management.md) · lab [27](../labs/27-context-compaction/) bước A–E.

---

<a id="scheduled-runs"></a>

## 6. Chạy định kỳ (scheduled runs)

> **Nói đơn giản.** Bạn **hẹn giờ**: "9 giờ sáng mỗi ngày, hỏi agent câu này" — đó là một **scheduled run**. Mỗi lần tới giờ, kagent **mở một Session mới**, gửi câu hỏi, ghi kết quả. Ba điều cần nhớ: schedule **nằm trong PostgreSQL** chứ không phải resource Kubernetes; **lỡ giờ là bỏ**, không chạy bù; và mỗi execution để lại một Session cần dọn.

### Mô hình

Một **schedule** (lịch hẹn) gửi một câu hỏi cố định tới một Agent theo biểu thức **cron** 5 trường (phút, giờ, ngày, tháng, thứ — ví dụ `* * * * *` là mỗi phút). **Mỗi execution (lần chạy) mở một Session mới.** Schedule không phải CRD: nó nằm trong PostgreSQL, tạo bằng giao diện web hoặc gRPC `ScheduledRunService`, nên **không quản lý bằng GitOps được** (GitOps: lưu cấu hình trong git rồi để công cụ tự áp lên cluster).

```mermaid
sequenceDiagram
    participant CL as Đồng hồ trong controller
    participant DB as PostgreSQL
    participant K as kagent
    participant A as Actor của Session mới
    CL->>DB: tới mốc 09:00 — tạo execution PENDING
    CL->>K: mở Session mới cho Agent, gửi câu hỏi cố định
    K->>A: lượt duy nhất
    A-->>K: xong
    K->>DB: execution SUCCEEDED (hoặc FAILED / TIMED_OUT)
    Note over A: Session vẫn còn sau khi chạy — phải tự dọn
```

### Tạo bằng API

Lệnh dưới dùng **grpcurl** (công cụ dòng lệnh để gọi gRPC — [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#http)), cần port-forward tới cổng 8083 ([chương 02](02-kien-truc.md#cong)). Lệnh này **tạo** schedule thật:

```bash
grpcurl -plaintext -H 'x-user-id: admin@kagent.dev' -d '{
  "agent": {"namespace": "kagent", "name": "lab28-agent"},
  "request_id": "moi-phut-093000",
  "config": {"name": "lab28 moi-phut", "schedule": "* * * * *", "time_zone": "Asia/Ho_Chi_Minh",
             "prompt": "Say exactly: scheduled ping", "execution_timeout": "900s"}
}' localhost:8083 kagent.api.v1.ScheduledRunService/CreateScheduledRun
```

Các thao tác khác cùng dịch vụ: `GetScheduledRun`, `ListScheduledRuns`, `UpdateScheduledRun`, `TriggerScheduledRun` (chạy tay), `ListScheduledRunExecutions`, `DeleteScheduledRun`.

### Hành vi đo được

`request_id` là **mã chống trùng**: gửi lại cùng mã thì nhận lại đúng thứ đã tạo, không tạo bản thứ hai.

| Tình huống | Kết quả |
|---|---|
| Gọi lại cùng `request_id` | trả về **cùng** schedule / execution — chống tạo trùng; **kể cả sau khi schedule đã bị xoá**: tạo lại cùng `request_id` trả về schedule đã xoá (`next: null`) thay vì tạo mới |
| Cron dạng tắt (`@daily`), múi giờ `Local`, câu hỏi rỗng | `InvalidArgument` |
| Agent không tồn tại | `FailedPrecondition` |
| `UpdateScheduledRun` | thay **toàn bộ** cấu hình: bỏ `time_zone` là về `UTC`; `etag` (mã phiên bản) cũ → `Aborted … changed; reload before updating` |
| Tạm dừng (pause) | `nextExecutionTime` trống; chạy tay vẫn được |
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

Xoá cưỡng bức Pod Worker giữa một execution: Actor `CRASHED`, execution **kẹt `RUNNING`** quá hạn (90 s với hạn 60 s) — lỗi docs đã ghi chú vẫn còn ở 1.0.1. `SessionService/RevertSession` đưa Session về `READY`.

Cần nhớ khi thiết kế việc chạy định kỳ:

- Một lỗi tạm thời của model (429/503) là **mất lượt đó** — harness không thử lại, schedule không chạy bù ([chương 04](04-model-va-provider.md#gemini)).
- Mỗi execution để lại một Session; cần việc dọn riêng.
- Đặt `request_id` mới cho mỗi schedule — dùng lại `request_id` cũ sẽ nhận về schedule cũ đã xoá.

**Bằng chứng:** ✅ lab 28 — schedule nằm trong DB, mỗi execution một Session; mọi dòng của bảng hành vi; kẹt `RUNNING` 90 s với hạn 60 s; `RevertSession` đưa về `READY`.

**Kiểm chứng:** docs [`agents/scheduled-runs`](../upstream/1.0.1/docs/agents/scheduled-runs.md) · lab [28](../labs/28-scheduled-runs/) bước A–J.

---

<a id="share"></a>

## 7. Chia sẻ một Session (share)

> **Nói đơn giản.** Giống gửi **đường link "chỉ xem"**: chủ Session tạo một **share token**, đưa cho người khác; người đó đọc được lịch sử nhưng **không gửi tin nhắn được**. Chủ thu hồi bất cứ lúc nào. Nhưng ở chế độ xác thực mặc định (`insecure`), ai cũng tự khai mình là chủ được — nên share chỉ có ý nghĩa khi đã bật xác thực thật.

CLI không có lệnh chia sẻ; dùng gRPC `SessionService`:

```mermaid
sequenceDiagram
    participant O as Chủ Session
    participant K as kagent
    participant R as Người được chia sẻ
    O->>K: CreateSessionShare(sessionId, ttl)
    K-->>O: share token
    O-->>R: gửi mã
    R->>K: đọc task, header x-share-token
    K-->>R: lịch sử hội thoại (chỉ đọc)
    R->>K: gửi tin nhắn
    K-->>R: PermissionDenied
    O->>K: RevokeSessionShare
    R->>K: đọc lại
    K-->>R: invalid or expired share token
```

- Share **chỉ cho đọc**: người cầm share token đọc được task, gửi tin nhắn bị `PermissionDenied`.
- Thu hồi hoặc hết hạn → `invalid or expired share token`. Share hết hạn vẫn hiện trong `ListSessionShares`, share đã thu hồi thì không.
- Giá trị Helm `shareMaxTtl` mặc định `0s` = share token **không bao giờ hết hạn** nếu không đặt `ttl` (thời hạn). Đặt dương (ví dụ 5 phút) thì từ chối `ttl` lớn hơn (`share ttl must not exceed 5m0s`) và tự gán 5 phút khi bỏ trống.
- Xoá Session thì share token bị xoá theo.
- Ở chế độ `insecure`, chỉ cần khai danh tính của chủ là đọc được, **không cần mã** — chia sẻ chỉ có nghĩa khi đã bật xác thực thật ([chương 10](10-bao-mat.md#chia-se)).

Đổi tên Session cũng chỉ làm được qua gRPC (`SessionService/UpdateSessionName`).

**Bằng chứng:** ✅ lab 14 — chỉ đọc, `PermissionDenied`; thu hồi/hết hạn và `ListSessionShares`; `shareMaxTtl` 0s và 5 phút; xoá theo Session; `insecure` đọc được không cần share token.

**Kiểm chứng:** docs [`agents/share-a-session`](../upstream/1.0.1/docs/agents/share-a-session.md) · lab [14](../labs/14-vong-doi-session/) bước A–C.

---

## Tóm tắt

- **System prompt:** viết thẳng hoặc lấy từ ConfigMap, là mẫu Go template (tên/namespace/mô tả, `include` đoạn dùng chung); đổi ConfigMap sinh revision mới; lỗi hiện ở `ResolvedRefs`.
- **Duyệt tool (HITL):** `requireApproval` trên binding, `ask_user` có sẵn; công cụ phải xin extension `hitl/v1`; Actor suspend trong lúc chờ; CLI không duyệt được; câu dừng và nội dung của subagent khác docs.
- **Structured output:** schema kiểm lúc apply, lúc biên dịch (bộ luật chung + luật Gemini) và lúc chạy; sai schema → task `FAILED`, nhưng với Gemini câu sai vẫn vào lịch sử.
- **Memory:** ở Harness, cần pgvector; gắn với cặp agent + người dùng; xoá cả cụm bằng `MemoryService/Delete` (nhớ ghi namespace).
- **Compaction:** ở Harness, cửa sổ trượt hoặc giữ đuôi; giảm 34 % token qua 10 lượt mà vẫn nhớ; chi phí summarizer không hiện.
- **Scheduled run:** nằm trong DB, mỗi execution một Session mới; lỡ giờ không chạy bù; Actor sập làm execution kẹt `RUNNING`; `request_id` không dùng lại được kể cả sau khi xoá.
- **Chia sẻ:** chỉ đọc, thu hồi được, mặc định không hết hạn; vô nghĩa ở chế độ `insecure`.

**Đọc tiếp:** [chương 07 — Runtime](07-runtime.md): suspend/resume, checkpoint, fork, Worker.
