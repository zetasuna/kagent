# 08 — Sandbox và egress

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Số đo và hành vi lấy từ lab 33 (Sandbox) và lab 34 (EgressPolicy) trên homelab.

**Đọc xong chương này bạn trả lời được**

1. "Sandbox" trong kagent có hai nghĩa nào; khi nào dùng một Sandbox riêng thay vì để agent tự làm.
2. Tạo và dùng Sandbox thế nào, nó sống bao lâu, giữ được gì, giới hạn ra sao.
3. Cho agent chạy code trong Sandbox: cơ chế và những bẫy đã gặp.
4. Mạng đi ra mặc định bị chặn thế nào, cấp thêm đích và chèn credential bằng EgressPolicy ra sao.
5. Lần bị chặn không để lại log — chẩn đoán bằng cách nào.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md#actor) (Actor), [chương 02](02-kien-truc.md#mang) (router, egress gateway), [chương 07](07-runtime.md) (snapshot, Worker).

---

<a id="hai-nghia"></a>

## 1. Hai nghĩa của "sandbox"

- **Ranh giới cô lập** — mọi Actor (mọi Session của mọi agent) đều chạy trong sandbox gVisor hoặc microVM. Đây là chuyện của runtime, [chương 07](07-runtime.md).
- **Sandbox (tài nguyên)** — một môi trường nháp mà người gọi **tạo, dùng, xoá qua API của kagent** để chạy lệnh và làm việc với file. Nó cũng chạy trên một Actor, nên cũng nằm sau ranh giới cô lập. Chương này nói về nghĩa thứ hai.

Chọn công cụ theo câu hỏi "vòng lặp agent chạy ở đâu":

| Vòng lặp agent chạy ở | Thứ chạy trong môi trường cô lập | Dùng |
|---|---|---|
| trong cluster, như một agent của kagent | toàn bộ agent: engine, tool, file làm việc | Agent + Session ([chương 01](01-khai-niem-cot-loi.md)) |
| trong cluster, agent cần chỗ riêng để chạy code | chỉ phần code agent giao | Agent + sandbox tools của MCP `kagent-api` (mục 5) |
| ngoài cluster, trong MCP client (Claude Code, Cursor…) | chỉ code/lệnh client gửi | sandbox tools của MCP server kagent (lab 43) |
| trong ứng dụng của bạn | chỉ code/lệnh ứng dụng gửi | gRPC `SandboxService` (lab 42) |
| không có agent, người gõ lệnh | lệnh và file từ terminal | CLI `kagent sandbox` |

```mermaid
flowchart LR
    subgraph A["Agent + Session"]
        AS["Actor session-…<br>engine + tool + /data của agent"]
    end
    subgraph S["Sandbox"]
        SB["Actor của Sandbox<br>chỉ chạy lệnh và file được giao"]
    end
    AT["SandboxTemplate<br>image tools + WorkerPool"] --> SB
    AG["Agent<br>AgentTemplate + Harness"] --> AS
    AS -.->|"sandbox tools (kagent-api)"| SB
    CLI["kagent sandbox CLI<br>gRPC SandboxService"] --> SB
```

Sandbox và Session là **hai runtime riêng**: cấu hình riêng, vòng đời riêng, không cái nào trỏ tới cái nào. Sandbox do agent tạo **không kết thúc** khi Session của agent kết thúc, và không chung file với Session đó.

**Kiểm chứng:** docs [`sandboxes/about`](../upstream/1.0.1/docs/sandboxes/about.md) (mục *Where the agent loop runs*, *Sandboxes and Sessions*) · lab [33](../labs/33-sandbox/).

---

<a id="template"></a>

## 2. SandboxTemplate

### Khai báo

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: SandboxTemplate
metadata:
  name: lab33-python
  namespace: kagent
spec:
  workload:
    image: docker.io/library/python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7   # BẮT BUỘC pin digest
  env:
    - name: LAB33
      value: "co-env-tu-template"    # chỉ giá trị cố định; env lấy từ Secret bị từ chối
  substrate:
    workerPoolRef:
      name: kagent-default
    snapshotPolicy:
      location: s3://ate-snapshots/kagent/
  # egressPolicyRefs: [{name: lab34-pypi}]   # cấp mạng, mục 7
