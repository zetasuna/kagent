# Ma trận tính năng — kagent 1.0.1 / Agent Substrate 1.0.1

**Nguồn sự thật duy nhất** về phạm vi khám phá: mỗi tính năng của bản hiện hành có một dòng, trỏ tới
nguồn, lab kiểm chứng, trạng thái, mức bằng chứng và điểm. Danh sách được dựng từ toàn bộ 149 trang docs
(`upstream/1.0.1/docs-index.md`), 11 CRD và values của chart — không dựa trên trí nhớ.

**Chú thích**
- **Nguồn**: đường dẫn trang docs dạng `agents/agent-memory#known-limitations` → tra link trong
  [`docs-index.md`](../upstream/1.0.1/docs-index.md); hoặc file trong [`upstream/1.0.1/`](../upstream/1.0.1/NGUON.md)
  (CRD, `charts/*/values.yaml`, `rendered/`).
- **TT** (trạng thái): ⬜ chưa làm · 🔄 đang làm · ✅ xong · ⏭️ không làm được trên homelab (ghi lý do).
- **BC** (bằng chứng) và **Điểm**: theo [`tieu-chi.md`](tieu-chi.md) — ✅ kiểm chứng · 📄 tài liệu ·
  ❓ giả thuyết · ❌ trái tài liệu; điểm 1–5, trong ngoặc nếu chỉ dựa trên tài liệu.
- **Giới hạn đã biết** chỉ ghi điều có nguồn. "(REVIEW ẩn)" = ghi chú nội bộ trong mã nguồn docs, không
  hiển thị trên kagent.dev.

