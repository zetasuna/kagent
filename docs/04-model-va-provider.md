# 04 — Model và provider

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Homelab chỉ có key Gemini (gói miễn phí), nên mọi số đo về model là của Gemini.

**Đọc xong chương này bạn trả lời được**

1. ModelConfig là gì và agent dùng nó thế nào.
2. Vì sao API key không bao giờ vào tay agent, và key đi đường nào để tới provider.
3. Ba cách chứng minh danh tính với model — key trong Secret, token của người gọi, token của Actor — dùng cái nào khi nào.
4. Harness nào dùng được provider nào, vì sao Gemini chỉ chạy trên `kagent` và `byo`.
5. Dùng Gemini thực tế gặp gì: hạn mức, lỗi 429/503, model treo, đổi model ra sao.
6. ModelProviderConfig ở bản 1.0.1 dùng được chưa.

**Cần đọc trước:** [nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md) (model, provider, API key, quota), [chương 01](01-khai-niem-cot-loi.md) (AgentTemplate, revision), mục mạng của [chương 02](02-kien-truc.md#mang).

---

<a id="modelconfig"></a>

## 1. ModelConfig — tờ thông tin "dùng model nào"

> **Nói đơn giản.** Mỗi provider (Google, Anthropic, OpenAI…) có địa chỉ, cách trình credential và tuỳ chọn riêng. Nếu mỗi AgentTemplate tự ghi những thứ đó, đổi credential hay đổi model sẽ phải sửa hàng loạt. **ModelConfig** là **một tờ thông tin dùng chung** ghi "dùng model nào, của provider nào, credential nằm ở Secret nào"; AgentTemplate chỉ cần gọi tên tờ này.

```mermaid
flowchart LR
    T1["AgentTemplate hoi-dap"] -->|"spec.modelConfig.name"| MC["ModelConfig<br>default-model-config<br>Gemini, gemini-3.1-flash-lite"]
    T2["AgentTemplate bao-cao"] -->|"spec.modelConfig.name"| MC
    MC -->|"apiKeySecret + apiKeySecretKey"| S[("Secret kagent-gemini<br>key GOOGLE_API_KEY")]
```

### Cụ thể hơn

| Field | Ý nghĩa |
|---|---|
| `provider` | provider: `OpenAI` (mặc định), `Anthropic`, `AzureOpenAI`, `Ollama`, `Gemini`, `GeminiVertexAI`, `AnthropicVertexAI`, `Bedrock`, `SAPAICore`, `Foundry`, `Mistral` |
| `model` | tên model đúng như provider viết |
| `stream` | trả lời dạng "chảy dần từng chữ" (stream) hay một lần; mặc định `true` |
| khối riêng của provider | tên trùng provider (`gemini`, `openAI`, `bedrock`…), chứa tuỳ chọn riêng; để `{}` cũng được |
| `apiKeySecret`, `apiKeySecretKey` | Secret (cùng namespace) và key trong Secret chứa API key |
| `tokenPassthrough` hoặc `actorJwt` | hai cách chứng minh danh tính thay cho Secret (mục 3); một ModelConfig chỉ chọn **một** trong ba cách |

### Ví dụ: ModelConfig mặc định của bản cài

Bản cài tự tạo `default-model-config` từ giá trị Helm `providers.default`. Trên homelab nó như sau:

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig                    # loại resource: tờ thông tin model
metadata:
  name: default-model-config
  namespace: kagent
spec:
  provider: Gemini                   # provider
  model: gemini-3.1-flash-lite       # từ 30/11; mặc định của chart là gemini-3.5-flash-lite
  apiKeySecret: kagent-gemini        # Secret do script của repo tạo từ file .env
  apiKeySecretKey: GOOGLE_API_KEY    # key trong Secret
  stream: true
```

Phần trạng thái của ModelConfig có hai condition — `Accepted` (đã nhận cấu hình) và `ResolvedRefs` (`All referenced secrets and config maps resolved` — mọi Secret và ConfigMap được gọi đều có) — cùng `secretHash`, digest (dấu vân tay) của Secret để biết nội dung Secret có đổi hay không.

Chart chỉ tự tạo Secret khi bạn ghi `apiKey` vào giá trị Helm — nghĩa là credential nằm luôn trong Helm release. Script của repo không làm vậy: nó tự tạo Secret `kagent-gemini` từ file `.env` và tự khởi động lại egress gateway khi credential đổi.

**Bằng chứng:** ✅ homelab — ModelConfig mặc định, hai condition và `secretHash` đọc từ cluster; ✅ lab 10 — script tự tạo Secret và khởi động lại egress gateway khi key đổi; ✅ lab 11 bước A.

**Kiểm chứng:** docs [`setup/model-providers/about-model-providers#how-a-modelconfig-reaches-an-agent`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#how-a-modelconfig-reaches-an-agent), [`setup/model-providers/gemini`](../upstream/1.0.1/docs/setup/model-providers/gemini.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [11](../labs/11-modelconfig/).

---

<a id="credential"></a>

## 2. Credential đi đường nào: không bao giờ vào tay agent

> **Nói đơn giản.** Agent chỉ được phát một **placeholder** (hình dung: chìa giả — một chuỗi chữ vô nghĩa). Khi agent gửi yêu cầu tới Gemini, yêu cầu phải đi qua **egress gateway** (phòng bảo vệ cổng ra); egress gateway đọc **Secret** (két sắt), lấy **API key thật** và thay vào ngay lúc đó. Agent không bao giờ thấy key thật — nên dù agent bị kẻ xấu dụ dỗ (prompt injection), nó cũng không có key để đưa ra ngoài.

```mermaid
sequenceDiagram
    autonumber
    participant C as kagent-controller
    participant A as Actor của agent
    participant E as atenet-egress (egress gateway)
    participant P as k8s-credential-provider (đọc Secret)
    participant G as API Gemini
    C->>C: biên dịch revision, chỉ ghi TÊN Secret và key, gắn với đích generativelanguage.googleapis.com:443
    C->>A: dựng Actor với GOOGLE_API_KEY = kagent-credential-injected (placeholder)
    A->>E: gọi model, header x-goog-api-key = placeholder
    E->>P: lấy key GOOGLE_API_KEY của Secret kagent/kagent-gemini
    P-->>E: key thật
    E->>G: yêu cầu đã thay bằng key thật
    G-->>A: câu trả lời
```

1. Khi biên dịch, controller **không đọc key**. Nó chỉ ghi vào revision: "đích này dùng key `GOOGLE_API_KEY` trong Secret này".
2. Actor của agent có biến `GOOGLE_API_KEY` mang **placeholder** `kagent-credential-injected` — chương trình nào đòi phải có key thì vẫn chạy, nhưng placeholder không mở được gì.
3. Agent gọi model như bình thường, gửi placeholder trong một header.
4. Egress gateway nhận yêu cầu (đã giải mã HTTPS — [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#tls)), nhờ `k8s-credential-provider` đọc Secret.
5. Egress gateway **thay** placeholder bằng key thật rồi gửi tiếp tới provider.

Mỗi provider nhận key ở một header khác nhau; egress gateway tự biết:

| Credential của | Header |
|---|---|
| OpenAI | `authorization: Bearer <key>` |
| Anthropic, Foundry dạng Anthropic | `x-api-key: <key>` |
| AzureOpenAI, Foundry dạng OpenAI | `api-key: <key>` |
| Gemini | `x-goog-api-key: <key>` |
| Bedrock (bearer token), Ollama Cloud, Mistral | `authorization: Bearer <token>` |

### Đổi credential

Revision chỉ ghi **tên** Secret, nên đổi key **không** sinh revision mới và không phải tạo lại Session: cập nhật Secret là xong. Egress gateway nhớ key đã lấy một lúc, nên key mới tới các Session đang chạy sau một khoảng ngắn; muốn chắc thì khởi động lại egress gateway `atenet-egress`: `kubectl -n ate-system rollout restart deploy/atenet-egress` — script của repo làm đúng bước này khi key đổi.

Nếu Secret do Helm tạo (ghi `providers.<provider>.apiKey` trong values) thì phải đổi key qua Helm: sửa Secret bằng tay sẽ bị lần `helm upgrade` sau ghi đè (Helm 3) hoặc báo xung đột quyền sở hữu field (Helm 4).

### Những loại credential không chèn hộ được

Egress gateway chỉ chèn được **một chuỗi cố định** vào header. Loại credential phải **ký tại chỗ**, phải **đổi lấy token** trước, hay phải là **file** đặt trong sandbox thì không chèn hộ được — kagent từ chối cấu hình thay vì đưa key vào Actor; Agent báo `Compatible=False`:

| Cấu hình | Vì sao không được | Dùng thay |
|---|---|---|
| Bedrock với `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` | khoá IAM phải ký từng yêu cầu tại chỗ | bearer token `AWS_BEARER_TOKEN_BEDROCK` |
| `GeminiVertexAI`, `AnthropicVertexAI` | khoá tài khoản dịch vụ Google phải ký tại chỗ để đổi token, lại còn là file | `Gemini` cho model Gemini; `Anthropic`/`Bedrock` cho Claude |
| `SAPAICore` | phải đổi thông tin đăng nhập lấy token trước mỗi yêu cầu | provider dùng API key |
| CA riêng cho địa chỉ model | phải đặt file trong sandbox | địa chỉ có chứng chỉ do CA công khai cấp |

Thông báo lỗi là `cannot use gateway header injection` hoặc `ModelConfig requires volume mounts unsupported by Substrate ActorTemplate`.

**Bằng chứng:** ✅ lab 11 — kiểm từ ba phía: ActorTemplate chỉ có `GOOGLE_API_KEY=kagent-credential-injected`; policy của Actor ở egress gateway chỉ giữ đường dẫn `ate-secret://k8s.io/default/kagent/kagent-gemini/GOOGLE_API_KEY` (header `x-goog-api-key`), không giữ giá trị; chính agent chạy `printenv` cũng chỉ thấy placeholder. 📄 — bảng header theo provider, cách đổi key, các loại key bị từ chối và thông báo lỗi.

**Kiểm chứng:** docs [`about-model-providers#how-a-credential-reaches-the-provider`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#how-a-credential-reaches-the-provider), [`#credentials-that-kagent-rejects`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#credentials-that-kagent-rejects) · lab [11](../labs/11-modelconfig/) bước B · [chương 11](11-van-hanh.md) (đổi key).

---

<a id="ba-cach-xac-thuc"></a>

## 3. Ba cách chứng minh danh tính với model

> **Nói đơn giản.** Có ba cách để model biết ai đang gọi. **API key trong Secret**: mọi agent dùng chung một key — model không phân biệt được agent nào. **Chuyển token của người gọi**: dùng luôn token đăng nhập của người đang trò chuyện — model biết **người** nào. **JWT của Actor**: egress gateway cấp cho mỗi Actor một JWT riêng — model biết **agent** nào, kể cả khi chạy tự động không có người.

```mermaid
flowchart TB
    Q{"Nơi nhận yêu cầu cần biết<br>ai đang gọi?"}
    Q -->|"không — một key chung là đủ"| K["apiKeySecret<br>key trong Secret, egress gateway gắn"]
    Q -->|"cần biết NGƯỜI dùng"| T["tokenPassthrough: true<br>chuyển token của người gọi A2A"]
    Q -->|"cần biết AGENT nào gọi<br>(cổng LLM nội bộ, chạy tự động)"| J["actorJwt<br>egress gateway gắn token của Actor"]
    T -.-> T2["không dùng được với Gemini, Vertex<br>và harness codex, claude"]
    J -.-> J2["không dùng được với Bedrock, Ollama,<br>Vertex, SAPAICore"]
```

- **`apiKeySecret`** — cách thường dùng: mọi agent dùng ModelConfig này chung một key.
- **`tokenPassthrough: true`** — lấy **token** trong yêu cầu A2A của người gọi gửi thẳng cho provider làm key; egress gateway không chèn gì cho đích đó. Không dùng được với `Gemini`, `GeminiVertexAI`, `AnthropicVertexAI`, cũng như trên harness `codex`, `claude`. Mọi model và MCP server ở cùng địa chỉ cũng phải chuyển token, nếu không Agent báo `Compatible=False` (`… mixes tokenPassthrough with clients that do not use it`).
- **`actorJwt`** — egress gateway cấp một **JWT** mới cho Actor ở mỗi lần gọi; không cần Secret, không có gì phải đổi định kỳ. Hợp với **cổng LLM nội bộ** (một cổng trung gian công ty tự dựng trước các model) muốn biết agent nào đang gọi:

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig
metadata:
  name: llm-gateway
  namespace: kagent
spec:
  provider: OpenAI
  model: gpt-4.1-mini
  openAI:
    baseUrl: https://llm-gateway.example.com/v1   # địa chỉ cổng LLM nội bộ
  actorJwt:
    audiences: [llm-gateway]        # token dành cho ai: 1–16 giá trị; "kagent-runtime" bị cấm
    expirationSeconds: 900          # token sống 300–3600 giây, mặc định 900
```

Bốn quy tắc được kiểm ngay lúc apply — sai là Kubernetes từ chối: `tokenPassthrough` với provider Gemini; khối riêng không khớp `provider`; thiếu `apiKeySecret`; đặt cùng lúc hai kiểu chứng minh. Lưu ý `tokenPassthrough: false` vẫn bị tính là "đã đặt" — field nào không dùng thì bỏ hẳn.

**Bằng chứng:** ✅ lab 11 — bốn quy tắc kiểm lúc apply (CEL); ✅ lab 50 — `actorJwt` với mock LLM đóng vai cổng LLM nội bộ: egress gateway chèn token ES256 (`iss` `https://idp.ate-system.svc`, `sub` `actor/<atespace>/session-<mã>`, sống 900 s) thay cho key; apply bị từ chối khi đặt cùng `apiKeySecret` (`at most one of the fields … may be set`), khi audience là `kagent-runtime` (`the runtime control-plane audience is reserved`) hay `expirationSeconds` dưới 300. 📄 — `tokenPassthrough` (cần người gọi A2A có token của provider).

**Kiểm chứng:** docs [`about-model-providers#forward-the-callers-token`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#forward-the-callers-token), [`#authenticate-as-the-actor`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#authenticate-as-the-actor) · lab [11](../labs/11-modelconfig/) bước C.

---

<a id="provider-harness"></a>

## 4. Harness nào dùng được provider nào

> **Nói đơn giản.** Mỗi **harness** (bộ máy chạy agent) chỉ "nói chuyện" được với một số provider. Harness `kagent` và `byo` nói được với hầu hết; Codex chỉ hợp với OpenAI; Claude Code chỉ hợp với Anthropic. Ghép sai thì agent không chạy và báo lý do.

```mermaid
flowchart LR
    subgraph H["Harness"]
        HK["kagent"]
        HB["byo"]
        HC["codex"]
        HL["claude"]
    end
    subgraph P["Provider"]
        PALL["OpenAI, Anthropic, AzureOpenAI, Gemini,<br>Ollama, Bedrock, Foundry, Mistral"]
        POA["OpenAI (apiFormat: responses), Bedrock"]
        PAN["Anthropic, Bedrock"]
    end
    HK --> PALL
    HB --> PALL
    HC --> POA
    HL --> PAN
```

- `kagent` và `byo` dùng được mọi provider mà egress gateway chèn được key.
- `codex` chỉ nhận `OpenAI` (bắt buộc `openAI.apiFormat: responses`) và `Bedrock` với model `gpt-*`; `claude` chỉ nhận `Anthropic` và `Bedrock`.
- `codex` và `claude` còn từ chối ModelConfig có `defaultHeaders`, `tls` hoặc `tokenPassthrough`.

Gắn ModelConfig Gemini cho Agent chạy `codex` hay `claude` → Agent không chạy, báo `Compatible=False [UnsupportedConfiguration]`, ví dụ `Codex does not support ModelConfig provider "Gemini"`. Codex thiếu `apiFormat` cũng bị chặn; có `apiFormat` mà trỏ Gemini qua cổng tương thích OpenAI thì biên dịch được nhưng chạy lỗi 404 vì Gemini không có chức năng `/responses`. Vì homelab chỉ có key Gemini, các lab chỉ chạy thật được harness `kagent` và `byo`.

**Bằng chứng:** ✅ lab 11, 31 — Gemini trên `codex`/`claude` báo `UnsupportedConfiguration`; ✅ lab 11 — Codex thiếu `apiFormat` bị chặn, có thì lỗi 404 lúc chạy. 📄 — danh sách provider theo harness.

**Kiểm chứng:** docs [`about-model-providers#provider-support-by-harness`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#provider-support-by-harness), [`agents/agent-harness`](../upstream/1.0.1/docs/agents/agent-harness.md) · lab [11](../labs/11-modelconfig/) bước D, [31](../labs/31-harness-claude-codex/) bước B.

---

<a id="gemini"></a>

## 5. Gemini trên thực tế

> **Nói đơn giản.** Dùng Gemini bằng key miễn phí thì gặp ba chuyện: **chọn model** (có model bị ngừng, có model hay quá tải), **hạn mức** (15 lần gọi mỗi phút, 500 lần mỗi ngày cho mỗi model), và **lỗi tạm thời** mà harness `kagent` **không tự thử lại**.

### Cấu hình

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig
metadata:
  name: lab11-flash
  namespace: kagent
spec:
  provider: Gemini
  model: gemini-3.5-flash
  apiKeySecret: kagent-gemini
  apiKeySecretKey: GOOGLE_API_KEY
  gemini: {}                         # tuỳ chọn: baseUrl (đi qua cổng riêng), maxOutputTokens (giới hạn độ dài trả lời)
```

Gemini còn một đường thứ hai: cổng **tương thích OpenAI** của Google, khai bằng `provider: OpenAI` + `baseUrl` — chạy được trên harness `kagent`:

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig
metadata:
  name: lab11-gemini-qua-openai
  namespace: kagent
spec:
  provider: OpenAI
  model: gemini-3.5-flash-lite
  apiKeySecret: kagent-gemini
  apiKeySecretKey: GOOGLE_API_KEY
  openAI:
    baseUrl: https://generativelanguage.googleapis.com/v1beta/openai
```

### Chọn model: chuyện thật trên homelab

| Model | Thấy gì |
|---|---|
| `gemini-2.5-flash` | lỗi 404 với project mới (11/2026) — không còn cấp |
| `gemini-3.8-flash`, `gemini-3.7-flash` | lỗi 503 "high demand" (quá tải), có lúc treo 300 giây rồi `context deadline exceeded`; gọi thẳng API cũng quá 40 giây cả 3/3 lần |
| `gemini-3.5-flash` | ngày 29/11: 3/3 lần dưới 2 giây — dùng cho ModelConfig viết tay của lab 11; ngày 30/11 cũng có lúc quá tải (503, một yêu cầu bị giữ 86–144 giây) |
| `gemini-3.5-flash-lite` | mặc định của chart; dùng cho lab 10–24 tới khi hết hạn mức ngày |
| `gemini-3.1-flash-lite` | dùng cho lab 24–35 từ 30/11, cũng hết hạn mức ngày lúc khoảng 11:10 |

Tên model viết sai **không bị phát hiện** lúc biên dịch: Agent vẫn `Ready`, chỉ lỗi khi gọi model.

### Hạn mức của key miễn phí

```mermaid
flowchart LR
    R["Một lượt của agent"] --> N["mỗi vòng dùng tool<br>= 1 lần gọi model"]
    N --> Q1{"quá 15 lần/phút<br>của model này?"}
    Q1 -->|"có"| E1["429 … limit: 15"]
    Q1 -->|"không"| Q2{"quá 500 lần/ngày<br>của model này?"}
    Q2 -->|"có"| E2["429 … requests per day limit exceeded<br>chờ tới 15:00 giờ Việt Nam"]
    Q2 -->|"không"| OK["trả lời"]
```

- **15 lần gọi mỗi phút và 500 lần mỗi ngày cho mỗi model.** Mỗi model có hạn mức riêng, nên hết hạn mức thì đổi model là chạy tiếp.
- Hạn mức ngày đặt lại lúc 0 giờ giờ Thái Bình Dương = **15:00 giờ Việt Nam**.
- Một lượt có tool gọi model nhiều lần (mỗi vòng dùng tool là một lần gọi). Agent dùng tool hỏng rồi tự thử lại liên tục thì một lượt đã đủ vượt 15 lần/phút.

### Lỗi 429/503: harness không tự thử lại

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant A as Actor của agent (harness kagent)
    participant G as API Gemini
    U->>A: tin nhắn
    A->>G: 1 lần gọi
    G-->>A: 503 quá tải (hoặc 429)
    A-->>U: lượt thất bại — không thử lại
    Note over U,A: tin nhắn vẫn nằm trong lịch sử Session
    U->>A: gửi lại sau 60 giây
    A->>G: lần gọi mới, model thấy cả hai tin nhắn
```

- Harness `kagent` gửi **đúng một lần gọi mỗi lượt**; lỗi 429/503 làm lượt thất bại ngay (task A2A chuyển `FAILED`), không thử lại. Harness `codex` thì tự thử lại — 6 lần gọi cho một lượt lỗi. Lịch chạy tự động cần tính tới việc một lỗi tạm thời là mất lượt (chương 06).
- **Lượt hỏng vẫn để lại tin nhắn trong lịch sử.** Sau 9 lượt lỗi 429, lượt thành công đầu tiên trả lời **dồn** mọi tin nhắn chưa được trả lời (`OK 6` ×4, `OK tren node khac` ×4…). Với việc có tác dụng phụ, nên mở Session mới để thử lại thay vì gửi lại trong Session cũ.
- Các lab của repo bọc lệnh hỏi trong hàm `ask`/`noi`: gặp `Error 429`/`Error 503` thì chờ 60 giây, thử tối đa 4 lần.

### Đổi model mặc định

Script cài đặt nhận biến `GEMINI_MODEL`; nhớ giữ biến này ở mọi lần chạy lại script, nếu không model sẽ về mặc định:

```bash
GEMINI_MODEL=gemini-3.1-flash-lite ./scripts/kagent-setup.sh
```

**Bằng chứng:** ✅ lab 10 — `gemini-2.5-flash` 404. ✅ lab 11 — 3.8/3.7-flash quá tải và treo; 3.5-flash nhanh (29/11); đường tương thích OpenAI chạy; tên model sai không bị phát hiện; log egress gateway cho thấy harness `kagent` một lần gọi/lượt, `codex` 6 lần. ✅ lab 20, 24, 35 — hạn mức 15/phút, 500/ngày; ✅ lab 35 — thông báo `retry in 3h50m…` lúc 11:10 trỏ đúng 15:00; trả lời dồn sau 9 lượt lỗi. ✅ 30/11 — 3.5-flash quá tải, yêu cầu bị giữ 86–144 s.

**Kiểm chứng:** docs [`setup/model-providers/gemini`](../upstream/1.0.1/docs/setup/model-providers/gemini.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [11](../labs/11-modelconfig/) bước A, E, [20](../labs/20-builtin-tools/), [24](../labs/24-human-in-the-loop/), [35](../labs/35-workerpool-sandbox-class/) vòng 4 · [troubleshooting](troubleshooting.md).

---

<a id="thay-doi"></a>

## 6. Sửa ModelConfig thì ảnh hưởng tới đâu

> **Nói đơn giản.** Sửa ModelConfig (đổi model, đổi tuỳ chọn) là sinh **revision mới** cho mọi Agent dùng nó — Session cũ vẫn dùng model cũ. Riêng **đổi API key trong Secret** thì không sinh revision: mọi Session, cũ lẫn mới, dùng key mới sau ít giây.

```mermaid
flowchart LR
    MC["Sửa ModelConfig<br>(đổi model, stream…)"] --> R1["revision mới cho Agent A"]
    MC --> R2["revision mới cho Agent B"]
    R1 --> SN["Session mở sau: model mới"]
    R1 -.-> SO["Session cũ: vẫn model cũ"]
    K["Đổi key trong Secret"] -.->|"không sinh revision"| ALL["mọi Session<br>dùng key mới sau ít giây"]
```

- `stream: false` dùng cho đích không chịu kiểu "chảy dần" (streaming); người gọi vẫn nhận câu trả lời chảy dần qua A2A. Harness `codex`, `claude` không đọc field này.

**Bằng chứng:** ✅ lab 42 — đổi `stream` sinh revision mới sau ~3 s; Session cũ vẫn gọi model với `stream: true`, Session tạo sau khi revision mới xong thì `stream: false`; Session tạo ngay sau khi sửa (trước khi revision xong) vẫn nhận revision cũ. ✅ lab 13 — cơ chế revision (chương 01). 📄 — đổi key không sinh revision.

**Kiểm chứng:** docs [`about-model-providers#use-a-modelconfig`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#use-a-modelconfig), [`#turn-off-model-streaming`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#turn-off-model-streaming).

---

<a id="embedding"></a>

## 7. ModelConfig cho embedding

> **Nói đơn giản.** **Memory** dài hạn (chương 06) cần một loại model đặc biệt — **model embedding** — để biến một câu thành **vector** (dãy số biểu diễn ý nghĩa), nhờ đó tìm lại được "những điều có ý gần với câu này". Nó cũng chỉ là một ModelConfig, dùng chung Secret với model trò chuyện.

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig
metadata:
  name: lab26-embedding
  namespace: kagent
spec:
  provider: Gemini
  model: gemini-embedding-001        # mỗi câu thành một dãy 768 số
  apiKeySecret: kagent-gemini
  apiKeySecretKey: GOOGLE_API_KEY
```

**Bằng chứng:** ✅ lab 26 — docs không có ví dụ embedding cho Gemini nhưng chạy được; vector 768 chiều lưu trong pgvector.

**Kiểm chứng:** docs [`agents/agent-memory`](../upstream/1.0.1/docs/agents/agent-memory.md) · lab [26](../labs/26-memory/) bước A.

---

<a id="modelproviderconfig"></a>

## 8. `ModelProviderConfig` — có tên mà chưa chạy ở 1.0.1

> **Nói đơn giản.** Resource **ModelProviderConfig** hứa một việc tiện: chỉ cần trỏ tới một provider, kagent tự liệt kê các model có sẵn và tự tạo ModelConfig cho từng cái. Thực tế ở bản 1.0.1: Kubernetes **nhận** resource, nhưng **không controller nào xử lý** nó — giống một mẫu đơn đã in ra mà chưa có phòng ban nào tiếp nhận.

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelProviderConfig
metadata:
  name: lab11-gemini-openai
  namespace: kagent
spec:
  type: OpenAI                       # bản v1alpha3 chỉ nhận OpenAI
  endpoint: https://generativelanguage.googleapis.com/v1beta/openai
  discoveryAuth:
    secretRef: {name: kagent-gemini, key: GOOGLE_API_KEY}
  modelConfigTemplate:
    auth:
      secretRef: {name: kagent-gemini, key: GOOGLE_API_KEY}
```

- `type: Gemini` bị Kubernetes từ chối — chỉ có `OpenAI` (mọi cổng tương thích OpenAI).
- Resource được nhận nhưng **không có phần xử lý**: `status` mãi trống (`null`), không ModelConfig nào được tạo. Bản sửa (kagent#3752) vẫn đang chờ.

> **Docs nói khác:** mô tả trong CRD tả tính năng tự khám phá model như đã có; thực tế CRD có mà controller chưa làm gì.

**Bằng chứng:** ❌ lab 11 — `type: Gemini` bị từ chối lúc apply; `status` mãi `null`, không sinh ModelConfig.

**Kiểm chứng:** [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/) (CRD ModelProviderConfig) · lab [11](../labs/11-modelconfig/) bước E.

---

<a id="chia-se"></a>

## 9. Dùng chung ModelConfig giữa các namespace

> **Nói đơn giản.** Một đội nền tảng có thể giữ một ModelConfig và Secret ở namespace riêng cho các namespace khác dùng chung — nhưng phải thoả đủ bốn điều kiện.

1. AgentTemplate ghi rõ namespace của ModelConfig khi gọi tên.
2. ModelConfig có `allowedNamespaces` cho phép namespace của AgentTemplate.
3. Agent Substrate cho namespace của Agent đọc Secret ở namespace của ModelConfig.
4. Controller theo dõi cả hai namespace.

```yaml
# Điều 2 — trong ModelConfig ở namespace kagent: cho mọi namespace có nhãn shared-models=allowed
spec:
  allowedNamespaces:
    from: Selector            # Same (mặc định) | All | Selector
    selector:
      matchLabels:
        shared-models: allowed
---
# Điều 3 — values của chart substrate: danh sách THAY THẾ TOÀN BỘ, nhớ chép lại mục cũ
credentialProvider:
  namespacePolicies:
    - atespace: kagent
      allowedNamespaces: [kagent]
    - atespace: team-a                      # atespace = namespace của Agent
      allowedNamespaces: [team-a, kagent]   # được đọc Secret ở hai namespace này
```

Thiếu điều nào thì hỏng kiểu nào:

| Thiếu | Triệu chứng |
|---|---|
| 1 — không ghi namespace | tìm ModelConfig trong namespace của Agent → không thấy |
| 2 — `allowedNamespaces` | Agent `ResolvedRefs=False`: `resolve ModelConfig "kagent/<tên>": reference from namespace "team-a" denied by allowedNamespaces` |
| 3 — quyền đọc Secret | Agent **vẫn `Ready`**, nhưng mọi lượt gọi model lỗi `403 Forbidden`; log `k8s-credential-provider` (namespace `ate-system`) ghi `credential request denied: atespace not permitted for namespace` |
| 4 — controller không theo dõi namespace | Agent không có status nào — không ai xử lý |

- `Selector` khi controller bị giới hạn namespace (`global.watchNamespaces`) cần thêm ClusterRole list/watch Namespace, nếu không: `requires Namespace list/watch access`.
- `allowedNamespaces` chỉ chặn lúc dựng revision: thu hẹp lại thì Agent `Ready=False` nhưng Session mới **vẫn chạy** bằng revision cũ — muốn cắt hẳn phải gỡ cả quyền Secret (điều 3).
- Ba lớp rào giữa các namespace và giới hạn của chúng: [chương 10](10-bao-mat.md#nhieu-doi).

**Bằng chứng:** ✅ lab 51 — đủ bốn điều kiện thì agent `team-a` dùng được ModelConfig của `kagent`; thiếu điều 2 → `denied by allowedNamespaces`; thiếu điều 3 → `Ready` + `403` với log từ chối; `Selector` cần quyền Namespace khi giới hạn namespace, cấp vào là chạy; thu hẹp về `Same` vẫn chạy bằng revision cũ. 📄 — điều 1 (lab không thử bỏ namespace).

**Kiểm chứng:** docs [`about-model-providers#share-a-modelconfig-across-namespaces`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#share-a-modelconfig-across-namespaces) · lab [51](../labs/51-multi-namespace/) bước E, F.

---

<a id="tu-host"></a>

## 10. Endpoint tương thích OpenAI tự host và cổng LLM (agentgateway)

> **Nói đơn giản.** Rất nhiều máy chủ "nói tiếng OpenAI": model tự chạy (vLLM, Ollama…), cổng LLM đứng chặn trước model (agentgateway, LiteLLM…), hay cả một **mock** giả làm model để thử nghiệm. Với kagent, tất cả đều khai cùng một kiểu: `provider: OpenAI` + `openAI.baseUrl`. Đặt một cổng LLM ở giữa cho phép **soi và chặn** nội dung trước khi nó tới model — ví dụ che địa chỉ email.

```mermaid
flowchart LR
    A["Actor<br>(chỉ cầm placeholder)"] --> E["egress gateway của Substrate<br>chèn key từ Secret"]
    E --> G["agentgateway (tuỳ chọn)<br>prompt guard: mask / reject"]
    G --> M["model tự host hoặc mock<br>nói giao thức OpenAI"]
    E -.->|"không có cổng LLM"| M
```

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig
metadata:
  name: lab42-mock
  namespace: kagent
spec:
  provider: OpenAI
  model: mock-model-1
  apiKeySecret: lab42-mock-key              # key (giả) — egress gateway chèn vào header Authorization
  apiKeySecretKey: OPENAI_API_KEY
  openAI:
    baseUrl: http://mock-llm.lab42.svc.cluster.local:8080/v1   # Service trong cluster, http được
```

Những gì đã thấy khi chạy:

- Địa chỉ trong cluster (`http://…svc.cluster.local`) dùng được; request tới model đi từ pod `atenet-egress` (không đi thẳng từ Actor) và mang key thật trong Secret, không phải placeholder.
- Mỗi request luôn kèm danh sách tool (7 built-in tool: `read_file`, `write_file`, `edit_file`, `list_files`, `grep_file`, `bash`, `ask_user`) và mặc định **stream** — endpoint phải hiểu cả hai.
- **Câu trả lời cũ của agent được gửi lại cho model dưới vai `user`**, không phải `assistant`: lượt thứ hai, model nhận `user: xin chao`, `user: <câu agent đã trả lời>`, `user: luot hai`. Trong **một** lượt có gọi tool thì vai `assistant`/`tool` vẫn đúng. Model có thể hiểu nhầm câu của chính nó là của người dùng.
- Token usage: `cachedInputTokens` luôn 0 dù endpoint báo `cached_tokens`; extension usage không có danh sách `models`.
- Một mock nhỏ ([`labs/42-a2a-grpc-api/mock-llm.py`](../labs/42-a2a-grpc-api/mock-llm.py)) đủ để thử mọi luồng — kể cả hỏi người (HITL), huỷ, callback — mà không tốn token.

**Prompt guard của agentgateway** (đặt giữa egress gateway và model):

| Hành động | Điều xảy ra | Khi nào dùng |
|---|---|---|
| `reject` | gateway trả `403`; agent báo `OpenAI API error: 403 Forbidden`, task `FAILED`; tin bị chặn nằm lại trong transcript nên **mọi lượt sau của Session cũng bị chặn** | quy định cấm tuyệt đối, chấp nhận mất Session |
| `mask` | chuỗi khớp bị thay (`<EMAIL_ADDRESS>`, `<CREDIT_CARD>`) rồi mới tới model; Session đang hỏng vì `reject` chạy lại được | mặc định nên chọn cho agent trò chuyện |
| `audit` | chỉ ghi lại, cho đi qua | thử guard trước khi bật thật |

Guard xét cả **system prompt** (agent có email trong system prompt hỏng mọi lượt khi `reject`) và — với agentgateway 1.7.0 khi không ghi `scope` — cả **kết quả tool**.

> **Docs nói khác:** docs kagent nói phạm vi mặc định chỉ gồm system prompt và tin nhắn, muốn xét kết quả tool phải thêm `ToolOutput`; agentgateway 1.7.0 đã xét kết quả tool khi không ghi `scope`. Docs cũng chỉ hướng dẫn cách cài bản Kubernetes (controller + CRD Gateway API + `AgentgatewayModel` thử nghiệm); chạy agentgateway độc lập bằng một Deployment và file cấu hình cũng đủ cho guard.

**Bằng chứng:** ✅ lab 42 — mock trong cluster, key được chèn, request từ `atenet-egress`, vai `user` của câu trả lời cũ, `cachedInputTokens` 0; ✅ lab 43, 44 — cùng hiện tượng vai `user`; ✅ lab 44 — `reject`/`mask`/phạm vi qua agentgateway 1.7.0 độc lập. 📄 — vLLM, LiteLLM thật; cách cài agentgateway bằng CRD.

**Kiểm chứng:** docs [`byo-openai`](../upstream/1.0.1/docs/setup/model-providers/byo-openai.md), [`byo-agentgateway`](../upstream/1.0.1/docs/setup/model-providers/byo-agentgateway.md), [`examples/agentgateway`](../upstream/1.0.1/docs/examples/agentgateway.md) · lab [42](../labs/42-a2a-grpc-api/), [44](../labs/44-agentgateway/).

---

## Tóm tắt

- **ModelConfig** là tờ thông tin "dùng model nào, của provider nào, key nằm ở Secret nào"; AgentTemplate chỉ gọi tên. Bản cài có sẵn `default-model-config`.
- **Credential không bao giờ vào agent**: revision chỉ ghi tên Secret, Actor chỉ có placeholder, egress gateway thay bằng key thật. Đổi key không sinh revision mới.
- Ba cách chứng minh danh tính: key chung trong Secret, chuyển token của người gọi (không dùng với Gemini), JWT của Actor (cho cổng LLM nội bộ).
- `kagent`/`byo` dùng mọi provider; `codex` chỉ OpenAI/Bedrock, `claude` chỉ Anthropic/Bedrock.
- Gemini miễn phí: 15 lần/phút, 500 lần/ngày mỗi model, đặt lại 15:00 giờ Việt Nam; harness `kagent` không tự thử lại 429/503, và lượt hỏng vẫn để tin nhắn trong lịch sử.
- ModelProviderConfig có CRD nhưng chưa được xử lý ở 1.0.1.
- Endpoint tương thích OpenAI (tự host, cổng LLM, mock) khai bằng `provider: OpenAI` + `baseUrl`; câu trả lời cũ của agent được gửi lại cho model dưới vai `user`. agentgateway đặt ở giữa che (`mask`) hoặc chặn (`reject`) PII — `reject` làm hỏng cả Session.

**Đọc tiếp:** [chương 05 — Tool, MCP, subagent, skill](05-tool-mcp-subagent-skill.md).
