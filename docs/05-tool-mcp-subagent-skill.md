# 05 — Tool, MCP, subagent, skill

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Số đo và hành vi lấy từ lab 20–23 trên homelab.

**Đọc xong chương này bạn trả lời được**

1. Agent có những loại "tay chân" nào, cái nào chạy ở đâu, có quyền gì.
2. Tool server cài sẵn mạnh tới mức nào và thu hẹp nó ra sao.
3. Gắn một MCP server vào agent thế nào, credential của server đi đường nào, hỏng thì trông ra sao.
4. Subagent và `invoke_agent` khác nhau ở đâu, khi nào dùng cái nào.
5. Skill và plugin là gì, nguồn nào dùng được ở bản 1.0.1.

**Cần đọc trước:** [nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md) (tool, vòng lặp agent, MCP), [chương 01](01-khai-niem-cot-loi.md) (AgentTemplate, Actor), [chương 02](02-kien-truc.md#mang) (egress).

---

<a id="tong-quan"></a>

## 1. Bức tranh chung

> **Nói đơn giản.** Model chỉ biết **nghĩ và nói**; muốn **làm** được việc (đọc file, xem cluster, tra tài liệu) nó cần **tool** (dụng cụ). Agent của kagent có bốn nguồn tool: **tool built-in** có sẵn trong sandbox (hình dung: đồ nghề cá nhân), **skill** mang vào sandbox (sổ tay nghiệp vụ), **subagent** chạy chung Actor (chuyên gia ngồi chung phòng), và **tool ở bên ngoài** gọi qua **MCP** (ổ cắm chuẩn). Ranh giới quan trọng nhất: tool chạy **trong sandbox** hay **ngoài sandbox**.

```mermaid
flowchart LR
    M["Model — bộ não"] --> L["Vòng lặp agent<br>trong sandbox (Actor)"]
    subgraph IN["Trong sandbox của agent"]
        B["Tool built-in<br>bash, read_file, write_file…"]
        SK["Skill<br>hướng dẫn + script, gắn ở /skills"]
        SUB["Subagent<br>AgentTemplate khác, chạy chung Actor"]
    end
    subgraph OUT["Ngoài sandbox — đi qua egress gateway"]
        MCP["Tool qua MCP<br>RemoteMCPServer: kagent-tool-server,<br>server tự dựng, DeepWiki…"]
        KAPI["MCP kagent-api<br>invoke_agent — gọi Agent khác ở Actor riêng"]
    end
    L --> B
    L --> SK
    L --> SUB
    L -->|"egress gateway"| MCP
    L -->|"egress gateway"| KAPI
```

### Cụ thể hơn

Mọi thứ khai báo ở AgentTemplate, trừ tool built-in luôn có sẵn.

- **Trong sandbox** — tool built-in, skill, subagent: chỉ đụng được file của chính Actor đó và `/data`; **không có quyền gì với Kubernetes**.
- **Ngoài sandbox** — MCP server chạy ở đâu đó trong cluster hoặc trên Internet: **quyền của tool là quyền của server**, không phải của agent. Agent chỉ tới được server khi egress cho phép — và kagent tự cho phép mọi server mà AgentTemplate gắn ([chương 02](02-kien-truc.md#mang)).

**Bằng chứng:** ✅ lab 20 — tool trong sandbox không có quyền Kubernetes, tool server dùng quyền của chính nó (mục 2, 3); ✅ lab 21 — địa chỉ MCP server tự vào egress policy (mục 4).

**Kiểm chứng:** docs [`skills-and-mcp/about-tools`](../upstream/1.0.1/docs/skills-and-mcp/about-tools.md) · lab [20](../labs/20-builtin-tools/), [21](../labs/21-remote-mcp-server/).

---

<a id="built-in"></a>

## 2. Tool built-in: luôn có, chạy trong sandbox

> **Nói đơn giản.** Mỗi Actor của agent được phát sẵn một bộ **tool built-in** (hình dung: đồ nghề cá nhân): chạy lệnh, đọc, ghi, sửa, tìm trong file, liệt kê thư mục, và hỏi lại người dùng. Bộ này chỉ dùng được **bên trong sandbox** — không có credential nào để điều khiển cluster.

Harness `kagent` cho mọi agent 7 tool:

| Tool | Làm gì |
|---|---|
| `bash` | chạy lệnh trong sandbox |
| `read_file`, `write_file`, `edit_file` | đọc, ghi, sửa file |
| `grep_file`, `list_files` | tìm trong file, liệt kê thư mục |
| `ask_user` | dừng lượt để hỏi lại người dùng ([chương 06](06-hanh-vi-agent.md#hitl)) |

- `bash` chạy với uid 65532 (một tài khoản thường, không phải quản trị), **không có** token ServiceAccount (token để nói chuyện với Kubernetes — [nhập môn 2](nhap-mon/02-kubernetes-tu-so-0.md#quyen)), không có `kubectl` — agent không điều khiển được cluster bằng `bash`.
- Các tool file đọc/ghi được khắp sandbox, kể cả `/skills` (mục 7) và `/data` (phần được giữ qua các lượt).

**Không tắt riêng được cho một agent.** Không có field nào trong AgentTemplate hay Harness để bỏ một tool. Chỉ tắt được **cho cả bản cài** bằng giá trị Helm `config.runtimeDefaults.builtinTools` (ví dụ `disableBash`, `disableAskUser`). Tuỳ chọn này nằm trong revision, nên đổi nó sinh **revision mới cho mọi Agent**; `bash` biến mất khỏi những Session tạo sau.

**Bằng chứng:** ✅ lab 20 — đúng 7 tool; `bash` uid 65532, không token, không `kubectl`; ✅ lab 20, 24 — `disableBash` sinh revision mới cho mọi Agent, `bash` biến mất khỏi Session mới.

**Kiểm chứng:** docs [`skills-and-mcp/about-tools`](../upstream/1.0.1/docs/skills-and-mcp/about-tools.md), [`reference/tools-ecosystem`](../upstream/1.0.1/docs/reference/tools-ecosystem.md) · lab [20](../labs/20-builtin-tools/) bước G, [24](../labs/24-human-in-the-loop/) bước I.

---

<a id="tool-server"></a>

## 3. Tool server cài sẵn: 126 tool, quyền cao nhất

> **Nói đơn giản.** Bản cài có sẵn một **tool server** dùng chung tên kagent-tool-server với 126 tool, phần lớn để xem và sửa cluster. Vấn đề: tool server này mặc định có quyền **cluster-admin** (hình dung: chìa khoá vạn năng của cả khu). Sandbox của agent có kín tới đâu, hễ agent được dùng tool của server này là **làm được mọi việc server được phép** — kể cả đọc Secret và xoá ứng dụng, không ai duyệt.

Kho là Deployment `kagent-tools`, khai báo sẵn thành RemoteMCPServer `kagent-tool-server`:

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

Trong đó 46 tool là tool **ghi** (sửa, xoá, apply). Docs `about/what-is-kagent` ghi 124 tool.

### Mặc định rất mạnh

Server gắn ClusterRole `*/*/*` (quyền "mọi việc trên mọi thứ" — tương đương **cluster-admin**). Tool `shell` chạy thẳng một chương trình (image distroless — không có shell bên trong — nên không dùng được dấu `|` để nối lệnh). Agent được gắn `shell` liệt kê được Secret của mọi namespace và xoá được Deployment, không ai duyệt.

```mermaid
flowchart LR
    A["Agent<br>(sandbox kín, không có quyền gì)"] -->|"gọi tool k8s_delete_resource"| TS["kagent-tool-server<br>tài khoản cluster-admin"]
    TS -->|"thực thi bằng quyền của server"| K["Kubernetes API"]
```

Quyền thật nằm ở server: sandbox của agent kín đến đâu thì tool server vẫn làm được mọi việc nó được phép.

### Ba cách thu hẹp ở phía kho

| Cách | Đặt ở | Kết quả đo |
|---|---|---|
| `--read-only` | `kagent-tools.tools.args` | bỏ 46 tool ghi lúc đăng ký, còn **80** tool; ClusterRole **vẫn** cluster-admin |
| `rbac.readOnly` | `kagent-tools.rbac.readOnly: true` | đổi sang ClusterRole `kagent-tools-read-role` chỉ get/list/watch (xem), không đọc Secret, không CRD; tool ghi vẫn hiện nhưng chạy là lỗi `exit status 1` (không kèm chữ `Forbidden`) |
| `enabledTools` | `kagent-tools.tools.enabledTools` | chỉ đăng ký nhóm được chọn; `{k8s}` → 23 tool |

Và ở phía agent: **chỉ chọn những tool cần** khi gắn tool server (mục 4) — agent `lab20-sre` chỉ có tool đọc thì chẩn đoán được nhưng nói "không có tool để xoá".

Hai điều cần biết khi đổi kho:

- Thay đổi mất **70–272 s** mới tới được controller (danh sách `discoveredTools` cập nhật chậm).
- Agent trỏ tới tool đã bị bỏ vẫn `Ready=True`; tool đó chỉ lặng lẽ biến mất.

### Dùng từ namespace khác

Agent ở namespace khác (ví dụ `team-a`) gắn kho này phải ghi namespace khi gọi tên: `{kind: RemoteMCPServer, name: kagent-tool-server, namespace: kagent}`. Mặc định kho chỉ nhận tham chiếu cùng namespace — Agent báo `ResolvedRefs=False … resolve RemoteMCPServer "kagent/kagent-tool-server": reference from namespace "team-a" denied by allowedNamespaces`. Mở bằng Helm value `kagent-tools.remoteMCPServer.allowedNamespaces` (ví dụ `from: All`); không cần quyền đọc Secret vì kho không dùng credential. Mở cho namespace khác là cho đội đó dùng **quyền của kho** ([chương 10](10-bao-mat.md#nhieu-doi)).

**Bằng chứng:** ✅ lab 10, 20 — 126 tool và cách chia nhóm; ✅ lab 20 — 46 tool ghi; `can-i '*' '*'` = yes; agent có `shell` liệt kê Secret mọi namespace, xoá được Deployment; ba cách thu hẹp cho đúng các con số trong bảng; `lab20-sre` chỉ đọc; trễ 70–272 s; tool đã bỏ vẫn `Ready=True`; ✅ lab 51 — tham chiếu từ `team-a` bị `denied by allowedNamespaces`; mở bằng `kagent-tools.remoteMCPServer.allowedNamespaces.from=All` thì model của agent `team-a` nhận được tool `k8s_get_resources`.

**Kiểm chứng:** docs [`reference/tools-ecosystem`](../upstream/1.0.1/docs/reference/tools-ecosystem.md) , [`#reach-kagent-tool-server-from-another-namespace`](../upstream/1.0.1/docs/reference/tools-ecosystem.md#reach-kagent-tool-server-from-another-namespace) · lab [20](../labs/20-builtin-tools/) bước A–F, [51](../labs/51-multi-namespace/) bước E, F · chương [10](10-bao-mat.md) (rủi ro và cách siết).

---

<a id="mcp"></a>

## 4. Gắn một MCP server vào agent

> **Nói đơn giản.** **MCP** là **ổ cắm chuẩn** cho tool ([nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md#mcp)): ai làm tool theo chuẩn này thì agent nào cũng cắm vào dùng được. Bạn làm hai việc: **khai báo server** (resource RemoteMCPServer — "server ở địa chỉ này") và **gắn vào agent** (trong AgentTemplate — "agent này dùng những tool nào của server đó"). kagent tự mở egress cho đúng địa chỉ server.

### Khai báo server

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: RemoteMCPServer                # loại resource: một MCP server ở xa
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
| `description` | bắt buộc — mô tả server (Kubernetes từ chối nếu thiếu) |
| `url`, `protocol` | địa chỉ và kiểu nói chuyện (`STREAMABLE_HTTP` hoặc `SSE`; harness `codex` chỉ nhận `STREAMABLE_HTTP`) |
| `timeout` | thời gian chờ mỗi lời gọi |
| `headersFrom` | header gửi kèm: giá trị cố định (`value`) hoặc lấy từ Secret (`valueFrom.type: Secret`) |
| `tokenPassthrough` | chuyển token của người gọi A2A cho server (server phân quyền theo từng người) |
| `actorJwt` | egress gateway chèn JWT của Actor (server phân quyền theo từng agent) |

### Cắm vào agent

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

Agent trên chỉ thấy `cong_hai_so`, `chao` cùng 7 tool built-in — không thấy `gio_server` dù server có.

### Điều gì xảy ra khi bạn gắn một server

```mermaid
sequenceDiagram
    participant C as kagent-controller
    participant S as MCP server
    participant A as Actor của agent (mỗi lượt)
    C->>S: hỏi danh sách tool (từ Pod controller)
    S-->>C: danh sách → status.discoveredTools, Accepted=True
    C->>C: biên dịch revision: thêm địa chỉ server vào egress policy
    Note over A: mỗi khi bắt đầu một lượt
    A->>S: hỏi lại danh sách (từ trong sandbox, qua egress gateway)
    S-->>A: danh sách, lọc theo những tool đã chọn rồi mới đưa model
    A->>S: gọi tool
```

1. **Controller hỏi trước.** Controller kết nối server, ghi tên các tool vào `status.discoveredTools` của RemoteMCPServer (giao diện web dùng danh sách này để bạn chọn tool).
2. **Egress tự mở.** Địa chỉ server vào thẳng egress policy của Actor, không phải khai gì thêm.
3. **Actor hỏi lại mỗi lượt.** Mỗi lượt, harness trong sandbox tự liệt kê tool của server **từ bên trong sandbox**, lọc theo danh sách đã chọn rồi mới đưa model. Server nào không liệt kê được thì bị **bỏ qua cho lượt đó**, các server khác vẫn dùng được, lượt sau thử lại.

### Credential cho MCP server

Header lấy từ Secret được **egress gateway chèn vào** — giống credential của model ([chương 04](04-model-va-provider.md#credential)), giá trị không bao giờ vào Actor:

```yaml
spec:
  headersFrom:
    - name: X-Lab21-Token            # lấy từ Secret, egress gateway chèn hộ
      valueFrom:
        type: Secret
        name: lab21-mcp-token
        key: token
    - name: X-Lab21-Plain            # giá trị công khai, ghi thẳng
      value: gia-tri-cong-khai
```

### Ba kiểu hỏng lặng lẽ

> **Nói đơn giản.** Ba lỗi thường gặp đều **không báo gì**: agent vẫn "sẵn sàng", chỉ là tool biến mất — và model có khi còn **bịa** là đã dùng tool.

```mermaid
flowchart TB
    S1["URL dùng tên Service ngắn<br>lab21-mcp.lab21"] --> R1["Controller tra được → Accepted=True<br>Actor KHÔNG tra được → bỏ cả toolset"]
    S2["Tên tool trong danh sách chọn viết sai"] --> R2["Agent vẫn Ready, không cảnh báo<br>tool đó biến mất"]
    S3["Server không trả lời"] --> R3["Agent vẫn chạy, bỏ cả toolset cho lượt đó<br>log Worker: omitting toolset for this invocation"]
    R1 --> F["Model nói không có tool đó<br>— có khi còn BỊA là đã gọi"]
    R2 --> F
    R3 --> F
```

- **Tên Service ngắn** (`http://lab21-mcp.lab21:8000/mcp`): controller chạy trong Pod nên phân giải DNS được tên ngắn, RemoteMCPServer báo `Accepted=True`; nhưng sandbox không phân giải được tên ngắn — log Worker báo `lookup lab21-mcp.lab21 … no such host` và bỏ cả toolset. Luôn dùng tên đầy đủ `….svc.cluster.local`.
- **Tên tool sai** trong danh sách chọn: kagent không đối chiếu với `discoveredTools`; Agent `Ready=True`, không cảnh báo, tool lặng lẽ biến mất.
- **Server chết**: agent vẫn trả lời, bỏ cả toolset; model có khi còn **bịa** là đã dùng tool.

> **Docs nói khác:** ví dụ `documentation-agent` của docs dùng URL tên ngắn — đúng kiểu sẽ hỏng trong sandbox.

Cách tìm lỗi (hai lệnh chỉ đọc):

```bash
kubectl logs -n kagent -l ate.dev/worker-pool=kagent-default --tail=-1 | grep "omitting toolset"   # server nào bị bỏ qua, vì sao
kubectl get remotemcpserver <ten> -o jsonpath='{.status.discoveredTools[*].name}'                     # chép đúng tên tool từ đây
```

Dùng thật được: agent hỏi đáp tài liệu qua MCP server DeepWiki trả lời đúng theo tài liệu trong 15 s; câu ngoài tài liệu thì nói "tài liệu chưa cung cấp".

**Bằng chứng:** ✅ lab 21 — agent chỉ thấy tool đã chọn; `discoveredTools` của `lab21-mcp` có `chao,cong_hai_so,gio_server`, DeepWiki 3 tool, kagent-tool-server 126; egress policy có `lab21-mcp.lab21.svc.cluster.local`, `mcp.deepwiki.com`, `kagent-tools…`; policy của Actor có `x-lab21-token <- ate-secret://…/lab21-mcp-token/token`, ActorTemplate không chứa giá trị, server nhận được header; ba kiểu hỏng lặng lẽ; ví dụ `documentation-agent` hỏng; DeepWiki 15 s. 📄 — bỏ qua server cho một lượt rồi thử lại ở lượt sau.

**Kiểm chứng:** docs [`skills-and-mcp/about-tools#runtime-tool-discovery`](../upstream/1.0.1/docs/skills-and-mcp/about-tools.md#runtime-tool-discovery), [`examples/documentation-agent`](../upstream/1.0.1/docs/examples/documentation-agent.md) · lab [21](../labs/21-remote-mcp-server/) bước A–F.

---

<a id="subagent"></a>

## 5. Subagent: chuyên gia ngồi chung phòng

> **Nói đơn giản.** Một agent "điều phối" có thể mời vài **subagent** (hình dung: chuyên gia ngồi chung phòng). Khi gặp câu hỏi đúng chuyên môn, nó **chuyển hẳn** Session cho subagent — và từ lúc đó **subagent trả lời bạn**, kể cả ở các lượt sau. Giống quầy tiếp tân chuyển bạn sang chuyên viên: bạn nói chuyện với chuyên viên luôn, không quay lại tiếp tân.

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

Cả ba field đều bắt buộc. `description` quan trọng hơn tưởng: model dựa vào nó để chọn subagent.

### Cơ chế

- AgentTemplate của subagent được biên dịch **vào cấu hình của agent cha** và chạy **trong sandbox của agent cha** — chung sandbox, không có Actor thứ hai, không cần Agent hay Harness riêng.
- Khi agent cha chuyển việc, **subagent nhận luôn Session**: trả lời thẳng người dùng bằng giọng của nó, và giữ Session ở các lượt sau. Muốn gặp subagent khác thì phải mở Session mới.

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant P as coordinator (điều phối)
    participant R as researcher (chung Actor)
    U->>P: lượt 1 — cần bằng chứng
    P->>R: chuyển việc
    R-->>U: RESEARCHER: …
    U->>R: lượt 2 — kiểm kết luận giúp
    R-->>U: RESEARCHER: … (không quay về coordinator)
```

> **Docs nói khác:** trang core-concepts tả agent cha "nhận câu trả lời rồi làm tiếp"; trang ví dụ `agent-delegation` nói subagent nhận luôn Session. Thực tế đúng như trang ví dụ.

### Luật của cây subagent và lỗi tương ứng

Kiểm lúc biên dịch, trước khi có revision; vi phạm thì Agent báo `Compatible=False [UnsupportedConfiguration]`:

| Luật | Thông báo |
|---|---|
| chỉ lồng **một cấp** (subagent không mời subagent khác) | `consecutive Shared AgentTemplate tools exceed the kagent runtime boundary` |
| không có vòng | `tool cycle includes "lab22-vong"` |
| một AgentTemplate không xuất hiện hai lần trong cây | `referenced more than once in the Shared tree` |
| tên subagent không trùng | `duplicate Shared AgentTemplate binding name "helper"` |
| AgentTemplate subagent không tồn tại | `ResolvedRefs=False [ReferenceResolutionFailed] resolve AgentTemplate "…": not found` |

Xoá AgentTemplate subagent đang được dùng thì agent cha hỏng (`blocked by ResolvedRefs`); tạo lại thì tự hồi phục, `Ready` sau 163 ms. Trên harness `claude`/`codex`, subagent không được có tool, skill, plugin riêng và phải cùng provider model với agent cha.

**Bằng chứng:** ✅ lab 22 — chỉ có một ActorTemplate `lab22-coordinator-…`; câu 1, 2, 3 đều do `RESEARCHER` trả lời, câu cần cả hai subagent dừng ở subagent đầu; năm luật và thông báo lỗi; xoá/tạo lại, `Ready` sau 163 ms. ✅ lab 31 — giới hạn trên `claude`/`codex`.

**Kiểm chứng:** docs [`skills-and-mcp/about-tools#subagent-tree-rules`](../upstream/1.0.1/docs/skills-and-mcp/about-tools.md#subagent-tree-rules), [`examples/agent-delegation`](../upstream/1.0.1/docs/examples/agent-delegation.md) · lab [22](../labs/22-subagent/) bước A–D, [31](../labs/31-harness-claude-codex/) bước D.

---

<a id="invoke-agent"></a>

## 6. `invoke_agent`: gọi Agent khác ở Actor riêng

> **Nói đơn giản.** Khác với subagent chạy chung Actor, `invoke_agent` là **gọi sang một Agent khác** chạy ở Actor riêng (hình dung: gọi điện sang phòng khác): hỏi xong, **nhận câu trả lời về** rồi chính agent của bạn tổng hợp và trả lời người dùng. Đổi lại, mỗi lần gọi mở thêm một Session ở Agent bên kia — và Session đó **không tự được dọn**.

Bản cài có sẵn RemoteMCPServer **`kagent-api`** trỏ về chính controller (`kagent-controller:8083/mcp`, timeout 30 s), có tool `invoke_agent`. Agent gắn nó gọi được bất kỳ Agent nào khác:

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
              - list_agents          # liệt kê các Agent
              - invoke_agent         # gọi một Agent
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
    K->>B: mở Session mới, gửi câu hỏi
    B-->>K: nhận xét
    K-->>P: nhận xét
    P-->>U: COORDINATOR-MCP: trích lời reviewer + kết luận của mình
```

- Agent được gọi chạy trong **Session và Actor riêng**, kết quả **quay về** agent gọi.
- Session con **không tự bị dọn** sau lượt hỏi; người tạo được ghi là người gọi gốc (`admin@kagent.dev`) — phải tự xoá.

### Subagent hay `invoke_agent`?

| | Subagent (`subAgent`) | `invoke_agent` |
|---|---|---|
| Hình dung | chuyên gia ngồi chung phòng | gọi điện sang phòng khác |
| Chạy ở đâu | trong sandbox của agent cha | Session và Actor riêng |
| Ai trả lời người dùng | subagent — nhận luôn Session | agent gọi — tổng hợp kết quả |
| Cấu hình bên được gọi | chỉ cần AgentTemplate | cần Agent đầy đủ (Harness riêng được) |
| Chi phí | không thêm Actor | thêm một Actor và một Session phải dọn |
| Hợp với | phân loại rồi chuyển việc một lần | điều phối, cần kết quả để làm tiếp |

**Bằng chứng:** ✅ lab 22 — `kagent-api` trỏ `:8083/mcp`, timeout 30 s, có `invoke_agent`; lượt gọi 3,5 s, 2 Actor; Session con còn lại, creator `admin@kagent.dev`.

**Kiểm chứng:** docs [`examples/agents-via-mcp`](../upstream/1.0.1/docs/examples/agents-via-mcp.md) · lab [22](../labs/22-subagent/) bước E.

---

<a id="skill"></a>

## 7. Skill: sổ tay nghiệp vụ kèm đồ nghề

> **Nói đơn giản.** **Skill** (hình dung: sổ tay nghiệp vụ kèm đồ nghề) là một gói đóng sẵn: một trang hướng dẫn "việc này làm thế nào" kèm các script cần dùng. Bạn đóng gói thành image OCI, ghim digest, rồi ghi vào AgentTemplate; mỗi Actor của agent được mang theo skill đó. Model đọc tiêu đề các skill, thấy việc khớp thì mở ra làm theo.

### Skill là gì

Một skill là một thư mục có file `SKILL.md` ở gốc. Phần đầu (front matter) ghi `name` và `description`; phần thân là hướng dẫn, kèm script, công cụ dòng lệnh, file tham chiếu tuỳ ý. Khi khởi động, agent đọc phần đầu của mọi skill được gắn và đưa chúng cho model **như các tool**; model chọn skill theo `description` như chọn mọi tool khác.

### Vòng đời một skill (nguồn OCI)

**OCI** là chuẩn đóng gói image dùng chung — cùng loại "thùng hàng" như image container ([nhập môn 1](nhap-mon/01-may-tinh-va-container.md#van-de)).

```mermaid
flowchart LR
    D["Thư mục skill<br>SKILL.md + script"] -->|"đóng gói thành image OCI"| I["Kho hàng (registry)<br>…/release-notes@sha256:…"]
    I -->|"AgentTemplate trỏ digest"| R["Revision mới<br>(digest là một phần cấu hình)"]
    R -->|"dựng golden snapshot"| G["image được gắn vào Actor<br>ở /skills/release-notes"]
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
        oci: ttl.sh/kagent-lab23-skill@sha256:<digest>   # BẮT BUỘC ghim digest; chỉ có tag là bị từ chối
```

Agent có skill nhận thêm tool `list_skills`, `load_skill`, `load_skill_resource` cạnh 7 tool built-in, và dùng `bash` để chạy script của skill — lab 23 ra release notes đúng 3 mục.

### Nguồn nào dùng được

| Nguồn | Ở 1.0.1 |
|---|---|
| `oci` ghim digest | **chạy** |
| `git` (mã commit đầy đủ) | biên dịch được nhưng dựng golden snapshot hỏng: `fatal: unable to access 'https://github.com/…': Could not resolve host` — Actor dựng golden snapshot không được ra mạng; bản sửa kagent#3435 chưa được nhận vào mã nguồn |
| `bucket.s3` | cùng vấn đề với git theo docs |

Kubernetes chặn sớm các lỗi khai báo: OCI chỉ có tag, mã commit git viết tắt, một skill hai nguồn, trùng tên.

### Điều cần biết

- **Đổi digest = revision mới** (~8 s); Session cũ giữ nội dung skill cũ, Session mới dùng bản mới.
- **`/skills` ghi được.** Tool file của agent đọc/ghi được ở mọi nơi trong sandbox, nên chỉ dẫn của một skill có thể sửa file của skill khác — xem kỹ skill trước khi gắn.
- Tối đa **29 image OCI** cho cả cây (agent + subagent): Agent Substrate cho tối đa 32 volume (ổ gắn thêm — [nhập môn 5](nhap-mon/05-luu-tru-can-ban.md#tam-va-ben)) mỗi Actor; vượt thì `Compatible=False [ActorTemplateInvalid] runtime revision has 33 volumes …`. Mỗi AgentTemplate tối đa 50 skill độc lập.
- Tên skill có `/` **không** bị chặn khi apply hay khi biên dịch — dựng revision bình thường, chỉ hỏng lúc kéo image.
- Digest sai: Agent `Ready=False [ActorTemplatePending]`, lý do `could not pull image …@sha256:0000…` nằm ngay trong thông báo.

> **Docs nói khác:** một trang nói image skill được gắn dạng **chỉ đọc**, trang ví dụ skills lại cảnh báo tool file ghi được cả `/skills`. Thực tế ghi được.

**Bằng chứng:** ✅ lab 23 — nguồn OCI chạy, release notes đúng 3 mục; nguồn git hỏng ở golden snapshot; Kubernetes chặn bốn lỗi khai báo; đổi digest ~8 s; `touch` trong `/skills/release-notes` thành công (docs nói chỉ đọc); giới hạn 29 image và thông báo 33 volume; digest sai `ActorTemplatePending`. ❌ lab 23 — tên có `/` không bị chặn sớm như kỳ vọng. 📄 — nguồn `bucket.s3`.

**Kiểm chứng:** docs [`skills-and-mcp/skills`](../upstream/1.0.1/docs/skills-and-mcp/skills.md), [`examples/skills`](../upstream/1.0.1/docs/examples/skills.md) · lab [23](../labs/23-skills-plugins/) bước A–D, F.

---

<a id="plugin"></a>

## 8. Plugin: thùng gồm nhiều sổ tay (và MCP server)

> **Nói đơn giản.** **Plugin** (hình dung: một thùng chứa nhiều sổ tay) gói nhiều **skill**, có thể kèm cả MCP server. Gắn plugin vào agent **chưa bật** skill nào — bạn phải ghi rõ dùng những skill nào trong plugin (allowlist).

Một plugin là thư mục gốc gồm:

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

- **Allowlist là bắt buộc:** gắn plugin không tự bật skill nào; danh sách rỗng vẫn được nhận và agent không có skill nào từ plugin đó.
- **Plugin định dạng Claude** (khai ở `.claude-plugin/plugin.json`) trên harness `kagent`: agent không khởi động, log Worker `plugin is Claude-format; only the Agent Plugins format … is supported here`, `latestSuccessfulRevision` trống.
- Giới hạn: hơn 10.000 file/thư mục bị từ chối (`artifact contains more than 10000 filesystem entries`); quá 100 MB cũng bị từ chối; tối đa 20 plugin mỗi AgentTemplate.
- Hai kiểu lỗi trên chỉ lộ ra **khi dựng golden snapshot**, phải đọc log Worker (`grep -i materialize`).
- Câu hỏi còn mở: MCP server khai trong `mcp.json` có được egress cho phép không — egress policy suy từ AgentTemplate không liệt kê nguồn này.

**Bằng chứng:** ✅ lab 23 — danh sách rỗng thì agent trả `NONE`; plugin định dạng Claude không khởi động; giới hạn 10.000 file. 📄 — giới hạn 100 MB, 20 plugin. ❓ — egress cho MCP server trong `mcp.json` (chưa thử).

**Kiểm chứng:** docs [`skills-and-mcp/plugins`](../upstream/1.0.1/docs/skills-and-mcp/plugins.md) · lab [23](../labs/23-skills-plugins/) bước E, F.

---

<a id="chon"></a>

## 9. Chọn loại năng lực nào

```mermaid
flowchart TB
    Q1{"Agent cần làm gì?"}
    Q1 -->|"thao tác cluster, gọi hệ thống ngoài"| MCP["MCP server<br>quyền nằm ở server: thu hẹp ở server<br>+ chỉ chọn tool cần"]
    Q1 -->|"làm theo quy trình có sẵn,<br>chạy script trong sandbox"| SK["Skill (OCI ghim digest)"]
    Q1 -->|"chuyển hẳn cho subagent"| SUB["Subagent"]
    Q1 -->|"hỏi agent khác rồi làm tiếp"| INV["invoke_agent"]
    Q1 -->|"xử lý file, chạy lệnh trong sandbox"| BI["Tool built-in<br>có sẵn"]
```

---

## Tóm tắt

- Tool built-in (7 cái) và skill chạy **trong** sandbox, không có quyền Kubernetes; MCP server chạy **ngoài**, quyền là quyền của server.
- Kho kagent-tool-server có 126 tool và quyền cluster-admin mặc định; thu hẹp bằng `--read-only`, `rbac.readOnly`, `enabledTools` và chỉ chọn tool cần khi gắn.
- RemoteMCPServer: egress tự mở, header từ Secret do egress gateway gắn; ba kiểu hỏng lặng lẽ — tên Service ngắn, tên tool sai, server chết — đều để agent `Ready` nhưng mất tool.
- Subagent chạy chung Actor và **nhận luôn Session**; `invoke_agent` gọi sang Actor riêng và **trả kết quả về**, nhưng để lại Session con phải dọn.
- Skill chỉ dùng được nguồn OCI ghim digest ở 1.0.1; `/skills` ghi được; tối đa 29 image cho cả cây. Plugin cần danh sách skill cho phép.

**Đọc tiếp:** [chương 06 — Hành vi agent](06-hanh-vi-agent.md): system prompt, duyệt tool, structured output, memory, compaction, scheduled run.
