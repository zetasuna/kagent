# 05 — Tool, MCP, subagent, skill

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Số đo và hành vi lấy từ lab 20–23 trên homelab.

**Đọc xong chương này bạn trả lời được**

1. Agent có những loại "tay chân" nào, cái nào chạy ở đâu, có quyền gì.
2. Tool server cài sẵn mạnh tới mức nào và thu hẹp nó ra sao.
3. Gắn một MCP server vào agent thế nào, credential của server đi đường nào, hỏng thì trông ra sao.
4. Subagent và `invoke_agent` khác nhau ở đâu, khi nào dùng cái nào.
5. Skill và plugin là gì, nguồn nào dùng được ở bản 1.0.1.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md) (AgentTemplate, Actor), [chương 02](02-kien-truc.md#mang) (egress).

---

<a id="tong-quan"></a>

## 1. Bức tranh chung

Một agent có bốn nguồn năng lực, khai báo ở AgentTemplate (trừ tool built-in luôn có sẵn):

```mermaid
flowchart LR
    M["Model"] --> L["Vòng lặp agent<br>trong Actor"]
    subgraph IN["Chạy bên trong sandbox của agent"]
        B["Tool built-in<br>bash, read_file, write_file…"]
        SK["Skill<br>thư mục hướng dẫn + script, gắn ở /skills"]
        SUB["Subagent<br>AgentTemplate khác, chung Actor"]
    end
    subgraph OUT["Chạy bên ngoài, gọi qua egress gateway"]
        MCP["MCP server<br>RemoteMCPServer: kagent-tool-server,<br>server tự dựng, DeepWiki…"]
        KAPI["MCP kagent-api<br>invoke_agent → agent khác, Actor riêng"]
    end
    L --> B
    L --> SK
    L --> SUB
    L -->|"egress gateway"| MCP
    L -->|"egress gateway"| KAPI
```

Ranh giới quan trọng nhất là **trong hay ngoài sandbox**:

- Tool built-in, skill, subagent chạy **trong** sandbox của agent: chỉ đụng được filesystem và `/data` của chính Actor đó, không có quyền Kubernetes.
- MCP server chạy **ngoài**, ở đâu đó trong cluster hoặc Internet: quyền của tool là quyền của **server**, không phải của agent. Agent chỉ tới được server khi egress cho phép — và kagent tự cho phép mọi server mà AgentTemplate gắn.

**Kiểm chứng:** docs [`skills-and-mcp/about-tools`](../upstream/1.0.1/docs/skills-and-mcp/about-tools.md) · lab [20](../labs/20-builtin-tools/), [21](../labs/21-remote-mcp-server/).

---

<a id="built-in"></a>

## 2. Tool built-in: luôn có, chạy trong sandbox

Engine `kagent` cho mọi agent 7 tool: `bash`, `read_file`, `write_file`, `edit_file`, `grep_file`, `list_files`, `ask_user` (✅ lab 20). Chúng chạy **bên trong sandbox** của Actor:

- `bash` chạy với uid 65532, không có token ServiceAccount, không có `kubectl` — agent không điều khiển được cluster bằng `bash` (✅ lab 20).
- File tool đọc/ghi được khắp filesystem của sandbox, kể cả `/skills` (mục 7) và `/data` (phần được giữ qua các lượt).
- `ask_user` dừng lượt để hỏi lại người dùng ([chương 06](06-hanh-vi-agent.md)).

Không có field nào trong AgentTemplate hay Harness để tắt riêng từng tool cho một agent. Chỉ tắt được **cho cả bản cài** bằng giá trị Helm `config.runtimeDefaults.builtinTools` (ví dụ `disableBash`, `disableAskUser`). Cấu hình runtime này nằm trong revision, nên đổi nó sinh **revision mới cho mọi Agent**; `bash` biến mất khỏi Session tạo sau (✅ lab 20, 24).

**Kiểm chứng:** docs [`skills-and-mcp/about-tools`](../upstream/1.0.1/docs/skills-and-mcp/about-tools.md), [`reference/tools-ecosystem`](../upstream/1.0.1/docs/reference/tools-ecosystem.md) · lab [20](../labs/20-builtin-tools/) bước G, [24](../labs/24-human-in-the-loop/) bước I.

---

<a id="tool-server"></a>

## 3. kagent-tool-server: 126 tool, quyền cluster-admin

Chart cài sẵn **kagent-tool-server** (Deployment `kagent-tools`) — một MCP server với 126 tool, khai báo sẵn thành RemoteMCPServer `kagent-tool-server`:

| Nhóm (tiền tố) | Số tool |
|---|---:|
| `cilium` | 58 |
| `k8s` | 23 |
| `istio` | 13 |
| `kubescape` | 10 |
| `argo` | 8 |
| `helm` | 6 |
| `prometheus` | 5 |
| `shell`, `mcp`, `datetime` | 1 mỗi loại |

(✅ lab 10, 20 — docs `about/what-is-kagent` ghi 124 tool.) Trong đó 46 tool là tool **ghi** (sửa, xoá, apply).

### Mặc định rất mạnh

Server bind ClusterRole `*/*/*` — tương đương **cluster-admin** (✅ lab 20: `can-i '*' '*'` = yes). Tool `shell` chạy thẳng chương trình (image distroless, không có shell nên không dùng được pipe). Agent được gắn `shell` liệt kê được Secret của mọi namespace và xoá được Deployment, không ai duyệt (✅ lab 20).

```mermaid
flowchart LR
    A["Agent<br>(sandbox, không có quyền gì)"] -->|"gọi tool k8s_delete_resource"| TS["kagent-tool-server<br>ServiceAccount cluster-admin"]
    TS -->|"thực thi bằng quyền của server"| K["Kubernetes API"]
```

Quyền thật nằm ở server: sandbox của agent kín đến đâu thì tool server vẫn làm được mọi việc nó được phép.

### Ba cách thu hẹp

| Cách | Đặt ở | Kết quả đo (✅ lab 20) |
|---|---|---|
| `--read-only` | `kagent-tools.tools.args` | bỏ 46 tool ghi lúc đăng ký, còn **80** tool; ClusterRole **vẫn** cluster-admin |
| `rbac.readOnly` | `kagent-tools.rbac.readOnly: true` | đổi sang ClusterRole `kagent-tools-read-role` chỉ get/list/watch, không đọc Secret, không CRD; tool ghi vẫn hiện nhưng chạy là lỗi `exit status 1` (không kèm chữ `Forbidden`) |
| `enabledTools` | `kagent-tools.tools.enabledTools` | chỉ đăng ký nhóm được chọn; `{k8s}` → 23 tool |

Và ở phía agent: **chọn tool trong binding** (mục 4) — agent `lab20-sre` chỉ có tool đọc thì chẩn đoán được nhưng nói "không có tool để xoá" (✅ lab 20).

Hai điều cần biết khi đổi tool server:

- Thay đổi mất **70–272 s** mới tới được controller (danh sách `discoveredTools` cập nhật chậm) (✅ lab 20).
- Agent trỏ tới tool đã bị bỏ vẫn `Ready=True`; tool đó chỉ lặng lẽ biến mất (✅ lab 20).

**Kiểm chứng:** docs [`reference/tools-ecosystem`](../upstream/1.0.1/docs/reference/tools-ecosystem.md) · lab [20](../labs/20-builtin-tools/) bước A–F · chương [10](10-bao-mat.md) (rủi ro và cứng hoá).

---

<a id="mcp"></a>

## 4. RemoteMCPServer và tool binding

### Khai báo server

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: RemoteMCPServer
metadata:
  name: lab21-mcp
  namespace: kagent
spec:
  description: MCP server tu dung cua lab 21 (cong_hai_so, chao, gio_server)
  url: http://lab21-mcp.lab21.svc.cluster.local:8000/mcp   # tên ĐẦY ĐỦ, xem bẫy bên dưới
  protocol: STREAMABLE_HTTP          # hoặc SSE
  timeout: 30s
```

| Field | Ý nghĩa |
|---|---|
| `description` | bắt buộc — mô tả server (API server từ chối nếu thiếu) |
| `url`, `protocol` | địa chỉ và giao thức (`STREAMABLE_HTTP` hoặc `SSE`; harness `codex` chỉ nhận `STREAMABLE_HTTP`) |
| `timeout` | thời gian chờ mỗi lời gọi |
| `headersFrom` | header gửi kèm: giá trị cố định (`value`) hoặc lấy từ Secret (`valueFrom.type: Secret`) |
| `tokenPassthrough` | chuyển bearer token của người gọi A2A cho server (server phân quyền từng người) |
| `actorJwt` | gateway gắn JWT của Actor (server phân quyền từng agent) |

### Gắn vào agent

```yaml
spec:
  tools:
    - mcp:
        server:
          kind: RemoteMCPServer      # loại duy nhất được nhận
          name: lab21-mcp
        tools:                       # chọn tối đa 50 tool; bỏ trống = mọi tool
          - cong_hai_so
          - chao
        # requireApproval: true      # bắt người duyệt trước mỗi lần gọi (chương 06)
```

Agent trên chỉ thấy `cong_hai_so`, `chao` cùng 7 tool built-in — không thấy `gio_server` dù server có (✅ lab 21).

### Điều gì xảy ra khi bạn gắn một server

```mermaid
sequenceDiagram
    participant C as kagent-controller
    participant S as MCP server
    participant A as Actor (mỗi lượt)
    C->>S: khám phá phía controller (từ pod controller)
    S-->>C: danh sách tool → status.discoveredTools, Accepted=True
    C->>C: biên dịch revision: thêm đích của server vào egress policy
    Note over A: mỗi khi bắt đầu một lượt
    A->>S: khám phá lúc chạy (qua egress gateway)
    S-->>A: danh sách tool, lọc theo binding rồi mới đưa model
    A->>S: gọi tool
```

1. **Khám phá phía controller.** Controller kết nối server, ghi tên tool vào `status.discoveredTools` của RemoteMCPServer (dùng cho UI chọn tool) (✅ lab 21: `lab21-mcp` có `chao,cong_hai_so,gio_server`; DeepWiki 3 tool; kagent-tool-server 126).
2. **Egress tự suy ra.** Đích của server vào thẳng egress policy của Actor, không phải khai báo gì thêm (✅ lab 21: policy có `lab21-mcp.lab21.svc.cluster.local`, `mcp.deepwiki.com`, `kagent-tools…`).
3. **Khám phá lúc chạy.** Mỗi lượt, engine trong Actor tự liệt kê tool của server **từ bên trong sandbox**, lọc theo binding rồi mới đưa model. Server nào không liệt kê được thì bị **bỏ qua cho lượt đó**, các server khác vẫn dùng được, lượt sau thử lại.

### Credential cho MCP server

Header lấy từ Secret được chèn bởi egress gateway — giống key của model, giá trị không vào Actor (✅ lab 21: policy có `x-lab21-token <- ate-secret://…/lab21-mcp-token/token`, ActorTemplate không chứa giá trị, server nhận được header):

```yaml
spec:
  headersFrom:
    - name: X-Lab21-Token
      valueFrom:
        type: Secret
        name: lab21-mcp-token
        key: token
    - name: X-Lab21-Plain
      value: gia-tri-cong-khai
```

### Ba kiểu hỏng lặng lẽ

```mermaid
flowchart TB
    S1["URL dùng tên Service ngắn<br>lab21-mcp.lab21"] --> R1["Controller phân giải được → Accepted=True<br>Sandbox KHÔNG phân giải được → bỏ toolset"]
    S2["Tên tool trong binding viết sai"] --> R2["Agent vẫn Ready, không cảnh báo<br>tool đó biến mất"]
    S3["Server không trả lời"] --> R3["Agent vẫn chạy, bỏ toolset cho lượt đó<br>log Worker: omitting toolset for this invocation"]
    R1 --> F["Model nói không có tool đó<br>— có khi còn BỊA là đã gọi"]
    R2 --> F
    R3 --> F
```

- **Tên Service ngắn** (`http://lab21-mcp.lab21:8000/mcp`): controller chạy trong pod nên phân giải được, RemoteMCPServer báo `Accepted=True`; nhưng sandbox không phân giải tên ngắn — log Worker báo `lookup lab21-mcp.lab21 … no such host` và bỏ toolset. Luôn dùng `….svc.cluster.local` (✅ lab 21).
- **Tên tool sai** trong binding: kagent không đối chiếu với `discoveredTools`; Agent `Ready=True`, không warning, tool lặng lẽ biến mất (✅ lab 21).
- **Server chết**: agent vẫn trả lời, bỏ toolset; model có khi còn **bịa** là đã dùng tool (✅ lab 21).

> **Docs nói khác:** ví dụ `documentation-agent` của docs dùng URL tên ngắn — đúng kiểu sẽ hỏng trong sandbox (✅ lab 21).

Cách tìm: `kubectl logs -n kagent -l ate.dev/worker-pool=kagent-default --tail=-1 | grep "omitting toolset"`, và chép tên tool từ `kubectl get remotemcpserver <ten> -o jsonpath='{.status.discoveredTools[*].name}'`.

Thực tế dùng được: agent hỏi đáp tài liệu qua MCP server DeepWiki trả lời đúng theo tài liệu trong 15 s, câu ngoài tài liệu thì nói "tài liệu chưa cung cấp" (✅ lab 21).

**Kiểm chứng:** docs [`skills-and-mcp/about-tools#runtime-tool-discovery`](../upstream/1.0.1/docs/skills-and-mcp/about-tools.md#runtime-tool-discovery), [`examples/documentation-agent`](../upstream/1.0.1/docs/examples/documentation-agent.md) · lab [21](../labs/21-remote-mcp-server/) bước A–F.

---

<a id="subagent"></a>

## 5. Subagent: chuyên gia chạy chung Actor

### Khai báo

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: AgentTemplate
metadata:
  name: lab22-coordinator
  namespace: kagent
spec:
  description: Chuyen su co toi dung chuyen gia.
  modelConfig:
    name: default-model-config
  systemPrompt: |
    You triage incidents. Hand a request for evidence to the researcher,
    and a request to check a conclusion to the reviewer.
  tools:
    - subAgent:
        name: researcher                       # tên model thấy
        description: Research the available evidence before conclusions are drawn.   # model đọc để quyết định chuyển việc
        templateRef:
          name: lab22-researcher               # AgentTemplate cùng namespace
    - subAgent:
        name: reviewer
        description: Review a proposed conclusion for unsupported claims.
        templateRef:
          name: lab22-reviewer
```

Cả ba field đều bắt buộc. `description` quan trọng hơn tưởng: model dựa vào nó để chọn chuyên gia.

### Cơ chế

- Template chuyên gia được biên dịch **vào cấu hình của agent cha** và chạy **trong Actor của agent cha** — chung sandbox, không có Actor thứ hai, không cần Agent hay Harness riêng (✅ lab 22: chỉ có một Actor template `lab22-coordinator-…`).
- Khi agent cha chuyển việc, **chuyên gia nhận luôn cuộc hội thoại**: trả lời thẳng người dùng bằng giọng của nó, và giữ hội thoại ở các lượt sau. Muốn gặp chuyên gia khác thì phải mở Session mới (✅ lab 22: câu 1, 2, 3 đều do `RESEARCHER` trả lời; câu hỏi cần cả hai chuyên gia dừng ở chuyên gia đầu).

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant P as coordinator
    participant R as researcher (chung Actor)
    U->>P: lượt 1 — cần bằng chứng
    P->>R: chuyển việc
    R-->>U: RESEARCHER: …
    U->>R: lượt 2 — kiểm kết luận giúp
    R-->>U: RESEARCHER: … (không quay về coordinator)
```

> **Docs nói khác:** trang core-concepts tả agent cha "nhận câu trả lời rồi làm tiếp"; trang ví dụ `agent-delegation` nói chuyên gia nhận luôn hội thoại. Thực tế đúng như trang ví dụ (✅ lab 22).

### Luật của cây và lỗi tương ứng

Kiểm lúc biên dịch, trước khi có revision; vi phạm thì `Compatible=False [UnsupportedConfiguration]` (✅ lab 22):

| Luật | Thông báo |
|---|---|
| chỉ lồng **một cấp** | `consecutive Shared AgentTemplate tools exceed the kagent runtime boundary` |
| không có vòng | `tool cycle includes "lab22-vong"` |
| một template không xuất hiện hai lần trong cây | `referenced more than once in the Shared tree` |
| tên binding không trùng | `duplicate Shared AgentTemplate binding name "helper"` |
| template không tồn tại | `ResolvedRefs=False [ReferenceResolutionFailed] resolve AgentTemplate "…": not found` |

Xoá template chuyên gia đang được gắn làm agent cha hỏng (`blocked by ResolvedRefs`); tạo lại thì tự hồi phục, `Ready` sau 163 ms (✅ lab 22). Trên harness `claude`/`codex`, chuyên gia không được có tool, skill, plugin riêng và phải cùng provider với agent cha (✅ lab 31).

**Kiểm chứng:** docs [`skills-and-mcp/about-tools#subagent-tree-rules`](../upstream/1.0.1/docs/skills-and-mcp/about-tools.md#subagent-tree-rules), [`examples/agent-delegation`](../upstream/1.0.1/docs/examples/agent-delegation.md) · lab [22](../labs/22-subagent/) bước A–D, [31](../labs/31-harness-claude-codex/) bước D.

---

<a id="invoke-agent"></a>

## 6. `invoke_agent`: gọi agent khác, nhận kết quả về

Chart cài sẵn RemoteMCPServer **`kagent-api`** trỏ về chính controller (`kagent-controller:8083/mcp`, timeout 30 s), có tool `invoke_agent` (✅ lab 22). Agent gắn nó gọi được bất kỳ Agent nào khác:

```yaml
spec:
  template:
    inline:
      description: Goi reviewer qua invoke_agent
      modelConfig:
        name: default-model-config
      systemPrompt: |
        When the user gives you a conclusion to check, call invoke_agent with agent
        {"namespace": "kagent", "name": "lab22-reviewer"} and the conclusion as the message.
        Then answer the user yourself.
      tools:
        - mcp:
            server:
              kind: RemoteMCPServer
              name: kagent-api
            tools:
              - list_agents
              - invoke_agent
  harnessRef:
    name: kagent-default
```

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant P as Agent gọi (Actor 1)
    participant K as MCP kagent-api (controller)
    participant B as lab22-reviewer (Session và Actor 2)
    U->>P: kiểm giúp kết luận này
    P->>K: invoke_agent(reviewer, câu hỏi)
    K->>B: tạo Session mới, gửi câu hỏi
    B-->>K: nhận xét
    K-->>P: nhận xét
    P-->>U: COORDINATOR-MCP: trích lời reviewer + kết luận của mình
```

- Agent được gọi chạy trong **Session và Actor riêng**, kết quả **quay về** agent gọi (✅ lab 22: 3,5 s, 2 Actor).
- Session con **không tự bị dọn** sau lượt hỏi, creator là danh tính người gọi gốc (`admin@kagent.dev`) — phải tự xoá (✅ lab 22).

### Subagent hay `invoke_agent`?

| | Subagent (`subAgent`) | `invoke_agent` |
|---|---|---|
| Chạy ở đâu | trong Actor của agent cha | Session và Actor riêng |
| Ai trả lời người dùng | chuyên gia — nhận luôn hội thoại | agent gọi — tổng hợp kết quả |
| Cấu hình chuyên gia | chỉ cần AgentTemplate | cần Agent đầy đủ (Harness riêng được) |
| Chi phí | không thêm Actor | thêm một Actor và một Session phải dọn |
| Hợp với | bộ phân loại chuyển việc một lần | điều phối, cần kết quả để làm tiếp |

**Kiểm chứng:** docs [`examples/agents-via-mcp`](../upstream/1.0.1/docs/examples/agents-via-mcp.md) · lab [22](../labs/22-subagent/) bước E.

---

<a id="skill"></a>

## 7. Skill: gói hướng dẫn và script cho agent

### Skill là gì

Một **skill** là một thư mục có file `SKILL.md` ở gốc. Phần đầu (front matter) ghi `name` và `description`; phần thân là hướng dẫn, kèm script, công cụ dòng lệnh, file tham chiếu tuỳ ý. Khi khởi động, agent đọc front matter của mọi skill được gắn và đưa chúng cho model **như các tool**; model chọn skill theo `description` như chọn mọi tool khác.

### Vòng đời một skill (nguồn OCI)

```mermaid
flowchart LR
    D["Thư mục skill<br>SKILL.md + script"] -->|"đóng gói thành image OCI"| I["Registry<br>…/release-notes@sha256:…"]
    I -->|"AgentTemplate trỏ digest"| R["Revision mới<br>(digest là một phần cấu hình)"]
    R -->|"dựng golden snapshot"| G["image được gắn vào sandbox<br>ở /skills/release-notes"]
    G -->|"mỗi lượt"| A["Agent: list_skills → load_skill<br>→ bash chạy script của skill"]
```

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: AgentTemplate
metadata:
  name: lab23-writer
  namespace: kagent
spec:
  description: Viet release notes tu commit subject.
  modelConfig:
    name: default-model-config
  systemPrompt: You help maintainers turn commit history into release notes.
  skills:
    - name: release-notes            # tên gắn ở /skills/release-notes, cũng là tên model thấy
      source:
        oci: ttl.sh/kagent-lab23-skill@sha256:<digest>   # BẮT BUỘC pin digest; tag bị API từ chối
```

Agent có skill nhận thêm tool `list_skills`, `load_skill`, `load_skill_resource` cạnh 7 tool built-in, và dùng `bash` để chạy script của skill — lab 23 ra release notes đúng 3 mục (✅ lab 23).

### Nguồn nào dùng được

| Nguồn | Ở 1.0.1 |
|---|---|
| `oci` pin digest | **chạy** (✅ lab 23) |
| `git` (commit đầy đủ) | biên dịch được nhưng dựng golden snapshot hỏng: `fatal: unable to access 'https://github.com/…': Could not resolve host` — Actor dựng snapshot không có egress; bản sửa kagent#3435 chưa merge (✅ lab 23) |
| `bucket.s3` | cùng vấn đề với git theo docs (📄) |

API chặn sớm các lỗi khai báo: OCI chỉ có tag, commit git viết tắt, một skill hai nguồn, trùng tên (✅ lab 23).

### Điều cần biết

- **Đổi digest = revision mới** (~8 s); Session cũ giữ nội dung skill cũ, Session mới dùng bản mới (✅ lab 23).
- **`/skills` ghi được.** File tool của agent đọc/ghi được ở mọi nơi trong sandbox, nên chỉ dẫn của một skill có thể sửa file của skill khác — review skill trước khi gắn (✅ lab 23: `touch` trong `/skills/release-notes` thành công).
- Tối đa **29 image OCI** cho cả cây (agent + subagent): Substrate cho tối đa 32 volume mỗi Actor; vượt thì `Compatible=False [ActorTemplateInvalid] runtime revision has 33 volumes …` (✅ lab 23). Mỗi AgentTemplate tối đa 50 skill độc lập.
- Tên skill có `/` **không** bị API hay controller chặn — dựng revision bình thường, chỉ hỏng lúc kéo image (❌ so với kỳ vọng, ✅ lab 23).
- Digest sai: Agent `Ready=False [ActorTemplatePending]`, lý do `could not pull image …@sha256:0000…` nằm ngay trong message (✅ lab 23).

> **Docs nói khác:** một trang nói image skill được gắn dạng **read-only**, trang ví dụ skills lại cảnh báo file tool ghi được cả `/skills`. Thực tế ghi được (✅ lab 23).

**Kiểm chứng:** docs [`skills-and-mcp/skills`](../upstream/1.0.1/docs/skills-and-mcp/skills.md), [`examples/skills`](../upstream/1.0.1/docs/examples/skills.md) · lab [23](../labs/23-skills-plugins/) bước A–D, F.

---

<a id="plugin"></a>

## 8. Plugin: gói nhiều skill (và MCP server)

Một **plugin** là thư mục gốc gồm:

- `plugin.json` (bắt buộc) — kagent chỉ đọc `name`; `$schema` phải đúng chuỗi `https://agent-plugins.org/schemas/1.0.0/plugin.schema.json`.
- `skills/` — mỗi skill một thư mục con có `SKILL.md`.
- `mcp.json` — MCP server mà plugin góp thêm vào tool của agent.

```yaml
spec:
  plugins:
    - source:
        oci: ttl.sh/kagent-lab23-plugin@sha256:<digest>
      skills:                         # allowlist: chỉ bật đúng các skill liệt kê
        - release-notes
```

- **Allowlist bắt buộc:** gắn plugin không tự bật skill nào; danh sách rỗng được nhận và agent không có skill nào từ plugin đó (✅ lab 23: agent trả `NONE`).
- **Plugin định dạng Claude** (manifest ở `.claude-plugin/plugin.json`) trên harness `kagent`: agent không khởi động, log Worker `plugin is Claude-format; only the Agent Plugins format … is supported here`, `latestSuccessfulRevision` trống (✅ lab 23).
- Giới hạn: hơn 10.000 entry bị từ chối (`artifact contains more than 10000 filesystem entries`, ✅ lab 23); quá 100 MB cũng bị từ chối (📄); tối đa 20 plugin mỗi AgentTemplate.
- Hai kiểu lỗi trên chỉ lộ ra **khi dựng golden snapshot**, phải đọc log Worker (`grep -i materialize`).
- Câu hỏi còn mở: MCP server khai báo trong `mcp.json` có được egress cho phép không — tập đích suy ra từ AgentTemplate không liệt kê nguồn này (❓, chưa thử).

**Kiểm chứng:** docs [`skills-and-mcp/plugins`](../upstream/1.0.1/docs/skills-and-mcp/plugins.md) · lab [23](../labs/23-skills-plugins/) bước E, F.

---

<a id="chon"></a>

## 9. Chọn loại năng lực nào

```mermaid
flowchart TB
    Q1{"Agent cần làm gì?"}
    Q1 -->|"thao tác cluster, gọi hệ thống ngoài"| MCP["MCP server<br>quyền nằm ở server: thu hẹp ở server<br>+ chọn tool trong binding"]
    Q1 -->|"làm theo quy trình có sẵn,<br>chạy script trong sandbox"| SK["Skill (OCI pin digest)"]
    Q1 -->|"chuyển hẳn cho chuyên gia"| SUB["Subagent"]
    Q1 -->|"hỏi agent khác rồi làm tiếp"| INV["invoke_agent"]
    Q1 -->|"xử lý file, chạy lệnh trong sandbox"| BI["Tool built-in<br>có sẵn"]
```

---

## Tóm tắt

- Tool built-in (7 cái) và skill chạy **trong** sandbox, không có quyền Kubernetes; MCP server chạy **ngoài**, quyền là quyền của server.
- kagent-tool-server có 126 tool và quyền cluster-admin mặc định; thu hẹp bằng `--read-only`, `rbac.readOnly`, `enabledTools` và chọn tool trong binding.
- RemoteMCPServer: egress tự suy ra, header từ Secret do gateway chèn; ba kiểu hỏng lặng lẽ — tên Service ngắn, tên tool sai, server chết — đều để agent `Ready` nhưng mất tool.
- Subagent chạy chung Actor và **nhận luôn hội thoại**; `invoke_agent` chạy Actor riêng và **trả kết quả về**, nhưng để lại Session con phải dọn.
- Skill chỉ dùng được nguồn OCI pin digest ở 1.0.1; `/skills` ghi được; tối đa 29 image cho cả cây. Plugin cần allowlist skill.

**Đọc tiếp:** [chương 06](06-hanh-vi-agent.md) — Hành vi agent: prompt, duyệt tool, structured output, memory, compaction, chạy định kỳ.
