# Nhật ký học kagent

> Mới nhất ở trên cùng. Mỗi buổi: đã làm gì · thấy gì · câu hỏi mở · việc tiếp theo.

## 2026-12-01 — callback có ký (OP-04, lab 42 bước O)

- **Cách làm:** người dùng cho phép đổi tạm Helm values. Thêm bước O vào lab 42: lần 1 bật `config.push.allowHttp` + `allowPrivateNetworks` (giao tới mock trong cluster, chưa ký); lần 2 tạo khoá Ed25519 bằng `openssl`, Secret `kagent-push-signing`, bật `controller.push.signing.secretName` và `sendTimeout=2s`; trả values bằng `--reset-values`, kiểm `diff`, xoá Secret và file khoá. Mock thành bên nhận mẫu: kiểm chữ ký Ed25519 bằng Python thuần (thử với `openssl` và vector RFC 8032) theo JWKS của issuer tin cậy, cùng `iss`, `aud`, hạn, `taskId`; không ghi token.
- **Thấy gì:** vòng 6 sạch. Chưa ký → callback không có `Authorization`, chỉ gửi `INPUT_REQUIRED` và trạng thái kết thúc. Có ký → JWKS khớp khoá (`kid` = sha256 khoá công khai, docs không nói), JWT EdDSA 300 s, `aud` là danh sách đúng URL kể cả query, thêm `jti`, `nbf`; issuer tự lấy `http://kagent-controller.kagent.svc.cluster.local:8083`. Token giả đúng mọi claim chỉ bị lộ ở chữ ký (`401`). `500`, `302` (không đi theo), chậm quá `sendTimeout` → thử lại ~8, ~20, ~42 s. Callback tới `10.0.0.1` từ bước J được thử giao lại ngay khi mở mạng nội bộ.
- **Cập nhật:** ma trận OP-04 ✅ (82 dòng đã kiểm chứng), chương 10, 12, troubleshooting (+1 mục).
- **Hiện trạng cluster:** values kagent đúng bản gốc, không còn Secret `kagent-push-signing`, namespace `lab42` đã xoá.

## 2026-12-01 — lab 50 (xác thực, danh tính) và 51 (nhiều namespace)

- **Cách làm:** vẫn dùng mock LLM của lab 42 (thêm phần giải JWT không kiểm chữ ký và gọi `ResolveAgentIdentity` khi nhận Actor token — không ghi token). Hai lab đổi tạm Helm values của kagent và Agent Substrate (người dùng cho phép), lưu values gốc trước rồi trả bằng `--reset-values -f <bản gốc>`, kiểm bằng `diff`; lab 51 tạo tạm namespace `team-a` gắn `privileged` (người dùng cho phép, đã xoá). Không cài IdP: oauth2-proxy chỉ render chart.
- **Lab 50 (xác thực):** vòng 2 sạch. `insecure` bỏ qua `Authorization`; `?user_id=` thắng header ở `/mcp`, A2A HTTP nhưng **không** ở gRPC-web. `trusted-proxy` nhận token **tự viết** (không kiểm chữ ký), **có** kiểm `exp` (docs: không), không kiểm `nbf`; người tạo lưu dạng mã mờ `base64(chế độ).base64(danh tính)` → **đổi chế độ là Session cũ mất chủ**; CLI không có chỗ khai token. ServiceAccount: audience `kagent-invocation`, TokenReview đệm 25–30 s. Actor token cho dịch vụ ngoài (`actorJwt`): ES256, 900 s; `ResolveAgentIdentity` trả cả annotation `last-applied-configuration`. oauth2-proxy của chart chỉ đứng trước giao diện.
- **Lab 51 (nhiều namespace):** vòng 1 sạch, 8/8 nhận định đúng. Ba lớp rào độc lập: RBAC, `allowedNamespaces` (ModelConfig, tool server), credential policy của Substrate — thiếu policy thì agent `Ready` nhưng `403`, cả với Secret của chính namespace. Namespace cần WorkerPool riêng và PodSecurity `privileged` (docs không nói). Thu hẹp `allowedNamespaces` không cắt agent đang dùng. `watchNamespaces` → Role từng namespace (tool server thành admin từng namespace); `Selector` cần quyền list/watch Namespace. **Namespace không tách người gọi API.** CLI `-n team-a` hỏng khi không có port-forward cố định. ActorTemplate của namespace đã xoá tự dọn sau ~2 phút.
- **Chạy lại:** lab 40, 42, 43, 44 với bản mock mới — kết quả như vòng trước (chỉ khác mã, thời gian).
- **Cập nhật:** ma trận (12 dòng; 81 dòng đã kiểm chứng: 80 ✅, 1 ❌), README tiến độ, chương 10 (mục 11 mới: nhiều đội trên một bản cài; xác thực; Actor token), 04 (dùng chung ModelConfig, `actorJwt`), 05 (tool server từ namespace khác), 12 (API ở `trusted-proxy`), troubleshooting thêm 8 mục (63 mục, 61 ✅), UC05 kết luận 🔴 (🟡 nếu các team tin nhau, 2,6/5), kết luận H3, H4, H16.
- **Câu hỏi mở:** snapshot S3 của atespace đã xoá có được dọn không; đăng nhập OIDC thật (cần IdP); chia sẻ RemoteMCPServer có header từ Secret giữa namespace.
- **Hiện trạng cluster:** Helm values của kagent và Agent Substrate đúng bản gốc; credential policy chỉ còn `kagent`; không còn namespace `team-a`, `team-b`, `lab42`.
- **Tiếp theo:** lab 52 (observability, gồm token theo team của UC05), 53 (nâng cấp, gỡ cài), 54 (sự cố, vận hành).

