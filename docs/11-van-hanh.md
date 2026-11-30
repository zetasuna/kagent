# 11 — Vận hành

> kagent 1.0.1 / Agent Substrate 1.0.0 · Viết lại 2026-11-30: tự đứng được, docs chính thức chỉ dùng để kiểm chứng · Phần đã kiểm ở lab 10, 11, 14, 28, 30, 35; nâng cấp (lab 53) và xử lý sự cố (lab 54) chưa chạy nên còn nhiều 📄. Worker, node và sức chứa ở [chương 07](07-runtime.md).

**Đọc xong chương này bạn trả lời được**

1. Nâng cấp kagent và Substrate theo thứ tự nào, cần chuẩn bị gì.
2. Chọn database nào, chạy nhiều replica controller có làm hệ thống HA không.
3. Snapshot nằm ở đâu, cần backup những gì.
4. Session hết hạn ra sao, xoá Session có xoá lịch sử không.
5. Sửa cấu hình thì tới agent đang chạy thế nào; xoay API key ra sao.
6. Agent hỏng thì nhìn vào đâu trước.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md#revision) (revision), [chương 02](02-kien-truc.md) (thành phần), [chương 07](07-runtime.md) (Worker, snapshot).

---

<a id="nang-cap"></a>

## 1. Phiên bản và nâng cấp

Bản cài gồm **6 Helm release** ở 3 namespace (✅ lab 10): `kagent`, `kagent-crds` (namespace `kagent`); `substrate`, `substrate-atelet`, `substrate-crds` (`ate-system`); `substrate-podcert` (`podcertificate-controller-system`).

```mermaid
flowchart LR
    B["Chuẩn bị<br>backup DB, lưu values,<br>đọc release notes"] --> C["CRD kagent"] --> S["Agent Substrate<br>(cùng đợt)"] --> K["kagent<br>controller + image runtime"]
    S -.->|"KHÔNG nâng Substrate tách khỏi kagent"| X["checkpoint hỏng âm thầm"]
```

Thứ tự: CRD kagent → Agent Substrate → kagent, và **không nâng Substrate tách khỏi kagent** (📄). Chuẩn bị trước khi đổi bất kỳ release nào (📄, lab 53):

1. Cài bằng `kagent install` thì xuất sang Helm trước (`kagent install --dry-run --output-dir`, [chương 03](03-cai-dat.md)).
2. Đọc release notes của mọi bản ở giữa: value bị đổi tên hay bỏ làm chart không render được.
3. **Backup PostgreSQL** (`pg_dump`) và ghi phiên bản schema (`kagent db migrate version`) — controller và Substrate API đổi schema khi khởi động bản mới; muốn quay lại phải restore.
4. Lưu values của từng release ra file (bản xuất từ CLI có API key dạng rõ — cất kỹ).
5. Bật preview gate `GoldenEgressPolicy` trong values của `substrate` và `substrate-atelet` để Actor dựng golden snapshot có egress riêng; bản cài homelab đã có gate này trên `ate-controller` (✅ args).
6. Nâng controller và image runtime **cùng lúc**: snapshot của image runtime cũ gửi header danh tính mà controller mới không nhận, phải tạo lại.

Cam kết tương thích bắt đầu từ 1.0: migration chỉ thêm, mỗi minor tương thích với dòng trước. Từ 0.10.x lên 1.0 không có đường nâng tại chỗ ([chương 00](00-tong-quan.md)). Repo theo dõi bản mới bằng `scripts/snapshot-upstream.sh` rồi so thư mục `upstream/`.

