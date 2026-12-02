# 11 — Vận hành

> kagent 1.0.1 / Agent Substrate 1.0.0 · Bản cho người mới (2026-11-30): mỗi phần mở bằng **"Nói đơn giản"**, nguồn của từng ý ở dòng **"Bằng chứng"** cuối mục · Phần đã kiểm ở lab 10, 11, 14, 28, 30, 35; nâng cấp (lab 53) và xử lý sự cố (lab 54) chưa chạy nên còn nhiều 📄. Worker, node và sức chứa ở [chương 07](07-runtime.md).

**Đọc xong chương này bạn trả lời được**

1. Nâng cấp kagent và Agent Substrate theo thứ tự nào, cần chuẩn bị gì.
2. Chọn database nào, chạy nhiều bản controller có làm hệ thống chịu lỗi (HA) không.
3. Snapshot nằm ở đâu, cần sao lưu những gì.
4. Session hết hạn ra sao, xoá Session có xoá lịch sử không.
5. Sửa cấu hình thì tới agent đang chạy thế nào; đổi API key ra sao.
6. Agent hỏng thì nhìn vào đâu trước.

**Cần đọc trước:** [chương 01](01-khai-niem-cot-loi.md#revision) (revision), [chương 02](02-kien-truc.md) (thành phần), [chương 07](07-runtime.md) (Worker, snapshot), [nhập môn 5](nhap-mon/05-luu-tru-can-ban.md) (database, sao lưu).

---

<a id="nang-cap"></a>

## 1. Phiên bản và nâng cấp

> **Nói đơn giản.** Nâng cấp giống **sửa chữa cả khu**: sao lưu PostgreSQL trước, rồi làm đúng thứ tự — **CRD** trước, rồi **Agent Substrate**, rồi mới tới **kagent** — và **làm cùng một đợt**, không nâng riêng Agent Substrate rồi để kagent ở bản cũ.

Bản cài gồm **6 Helm release** ở 3 namespace: `kagent`, `kagent-crds` (namespace `kagent`); `substrate`, `substrate-atelet`, `substrate-crds` (`ate-system`); `substrate-podcert` (`podcertificate-controller-system`).

```mermaid
flowchart LR
    B["Chuẩn bị<br>sao lưu DB, lưu values,<br>đọc release notes"] --> C["CRD kagent"] --> S["Agent Substrate<br>(cùng đợt)"] --> K["kagent<br>controller + image runtime"]
    S -.->|"KHÔNG nâng Agent Substrate tách khỏi kagent"| X["checkpoint hỏng âm thầm"]
```

Chuẩn bị trước khi đổi bất kỳ bộ cài nào:

1. Cài bằng `kagent install` thì xuất sang Helm trước (`kagent install --dry-run --output-dir`, [chương 03](03-cai-dat.md#cli)).
2. Đọc release notes của mọi bản ở giữa: tuỳ chọn bị đổi tên hay bỏ làm chart không dựng được.
3. **Sao lưu PostgreSQL** (`pg_dump`) và ghi phiên bản cấu trúc bảng (`kagent db migrate version`) — controller và API của Agent Substrate **sửa cấu trúc bảng** (migration) khi khởi động bản mới; muốn quay lại phải khôi phục từ bản sao lưu.
4. Lưu tuỳ chọn (values) của từng bộ cài ra file (bản xuất từ `kagent install` có API key dạng rõ — cất kỹ).
5. Bật tính năng thử nghiệm `GoldenEgressPolicy` trong values của `substrate` và `substrate-atelet` để Actor dựng golden snapshot có quyền ra mạng riêng; bản cài homelab đã bật trên `ate-controller`.
6. Nâng controller và image runtime **cùng lúc**: snapshot của image runtime cũ gửi header danh tính mà controller mới không nhận, phải tạo lại.

Cam kết tương thích bắt đầu từ 1.0: migration chỉ thêm, mỗi bản minor tương thích với dòng trước. Từ 0.10.x lên 1.0 không có đường nâng tại chỗ ([chương 00](00-tong-quan.md#khac-0x)). Repo theo dõi bản mới bằng `scripts/snapshot-upstream.sh` rồi so thư mục `upstream/`.

**Bằng chứng:** ✅ lab 10 — 6 bộ cài ở 3 namespace; ✅ 2026-11-30 — `GoldenEgressPolicy` có trong tham số chạy của `ate-controller`; ✅ lab 41 — `kagent db migrate status`/`version` chạy với chuỗi kết nối của owner (Secret `kagent-postgres-owner`, port-forward PostgreSQL, `--db-role kagent_owner`): `3 migration(s) applied (at v3), 0 pending`. 📄 — thứ tự nâng cấp, các bước chuẩn bị, cam kết tương thích (lab 53 chưa chạy).

**Kiểm chứng:** docs [`operations/upgrade`](../upstream/1.0.1/docs/operations/upgrade.md), [`reference/versions`](../upstream/1.0.1/docs/reference/versions.md) · lab [10](../labs/10-cai-dat-helm-vs-cli/), [53](../labs/53-nang-cap-go-cai-dat/) (chưa chạy).

---

<a id="database"></a>

## 2. Database và độ sẵn sàng

> **Nói đơn giản.** PostgreSQL là trái tim của kagent: Session, scheduled run, memory đều ở đó. Bản thử nghiệm chỉ có **một máy chạy database** — máy đó hỏng là cả hệ thống dừng, dù bạn có chạy bao nhiêu bản controller. Dùng thật thì dùng database bên ngoài có dự phòng.

| Lựa chọn | Đặc điểm |
|---|---|
| Database thử nghiệm của `kagent install` | 1 Pod `kagent-postgresql`, image `postgres` gốc — **không** pgvector nên không có memory; đăng nhập bằng chứng chỉ Pod (Pod Certificate) |
| PostgreSQL thử nghiệm của script | 1 StatefulSet `kagent-postgres` (`pgvector/pgvector:pg16`), mật khẩu, có pgvector — chỉ để học |
| PostgreSQL bên ngoài (dùng thật) | tài khoản `kagent_owner` + `kagent_readwrite`, 2 Secret chuỗi kết nối, schema `extensions` có pgvector, TLS `verify-full` |

Một database dùng chung cho kagent (schema `kagent`, 25 bảng) và Agent Substrate (schema `substrate`, 23 bảng).

```mermaid
flowchart TB
    subgraph C["controller.replicas = 3"]
        L["bản 1 — giữ lease (gậy chỉ huy)<br>xử lý resource, dọn rác, scheduled run,<br>hết hạn Session"]
        F1["bản 2 — chờ"]
        F2["bản 3 — chờ"]
    end
    C --> DB[("PostgreSQL")]
    DB -.->|"DB một Pod chết → mọi bản dừng"| X["không HA thật"]
```

Nhiều bản controller dùng cơ chế **leader election** (bầu người chỉ huy): một bản giữ **lease** (hình dung: gậy chỉ huy) và làm mọi việc nền; các bản khác chờ để thay khi bản đó chết. Thêm PodDisruptionBudget (quy định "luôn giữ tối thiểu N bản khi bảo trì" — `controller.pdb.*`, tắt mặc định). Trên database một Pod, thêm bản controller **không** làm hệ thống **HA** (sẵn sàng cao: một máy hỏng vẫn chạy tiếp).

**Bằng chứng:** ✅ lab 10 — database của `kagent install` không có pgvector, đăng nhập bằng chứng chỉ Pod; ✅ homelab — PostgreSQL của script, 25 + 23 bảng. 📄 — database bên ngoài, leader election, PDB, nhận định về HA.

**Kiểm chứng:** docs [`operations/operational-considerations`](../upstream/1.0.1/docs/operations/operational-considerations.md) (mục chọn database) · lab [10](../labs/10-cai-dat-helm-vs-cli/).

---

<a id="snapshot"></a>

## 3. Nơi cất snapshot

> **Nói đơn giản.** Snapshot `/data` của mọi Actor nằm trong **object storage** (hình dung: nhà kho S3). Object storage đó chứa cả lịch sử hội thoại và đầu ra của Sandbox — nên phải **sao lưu** và **coi là dữ liệu nhạy cảm**, giống PostgreSQL.

- Nơi cất đặt trên Harness (`spec.substrate.snapshotPolicy.location`; tuỳ chọn chart `harnesses.snapshotLocation`). Mặc định là rustfs đi kèm chart Agent Substrate, bucket `ate-snapshots`.
- Chuyển sang object storage bên ngoài: S3, GCS hoặc dịch vụ tương thích S3 (`ATE_STORAGE_BACKEND=s3`, `AWS_ENDPOINT_URL`, `AWS_S3_USE_PATH_STYLE`, `AWS_REGION`, khoá tĩnh).
- Đường dẫn: `…/atespaces/<atespace>/actors/<actor-uid>/snapshots/<snapshot-uid>` cho snapshot thường; `…/atespaces/<atespace>/tags/<tag-uid>` cho snapshot được checkpoint giữ. **Sao lưu và quy tắc dọn (lifecycle) phải phủ cả hai tiền tố.**
- Snapshot chỉ chứa `/data` (phạm vi `Data`), nhưng `/data` gồm cả lịch sử hội thoại của harness và stdout của Sandbox — coi bucket là nơi chứa dữ liệu nhạy cảm ([chương 10](10-bao-mat.md#du-lieu)).

**Bằng chứng:** ✅ lab 35 — đường dẫn snapshot thường. 📄 — đường dẫn `tags/`, cấu hình object storage bên ngoài.

**Kiểm chứng:** docs [`operations/tune-agent-substrate`](../upstream/1.0.1/docs/operations/tune-agent-substrate.md) (mục *Configure snapshot storage*, *Snapshot layout in the bucket*) · lab [35](../labs/35-workerpool-sandbox-class/) bước B.

---

<a id="session"></a>

## 4. Session: hết hạn và xoá

> **Nói đơn giản.** Người dùng không quay lại sau **7 ngày** thì kagent **xoá Session**. Nhưng "xoá" ở đây chỉ là bỏ bản ghi Session — **lịch sử tin nhắn vẫn nằm lại** trong PostgreSQL. Xoá tay thì kagent từ chối nếu Session đang có việc, trừ khi bạn dùng `--force`.

```mermaid
stateDiagram-v2
    [*] --> READY: tạo
    READY --> READY: có sự kiện A2A mới (đặt lại đồng hồ)
    READY --> HET_HAN: rảnh quá idleTtl<br>(quét mỗi expirationInterval)
    READY --> XOA: delete (từ chối nếu còn việc đang chạy)
    READY --> XOA: delete --force (huỷ lượt đang chạy)
    HET_HAN --> [*]: xoá Session + chia sẻ
    XOA --> [*]
    note right of HET_HAN
        Context A2A, task, sự kiện,
        checkpoint VẪN ở lại PostgreSQL
    end note
```

- **Hết hạn:** `config.sessions.idleTtl` (mặc định `604800s` = 7 ngày, `0s` để tắt, không đặt riêng theo agent), quét mỗi `config.sessions.expirationInterval` (mặc định 1 phút, chỉ bản giữ lease làm). Thời gian rảnh tính từ lúc tạo hoặc sự kiện A2A cuối; đọc, đổi tên, lệnh vòng đời **không** đặt lại đồng hồ. Session có lượt đang chạy hoặc đang chụp checkpoint thì không bị xoá; lượt chờ duyệt `INPUT_REQUIRED` **không** giữ Session lại.
- Lab 14 đặt `idleTtl=120s`, `expirationInterval=15s`: Session rảnh bị xoá sau 121–136 s, share token biến mất theo (`ListSessionShares` trả rỗng, không báo lỗi). Đổi các giá trị này qua Helm làm controller khởi động lại.
- **Hết hạn xoá Session, không xoá lịch sử:** context A2A, task, sự kiện, checkpoint vẫn trong PostgreSQL, không có thiết lập để xoá theo. Đếm bằng số liệu `kagent_session_expired_total`.
- **Xoá tay:** mặc định từ chối khi còn việc (`work is active or pending`); `--force` huỷ lượt đang chạy (task `canceled`) và xoá Actor không ghi snapshot cuối. Ngay sau một lượt, xoá bị từ chối **kể cả `--force`** (`session has an active checkpoint or idle lifecycle operation`) — thử lại sau vài giây.
- Session do schedule hay `invoke_agent` tạo ra **không** tự bị dọn — cần việc dọn riêng.

**Bằng chứng:** ✅ lab 14 — xoá sau 121–136 s, share token mất theo, controller khởi động lại khi đổi giá trị; ✅ lab 11 — từ chối xoá ngay sau lượt kể cả `--force`; ✅ lab 22, 28 — Session con không tự dọn. 📄 — mặc định 7 ngày, những gì đặt lại đồng hồ, lịch sử ở lại, số liệu `kagent_session_expired_total`.

**Kiểm chứng:** docs [`operations/operational-considerations`](../upstream/1.0.1/docs/operations/operational-considerations.md) (mục *Expire idle Sessions*) · lab [11](../labs/11-modelconfig/), [14](../labs/14-vong-doi-session/) bước C.

---

<a id="cau-hinh"></a>

## 5. Sửa cấu hình thì tới agent thế nào

> **Nói đơn giản.** Hầu hết thay đổi sinh **revision mới** — chỉ Session mở sau mới dùng. Hai ngoại lệ áp **ngay**: EgressPolicy và API key trong Secret. Muốn Session đang chạy dùng cấu hình mới thì mở Session mới.

```mermaid
flowchart TB
    E{"Bạn sửa gì?"}
    E -->|"AgentTemplate, Harness, ModelConfig,<br>ConfigMap system prompt/schema, digest skill,<br>giá trị Helm runtime (disableBash…)"| R["revision mới<br>→ chỉ Session mở SAU dùng"]
    E -->|"egressPolicyRefs, nội dung EgressPolicy"| N["áp NGAY cho Actor đang chạy và đang suspend<br>(egress gateway cache 10 s)"]
    E -->|"giá trị API key trong Secret"| K["không sinh revision<br>egress gateway lấy giá trị mới sau ít giây<br>(chắc chắn: khởi động lại atenet-egress)"]
    E -->|"tool server (Helm kagent-tools)"| T["70–272 s mới tới controller<br>agent trỏ tool đã mất vẫn Ready"]
```

- kagent theo dõi Secret/ConfigMap mà Harness và AgentTemplate gọi tới; sửa chúng sinh revision mới, Session đang chạy giữ revision cũ. Khác hẳn 0.x, nơi Deployment khởi động lại khi Secret đổi.
- Ngoại lệ: EgressPolicy (áp ngay) và giá trị API key (agent không giữ key).
- Muốn Session đang chạy dùng cấu hình mới: mở Session mới.

### Đổi API key

- Nên **tự quản lý Secret** (không đặt `providers.<provider>.apiKey` trong values): cập nhật Secret ở nguồn rồi `kubectl -n ate-system rollout restart deploy/atenet-egress`. Script của repo làm đúng cách này: tự tạo Secret `kagent-gemini` và tự khởi động lại egress gateway khi key đổi.
- Nếu Helm tạo Secret thì đổi qua Helm: sửa tay không bền — Helm 3 ghi đè key cũ ở lần `--reuse-values` sau, Helm 4 (server-side apply) báo xung đột quyền sở hữu field.

`proxy.url` đưa lời gọi agent → agent và agent → MCP qua proxy hay API gateway sẵn có của cluster.

**Bằng chứng:** ✅ lab 13, 25 — sửa ConfigMap sinh revision mới, Session cũ giữ revision cũ; ✅ lab 34 — EgressPolicy áp ngay; ✅ lab 11 — agent không giữ key; ✅ lab 20 — trễ 70–272 s; ✅ lab 10 — script tự khởi động lại egress gateway khi key đổi. 📄 — đổi key qua Helm, `proxy.url`.

**Kiểm chứng:** docs [`operations/operational-considerations`](../upstream/1.0.1/docs/operations/operational-considerations.md) (mục *How configuration changes reach agents*, *Rotate the model provider API key*) · lab [13](../labs/13-prompt-va-template/), [20](../labs/20-builtin-tools/), [34](../labs/34-egress-policy/).

---

<a id="debug"></a>

## 6. Agent hỏng thì nhìn đâu

> **Nói đơn giản.** Đi từ ngoài vào trong. Agent chưa "sẵn sàng" thì đọc **các condition** theo thứ tự — condition hỏng đầu tiên nói lý do thật. Agent sẵn sàng mà hỏi bị lỗi thì **đọc câu lỗi** — mỗi câu ứng với một nhóm nguyên nhân trong sơ đồ dưới.

```mermaid
flowchart TB
    S["Triệu chứng"] --> Q1{"Agent Ready?"}
    Q1 -->|"không"| C1["Đọc condition theo thứ tự<br>ResolvedRefs → Compatible → Ready<br>condition hỏng đầu tiên có lý do thật"]
    C1 --> C2{"Ready=False ActorTemplatePending<br>hoặc GoldenActorCrashed?"}
    C2 -->|"có"| L1["log Worker: materialize,<br>could not pull image, Claude-format…"]
    Q1 -->|"có"| Q2{"Lượt hỏi lỗi gì?"}
    Q2 -->|"Error 429/503"| M["hạn mức / quá tải model (chương 04)"]
    Q2 -->|"input was not accepted"| W["WorkerPool thiếu Worker (chương 07)<br>hoặc image BYO sai cổng (chương 09)"]
    Q2 -->|"trả lời nhưng thiếu tool"| T["log Worker: omitting toolset<br>(chương 05)"]
    Q2 -->|"không ra mạng được"| E["EgressPoliciesApplied,<br>Name or service not known (chương 08)"]
    Q2 -->|"sửa cấu hình không có tác dụng"| R["Session cũ ghim revision cũ<br>— mở Session mới"]
```

Chỗ xem nhanh:

| Muốn biết | Xem ở |
|---|---|
| Agent hỏng tầng nào | condition của Agent (hàm `cond` trong các lab), `status.warnings` |
| Revision đang dựng hay hỏng | log Worker: `materialize`, `GoldenActorCrashed`; ActorTemplate qua `kubectl ate get actor-template` |
| Từng lần Actor resume/suspend, mất bao lâu | log Worker `Actor restoring/restored/checkpointing/checkpointed`; log atelet `Restore timing breakdown` |
| Actor đổi trạng thái | log `ate-api-server` (`Actor state changed`) |
| Tool MCP bị bỏ | log Worker `failed to discover MCP tools; omitting toolset for this invocation` |
| Yêu cầu ra ngoài | log `atenet-egress` (chỉ có yêu cầu được phép — [chương 08](08-sandbox-va-egress.md#chan-doan)) |
| Callback (push) có giao được không | log controller `push delivery attempt failed` (mức `ERROR`, kèm lý do: địa chỉ bị chặn, DNS…) — API không báo |
| Gom thông tin để báo lỗi | `kagent bug-report` (chạy ở thư mục trống): YAML của Agent, AgentTemplate, Harness, ModelConfig, RemoteMCPServer, **tên** Secret, log controller/Worker/PostgreSQL/tool server/UI — thiếu toàn bộ `ate-system`, EgressPolicy, SandboxTemplate, WorkerPool, phải gom thêm; log có thể chứa nội dung trò chuyện, soát trước khi gửi |

Số liệu (metrics) của controller, dấu vết (trace) và số liệu giám sát của Agent Substrate ở lab 52; tình huống sự cố ở lab 54; mọi lỗi đã gặp gom ở [troubleshooting](troubleshooting.md).

**Bằng chứng:** ✅ lab 12, 21, 30, 35 — các dòng log trong bảng đã dùng để chẩn đoán trong lab; ✅ lab 42 — dòng `push delivery attempt failed`; ✅ lab 41 — nội dung và chỗ thiếu của `kagent bug-report`.

**Kiểm chứng:** docs [`operations/debug`](../upstream/1.0.1/docs/operations/debug.md), [`observability/substrate-telemetry`](../upstream/1.0.1/docs/observability/substrate-telemetry.md) · lab [12](../labs/12-agent-dau-tien/), [21](../labs/21-remote-mcp-server/), [30](../labs/30-suspend-checkpoint-fork/), [35](../labs/35-workerpool-sandbox-class/).

---

<a id="checklist"></a>

## 7. Danh sách việc vận hành

- [ ] PostgreSQL bên ngoài, sao lưu định kỳ; ghi phiên bản cấu trúc bảng trước mỗi lần nâng cấp.
- [ ] `controller.replicas` ≥ 2 kèm PDB — chỉ có ý nghĩa khi database đã HA.
- [ ] Nhóm node chạy Worker: tắt tự nâng cấp, không dùng máy spot cho agent quan trọng, có user namespace nếu dùng gVisor; bảo trì thì cordon trước ([chương 07](07-runtime.md#thuc-o-dau)).
- [ ] Đặt request/limit cho Worker; theo dõi sức chứa WorkerPool (số liệu `at_capacity`); không giảm số Worker khi đang có lượt chạy.
- [ ] Object storage bên ngoài cho snapshot khi dùng thật; sao lưu/quy tắc dọn phủ cả `actors/` và `tags/`.
- [ ] Chọn `idleTtl` hợp chính sách lưu trữ; nhớ lịch sử A2A vẫn ở lại database sau khi Session hết hạn; dọn Session của schedule và `invoke_agent`.
- [ ] Quy trình đổi key có bước khởi động lại `atenet-egress`; Secret do mình quản lý, không nằm trong Helm values.
- [ ] Nâng Agent Substrate và kagent cùng đợt, đúng thứ tự CRD → Agent Substrate → kagent; controller và image runtime cùng lúc.

---

## Tóm tắt

- Nâng cấp theo thứ tự CRD → Agent Substrate → kagent, cùng đợt; sao lưu database và ghi phiên bản cấu trúc bảng trước.
- Database của `kagent install` không có pgvector; dùng thật thì dùng PostgreSQL bên ngoài; nhiều bản controller chỉ có ý nghĩa khi database HA.
- Snapshot ở object storage theo hai tiền tố `actors/` và `tags/` — sao lưu cả hai, coi như dữ liệu nhạy cảm.
- Session hết hạn sau 7 ngày rảnh nhưng lịch sử vẫn ở lại database; Session của schedule và `invoke_agent` phải tự dọn.
- Sửa cấu hình sinh revision mới cho Session mới; EgressPolicy và giá trị API key là hai ngoại lệ áp ngay.
- Khi agent hỏng: đọc condition theo thứ tự, rồi log Worker, atelet, egress gateway — bảng ở mục 6.

**Đọc tiếp:** [chương 12 — API và giao diện](12-api-va-giao-dien.md) (tra cứu).