## 2026-12-01 — lab 4x (giao diện) bằng mock LLM, không tốn token

- **Cách làm:** lab cần agent trả lời thì dùng **mock LLM** tự viết ([`labs/42-a2a-grpc-api/mock-llm.py`](../labs/42-a2a-grpc-api/mock-llm.py), thư viện chuẩn Python, chạy trong namespace `lab42`): nói giao thức OpenAI Chat Completions (cả stream), trả lời theo từ khoá (`HOI_NGUOI` → gọi `ask_user`, `CHAM` → chờ 30 s), báo usage cố định, ghi log loại header `Authorization` (không ghi giá trị) và lịch sử tin nhắn model nhận. ModelConfig `provider: OpenAI` + `openAI.baseUrl` trỏ vào mock. Phần trình duyệt của lab 40 viết sẵn, chưa chạy.
- **Lab 41 (CLI/TUI):** vòng 5 sạch. CLI không có checkpoint/fork/schedule/share/xoá Agent; `kagent apply` chỉ nhận Agent/AgentTemplate (kiểu khác báo sai hướng); `-o yaml` hỏng; `dashboard` không chạy trên Linux; `bug-report` gọi kiểu 0.x, bỏ sót `ate-system`; `kagent apply --user-id khach@…` sửa được AgentTemplate dù không có RBAC; TUI 4 khung.
- **Lab 42 (A2A, gRPC):** vòng 2, 3 sạch. **Câu trả lời cũ của agent được gửi lại cho model dưới vai `user`** (provider OpenAI); `cachedInputTokens` luôn 0, không có `models`; usage từng phản hồi nằm trên artifact; một Session chạy một task một lúc (`resource conflict`); callback tới IP nội bộ đăng ký được, chặn lúc giao, thử lại gấp đôi; 23 service gRPC (docs nhắc ~8), người lạ tạo/xoá được SandboxTemplate, thấy mọi namespace và Actor của người khác.
- **Lab 43 (MCP):** vòng 2, 3 sạch. 27 tool, tasks + elicitation chạy đúng; lời gọi chặn gặp HITL trả ngay câu hỏi (docs: chờ mãi); xoá checkpoint khi còn fork → `Checkpoint not found` (docs Clean up vướng); giới hạn 1 MiB đúng từng byte.
- **Lab 40 (UI, phần lệnh):** vòng 1 sạch. Trình duyệt gọi controller bằng gRPC-web ở `/api`; URL API qua `/env-config.js` (docs: `/config.json`); `X-User-Id` đi qua nginx; pipeline file đính kèm đúng docs (`[truncated]` ở 200.000 ký tự…); ví dụ `ui.httpRoute` của docs render ra route không backend.
- **Lab 44 (agentgateway, tuỳ chọn):** vòng 1 sạch, chạy agentgateway 1.7.0 **độc lập** (một Deployment + file cấu hình, không cài CRD) — cùng image với egress gateway. `reject` → 403, Session hỏng vĩnh viễn; `mask` → `<EMAIL_ADDRESS>` và cứu được Session; phạm vi mặc định **có** kết quả tool (docs kagent: không).
- **Cập nhật:** ma trận (21 dòng; 70 dòng đã kiểm chứng), README tiến độ, chương 04 (mục 10 mới), 06, 07, 10, 11, 12 (mục 5 viết lại), troubleshooting thêm 10 mục (55 mục, 53 ✅).
- **Câu hỏi mở:** giao callback thật và ký (OP-04) cần đổi Helm values — chưa làm, chờ đồng ý; lỗi vai `user` có xảy ra với provider Gemini không (cần mock giao thức Gemini hoặc tốn token); phần trình duyệt lab 40.
- **Hiện trạng cluster:** không còn tài nguyên lab (namespace `lab42`, `lab44` đã xoá); model mặc định vẫn `gemini-3.1-flash-lite`.
- **Tiếp theo:** lab 5x (auth, nhiều namespace, observability, nâng cấp, sự cố).

