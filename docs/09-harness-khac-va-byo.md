# 09 — Harness khác: `claude`, `codex` và `byo`

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Homelab chỉ có key Gemini: `claude`/`codex` mới kiểm được các ràng buộc lúc biên dịch (lab 31); `byo` chạy thật bằng một agent Go tự viết (lab 32).

**Đọc xong chương này bạn trả lời được**

1. Bốn harness khác nhau ở đâu và chọn cái nào.
2. `claude` và `codex` bớt đi những tính năng gì so với `kagent`, lỗi báo ra sao.
3. Mang một agent viết bằng framework khác vào kagent bằng `byo`: hợp đồng A2A, image, cách đọc cấu hình.
4. Những bẫy của `byo`: sai cổng vẫn `Ready`, chỉ `/data` sống qua các lượt, adapter Python không đạt.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md#harness) (Harness), [chương 04](04-model-va-provider.md#provider-harness) (provider theo harness).

---

<a id="bon-harness"></a>

## 1. Bốn harness

| Harness | Thứ chạy agent | Hợp khi |
|---|---|---|
| `kagent` | engine Go có sẵn của kagent, dựng vòng lặp từ cấu hình | muốn định nghĩa agent bằng prompt, tool, skill, plugin — nhiều tính năng nhất |
| `codex` | Codex | muốn Codex làm việc, model là OpenAI hoặc Bedrock `gpt-*` |
| `claude` | Claude Code | muốn Claude Code làm việc, model là Anthropic hoặc Bedrock |
| `byo` | image của bạn, nói hợp đồng A2A của kagent | đã có agent viết bằng framework khác, muốn chạy nó trong kagent |

```mermaid
flowchart TB
    T["Một AgentTemplate<br>model, prompt, tool, skill"] --> C{"Harness của Agent"}
    C -->|"kagent"| K["mọi tính năng"]
    C -->|"byo"| B["mọi tính năng trừ structured output<br>image tự quyết dùng gì"]
    C -->|"codex"| X["chỉ OpenAI/Bedrock<br>bớt tool, subagent, structured output"]
    C -->|"claude"| L["chỉ Anthropic/Bedrock<br>bớt chọn tool, subagent, structured output"]
```

Dù harness nào, kagent vẫn làm phần của nó như nhau: biên dịch revision, chạy Actor trong sandbox, cho ngủ giữa các lượt, chèn credential ở egress gateway, định tuyến A2A. Chỉ bộ máy chạy vòng lặp agent là khác. Giao diện web chỉ cho đính kèm file với harness `kagent` (📄).

Ba Harness `kagent-default`, `codex-default`, `claude-default` có sẵn khi bật `harnesses.enabled` (✅ lab 10), dùng image runtime đi kèm release (`golang-adk`, `codex-harness`, `claude-harness`, ghim digest).

