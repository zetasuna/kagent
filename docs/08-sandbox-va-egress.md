# 08 — Sandbox và egress

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Số đo và hành vi lấy từ lab 33 (Sandbox) và lab 34 (EgressPolicy) trên homelab.

**Đọc xong chương này bạn trả lời được**

1. "Sandbox" trong kagent có hai nghĩa nào; khi nào dùng một Sandbox riêng thay vì để agent tự làm.
2. Tạo và dùng Sandbox thế nào, nó sống bao lâu, giữ được gì, giới hạn ra sao.
3. Cho agent chạy code trong Sandbox: cơ chế và những bẫy đã gặp.
4. Đường ra mạng mặc định bị chặn thế nào, cấp thêm đích và chèn credential bằng EgressPolicy ra sao.
5. Lần bị chặn không để lại dấu vết — chẩn đoán bằng cách nào.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md#actor) (Actor), [chương 02](02-kien-truc.md#mang) (router, egress gateway), [chương 07](07-runtime.md) (snapshot, Worker), [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#gateway) (gateway, egress, mặc định chặn).

---

<a id="hai-nghia"></a>

## 1. Hai nghĩa của "sandbox"

> **Nói đơn giản.** Chữ "sandbox" được dùng cho hai thứ. **Nghĩa 1 — sandbox là vách ngăn:** mọi Actor của agent đều chạy trong một sandbox cách ly (gVisor hoặc microVM) — đó là chuyện của chương 07. **Nghĩa 2 — resource Sandbox:** một môi trường nháp (hình dung: phòng thí nghiệm thuê theo giờ) mà bạn (hoặc agent) **tạo, dùng, rồi xoá** qua API của kagent, để chạy lệnh và làm việc với file. Chương này nói về nghĩa 2.

Chọn công cụ theo câu hỏi "vòng lặp agent ([nhập môn 3](nhap-mon/03-ai-agent-tu-so-0.md#agent)) chạy ở đâu":

| Vòng lặp agent chạy ở | Thứ chạy trong môi trường cách ly | Dùng |
|---|---|---|
| trong cluster, như một agent của kagent | toàn bộ agent: harness, tool, file làm việc | Agent + Session ([chương 01](01-khai-niem-cot-loi.md)) |
| trong cluster, agent cần chỗ riêng để chạy code | chỉ phần code agent giao | Agent + sandbox tools của MCP `kagent-api` (mục 5) |
| ngoài cluster, trong một MCP client (Claude Code, Cursor…) | chỉ code/lệnh client gửi | sandbox tools của MCP server kagent (lab 43) |
| trong ứng dụng của bạn | chỉ code/lệnh ứng dụng gửi | gRPC `SandboxService` (lab 42) |
| không có agent, người gõ lệnh | lệnh và file từ terminal | CLI `kagent sandbox` |

```mermaid
flowchart LR
    subgraph A["Agent + Session"]
        AS["Actor session-…<br>harness + tool + /data của agent"]
    end
    subgraph S["Sandbox — phòng nháp"]
        SB["Actor của Sandbox<br>chỉ chạy lệnh và file được giao"]
    end
    AT["SandboxTemplate — mẫu phòng nháp<br>image công cụ + WorkerPool"] --> SB
    AG["Agent<br>AgentTemplate + Harness"] --> AS
    AS -.->|"sandbox tools (kagent-api)"| SB
    CLI["CLI kagent sandbox<br>gRPC SandboxService"] --> SB
```

Sandbox và Session là **hai thứ riêng**: cấu hình riêng, vòng đời riêng, không cái nào trỏ tới cái nào. Sandbox do agent tạo **không kết thúc** khi Session kết thúc, và không chung file với Session đó.

**Bằng chứng:** 📄 — bảng chọn công cụ và quan hệ Sandbox/Session theo docs; lab 33 dùng CLI và sandbox tools.

**Kiểm chứng:** docs [`sandboxes/about`](../upstream/1.0.1/docs/sandboxes/about.md) (mục *Where the agent loop runs*, *Sandboxes and Sessions*) · lab [33](../labs/33-sandbox/).