## 2026-11-30 (buổi 2) — viết lại `docs/` thành tài liệu tự đứng được

- **Yêu cầu:** tài liệu cũ chủ yếu tóm tắt và dẫn link docs chính thức; viết lại để đọc xong là hiểu, docs chỉ dùng để kiểm chứng; thêm sơ đồ mermaid; format chuẩn, không ngắt dòng cứng.
- **Cấu trúc mới (người dùng duyệt):** 13 chương đọc theo thứ tự — 00 tổng quan, 01 khái niệm, 02 kiến trúc, 03 cài đặt, 04 model và provider, 05 tool/MCP/subagent/skill, 06 hành vi agent, 07 runtime, 08 sandbox và egress, 09 harness khác và BYO, 10 bảo mật, 11 vận hành, 12 API và giao diện. Đổi tên 3 file cũ (04→12, 05→10, 06→11), sửa link trong README, docs, lab, `kagent-verify.sh`.
- **Khuôn mỗi chương:** câu hỏi "đọc xong trả lời được", vấn đề → cơ chế (sơ đồ + bước bằng chữ) → ví dụ YAML → hành vi đo được → bẫy; bằng chứng gọn `(✅ lab N)`/`(📄)`, khung "Docs nói khác"; dòng "Kiểm chứng" trỏ bản docs offline trong `upstream/1.0.1/docs/`.
- **Kiểm tra:** 91 sơ đồ mermaid qua `mermaid.parse` (thư viện của `mmdc`, không cần trình duyệt); mọi ví dụ YAML qua `kubectl apply --dry-run=server`; 844 link/anchor đúng (`scripts/kiem-link.py`, mới); toàn bộ markdown của repo bỏ ngắt dòng cứng bằng công cụ có tự kiểm (chữ và code block giữ nguyên) — lệnh trong README các lab không đổi so với evidence.
- **Phát hiện khi viết:** Worker báo `memoryBytes` = allocatable − 64 MiB; lỗi pool thiếu Worker trùng câu với lỗi BYO sai cổng; docs mô tả thuật toán đặt Actor "bốc 2 Worker ngẫu nhiên" nhưng thực tế Actor bám node có checkpoint cục bộ.

## 2026-11-30 — cài CLI trọn vẹn, chạy lab 1x–3x tới khi không còn lỗi, rà tài liệu