```

### Template được dựng ra sao

```mermaid
flowchart LR
    T["SandboxTemplate<br>image tools (pin digest)"] --> R["Revision của template"]
    GI["Guest image của bản cài<br>Helm config.sandboxes.guestImage"] --> R
    RD["CPU, RAM toàn cục<br>config.sandboxes.*"] --> R
    R --> AT["ActorTemplate"] -->|"chụp golden snapshot"| OK["Ready=True [Prepared]"]
    R -.->|"kéo image hỏng"| BAD["Ready=False [ActorTemplateRetrying]<br>thử lại 15 s, 1 phút, 4 phút, rồi mỗi 10 phút"]
```

1. Apply template → kagent dựng một **revision**: ghép image tools với **guest image** của bản cài và cấu hình CPU/RAM toàn cục.
2. kagent chạy chương trình **guest** của riêng nó trong mọi Sandbox, thay entrypoint của image tools; image tools chỉ cần cung cấp các chương trình đã cài sẵn.
3. Substrate chụp golden snapshot → `Ready=True [Prepared]` (✅ lab 33: 19 s lần đầu, gồm kéo image python).
4. Mỗi Sandbox ghim revision lúc tạo; sửa template chỉ ảnh hưởng Sandbox tạo sau; xoá template không xoá Sandbox đang có.

Điều đã kiểm (✅ lab 33):

- API chặn image chỉ có tag và `env` lấy từ Secret (`strict decoding error`).
- Image digest giả → `Ready=False [ActorTemplateRetrying] golden build failed (GoldenActorCrashed): could not pull image docker.io/library/python@sha256:0000…`.
- Guest image phải đúng bản phát hành: bản cài dùng `ghcr.io/kagent-dev/kagent/sandbox-guest@sha256:16e84a22…`. Chart **không** có giá trị mặc định cho `config.sandboxes.guestImage` — thiếu thì template không bao giờ Ready (📄, chưa thử; bản cài CLI để trống — lab 10). Script của repo tự tra digest đúng phiên bản.

> **Docs nói khác:** docs ghim guest image của bản trước (`…sandbox-guest@sha256:35482570…`), khác digest của 1.0.1 (✅ lab 33).

**Kiểm chứng:** docs [`sandboxes/templates`](../upstream/1.0.1/docs/sandboxes/templates.md), [`sandboxes/about#how-a-sandbox-is-built`](../upstream/1.0.1/docs/sandboxes/about.md#how-a-sandbox-is-built) · lab [33](../labs/33-sandbox/) bước A, B, I.

---

<a id="dung-sandbox"></a>

## 3. Dùng một Sandbox bằng CLI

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

Mỗi Sandbox báo hai field: `state` (`RUNTIME_STATE_CREATING/READY/SUSPENDED/FAILED/DELETING/DELETED`) và `operation` (việc vòng đời còn dở: `CREATE`, `SUSPEND`, `RESUME`, `DELETE` hoặc `NONE`). Lệnh chạy và thao tác file cần `READY`. Mỗi lời gọi vòng đời chỉ thử **một lần** rồi trả về; lỗi tạm thì việc vẫn treo, gọi lại đúng lệnh đó để làm tiếp.

### Hành vi và giới hạn đo được (✅ lab 33)

