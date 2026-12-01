# 09 — Harness khác: `claude`, `codex` và `byo`

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Homelab chỉ có key Gemini: `claude`/`codex` mới kiểm được các ràng buộc lúc biên dịch (lab 31); `byo` chạy thật bằng một agent Go tự viết (lab 32).

**Đọc xong chương này bạn trả lời được**

1. Bốn harness khác nhau ở đâu và chọn cái nào.
2. `claude` và `codex` bớt đi những tính năng gì so với `kagent`, lỗi báo ra sao.
3. Mang một agent viết bằng framework khác vào kagent bằng `byo`: quy ước A2A, image, cách đọc cấu hình.
4. Những bẫy của `byo`: sai cổng vẫn `Ready`, chỉ `/data` sống qua các lượt, adapter Python có sẵn không đạt.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md#harness) (Harness), [chương 04](04-model-va-provider.md#provider-harness) (provider theo harness), [nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md#a2a) (A2A), [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#goi-qua-mang) (cổng, gRPC).

---

<a id="bon-harness"></a>

## 1. Bốn harness

> **Nói đơn giản.** **Harness** quyết định **ai thực sự làm việc** trong sandbox. `kagent`: nhân viên do chính công ty đào tạo — làm theo AgentTemplate, dùng được mọi tính năng. `codex` và `claude`: thuê **nhân viên của hãng khác** (Codex của OpenAI, Claude Code của Anthropic) — họ có cách làm riêng nên chỉ nhận một phần AgentTemplate. `byo` (bring your own — "mang người của bạn"): bạn tự đưa agent của mình vào, chỉ cần nó nói đúng **A2A** (ngôn ngữ chung giữa các agent) ở đúng cổng.

| Harness | Thứ chạy agent | Hợp khi |
|---|---|---|
| `kagent` | harness viết bằng Go có sẵn của kagent, dựng vòng lặp từ cấu hình | muốn định nghĩa agent bằng system prompt, tool, skill, plugin — nhiều tính năng nhất |
| `codex` | Codex | muốn Codex làm việc, model là OpenAI hoặc Bedrock `gpt-*` |
| `claude` | Claude Code | muốn Claude Code làm việc, model là Anthropic hoặc Bedrock |
| `byo` | image của bạn, nói quy ước A2A của kagent | đã có agent viết bằng framework khác, muốn chạy nó trong kagent |

```mermaid
flowchart TB
    T["Một AgentTemplate<br>model, system prompt, tool, skill"] --> C{"Harness của Agent"}
    C -->|"kagent"| K["mọi tính năng"]
    C -->|"byo"| B["mọi tính năng trừ structured output<br>image tự quyết dùng gì"]
    C -->|"codex"| X["chỉ OpenAI/Bedrock<br>bớt tool, subagent, structured output"]
    C -->|"claude"| L["chỉ Anthropic/Bedrock<br>bớt chọn tool, subagent, structured output"]
```

Dù harness nào, kagent vẫn làm phần của nó như nhau: biên dịch revision, chạy Actor trong sandbox, cho suspend giữa các lượt, chèn credential ở egress gateway, chuyển tin nhắn A2A. Chỉ thứ chạy vòng lặp agent là khác. Giao diện web chỉ cho đính kèm file với harness `kagent`.

Ba Harness `kagent-default`, `codex-default`, `claude-default` có sẵn khi bật `harnesses.enabled`, dùng image đi kèm bản phát hành (`golang-adk`, `codex-harness`, `claude-harness`, ghim digest).

**Bằng chứng:** ✅ lab 10 — ba Harness có sẵn khi bật `harnesses.enabled`. 📄 — bảng bốn harness, đính kèm file chỉ với `kagent`; digest image theo [`upstream/1.0.1/NGUON.md`](../upstream/1.0.1/NGUON.md).