- **Cài đặt (người dùng cho phép gắn PodSecurity `privileged` cho `kagent`, `ate-system`):** `kagent install` trên Talos cần thêm Helm 3, nhãn `privileged` và ConfigMap `ate-api-authentication` dạng in-cluster tạo trước (CLI tự ghi dạng external → token SA bị từ chối `invalid bearer token`). `kagent-verify.sh` có `INSTALL_MODE` (tự nhận bản cài CLI/script). Lab 10 vòng 6, từ cluster trống: CLI 86 s → verify 82 OK / 0 FAIL; script 83 s → 91 OK / 0 FAIL. Người dùng giữ `scripts/lab-check.py` trong repo.
- **Lab 1x:** chuỗi sạch lab 10 (vòng 5–6), 11 (vòng 5), 12–14 (vòng 4).
- **Lab 2x (20–28):** mỗi lab có một vòng sạch (20: vòng 3, 21: 2, 22: 1, 23: 2, 24: 4, 25: 1, 26: 1, 27: 2, 28: 1). Lab 28 vòng 2 (xác nhận bản sửa `phien()`) chạy nhầm trên schedule đã xoá của vòng 1: `CreateScheduledRun` idempotent theo `request_id` kể cả sau khi xoá → gắn hậu tố giờ chạy vào mọi `request_id`; vòng 3 chưa chạy (người dùng dừng job chờ quota) — bản sửa `request_id`/`phien()` chưa được xác nhận bằng một vòng chạy. Thêm hàm hỏi lại khi 429/503 cho mọi lab gọi Gemini. Phát hiện chính: `shell` của tool server không pipe được (distroless); tool sai tên/URL không phân giải vẫn `Accepted`; subagent giữ hội thoại (core-concepts sai); `/skills` ghi được; câu pause HITL là câu mặc định của ADK, không có `nested`; scheduled run kẹt `RUNNING` khi Actor crash (tái hiện H8).
- **Quota Gemini:** `gemini-3.5-flash-lite` hết **500 request/ngày** (free tier, 15 request/phút) giữa lab 24 → người dùng chọn đổi model mặc định sang `gemini-3.1-flash-lite` cho lab 24–35 (ghi ở đầu README từng lab). Tới ~11:10, `gemini-3.1-flash-lite` cũng hết quota ngày (reset 15:00 giờ VN). Lượt hỏng vẫn để tin nhắn lại trong lịch sử: lượt thành công sau đó trả lời dồn mọi tin nhắn cũ.
- **Lab 3x (30–35):** 30 (vòng 2), 31 (vòng 1), 32 (vòng 1), 33 (vòng 4), 34 (vòng 4) sạch; 35: vòng 3 chỉ phải nới khoảng thời gian, vòng 4 không phải sửa hướng dẫn (phần runtime khớp hết, nhưng câu trả lời của Gemini lỗi 429 vì hết quota ngày). Phát hiện chính:
  - Lab 33: vượt 1Gi làm **hỏng cả Sandbox**; Worker trên node ~3 CPU / 3 GB chỉ chạy được **2 Actor** cùng lúc (cái thứ 3 kẹt `CREATING`); Sandbox do lượt hỏng của agent tạo không bị xoá theo Session.
  - Lab 34: egress chặn **từ bước DNS** (`--dns-egress-policy=enforce-in-atunnel`) → không có dòng 403 nào như docs tả, lần bị chặn không được ghi ở đâu; stdout của tiến trình Sandbox lưu ở `/data/guest-logs/` (có thể giữ giá trị credential nếu dịch vụ trả lại).
  - Lab 35: Actor **bám node** còn checkpoint cục bộ (pool 2 Worker vẫn về Worker cũ); cordon + xoá Worker → restore ở node kia từ snapshot bền 0,21 s (7,1 s nếu node phải kéo image); pool 0 Worker → lượt bị từ chối sau 60–71 s (`input was not accepted`), không nhắc capacity.
- **Rà tài liệu:** docs 00–06 (dòng trạng thái, tổng quan), troubleshooting 45 mục / 43 ✅, ma trận 57 dòng đã kiểm chứng, kết luận H1–H16 (10 chỗ docs sai/mâu thuẫn đã xác nhận), UC03 có kết luận 🟡 3,3/5; 493 link tương đối và anchor đều đúng.
- **Hiện trạng cluster:** cài bằng script, model mặc định `gemini-3.1-flash-lite`, pool `kagent-default` 1 Worker, không còn tài nguyên lab.
- **Tiếp theo:** lab 4x (UI, CLI/TUI, A2A/gRPC, MCP server), 5x (auth, multi-namespace, observability, nâng cấp, sự cố); khi quota ngày hồi lại có thể trả model về `gemini-3.5-flash-lite` bằng `./scripts/kagent-setup.sh`.