| Chủ đề | Thực tế |
|---|---|
| Thư mục, env | lệnh bắt đầu ở `/data/workspace`; env của template có trong Sandbox |
| Tài nguyên | 1 CPU / 1Gi cho **mọi** Sandbox (Helm `config.sandboxes.*`), template không đổi được; trong gVisor `nproc` = 2, không có file cgroup |
| Vượt RAM | cấp phát quá 1Gi làm **hỏng cả Sandbox**: lệnh sau treo `DeadlineExceeded`, suspend/resume báo `Runtime operation is pending`, `get` vẫn có thể hiện `READY` — xoá và tạo lại |
| Mạng | không có đường ra nào: `Name or service not known` — tới khi template chọn EgressPolicy |
| Ngủ/thức | `/data` còn; `/tmp` và mọi tiến trình mất; `expires_at` **không** được kéo dài |
| Hết hạn | mặc định 1 giờ, tối đa 24 giờ (`ttl must be between 1s and 24h`); hoạt động không gia hạn; Sandbox 2 phút → `RUNTIME_STATE_DELETED` |
| Chuyển file | CLI tối đa 64 MiB (63 MiB lên được, 65 MiB → `upload requires a regular file of at most 64 MiB`); qua MCP chỉ 1 MiB mỗi lần (📄) |
| Sở hữu | Sandbox thuộc người tạo: người khác `list` không thấy, `get` → `NotFound` (ở chế độ `insecure` đây chỉ là phân tách theo danh tính tự khai) |
| Output | Sandbox lưu stdout/stderr của mọi tiến trình vào `/data/guest-logs/` — **volume bền** (✅ lab 34) |

Suspend không đợi tiến trình, luồng output hay việc chuyển file xong — chỉ suspend khi chạy lại được việc đang làm.

**Kiểm chứng:** docs [`sandboxes/cli`](../upstream/1.0.1/docs/sandboxes/cli.md), [`sandboxes/about`](../upstream/1.0.1/docs/sandboxes/about.md) (mục *Lifecycle*, *Files and processes across suspension*, *Interfaces and limits*) · lab [33](../labs/33-sandbox/) bước C–G.

---

<a id="sandbox-sap"></a>

## 4. Hai bẫy đã gặp: vượt RAM và Worker đầy

```mermaid
flowchart TB
    subgraph OOM["Vượt RAM"]
        O1["tiến trình cấp phát 1,5 GiB"] --> O2["cả Sandbox hỏng<br>mọi lệnh sau treo 30 s → DeadlineExceeded"] --> O3["xoá, tạo Sandbox mới<br>giới hạn bộ nhớ ngay trong chương trình"]
    end
    subgraph FULL["Worker đầy"]
        F1["Worker trên node ~3 CPU / 3 GB<br>chạy được 2 Actor"] --> F2["Sandbox thứ 3: Sandbox operation failed<br>kẹt RUNTIME_STATE_CREATING"] --> F3["xoá Sandbox không dùng<br>hoặc thêm Worker"]
    end
```

Mỗi Sandbox đang chạy giữ 1 CPU / 1Gi như mọi Actor ([chương 07](07-runtime.md)). Trên homelab, tạo 4 Sandbox liên tiếp: 2 `READY`, 2 kẹt `CREATING` (✅ lab 33). Sandbox ngủ thì không chiếm chỗ.

**Kiểm chứng:** lab [33](../labs/33-sandbox/) bước D, H · [troubleshooting](troubleshooting.md).

---

<a id="agent-sandbox"></a>

## 5. Agent dùng Sandbox để chạy code

Agent gắn các **sandbox tools** của MCP server `kagent-api` (chart cài sẵn) thì tự tạo Sandbox, chạy code trong đó rồi xoá hoặc giữ lại theo yêu cầu (✅ lab 33: viết và chạy Python in 10 số nguyên tố đầu tiên, 23–31 s mỗi lượt).

```mermaid
sequenceDiagram
    participant U as Người dùng
    participant A as Agent (Actor của Session)
    participant K as MCP kagent-api
    participant S as Sandbox (Actor riêng)
    U->>A: viết và chạy chương trình Python
    A->>K: tạo Sandbox từ template lab33-python
    K->>S: create
    A->>K: upload file, exec
    K->>S: chạy
    S-->>A: output, mã thoát
    A->>K: xoá Sandbox (hoặc giữ nếu được dặn)
    A-->>U: kết quả + ID Sandbox
```

Cần biết:

