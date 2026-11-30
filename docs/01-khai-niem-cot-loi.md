# 01 — Khái niệm cốt lõi

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi khái niệm có phần **"Nói đơn giản"** bằng lời thường, rồi tới phần **"Cụ thể hơn"**. Mọi con số đều đo trên cluster homelab của repo; nguồn của từng ý nằm ở dòng **"Bằng chứng"** cuối mỗi mục.

**Đọc xong chương này bạn trả lời được**

1. Vì sao kagent cần tới ba loại "phiếu" — Harness, AgentTemplate, Agent — để tạo một agent, mỗi phiếu ghi gì.
2. "Biên dịch" một agent nghĩa là gì, và vì sao sửa agent không làm hỏng các cuộc trò chuyện đang diễn ra.
3. Session (cuộc trò chuyện) khác Agent ở đâu, nó được lưu ở đâu, ai được tạo và xoá nó.
4. Actor là gì, vì sao nó "ngủ" sau mỗi câu trả lời mà người dùng không nhận ra, và thức dậy thì còn giữ được gì.
5. Nhìn trạng thái của một agent thì biết nó hỏng ở bước nào.

**Cần đọc trước:** [Nhập môn 2 — Kubernetes từ số 0](nhap-mon/02-kubernetes-tu-so-0.md) (cluster, Pod, YAML, controller, CRD). Phần "agent là gì" được nhắc lại ngắn ở mục 1.

---

<a id="bai-toan"></a>

## 1. Bài toán: chạy "nhân viên ảo" trên Kubernetes

> **Nói đơn giản.** Một **AI agent** là một "nhân viên ảo": có **bộ não** (một mô hình ngôn ngữ lớn như Gemini — gọi tắt là *model*), có **dụng cụ** (*tool*: chạy lệnh, đọc file, gọi hệ thống khác) và có **trí nhớ** của cuộc trò chuyện đang diễn ra. Bạn giao việc, nó suy nghĩ, dùng dụng cụ, rồi trả lời. Điểm đặc biệt: phần lớn thời gian nhân viên này **ngồi chờ** — chờ bạn gõ tiếp, chờ model trả lời. Thời gian thật sự làm việc rất ngắn.

### Cụ thể hơn