## 2026-11-29 (buổi 4) — kiểm lab 1x bằng lệnh nguyên văn tới khi không còn lỗi

- **Cách kiểm:** trình chạy trích **mọi khối ```bash** của README theo thứ tự, chạy trong `zsh -i` với rc thật của máy (noclobber, extendedglob, banghist, `cat`=`bat`…), in từng lệnh + exit code + thời gian; port-forward Terminal 1 chạy nền; quét tĩnh các bẫy chỉ có khi dán vào zsh tương tác (`!`, `^ # ~` không nhay, `$var:x`, `cat` ra terminal). Log → `evidence/*-vongN.log` (đã quét: không có key). Bỏ qua: bước F lab 12 (UI) và mục Dọn dẹp lab 10 (gỡ cài đặt).
- **Trước vòng 1 (quét tĩnh + đọc lại):** lab 10 `cat` → `yq` (pager của bat), Dọn dẹp lab 10 có 2 lệnh thay thế trong một khối; lab 14 `grpcurl` chỉ có trong PATH của terminal đã tải → thêm `export PATH` vào Terminal 2.
- **Vòng 1 (10 → 14):** mọi lệnh chạy đúng; lệch Mong đợi: setup 81 s (ghi 1,5–2 phút), revision mới 14,9 s (ghi "vài giây"), Session nhàn rỗi bị xoá sau 136 s (ghi 120–135 s, quên 5 s của vòng `until`); Terminal 1 in hàng chục dòng `broken pipe` vô hại. Tái hiện lỗi `export directory already exists` của `kagent install --dry-run` (lý do có `rm -rf`).
- **Vòng 2 (10 → 14 từ cluster trống):** lab 10, 12, 13, 14 sạch. Lab 11: `gemini-3.8-flash` treo 300 s → `context deadline exceeded` — gọi thẳng API 3/3 lần quá 40 s (`gemini-3.7-flash` cũng vậy), `gemini-3.5-flash` 3/3 lần < 2 s → đổi ModelConfig viết tay sang `gemini-3.5-flash`. Phát hiện CLI `kagent` **tự mở port-forward tạm** khi cổng 8083 trống (docs có ghi) → sửa lời giải thích Terminal 1 (chỉ bắt buộc cho grpcurl). Tạo Session cho agent không tồn tại báo `Agent does not have a ready prepared revision`.
- **Vòng 3 (lab 11):** sạch. Kết quả: mỗi lab có một vòng chạy nguyên văn không phải sửa gì (10, 12, 13, 14: vòng 2; 11: vòng 3).
- **Ghi lại:** mục mới "Lỗi gặp khi chạy và cách sửa" trong README lab 10–14 (cả lỗi cũ từ 26/11), số đo thêm mẫu, docs 01/03/04/06, troubleshooting (+1 mục, sửa mục 503), ma trận, UC02.
- **Còn treo:** cài trọn bằng CLI trên Talos cần gắn PodSecurity `privileged` — chờ người dùng quyết định.

## 2026-11-29 (buổi 3) — chạy lại toàn bộ lab 1x trên Substrate 1.0.0