**Kiểm chứng:** docs [`agents/agent-harness#choose-a-harness`](../upstream/1.0.1/docs/agents/agent-harness.md#choose-a-harness) · lab [10](../labs/10-cai-dat-helm-vs-cli/).

---

<a id="claude-codex"></a>

## 2. `claude` và `codex`: ràng buộc lúc biên dịch

> **Nói đơn giản.** Codex và Claude Code có **vòng lặp làm việc của riêng chúng**, nên không hiểu hết AgentTemplate của kagent. Khi bạn đòi thứ chúng không làm được, kagent **từ chối ngay lúc biên dịch** và nói lý do — trừ một trường hợp nguy hiểm: Claude Code **lờ đi** việc bạn chỉ chọn vài tool, và nhận **cả tool server**.

```mermaid
flowchart LR
    A["Agent trên harness claude/codex"] --> M{"ModelConfig:<br>provider hợp lệ?<br>không defaultHeaders/tls/tokenPassthrough?"}
    M -->|"không"| F1["Compatible=False<br>UnsupportedConfiguration"]
    M -->|"có"| T{"Tool, subagent,<br>structured output hợp lệ?"}
    T -->|"không"| F2["Compatible=False"]
    T -->|"claude chọn một phần tool"| W["Ready + cảnh báo:<br>gắn cả server"]
    T -->|"có"| OK["Ready"]
```

Agent đòi thứ harness không làm được thì **không chạy**: `Compatible=False` kèm lý do, hoặc chạy nhưng có `status.warnings` (cảnh báo). Mọi dòng dưới đây đã thấy trên homelab với thông báo thật:

| Cấu hình | Harness | Kết quả |
|---|---|---|
| ModelConfig Gemini | `codex`, `claude` | `Compatible=False [UnsupportedConfiguration]`: `Codex does not support ModelConfig provider "Gemini"` (Claude tương tự) |
| ModelConfig có `defaultHeaders`, `tls` hoặc `tokenPassthrough` | `codex`, `claude` | `Claude does not support ModelConfig defaultHeaders, TLS, or tokenPassthrough yet` |
| Chọn một phần tool của MCP server | `claude` | **vẫn Ready**, nhưng agent thấy **mọi** tool của server; `warnings`: `Claude RemoteMCPServer "kagent-tool-server" does not support partial tool selection: selected [k8s_get_resources], discovered […]` |
| RemoteMCPServer kiểu `SSE` | `codex` | `Codex RemoteMCPServer "lab31-sse" requires Streamable HTTP` |
| Một server gắn bằng hai binding | `codex`, `claude` | bị từ chối: `Codex MCP servers … map to the same native name "kagent-tool-server"` (docs ghi câu khác) |
| Subagent có tool riêng / khác provider | `codex`, `claude` | `Claude local agent "looker" cannot contain MCP or nested agent tools yet` |
| Structured output | `codex`, `claude`, `byo` | `Harness runtime "claude" does not support structured output` |
| Cùng các cấu hình trên | `kagent` | Ready, không cảnh báo (đối chứng) |

Thêm hai điều:

- `claude` + ModelConfig Anthropic với key **giả** biên dịch được; egress policy có `api.anthropic.com -> x-api-key <- ate-secret://…/ANTHROPIC_API_KEY`; lượt hỏi báo `Invalid API key` — nghĩa là yêu cầu đã tới tận Anthropic, credential vẫn do egress gateway chèn.
- `codex` qua cổng tương thích OpenAI của Gemini (có `apiFormat: responses`) biên dịch được nhưng chạy lỗi `404 … /v1beta/openai/responses` vì Gemini không có chức năng Responses; Codex tự thử lại 6 lần cho một lượt lỗi.

Với `claude`, muốn giấu bớt tool thì phải thu hẹp **ở server** (một RemoteMCPServer riêng chỉ phục vụ đúng các tool cần, hoặc đặt server sau agentgateway), vì chọn tool trong binding không có tác dụng.

**Bằng chứng:** ✅ lab 31 — mọi dòng của bảng và trường hợp key giả `Invalid API key`; ✅ lab 11 — `codex` qua cổng OpenAI của Gemini lỗi 404, thử lại 6 lần.

**Kiểm chứng:** docs [`agents/agent-harness#tool-and-skill-support`](../upstream/1.0.1/docs/agents/agent-harness.md#tool-and-skill-support), [`#model-provider-support`](../upstream/1.0.1/docs/agents/agent-harness.md#model-provider-support) · lab [31](../labs/31-harness-claude-codex/) bước B–D, [11](../labs/11-modelconfig/) bước E.

---

<a id="byo"></a>

## 3. `byo`: mang agent của bạn vào

> **Nói đơn giản.** Bạn đã có một agent tự viết (bằng LangGraph, CrewAI, Go…) và muốn nó được hưởng sandbox, suspend/resume và cách giữ credential của kagent. Chỉ cần đóng gói nó thành image và giữ đúng **ba quy ước**: nghe tin nhắn A2A kiểu **gRPC** ở **cổng 80**, trả lời câu hỏi "sẵn sàng chưa?" ở **cổng 8081**, và **lưu mọi thứ cần nhớ vào `/data`**. Lúc khởi động, kagent đưa cho nó một **bootstrap bundle** (hình dung: hồ sơ nhận việc — file cấu hình) — đọc hay không là tuỳ nó.

### Chia việc hai bên

```mermaid
flowchart LR
    subgraph IMG["Image của bạn"]
        I1["dịch vụ A2A gRPC ở 127.0.0.1:80<br>lf.a2a.v1.A2AService"]
        I2["GET /readyz ở cổng 8081"]
        I3["tự quyết: gọi model nào, tool nào,<br>giữ trạng thái Session ở /data"]
    end
    subgraph KA["kagent + Agent Substrate"]
        K1["biên dịch revision từ Harness + AgentTemplate"]
        K2["chạy Actor trong sandbox, cho suspend giữa các lượt"]
        K3["chuyển tin nhắn A2A tới Actor"]
        K4["bootstrap bundle:<br>/config/config.json, /config/agent-card.json"]
        K5["egress gateway chèn credential"]
    end
    K3 --> I1
    K2 --> I2
    K4 --> I3
```

### Quy ước A2A

A2A có hai cách "nói": **gRPC** (gọn, nhanh, dùng giữa chương trình với nhau) và **JSON-RPC** (gửi JSON qua HTTP). kagent chỉ dùng gRPC để nói với agent `byo`.

| Yêu cầu | Kiểm lúc nào | Chi tiết |
|---|---|---|
| Harness đặt `spec.workload.command` | lúc apply | thiếu → `BYO harnesses must specify workload.command` |
| Harness đặt `spec.workload.image`, ghim digest | lúc apply | thiếu → `BYO harnesses must specify workload.image`; chỉ có tag → sai định dạng |
| Container phục vụ **gRPC ở cổng 80** | khi có người gọi | agent card cố định một địa chỉ `http://127.0.0.1:80` gRPC, không đổi được |
| Container trả lời `GET /readyz` ở cổng **8081** | khi Actor khởi động | Agent Substrate hỏi cổng này (chờ tối đa 30 s) để biết Actor sẵn sàng |
| A2A nói **gRPC**, không phải JSON-RPC | khi có người gọi | image chỉ có JSON-RPC thì không bao giờ được gọi tới |

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: Harness
metadata:
  name: lab32-rieng
  namespace: kagent
spec:
  byo: {}                                            # harness: mang image của bạn
  workload:
    image: ttl.sh/kagent-lab32/byo@sha256:<digest>   # image của bạn, ghim digest
    command: ["/app"]                                # bắt buộc với byo
  substrate:
    workerPoolRef:
      name: kagent-default
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/
```

### Hai kiểu agent BYO

kagent phân giải AgentTemplate cho `byo` y như cho `kagent`, rồi đặt kết quả vào **bootstrap bundle** của revision. Lúc khởi động, helper của kagent tải bundle về và ghi ra `/config/config.json` (cấu hình agent) và `/config/agent-card.json`. Image tự chọn có đọc hay không:

- **Agent "mờ"** — bỏ qua cấu hình. AgentTemplate chỉ để đặt danh tính và mô tả; mọi field đều tuỳ chọn, kể cả `modelConfig`.
- **Agent có cấu hình** — đọc `config.json` và tự áp system prompt, ModelConfig, tool, skill, plugin. Sửa AgentTemplate đổi được hành vi mà **không phải build lại image**.

### Agent Go của lab 32

Lab 32 viết một agent Go bằng helper của kagent: mỗi lượt trả lời chuỗi người dùng gửi, những gì nó đọc được từ `/config/config.json`, và số lượt đếm bằng **hai cách** — một biến trong RAM và một file trong `/data`:

```go
// Cổng A2A lấy từ cấu hình runtime, mặc định 80 — đổi cổng chỉ để thử lỗi
Port: cmp.Or(os.Getenv("LAB32_PORT"), fmt.Sprint(cmp.Or(runtime.GetPort(), 80))),
compiled, err := config.LoadAgentConfig("/config/config.json")   // cấu hình AgentTemplate đã biên dịch
path := "/data/lab32-" + contextID                                 // đếm lượt trên ổ bền
```

Kết quả:

| Kiểm | Thấy |
|---|---|
| Chạy image ngoài Agent Substrate | helper lỗi `decode bootstrap descriptor: unexpected end of JSON input` — image cần bootstrap bundle của kagent |
| Đọc cấu hình | đọc được `description`, `instruction` (system prompt), `model`, số HTTP tool — nhưng `name` **rỗng** |
| Đếm lượt | `luot_data` tăng 1 → 2 → 3, `luot_ram` **luôn 1** — snapshot chỉ giữ `/data`, chương trình khởi động lại mỗi lượt |
| Sửa AgentTemplate | Session cũ giữ system prompt cũ, Session mới có system prompt mới, không build lại image |
| Agent card | `extensions: null` — không khai HITL hay extension nào |
| Structured output | `Harness runtime "byo" does not support structured output` |

> **Docs nói khác:** trang BYO viết "Substrate chụp toàn bộ Actor, image giữ trạng thái trong RAM vẫn còn sau khi suspend", trong khi cùng trang (và trang suspend-and-resume) nói chỉ `/data` được giữ. Thực tế chỉ `/data` — image phải ghi mọi trạng thái cần giữ vào `/data`.

### Bẫy: sai cổng vẫn trông khoẻ

> **Nói đơn giản.** Câu hỏi "sẵn sàng chưa?" (readiness probe) được hỏi ở **cổng 8081**, còn tin nhắn thật đi vào **cổng 80**. Nếu agent của bạn nghe nhầm cổng (ví dụ 8080), cổng 8081 vẫn trả lời "sẵn sàng" — mọi thứ trông khoẻ cho tới tin nhắn đầu tiên.

```mermaid
sequenceDiagram
    participant S as Agent Substrate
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

Lab 32 đổi cổng sang 8080 (biến `LAB32_PORT`): Agent `Ready=True`, lượt hỏi lỗi sau 30 s `input was not accepted; retry after the session becomes available` — không nhắc gì tới cổng. Đây cũng là câu lỗi khi WorkerPool không có Worker nào ([chương 07](07-runtime.md#worker)).

> **Docs nói khác:** docs tả lỗi sai cổng là `Connect: tunnel failed`; câu thật như trên.

### Giới hạn khác

- **Adapter có sẵn không đạt quy ước:** `kagent-langgraph`, `kagent-crewai`, `kagent-openai` dựng ứng dụng FastAPI (framework web của Python) với A2A JSON-RPC, không có gRPC — chạy LangGraph, CrewAI hay OpenAI Agents SDK dưới `byo` nghĩa là tự viết server A2A gRPC.
- **Skill chỉ tải khi image đọc:** helper Go đọc mô tả skill, helper Python chưa đọc.
- **Không có memory dài hạn:** memory chỉ có ở `spec.kagent.memory`; `byo` không có thiết lập tương đương.
- Collector OpenTelemetry (nơi thu số liệu giám sát) được tự cấp egress cho mọi harness kể cả `byo`; nhưng backend telemetry riêng mà image tự gửi tới thì không có đường ra, phải cấp bằng EgressPolicy.

**Bằng chứng:** ✅ lab 32 — thiếu `command`/`image` bị từ chối; agent mờ đủ mọi condition `True` mà không có `modelConfig`; bảng kết quả (đọc cấu hình, `name` rỗng, `luot_data`/`luot_ram`, đổi system prompt không build lại, `extensions: null`, không hỗ trợ structured output); chỉ `/data` sống qua lượt; sai cổng vẫn `Ready`, lỗi sau 30 s. 📄 — adapter Python dùng JSON-RPC (chưa thử), skill với helper Python, không có memory, egress cho OpenTelemetry.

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
- `byo`: Harness bắt buộc `command` + image ghim digest; image phục vụ gRPC ở cổng 80 và `/readyz` ở 8081; đọc cấu hình từ `/config/config.json` nếu muốn.
- Chỉ `/data` sống qua các lượt (RAM mất) — trái với một câu trong docs BYO. Sai cổng vẫn `Ready`, lỗi chỉ lộ ở lượt đầu với câu chung chung.
- Adapter LangGraph/CrewAI/OpenAI không đạt quy ước; `byo` không có memory, không có structured output.

**Đọc tiếp:** [chương 10 — Bảo mật](10-bao-mat.md).