---

<a id="template"></a>

## 2. SandboxTemplate — mẫu phòng nháp

> **Nói đơn giản.** Trước khi tạo Sandbox, bạn khai một **SandboxTemplate** (mẫu): dùng image công cụ nào (ví dụ Python), biến môi trường nào, chạy ở WorkerPool nào. kagent tự gắn thêm **chương trình guest** của riêng nó vào mọi Sandbox (hình dung: người trực phòng) — chương trình này nhận lệnh, chạy lệnh, chuyển file. SandboxTemplate phải dựng xong **golden snapshot** thì mới tạo Sandbox được.

### Khai báo

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: SandboxTemplate                # loại resource: SandboxTemplate
metadata:
  name: lab33-python
  namespace: kagent
spec:
  workload:
    image: docker.io/library/python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7   # BẮT BUỘC ghim digest
  env:
    - name: LAB33
      value: "co-env-tu-template"    # chỉ giá trị cố định; lấy từ Secret bị từ chối
  substrate:
    workerPoolRef:
      name: kagent-default
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/
  # egressPolicyRefs: [{name: lab34-pypi}]   # cấp quyền ra mạng, mục 7
```

### Mẫu được dựng ra sao

```mermaid
flowchart LR
    T["SandboxTemplate<br>image công cụ (ghim digest)"] --> R["Revision của SandboxTemplate"]
    GI["Image guest của bản cài<br>Helm config.sandboxes.guestImage"] --> R
    RD["CPU, RAM chung cho mọi Sandbox<br>config.sandboxes.*"] --> R
    R --> AT["ActorTemplate — khuôn phòng"] -->|"chụp golden snapshot"| OK["Ready=True [Prepared]"]
    R -.->|"kéo image hỏng"| BAD["Ready=False [ActorTemplateRetrying]<br>thử lại 15 s, 1 phút, 4 phút, rồi mỗi 10 phút"]
```

1. Apply SandboxTemplate → kagent dựng một **revision**: ghép image công cụ với **image guest** của bản cài và cấu hình CPU/RAM chung.
2. kagent chạy chương trình **guest** của riêng nó trong mọi Sandbox, thay chương trình khởi động của image công cụ; image công cụ chỉ cần có sẵn các chương trình cần dùng.
3. Agent Substrate chụp golden snapshot → `Ready=True [Prepared]`.
4. Mỗi Sandbox ghim revision lúc tạo; sửa SandboxTemplate chỉ ảnh hưởng Sandbox tạo sau; xoá SandboxTemplate không xoá Sandbox đang có.

Điều đã kiểm:

- Kubernetes chặn image chỉ có tag và `env` lấy từ Secret (`strict decoding error`).
- Image digest giả → `Ready=False [ActorTemplateRetrying] golden build failed (GoldenActorCrashed): could not pull image docker.io/library/python@sha256:0000…`.
- Image guest phải đúng bản phát hành: bản cài dùng `ghcr.io/kagent-dev/kagent/sandbox-guest@sha256:16e84a22…`. Chart **không** có giá trị mặc định cho `config.sandboxes.guestImage` — thiếu thì SandboxTemplate không bao giờ `Ready`. Script của repo tự tra digest đúng phiên bản.

> **Docs nói khác:** docs ghim image guest của bản trước (`…sandbox-guest@sha256:35482570…`), khác digest của 1.0.1.

**Bằng chứng:** ✅ lab 33 — `Ready=True [Prepared]` sau 19 s lần đầu (gồm kéo image python); Kubernetes chặn tag và env từ Secret; digest giả → `ActorTemplateRetrying`; digest guest của docs khác bản 1.0.1. 📄 — thiếu `guestImage` thì không bao giờ `Ready` (chưa thử; bản cài bằng `kagent install` để trống — lab 10).

**Kiểm chứng:** docs [`sandboxes/templates`](../upstream/1.0.1/docs/sandboxes/templates.md), [`sandboxes/about#how-a-sandbox-is-built`](../upstream/1.0.1/docs/sandboxes/about.md#how-a-sandbox-is-built) · lab [33](../labs/33-sandbox/) bước A, B, I.