- **Phát hiện trước khi chạy:** kagent 1.0.1 được build trên Substrate **1.0.0** (`go.mod`), docs và `kagent install` cũng dùng 1.0.0; script repo đang cài 1.0.1 (chỉ khác lệnh `kubectl ate install/upgrade/uninstall`). Người dùng chọn **đổi sang 1.0.0**: sửa mặc định 3 script, chụp lại `upstream/1.0.1/` với Substrate 1.0.0 (docs giữ commit `54d3eb31`), đổi tiêu đề mọi lab/docs.
- **Lab 10:** gỡ 1.0.1 + xoá cache node (118 s) → CLI: dry-run lỗi với Helm 4 (`invalid Helm values or chart input` — Helm 4 in `Pulled:` ra stdout, CLI đọc như YAML), chạy được với Helm 3.22.1; `kagent install` thật thất bại sau 339 s vì PodSecurity `baseline` mặc định của Talos chặn atelet (CLI không gắn nhãn namespace); dev DB `postgres:18-alpine` không có `vector`; `kagent uninstall` 12 s → cài Helm 98 s, chạy lại 40 s, verify 92 OK / 0 FAIL.
- **Lab 11:** A–E cùng kết quả cũ trên Substrate 1.0.0 (lab11-flash vẫn 503 ở lượt đầu).
- **Lab 12 (lần đầu):** khớp 9/10 nhận định, docs ghi 4 condition nhưng có 5; ActorTemplate **có** giới hạn 1 CPU / 1Gi → trang `operations/tune-agent-substrate` sai (phân xử luôn câu hỏi của lab 35). Bước F (UI) chưa làm — không có trình duyệt.
- **Lab 13 (lần đầu):** 8/8 khớp; một revision dựng riêng 4,3–13,9 s; trả cấu hình về thì digest trùng, dùng lại sau 62 ms.
- **Lab 14 (lần đầu, grpcurl 1.9.4 tải về `.runs/`):** 8/8 khớp; `allCreators` cho người khác thấy Session của admin; Session nhàn rỗi bị xoá sau 131 s (idleTtl 120 s); README ghi `ListSessionShares` của Session đã xoá báo `NOT_FOUND` — thực tế trả rỗng (đã sửa).
- **Bị chặn:** lệnh gắn PodSecurity `privileged` cho namespace (để cài trọn bằng CLI) bị bộ phân loại an toàn từ chối — cần người dùng quyết định.
- **Tài liệu đã sửa:** README lab 10–14, ma trận (30 dòng đã kiểm chứng), docs 01/02/03/05/06, troubleshooting (+5 mục ✅), kết luận (H3, H6, H9, H15, H16), UC04, UC05, lab 28 (bước H), lab 35, scripts.
- **Hiện trạng cluster:** kagent 1.0.1 + Substrate 1.0.0 cài bằng script, sạch (chỉ còn `default-model-config`).

## 2026-11-29 (buổi 2) — soạn hướng dẫn lab 12–35, điền tài liệu

- **Đã làm:** viết hướng dẫn chạy từng bước (lệnh copy-paste + "Mong đợi" + manifest) cho 21 lab: 12–14, 20–28, 30–35. Không chạy trên cluster: chỉ `kubectl apply --dry-run=server`, `helm template`, lệnh chỉ đọc, build image cục bộ bằng podman (lab 23, 32), gọi thử API Gemini (model embedding/summarizer). Điền `docs/00`, `01`, `02`, `04`, `06`, glossary, bổ sung `docs/05`, troubleshooting; đồng bộ README và ma trận (trạng thái mới 📝 = có hướng dẫn, chưa chạy).
- **Thấy gì lúc soạn (📄, chưa có evidence):**
  - API server chặn được nhiều cấu hình sai (tag thay digest, origin là IP, wildcard kèm credential, BYO thiếu command…) nhưng **không** chặn tên skill có `/`, cây subagent sai luật, schema ngoài profile — các lỗi này chỉ hiện ở condition.
  - Câu lỗi khi đặt cả `outputSchema` lẫn `outputSchemaFrom` khác câu docs ghi.
  - Memory dùng được embedding Gemini (`gemini-embedding-001`/`-2` trả 768 chiều); summarizer `gemini-3.1-flash-lite` chạy được, `gemini-2.5-flash-lite` đã ngừng cho người dùng mới.
  - Node worker **có KVM** (`ate.dev/kvm: 4096`) → microVM khả thi về phần cứng; thiếu SandboxConfig `microvm`.
  - `ate-controller` đang bật preview `GoldenEgressPolicy`; `k8s-credential-provider` chỉ nhận `atenet-egress` làm bên chèn.
  - Xoá pod Worker là graceful (drain tới 30 phút) — muốn giả lập mất node phải `--force --grace-period=0`; Actor crash cần `SessionService/RevertSession` (đã sửa lab 28 bước H).
