# 04 — Model và provider

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Homelab chỉ có key Gemini (free tier), nên mọi số đo về model là của Gemini.

**Đọc xong chương này bạn trả lời được**

1. ModelConfig là gì và agent dùng nó thế nào.
2. Vì sao API key không bao giờ vào agent, và key đi đường nào để tới provider.
3. Ba cách xác thực với model — Secret, chuyển token của người gọi, token của Actor — dùng cái nào khi nào.
4. Harness nào dùng được provider nào, vì sao Gemini chỉ chạy trên `kagent` và `byo`.
5. Dùng Gemini thực tế gặp gì: quota, lỗi 429/503, model treo, đổi model ra sao.
6. ModelProviderConfig ở bản 1.0.1 dùng được chưa.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md) (AgentTemplate, revision) và mục mạng của [chương 02](02-kien-truc.md#mang).

---

<a id="modelconfig"></a>

## 1. ModelConfig — cách agent nói chuyện với một model

### Vấn đề nó giải quyết

Mỗi provider (OpenAI, Anthropic, Gemini, Bedrock…) có endpoint, header xác thực và tuỳ chọn riêng. Nếu mỗi AgentTemplate tự ghi những thứ đó, đổi key hay đổi model sẽ phải sửa hàng loạt. **ModelConfig** gom "dùng model nào, ở đâu, xác thực thế nào" vào một tài nguyên; AgentTemplate chỉ trỏ tên.

```mermaid
flowchart LR
    T1["AgentTemplate hoi-dap"] -->|"spec.modelConfig.name"| MC["ModelConfig<br>default-model-config<br>provider Gemini, model gemini-3.1-flash-lite"]
    T2["AgentTemplate bao-cao"] -->|"spec.modelConfig.name"| MC
    MC -->|"apiKeySecret + apiKeySecretKey"| S[("Secret kagent-gemini<br>key GOOGLE_API_KEY")]
```

### Các field

| Field | Ý nghĩa |
|---|---|
| `provider` | một trong `OpenAI` (mặc định), `Anthropic`, `AzureOpenAI`, `Ollama`, `Gemini`, `GeminiVertexAI`, `AnthropicVertexAI`, `Bedrock`, `SAPAICore`, `Foundry`, `Mistral` |
| `model` | tên model đúng như provider viết |
| `stream` | agent có gọi model kiểu stream không, mặc định `true` |
| khối riêng của provider | tên trùng provider (`gemini`, `openAI`, `bedrock`…), chứa tuỳ chọn chỉ provider đó có; để `{}` cũng hợp lệ |
| `apiKeySecret`, `apiKeySecretKey` | Secret (cùng namespace) và key bên trong chứa API key |
| `tokenPassthrough` hoặc `actorJwt` | hai cách xác thực thay cho Secret (mục 3); một ModelConfig chỉ đặt **một** trong ba cách |

### Ví dụ: ModelConfig mặc định của bản cài

Chart tạo sẵn `default-model-config` từ giá trị Helm `providers.default`. Trên homelab nó trông thế này (✅):

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig
metadata:
  name: default-model-config
  namespace: kagent
spec:
  provider: Gemini
  model: gemini-3.1-flash-lite      # từ 30/11; mặc định của chart là gemini-3.5-flash-lite
  apiKeySecret: kagent-gemini        # Secret do script của repo tạo từ .env
  apiKeySecretKey: GOOGLE_API_KEY
  stream: true
```

Status của ModelConfig có hai condition — `Accepted` ("configuration accepted") và `ResolvedRefs` ("All referenced secrets and config maps resolved") — cùng `secretHash`, mã băm của Secret để biết Secret có đổi hay không (✅ homelab).

Chart chỉ tự tạo Secret khi bạn đặt `apiKey` trong values Helm, tức key nằm luôn trong Helm release. Script của repo không làm vậy: nó tự tạo Secret `kagent-gemini` từ file `.env` và tự khởi động lại egress gateway khi key đổi (✅ lab 10).

**Kiểm chứng:** docs [`setup/model-providers/about-model-providers#how-a-modelconfig-reaches-an-agent`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#how-a-modelconfig-reaches-an-agent), [`setup/model-providers/gemini`](../upstream/1.0.1/docs/setup/model-providers/gemini.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [11](../labs/11-modelconfig/) bước A.

---

<a id="credential"></a>

## 2. Key đi đường nào: credential không bao giờ vào agent

### Cơ chế

```mermaid
sequenceDiagram
    autonumber
    participant C as kagent-controller
    participant A as Actor (agent)
    participant E as atenet-egress
    participant P as k8s-credential-provider
    participant G as API Gemini
    C->>C: biên dịch revision, chỉ ghi TÊN Secret và key, gắn với đích generativelanguage.googleapis.com:443
    C->>A: tạo Actor với GOOGLE_API_KEY = kagent-credential-injected
    A->>E: gọi model, header x-goog-api-key = giá trị giữ chỗ
    E->>P: lấy giá trị Secret kagent/kagent-gemini, key GOOGLE_API_KEY
    P-->>E: key thật
    E->>G: header đã thay bằng key thật
    G-->>A: câu trả lời
```

1. Khi biên dịch, controller **không đọc giá trị key**. Nó ghi vào revision một ràng buộc: "đích này dùng credential từ Secret này, key này".
2. Actor được tạo với biến `GOOGLE_API_KEY` mang **giá trị giữ chỗ** `kagent-credential-injected` — SDK nào đòi có key thì vẫn chạy, nhưng giá trị đó vô dụng.
3. Engine gọi model như bình thường, gửi giá trị giữ chỗ trong header.
4. Egress gateway nhận request (đã giải mã HTTPS), hỏi `k8s-credential-provider` lấy giá trị Secret.
5. Gateway **thay** header bằng key thật rồi gửi tới provider.

Lab 11 kiểm từ ba phía (✅ lab 11):

- ActorTemplate chỉ có `GOOGLE_API_KEY=kagent-credential-injected`.
- Policy của Actor trên gateway chỉ giữ tham chiếu `ate-secret://k8s.io/default/kagent/kagent-gemini/GOOGLE_API_KEY` (header `x-goog-api-key`), không giữ giá trị.
- Chính agent chạy `printenv` trong sandbox cũng chỉ thấy giá trị giữ chỗ.

Hệ quả: agent bị chiếm quyền (prompt injection, tool độc) **không lấy được key của model**.

Mỗi provider nhận key ở một header khác nhau, gateway tự biết:

| Credential | Header |
|---|---|
| OpenAI | `authorization: Bearer <key>` |
| Anthropic, Foundry dạng Anthropic | `x-api-key: <key>` |
| AzureOpenAI, Foundry dạng OpenAI | `api-key: <key>` |
| Gemini | `x-goog-api-key: <key>` |
| Bedrock (bearer token), Ollama Cloud, Mistral | `authorization: Bearer <token>` |

### Xoay key

Revision chỉ ghi tên Secret, nên đổi key **không** sinh revision mới và không cần tạo lại Session: cập nhật Secret là xong. Gateway cache giá trị đã lấy, nên key mới tới Session đang chạy sau một khoảng ngắn; muốn chắc thì khởi động lại `atenet-egress` (`kubectl -n ate-system rollout restart deploy/atenet-egress`) — script của repo làm đúng bước này khi checksum key đổi.

Nếu Secret do Helm tạo (đặt `providers.<provider>.apiKey`) thì phải xoay qua Helm: sửa tay Secret sẽ bị lần `helm upgrade` sau ghi đè (Helm 3) hoặc báo xung đột quyền sở hữu field (Helm 4).

### Credential không chèn được

Gateway chỉ chèn được **một chuỗi cố định** vào header. Credential cần ký tại chỗ, đổi token, hay file gắn vào agent đều không chèn được — kagent từ chối cấu hình thay vì đưa credential vào agent; Agent báo `Compatible=False`:

| Cấu hình | Vì sao không được | Dùng thay |
|---|---|---|
| Bedrock với `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` | IAM key ký từng request tại chỗ | bearer token `AWS_BEARER_TOKEN_BEDROCK` |
| `GeminiVertexAI`, `AnthropicVertexAI` | service account key phải ký tại chỗ để đổi token, còn bị gắn dạng file | `Gemini` cho model Gemini; `Anthropic`/`Bedrock` cho Claude |
| `SAPAICore` | OAuth2 client credentials phải đổi token trước | provider xác thực bằng API key |
| CA riêng cho endpoint | phải gắn file; `tls` không có field cho CA | endpoint có chứng chỉ từ CA công khai |

Thông báo lỗi là `cannot use gateway header injection` hoặc `ModelConfig requires volume mounts unsupported by Substrate ActorTemplate` (📄).

**Kiểm chứng:** docs [`about-model-providers#how-a-credential-reaches-the-provider`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#how-a-credential-reaches-the-provider), [`#credentials-that-kagent-rejects`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#credentials-that-kagent-rejects) · lab [11](../labs/11-modelconfig/) bước B · chương [11](11-van-hanh.md) (vận hành, xoay key).

---

<a id="ba-cach-xac-thuc"></a>

## 3. Ba cách xác thực với model

```mermaid
flowchart TB
    Q{"Endpoint model cần biết<br>ai đang gọi?"}
    Q -->|"không — một key chung là đủ"| K["apiKeySecret<br>key nằm trong Secret, gateway chèn"]
    Q -->|"cần biết NGƯỜI dùng"| T["tokenPassthrough: true<br>chuyển bearer token của người gọi A2A"]
    Q -->|"cần biết AGENT nào gọi<br>(gateway LLM nội bộ, chạy tự động)"| J["actorJwt<br>gateway chèn JWT của Actor"]
    T -.-> T2["không dùng được với Gemini, Vertex<br>và harness codex, claude"]
    J -.-> J2["không dùng được với Bedrock, Ollama<br>Vertex, SAPAICore"]
```

- **`apiKeySecret`** — cách thường dùng: mọi agent dùng ModelConfig này chung một key; endpoint không phân biệt được agent nào gọi.
- **`tokenPassthrough: true`** — lấy bearer token trong request A2A của người gọi gửi thẳng cho provider làm key; gateway không chèn gì cho host đó. Không dùng được với `Gemini`, `GeminiVertexAI`, `AnthropicVertexAI`, cũng như trên harness `codex`, `claude`. Mọi model và MCP server ở cùng origin cũng phải chuyển token, nếu không Agent báo `Compatible=False` (`… mixes tokenPassthrough with clients that do not use it`) (📄).
- **`actorJwt`** — gateway cấp một JWT mới cho Actor ở mỗi lần gọi và đặt vào header credential; không cần Secret, không có gì để xoay. Hợp với gateway LLM nội bộ muốn biết agent nào đang gọi kể cả lúc chạy tự động không có người dùng (📄):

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
    baseUrl: https://llm-gateway.example.com/v1
  actorJwt:
    audiences: [llm-gateway]        # 1–16 giá trị; "kagent-runtime" bị cấm
    expirationSeconds: 900          # 300–3600 giây, mặc định 900
```

Bốn luật kiểm ngay lúc apply (CEL), sai là API server từ chối (✅ lab 11): `tokenPassthrough` với provider Gemini; khối provider không khớp `provider`; thiếu `apiKeySecret`; đặt cùng lúc hai kiểu credential. Lưu ý `tokenPassthrough: false` vẫn bị tính là "đã đặt" — field nào không dùng thì bỏ hẳn.

**Kiểm chứng:** docs [`about-model-providers#forward-the-callers-token`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#forward-the-callers-token), [`#authenticate-as-the-actor`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#authenticate-as-the-actor) · lab [11](../labs/11-modelconfig/) bước C.

---

<a id="provider-harness"></a>

## 4. Harness nào dùng được provider nào

Mỗi bộ máy chạy agent tích hợp một tập provider khác nhau:

```mermaid
flowchart LR
    subgraph H["Harness"]
        HK["kagent"]
        HB["byo"]
        HC["codex"]
        HL["claude"]
    end
    subgraph P["Provider"]
        PALL["OpenAI, Anthropic, AzureOpenAI, Gemini<br>Ollama, Bedrock, Foundry, Mistral"]
        POA["OpenAI (apiFormat: responses), Bedrock"]
        PAN["Anthropic, Bedrock"]
    end
    HK --> PALL
    HB --> PALL
    HC --> POA
    HL --> PAN
```

- `kagent` và `byo` dùng được mọi provider gateway chèn được credential.
- `codex` chỉ nhận `OpenAI` (bắt buộc `openAI.apiFormat: responses`) và `Bedrock` với model `gpt-*`; `claude` chỉ nhận `Anthropic` và `Bedrock`.
- `codex` và `claude` còn từ chối ModelConfig có `defaultHeaders`, `tls` hoặc `tokenPassthrough`.

Gắn ModelConfig Gemini cho Agent chạy `codex` hay `claude` → Agent không chạy, báo `Compatible=False [UnsupportedConfiguration]`, ví dụ `Codex does not support ModelConfig provider "Gemini"`, với `claude` cũng vậy (✅ lab 11, 31). Codex thiếu `apiFormat` cũng bị chặn; có `apiFormat` mà trỏ Gemini qua endpoint tương thích OpenAI thì biên dịch được nhưng chạy lỗi 404 vì Gemini không có `/responses` (✅ lab 11). Vì homelab chỉ có key Gemini, các lab chỉ chạy thật được harness `kagent` và `byo`.

**Kiểm chứng:** docs [`about-model-providers#provider-support-by-harness`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#provider-support-by-harness), [`agents/agent-harness`](../upstream/1.0.1/docs/agents/agent-harness.md) · lab [11](../labs/11-modelconfig/) bước D, [31](../labs/31-harness-claude-codex/) bước B.

---

<a id="gemini"></a>

## 5. Gemini trên thực tế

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
  gemini: {}                         # tuỳ chọn: baseUrl (đi qua gateway riêng), maxOutputTokens
```

Gemini còn một đường thứ hai: endpoint tương thích OpenAI của Google, khai báo bằng provider `OpenAI` + `baseUrl` — chạy được trên harness `kagent` (✅ lab 11):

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

| Model | Thấy gì | Lab |
|---|---|---|
| `gemini-2.5-flash` | 404 với project mới (11/2026) — không còn cấp | 10 |
| `gemini-3.8-flash`, `gemini-3.7-flash` | lỗi 503 "high demand", có lúc treo 300 s rồi `context deadline exceeded`; gọi thẳng API cũng quá 40 s cả 3/3 lần | 11 |
| `gemini-3.5-flash` | 29/11: 3/3 lần dưới 2 s — dùng cho ModelConfig viết tay của lab 11; 30/11 cũng có lúc quá tải (503, một request bị giữ 86–144 s) | 11 |
| `gemini-3.5-flash-lite` | mặc định của chart; dùng cho lab 10–24 tới khi hết quota ngày | 10–24 |
| `gemini-3.1-flash-lite` | dùng cho lab 24–35 từ 30/11, cũng hết quota ngày lúc ~11:10 | 24–35 |

Tên model viết sai **không bị phát hiện** lúc biên dịch: Agent vẫn `Ready`, chỉ lỗi khi gọi model (✅ lab 11).

### Quota của key free tier

```mermaid
flowchart LR
    R["Một lượt của agent"] --> N["mỗi vòng gọi tool<br>= 1 request tới model"]
    N --> Q1{"quá 15 request/phút<br>của model này?"}
    Q1 -->|"có"| E1["429 … limit: 15"]
    Q1 -->|"không"| Q2{"quá 500 request/ngày<br>của model này?"}
    Q2 -->|"có"| E2["429 … requests per day limit exceeded<br>chờ tới 15:00 giờ VN"]
    Q2 -->|"không"| OK["trả lời"]
```

- **15 request/phút và 500 request/ngày cho mỗi model** (✅ lab 20, 24, 35). Mỗi model có quota riêng, nên hết quota thì đổi model là chạy tiếp.
- Quota ngày reset lúc 0 giờ giờ Thái Bình Dương = **15:00 giờ Việt Nam**: thông báo `retry in 3h50m…` lúc 11:10 trỏ đúng mốc đó (✅ lab 35).
- Một lượt có tool gọi model nhiều lần (mỗi vòng gọi tool là một request). Agent dùng tool hỏng rồi tự thử lại liên tục thì một lượt đã đủ vượt 15 request/phút (✅ lab 20).

### Lỗi 429/503: runtime không tự thử lại

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant A as Actor (engine kagent)
    participant G as API Gemini
    U->>A: tin nhắn
    A->>G: 1 request
    G-->>A: 503 high demand (hoặc 429)
    A-->>U: task FAILED — không thử lại
    Note over U,A: tin nhắn vẫn nằm trong lịch sử Session
    U->>A: gửi lại sau 60 s
    A->>G: request mới, model thấy cả hai tin nhắn
```

- Engine `kagent` gửi **đúng một request mỗi lượt**; lỗi 429/503 làm task `FAILED` ngay, không thử lại. Harness `codex` thì tự thử lại — 6 request cho một lượt lỗi (✅ log egress, lab 11). Lịch chạy tự động cần tính tới việc một lỗi tạm thời là mất lượt ([chương 06](06-hanh-vi-agent.md)).
- **Lượt hỏng vẫn để lại tin nhắn trong lịch sử Session.** Sau 9 lượt lỗi 429, lượt thành công đầu tiên trả lời **dồn** mọi tin nhắn chưa được trả lời (`OK 6` ×4, `OK tren node khac` ×4…) (✅ lab 35). Với việc có tác dụng phụ, nên tạo Session mới để thử lại thay vì gửi lại trong Session cũ.
- Các lab của repo bọc lệnh hỏi trong hàm `ask`/`noi`: gặp `Error 429`/`Error 503` thì chờ 60 s, thử tối đa 4 lần.

### Đổi model mặc định

Script cài đặt nhận biến `GEMINI_MODEL`; giữ biến này ở mọi lần chạy lại script, nếu không model sẽ trở về mặc định:

```bash
GEMINI_MODEL=gemini-3.1-flash-lite ./scripts/kagent-setup.sh
```

**Kiểm chứng:** docs [`setup/model-providers/gemini`](../upstream/1.0.1/docs/setup/model-providers/gemini.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [11](../labs/11-modelconfig/) bước A, E, [20](../labs/20-builtin-tools/), [24](../labs/24-human-in-the-loop/) (hết quota ngày), [35](../labs/35-workerpool-sandbox-class/) vòng 4 · [troubleshooting](troubleshooting.md).

---

<a id="thay-doi"></a>

## 6. Sửa ModelConfig thì ảnh hưởng tới đâu

```mermaid
flowchart LR
    MC["Sửa ModelConfig<br>(đổi model, stream…)"] --> R1["revision mới cho Agent A"]
    MC --> R2["revision mới cho Agent B"]
    R1 --> SN["Session tạo sau: model mới"]
    R1 -.-> SO["Session cũ: vẫn model cũ"]
    K["Đổi giá trị key trong Secret"] -.->|"không sinh revision"| ALL["mọi Session, cũ lẫn mới<br>dùng key mới sau ít giây"]
```

- Sửa ModelConfig (đổi `model`, `stream`, tuỳ chọn provider) sinh **revision mới cho mọi Agent** có template trỏ tới nó; Session cũ vẫn chạy model cũ, phải tạo Session mới để dùng thay đổi.
- Đổi **giá trị** key trong Secret thì không sinh revision — đó là ngoại lệ duy nhất áp ngay cho Session đang chạy.
- `stream: false` dùng cho endpoint không chịu request kiểu stream; người gọi vẫn stream được cuộc hội thoại qua A2A. Harness `codex`, `claude` không đọc field này (📄).

**Kiểm chứng:** docs [`about-model-providers#use-a-modelconfig`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#use-a-modelconfig), [`#turn-off-model-streaming`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#turn-off-model-streaming).

---

<a id="embedding"></a>

## 7. ModelConfig cho embedding

Memory dài hạn ([chương 06](06-hanh-vi-agent.md)) cần một model embedding để biến văn bản thành vector. Đó cũng chỉ là một ModelConfig, dùng chung Secret với model chat:

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: ModelConfig
metadata:
  name: lab26-embedding
  namespace: kagent
spec:
  provider: Gemini
  model: gemini-embedding-001        # vector 768 chiều
  apiKeySecret: kagent-gemini
  apiKeySecretKey: GOOGLE_API_KEY
```

Docs không có ví dụ embedding cho Gemini, nhưng chạy được: vector 768 chiều lưu trong pgvector (✅ lab 26).

**Kiểm chứng:** docs [`agents/agent-memory`](../upstream/1.0.1/docs/agents/agent-memory.md) · lab [26](../labs/26-memory/) bước A.

---

<a id="modelproviderconfig"></a>

## 8. ModelProviderConfig — chưa dùng được ở 1.0.1

CRD `ModelProviderConfig` hứa một việc tiện: trỏ tới một endpoint, kagent tự khám phá danh sách model và tạo ModelConfig theo mẫu.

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

Thực tế ở 1.0.1 (✅ lab 11):

- `type: Gemini` bị API server từ chối — chỉ có `OpenAI` (mọi endpoint tương thích OpenAI).
- Object được nhận nhưng **không có phần xử lý**: `status` mãi `null`, không ModelConfig nào được tạo. PR thêm phần xử lý (kagent#3752) vẫn đang mở.

> **Docs nói khác:** CRD mô tả tính năng tự khám phá model như đã có; thực tế API có mà controller chưa làm gì (❌ lab 11).

**Kiểm chứng:** [`upstream/1.0.1/crds/`](../upstream/1.0.1/crds/) (CRD ModelProviderConfig) · lab [11](../labs/11-modelconfig/) bước E.

---

<a id="chia-se"></a>

## 9. Dùng chung ModelConfig giữa các namespace

Nhóm nền tảng có thể giữ một ModelConfig và Secret ở namespace riêng cho các namespace khác dùng, khi thoả đủ bốn điều kiện (📄 — chưa kiểm, xem lab 51):

1. AgentTemplate ghi rõ namespace của ModelConfig trong tham chiếu.
2. `allowedNamespaces` của ModelConfig cho phép namespace của AgentTemplate.
3. Agent Substrate cho namespace của Agent đọc Secret ở namespace của ModelConfig.
4. Controller theo dõi cả hai namespace.

**Kiểm chứng:** docs [`about-model-providers#share-a-modelconfig-across-namespaces`](../upstream/1.0.1/docs/setup/model-providers/about-model-providers.md#share-a-modelconfig-across-namespaces).

---

## Tóm tắt

- ModelConfig gom provider, model và cách xác thực; AgentTemplate trỏ tên. Bản cài có sẵn `default-model-config`.
- Key không bao giờ vào agent: revision chỉ ghi tên Secret, Actor giữ giá trị giữ chỗ, egress gateway chèn key thật vào đúng header. Đổi key không cần revision mới.
- Ba cách xác thực: `apiKeySecret` (chung một key), `tokenPassthrough` (token của người gọi, không dùng với Gemini), `actorJwt` (token của Actor cho gateway nội bộ).
- `kagent`/`byo` dùng mọi provider; `codex` chỉ OpenAI/Bedrock, `claude` chỉ Anthropic/Bedrock — Gemini trên hai harness này báo `UnsupportedConfiguration`.
- Gemini free tier: 15 request/phút, 500 request/ngày mỗi model, reset 15:00 giờ VN; engine `kagent` không tự thử lại 429/503, và lượt hỏng vẫn để tin nhắn trong lịch sử.
- ModelProviderConfig có API nhưng chưa có phần xử lý ở 1.0.1.

**Đọc tiếp:** [chương 05](05-tool-mcp-subagent-skill.md) — Tool, MCP, subagent, skill.