---

<a id="dung-sandbox"></a>

## 3. Dùng một Sandbox bằng CLI

> **Nói đơn giản.** Tạo Sandbox (`create`), chạy lệnh (`exec`), đưa file vào và lấy file ra (`upload`/`download`), suspend và resume (`suspend`/`resume`), xoá (`delete`). Mỗi Sandbox có **TTL** (hạn dùng) — mặc định 1 giờ, tối đa 24 giờ, dùng nhiều cũng không được gia hạn.

Các lệnh dưới **tạo và xoá** Sandbox thật:

```bash
# Tạo — request-id giúp gọi lại an toàn: cùng ID + cùng input trả lại đúng Sandbox đó
SB=$(kagent sandbox create lab33-python --request-id "lab33-$(uuidgen | cut -c1-8)" --ttl=30m -o json | jq -r '.id')

kagent sandbox exec $SB -- pwd                        # /data/workspace — thư mục làm việc mặc định
kagent sandbox upload $SB ./tinh.py tinh.py           # đưa file vào (tối đa 64 MiB)
kagent sandbox exec $SB -- python tinh.py
kagent sandbox download $SB ket-qua.json ./ket-qua.json

# Tiến trình chạy nền: lấy process_id, xem, nối lại, dừng
P=$(kagent sandbox exec $SB --wait=false -o json -- sleep 600 | jq -r 'select(.event == "started").process_id')
kagent sandbox process $SB $P
kagent sandbox kill $SB $P; kagent sandbox wait $SB $P      # mã thoát 137

kagent sandbox suspend $SB; kagent sandbox resume $SB
kagent sandbox list; kagent sandbox get $SB
kagent sandbox delete $SB
```

### Vòng đời

```mermaid
stateDiagram-v2
    [*] --> CREATING: create (request-id)
    CREATING --> READY
    READY --> SUSPENDED: suspend
    SUSPENDED --> READY: resume
    READY --> DELETING: delete hoặc hết hạn
    SUSPENDED --> DELETING
    DELETING --> DELETED
    CREATING --> FAILED
```

Mỗi Sandbox báo hai field: `state` (`RUNTIME_STATE_CREATING/READY/SUSPENDED/FAILED/DELETING/DELETED`) và `operation` (việc vòng đời còn dở: `CREATE`, `SUSPEND`, `RESUME`, `DELETE` hoặc `NONE`). Chạy lệnh và chuyển file cần `READY`. Mỗi lệnh vòng đời chỉ thử **một lần** rồi trả về; gặp lỗi tạm thì việc vẫn treo, gọi lại đúng lệnh đó để làm tiếp.

### Hành vi và giới hạn đo được

| Chủ đề | Thực tế |
|---|---|
| Thư mục, biến môi trường | lệnh bắt đầu ở `/data/workspace`; biến của SandboxTemplate có trong Sandbox |
| Tài nguyên | 1 CPU / 1Gi cho **mọi** Sandbox (Helm `config.sandboxes.*`), SandboxTemplate không đổi được; trong gVisor `nproc` = 2, không có file cgroup |
| Vượt RAM | cấp phát quá 1Gi làm **hỏng cả Sandbox**: lệnh sau treo `DeadlineExceeded`, suspend/resume báo `Runtime operation is pending`, `get` vẫn có thể hiện `READY` — xoá và tạo lại |
| Mạng | không có đường ra nào: `Name or service not known` — tới khi SandboxTemplate chọn EgressPolicy |
| Suspend/resume | `/data` còn; `/tmp` và mọi tiến trình mất; `expires_at` **không** được kéo dài |
| Hết hạn | mặc định 1 giờ, tối đa 24 giờ (`ttl must be between 1s and 24h`); dùng nhiều không gia hạn; Sandbox hạn 2 phút → `RUNTIME_STATE_DELETED` |
| Chuyển file | CLI tối đa 64 MiB (63 MiB lên được, 65 MiB → `upload requires a regular file of at most 64 MiB`); qua MCP chỉ 1 MiB mỗi lần |
| Sở hữu | Sandbox thuộc người tạo: người khác `list` không thấy, `get` → `NotFound` (ở chế độ `insecure` đây chỉ là phân tách theo danh tính tự khai) |
| Đầu ra | Sandbox lưu stdout/stderr của mọi tiến trình vào `/data/guest-logs/` — **ổ bền**, còn qua lần suspend |