- Sandbox do agent tạo thuộc **danh tính của kết nối MCP của agent**, không phải người đang nói chuyện với agent. Bật `config.runtimeDefaults.tokenPropagation.enabled` thì runtime chuyển danh tính + credential của người gọi tới **mọi** MCP server (📄, [chương 10](10-bao-mat.md)).
- Sandbox **không thuộc vòng đời Session**: lượt hỏng (429/503) vẫn để lại Sandbox đang chạy; lượt thử lại thấy Worker đầy, Sandbox mới kẹt `CREATING` và agent báo không chạy được code (✅ lab 33). Cần việc dọn Sandbox (TTL ngắn, `kagent sandbox list` / `delete`). Lab 33 bọc lượt hỏi bằng hàm `ask_sb` xoá Sandbox sót trước mỗi lần thử.

**Kiểm chứng:** docs [`sandboxes/agent-sandbox-tools`](../upstream/1.0.1/docs/sandboxes/agent-sandbox-tools.md) · lab [33](../labs/33-sandbox/) bước H.

---

<a id="egress"></a>

## 6. Egress: mặc định chặn, đích tự suy ra

Mọi kết nối đi ra của một Actor (agent hay Sandbox) đều qua egress gateway, mặc định **chặn**. Đích được phép gồm:

```mermaid
flowchart LR
    subgraph INF["Suy ra từ revision (agent)"]
        I1["endpoint model — ModelConfig"]
        I2["RemoteMCPServer, tool HTTP/SSE"]
        I3["nguồn skill — registry OCI, git"]
        I4["collector OpenTelemetry"]
    end
    subgraph EP["Cấp thêm bằng EgressPolicy"]
        E1["spec.egressPolicyRefs<br>của Agent hoặc SandboxTemplate"]
    end
    INF --> POL["policy của Actor<br>(1 luật / host + cổng, tối đa 256 luật)"]
    EP --> POL
    POL --> G["egress gateway"]
```

- Agent chỉ có model và MCP mặc định thì policy có đúng hai đích (✅ lab 11). Sandbox không có đích suy ra nào — không chọn EgressPolicy là **không có mạng**.
- Tập đích suy ra được **chốt lúc biên dịch revision**: Session cũ không đổi đích khi sửa AgentTemplate. Riêng EgressPolicy là ngoại lệ: sửa `egressPolicyRefs` hay nội dung policy áp **ngay** cho Actor đang chạy và đang ngủ.
- EgressPolicy chỉ **thêm** được đích, không bớt được đích kagent tự suy ra.