- **Docs tự mâu thuẫn (cần lab phân xử):** subagent trả kết quả hay nhận hội thoại (lab 22); snapshot có giữ RAM không — release notes và trang BYO nói có, `suspend-and-resume` nói chỉ `/data` (lab 30, 32); Worker chứa 1 hay 1000 Actor, ActorTemplate có giới hạn CPU/RAM không (lab 35); tên Service ngắn dùng được không (lab 21); image skill read-only hay ghi được (lab 23); docs ghi 124 tool, thực tế 126.
- **Lỗi shell đã gặp khi soạn:** zsh không tách từ `${2:+--ttl $2}` (đổi sang `--ttl=$2`); `$m:embedContent` bị zsh hiểu là modifier `:e` (dùng `${m}`).
- **Tiếp theo:** chạy lần lượt lab 12 → 35 theo lộ trình core (10 → 11 → 12 → 13 → 14 → 30, rồi 21 → 22 → 34); soạn lab 40–54.

## 2026-11-29 — chạy lại lab 10, lab 11 và rà tài liệu liên quan

- **Lab 10** (đúng lệnh trong README): cleanup 54 s (còn 2 agent lab 11 sót) → setup 97 s → chạy lại 41 s → verify + smoke 91 OK / 0 FAIL. Không phải sửa script.
- **Lab 11**: README chỉ có bảng tóm tắt; trên cluster còn `02-agents.yaml` đã apply mà thiếu `01` → `lab11-flash` `ResolvedRefs=False` suốt 2,5 ngày. Đã viết lại "Các bước" thành lệnh chạy được theo thứ tự + "Mong đợi", rồi chạy nguyên văn: A–E ra đúng kết quả cũ.
- **Mới thấy:** xoá Session ngay sau một lượt bị từ chối kể cả `--force` (`active checkpoint or idle lifecycle operation`) → thêm hàm `del` thử lại; Agent thiếu ModelConfig **tự hồi phục** ~5 s sau khi ModelConfig được tạo; `gemini-3.8-flash` vẫn 503 lúc đầu.
- **Upstream:** kagent mới nhất vẫn v1.0.1; PR #3752, #3435 vẫn mở → kết luận cũ còn đúng.
- **Tài liệu đã sửa:** docs/03 (bước 0, số đo, mục verify/cleanup), docs/05 (credential, egress, Actor JWT), troubleshooting (+4 mục), ma trận SE-01, UC02, template lab, README.
- **Hiện trạng cluster:** kagent 1.0.1 đang cài (sạch, chỉ còn `default-model-config`).

## 2026-11-26 (buổi 4) — lab 11: ModelConfig và ModelProviderConfig