Lệnh suspend không đợi tiến trình, luồng đầu ra hay việc chuyển file xong — chỉ suspend khi chạy lại được việc đang làm.

**Bằng chứng:** ✅ lab 33 — mọi dòng của bảng, trừ hai dòng dưới; ✅ lab 34 — `/data/guest-logs/` là ổ bền. 📄 — giới hạn 1 MiB qua MCP; chỉ thử một lần mỗi lệnh vòng đời.

**Kiểm chứng:** docs [`sandboxes/cli`](../upstream/1.0.1/docs/sandboxes/cli.md), [`sandboxes/about`](../upstream/1.0.1/docs/sandboxes/about.md) (mục *Lifecycle*, *Files and processes across suspension*, *Interfaces and limits*) · lab [33](../labs/33-sandbox/) bước C–G.

---

<a id="sandbox-sap"></a>

## 4. Hai bẫy đã gặp: vượt RAM và Worker đầy

> **Nói đơn giản.** Hai cách làm hỏng việc dễ nhất: chạy chương trình **ăn quá 1 GiB RAM** — cả Sandbox hỏng, phải bỏ; và **tạo quá nhiều Sandbox cùng lúc** trên máy nhỏ — Sandbox thứ ba kẹt mãi ở `CREATING`.

```mermaid
flowchart TB
    subgraph OOM["Vượt RAM"]
        O1["tiến trình cấp phát 1,5 GiB"] --> O2["cả Sandbox hỏng<br>mọi lệnh sau treo 30 s → DeadlineExceeded"] --> O3["xoá, tạo Sandbox mới<br>giới hạn bộ nhớ ngay trong chương trình"]
    end
    subgraph FULL["Worker đầy"]
        F1["Worker trên node ~3 CPU / 3 GB<br>chạy được 2 Actor"] --> F2["Sandbox thứ 3: Sandbox operation failed<br>kẹt RUNTIME_STATE_CREATING"] --> F3["xoá Sandbox không dùng<br>hoặc thêm Worker"]
    end
```