Cách đơn giản nhất là chạy agent như mọi ứng dụng khác: một **Deployment** (đơn hàng "luôn giữ N Pod chạy" — xem [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#trang-thai-mong-muon)), Pod chạy suốt ngày. kagent bản 0.x làm đúng như vậy và gặp ba vấn đề:

- **Lãng phí:** Pod giữ CPU và RAM cả khi không ai nói chuyện.
- **Không tách biệt:** mọi cuộc trò chuyện của một agent chạy chung một Pod, chung ổ đĩa — người này có thể thấy dấu vết của người kia.
- **Rủi ro:** lệnh do model tự chọn (chạy shell, sửa file) chạy trong container thường, dùng chung **kernel** (phần lõi hệ điều hành) với máy chủ.

kagent 1.0 làm lại từ đầu với ba ý:

1. **Tách "agent làm gì" khỏi "agent được chạy thế nào"**, rồi dùng một phiếu thứ ba để ghép hai thứ đó lại.
2. **Mỗi cuộc trò chuyện một phòng riêng có khoá** — gọi là **sandbox** (môi trường cô lập); mặc định dùng công nghệ **gVisor**. Không ai thấy đồ của ai.
3. **Phòng được trả khi rảnh:** hết lượt trả lời là cất mọi thứ vào kho rồi trả phòng; câu hỏi tiếp theo tới thì lấy đồ ra, mở phòng lại. Người dùng không thấy khác biệt, chỉ chờ thêm khoảng 0,2 giây mỗi lượt.

Phần "phòng có khoá" và "trả phòng" do một lớp riêng tên **Agent Substrate** đảm nhận; kagent đứng phía trên, lo phần định nghĩa agent và cuộc trò chuyện.

### Bản đồ năm khái niệm

Nhớ lại hình ảnh **khu công nghiệp** ở [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#an-du). Trong khu đó, kagent giống một **công ty dịch vụ** thuê nhân viên ảo:

```mermaid
flowchart LR
    H["Harness<br>quy chế làm việc"] --> A["Agent<br>vị trí đã giao việc"]
    T["AgentTemplate<br>bản mô tả công việc"] --> A
    A -->|"controller của kagent biên dịch"| R["Revision<br>bản in đóng dấu, không sửa được"]
    R -->|"mỗi khách một cuộc"| S["Session<br>cuộc trò chuyện với khách"]
    S -->|"diễn ra trong"| X["Actor<br>phòng riêng có khoá"]
```

Đọc sơ đồ theo thứ tự:

1. Bạn gửi ba phiếu (bằng `kubectl apply`): **Harness** (quy chế: làm bằng bộ máy nào, ở toà nhà nào, cất hồ sơ ở kho nào), **AgentTemplate** (bản mô tả công việc: dùng model nào, được dặn gì, có dụng cụ gì) và **Agent** (ghép một quy chế với một bản mô tả thành một vị trí công việc).
2. **Controller** (quản đốc) của kagent đọc phiếu Agent, gom cả ba lại và **biên dịch** thành một **revision** — một bản in đóng dấu, không sửa được.
3. Mỗi khi có khách (người dùng, chương trình khác) muốn trò chuyện, kagent mở một **Session**.
4. Mỗi Session có đúng một **Actor**: căn phòng riêng có khoá nơi agent làm việc cho riêng cuộc trò chuyện đó. Phòng được trả lại khi rảnh.

### Bảng ẩn dụ của kagent

Cả bộ tài liệu dùng đúng các hình ảnh này:

| Khái niệm kagent | Hình dung đời thường | Gần giống trong Kubernetes | Khác ở chỗ |
|---|---|---|---|
| Harness | **quy chế làm việc** | phần "chạy ở đâu, bằng gì" của một Pod, tách ra thành phiếu riêng | tự nó không chạy gì; nhiều Agent dùng chung |
| AgentTemplate | **bản mô tả công việc** | một ConfigMap mô tả hành vi | có mẫu phiếu riêng, được kiểm khi biên dịch |
| Agent | **vị trí công việc** đã giao | Deployment | không tạo Pod; tạo revision |
| Revision | **bản in đóng dấu** | ReplicaSet (mỗi lần sửa một bản mới) | phải dựng xong "phòng mẫu" mới dùng được |
| Session | **cuộc trò chuyện** với một khách | (không có tương đương) | không nằm trong Kubernetes mà trong cơ sở dữ liệu của kagent |
| Actor | **phòng làm việc riêng có khoá** | một Pod dành riêng cho một cuộc trò chuyện | là sandbox nằm **bên trong** một Pod dùng chung; được trả khi rảnh |
| Worker | **toà nhà** chứa nhiều phòng | một Pod dựng sẵn | chứa nhiều Actor cùng lúc |
| Egress gateway | **phòng bảo vệ cổng ra** | (không có tương đương sẵn) | kiểm mọi chuyến đi ra, gắn chìa khoá vào khi cần |

**Bằng chứng:** ✅ lab 30 — mỗi lượt chỉ thêm khoảng 0,2 s để mở lại phòng (p50 160–170 ms); ✅ lab 12 — chuỗi Harness → AgentTemplate → Agent → revision chạy đúng như sơ đồ.

**Kiểm chứng:** docs [`about/core-concepts`](../upstream/1.0.1/docs/about/core-concepts.md) · [`release-notes/`](../upstream/1.0.1/release-notes/) · lab [12](../labs/12-agent-dau-tien/), [30](../labs/30-suspend-checkpoint-fork/).

---

<a id="harness"></a>

## 2. Harness — quy chế làm việc

> **Nói đơn giản.** Cùng một việc (ví dụ "trả lời câu hỏi về cluster") có thể giao cho nhiều kiểu "nhân viên": bộ máy riêng của kagent, Claude Code, Codex, hay một chương trình bạn tự viết. Ngoài ra còn những chuyện hành chính: làm ở toà nhà nào, cất hồ sơ ở kho nào. **Harness là bản quy chế ghi tất cả những chuyện "làm bằng gì, ở đâu"**, để bản mô tả công việc chỉ còn nói về công việc.

### Cụ thể hơn

Từ "harness" vốn chỉ phần mềm bao quanh một model để biến model thành agent: ghép ngữ cảnh, gọi model, chạy tool, giữ trạng thái cuộc trò chuyện. Claude Code hay Codex là những harness chạy trên máy cá nhân; Harness của kagent đưa ý đó lên cluster.

| Phần | Field trong phiếu | Ý nghĩa |
|---|---|---|
| Bộ máy chạy agent | đúng **một** trong `spec.kagent`, `spec.codex`, `spec.claude`, `spec.byo` | `kagent` = bộ máy Go của kagent (mặc định); `codex`, `claude` = chạy Codex / Claude Code; `byo` = image (gói phần mềm) của bạn |
| Gói phần mềm | `spec.workload` (`image`, `command`, `args`) | image và lệnh khởi động; bỏ trống thì dùng image đi kèm bản phát hành |
| Biến môi trường | `spec.env` | các giá trị cố định đưa vào chương trình agent (như "ghi chú dán sẵn trong phòng") |
| Nơi làm việc và kho | `spec.substrate.workerPoolRef`, `spec.substrate.snapshotPolicy.location` | chạy ở khu nhà Worker nào, cất hồ sơ (snapshot) vào kho nào |
| Tính năng thêm của bộ máy | ví dụ `spec.kagent.memory`, `spec.kagent.compaction` | trí nhớ dài hạn, nén cuộc trò chuyện dài — chương 06 |

Hai phiếu tách rời nên ghép được tự do — một Harness dùng cho nhiều Agent, một AgentTemplate chạy dưới nhiều Harness:

```mermaid
flowchart LR
    subgraph T["AgentTemplate — bản mô tả công việc"]
        T1["hoi-dap-cluster"]
        T2["viet-bao-cao"]
    end
    subgraph H["Harness — quy chế làm việc"]
        H1["kagent-default<br>bộ máy kagent"]
        H2["lab12-harness<br>bộ máy kagent + ghi chú riêng"]
    end
    A1["Agent hoi-dap"]
    A2["Agent hoi-dap-thu-nghiem"]
    A3["Agent bao-cao"]
    T1 --> A1
    H1 --> A1
    T1 --> A2
    H2 --> A2
    T2 --> A3
    H1 --> A3
```

Mỗi bộ máy nhận một phần cấu hình khác nhau. Agent đòi thứ Harness không làm được (ví dụ dùng model Gemini với bộ máy `claude`) thì **không chạy**, và báo lý do trong trạng thái (mục 4). Ràng buộc của từng bộ máy ở chương 09.

### Ví dụ: phiếu Harness của lab 12

```yaml
apiVersion: api.kagent.dev/v1alpha3   # mẫu phiếu của kagent (thêm vào Kubernetes bằng CRD)
kind: Harness                         # loại phiếu: quy chế làm việc
metadata:
  name: lab12-harness
  namespace: kagent                   # phân khu chứa phiếu
spec:
  kagent: {}                          # chọn bộ máy kagent; {} = dùng mọi mặc định
  env:                                # ghi chú dán sẵn trong phòng
    - name: LAB12_LOI_CHAO
      value: "xin chao tu Harness lab12"
  substrate:
    workerPoolRef:
      name: kagent-default            # khu nhà Worker do bản cài tạo sẵn
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/   # kho cất hồ sơ đi kèm Agent Substrate
```

Mỗi phần nối agent với một mảnh hạ tầng:

```mermaid
flowchart LR
    H["Harness lab12-harness"]
    E["Chương trình agent<br>bộ máy kagent, image golang-adk"]
    V["Biến môi trường<br>LAB12_LOI_CHAO"]
    P["Khu nhà kagent-default<br>các Worker dựng sẵn"]
    O[("Kho hồ sơ<br>s3://ate-snapshots/kagent/")]
    H -->|"spec.kagent, spec.workload"| E
    H -->|"spec.env"| V
    H -->|"substrate.workerPoolRef"| P
    H -->|"substrate.snapshotPolicy"| O
```

Bản cài có sẵn ba Harness: `kagent-default`, `codex-default`, `claude-default` (khi bật `harnesses.enabled` — script cài đặt của repo bật sẵn).

### Điều cần biết

- **Gửi phiếu Harness không làm chạy gì cả** — nó chỉ đăng ký một cách chạy để Agent chọn. Harness cũng **không có trạng thái** riêng; lỗi của nó hiện ở Agent dùng nó.
- **Chỉ tìm trong cùng phân khu:** Agent ở namespace `default` gọi tên Harness `kagent-default` (nằm ở namespace `kagent`) sẽ báo `resolve Harness "default/kagent-default": not found`.
- **Có những biến bị cấm:** kagent tự đặt các biến chứa chứng chỉ của phòng bảo vệ cổng ra (`SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE`, `NODE_EXTRA_CA_CERTS`…). Đặt trùng trong `spec.env` → agent không chạy, báo `runtime environment "SSL_CERT_FILE" conflicts with gateway trust`.
- Trong phòng, ngoài biến của bạn còn có biến kagent tự thêm: `GOOGLE_API_KEY` (chỉ là **giá trị giữ chỗ** — chìa khoá thật nằm ở phòng bảo vệ, mục 8), 7 biến chứng chỉ, `KAGENT_BOOTSTRAP_JSON`, `OTEL_RESOURCE_ATTRIBUTES`.
- Harness của 1.0 **không liên quan** tới `AgentHarness` của 0.x.

**Bằng chứng:** ✅ lab 12 — Harness không có trạng thái (`status=` rỗng); `printenv LAB12_LOI_CHAO` trong phòng in đúng giá trị; image mặc định `ghcr.io/kagent-dev/kagent/golang-adk@sha256:d3b1…`; lỗi khác namespace và lỗi biến bị cấm (`Compatible=False [ActorTemplateInvalid]`); danh sách biến kagent tự thêm. ✅ lab 10 — có đủ 3 Harness khi bật `harnesses.enabled`. ✅ lab 11, 31 — Gemini trên `claude`/`codex` bị từ chối. 📄 — Harness 1.0 không liên quan `AgentHarness` của 0.x.

**Kiểm chứng:** docs [`about/core-concepts#harness`](../upstream/1.0.1/docs/about/core-concepts.md#harness) · lab [12](../labs/12-agent-dau-tien/) bước A–D, [10](../labs/10-cai-dat-helm-vs-cli/).

---

<a id="agenttemplate"></a>

## 3. AgentTemplate — bản mô tả công việc

> **Nói đơn giản.** Bản mô tả công việc ghi: nhân viên dùng **bộ não** nào (model), được **dặn dò** gì (system prompt — lời dặn đầu ca, model đọc trước mọi câu hỏi), có **dụng cụ** gì (tool). Đây là phần hay thay đổi nhất và thường do người làm ứng dụng viết, không dính tới chuyện hạ tầng. Một bản mô tả dùng được cho nhiều vị trí.

### Cụ thể hơn

| Phần | Field | Chi tiết ở |
|---|---|---|
| Mô tả | `spec.description` | hiện trong "danh thiếp" của agent (agent card); dùng được trong lời dặn |
| Model | `spec.modelConfig.name` — trỏ tới một phiếu ModelConfig (cấu hình kết nối model) | chương 04 |
| Lời dặn | `spec.systemPrompt` (viết thẳng) **hoặc** `spec.systemPromptFrom` (lấy từ ConfigMap — "bảng thông báo"), có thể ghép mảnh dùng chung | chương 06 |
| Dụng cụ | `spec.tools[]` — mỗi mục là một MCP server (máy chủ cung cấp dụng cụ theo chuẩn MCP) với vài tool được chọn, hoặc một AgentTemplate khác làm "chuyên gia" (subagent) | chương 05 |
| Skill, plugin | gói hướng dẫn và script dùng lại được, lấy từ image | chương 05 |
| Câu trả lời có khuôn | `spec.outputSchema` (viết thẳng) hoặc `spec.outputSchemaFrom` (từ ConfigMap) — ép trả lời theo một khuôn JSON | chương 06 |

### Ví dụ

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: AgentTemplate                  # loại phiếu: bản mô tả công việc
metadata:
  name: lab12-template
  namespace: kagent
spec:
  description: Agent dau tien cua lab 12
  modelConfig:
    name: default-model-config       # cấu hình model Gemini do bản cài tạo sẵn
  systemPrompt: You are a friendly, concise assistant. When asked to run a shell command, run it with your bash tool and return only its raw output.
```

Bản mô tả này không khai dụng cụ nào, nhưng agent vẫn có sẵn 7 dụng cụ cơ bản chạy bên trong phòng: `bash` (chạy lệnh), `read_file`, `write_file`, `edit_file`, `grep_file`, `list_files` (làm việc với file) và `ask_user` (hỏi lại người dùng) — vì vậy nó chạy được `printenv` ở ví dụ mục 2.

### Điều cần biết

- AgentTemplate **không tự chạy** và **không có trạng thái**: lỗi trong đó (lời dặn hỏng, model không tồn tại) hiện ở Agent dùng nó.
- Mọi tên trong bản mô tả (ModelConfig, ConfigMap, MCP server) được tìm trong **namespace của Agent** dùng bản mô tả đó.

**Bằng chứng:** ✅ lab 20 — 7 dụng cụ có sẵn. ✅ lab 12, 13 — AgentTemplate không có trạng thái riêng, lỗi hiện ở Agent.

**Kiểm chứng:** docs [`about/core-concepts#agenttemplate`](../upstream/1.0.1/docs/about/core-concepts.md#agenttemplate) · lab [12](../labs/12-agent-dau-tien/), [13](../labs/13-prompt-va-template/), [20](../labs/20-builtin-tools/).

---

<a id="agent"></a>

## 4. Agent — vị trí công việc, và cách đọc "sức khoẻ" của nó

> **Nói đơn giản.** Quy chế và bản mô tả không biết gì về nhau. Phiếu **Agent** là chỗ duy nhất nói "bản mô tả này làm theo quy chế này" — giống quyết định giao một vị trí công việc. Khách hàng gọi đúng tên vị trí này khi muốn nói chuyện. Phiếu Agent cũng là nơi kagent ghi **"sức khoẻ"** của vị trí: sẵn sàng chưa, hỏng ở bước nào.

### Cụ thể hơn

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: Agent                          # loại phiếu: vị trí công việc
metadata:
  name: lab12-agent
  namespace: kagent
spec:
  template:
    ref:
      name: lab12-template           # dùng bản mô tả có sẵn
  harnessRef:
    name: lab12-harness              # quy chế luôn phải gọi tên, không viết thẳng được
```

`spec.template` chọn **đúng một** trong hai cách:

- `ref` — gọi tên một AgentTemplate có sẵn trong cùng namespace.
- `inline` — viết thẳng toàn bộ bản mô tả vào phiếu Agent. Đây là bản mô tả đầy đủ (không phải "sửa vài dòng" của bản khác), và kagent **không** tạo phiếu AgentTemplate riêng cho nó:

```yaml
spec:
  template:
    inline:                          # bản mô tả viết thẳng vào Agent
      description: Template nam ngay trong Agent
      modelConfig:
        name: default-model-config
      systemPrompt: You are a helpful assistant. Always answer in Vietnamese.
  harnessRef:
    name: kagent-default
```

Field thứ ba hay gặp là `spec.egressPolicyRefs` — cho phép agent đi ra thêm những địa chỉ mạng nhất định (chương 08).

> **Tên đầy đủ.** Các phiếu của kagent 1.0 thuộc nhóm `api.kagent.dev` (bản `v1alpha3`), khác nhóm `kagent.dev` của 0.x — nhóm cũ cũng có loại phiếu tên `Agent`. Trên cluster có cả hai, gõ `kubectl get agents.api.kagent.dev` để chắc lấy đúng loại; mọi lab của repo viết như vậy.

### Đọc "sức khoẻ" của Agent

Phần trạng thái (`status`) của Agent có bốn mục: revision đang muốn có (`desiredRevision`), revision gần nhất dựng thành công (`latestSuccessfulRevision`), cảnh báo không chặn (`warnings`), và danh sách **condition** — mỗi condition là một **ô kiểm** trả lời một câu hỏi, mang giá trị `True` hoặc `False` kèm lý do. Một Agent khoẻ trông thế này:

```text
Accepted=True              [Accepted]   Agent explicitly selects its template and harness
EgressPoliciesApplied=True [Applied]    All requested egress grants are admitted
ResolvedRefs=True          [Resolved]   All runtime references resolved
Compatible=True            [Compatible] Resolved configuration is compatible with the Harness
Ready=True                 [Ready]      ActorTemplate golden snapshot is ready
```

Các ô kiểm đi theo đúng thứ tự quản đốc xử lý một Agent:

```mermaid
flowchart LR
    A["Accepted<br>luôn True"] --> R{"ResolvedRefs<br>mọi tên được gọi có tồn tại?"}
    R -->|"True"| C{"Compatible<br>hợp với quy chế?"}
    C -->|"True"| Y{"Ready<br>phòng mẫu dựng xong?"}
    Y -->|"True"| OK["Agent dùng được"]
    R -->|"False"| B1["Compatible = Blocked<br>Ready = Blocked"]
    C -->|"False"| B2["Ready = Blocked"]
    E["EgressPoliciesApplied<br>đứng riêng, không chặn Ready"]
```

| Ô kiểm | Câu hỏi | Hỏng thường gặp (lý do thật) |
|---|---|---|
| `Accepted` | Agent có chọn rõ bản mô tả và quy chế không? | luôn `True` — phiếu viết sai cú pháp đã bị Kubernetes chặn từ lúc gửi |
| `EgressPoliciesApplied` | các quyền đi ra mạng có áp được không? | `EgressPolicyNotFound`, `InvalidEgressPolicy` |
| `ResolvedRefs` | mọi tên được gọi (Harness, ModelConfig, ConfigMap, khu nhà Worker…) có tồn tại không? | `ReferenceResolutionFailed: resolve Harness "kagent/harness-khong-ton-tai": not found`; `WorkerPoolNotFound` |
| `Compatible` | cấu hình có hợp với quy chế không? | `ActorTemplateInvalid` (biến bị cấm), `UnsupportedConfiguration` (Gemini trên `claude`) |
| `Ready` | phòng mẫu (golden snapshot, mục 5) đã dựng xong chưa? | `ActorTemplatePending` khi đang dựng hoặc không tải được image |

**Quy tắc đọc: ô hỏng đầu tiên ghi lý do thật, mọi ô sau ghi `Blocked`** (bị chặn bởi ô trước). Ví dụ Agent gọi tên một Harness không tồn tại:

```text
ResolvedRefs=False [ReferenceResolutionFailed] resolve Harness "kagent/harness-khong-ton-tai": not found
Compatible=False   [Blocked] blocked by ResolvedRefs
Ready=False        [Blocked] blocked by ResolvedRefs
```

Ngoại lệ là `EgressPoliciesApplied`: nó đứng riêng; quyền mạng hỏng **không** làm Agent mất `Ready` — agent vẫn chạy, chỉ là không ra được mạng. Phải xem ô này riêng.

> **Docs nói khác:** trang khái niệm của docs liệt kê 4 ô kiểm (`Accepted`, `ResolvedRefs`, `Compatible`, `Ready`). Thực tế có **5** — thêm `EgressPoliciesApplied`, ô này chỉ được tả ở trang về quyền mạng.

Lệnh xem nhanh mọi ô kiểm của một Agent (lệnh chỉ đọc; các lab dùng hàm `cond` làm đúng việc này):

```bash
kubectl -n kagent get agents.api.kagent.dev lab12-agent \
  -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'
```

### Xoá và tạo lại Agent

- Xoá Agent **không** xoá các cuộc trò chuyện của nó: Session đang có vẫn sống, vẫn dùng bản in cũ và vẫn xoá được sau đó.
- Tạo lại Agent cùng tên là một vị trí **mới**, không thừa hưởng bản in thành công của Agent cũ.

**Bằng chứng:** ✅ lab 12 — trạng thái khoẻ như trên (5 ô kiểm); `Accepted` luôn `True`; 2 phiếu sai cú pháp bị chặn lúc gửi; các lỗi `ReferenceResolutionFailed`, `WorkerPoolNotFound`, `ActorTemplateInvalid` đúng nguyên văn; xoá Agent thì Session vẫn `READY`. ✅ lab 11 — cũng thấy 5 ô kiểm. ✅ lab 13 — `inline` không tạo phiếu AgentTemplate. ✅ lab 34 — quyền mạng hỏng không làm mất `Ready`. 📄 — tạo lại Agent cùng tên là danh tính mới.

**Kiểm chứng:** docs [`about/core-concepts#agent`](../upstream/1.0.1/docs/about/core-concepts.md#agent), [`agents/egress-policies`](../upstream/1.0.1/docs/agents/egress-policies.md) · lab [12](../labs/12-agent-dau-tien/) bước A, C, D, [13](../labs/13-prompt-va-template/), [34](../labs/34-egress-policy/) bước F.

---

<a id="revision"></a>

## 5. Revision — vì sao sửa agent không làm hỏng cuộc trò chuyện đang diễn ra

> **Nói đơn giản.** Giả sử 50 người đang nói chuyện với một agent và bạn sửa lời dặn. Nếu thay đổi áp ngay vào mọi cuộc trò chuyện, agent có thể đổi tính cách giữa chừng; tệ hơn, cấu hình mới lỗi sẽ làm hỏng cả 50 cuộc. kagent tránh chuyện đó bằng **bản in đóng dấu**: mỗi lần cấu hình thay đổi là in một bản mới, bản cũ không bao giờ bị sửa. Cuộc trò chuyện nào bắt đầu với bản in nào thì dùng bản đó tới cuối.

### Cụ thể hơn

```mermaid
flowchart LR
    C1["Cấu hình v1<br>(Agent + bản mô tả + quy chế<br>+ ConfigMap, ModelConfig…)"] -->|"lấy dấu vân tay SHA-256"| R1["Revision R1<br>ActorTemplate lab12-agent-13357ec36df9"]
    C2["Cấu hình v2<br>(sửa lời dặn)"] -->|"lấy dấu vân tay SHA-256"| R2["Revision R2<br>ActorTemplate mới"]
    R1 --> S1["Session A<br>(bắt đầu trước khi sửa)"]
    R2 --> S2["Session B<br>(bắt đầu sau khi sửa)"]
```

1. Quản đốc **gom** Agent cùng mọi thứ nó gọi tới (bản mô tả, quy chế, ModelConfig, ConfigMap chứa lời dặn, Secret, MCP server, skill…) thành một cấu hình hoàn chỉnh.
2. Nó tính **SHA-256** của cấu hình đó — một **"dấu vân tay"** dài 64 ký tự: nội dung khác một chữ là dấu vân tay khác hẳn. Dấu vân tay này chính là **revision**. Ví dụ lab 12: revision `13357ec36df97f2a…`, và **ActorTemplate** (khuôn đúc phòng, trên Agent Substrate) tương ứng tên `lab12-agent-13357ec36df9` — tên Agent cộng 12 ký tự đầu của dấu vân tay.
3. Nó tạo một ActorTemplate cho revision đó. ActorTemplate **không sửa được**: Agent Substrate từ chối mọi chỉnh sửa.
4. Agent Substrate dựng **phòng mẫu** — gọi là **golden snapshot**: chạy thử chương trình agent một lần rồi chụp lại trạng thái ban đầu. Mọi phòng (Actor) của revision này đều đúc từ phòng mẫu đó. Dựng xong thì ô `Ready=True` với dòng `ActorTemplate golden snapshot is ready`.
5. Agent ghi `latestSuccessfulRevision` = revision vừa dựng xong.
6. Mỗi Session khi mở sẽ **ghim** revision thành công gần nhất lúc đó và dùng nó tới cuối. Sửa cấu hình về sau chỉ ảnh hưởng Session mở sau.

Vì revision là dấu vân tay của nội dung:

- **Trả cấu hình về đúng như cũ** → dấu vân tay trùng bản cũ → kagent dùng lại ngay, không phải dựng lại (62–63 mili giây).
- **Thay đổi mà nội dung thật không đổi** thì không sinh revision mới. Ví dụ đổi bộ tóm tắt từ "mặc định" sang trỏ thẳng ModelConfig mặc định: kết quả gom lại y hệt, revision giữ nguyên.
- **Sửa nội dung một thứ được gọi tới** cũng sinh revision mới dù phiếu Agent không đổi một chữ: kagent theo dõi cả các ConfigMap và Secret đó. Đổi ConfigMap chứa lời dặn → revision mới sau 13,9 giây; đổi ConfigMap chứa khuôn câu trả lời → revision mới trong khi số phiên bản của chính phiếu Agent (`metadata.generation`) vẫn là 1.

Những thay đổi đã thấy sinh revision mới: sửa AgentTemplate; sửa Harness (bật trí nhớ dài hạn, đổi hạn lưu trí nhớ, nén cuộc trò chuyện, bộ tóm tắt); đổi phiên bản skill; đổi ConfigMap lời dặn hay khuôn câu trả lời; cả giá trị cài đặt chung như tắt dụng cụ `bash`.

### Cấu hình mới bị lỗi thì sao

Revision mới dựng thất bại (lời dặn lỗi, khuôn câu trả lời hỏng) thì `desiredRevision` đổi nhưng `latestSuccessfulRevision` **giữ nguyên**. Session mới vẫn được mở từ bản in tốt gần nhất — sự cố không lan sang người dùng mới.

```mermaid
flowchart LR
    R1["R1 dựng xong"] --> R2["R2 dựng xong<br>= latestSuccessfulRevision"] --> R3["R3 dựng hỏng<br>= desiredRevision"]
    R2 -.->|"Session mới vẫn mở từ R2"| S["Session mới"]
    R3 -.->|"sửa cấu hình → R4"| R4["R4 dựng xong<br>→ thành latestSuccessfulRevision"]
```

### Mất bao lâu

- Dựng một revision khi không có gì dựng song song: **4–15 giây**.
- Agent mới tới `Ready`: thường vài giây (lab 12: 7,6 giây). Agent **đầu tiên** sau khi cài lại cluster lâu hơn, tới khoảng 36 giây, vì máy phải tải image về lần đầu.
- ActorTemplate cũ được dọn khi không còn Agent hay Session nào dùng tới revision của nó.

**Bằng chứng:** ✅ lab 12 — revision `13357ec3…` và tên ActorTemplate `lab12-agent-13357ec36df9`; `Ready` sau 7,6 s. ✅ lab 13 — Session cũ giữ lời dặn cũ; đổi ConfigMap → revision mới sau 13,9 s; trả về như cũ → dùng lại sau 62–63 ms; dựng riêng 4,3 s, 13,9 s, 4,3 s, 14,9 s. ✅ lab 25 — đổi ConfigMap khuôn trả lời: revision mới, `generation` vẫn 1; khuôn hỏng thì Session mới vẫn chạy bản tốt. ✅ lab 27 — đổi bộ tóm tắt tương đương không sinh revision. ✅ lab 20, 23, 26 — tắt `bash`, đổi skill, bật trí nhớ đều sinh revision. ✅ lab 10, 12 — agent đầu tiên sau cài lại tới ~36 s. 📄 — ActorTemplate cũ được dọn khi không còn ai dùng.

**Kiểm chứng:** docs [`about/core-concepts#session`](../upstream/1.0.1/docs/about/core-concepts.md#session) (đoạn về revision), [`about/architecture/agent-substrate#actortemplate`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md#actortemplate), [`about/substrate-runtime/suspend-and-resume#golden-and-per-actor-snapshots`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md#golden-and-per-actor-snapshots) · lab [13](../labs/13-prompt-va-template/) bước B–D, [25](../labs/25-structured-output/), [27](../labs/27-context-compaction/) bước E.

---

<a id="session"></a>

## 6. Session — một cuộc trò chuyện

> **Nói đơn giản.** Session là **một cuộc trò chuyện** giữa một khách với một vị trí (Agent). Mỗi lần bạn bắt đầu chủ đề mới là một Session mới. Khác với ba loại phiếu ở trên (nằm trong sổ cái của Kubernetes), Session nằm trong **sổ sách riêng của kagent** — một cơ sở dữ liệu PostgreSQL. Vì vậy quyền trên Session do kagent quyết định, không phải do Kubernetes.

### Cụ thể hơn

Session **không** phải tài nguyên Kubernetes (không có phiếu YAML, không nằm trong etcd — sổ cái của Kubernetes). Nó được tạo qua API của kagent và lưu trong **PostgreSQL** (một cơ sở dữ liệu — cuốn sổ sách có bảng biểu) cùng lịch sử câu hỏi, chia sẻ, điểm lưu.

Việc tách này kéo theo **hai "cửa" kiểm soát quyền** khác nhau:

```mermaid
flowchart LR
    subgraph K["Cửa Kubernetes — RBAC quyết định"]
        U1["kubectl, Helm, GitOps"] --> API["Kubernetes API server"] --> ETCD[("etcd<br>Harness, AgentTemplate, Agent")]
    end
    subgraph G["Cửa kagent — kagent tự kiểm"]
        U2["kagent CLI, giao diện web, A2A, MCP"] --> CTRL["kagent controller<br>cổng 8083"] --> PG[("PostgreSQL<br>Session, câu hỏi, chia sẻ")]
    end
    CTRL -.->|"đọc Agent để biết revision"| API
```

- Tạo/sửa Harness, AgentTemplate, Agent là việc của Kubernetes, do **RBAC** (thẻ ra vào — [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#quyen)) quyết định.
- Mở, chia sẻ, xoá Session và trò chuyện là việc của kagent, do **phần xác thực và phân quyền của kagent** quyết định — độc lập với việc ai được `kubectl apply`.

Bản cài mặc định chạy ở chế độ `insecure` (không an toàn): người gọi **tự khai** mình là ai bằng một dòng `X-User-Id` gửi kèm, kagent tin luôn. Hệ quả và cách sửa ở chương 10.

### Dùng Session

```bash
# Mở một cuộc trò chuyện với agent lab12-agent — in ra mã của Session (mất khoảng 0,1 giây)
kagent agent session create --agent lab12-agent -o json | jq -r '.session.id'
# 01a22890-c137-72de-b7e4-14db13265d19

# Gửi một câu hỏi (một "lượt") vào cuộc trò chuyện đó
kagent agent invoke --session 01a22890-c137-72de-b7e4-14db13265d19 --task "Say hi in Vietnamese"
# Xin chào!                              (cả lượt mất 1,3 giây)

kagent agent session list                # liệt kê: mã, agent, trạng thái, lúc tạo
kagent agent session delete 01a22890-c137-72de-b7e4-14db13265d19
```

`kagent` là công cụ dòng lệnh của kagent. Nếu trên máy bạn chưa mở đường dây nóng tới controller (port-forward cổng 8083 — [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#service)), nó tự mở một đường tạm cho từng lệnh.

**Người gọi nhắm vào Agent, không nhắm vào Session.** Session nói chuyện qua giao thức **A2A** (Agent2Agent — "ngôn ngữ chung" để chương trình và agent gọi nhau): gọi qua web thì gửi tới địa chỉ `/agents/{namespace}/{tên-agent}`; gọi qua gRPC (một kiểu gọi hàm qua mạng) thì ghi `namespace/tên` vào ô `tenant`. Mã của Session chính là `contextId` (mã ngữ cảnh) của A2A:

```mermaid
sequenceDiagram
    participant C as Người gọi
    participant G as kagent (A2A)
    C->>G: tin nhắn gửi /agents/kagent/lab12-agent, không kèm contextId
    G-->>C: trả lời, kèm contextId = mã của một Session mới
    C->>G: tin nhắn kèm đúng contextId đó
    G-->>C: trả lời tiếp trong cùng cuộc trò chuyện
```

### Vòng đời

- **Trạng thái luôn là `READY`** suốt đời Session, kể cả khi phòng bên dưới đang được trả — chuyện phòng là việc của tầng dưới, không phải của Session.
- **Tự hết hạn:** Session không có câu hỏi nào trong 7 ngày bị xoá (giá trị cài đặt `config.sessions.idleTtl`; `0s` để tắt). Lab 14 đặt 120 giây: Session bị xoá sau 121–136 giây; các lượt chia sẻ của nó bị xoá theo.
- **Xoá tay:** chỉ xoá được khi không có câu hỏi nào đang chạy; thêm `--force` để huỷ câu đang chạy (câu đó được ghi `Session deleted while the turn was active.`). Ngay sau một lượt, Session còn bận cất đồ vào kho — xoá lúc đó bị từ chối **kể cả có `--force`**, báo `session has an active checkpoint or idle lifecycle operation`; chờ vài giây rồi xoá lại. Các lab dùng hàm `del` tự thử lại.
- **Ai thấy Session:** Session gắn với người tạo; người khác liệt kê không thấy. Nhưng ở chế độ `insecure`, ai khai thêm cờ `allCreators: true` cũng liệt kê được Session của mọi người. Cách chia sẻ chỉ-đọc ở chương 06.

**Bằng chứng:** ✅ lab 12 — mở Session mất 93 ms, lượt "Say hi" mất 1,3 s. ✅ lab 14 — mở Session 103 ms; Session hết hạn sau 121–136 s (4 lần đo), chia sẻ bị xoá theo; `allCreators: true` thấy Session của admin. ✅ lab 11 — xoá ngay sau một lượt bị từ chối kể cả `--force`; CLI tự mở port-forward khi cổng 8083 trống. ✅ lab 30 — Session luôn `READY`. 📄 — câu bị huỷ được ghi `Session deleted while the turn was active.`

**Kiểm chứng:** docs [`about/core-concepts#session`](../upstream/1.0.1/docs/about/core-concepts.md#session), [`about/architecture/kagent#two-authorization-planes`](../upstream/1.0.1/docs/about/architecture/kagent.md#two-authorization-planes) · lab [11](../labs/11-modelconfig/), [12](../labs/12-agent-dau-tien/) bước B, [14](../labs/14-vong-doi-session/).

---

<a id="actor"></a>

## 7. Actor — phòng làm việc riêng có khoá

> **Nói đơn giản.** Mỗi cuộc trò chuyện có một **căn phòng riêng có khoá**, nơi agent làm việc cho riêng cuộc đó: có bàn làm việc (ổ đĩa), có ngăn kéo được cất giữ (`/data`). Căn phòng nằm trong một **toà nhà** dùng chung (Worker). Trả lời xong một lượt là agent **cất đồ trong ngăn kéo vào kho và trả phòng**; câu hỏi tiếp theo tới thì **lấy đồ từ kho ra, mở một phòng** — có thể là phòng khác trong toà nhà khác. Đó là Actor.

### Cụ thể hơn

- Tên Actor là `session-<mã Session>`, thuộc một **atespace** trùng tên namespace của Agent (Session của agent trong namespace `kagent` chạy trên Actor ở atespace `kagent`). Atespace giống namespace nhưng là khái niệm riêng của Agent Substrate.
- Actor **không phải Pod**. Nó chạy bên trong một Pod **Worker** dựng sẵn (toà nhà); một Worker chứa nhiều Actor cùng lúc, mỗi Actor một sandbox riêng — tường ngăn bao quanh từng phòng, không phải quanh cả toà nhà:

```mermaid
flowchart TB
    subgraph N["Node worker (nhà xưởng)"]
        subgraph W["Pod Worker kagent-default-… (toà nhà)"]
            A1["Actor session-01a2…<br>atespace kagent<br>phòng riêng"]
            A2["Actor session-01a3…<br>atespace kagent<br>phòng riêng"]
            A3["Actor session-01b9…<br>atespace team-a<br>phòng riêng"]
        end
    end
```

Một Worker không thuộc atespace nào; nó chứa Actor của bất kỳ atespace nào được xếp vào. Mỗi Actor thuộc đúng một atespace suốt đời.

### Vòng đời: trả phòng sau mỗi lượt

```mermaid
stateDiagram-v2
    [*] --> SUSPENDED: mở Session (phòng tạo sẵn ở trạng thái đã trả)
    SUSPENDED --> RESUMING: có tin nhắn
    RESUMING --> RUNNING: lấy đồ từ kho, mở phòng trên một Worker
    RUNNING --> SUSPENDING: trả lời xong / dừng chờ người
    SUSPENDING --> SUSPENDED: đồ đã cất vào kho, trả phòng
    RUNNING --> CRASHED: toà nhà sập giữa lượt
    SUSPENDED --> DELETING: xoá Session
    DELETING --> [*]
```

1. **Mở Session chưa mở phòng:** Actor được tạo ở trạng thái `SUSPENDED` (đã trả phòng), chưa chiếm toà nhà nào.
2. **Tin nhắn đầu tiên** làm Agent Substrate lấy đồ từ kho và mở phòng trên một Worker còn chỗ (`RESUMING` → `RUNNING`), rồi mới giao tin nhắn.
3. **Hết lượt** — trả lời xong, hoặc dừng chờ người duyệt/trả lời — kagent cho trả phòng **ngay**, không đợi rảnh lâu: chụp đồ trong ngăn kéo cất vào kho, trả chỗ trong toà nhà (`SUSPENDING` → `SUSPENDED`).
4. Tin nhắn tiếp theo lặp lại bước 2. Không ai phải "đánh thức" phòng: kagent chuyển tin nhắn, Agent Substrate tự mở phòng rồi giao.
5. Toà nhà sập **giữa lượt** (máy hỏng, Pod Worker bị xoá cưỡng bức) → Actor `CRASHED`; kagent không tự cứu, phải gọi lệnh khôi phục `RevertSession` hoặc mở Session mới (chương 11).

### Mở phòng lại thì còn gì

Bản chụp mà kagent cất vào kho gọi là **snapshot**, và kagent chỉ chụp **ngăn kéo `/data`** (kiểu chụp `Data`). Mọi thứ khác bị bỏ. Nên "mở phòng lại" thực chất là **dựng phòng mới từ image rồi bỏ đồ trong ngăn kéo vào**:

| Thứ | Còn sau khi mở lại? | Lab 30 thấy |
|---|---|---|
| File trong `/data` (ví dụ `/data/workspace/…`) | còn | `ben.txt` còn |
| File ở chỗ khác (`/tmp`…) | mất | `tam.txt` mất |
| Chương trình đang chạy, dữ liệu trong RAM | mất | thời gian chạy của máy (`/proc/uptime`) về gần 0 |

Bộ máy của agent biết điều này nên cất mọi thứ một lượt cần vào `/data`: bộ máy `kagent` lưu lịch sử cuộc trò chuyện trong file `/data/sessions.db`; câu hỏi đang chờ người duyệt cũng được cất ở `/data`. Nhờ vậy cuộc trò chuyện nối tiếp được dù chương trình đã khởi động lại. Agent Substrate có kiểu chụp `Full` (giữ cả RAM) nhưng kagent không dùng.

### Cái giá của việc trả phòng

Mỗi tin nhắn trả đúng một lần mở phòng:

- Mở phòng: một nửa số lần dưới **160–170 mili giây** (gọi là p50), 95 % số lần dưới **184 mili giây** (p95). Cất đồ khi trả phòng: p50 51–55 mili giây.
- So với thời gian model suy nghĩ (thường vài giây), phần này gần như không đáng kể. Cuộc trò chuyện đang rảnh không tốn CPU hay RAM nào.

### Mở phòng ở toà nhà nào

Docs nói phòng được mở ở **toà nhà nào còn chỗ**, không nhất thiết toà cũ. Thực tế đo được tinh tế hơn:

```mermaid
flowchart TB
    M["Tin nhắn mới cho Session"] --> Q{"Nhà xưởng đang giữ bản sao<br>đồ của phòng còn nhận được?"}
    Q -->|"có — thường gặp"| L["Mở phòng ở đó<br>dùng bản sao tại chỗ, khoảng 0,2 s"]
    Q -->|"không — nhà xưởng bị khoá hoặc hỏng"| D["Mở ở nhà xưởng khác<br>lấy đồ từ kho chung"]
    D --> I{"Nhà xưởng mới đã có<br>sẵn image của agent?"}
    I -->|"có"| F["khoảng 0,2 s"]
    I -->|"không"| S["tải image trước: khoảng 7 s"]
```

- Agent Substrate **ưu tiên nhà xưởng còn giữ bản sao tại chỗ** của đồ trong phòng: khu có 2 toà nhà ở 2 nhà xưởng thì mọi lượt vẫn về toà cũ.
- Chỉ khi nhà xưởng đó không nhận được (bị khoá lại để bảo trì), phòng mới được mở ở nhà xưởng khác, lấy đồ từ kho chung: 0,21–0,27 giây nếu nhà xưởng mới đã có image của agent, 7,1 giây nếu phải tải image.

Chi tiết về toà nhà, khu nhà, điểm lưu và tách nhánh cuộc trò chuyện ở chương 07.

**Bằng chứng:** ✅ lab 30 — mở Session thì Actor `ACTOR_STATE_SUSPENDED <none>`; trong lượt `ACTOR_STATE_RUNNING kagent/kagent-default-679c58c6cb-xmr5j`; `/data` còn, `/tmp` mất, `/proc/uptime` về gần 0; mở phòng p50 160–170 ms, p95 184 ms; cất đồ p50 51–55 ms (≥ 24 lượt mỗi vòng). ✅ lab 35 — lịch sử trò chuyện ở `/data/sessions.db` (log Worker); phòng bám nhà xưởng cũ; mở ở nhà xưởng khác 0,21–0,27 s hoặc 7,1 s khi phải tải image. ✅ lab 28 — Worker sập giữa lượt → `CRASHED`, khôi phục bằng `RevertSession`. 📄 — câu hỏi đang chờ duyệt được cất ở `/data`.

**Kiểm chứng:** docs [`about/core-concepts#actor`](../upstream/1.0.1/docs/about/core-concepts.md#actor), [`about/substrate-runtime/suspend-and-resume`](../upstream/1.0.1/docs/about/substrate-runtime/suspend-and-resume.md) (mục *What a snapshot captures*, *Suspension between turns*), [`about/architecture/agent-substrate#atespaces`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md#atespaces) · lab [30](../labs/30-suspend-checkpoint-fork/) bước A–D, [35](../labs/35-workerpool-sandbox-class/) bước C, [28](../labs/28-scheduled-runs/) bước H.

---

<a id="tinh-toan-danh-tinh-co-lap"></a>

## 8. Ba thứ căn phòng mang lại: chỗ làm việc, danh tính, tường ngăn

> **Nói đơn giản.** Căn phòng (Actor) cho agent ba thứ. **Chỗ làm việc**: một phần sức máy của toà nhà, trả lại khi rảnh. **Danh tính**: một tấm thẻ không giả được, phòng bảo vệ ở cổng ra nhìn thẻ để quyết định cho đi đâu — và chính phòng bảo vệ giữ chìa khoá (API key), nên agent không bao giờ cầm chìa. **Tường ngăn**: phòng này không nhìn sang được phòng kia, và mọi việc nguy hiểm agent làm đều bị giữ trong phòng.

### Chỗ làm việc

Actor chiếm một chỗ trên Worker khi đang chạy và trả chỗ khi ngủ, nên một khu vài toà nhà phục vụ được rất nhiều cuộc trò chuyện. Hai giới hạn:

- Mỗi Worker khai báo nhận tối đa **1000 Actor**.
- Nhưng mỗi Actor **đang chạy** giữ **1 CPU và 1 GiB RAM** (giá trị cài đặt `config.runtimeDefaults`, ghi vào mọi ActorTemplate). Trên máy homelab khoảng 3 CPU / 3 GB, một Worker chỉ chạy được **2** Actor cùng lúc; cái thứ ba phải chờ. Actor đang ngủ không tính.

> **Docs nói khác:** trang vận hành của docs (`operations/tune-agent-substrate`) nói ActorTemplate do kagent tạo **không** ghi CPU/RAM; trang kiến trúc nói **có**. Thực tế có. Bảng thuật ngữ của docs còn nói mỗi Worker chứa tối đa **1** Actor — sai, Worker chạy nhiều Actor cùng lúc.

### Danh tính

Mỗi Actor có một **chứng chỉ** riêng (giấy tờ điện tử không giả được — bài nhập môn 4 về mạng và bảo mật sẽ nói kỹ), gắn với atespace của nó. Mọi kết nối đi ra ngoài phải qua **egress gateway** (phòng bảo vệ cổng ra) của Agent Substrate; phòng bảo vệ quyết định cho đi hay chặn dựa trên chứng chỉ đó, không dựa trên lời khai trong yêu cầu — nên agent không giả làm agent khác được.

Cũng nhờ phòng bảo vệ mà **API key không bao giờ vào tay agent**:

```mermaid
flowchart LR
    subgraph W["Worker (toà nhà)"]
        A["Actor — phòng của agent<br>GOOGLE_API_KEY = kagent-credential-injected"]
    end
    A -->|"yêu cầu + chìa giả + thẻ của phòng"| G["Egress gateway<br>phòng bảo vệ cổng ra"]
    K[("Secret kagent-gemini<br>két sắt giữ chìa thật")] -.->|"phòng bảo vệ lấy chìa"| G
    G -->|"đã thay chìa giả bằng chìa thật"| M["API Gemini"]
    G -.->|"nơi không được phép: chặn"| X["địa chỉ khác"]
```

Agent gửi yêu cầu kèm một **chìa giả** (`kagent-credential-injected`); phòng bảo vệ thay bằng chìa thật khi yêu cầu đi qua. Lab 11 kiểm từ ba phía: khuôn phòng chỉ chứa chìa giả, quy định của phòng bảo vệ chỉ ghi "lấy chìa ở két nào" chứ không ghi giá trị, và chính agent tự in biến môi trường ra cũng chỉ thấy chìa giả. Chương 04 và 08 nói kỹ.

### Tường ngăn

Mỗi Actor một sandbox, một ổ đĩa và một ngăn kéo `/data` riêng. Hai cuộc trò chuyện của cùng một Agent không thấy file của nhau, kể cả khi ở chung một toà nhà. Sandbox còn chắn các **lời gọi hệ thống** (system call — yêu cầu chương trình gửi tới lõi hệ điều hành) không cho chạm thẳng vào lõi của máy chủ — quan trọng vì agent chạy những lệnh do model tự chọn. Mặc định là **gVisor** (một "lõi hệ điều hành giả" chạy thay cho lõi thật); khu nhà có thể chọn **microVM** (máy ảo siêu nhỏ, cách ly mạnh hơn). gVisor cần máy chủ bật **user namespace** (một tính năng của Linux) — docs không nhắc, mà Talos Linux tắt sẵn, nên trước khi bật, agent không bao giờ `Ready`.

**Bằng chứng:** ✅ lab 35 — Worker khai `capacity.actors: 1000`. ✅ lab 12 — ActorTemplate có `cpuMillicores 1000`, `memoryBytes 1073741824`. ✅ lab 33 — một Worker trên máy ~3 CPU / 3 GB chạy được 2 Actor, cái thứ ba kẹt `CREATING`; nhiều Actor chạy chung một Worker. ✅ lab 11 — chìa thật không vào agent, kiểm từ ba phía. ✅ lab 10 — gVisor cần user namespace, Talos tắt sẵn. 📄 — phòng bảo vệ quyết định dựa trên chứng chỉ, không dựa trên nội dung yêu cầu.

**Kiểm chứng:** docs [`about/core-concepts#compute-identity-and-isolation`](../upstream/1.0.1/docs/about/core-concepts.md#compute-identity-and-isolation), [`about/architecture/agent-substrate#worker-capacity`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md#worker-capacity), [`#actor-placement`](../upstream/1.0.1/docs/about/architecture/agent-substrate.md#actor-placement) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [11](../labs/11-modelconfig/), [12](../labs/12-agent-dau-tien/) bước B, [33](../labs/33-sandbox/), [35](../labs/35-workerpool-sandbox-class/) bước A.

---

<a id="subagent"></a>

## 9. Subagent — chuyên gia ngồi chung phòng

> **Nói đơn giản.** Một agent làm việc chung có thể chuyển phần việc chuyên môn cho một **chuyên gia**. Với kagent, chuyên gia này **ngồi chung phòng** với agent chính và — điểm hay bị hiểu nhầm — khi được chuyển việc, chuyên gia **nói chuyện thẳng với khách luôn**, agent chính không nói tiếp. Muốn agent chính hỏi chuyên gia rồi tự trả lời khách thì dùng cách thứ hai: **gọi điện sang phòng khác**.

### Cụ thể hơn

Một mục trong `spec.tools` có thể trỏ tới **một AgentTemplate khác** thay vì một MCP server (`tools[].subAgent.templateRef`, cùng namespace):

- Bản mô tả của chuyên gia được biên dịch theo quy chế của agent chính và chạy **trong chính phòng của agent chính** — không có phòng thứ hai, không cần phiếu Agent riêng cho chuyên gia.
- Chỉ lồng **một cấp**: chuyên gia không gọi thêm chuyên gia khác.

```mermaid
sequenceDiagram
    participant U as Khách
    participant P as Agent chính
    participant S as Chuyên gia (chung phòng)
    U->>P: câu hỏi
    P->>S: chuyển cho chuyên gia
    S-->>U: chuyên gia trả lời thẳng, agent chính không nói tiếp
```

> **Docs nói khác:** trang khái niệm của docs tả agent chính "nhận câu trả lời rồi làm tiếp". Trang ví dụ `agent-delegation` lại nói chuyên gia **nhận luôn cuộc trò chuyện**. Thực tế đúng như trang ví dụ: chuyên gia trả lời thẳng khách; câu hỏi cần hai chuyên gia dừng lại ở chuyên gia đầu tiên.

Muốn kết quả **quay về** agent chính thì dùng dụng cụ `invoke_agent` của MCP server `kagent-api` (bản cài có sẵn) — tức là **gọi điện sang phòng khác**: agent được gọi chạy trong cuộc trò chuyện và căn phòng **riêng**, rồi trả kết quả về cho agent gọi:

```mermaid
sequenceDiagram
    participant U as Khách
    participant P as Agent gọi
    participant K as MCP server kagent-api
    participant B as Agent được gọi (Session và phòng riêng)
    U->>P: câu hỏi
    P->>K: dùng dụng cụ invoke_agent
    K->>B: mở cuộc trò chuyện mới, gửi câu hỏi
    B-->>K: kết quả
    K-->>P: kết quả
    P-->>U: agent gọi tổng hợp rồi trả lời
```

Hai cách này so sánh kỹ ở chương 05.

**Bằng chứng:** ✅ lab 22 — chuyên gia trả lời thẳng, câu cần hai chuyên gia dừng ở chuyên gia đầu; chỉ có một phòng; `invoke_agent` trả kết quả về sau 3,5 s và dùng 2 phòng.

**Kiểm chứng:** docs [`about/core-concepts#subagent-tools`](../upstream/1.0.1/docs/about/core-concepts.md#subagent-tools), [`examples/agent-delegation`](../upstream/1.0.1/docs/examples/agent-delegation.md) · lab [22](../labs/22-subagent/) bước B, E.

---

<a id="vong-doi"></a>

## 10. Ghép lại: một vòng đời đầy đủ

Toàn bộ lab 12 nhìn theo thời gian (số đo ngày 2026-11-30):

```mermaid
sequenceDiagram
    participant U as Bạn (kubectl, kagent CLI)
    participant C as kagent controller
    participant DB as PostgreSQL
    participant S as Agent Substrate
    participant W as Worker (toà nhà dựng sẵn)
    U->>C: kubectl apply Harness + AgentTemplate + Agent
    C->>S: tạo ActorTemplate cho revision 13357ec3…
    S->>W: dựng phòng mẫu (golden snapshot)
    C-->>U: Agent Ready (7,6 giây)
    U->>C: mở Session
    C->>DB: ghi Session vào sổ
    C->>S: tạo Actor session-… (đang ở trạng thái đã trả phòng)
    C-->>U: mã Session (93 mili giây)
    U->>C: hỏi "Say hi in Vietnamese"
    C->>S: chuyển tin nhắn
    S->>W: mở phòng (khoảng 0,17 giây)
    W-->>U: "Xin chào!" (cả lượt 1,3 giây)
    S->>S: hết lượt: cất đồ vào kho, trả phòng
```

1. Gửi ba phiếu → quản đốc gom lại, tính revision, tạo ActorTemplate; Agent Substrate dựng phòng mẫu → `Ready` sau 7,6 giây.
2. Mở Session → một dòng trong sổ PostgreSQL và một Actor ở trạng thái đã trả phòng → 93 mili giây.
3. Hỏi → Agent Substrate mở phòng trên một Worker, bộ máy trong phòng gọi model qua phòng bảo vệ cổng ra, trả lời → 1,3 giây cả lượt.
4. Hết lượt → đồ trong ngăn kéo được cất vào kho, phòng được trả.
5. Sửa lời dặn → revision mới, ActorTemplate mới; Session vừa rồi vẫn trả lời theo lời dặn cũ, Session mở sau mới theo lời dặn mới.
6. Xoá Agent → Session cũ vẫn còn, vẫn xoá được.

Thành phần nào làm từng bước (controller, `ate-api`, atelet, egress gateway…) ở chương 02.

**Bằng chứng:** ✅ lab 12 (vòng 4) — các số đo 7,6 s, 93 ms, 1,3 s; xoá Agent không xoá Session. ✅ lab 13 — Session cũ giữ lời dặn cũ. ✅ lab 30 — mở phòng ~0,17 s.

---

<a id="crd-va-doi-tuong"></a>

## 11. Thứ khai báo bằng phiếu và thứ tạo qua API

> **Nói đơn giản.** Có hai loại "đồ vật" trong kagent. Loại thứ nhất là **phiếu yêu cầu** (CRD): viết thành file, lưu trong git, gửi bằng `kubectl` — giống quy định của công ty. Loại thứ hai là **sổ sách hằng ngày** (cuộc trò chuyện, lịch chạy, chia sẻ): tạo qua API của kagent, lưu trong cơ sở dữ liệu — không viết sẵn thành file được.

```mermaid
flowchart LR
    subgraph E["etcd — khai báo bằng phiếu, lưu git được"]
        C1["Harness, AgentTemplate, Agent<br>ModelConfig, RemoteMCPServer<br>EgressPolicy, SandboxTemplate"]
        C2["WorkerPool, SandboxConfig"]
    end
    subgraph P["PostgreSQL của kagent — tạo qua API"]
        D1["Session, Checkpoint, Sandbox<br>ScheduledRun, Share, Memory"]
    end
    subgraph S["Agent Substrate — nội bộ"]
        D2["ActorTemplate, Actor, Tag, Atespace"]
    end
    C1 -->|"controller biên dịch"| D2
    D1 -->|"mỗi Session, mỗi Sandbox một Actor"| D2
```

| Loại | Gồm | Quản lý bằng | Lưu git được? |
|---|---|---|:---:|
| Phiếu của kagent (`api.kagent.dev/v1alpha3`) | Harness, AgentTemplate, Agent, ModelConfig, ModelProviderConfig, RemoteMCPServer, EgressPolicy, SandboxTemplate | `kubectl`, Helm, Argo CD… | có |
| Phiếu của Agent Substrate (`ate.dev/v1`) | WorkerPool (theo namespace); SandboxConfig, CSIDriverConfig (toàn cluster) | như trên | có |
| Sổ sách của kagent (PostgreSQL) | Session, Checkpoint/Fork, Sandbox, ScheduledRun, Share, Memory | CLI, giao diện web, gRPC, A2A, MCP | **không** |
| Đồ nội bộ của Agent Substrate | ActorTemplate, Actor, Tag, Atespace | chỉ xem qua `kubectl ate` hoặc API `SystemService` của controller | không |

Hệ quả thực tế: những thứ ở hàng thứ ba không khai báo trong git được — ví dụ lịch chạy định kỳ phải tạo qua API. Tra cứu từng loại phiếu ở chương 12.

**Bằng chứng:** ✅ lab 28 — lịch chạy định kỳ không có CRD, phải tạo qua gRPC.

---

## Tóm tắt

- **Harness** = quy chế làm việc (bộ máy, image, khu nhà Worker, kho hồ sơ); **AgentTemplate** = bản mô tả công việc (model, lời dặn, dụng cụ); **Agent** = vị trí đã giao việc, có 5 ô kiểm sức khoẻ — ô hỏng đầu tiên ghi lý do thật.
- Quản đốc biên dịch Agent thành **revision** = dấu vân tay SHA-256 của cấu hình; mỗi revision một **ActorTemplate** không sửa được, có phòng mẫu. Session ghim revision lúc mở, nên sửa agent không làm hỏng cuộc trò chuyện đang diễn ra.
- **Session** là cuộc trò chuyện, nằm trong sổ PostgreSQL của kagent, quyền do kagent quyết định (không phải RBAC); luôn `READY`.
- **Actor** là phòng riêng có khoá của một Session, được trả sau mỗi lượt; mở lại là dựng phòng mới và bỏ đồ trong ngăn kéo `/data` vào (~0,17 giây). Chỉ `/data` được giữ.
- Căn phòng cho agent chỗ làm việc (1 CPU / 1 GiB khi chạy), danh tính (chứng chỉ; chìa khoá thật nằm ở phòng bảo vệ cổng ra) và tường ngăn (gVisor).
- Subagent ngồi chung phòng và **nhận luôn cuộc trò chuyện**; muốn nhận kết quả về thì "gọi điện sang phòng khác" bằng `invoke_agent`.

**Đọc tiếp:** [chương 02 — Kiến trúc](02-kien-truc.md): các thành phần làm từng bước trên và đường đi của một tin nhắn.