- **Đã làm:** cài lại (86 s, không phải sửa script), 5 thí nghiệm A–E, ghi lab 11 + evidence, dọn tài nguyên.
- **Thấy gì:**
  - Credential injection đúng như docs: Actor chỉ có placeholder `kagent-credential-injected`, egress policy giữ tham chiếu `ate-secret://…`; agent tự in env bằng bash cũng không thấy key.
  - **ModelProviderConfig chưa chạy ở 1.0.1** (status `null`; PR #3752 đang mở: "can't be used today").
  - Tên model sai không bị phát hiện tới khi gọi; lỗi 503 của provider không được retry.
  - Gemini qua endpoint tương thích OpenAI chạy trên harness `kagent`; codex vẫn không dùng được (thiếu `/responses`).
- **Câu hỏi mở:** golden snapshot dùng chung giữa agent? agentgateway dịch Responses API? xung đột credential khi memory dùng Gemini?
- **Tiếp theo:** lab 12 (agent đầu tiên).

## 2026-11-26 (buổi 3) — chạy thật setup → verify → cleanup đến khi chuẩn

- **Đã làm:** lặp cài/kiểm tra/gỡ trên homelab, sửa 3 script sau mỗi vòng; vòng xác nhận cuối không phải sửa (checksum script không đổi): cài 105 s, chạy lại 54 s, verify + smoke 91 OK / 0 FAIL, gỡ 54 s, quét sót sạch.
- **Lỗi thật đã gặp và sửa:**
  - Node Talos `user.max_user_namespaces=0` → golden actor crash (`no space left on device`). **Đã patch 2 worker** (`scripts/talos/userns-patch.yaml`, 11255, không reboot) sau khi hỏi ý kiến. Docs kagent không nhắc.
  - Issuer Talos `https://192.168.1.201:6443` bị xếp nhầm "external" → `kubectl ate`: invalid bearer token.
  - `gemini-2.5-flash` hết cấp cho project mới → mặc định `gemini-3.5-flash-lite`.
  - Helm 4 bỏ `helm list -a`; `pipefail` + `grep -q` làm verify bỏ sót; restart controller thừa khi cài mới.
  - 4 ClusterTrustBundle `*.ate.dev` sót từ lần cài trước; ~480 MB `/var/lib/ate` còn trên node sau khi gỡ.
- **Script mới có:** preflight user namespace, nhận diện issuer bằng TLS công khai, smoke test (`SMOKE=true`), chẩn đoán GoldenActorCrashed, `kubectl ate` kiểm tra xác thực, `PURGE_NODE_DATA`, không tải lại CLI/kubectl-ate.
- **Thấy gì:** restore của Substrate ~0,16 s; độ trễ mỗi lượt do API Gemini quyết định (đôi khi treo 50–100 s, gọi thẳng cũng treo 1/3 lần).
- **Hiện trạng cluster:** đã gỡ sạch (giữ cache `/var/lib/ate`); user namespace vẫn BẬT trên 2 worker.
- **Tiếp theo:** `./scripts/kagent-setup.sh` rồi làm lab 11, 12.

## 2026-11-26 (buổi 2) — tái cấu trúc theo mục tiêu "khám phá toàn bộ + đánh giá"

- **Đã làm:**
  - `scripts/snapshot-upstream.sh` → `upstream/1.0.1/` (CRD, values, rendered, release notes, mục lục 149 trang docs @ website `54d3eb31`).
  - `danh-gia/`: tiêu chí (mức bằng chứng, 9 tiêu chí 1–5), ma trận 93 tính năng, 6 use case, khung so sánh, kết luận.
  - `docs/` đánh số lại 00–06; `labs/` 30 lab theo nhóm 1x–5x, template mới có mục Đánh giá + `manifests/` `evidence/`.
  - Script: lên kagent/Substrate **1.0.1**, values tách ra `scripts/values/`, bật Harness mặc định, pgvector + `vectorEnabled`, `guestImage` tự tra digest đúng release, `grpcReflection`, Gemini qua `providers.default`, cài CLI mặc định; verify kiểm tra thêm.
- **Thấy gì (📄, cần lab):**
  - Chart 1.0.0 không tạo Harness nào; 1.0.1 có nhưng Helm mặc định tắt.
  - Docs site ghim digest `sandbox-guest` của 1.0.0 (registry: 1.0.1 là `sha256:16e84a22…`).
  - Ghi chú `REVIEW:` ẩn trong docs: không có số liệu độ trễ resume; scheduled run có thể kẹt RUNNING; WorkerPool chưa có autoscaling.
  - Skills nguồn git/S3 chưa chạy ở 1.0.1 (kagent#3435 còn open).
  - Authorizer OSS cho phép mọi thao tác → chưa hợp nhiều team dùng chung.
- **Câu hỏi mở:** có key Anthropic/OpenAI/Bedrock để làm lab 31 không? Node homelab có KVM (microVM) không?
- **Tiếp theo:** chạy `scripts/kagent-setup.sh` (1.0.1) + `kagent-verify.sh` → lab 10.

## 2026-11-26

- **Đã làm:** dựng cấu trúc repo (README, `docs/`, `labs/`, `scripts/`), `git init`.
- **Hiện trạng:** cluster homelab K8s v1.37.1, kagent chưa cài.
- **Tiếp theo:** chạy `scripts/kagent-setup.sh` + `kagent-verify.sh`, đọc tổng quan & kiến trúc.