Mỗi Sandbox đang chạy giữ 1 CPU / 1Gi như mọi Actor khác ([chương 07](07-runtime.md#worker)). Trên homelab, tạo 4 Sandbox liên tiếp: 2 `READY`, 2 kẹt `CREATING`. Sandbox đang suspend thì không chiếm chỗ.

**Bằng chứng:** ✅ lab 33 — 1,5 GiB làm hỏng Sandbox, lệnh treo 30 s rồi `DeadlineExceeded`; 4 Sandbox thì 2 `READY`, 2 kẹt `CREATING`.

**Kiểm chứng:** lab [33](../labs/33-sandbox/) bước D, H · [troubleshooting](troubleshooting.md).

---

<a id="agent-sandbox"></a>

## 5. Agent dùng Sandbox để chạy code

> **Nói đơn giản.** Gắn cho agent bộ **sandbox tools** (có sẵn trong MCP `kagent-api`), agent tự tạo Sandbox, viết code, chạy, đọc kết quả rồi xoá Sandbox — hoặc giữ lại nếu bạn dặn. Bẫy: Sandbox **không tự bị xoá** khi lượt hỏng, nên Sandbox sót tích lại và chiếm chỗ.

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant A as Agent (Actor của Session)
    participant K as MCP kagent-api
    participant S as Sandbox (Actor riêng)
    U->>A: viết và chạy chương trình Python
    A->>K: tạo Sandbox từ SandboxTemplate lab33-python
    K->>S: create
    A->>K: upload file, exec
    K->>S: chạy
    S-->>A: đầu ra, mã thoát
    A->>K: xoá Sandbox (hoặc giữ nếu được dặn)
    A-->>U: kết quả + mã Sandbox
```

Cần biết:

- Sandbox do agent tạo thuộc **danh tính của kết nối MCP của agent**, không phải người đang nói chuyện với agent. Bật `config.runtimeDefaults.tokenPropagation.enabled` thì harness chuyển danh tính + token của người gọi tới **mọi** MCP server ([chương 10](10-bao-mat.md#tool-server)).
- Sandbox **không theo vòng đời Session**: lượt hỏng (429/503) vẫn để lại Sandbox đang chạy; lượt thử lại thấy Worker đầy, Sandbox mới kẹt `CREATING` và agent báo không chạy được code. Cần việc dọn (TTL ngắn, `kagent sandbox list` / `delete`). Lab 33 bọc lượt hỏi bằng hàm `ask_sb` xoá Sandbox sót trước mỗi lần thử.

**Bằng chứng:** ✅ lab 33 — agent viết và chạy Python in 10 số nguyên tố đầu tiên, 23–31 s mỗi lượt; Sandbox sót sau lượt 429/503 làm Sandbox mới kẹt `CREATING`. 📄 — chủ sở hữu là danh tính MCP của agent; `tokenPropagation`.

**Kiểm chứng:** docs [`sandboxes/agent-sandbox-tools`](../upstream/1.0.1/docs/sandboxes/agent-sandbox-tools.md) · lab [33](../labs/33-sandbox/) bước H.

---

<a id="egress"></a>

## 6. Egress: mặc định chặn, danh sách tự lập

> **Nói đơn giản.** Mọi Actor (của agent hay của Sandbox) muốn ra ngoài đều phải qua **egress gateway** (hình dung: phòng bảo vệ cổng ra), và mặc định **không ai được đi**. kagent tự lập danh sách đích "được đi" từ AgentTemplate (model nào, tool nào). Muốn đi thêm nơi khác — ví dụ tải thư viện Python từ pypi.org — bạn cấp phép bằng resource **EgressPolicy** (hình dung: giấy phép ra cổng).

```mermaid
flowchart LR
    subgraph INF["Tự lập từ revision (agent)"]
        I1["địa chỉ model — ModelConfig"]
        I2["RemoteMCPServer, tool HTTP/SSE"]
        I3["nguồn skill — kho OCI, git"]
        I4["nơi nhận số liệu OpenTelemetry"]
    end
    subgraph EP["Cấp thêm bằng EgressPolicy"]
        E1["spec.egressPolicyRefs<br>của Agent hoặc SandboxTemplate"]
    end
    INF --> POL["egress policy của Actor<br>(1 rule / tên + cổng, tối đa 256 rule)"]
    EP --> POL
    POL --> G["egress gateway"]
```

- Agent chỉ có model và MCP mặc định thì danh sách có đúng hai đích. Sandbox không có đích nào tự lập — không chọn EgressPolicy là **không có mạng**.
- Danh sách tự lập được **chốt lúc biên dịch revision**: Session cũ không đổi danh sách khi sửa AgentTemplate. Riêng EgressPolicy là ngoại lệ: sửa `egressPolicyRefs` hay nội dung EgressPolicy áp **ngay** cho Actor đang chạy và đang suspend.
- EgressPolicy chỉ **thêm** được đích, không bớt được đích kagent tự lập.

**Bằng chứng:** ✅ lab 11 — đúng hai đích; ✅ lab 33 — Sandbox không có mạng; ✅ lab 34 — sửa EgressPolicy áp ngay cho Actor đang chạy. 📄 — chốt lúc biên dịch, chỉ thêm không bớt, trần 256 rule.

**Kiểm chứng:** docs [`about/substrate-runtime/networking-and-egress#policy-generation`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md#policy-generation), [`#policy-changes`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md#policy-changes) · lab [11](../labs/11-modelconfig/), [34](../labs/34-egress-policy/).

---

<a id="egresspolicy"></a>

## 7. EgressPolicy: cấp đích, chèn credential

> **Nói đơn giản.** Một EgressPolicy là **danh sách đích được đi thêm**. Mỗi đích ghi dạng **origin** — giao thức + tên + cổng, ví dụ `https://pypi.org` (không có đường dẫn phía sau). Có thể dùng `*` thay **đúng một** phần tên. Với đích cần credential, egress gateway sẽ **chèn giá trị thật** lấy từ Secret — giống API key của model ở chương 04.

### Cấp đích

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: EgressPolicy                   # loại resource: EgressPolicy
metadata:
  name: lab34-pypi
  namespace: kagent
spec:
  destinations:
    - origin: https://pypi.org                 # giao thức + tên + (cổng), KHÔNG có đường dẫn
    - origin: https://files.pythonhosted.org
---
apiVersion: api.kagent.dev/v1alpha3
kind: EgressPolicy
metadata:
  name: lab34-wildcard
  namespace: kagent
spec:
  destinations:
    - origin: https://*.github.com             # * chỉ thay đúng một phần tên ngoài cùng bên trái
```

Chọn EgressPolicy ở Agent hoặc SandboxTemplate:

```yaml
spec:
  egressPolicyRefs:
    - name: lab34-pypi
    - name: lab34-wildcard
```

```mermaid
sequenceDiagram
    participant O as Người vận hành
    participant K as kagent
    participant G as Egress gateway
    participant S as Sandbox đang chạy
    S->>G: pip install six → bị chặn (NameResolutionError)
    O->>K: thêm lab34-pypi vào egressPolicyRefs
    K->>G: cập nhật egress policy của Actor (egress gateway cache 10 s)
    K-->>O: EgressPoliciesApplied=True [Applied]
    S->>G: pip install six (sau ~5 s) → cài được six 1.17.0
```

Đo được:

- Chưa cấp: Agent `blocked`; Sandbox chạy `pip` lỗi `NameResolutionError` rồi `No matching distribution`.
- Sau khi gắn EgressPolicy (chờ 5 s): Agent `reachable`, Sandbox cài được `six 1.17.0` — **không** phải tạo lại Session hay Sandbox.
- `*.github.com`: `api.github.com` tới được, `github.com` thì không. Dấu `*` khớp đúng một phần tên: không khớp `github.com`, cũng không khớp `a.b.github.com`.

### Chèn credential

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: EgressPolicy
metadata:
  name: lab34-httpbin
  namespace: kagent
spec:
  destinations:
    - origin: https://httpbin.org            # có credential thì origin phải chính xác, không dùng *
      authentication:
        header: X-Lab34-Token
        prefix: "Bearer "                    # ghi cả dấu cách cuối
        secretKeyRef:                        # hoặc actorJwt: {audiences: [...]} — chọn đúng một
          name: lab34-token
          key: token
```

```mermaid
flowchart LR
    S["Chương trình trong Sandbox<br>gửi X-Lab34-Token: kagent-credential-injected"] --> G["Egress gateway"]
    K[("Secret lab34-token")] -.-> G
    G -->|"X-Lab34-Token: Bearer token-gia-lab34"| D["httpbin.org"]
    S2["Chương trình KHÔNG gửi header"] --> G2["Egress gateway"] -->|"không thêm gì"| D2["httpbin.org"]
```

- Egress gateway chỉ **thay** header mà chương trình đã gửi (giá trị giữ chỗ — placeholder `kagent-credential-injected`) bằng `prefix` + giá trị trong Secret; chương trình không gửi header thì egress gateway **không thêm**.
- Giá trị trong Secret không có trong biến môi trường của Sandbox. **Nhưng** nếu dịch vụ bên ngoài gửi lại giá trị (httpbin `/headers`) và chương trình in ra, giá trị nằm lại trong `/data/guest-logs/proc-….stdout` — ổ bền.
- `actorJwt` thay cho Secret: egress gateway cấp JWT của Actor (1–16 giá trị "dành cho ai", hạn 300–3600 s), hợp với API nội bộ cần biết agent nào gọi.
- Credential gửi tới origin `http` (không có TLS — [nhập môn 4](nhap-mon/04-mang-va-bao-mat-can-ban.md#tls)) đọc được trên đoạn đường từ egress gateway tới đích.

### Luật của origin và giới hạn

Kubernetes từ chối ngay lúc apply: origin là **địa chỉ IP**, có **đường dẫn**, `*` đứng một mình, `https://*.com`, dấu `*` **kèm credential**, header điều khiển đường đi như `Host`.

| Giới hạn | Giá trị |
|---|---|
| EgressPolicy một Agent/SandboxTemplate chọn | 16 |
| Đích trong một EgressPolicy | 64 |
| Rule trong egress policy đã biên dịch của một Actor (tính cả đích tự lập) | 256 |
| Header credential cho một origin | 16 |

**Ranh giới là namespace.** EgressPolicy theo namespace, Agent chỉ chọn được EgressPolicy cùng namespace. Và kagent **không kiểm ai được chọn EgressPolicy**: ai sửa được Agent hay SandboxTemplate trong một namespace là dùng được mọi EgressPolicy (và credential) trong namespace đó ([chương 10](10-bao-mat.md#mang)).

**Bằng chứng:** ✅ lab 34 — `blocked`/`reachable`, `six 1.17.0` sau 5 s không tạo lại; `*.github.com` khớp `api.github.com`, không khớp `github.com`; egress gateway chỉ thay header đã gửi (`co gui header: Bearer token-gia-lab34`, `khong gui header: None`); giá trị không có trong biến môi trường nhưng nằm lại trong `/data/guest-logs`; 6 trường hợp origin bị từ chối; EgressPolicy ở `lab34-khac` → `EgressPolicyNotFound`. 📄 — `actorJwt`, bảng giới hạn, không kiểm ai được chọn EgressPolicy.

**Kiểm chứng:** docs [`agents/egress-policies`](../upstream/1.0.1/docs/agents/egress-policies.md) (mục *Grant access*, *Inject a credential*, *Origin format and limits*, *Access control*) · lab [34](../labs/34-egress-policy/) bước A–E.

---

<a id="loi-policy"></a>

## 8. Lỗi EgressPolicy chỉ lộ ở một condition

> **Nói đơn giản.** EgressPolicy viết sai **không** làm agent ngừng "sẵn sàng" — agent vẫn chạy, chỉ là không ra được mạng. Lỗi chỉ hiện ở **một condition** tên `EgressPoliciesApplied`; không xem condition này thì không biết.

| Tình huống | `EgressPoliciesApplied` |
|---|---|
| EgressPolicy không tồn tại hoặc ở namespace khác | `False [EgressPolicyNotFound] kagent/…: … not found` |
| Secret của credential không có | `False [InvalidEgressPolicy] … resolve Secret "lab34-khong-co": … not found` |
| hai EgressPolicy khác prefix/Secret cho cùng origin + header | `False [EgressGrantConflict] new grants are held until the conflict is resolved; first conflict: conflicting credentials for https://httpbin.org:443 header x-lab34-token` |
| một tên sai định dạng trong danh sách (`Node-Deps`) | `False [InvalidEgressPolicy]` và **mọi** quyền của danh sách bị thu hồi |
| mọi thứ đúng | `True [Applied] All requested egress grants are admitted` |

Lệnh xem nhanh (chỉ đọc):

```bash
kubectl -n kagent get agents.api.kagent.dev <ten> \
  -o jsonpath='{range .status.conditions[?(@.type=="EgressPoliciesApplied")]}{.status} [{.reason}] {.message}{"\n"}{end}'
```

**Bằng chứng:** ✅ lab 34 — năm dòng của bảng, kể cả việc một tên sai thu hồi mọi quyền.

**Kiểm chứng:** docs [`agents/egress-policies#troubleshoot-a-grant`](../upstream/1.0.1/docs/agents/egress-policies.md#troubleshoot-a-grant) · lab [34](../labs/34-egress-policy/) bước F.

---

<a id="chan-doan"></a>

## 9. Chẩn đoán một lần bị chặn

> **Nói đơn giản.** Ở bản cài này, đích không được phép bị chặn ngay ở bước **phân giải DNS** (hình dung: tra danh bạ): chương trình hỏi "pypi.org ở đâu?" và nhận câu "không biết tên này". Yêu cầu chưa bao giờ tới egress gateway — nên **không ai ghi lại** lần bị chặn đó. Thấy lỗi "không phân giải được tên" trong sandbox thì nghĩ ngay: **chưa được cấp phép**.

```mermaid
flowchart TB
    A["Chương trình trong sandbox gọi một đích"] --> B{"atunnel trong Worker:<br>tên này có được phép?"}
    B -->|"không"| C["Name or service not known / NameResolutionError<br>KHÔNG có dòng nhật ký ở đâu cả"]
    B -->|"có"| D["Egress gateway"]
    D -->|"được phép"| E["egress gateway ghi log về đích đó<br>(lab 34: 57 dòng cho một lần tải pypi.org)"]
    D -->|"503"| F["lỗi cài đặt: egress gateway không tới được ate-api-server<br>hoặc k8s-credential-provider"]
```

Bản cài này chạy `ate-controller` với `--dns-egress-policy=enforce-in-atunnel`: tên miền không được phép bị chặn **ngay ở bước phân giải tên**, yêu cầu không bao giờ tới egress gateway. Vì vậy:

1. Thấy `Name or service not known` / `NameResolutionError` trong sandbox = đích đó **chưa được cấp**.
2. Kiểm ô `EgressPoliciesApplied` của Agent/SandboxTemplate (mục 8).
3. Lấy AgentTemplate + EgressPolicy làm nguồn sự thật: egress policy đã biên dịch của Actor không đọc được bằng `kubectl`.
4. Egress gateway trả `503` là lỗi cài đặt, không phải bị chặn.

> **Docs nói khác:** docs tả yêu cầu bị chặn để lại dòng `http.status=403 … reason=Authorization` trong nhật ký `atenet-egress` (container `agentgateway`). Trên bản cài này không có dòng nào như vậy; cả atelet và Worker cũng không ghi lần từ chối — **không có cách kiểm tra lại ai đã cố ra đâu** (audit).

**Bằng chứng:** ✅ lab 34 — chặn ở bước phân giải tên, 57 dòng nhật ký cho một lần tải pypi.org được phép, không có dòng 403 nào ở egress gateway, atelet hay Worker. 📄 — ý nghĩa của mã 503.

**Kiểm chứng:** docs [`about/substrate-runtime/networking-and-egress#diagnose-a-denied-request`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md#diagnose-a-denied-request) · lab [34](../labs/34-egress-policy/) bước G.

---

## Tóm tắt

- Sandbox là môi trường nháp tạo qua API, chạy trên một Actor của Agent Substrate; cấu hình bằng SandboxTemplate (image ghim digest + image guest của bản cài). Sandbox và Session hoàn toàn tách rời.
- Sandbox: thư mục `/data/workspace`, 1 CPU / 1Gi chung cho mọi Sandbox, vượt RAM là hỏng cả Sandbox, TTL mặc định 1 giờ (tối đa 24 giờ, không gia hạn), chuyển file ≤ 64 MiB, suspend thì mất tiến trình; đầu ra lưu bền trong `/data/guest-logs`.
- Agent tự tạo Sandbox bằng sandbox tools của `kagent-api`; Sandbox sót sau lượt hỏng chiếm chỗ — Worker nhỏ đầy rất nhanh.
- Egress mặc định chặn; danh sách tự lập từ revision cộng EgressPolicy; sửa EgressPolicy áp ngay cho Actor đang chạy. Credential: egress gateway chỉ thay header giữ chỗ, không tự thêm.
- Lỗi EgressPolicy chỉ hiện ở `EgressPoliciesApplied`; một tên sai thu hồi mọi quyền. Lần bị chặn dừng ở bước phân giải tên và không để lại nhật ký.

**Đọc tiếp:** [chương 09 — Harness khác và BYO](09-harness-khac-va-byo.md).