**Kiểm chứng:** docs [`operations/upgrade`](../upstream/1.0.1/docs/operations/upgrade.md), [`reference/versions`](../upstream/1.0.1/docs/reference/versions.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [53](../labs/53-nang-cap-go-cai-dat/) (chưa chạy).

---

<a id="database"></a>

## 2. Database và độ sẵn sàng

| Lựa chọn | Đặc điểm |
|---|---|
| Dev DB của `kagent install` | 1 pod `kagent-postgresql`, image `postgres` gốc — **không** pgvector nên không có memory; xác thực bằng Pod Certificate (✅ lab 10) |
| PostgreSQL thử nghiệm của script | 1 StatefulSet `kagent-postgres` (`pgvector/pgvector:pg16`), mật khẩu, có pgvector — chỉ để học (✅) |
| PostgreSQL ngoài (production) | role `kagent_owner` + `kagent_readwrite`, 2 Secret chuỗi kết nối, schema `extensions` có pgvector, TLS `verify-full` (📄) |

Một database dùng chung cho kagent (schema `kagent`, 25 bảng) và Substrate (schema `substrate`, 23 bảng) (✅).

```mermaid
flowchart TB
    subgraph C["controller.replicas = 3"]
        L["replica 1 — giữ lease<br>reconcile, dọn rác, scheduled run,<br>hết hạn Session"]
        F1["replica 2 — chờ"]
        F2["replica 3 — chờ"]
    end
    C --> DB[("PostgreSQL")]
    DB -.->|"DB một pod chết → mọi replica dừng"| X["không HA thật"]
```

Nhiều replica controller dùng leader election: một replica giữ lease và làm reconcile, dọn rác, scheduled run; các replica khác chờ. Thêm PodDisruptionBudget (`controller.pdb.*`, tắt mặc định). Trên DB một pod, thêm replica controller **không** làm hệ thống HA (📄).

**Kiểm chứng:** docs [`operations/operational-considerations`](../upstream/1.0.1/docs/operations/operational-considerations.md) (mục chọn database) · lab [10](../labs/10-cai-dat-helm-vs-cli/).

---

<a id="snapshot"></a>

## 3. Snapshot storage

- Nơi lưu đặt trên Harness (`spec.substrate.snapshotPolicy.location`; value chart `harnesses.snapshotLocation`). Mặc định là rustfs đi kèm chart Substrate, bucket `ate-snapshots`.
- Chuyển sang bucket ngoài: S3, GCS hoặc kho tương thích S3 (`ATE_STORAGE_BACKEND=s3`, `AWS_ENDPOINT_URL`, `AWS_S3_USE_PATH_STYLE`, `AWS_REGION`, khoá tĩnh) (📄).
- Đường dẫn: `…/atespaces/<atespace>/actors/<actor-uid>/snapshots/<snapshot-uid>` cho snapshot thường (✅ lab 35); `…/atespaces/<atespace>/tags/<tag-uid>` cho snapshot được checkpoint giữ (📄). **Backup và lifecycle phải phủ cả hai tiền tố.**
- Snapshot chỉ chứa `/data` (scope `Data`), nhưng `/data` gồm cả lịch sử hội thoại của engine và stdout của Sandbox — coi bucket là nơi chứa dữ liệu nhạy cảm ([chương 10](10-bao-mat.md)).

**Kiểm chứng:** docs [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục *Configure snapshot storage*, *Snapshot layout in the bucket*) · lab [35](../labs/35-workerpool-sandbox-class/) bước B.

---

<a id="session"></a>

## 4. Session: hết hạn và xoá

```mermaid
stateDiagram-v2
    [*] --> READY: tạo
    READY --> READY: có event A2A mới (reset đồng hồ)
    READY --> HET_HAN: nhàn rỗi quá idleTtl<br>(quét mỗi expirationInterval)
    READY --> XOA: delete (từ chối nếu còn việc đang chạy)
    READY --> XOA: delete --force (huỷ lượt đang chạy)
    HET_HAN --> [*]: xoá Session + share
    XOA --> [*]
    note right of HET_HAN
        A2A context, task, event,
        checkpoint VẪN ở lại PostgreSQL
    end note
```

- **Hết hạn:** `config.sessions.idleTtl` (mặc định `604800s` = 7 ngày, `0s` để tắt, không ghi đè theo agent), quét mỗi `config.sessions.expirationInterval` (mặc định 1 phút, chỉ leader làm). Thời gian nhàn rỗi tính từ lúc tạo hoặc event A2A cuối; đọc, đổi tên, lệnh vòng đời **không** reset. Session có lượt đang chạy hoặc đang chụp checkpoint thì không bị xoá; lượt chờ `INPUT_REQUIRED` **không** giữ Session lại (📄).
- Lab 14 đặt `idleTtl=120s`, `expirationInterval=15s`: Session nhàn rỗi bị xoá sau 121–136 s, share biến mất theo (`ListSessionShares` trả rỗng, không báo lỗi). Đổi các giá trị này qua Helm làm controller khởi động lại (✅ lab 14).
- **Hết hạn xoá Session, không xoá lịch sử:** A2A context, task, event, checkpoint vẫn trong PostgreSQL, không có thiết lập để xoá theo. Đếm bằng metric `kagent_session_expired_total` (📄).
- **Xoá tay:** mặc định từ chối khi còn việc (`work is active or pending`); `--force` huỷ lượt đang chạy (task `canceled`) và xoá Actor không chụp snapshot cuối. Ngay sau một lượt, xoá bị từ chối **kể cả `--force`** (`session has an active checkpoint or idle lifecycle operation`) — thử lại sau vài giây (✅ lab 11).
- Session do schedule hay `invoke_agent` tạo ra **không** tự bị dọn (✅ lab 22, 28) — cần việc dọn riêng.

**Kiểm chứng:** docs [`operations/operational-considerations`](../upstream/1.0.1/docs/operations/operational-considerations.md) (mục *Expire idle Sessions*) · lab [11](../labs/11-modelconfig/), [14](../labs/14-vong-doi-session/) bước C.

---

<a id="cau-hinh"></a>

## 5. Sửa cấu hình thì tới agent thế nào

```mermaid
flowchart TB
    E{"Bạn sửa gì?"}
    E -->|"AgentTemplate, Harness, ModelConfig,<br>ConfigMap prompt/schema, digest skill,<br>giá trị Helm runtime (disableBash…)"| R["revision mới<br>→ chỉ Session tạo SAU dùng"]
    E -->|"egressPolicyRefs, nội dung EgressPolicy"| N["áp NGAY cho Actor đang chạy và đang ngủ<br>(gateway cache 10 s)"]
    E -->|"giá trị API key trong Secret"| K["không sinh revision<br>gateway lấy giá trị mới sau ít giây<br>(chắc chắn: restart atenet-egress)"]
    E -->|"tool server (Helm kagent-tools)"| T["70–272 s mới tới controller<br>agent trỏ tool đã mất vẫn Ready"]
```

- kagent theo dõi Secret/ConfigMap mà Harness và AgentTemplate tham chiếu; sửa chúng sinh revision mới, Session đang chạy giữ revision cũ (✅ lab 13, 25). Khác hẳn 0.x, nơi Deployment khởi động lại khi Secret đổi.
- Ngoại lệ: EgressPolicy (áp ngay, ✅ lab 34) và giá trị API key (agent không giữ key, ✅ lab 11).
- Muốn Session đang chạy dùng cấu hình mới: tạo Session mới.

### Xoay API key

- Nên **tự quản lý Secret** (không đặt `providers.<provider>.apiKey` trong values): cập nhật Secret ở nguồn rồi `kubectl -n ate-system rollout restart deploy/atenet-egress`. Script của repo làm đúng cách này: tự tạo Secret `kagent-gemini` và tự khởi động lại egress gateway khi checksum key đổi.
- Nếu Helm tạo Secret thì xoay qua Helm: sửa tay không bền — Helm 3 ghi đè key cũ ở lần `--reuse-values` sau, Helm 4 (server-side apply) báo xung đột quyền sở hữu field (📄).

`proxy.url` đưa lời gọi agent → agent và agent → MCP qua proxy hay API gateway sẵn có của cluster (📄).

**Kiểm chứng:** docs [`operations/operational-considerations`](../upstream/1.0.1/docs/operations/operational-considerations.md) (mục *How configuration changes reach agents*, *Rotate the model provider API key*) · lab [13](../labs/13-prompt-va-template/), [20](../labs/20-builtin-tools/), [34](../labs/34-egress-policy/).

---

<a id="debug"></a>

## 6. Agent hỏng thì nhìn đâu

```mermaid
flowchart TB
    S["Triệu chứng"] --> Q1{"Agent Ready?"}
    Q1 -->|"không"| C1["Đọc condition theo thứ tự<br>ResolvedRefs → Compatible → Ready<br>tầng hỏng đầu tiên có lý do thật"]
    C1 --> C2{"Ready=False ActorTemplatePending<br>hoặc GoldenActorCrashed?"}
    C2 -->|"có"| L1["log Worker: materialize,<br>could not pull image, Claude-format…"]
    Q1 -->|"có"| Q2{"Lượt hỏi lỗi gì?"}
    Q2 -->|"Error 429/503"| M["quota / quá tải model (chương 04)"]
    Q2 -->|"input was not accepted"| W["pool thiếu Worker (chương 07)<br>hoặc image BYO sai cổng (chương 09)"]
    Q2 -->|"trả lời nhưng thiếu tool"| T["log Worker: omitting toolset<br>(chương 05)"]
    Q2 -->|"không ra mạng được"| E["EgressPoliciesApplied,<br>Name or service not known (chương 08)"]
    Q2 -->|"sửa cấu hình không có tác dụng"| R["Session cũ ghim revision cũ<br>— tạo Session mới"]
```

Chỗ xem nhanh:

| Muốn biết | Xem ở |
|---|---|
| Agent hỏng tầng nào | condition của Agent (`cond` trong các lab), `status.warnings` |
| Revision đang dựng hay hỏng | log Worker: `materialize`, `GoldenActorCrashed`; ActorTemplate qua `kubectl ate get actor-template` |
| Từng lần Actor thức/ngủ, mất bao lâu | log Worker `Actor restoring/restored/checkpointing/checkpointed`; log atelet `Restore timing breakdown` |
| Actor đổi trạng thái | log `ate-api-server` (`Actor state changed`) |
| Tool MCP bị bỏ | log Worker `failed to discover MCP tools; omitting toolset for this invocation` |
| Request ra ngoài | log `atenet-egress` (chỉ có request được phép — [chương 08](08-sandbox-va-egress.md)) |

Metrics của controller, trace và telemetry của Substrate ở lab 52; tình huống sự cố ở lab 54; mọi lỗi đã gặp gom ở [troubleshooting](troubleshooting.md).

**Kiểm chứng:** docs [`operations/debug`](../upstream/1.0.1/docs/operations/debug.md), [`observability/substrate-telemetry`](../upstream/1.0.1/docs/observability/substrate-telemetry.md) · lab [12](../labs/12-agent-dau-tien/), [21](../labs/21-remote-mcp-server/), [30](../labs/30-suspend-checkpoint-fork/), [35](../labs/35-workerpool-sandbox-class/).

---

<a id="checklist"></a>

## 7. Checklist vận hành

- [ ] PostgreSQL ngoài, backup định kỳ; ghi phiên bản schema trước mỗi lần nâng cấp.
- [ ] `controller.replicas` ≥ 2 kèm PDB — chỉ có ý nghĩa khi DB đã HA.
- [ ] Node pool chạy Worker: tắt tự nâng cấp, không dùng spot cho agent quan trọng, có user namespace nếu dùng gVisor; bảo trì thì cordon trước ([chương 07](07-runtime.md)).
- [ ] Đặt request/limit cho Worker; theo dõi sức chứa WorkerPool (metric `at_capacity`); không scale-down khi đang có lượt chạy.
- [ ] Bucket snapshot ngoài cho production; backup/lifecycle phủ cả `actors/` và `tags/`.
- [ ] Chọn `idleTtl` hợp chính sách lưu trữ; nhớ lịch sử A2A vẫn ở lại DB sau khi Session hết hạn; dọn Session của schedule và `invoke_agent`.
- [ ] Quy trình xoay key có bước restart `atenet-egress`; Secret do mình quản lý, không nằm trong Helm values.
- [ ] Nâng Substrate và kagent cùng đợt, đúng thứ tự CRD → Substrate → kagent; controller và image runtime cùng lúc.

---

## Tóm tắt

- Nâng cấp theo thứ tự CRD → Substrate → kagent, cùng đợt; backup DB và ghi phiên bản schema trước.
- Dev DB của CLI không có pgvector; production dùng PostgreSQL ngoài; nhiều replica controller chỉ có ý nghĩa khi DB HA.
- Snapshot ở object storage theo hai tiền tố `actors/` và `tags/` — backup cả hai, coi như dữ liệu nhạy cảm.
- Session hết hạn sau 7 ngày nhàn rỗi nhưng lịch sử vẫn ở lại DB; Session của schedule và `invoke_agent` phải tự dọn.
- Sửa cấu hình sinh revision mới cho Session mới; EgressPolicy và giá trị API key là hai ngoại lệ áp ngay.
- Khi agent hỏng: đọc condition theo thứ tự, rồi log Worker, atelet, egress — bảng ở mục 6.

**Đọc tiếp:** [chương 12](12-api-va-giao-dien.md) — API và giao diện (tra cứu).