Cập nhật dòng tương ứng mỗi khi xong một lab. Tiến độ theo lab: xem [README](../README.md#5-tiến-độ).

---

## 1. Cài đặt & nền tảng (IN)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| IN-01 | Cài bằng Helm: 6 chart (kagent-crds, kagent, substrate-crds, substrate-podcert, substrate-atelet, substrate) + PostgreSQL | `setup/installation#install-with-helm` | 10 | ✅ | ✅ | 3 | Cần K8s ≥ 1.37 (PodCertificateRequest, ClusterTrustBundle). CI của tag v1.0.1 chỉ test **K8s 1.35** (`KIND_IMAGE_VERSION` trong Makefile; `reference/versions`). ✅ lab 10: 105 s trên cluster trống (Talos 1.14, K8s 1.37.1); cần thêm user namespace trên node (IN-09) và đúng loại issuer |
| IN-02 | Cài bằng CLI `kagent install` (bật sẵn Harness, WorkerPool, dev DB, gRPC reflection) | `setup/installation#install-kagent` | 10 | ⬜ | 📄 | — | Dev DB dùng image `postgres` gốc, **không có pgvector** → không dùng được memory |
| IN-03 | Xuất cài đặt CLI sang Helm | `operations/export-to-helm` | 10 | ⬜ | 📄 | — | |
| IN-04 | Nâng cấp trong dòng 1.x (CRD → Substrate → kagent) | `operations/upgrade`, `reference/versions` | 53 | ⬜ | 📄 | — | Migration append-only từ 1.0. **Không nâng Substrate tách khỏi kagent** — checkpoint hỏng âm thầm |
| IN-05 | Nâng cấp từ 0.10.x | `operations/upgrade-from-0x` | — | ⏭️ | 📄 | — | Không in-place, cần DB mới, tạo lại tài nguyên; không chạy song song 0.10.x và 1.0 trên một cluster (trùng ClusterRole). Không có cài đặt 0.x để thử |
| IN-06 | Gỡ cài đặt (`kagent uninstall`, Helm) | `operations/uninstall` | 53 | 🔄 | ✅ | — | Chart `substrate` 1.0.1 giữ PVC `rustfs-data` khi `helm uninstall` (`helm.sh/resource-policy: keep`). ✅ lab 10: Helm còn để lại 4 ClusterTrustBundle `*.ate.dev` và `/var/lib/ate` (~480 MB/node); PVC `rustfs-data` bị xoá theo namespace |
| IN-07 | Database: dev DB hay PostgreSQL ngoài; migration (`kagent db migrate`, `skipMigrations`) | `operations/operational-considerations#choose-a-database`, `reference/cli/kagent-db-migrate*` | 53 | ⬜ | 📄 | — | Dev DB 1 pod, không HA. Substrate không mount được CA riêng → không verify được TLS của DB dùng CA nội bộ (REVIEW ẩn, substrate#125) |
| IN-08 | Phiên bản image runtime theo release (`builtin-harness-images.json`, `config.harnessImages`) | `charts/kagent/builtin-harness-images.json` | 10 | ✅ | ✅ | — | Docs site vẫn ghim digest `sandbox-guest` của **1.0.0** trong khi release là 1.0.1 (registry ghcr.io). ✅ registry ghcr.io xác nhận |
| IN-09 | Yêu cầu node: user namespace cho gVisor (`user.max_user_namespaces` > 0) | *(docs không nhắc)* — log worker, `talosctl` | 10 | ✅ | ✅ | — | **Docs không nhắc.** Talos mặc định `0` → mọi Agent kẹt `GoldenActorCrashed`; sửa bằng [`scripts/talos/userns-patch.yaml`](../scripts/talos/userns-patch.yaml); setup kiểm tra trước khi cài |

## 2. Model (MD)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| MD-01 | ModelConfig: OpenAI, Anthropic, Bedrock, AzureOpenAI, Gemini, Mistral, Ollama, Foundry | `setup/model-providers/*`, CRD `ModelConfig` | 11 | 🔄 | ✅ | — | AnthropicVertexAI, GeminiVertexAI, SAPAICore bị **từ chối trên mọi harness** khi dùng Secret (`agents/agent-harness#model-provider-support`). ✅ lab 10: `gemini-2.5-flash` trả 404 với project mới (11/2026) — mặc định chuyển `gemini-3.5-flash-lite`. ✅ lab 11: Gemini native chạy; `gemini-3.8-flash` lỗi 503 "high demand" 2/4 lần và runtime **không tự retry** |
| MD-02 | Endpoint tương thích OpenAI: xAI, vLLM, agentgateway | `setup/model-providers/xai`, `…/byo-openai`, `…/byo-agentgateway` | 11, 44 | ✅ | ✅ | 4 | ✅ lab 11: Gemini qua `/v1beta/openai` (provider `OpenAI` + `baseUrl`) trả lời trên harness `kagent` |
| MD-03 | Tuỳ chọn kết nối: TLS, `defaultHeaders`, `tokenPassthrough`, `actorJwt`, `apiFormat` | CRD `ModelConfig` (CEL) | 11 | 🔄 | ✅ | — | `codex`/`claude` từ chối `defaultHeaders`/`tls`/`tokenPassthrough`; `tokenPassthrough` cấm với Gemini. ✅ lab 11: 4 rule CEL chặn ngay lúc admission (tokenPassthrough+Gemini, khối provider sai, thiếu apiKeySecret, hai kiểu credential) |
| MD-04 | Credential injection: API key nằm ở egress gateway, không vào Actor | `setup/model-providers/about-model-providers#credential-injection` | 11, 34 | ✅ | ✅ | 5 | Bedrock phải dùng `AWS_BEARER_TOKEN_BEDROCK` (không dùng IAM key). ✅ lab 11: Actor chỉ có `GOOGLE_API_KEY=kagent-credential-injected`; egress policy giữ tham chiếu `ate-secret://…`, không giữ giá trị |
| MD-05 | ModelProviderConfig: tự khám phá model | CRD `ModelProviderConfig`, `operations/upgrade-from-0x` | 11 | ✅ | ❌ | 1 | v1alpha3 chỉ nhận type `OpenAI` (mọi endpoint tương thích OpenAI). ❌ lab 11: **chưa có phần xử lý** ở 1.0.1 — object được nhận nhưng `status` mãi `null`; PR #3752 (đang mở): "can't be used today" |
| MD-06 | ModelConfig mặc định từ Helm (`providers.default`) | `charts/kagent/values.yaml` (`providers`) | 10, 11 | ✅ | ✅ | — | Chart chỉ tạo Secret khi đặt `apiKey` trong values (key nằm trong Helm release). ✅ lab 10: `default-model-config` Gemini chạy end-to-end qua egress |
| MD-07 | Prompt caching (Anthropic) | `setup/model-providers/anthropic#prompt-caching` | 11 | ⏭️ | 📄 | — | Cần key Anthropic. Không có key Anthropic |
| MD-08 | Chia sẻ ModelConfig giữa namespace (`allowedNamespaces`) | `setup/model-providers/about-model-providers#share-a-modelconfig-across-namespaces` | 51 | ⬜ | 📄 | — | |

## 3. Định nghĩa agent (AG)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| AG-01 | Harness: chọn runtime `kagent`/`codex`/`claude`/`byo`, workload, env, substrate | `agents/agent-harness`, CRD `Harness` | 12 | ⬜ | 📄 | — | `harnessRef` chỉ trỏ trong cùng namespace |
| AG-02 | Harness mặc định của chart: `kagent-default`, `codex-default`, `claude-default` | `charts/kagent/values.yaml` (`harnesses`) | 10, 12 | ✅ | ✅ | — | Mới ở chart 1.0.1, mặc định **tắt** khi cài bằng Helm; chart 1.0.0 không có. ✅ lab 10: bật `harnesses.enabled` → có đủ 3 Harness |
| AG-03 | AgentTemplate: mô tả, model, prompt, tools, skills, plugins, output schema | `agents/declarative-agents`, CRD `AgentTemplate` | 12, 13 | ⬜ | 📄 | — | |
| AG-04 | Agent = template (`ref`/`inline`) + `harnessRef`; điều kiện Accepted/ResolvedRefs/Compatible/Ready | `about/core-concepts`, `operations/debug#read-the-readiness-conditions` | 12 | ⬜ | 📄 | — | |
| AG-05 | System prompt: inline, ConfigMap, template hoá | `agents/system-prompts` | 13 | ⬜ | 📄 | — | |
| AG-06 | Revision bất biến: Session ghim revision lúc tạo | `about/core-concepts`, `operations/debug#an-edit-to-an-agenttemplate-has-no-effect` | 13, 14 | ⬜ | 📄 | — | Sửa template, `ttlDays`… chỉ áp dụng cho Session tạo **sau** đó |
| AG-07 | Biến môi trường trên Actor | `agents/agent-harness#environment-variables-on-an-actor` | 12 | ⬜ | 📄 | — | |
| AG-08 | Kiểm tra agent chạy được (`Compatible`) | `agents/agent-harness#check-that-an-agent-can-run` | 12, 31 | ✅ | ✅ | — | Provider không hợp harness → `Compatible=False`, reason `UnsupportedConfiguration`. ✅ lab 11: Gemini trên codex/claude → `Compatible=False [UnsupportedConfiguration]`; codex thiếu `apiFormat` cũng bị chặn; Secret thiếu → `ResolvedRefs=False`; **tên model sai không bị phát hiện** tới khi gọi |

## 4. Session (SE)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| SE-01 | Session: tạo, lấy, đổi tên, xoá, liệt kê | `about/core-concepts#session`, `reference/cli/kagent-agent-session*` | 14 | 🔄 | ✅ | — | ✅ lab 11: tạo/hỏi/xoá qua CLI chạy được; **xoá ngay sau một lượt bị từ chối kể cả `--force`** (`active checkpoint or idle lifecycle operation`) — phải thử lại sau vài giây |
| SE-02 | Hết hạn Session nhàn rỗi (`config.sessions.idleTtl`, mặc định 7 ngày) | `operations/operational-considerations#expire-idle-sessions` | 14 | ⬜ | 📄 | — | |
| SE-03 | Chia sẻ Session bằng token read-only, có `ttl` | `agents/share-a-session` | 14 | ⬜ | 📄 | — | `shareMaxTtl` mặc định `0s` → share **không hết hạn** nếu client không đặt `ttl` |
| SE-04 | Push notification / task callback | `examples/a2a-agents#task-callbacks`, `reference/cli/kagent-agent-session-push*` | 42 | ⬜ | 📄 | — | Mặc định chặn HTTP và mạng nội bộ (`config.push.allowHttp`, `allowPrivateNetworks` = false); ký JWT Ed25519 tuỳ chọn |

## 5. Runtime & Substrate (RT)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| RT-01 | Actor suspend sau mỗi lượt, resume khi có tin nhắn | `about/substrate-runtime/suspend-and-resume` | 30 | 🔄 | ✅ | — | **Không có số liệu độ trễ chính thức** — mục tiêu 100 ms bị gỡ vì chưa đo (REVIEW ẩn) → phải tự đo. ✅ smoke test: suspend 0,1–1,2 s; restore ~0,16 s (log `Restore timing breakdown`); độ trễ mỗi lượt do model quyết định |
| RT-02 | Golden snapshot và per-Actor snapshot | `about/substrate-runtime/suspend-and-resume#golden-and-per-actor-snapshots` | 30 | ⬜ | 📄 | — | Chưa xác nhận resume khôi phục đủ trạng thái thực thi hay chỉ filesystem (REVIEW ẩn) |
| RT-03 | Checkpoint và fork Session | `examples/agent-substrate` | 30 | ⬜ | 📄 | — | CLI không có lệnh checkpoint/fork (dùng MCP tool hoặc gRPC) |
| RT-04 | Lưu snapshot trên object store (S3, RustFS) | `operations/tune-agent-substrate#configure-snapshot-storage` | 35 | ⬜ | 📄 | — | |
| RT-05 | Sandbox class: gVisor (mặc định) hoặc microVM | `about/substrate-runtime/sandboxing#sandbox-classes` | 35 | ⬜ | 📄 | — | microVM cần node có KVM và device plugin của atelet |
| RT-06 | WorkerPool: số worker, identity, placement | `operations/tune-agent-substrate` | 35 | ⬜ | 📄 | — | **Chưa có autoscaling chính thức**, chart không kèm HPA; số liệu sizing trong docs chỉ minh hoạ (REVIEW ẩn) |
| RT-07 | Hành vi khi mất pod/node | `operations/operational-considerations#node-operations` | 54 | ⬜ | 📄 | — | Xoá pod worker thì an toàn (drain ≤ 30 phút); node spot/preemptible bị thu hồi và scale-down WorkerPool làm crash/kẹt Session |
| RT-08 | Runtime defaults: CPU/RAM mỗi runtime, built-in tools | `charts/kagent/values.yaml` (`config.runtimeDefaults`) | 12, 20 | ⬜ | 📄 | — | Mặc định 1 CPU / 1 GiB mỗi runtime |
| RT-09 | Harness `claude` (Claude Code) | `agents/agent-harness#tool-and-skill-support` | 31 | ⬜ | 📄 | — | Chỉ Anthropic/Bedrock; **bỏ qua chọn tool một phần** (agent thấy mọi tool của server); subagent không mang tool |
| RT-10 | Harness `codex` | `agents/agent-harness#model-provider-support` | 31 | 🔄 | ✅ | — | Chỉ OpenAI (`apiFormat: responses`) hoặc Bedrock `gpt-*`; MCP phải `STREAMABLE_HTTP`. ✅ lab 11: golden snapshot của codex dựng được (0,16 s); gọi provider không có Responses API → 404 |
| RT-11 | Harness `byo` (image tự viết) | `agents/bring-your-own-agent`, `examples/a2a-byo` | 32 | ⬜ | 📄 | — | A2A gRPC cố định `127.0.0.1:80`; adapter LangGraph/CrewAI/OpenAI **không đạt** contract; helper Python không đọc skills; không có memory; không structured output |

## 6. Tool & năng lực agent (TL)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| TL-01 | kagent-tool-server: ~126 tool (k8s, helm, istio, argo, cilium, prometheus, kubescape, utils) | `reference/tools-ecosystem#kagent-tool-server` | 20 | 🔄 | ✅ | — | Mặc định bind **cluster-admin** (`rendered/kagent.default.yaml`); có tool `shell`. ✅ lab 10: server phục vụ đúng 126 tool |
| TL-02 | Thu hẹp tool server: `enabledTools`, `--read-only`, `rbac.readOnly`, `rbac.allowSecrets` | `reference/tools-ecosystem#narrow-what-kagent-tool-server-serves` | 20, 50 | ⬜ | 📄 | — | Cờ `--read-only` (bỏ tool ghi) và `rbac.readOnly` (ClusterRole get/list/watch) là hai lớp riêng |
| TL-03 | Built-in tool của runtime: file search, bash, `ask_user` | `charts/kagent/values.yaml` (`config.runtimeDefaults.builtinTools`) | 20 | ⬜ | 📄 | — | Chỉ tắt được toàn cục, AgentTemplate không ghi đè |
| TL-04 | RemoteMCPServer: gắn MCP server ngoài, chọn tool, headers | `get-started/your-first-mcp-tool`, `skills-and-mcp/about-tools#mcp-tools` | 21 | ⬜ | 📄 | — | Thiếu tool: `operations/debug#missing-mcp-tools` |
| TL-05 | Dùng tool server từ namespace khác | `reference/tools-ecosystem#reach-kagent-tool-server-from-another-namespace` | 51 | ⬜ | 📄 | — | |
| TL-06 | Subagent (`tools[].subAgent`) | `examples/agent-delegation`, `about/core-concepts#subagent-tools` | 22 | ⬜ | 📄 | — | Chỉ lồng 1 cấp, cả cây chạy chung một Actor; subagent **nhận luôn cuộc hội thoại**, không trả kết quả về cho agent cha |
| TL-07 | Gọi agent khác qua kagent MCP server (`invoke_agent`) | `examples/agents-via-mcp` | 22, 43 | ⬜ | 📄 | — | |
| TL-08 | Skills (artifact OCI pin digest) | `skills-and-mcp/skills`, `examples/skills` | 23 | ⬜ | 📄 | — | Nguồn `git`/`bucket.s3` làm agent không Ready (`GoldenActorCrashed`) — bản sửa kagent#3435 **chưa merge**; tối đa 29 image OCI cho cả cây subagent |
| TL-09 | Plugins (định dạng Claude, kèm MCP server) | `skills-and-mcp/plugins` | 23 | ⬜ | 📄 | — | Từ chối plugin > 10.000 entry hoặc > 100 MB |
| TL-10 | Human-in-the-loop: `requireApproval`, `ask_user` | `agents/human-in-the-loop` | 24 | ⬜ | 📄 | — | **CLI không trả lời được** (task kẹt `INPUT_REQUIRED`); agent chạy tự động nên tắt `ask_user` |
| TL-11 | Structured output: `outputSchema`, ConfigMap, strict mode | `agents/structured-output` | 25 | ⬜ | 📄 | — | Chỉ harness `kagent`; tập con JSON Schema (không `oneOf`/`allOf`/`minimum`…); thêm ràng buộc với model `gemini-*` |
| TL-12 | Memory dài hạn | `agents/agent-memory` | 26 | ⬜ | 📄 | — | Cần pgvector + `vectorEnabled`; vector 768 chiều; `ttlDays` mặc định 15; không chia sẻ giữa agent; chỉ xoá theo cặp agent+user; không thay được backend; chỉ harness `kagent` |
| TL-13 | Context compaction: `compactionInterval`/`tokenThreshold`, summarizer riêng | `agents/context-management` | 27 | ⬜ | 📄 | — | Ràng buộc CEL lúc admission |
| TL-14 | Scheduled runs | `agents/scheduled-runs` | 28 | ⬜ | 📄 | — | Lỡ giờ thì bỏ qua; prompt chỉ gửi một lần; execution có thể **kẹt RUNNING quá deadline** khi Actor crash (REVIEW ẩn) |

## 7. Sandbox (SB)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| SB-01 | Sandbox: môi trường chạy lệnh cô lập, có suspend/resume | `sandboxes/about` | 33 | ⬜ | 📄 | — | 1 CPU / 1 GiB / TTL 1 giờ / tối đa 24 giờ — **toàn cục**, template không ghi đè |
| SB-02 | SandboxTemplate: tools image, quyền mạng | `sandboxes/templates` | 33 | ⬜ | 📄 | — | Phải đặt `config.sandboxes.guestImage` (pin digest đúng release), nếu không template không bao giờ Ready |
| SB-03 | Agent dùng sandbox (sandbox tools; sở hữu theo agent hay người gọi) | `sandboxes/agent-sandbox-tools` | 33 | ⬜ | 📄 | — | |
| SB-04 | Sandbox qua CLI: exec, upload/download, process, suspend/resume | `sandboxes/cli` | 33, 41 | ⬜ | 📄 | — | File ≤ 64 MiB (stream) |
| SB-05 | Sandbox qua gRPC | `sandboxes/grpc` | 42 | ⬜ | 📄 | — | |
| SB-06 | Sandbox từ MCP client (Claude Code, Codex, Cursor) | `sandboxes/mcp-clients` | 43 | ⬜ | 📄 | — | 1 MiB mỗi lần ghi file/đọc output |

## 8. Egress (EG)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| EG-01 | Egress default-deny qua gateway; policy tự suy ra từ AgentTemplate | `about/substrate-runtime/networking-and-egress` | 34 | 🔄 | ✅ | — | ✅ lab 11: egress policy của Actor chỉ có 2 đích (controller + host của model) |
| EG-02 | EgressPolicy: cấp thêm đích | `agents/egress-policies` | 34 | ⬜ | 📄 | — | Origin **không được là IP**; wildcard chỉ thay nhãn trái cùng; 16 policy/agent, 64 đích/policy, 256 rule/Actor |
| EG-03 | Inject credential vào request đi ra | `agents/egress-policies#inject-a-credential` | 34 | ⬜ | 📄 | — | ≤ 16 header credential mỗi origin |
| EG-04 | Quản lý EgressPolicy trên UI | `agents/egress-policies#manage-policies-in-the-ui` | 34, 40 | ⬜ | 📄 | — | |
| EG-05 | Chẩn đoán request bị chặn | `about/substrate-runtime/networking-and-egress#diagnose-a-denied-request` | 34 | ⬜ | 📄 | — | |

## 9. Giao diện (IF)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| IF-01 | UI: dashboard, đọc hội thoại, đính kèm file, xem capacity Substrate | `ui/launch-ui` | 40 | ⬜ | 📄 | — | Đính kèm file chỉ với agent harness `kagent` |
| IF-02 | UI dưới sub-path (`ui.basePath`) | `ui/reverse-proxy` | 40 | ⬜ | 📄 | — | |
| IF-03 | CLI: agent, session, template, sandbox, db, config, dashboard, bug-report | `reference/cli/*` | 41 | ⬜ | 📄 | — | Không có lệnh checkpoint/fork/schedule; không trả lời HITL |
| IF-04 | TUI: chạy `kagent` không tham số | `get-started/your-first-agent` | 41 | ⬜ | 📄 | — | |
| IF-05 | A2A qua HTTP: agent card, send, stream, tasks, token usage | `examples/a2a-agents`, `reference/a2a-metadata` | 42 | ⬜ | 📄 | — | |
| IF-06 | gRPC API (`kagent.api.v1.*`) | `sandboxes/grpc`, `agents/scheduled-runs#manage-schedules-with-the-api` | 42 | ⬜ | 📄 | — | Reflection tắt mặc định (`config.server.grpcReflection`) |
| IF-07 | kagent MCP server (`kagent-api`): agents, sessions, checkpoint, fork, sandbox | `examples/agents-via-mcp#mcp-tool-reference` | 43 | ⬜ | 📄 | — | |
| IF-08 | agentgateway: định tuyến model, prompt guard chặn/che PII | `examples/agentgateway` | 44 | ⬜ | 📄 | — | Phải cài thêm agentgateway, ngoài chart kagent |

## 10. Bảo mật & đa namespace (SC, NS)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| SC-01 | Xác thực controller: `insecure` (mặc định), `trusted-proxy`, TokenReview cho ServiceAccount | `about/substrate-runtime/identity#controller-authentication-modes` | 50 | ⬜ | 📄 | — | `insecure`: người gọi tự khai `X-User-Id`, thiếu header = `admin@kagent.dev`. `trusted-proxy`: **không verify token** |
| SC-02 | Phân quyền API | `operations/multiple-namespaces#namespace-isolation` | 50 | ⬜ | 📄 | — | Authorizer bản OSS **cho phép mọi thao tác**; ghi AgentTemplate/Harness qua API không qua Kubernetes RBAC |
| SC-03 | Creator ownership (Session, schedule) | `about/substrate-runtime/identity#creator-ownership` | 50 | ⬜ | 📄 | — | Không phải ranh giới bảo mật |
| SC-04 | Runtime plane: Actor JWT 5 phút, audience `kagent-runtime` | `about/architecture/kagent#two-authorization-planes` | 50 | ⬜ | 📄 | — | Điểm mạnh: token chỉ có hiệu lực trong Session của chính Actor |
| SC-05 | Danh tính Substrate: SPIFFE, PodCertificate, CA/JWT pool | `about/substrate-runtime/identity` | 50 | ⬜ | 📄 | — | |
| SC-06 | UI sau oauth2-proxy (OIDC) | `ui/reverse-proxy#oauth2-proxy`, `charts/kagent/values.yaml` (`oauth2-proxy`) | 50 | ⬜ | 📄 | — | Đi cùng `trusted-proxy` → vẫn phải chặn truy cập thẳng cổng 8083 |
| SC-07 | Audit prompt (content capture) | `observability/audit-prompts`, `agents/agent-harness#telemetry-content-settings` | 52 | ⬜ | 📄 | — | |
| NS-01 | Chuẩn bị namespace để chạy agent | `operations/multiple-namespaces#prepare-a-namespace-to-run-agents` | 51 | ⬜ | 📄 | — | Mỗi namespace cần Harness riêng |
| NS-02 | Giới hạn kagent theo namespace (`watchNamespaces`, `rbac.namespaces`) | `operations/multiple-namespaces#restrict-kagent-to-specific-namespaces` | 51 | ⬜ | 📄 | — | |
| NS-03 | Chia sẻ cấu hình giữa namespace (`allowedNamespaces`) | `operations/multiple-namespaces#share-configuration-across-namespaces` | 51 | ⬜ | 📄 | — | |
| NS-04 | Credential policy của Substrate theo namespace | `operations/multiple-namespaces#namespace-isolation` | 51 | ⬜ | 📄 | — | |

## 11. Observability (OB)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| OB-01 | Tracing OTel (kagent + Substrate, cả khi Actor đã suspend) | `observability/tracing` | 52 | ⬜ | 📄 | — | |
| OB-02 | Metrics: controller, runtime, Substrate | `observability/metrics` | 52 | ⬜ | 📄 | — | |
| OB-03 | Telemetry Substrate: log Actor, bản ghi suspend/resume, usage | `observability/substrate-telemetry` | 52 | ⬜ | 📄 | — | |
| OB-04 | Stack mẫu: nhẹ (Jaeger + Prometheus), đầy đủ (Tempo, Loki, Grafana) | `observability/lightweight-otel-stack`, `observability/otel-stack` | 52 | ⬜ | 📄 | — | |
| OB-05 | Token usage theo task | `examples/a2a-agents#read-token-usage` | 42, 52 | ⬜ | 📄 | — | |

## 12. Vận hành (OP)

| ID | Tính năng | Nguồn | Lab | TT | BC | Điểm | Giới hạn đã biết |
|---|---|---|:---:|:---:|:---:|:---:|---|
| OP-01 | Debug theo status condition, các lỗi thường gặp | `operations/debug` | 54 | ⬜ | 📄 | — | |
| OP-02 | Nhiều replica controller (leader election) | `operations/operational-considerations#run-multiple-controller-replicas` | 54 | ⬜ | 📄 | — | Không tăng độ sẵn sàng nếu dùng dev DB |
| OP-03 | Xoay API key provider | `operations/operational-considerations#rotate-the-model-provider-api-key` | 54 | ⬜ | 📄 | — | Phải restart egress gateway; Secret do Helm tạo thì phải xoay qua Helm |
| OP-04 | Ký push callback, tinh chỉnh delivery | `operations/operational-considerations#sign-push-notification-callbacks` | 42 | ⬜ | 📄 | — | |
| OP-05 | `extraObjects`, probe UI, PDB | `operations/operational-considerations` | 53 | ⬜ | 📄 | — | PDB tắt mặc định (bật với 1 replica sẽ chặn drain) |
| OP-06 | `kagent bug-report` | `reference/cli/kagent-bug-report` | 41 | ⬜ | 📄 | — | |

---

## Ngoài khả năng kiểm chứng trên homelab

| Hạng mục | Lý do | Cách xử lý |
|---|---|---|
| Harness `claude`/`codex` (RT-09, RT-10) | Chỉ có key Gemini; Gemini không chạy trên hai harness này | Đánh giá 📄; nếu có key Anthropic/OpenAI/Bedrock thì làm lab 31 |
| microVM (RT-05) | Chưa rõ node homelab có KVM | Kiểm tra `/dev/kvm` trong lab 35 |
| Bedrock, Azure, Foundry, Mistral, Ollama Cloud (MD-01) | Không có tài khoản | Chỉ 📄; Ollama tự host có thể thử nếu đủ tài nguyên |
| Nâng cấp từ 0.10.x (IN-05) | Không có cài đặt 0.x | 📄 |