**Kiểm chứng:** docs [`about/substrate-runtime/networking-and-egress#policy-generation`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md#policy-generation), [`#policy-changes`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md#policy-changes) · lab [11](../labs/11-modelconfig/), [34](../labs/34-egress-policy/).

---

<a id="egresspolicy"></a>

## 7. EgressPolicy: cấp đích, chèn credential

### Cấp đích

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: EgressPolicy
metadata:
  name: lab34-pypi
  namespace: kagent
spec:
  destinations:
    - origin: https://pypi.org                 # scheme + tên + (cổng), KHÔNG có path
    - origin: https://files.pythonhosted.org
---
apiVersion: api.kagent.dev/v1alpha3
kind: EgressPolicy
metadata:
  name: lab34-wildcard
  namespace: kagent
spec:
  destinations:
    - origin: https://*.github.com             # * chỉ thay đúng một nhãn trái cùng
```

Chọn policy ở Agent hoặc SandboxTemplate:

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
    participant G as egress gateway
    participant S as Sandbox đang chạy
    S->>G: pip install six → bị chặn (NameResolutionError)
    O->>K: thêm lab34-pypi vào egressPolicyRefs
    K->>G: cập nhật policy của Actor (gateway cache 10 s)
    K-->>O: EgressPoliciesApplied=True [Applied]
    S->>G: pip install six (sau ~5 s) → cài được six 1.17.0
```

Đo được (✅ lab 34):

- Chưa cấp: Agent `blocked`; Sandbox `pip` lỗi `NameResolutionError` rồi `No matching distribution`.
- Sau khi gắn policy (chờ 5 s): Agent `reachable`, Sandbox cài được `six 1.17.0` — **không** phải tạo lại Session hay Sandbox.
- Wildcard `*.github.com`: `api.github.com` tới được, `github.com` thì không. Wildcard khớp đúng một nhãn: không khớp `github.com`, cũng không khớp `a.b.github.com`.

### Chèn credential

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: EgressPolicy
metadata:
  name: lab34-httpbin
  namespace: kagent
spec:
  destinations:
    - origin: https://httpbin.org            # có credential thì origin phải chính xác, không wildcard
      authentication:
        header: X-Lab34-Token
        prefix: "Bearer "                    # ghi cả dấu cách cuối
        secretKeyRef:                        # hoặc actorJwt: {audiences: [...]} — chọn đúng một
          name: lab34-token
          key: token
```

```mermaid
flowchart LR
    S["Chương trình trong Sandbox<br>gửi X-Lab34-Token: kagent-credential-injected"] --> G["egress gateway"]
    K[("Secret lab34-token")] -.-> G
    G -->|"X-Lab34-Token: Bearer token-gia-lab34"| D["httpbin.org"]
    S2["Chương trình KHÔNG gửi header"] --> G2["egress gateway"] -->|"không thêm gì"| D2["httpbin.org"]
```

- Gateway chỉ **thay** header client đã gửi (giá trị giữ chỗ `kagent-credential-injected`) bằng `prefix` + giá trị Secret; client không gửi header thì gateway **không thêm** (✅ lab 34: `co gui header: Bearer token-gia-lab34`, `khong gui header: None`).
- Giá trị Secret không có trong env của Sandbox (✅ lab 34). **Nhưng** nếu dịch vụ ngoài trả lại giá trị (httpbin `/headers`) và chương trình in ra, giá trị nằm lại trong `/data/guest-logs/proc-….stdout` — volume bền (✅ lab 34).
- `actorJwt` thay cho Secret: gateway cấp JWT của Actor (1–16 audience, hạn 300–3600 s), hợp với API nội bộ cần biết agent nào gọi (📄).
- Credential trên origin `http` (không TLS) đọc được trên đoạn từ gateway tới đích.

### Luật của origin và giới hạn

API server từ chối ngay lúc apply (✅ lab 34, 6 trường hợp): origin là **IP**, có **path**, `*` đứng một mình, `https://*.com`, wildcard **kèm credential**, header điều khiển định tuyến như `Host`.

| Giới hạn | Giá trị |
|---|---|
| Policy một Agent/SandboxTemplate chọn | 16 |
| Đích trong một policy | 64 |
| Luật trong policy biên dịch của một Actor (tính cả đích suy ra) | 256 |
| Header credential cho một origin | 16 |

**Ranh giới là namespace.** EgressPolicy theo namespace, Agent chỉ chọn được policy cùng namespace (✅ lab 34: policy ở `lab34-khac` → `EgressPolicyNotFound`). Và kagent **không kiểm ai được chọn policy**: ai sửa được Agent hay SandboxTemplate trong một namespace là dùng được mọi policy (và credential) trong namespace đó (📄, [chương 10](10-bao-mat.md)).

**Kiểm chứng:** docs [`agents/egress-policies`](../upstream/1.0.1/docs/agents/egress-policies.md) (mục *Grant access*, *Inject a credential*, *Origin format and limits*, *Access control*) · lab [34](../labs/34-egress-policy/) bước A–E.

---

<a id="loi-policy"></a>

## 8. Lỗi policy chỉ lộ ở một condition

Policy hỏng **không** làm Agent mất `Ready` — agent vẫn chạy, chỉ thiếu quyền ra mạng. Lỗi nằm ở condition `EgressPoliciesApplied` của Agent hoặc SandboxTemplate (✅ lab 34):

| Tình huống | `EgressPoliciesApplied` |
|---|---|
| policy không tồn tại hoặc ở namespace khác | `False [EgressPolicyNotFound] kagent/…: … not found` |
| Secret của credential không có | `False [InvalidEgressPolicy] … resolve Secret "lab34-khong-co": … not found` |
| hai policy khác prefix/Secret cho cùng origin + header | `False [EgressGrantConflict] new grants are held until the conflict is resolved; first conflict: conflicting credentials for https://httpbin.org:443 header x-lab34-token` |
| một tên sai định dạng trong danh sách (`Node-Deps`) | `False [InvalidEgressPolicy]` và **mọi** grant của danh sách bị thu hồi |
| mọi thứ đúng | `True [Applied] All requested egress grants are admitted` |

Lệnh xem nhanh:

```bash
kubectl -n kagent get agents.api.kagent.dev <ten> \
  -o jsonpath='{range .status.conditions[?(@.type=="EgressPoliciesApplied")]}{.status} [{.reason}] {.message}{"\n"}{end}'
```

**Kiểm chứng:** docs [`agents/egress-policies#troubleshoot-a-grant`](../upstream/1.0.1/docs/agents/egress-policies.md#troubleshoot-a-grant) · lab [34](../labs/34-egress-policy/) bước F.

---

<a id="chan-doan"></a>

## 9. Chẩn đoán một lần bị chặn

```mermaid
flowchart TB
    A["Chương trình trong Actor gọi một đích"] --> B{"atunnel trong Worker:<br>tên này có được phép?"}
    B -->|"không"| C["Name or service not known / NameResolutionError<br>KHÔNG có log ở đâu cả"]
    B -->|"có"| D["egress gateway"]
    D -->|"được phép"| E["gateway ghi log về host đó<br>(lab 34: 57 dòng cho một lần tải pypi.org)"]
    D -->|"503"| F["lỗi cài đặt: gateway không tới control plane<br>hoặc credential provider"]
```

Bản cài này chạy `ate-controller` với `--dns-egress-policy=enforce-in-atunnel`: tên miền không được phép bị chặn **ngay ở bước phân giải tên**, request không bao giờ tới gateway (✅ lab 34). Vì vậy:

1. Thấy `Name or service not known` / `NameResolutionError` trong Actor = đích **chưa được cấp**.
2. Kiểm `EgressPoliciesApplied` của Agent/SandboxTemplate (mục 8).
3. Lấy AgentTemplate + EgressPolicy làm nguồn sự thật: policy đã biên dịch của Actor không đọc được bằng `kubectl`.
4. Gateway trả `503` là lỗi cài đặt, không phải bị chặn.

> **Docs nói khác:** docs tả request bị chặn để lại dòng `http.status=403 … reason=Authorization` trong log `atenet-egress` (container `agentgateway`). Trên bản cài này không có dòng nào như vậy; kể cả atelet và Worker cũng không ghi lần từ chối — **không có cách audit ai đã cố ra đâu** (✅ lab 34).

**Kiểm chứng:** docs [`about/substrate-runtime/networking-and-egress#diagnose-a-denied-request`](../upstream/1.0.1/docs/about/substrate-runtime/networking-and-egress.md#diagnose-a-denied-request) · lab [34](../labs/34-egress-policy/) bước G.

---

## Tóm tắt

- Sandbox là môi trường nháp tạo qua API, chạy trên một Actor; cấu hình bằng SandboxTemplate (image pin digest + guest image của bản cài). Sandbox và Session hoàn toàn tách rời.
- Sandbox: thư mục `/data/workspace`, 1 CPU / 1Gi toàn cục, vượt RAM là hỏng cả Sandbox, TTL mặc định 1 giờ (tối đa 24 giờ, không gia hạn), chuyển file ≤ 64 MiB, ngủ thì mất tiến trình; stdout lưu bền trong `/data/guest-logs`.
- Agent tự tạo Sandbox bằng sandbox tools của `kagent-api`; Sandbox sót sau lượt hỏng chiếm chỗ — Worker nhỏ đầy rất nhanh.
- Egress mặc định chặn; đích suy ra từ revision cộng EgressPolicy; sửa policy áp ngay cho Actor đang chạy. Credential: gateway chỉ thay header giữ chỗ, không tự thêm.
- Lỗi policy chỉ hiện ở `EgressPoliciesApplied`; một tên sai thu hồi mọi grant. Lần bị chặn bị chặn ở DNS và không có log.

**Đọc tiếp:** [chương 09](09-harness-khac-va-byo.md) — Harness khác và BYO.
