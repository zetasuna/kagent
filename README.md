# Học kagent — tài liệu kỹ thuật, lab khám phá và đánh giá

Repo cá nhân để **tìm hiểu [kagent](https://kagent.dev)**, framework chạy AI agent native trên Kubernetes. Mục tiêu: khám phá **toàn bộ** tính năng của bản hiện hành, mỗi nhận định có bằng chứng, và đánh giá ưu điểm, nhược điểm, tradeoff theo từng tính năng và từng use case cụ thể.

> **Nguyên tắc**
> - [`upstream/`](upstream/) — nguồn gốc cố định của phiên bản đang học (CRD, values, release notes, mục lục docs).
> - [`docs/`](docs/) — *"nó là gì, hoạt động ra sao"*, viết cho cả người chưa biết gì: bắt đầu ở [`docs/nhap-mon/`](docs/nhap-mon/).
> - [`labs/`](labs/) — *"làm thử thì thế nào"*: YAML chạy được + evidence.
> - [`danh-gia/`](danh-gia/) — *"có nên dùng không, khi nào"*: tiêu chí, ma trận tính năng, use case, kết luận.
> - Mọi nhận định gắn mức bằng chứng: ✅ kiểm chứng · 📄 theo tài liệu · ❓ giả thuyết · ❌ trái tài liệu ([`danh-gia/tieu-chi.md`](danh-gia/tieu-chi.md)).

---

## 1. Môi trường

| Thành phần        | Giá trị                                                    |
|-------------------|------------------------------------------------------------|
| Cluster           | homelab (context `admin@homelab`): 3 node Talos v1.14.6, 2 worker ~3 CPU / 3 GB |
| Kubernetes        | v1.37.1 (cần ≥ 1.37 cho PodCertificateRequest/ClusterTrustBundle) |
| Node worker       | **Đã bật user namespace** (`user.max_user_namespaces=11255`, 2026-11-26) — gVisor cần, Talos mặc định tắt; xem [`scripts/talos/userns-patch.yaml`](scripts/talos/userns-patch.yaml). Có KVM (`ate.dev/kvm`). PodSecurity mặc định của Talos: `enforce: baseline` |
| kagent            | **1.0.1** (chart `oci://ghcr.io/kagent-dev/kagent/helm/kagent`) |
| Agent Substrate   | **1.0.0** — bản kagent 1.0.1 ghim (docs, `go.mod`, `kagent install`); repo dùng 1.0.1 tới 2026-11-29 rồi đổi (object store: rustfs local, không dùng AWS) |
| Database          | PostgreSQL 16 + pgvector, 1 pod trong namespace `kagent` (chỉ để test) |
| LLM provider      | Gemini, cấu hình trong `.env`. Mặc định của chart và script: `gemini-3.5-flash-lite`; từ 2026-11-30 cluster chạy `gemini-3.1-flash-lite` (`GEMINI_MODEL=gemini-3.1-flash-lite ./scripts/kagent-setup.sh`) vì key free tier hết quota ngày của 3.5-flash-lite (500 request/ngày, 15 request/phút mỗi model) |
| Công cụ máy local | `kubectl`, `helm` (4.2.2), `jq`, `openssl`, `curl`; `yq` (cho snapshot); kagent CLI + `kubectl-ate` (script cài vào `~/bin`); `grpcurl` 1.9.4 (lab 14+); Helm 3 trong `.runs/helm3/` cho `kagent install` (lab 10) |

Namespace được dùng: `kagent`, `ate-system`, `podcertificate-controller-system`. Nguồn của phiên bản: [`upstream/1.0.1/NGUON.md`](upstream/1.0.1/NGUON.md).

---

## 2. Bắt đầu nhanh

Tất cả lệnh chạy từ **thư mục gốc repo**.

```bash
# 1. Nạp biến môi trường (PROVIDER, GEMINI_API_KEY)
cp .env.example .env   # lần đầu, rồi điền key
source .env

# 2. Cài kagent + Agent Substrate + Postgres test (+ kagent CLI, kubectl-ate) — khoảng 2 phút
./scripts/kagent-setup.sh

# 3. Kiểm tra toàn bộ (chỉ đọc, không thay đổi cluster)
./scripts/kagent-verify.sh
SMOKE=true ./scripts/kagent-verify.sh   # thêm: tạo agent tạm, hỏi 2 lượt qua Gemini, đo suspend/resume, tự xoá

# 4. Mở giao diện
kubectl -n kagent port-forward svc/kagent-ui 8082:8080   # → http://localhost:8082

# 5. Gỡ sạch khi cần
./scripts/kagent-cleanup.sh        # hỏi xác nhận
./scripts/kagent-cleanup.sh -y     # không hỏi
PURGE_NODE_DATA=true ./scripts/kagent-cleanup.sh -y   # xoá cả cache /var/lib/ate trên node

# Kiểm một lab: chạy nguyên văn mọi khối lệnh trong README như khi copy-paste vào zsh (log ở .runs/lab-check/)
./scripts/lab-check.py --chi-quet 10 11 12      # chỉ quét bẫy zsh (!, ^ # ~, $var:x, cat=bat), không chạy
./scripts/lab-check.py 12 --luu vong4           # chạy lab 12, lưu log vào labs/12-*/evidence/<ngày>-vong4.log

# Khi kagent ra bản mới: chụp nguồn gốc rồi so sánh
KAGENT_VERSION=1.1.0 SUBSTRATE_VERSION=1.1.0 ./scripts/snapshot-upstream.sh
diff -ru upstream/1.0.1 upstream/1.1.0
```

Các biến tuỳ chọn của từng script được mô tả ở phần đầu mỗi file. Giải thích từng bước cài đặt và các "bẫy": [`docs/03-cai-dat.md`](docs/03-cai-dat.md).

> ⚠️ `.env` chứa API key — đã được chặn trong `.gitignore`, **không commit**.

---

## 3. Cấu trúc thư mục

```
kagent/
├── README.md                 # File này: bản đồ, lộ trình, tiến độ
├── .env / .env.example       # Biến môi trường + API key (.env không commit)
├── upstream/
│   └── 1.0.1/                # Snapshot nguồn gốc (tự sinh bởi scripts/snapshot-upstream.sh)
│       ├── NGUON.md          #   phiên bản, commit, digest chart, image runtime
│       ├── docs-index.md     #   149 trang docs + link cố định theo commit
│       ├── crds/             #   11 CRD (kagent + substrate), mỗi kind một file
│       ├── charts/           #   values.yaml mặc định của từng chart
│       ├── rendered/         #   helm template với values mặc định
│       ├── release-notes/
│       └── docs/             #   bản offline của docs (không commit)
├── scripts/
│   ├── kagent-setup.sh       # Cài
│   ├── kagent-verify.sh      # Kiểm tra (chỉ đọc; SMOKE=true thử thêm agent thật)
│   ├── kagent-cleanup.sh     # Gỡ
│   ├── snapshot-upstream.sh  # Chụp nguồn gốc một phiên bản vào upstream/
│   ├── lab-check.py          # Chạy nguyên văn khối lệnh trong README của lab (zsh -i), quét bẫy, tóm tắt
│   ├── kiem-link.py          # Kiểm mọi link tương đối và anchor trong file .md
│   ├── values/               # Helm values tĩnh (thay cho heredoc)
│   ├── talos/                # Patch machine config Talos (bật user namespace cho gVisor)
│   └── sql/                  # SQL dùng khi cài
├── docs/
│   ├── nhap-mon/             # 5 bài nhập môn cho người chưa biết gì: container, Kubernetes, AI agent, mạng và bảo mật, lưu trữ
│   ├── 00-…12-…              # 13 chương đọc theo thứ tự; mỗi mục "Nói đơn giản" trước, "Cụ thể hơn" sau
│   ├── glossary.md           # Từ điển: hình dung đời thường + nghĩa kỹ thuật + chỗ đọc
│   └── troubleshooting.md    # Lỗi → nguyên nhân → cách sửa
├── labs/                     # Lab, đánh số theo nhóm 1x–5x
│   ├── _template/            # Khung chuẩn: README + manifests/ + evidence/
│   └── NN-ten-lab/
├── danh-gia/
│   ├── tieu-chi.md           # Mức bằng chứng, thang điểm 1–5, 9 tiêu chí
│   ├── ma-tran-tinh-nang.md  # 95 tính năng ↔ nguồn ↔ lab ↔ trạng thái ↔ điểm
│   ├── use-cases/            # 6 tình huống, mỗi file có trọng số tiêu chí riêng
│   ├── so-sanh-giai-phap.md
│   └── ket-luan.md
└── notes/
    └── nhat-ky.md            # Nhật ký học theo ngày
```

| Thư mục     | Chứa gì                                         | Khi nào ghi                                        |
|-------------|-------------------------------------------------|----------------------------------------------------|
| `upstream/` | Nguồn gốc cố định của một phiên bản             | Chỉ bằng `scripts/snapshot-upstream.sh`, không sửa tay |
| `scripts/`  | Script vận hành cluster                         | Khi quy trình cài/gỡ thay đổi                      |
| `docs/`     | Kiến thức có cấu trúc, gắn mức bằng chứng       | Sau khi đọc nguồn / làm xong lab                   |
| `labs/`     | Thử nghiệm: mục tiêu, YAML, lệnh, evidence, đánh giá | Trong lúc khám phá một tính năng               |
| `danh-gia/` | Tiêu chí, ma trận, use case, so sánh, kết luận  | Sau mỗi lab (ma trận, use case); cuối cùng (kết luận) |
| `notes/`    | Ghi chép thô, câu hỏi mở                        | Mỗi buổi học                                       |

### Quy ước

- Tên file/thư mục: chữ thường, không dấu, nối bằng `-`, có tiền tố số để giữ thứ tự.
- Nội dung viết tiếng Việt có dấu; giữ nguyên thuật ngữ tiếng Anh (CRD, Agent, Harness...).
- Lab đánh số theo nhóm: 1x nền tảng · 2x năng lực agent · 3x runtime · 4x giao diện · 5x bảo mật & vận hành. Lab mới: `cp -r labs/_template labs/NN-ten-lab`.
- Mỗi lab: YAML trong `manifests/`, output/log/ảnh trong `evidence/`, tự dọn tài nguyên (mục **Dọn dẹp**).
- Xong một lab thì cập nhật theo thứ tự: README của lab → dòng trong ma trận → use case liên quan → `docs/`.
- Kiểm hướng dẫn bằng `./scripts/lab-check.py <số lab>` tới khi một vòng không phải sửa gì; mọi lỗi gặp khi chạy và cách sửa ghi vào mục **Lỗi gặp khi chạy và cách sửa** của README lab, log vòng chạy lưu trong `evidence/`.
- Tài liệu `docs/` tự đứng được: giải thích cơ chế, sơ đồ mermaid kèm các bước bằng chữ, ví dụ YAML đã qua `kubectl apply --dry-run=server`; docs chính thức chỉ để kiểm chứng — dòng **Kiểm chứng** cuối mỗi mục trỏ tới bản offline trong `upstream/1.0.1/docs/` (không commit; tạo lại bằng `./scripts/snapshot-upstream.sh`).
- Tài liệu viết cho người mới: mỗi mục mở bằng **"Nói đơn giản"** dùng một bộ hình ảnh chung (bảng ở [`docs/00`](docs/00-tong-quan.md#mo-hinh) mục 3: cluster = khu công nghiệp, Actor = phòng riêng có khoá…), rồi tới phần kỹ thuật; **thuật ngữ luôn giữ nguyên tiếng Anh** (Sandbox, Actor, Worker, Session, revision, snapshot…) — hình ảnh chỉ để giải thích, đặt ngay cạnh thuật ngữ; thuật ngữ được giải thích ở lần đầu xuất hiện, kèm link tới bài nhập môn; dấu bằng chứng gom ở dòng **Bằng chứng** cuối mục.
- Markdown không ngắt dòng cứng: mỗi đoạn, mỗi gạch đầu dòng nằm trên một dòng. Kiểm link bằng `python3 -I scripts/kiem-link.py`.

---

## 4. Lộ trình học

0. **Nhập môn (nếu chưa biết gì)** — [`docs/nhap-mon/`](docs/nhap-mon/) 01 → 05: [container](docs/nhap-mon/01-may-tinh-va-container.md), [Kubernetes](docs/nhap-mon/02-kubernetes-tu-so-0.md), [AI agent](docs/nhap-mon/03-ai-agent-tu-so-0.md), [mạng và bảo mật](docs/nhap-mon/04-mang-va-bao-mat-can-ban.md), [lưu trữ](docs/nhap-mon/05-luu-tru-can-ban.md)
1. **Hiểu lõi** — đọc [`docs/00`](docs/00-tong-quan.md) → [`01`](docs/01-khai-niem-cot-loi.md) → [`02`](docs/02-kien-truc.md) → [`07`](docs/07-runtime.md); lướt [ma trận tính năng](danh-gia/ma-tran-tinh-nang.md)
2. **Cài đặt** — [`docs/03`](docs/03-cai-dat.md), lab 10
3. **Agent cơ bản** — [`docs/04`](docs/04-model-va-provider.md), lab 11 → 14
4. **Năng lực agent** — [`docs/05`](docs/05-tool-mcp-subagent-skill.md), [`06`](docs/06-hanh-vi-agent.md), lab 20 → 28
5. **Runtime, sandbox, harness** — [`docs/07`](docs/07-runtime.md), [`08`](docs/08-sandbox-va-egress.md), [`09`](docs/09-harness-khac-va-byo.md), lab 30 → 35
6. **Giao diện** — [`docs/12`](docs/12-api-va-giao-dien.md), lab 40 → 44
7. **Bảo mật & vận hành** — [`docs/10`](docs/10-bao-mat.md), [`11`](docs/11-van-hanh.md), lab 50 → 54
8. **Tổng hợp** — chốt [use case](danh-gia/use-cases/) → [so sánh](danh-gia/so-sanh-giai-phap.md) → [kết luận](danh-gia/ket-luan.md)
9. **Xuyên suốt** — [`troubleshooting`](docs/troubleshooting.md), [từ điển](docs/glossary.md)

**Lộ trình rút gọn — chỉ để nắm khái niệm cốt lõi** (Harness, AgentTemplate, Agent, Session, Actor): lab 10 → 11 → 12 → 13 → 14 → 30 là đủ năm khái niệm và đường đi Agent → revision → ActorTemplate → Session → Actor; thêm 21 → 22 → 34 cho tool binding, subagent và mô hình cô lập (egress). Các lab còn lại là tính năng xây trên nền đó.

---

## 5. Tiến độ

Trạng thái: ⬜ chưa làm · 📝 có hướng dẫn chạy từng bước, chưa chạy · 🔄 đang làm · ✅ xong · ⏭️ bỏ qua (có lý do)

### Tài liệu (`docs/`)

| #  | Tài liệu | Nội dung | TT |
|----|---|---|:---:|
| N1 | [Nhập môn 1 — Máy chủ và container](docs/nhap-mon/01-may-tinh-va-container.md) | chương trình, image, container, registry, digest, sandbox | ✅ |
| N2 | [Nhập môn 2 — Kubernetes từ số 0](docs/nhap-mon/02-kubernetes-tu-so-0.md) | cluster, Pod, Deployment, Service, YAML, controller, CRD, Helm, RBAC | ✅ |
| N3 | [Nhập môn 3 — AI agent từ số 0](docs/nhap-mon/03-ai-agent-tu-so-0.md) | model, prompt, token, quota, tool, MCP, A2A, prompt injection | ✅ |
| N4 | [Nhập môn 4 — Mạng và bảo mật](docs/nhap-mon/04-mang-va-bao-mat-can-ban.md) | DNS, HTTP, gRPC, TLS, chứng chỉ, egress, xác thực, token | ✅ |
| N5 | [Nhập môn 5 — Lưu trữ](docs/nhap-mon/05-luu-tru-can-ban.md) | volume, PVC, PostgreSQL, kho S3, snapshot | ✅ |
| 00 | [Tổng quan](docs/00-tong-quan.md) | kagent là gì, bảng hình ảnh dùng xuyên suốt, bản đồ tài liệu, đánh giá sau 27 lab | ✅ |
| 01 | [Khái niệm cốt lõi](docs/01-khai-niem-cot-loi.md) | Harness, AgentTemplate, Agent, revision, Session, Actor | ✅ |
| 02 | [Kiến trúc](docs/02-kien-truc.md) | thành phần kagent + Substrate, đường đi một tin nhắn, mạng, lưu trữ | ✅ |
| 03 | [Cài đặt](docs/03-cai-dat.md) | script Helm và `kagent install`, kiểm tra, gỡ, các bẫy | ✅ |
| 04 | [Model và provider](docs/04-model-va-provider.md) | ModelConfig, chèn credential, Gemini thực tế, ModelProviderConfig | ✅ |
| 05 | [Tool, MCP, subagent, skill](docs/05-tool-mcp-subagent-skill.md) | tool built-in, tool server, RemoteMCPServer, subagent, `invoke_agent`, skill, plugin | ✅ |
| 06 | [Hành vi agent](docs/06-hanh-vi-agent.md) | prompt, duyệt tool, structured output, memory, compaction, scheduled run, share | ✅ |
| 07 | [Runtime](docs/07-runtime.md) | snapshot, ngủ/thức, checkpoint/fork, Worker, sức chứa, sandbox class | ✅ |
| 08 | [Sandbox và egress](docs/08-sandbox-va-egress.md) | SandboxTemplate, Sandbox, EgressPolicy, chẩn đoán lần bị chặn | ✅ |
| 09 | [Harness khác và BYO](docs/09-harness-khac-va-byo.md) | `claude`, `codex`, `byo`, hợp đồng A2A | ✅ |
| 10 | [Bảo mật](docs/10-bao-mat.md) | mô hình mối đe doạ, hai mặt phẳng phân quyền, cô lập, nhiều đội trên một bản cài, checklist cứng hoá | ✅ |
| 11 | [Vận hành](docs/11-van-hanh.md) | nâng cấp, DB/HA, snapshot, hết hạn Session, đổi cấu hình, debug | 🔄 (chờ lab 53, 54) |
| 12 | [API và giao diện](docs/12-api-va-giao-dien.md) | tra cứu CRD, đối tượng tạo qua API, CLI/TUI, A2A, gRPC (23 service), MCP, giao diện web | ✅ (phần trình duyệt của lab 40 chưa chạy) |
| —  | [Troubleshooting](docs/troubleshooting.md)            | Lỗi → nguyên nhân → cách sửa (64 mục, 62 ✅), mỗi mục mở bằng câu "Nghĩa là gì" | 🔄 |
| —  | [Từ điển](docs/glossary.md)                           | 49 mục từ nền + 42 mục của kagent (theo glossary upstream), mỗi mục có hình dung đời thường | ✅ |

### Đánh giá (`danh-gia/`)

| Tài liệu | Nội dung | TT |
|---|---|:---:|
| [Tiêu chí](danh-gia/tieu-chi.md) | Mức bằng chứng, thang điểm, 9 tiêu chí, trọng số | ✅ |
| [Ma trận tính năng](danh-gia/ma-tran-tinh-nang.md) | 95 tính năng; 82 dòng đã kiểm chứng (81 ✅, 1 ❌) qua lab 10–14, 20–28, 30–35, 40–44, 50–51; 11 dòng chờ lab 52–54 hoặc chưa có lab (⬜/🔄 còn 📄); 2 dòng không làm được trên homelab (⏭️) | 🔄 |
| [Use cases](danh-gia/use-cases/) | 6 tình huống, có đánh giá sơ bộ 📄; UC03 đã có kết luận sau lab (🟡 3,3/5) | 🔄 |
| [So sánh giải pháp](danh-gia/so-sanh-giai-phap.md) | kagent và các phương án khác | ⬜ |
| [Kết luận](danh-gia/ket-luan.md) | Tổng hợp cuối cùng — giả thuyết H1–H16 đã đối chiếu với lab; phần tóm tắt và điểm tổng chờ lab 4x/5x | 🔄 |

### Lab (`labs/`)

**1x — Nền tảng**

| # | Lab | Tính năng | TT |
|---|---|---|:---:|
| 10 | [Cài đặt: Helm và CLI](labs/10-cai-dat-helm-vs-cli/) | IN-01, IN-02, IN-03, IN-06, IN-08, IN-09, AG-02, MD-06 | ✅ |
| 11 | [ModelConfig và ModelProviderConfig](labs/11-modelconfig/) | MD-01, MD-02, MD-03, MD-04, MD-05, MD-06, MD-07, AG-08, EG-01 | ✅ |
| 12 | [Agent đầu tiên](labs/12-agent-dau-tien/) | AG-01, AG-02, AG-03, AG-04, AG-07, AG-08, RT-08, IF-01 | ✅ |
| 13 | [System prompt và AgentTemplate](labs/13-prompt-va-template/) | AG-03, AG-05, AG-06 | ✅ |
| 14 | [Vòng đời Session](labs/14-vong-doi-session/) | SE-01, SE-02, SE-03, IF-06, SC-03 | ✅ |

**2x — Năng lực agent**

| # | Lab | Tính năng | TT |
|---|---|---|:---:|
| 20 | [Built-in tools (kagent-tool-server)](labs/20-builtin-tools/) | TL-01, TL-02, TL-03, TL-04, RT-08, SC-02 | ✅ |
| 21 | [RemoteMCPServer](labs/21-remote-mcp-server/) | TL-04, EG-01, EG-03, MD-04 | ✅ |
| 22 | [Subagent và gọi agent khác](labs/22-subagent/) | TL-06, TL-07 | ✅ |
| 23 | [Skills và plugins](labs/23-skills-plugins/) | TL-08, TL-09 | ✅ |
| 24 | [Human-in-the-loop](labs/24-human-in-the-loop/) | TL-10, TL-03 | ✅ |
| 25 | [Structured output](labs/25-structured-output/) | TL-11 | ✅ |
| 26 | [Memory dài hạn](labs/26-memory/) | TL-12, MD-01 | ✅ |
| 27 | [Context compaction](labs/27-context-compaction/) | TL-13 | ✅ |
| 28 | [Scheduled runs](labs/28-scheduled-runs/) | TL-14, IF-06 | ✅ |

**3x — Runtime**

| # | Lab | Tính năng | TT |
|---|---|---|:---:|
| 30 | [Suspend/resume, checkpoint và fork](labs/30-suspend-checkpoint-fork/) | RT-01, RT-02, RT-03 | ✅ |
| 31 | [Harness Claude và Codex](labs/31-harness-claude-codex/) | RT-09, RT-10, AG-08, MD-03 | ✅ |
| 32 | [Bring your own agent (BYO)](labs/32-byo-agent/) | RT-11, IF-05 | ✅ |
| 33 | [Sandbox](labs/33-sandbox/) | SB-01, SB-02, SB-03, SB-04 | ✅ |
| 34 | [EgressPolicy](labs/34-egress-policy/) | EG-01, EG-02, EG-03, EG-04, EG-05, MD-04 | ✅ |
| 35 | [WorkerPool và sandbox class](labs/35-workerpool-sandbox-class/) | RT-04, RT-05, RT-06 | ✅ |

**4x — Giao diện**

| # | Lab | Tính năng | TT |
|---|---|---|:---:|
| 40 | [UI](labs/40-ui/) | IF-01, IF-02, EG-04 | ✅ phần lệnh · 📝 trình duyệt |
| 41 | [CLI và TUI](labs/41-cli-tui/) | IF-03, IF-04, OP-06, SB-04, IN-07 | ✅ |
| 42 | [A2A và gRPC API](labs/42-a2a-grpc-api/) | IF-05, IF-06, SE-04, OB-05, SB-05, MD-02, MD-04 (OP-04 chưa: cần đổi Helm) | ✅ |
| 43 | [kagent MCP server](labs/43-kagent-mcp-server/) | IF-07, TL-07, SB-06, RT-03 | ✅ |
| 44 | [agentgateway (tuỳ chọn)](labs/44-agentgateway/) | IF-08, MD-02 | ✅ |

**5x — Bảo mật & vận hành**

| # | Lab | Tính năng | TT |
|---|---|---|:---:|
| 50 | [Xác thực và danh tính](labs/50-auth-identity/) | SC-01, SC-02, SC-03, SC-04, SC-05, SC-06 (TL-02 ở lab 20) | ✅ |
| 51 | [Nhiều namespace](labs/51-multi-namespace/) | NS-01, NS-02, NS-03, NS-04, MD-08, TL-05 | ✅ |
| 52 | [Observability](labs/52-observability/) | OB-01, OB-02, OB-03, OB-04, OB-05, SC-07 | ⬜ |
| 53 | [Nâng cấp và gỡ cài đặt](labs/53-nang-cap-go-cai-dat/) | IN-04, IN-06, IN-07, OP-05 | ⬜ |
| 54 | [Sự cố và vận hành](labs/54-su-co-va-van-hanh/) | RT-07, OP-01, OP-02, OP-03 | ⬜ |

---

## 6. Tài liệu tham khảo

- Nguồn gốc đã chụp: [`upstream/1.0.1/NGUON.md`](upstream/1.0.1/NGUON.md) · [mục lục docs](upstream/1.0.1/docs-index.md)
- Trang chủ & tài liệu: <https://kagent.dev/docs/kagent/latest/>
- Hướng dẫn cài đặt (Helm): <https://kagent.dev/docs/kagent/latest/setup/installation/>
- Provider Gemini: <https://kagent.dev/docs/kagent/latest/setup/model-providers/gemini/>
- Mã nguồn kagent: <https://github.com/kagent-dev/kagent>
- Mã nguồn Agent Substrate: <https://github.com/kagent-dev/substrate>
- Mã nguồn docs: <https://github.com/kagent-dev/website>