**Kiểm chứng:** docs [`agents/agent-harness#choose-a-harness`](../upstream/1.0.1/docs/agents/agent-harness.md#choose-a-harness) · [`upstream/1.0.1/NGUON.md`](../upstream/1.0.1/NGUON.md) (digest image runtime) · lab [10](../labs/10-cai-dat-helm-vs-cli/).

---

<a id="claude-codex"></a>

## 2. `claude` và `codex`: ràng buộc lúc biên dịch

Codex và Claude Code chạy vòng lặp agent của riêng chúng, nên mỗi cái chỉ nhận một phần cấu hình AgentTemplate. Agent đòi thứ harness không làm được thì **không chạy**: `Compatible=False` kèm lý do, hoặc chạy nhưng có `status.warnings`.

```mermaid
flowchart LR
    A["Agent trên harness claude/codex"] --> M{"ModelConfig<br>provider hợp lệ?<br>không defaultHeaders/tls/tokenPassthrough?"}
    M -->|"không"| F1["Compatible=False<br>UnsupportedConfiguration"]
    M -->|"có"| T{"Tool, subagent,<br>structured output hợp lệ?"}
    T -->|"không"| F2["Compatible=False"]
    T -->|"claude chọn một phần tool"| W["Ready + warning:<br>gắn cả server"]
    T -->|"có"| OK["Ready"]
```

Mọi dòng dưới đây đã thấy trên homelab với thông báo thật (✅ lab 31):

| Cấu hình | Harness | Kết quả |
|---|---|---|
| ModelConfig Gemini | `codex`, `claude` | `Compatible=False [UnsupportedConfiguration]`: `Codex does not support ModelConfig provider "Gemini"` (Claude tương tự) |
| ModelConfig có `defaultHeaders`, `tls` hoặc `tokenPassthrough` | `codex`, `claude` | `Claude does not support ModelConfig defaultHeaders, TLS, or tokenPassthrough yet` |
| Chọn một phần tool của MCP server | `claude` | **vẫn Ready**, nhưng agent thấy **mọi** tool của server; `warnings`: `Claude RemoteMCPServer "kagent-tool-server" does not support partial tool selection: selected [k8s_get_resources], discovered […]` |
| RemoteMCPServer giao thức `SSE` | `codex` | `Codex RemoteMCPServer "lab31-sse" requires Streamable HTTP` |
| Một server gắn bằng hai binding | `codex`, `claude` | bị từ chối: `Codex MCP servers … map to the same native name "kagent-tool-server"` (docs ghi câu khác) |
| Subagent có tool riêng / khác provider | `codex`, `claude` | `Claude local agent "looker" cannot contain MCP or nested agent tools yet` |
| Structured output | `codex`, `claude`, `byo` | `Harness runtime "claude" does not support structured output` |
| Cùng các cấu hình trên | `kagent` | Ready, không warning (đối chứng) |

Thêm hai điều:

- `claude` + ModelConfig Anthropic với key **giả** biên dịch được; policy egress có `api.anthropic.com -> x-api-key <- ate-secret://…/ANTHROPIC_API_KEY`; lượt hỏi báo `Invalid API key` — nghĩa là request đã tới tận Anthropic, credential vẫn do gateway chèn (✅ lab 31).
- `codex` qua endpoint tương thích OpenAI của Gemini (có `apiFormat: responses`) biên dịch được nhưng chạy lỗi `404 … /v1beta/openai/responses` vì Gemini không có API Responses; Codex tự thử lại 6 lần cho một lượt lỗi (✅ lab 11).

Với `claude`, muốn giấu bớt tool thì phải thu hẹp **ở server** (một RemoteMCPServer riêng chỉ phục vụ đúng các tool cần, hoặc đặt server sau agentgateway), vì chọn tool trong binding không có tác dụng.

**Kiểm chứng:** docs [`agents/agent-harness#tool-and-skill-support`](../upstream/1.0.1/docs/agents/agent-harness.md#tool-and-skill-support), [`#model-provider-support`](../upstream/1.0.1/docs/agents/agent-harness.md#model-provider-support) · lab [31](../labs/31-harness-claude-codex/) bước B–D, [11](../labs/11-modelconfig/) bước E.

---

<a id="byo"></a>

## 3. `byo`: mang agent của bạn vào

### Chia việc hai bên

```mermaid
flowchart LR
    subgraph IMG["Image của bạn"]
        I1["dịch vụ A2A gRPC ở 127.0.0.1:80<br>lf.a2a.v1.A2AService"]
        I2["GET /readyz ở cổng 8081"]
        I3["tự quyết: gọi model nào, tool nào,<br>giữ trạng thái hội thoại ở /data"]
    end
    subgraph KA["kagent + Substrate"]
        K1["biên dịch revision từ Harness + AgentTemplate"]
        K2["chạy Actor trong sandbox, cho ngủ giữa các lượt"]
        K3["định tuyến A2A tới Actor"]
        K4["bootstrap bundle: /config/config.json<br>/config/agent-card.json"]
        K5["egress gateway chèn credential"]
    end
    K3 --> I1
    K2 --> I2
    K4 --> I3
```

### Hợp đồng A2A

| Yêu cầu | Kiểm lúc nào | Chi tiết |
|---|---|---|
| Harness đặt `spec.workload.command` | lúc apply | thiếu → `BYO harnesses must specify workload.command` (✅ lab 32) |
| Harness đặt `spec.workload.image`, pin digest | lúc apply | thiếu → `BYO harnesses must specify workload.image`; chỉ có tag → sai pattern (✅ lab 32) |
| Container phục vụ **gRPC ở cổng 80** | khi có người gọi | agent card cố định một interface `http://127.0.0.1:80` gRPC, không đổi được |
| Container trả lời `GET /readyz` ở cổng **8081** | khi Actor khởi động | Substrate dò cổng này (timeout 30 s) để biết Actor sẵn sàng |
| A2A nói **gRPC**, không phải JSON-RPC | khi có người gọi | image chỉ có JSON-RPC thì không bao giờ được gọi tới |

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: Harness
metadata:
  name: lab32-rieng
  namespace: kagent
spec:
  byo: {}
  workload:
    image: ttl.sh/kagent-lab32/byo@sha256:<digest>   # image của bạn, pin digest
    command: ["/app"]                                # bắt buộc với byo
  substrate:
    workerPoolRef:
      name: kagent-default
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/
```

### Hai kiểu agent BYO

kagent phân giải AgentTemplate cho `byo` y như cho `kagent`, rồi đặt kết quả vào **bootstrap bundle** của revision. Lúc khởi động, helper của kagent tải bundle về và ghi ra `/config/config.json` (cấu hình agent) và `/config/agent-card.json`. Image tự chọn có đọc hay không:

- **Agent "mờ"** — bỏ qua cấu hình. AgentTemplate chỉ để đặt danh tính và mô tả; mọi field đều tuỳ chọn, kể cả `modelConfig` (✅ lab 32: Agent mờ đủ mọi condition `True` mà không có `modelConfig`).
- **Agent có cấu hình** — đọc `config.json` và tự áp prompt, ModelConfig, tool, skill, plugin. Sửa AgentTemplate đổi được hành vi mà **không phải build lại image**.

### Agent Go của lab 32

Lab 32 viết một agent Go bằng helper của kagent: mỗi lượt trả lời chuỗi người dùng gửi, những gì nó đọc được từ `/config/config.json`, và số lượt đếm bằng **hai cách** — một biến trong RAM và một file trong `/data`:

```go
// Cổng A2A lấy từ cấu hình runtime, mặc định 80 — đổi cổng chỉ để thử lỗi
Port: cmp.Or(os.Getenv("LAB32_PORT"), fmt.Sprint(cmp.Or(runtime.GetPort(), 80))),
compiled, err := config.LoadAgentConfig("/config/config.json")   // cấu hình AgentTemplate đã biên dịch
path := "/data/lab32-" + contextID                                 // đếm lượt trên volume bền
```

Kết quả (✅ lab 32):

| Kiểm | Thấy |
|---|---|
| Chạy image ngoài Substrate | helper lỗi `decode bootstrap descriptor: unexpected end of JSON input` — image cần bundle của kagent |
| Đọc cấu hình | đọc được `description`, `instruction` (prompt), `model`, số HTTP tool — nhưng `name` **rỗng** |
| Đếm lượt | `luot_data` tăng 1 → 2 → 3, `luot_ram` **luôn 1** — snapshot chỉ giữ `/data`, tiến trình khởi động lại mỗi lượt |
| Sửa AgentTemplate | Session cũ giữ prompt cũ, Session mới có prompt mới, không build lại image |
| Agent card | `extensions: null` — không khai HITL hay extension nào |
| Structured output | `Harness runtime "byo" does not support structured output` |

> **Docs nói khác:** trang BYO viết "Substrate snapshot toàn bộ Actor, image giữ trạng thái trong RAM vẫn còn sau khi ngủ", trong khi cùng trang (và trang suspend-and-resume) nói chỉ `/data` được giữ. Thực tế chỉ `/data` (✅ lab 32) — image phải ghi mọi trạng thái cần giữ vào `/data`.

### Bẫy: sai cổng vẫn trông khoẻ

```mermaid
sequenceDiagram
    participant S as Substrate
    participant I as Image (A2A ở cổng 8080 thay vì 80)
    participant U as Người gọi
    S->>I: GET /readyz cổng 8081
    I-->>S: 200 OK
    Note over S: Actor READY, Agent Ready=True
    U->>S: tin nhắn
    S->>I: gRPC tới 127.0.0.1:80 — không ai nghe
    Note over U: chờ 30 s
    S-->>U: input was not accepted, retry after the session becomes available
```

Probe sẵn sàng ở cổng 8081 thành công dù dịch vụ A2A ở cổng 80 có chạy hay không, nên sai cổng chỉ lộ ra ở lượt hỏi đầu tiên. Lab 32 đổi cổng sang 8080 (biến `LAB32_PORT`): Agent `Ready=True`, lượt hỏi lỗi sau 30 s `input was not accepted; retry after the session becomes available` — không nhắc gì tới cổng (✅ lab 32). Đây cũng là câu lỗi khi pool không có Worker ([chương 07](07-runtime.md)).

> **Docs nói khác:** docs tả lỗi sai cổng là `Connect: tunnel failed`; câu thật như trên (✅ lab 32).

### Giới hạn khác

- **Adapter có sẵn không đạt hợp đồng:** `kagent-langgraph`, `kagent-crewai`, `kagent-openai` dựng ứng dụng FastAPI với A2A JSON-RPC, không có gRPC — chạy LangGraph, CrewAI hay OpenAI Agents SDK dưới `byo` nghĩa là tự viết server A2A gRPC (📄, chưa thử).
- **Skill chỉ tải khi image đọc:** helper Go đọc mô tả skill, helper Python chưa đọc (📄).
- **Không có memory dài hạn:** memory chỉ có ở `spec.kagent.memory`; `byo` không có thiết lập tương đương (📄).
- Collector OpenTelemetry được tự cấp egress cho mọi harness kể cả `byo`; nhưng backend telemetry riêng mà image tự gửi tới thì không có đường ra, phải cấp bằng EgressPolicy (📄).

**Kiểm chứng:** docs [`agents/bring-your-own-agent`](../upstream/1.0.1/docs/agents/bring-your-own-agent.md) (mục *The A2A contract*, *Compare BYO and declarative agents*, *Known limitations*), [`examples/a2a-byo`](../upstream/1.0.1/docs/examples/a2a-byo.md) · lab [32](../labs/32-byo-agent/) bước A–F · mã nguồn [`labs/32-byo-agent/src/lab32/main.go`](../labs/32-byo-agent/src/lab32/main.go).

---

<a id="chon"></a>

## 4. Chọn harness nào

```mermaid
flowchart TB
    Q1{"Đã có agent viết bằng<br>framework khác?"}
    Q1 -->|"có"| Q2{"Nó nói A2A gRPC<br>(hoặc viết lại được bằng helper Go)?"}
    Q2 -->|"có"| BYO["byo"]
    Q2 -->|"không — chỉ JSON-RPC"| W["phải tự viết lớp A2A gRPC<br>(adapter có sẵn không đạt)"]
    Q1 -->|"không"| Q3{"Muốn đúng Claude Code / Codex?"}
    Q3 -->|"có, có key Anthropic/OpenAI"| CC["claude / codex<br>chấp nhận bớt tính năng"]
    Q3 -->|"không"| K["kagent — nhiều tính năng nhất,<br>dùng được Gemini"]
```

---

## Tóm tắt

- Bốn harness: `kagent` (đủ tính năng), `codex` (OpenAI/Bedrock), `claude` (Anthropic/Bedrock), `byo` (image của bạn qua A2A gRPC). kagent lo phần còn lại như nhau.
- `claude`/`codex` từ chối Gemini, `defaultHeaders`/`tls`/`tokenPassthrough`, subagent có tool riêng, structured output; `claude` gắn **cả** server dù chỉ chọn một phần tool; `codex` chỉ nhận MCP `STREAMABLE_HTTP`.
- `byo`: Harness bắt buộc `command` + image pin digest; image phục vụ gRPC ở cổng 80 và `/readyz` ở 8081; đọc cấu hình từ `/config/config.json` nếu muốn.
- Chỉ `/data` sống qua các lượt (RAM mất) — trái với một câu trong docs BYO. Sai cổng vẫn `Ready`, lỗi chỉ lộ ở lượt đầu với câu chung chung.
- Adapter LangGraph/CrewAI/OpenAI không đạt hợp đồng; `byo` không có memory, không structured output.

**Đọc tiếp:** [chương 10](10-bao-mat.md) — Bảo mật.
