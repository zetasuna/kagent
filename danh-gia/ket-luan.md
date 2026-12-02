# Kết luận — kagent 1.0.1

> Trạng thái: ⬜ chưa kết luận. File này viết **sau cùng**, tổng hợp từ ma trận và use case. Hiện chỉ có giả thuyết ban đầu từ tài liệu (📄) để các lab kiểm chứng.

## 1. Tóm tắt điều hành

*(viết sau khi hoàn thành phần lớn lab — 5–10 dòng: nên dùng kagent cho việc gì, không nên cho việc gì, điều kiện đi kèm)*

## 2. Điểm theo tiêu chí

| Tiêu chí | Điểm | Lý do (trỏ tới bằng chứng) |
|---|:---:|---|
| T1 Độ trưởng thành | — | |
| T2 Bảo mật & cô lập | — | |
| T3 Vận hành | — | |
| T4 Hiệu năng & tài nguyên | — | |
| T5 Mở rộng & tích hợp | — | |
| T6 Trải nghiệm dev | — | |
| T7 Observability | — | |
| T8 Chi phí | — | |
| T9 Phụ thuộc nhà cung cấp | — | |

## 3. Phù hợp theo use case

| Use case | Sơ bộ (📄) | Sau lab | Điều kiện / lý do chính |
|---|:---:|:---:|---|
| [UC01 SRE chẩn đoán sự cố](use-cases/uc01-sre-chan-doan-su-co.md) | 🟡 | ⬜ | Phải thu hẹp quyền tool server và bật xác thực |
| [UC02 Báo cáo định kỳ](use-cases/uc02-bao-cao-dinh-ky.md) | 🟡 | ⬜ | Không chạy bù, có bug kẹt RUNNING, schedule không quản lý bằng GitOps được |
| [UC03 Coding agent trong sandbox](use-cases/uc03-coding-agent-sandbox.md) | 🟡 | 🟡 (3,3/5) | Cô lập tốt (gVisor, egress chặn từ DNS, credential không vào sandbox); tài nguyên sandbox toàn cục, 1 Worker ~3 CPU chạy 2 Actor, Sandbox không thuộc Session, vượt RAM hỏng cả Sandbox — lab 33, 34 |
| [UC04 Hỏi đáp tài liệu nội bộ](use-cases/uc04-hoi-dap-tai-lieu-noi-bo.md) | 🟡 | ⬜ | Truy hồi phải qua MCP server riêng; memory không phải kho tài liệu |
| [UC05 Nền tảng nhiều team](use-cases/uc05-nen-tang-nhieu-team.md) | 🔴 | 🔴 (2,6/5) | Lớp API không tách người gọi theo namespace (lab 51), `trusted-proxy` nhận token tự viết (lab 50); namespace tách được resource, tham chiếu chéo và Secret — các team tin nhau thì 🟡 |
| [UC06 BYO từ framework khác](use-cases/uc06-byo-tu-framework-khac.md) | 🟡 | ⬜ | Phải tự viết server A2A gRPC; adapter có sẵn không đạt |

## 4. Giả thuyết ban đầu (📄 → cần lab)

| # | Giả thuyết | Nguồn | Lab | Kết quả |
|---|---|---|:---:|:---:|
| H1 | Mô hình Actor suspend/resume cho mật độ cao, cô lập mạnh; đổi lại cài đặt nặng | `about/substrate-runtime/suspend-and-resume`, `setup/installation` | 10, 30, 33, 35 | ✅ cài: 6 chart, 3 namespace, ~1,5 phút trên homelab — nặng nhưng tự động hoá được; mật độ: Actor suspend không chiếm chỗ, restore ~0,2 s (lab 30, 35); cô lập: gVisor + egress chặn từ DNS (lab 33, 34). Giới hạn: Actor **đang chạy** giữ 1 CPU / 1Gi — node ~3 CPU chạy 2 Actor (lab 33) |
| H2 | Không có số liệu độ trễ resume chính thức — độ trễ thực tế là ẩn số lớn nhất về hiệu năng | REVIEW ẩn trong `about/substrate-runtime/suspend-and-resume` | 30, 35 | ✅ lab 30 (49 lượt): restore p50 160–170 ms, p95 184 ms; checkpoint p50 51–55 ms — nhỏ so với vài giây của model. Lab 35: restore ở node khác từ snapshot bền 0,21 s khi node có image runtime, 7,1 s khi phải kéo image |
| H3 | Mặc định không an toàn cho môi trường chung: auth `insecure`, authorizer cho phép mọi thao tác | `about/substrate-runtime/identity`, `operations/multiple-namespaces` | 14, 41, 42, 50, 51 | ✅ lab 14: tự khai `x-user-id` của chủ Session là đọc được, `allCreators` liệt kê Session người khác; lab 41, 42, 50: người không có RBAC ghi được AgentTemplate, Harness, EgressPolicy, SandboxTemplate qua API; lab 50: `trusted-proxy` nhận token tự viết (không kiểm chữ ký, chỉ kiểm hạn); lab 51: namespace không tách người gọi API |
| H4 | kagent-tools mặc định là cluster-admin, có `shell` | `rendered/kagent.default.yaml` | 20, 51 | ✅ lab 20: ClusterRole `*/*/*`, 126 tool (46 ghi), agent có `shell` liệt kê Secret mọi namespace và xoá Deployment; lab 51: với `global.watchNamespaces` thì thành Role admin trong từng namespace được liệt kê |
| H5 | Gemini chỉ dùng được trên harness `kagent`/`byo` | `agents/agent-harness#model-provider-support` | 11, 31 | ✅ lab 11: codex/claude báo `UnsupportedConfiguration`; đi qua endpoint tương thích OpenAI cũng không cứu được codex (Gemini không có Responses API) |
| H6 | Sửa cấu hình không ảnh hưởng Session đang chạy (revision bất biến) | `operations/debug` | 13 | ✅ lab 13: Session cũ giữ prompt cũ khi sửa cả AgentTemplate lẫn ConfigMap; trả cấu hình về thì digest trùng revision cũ |
| H7 | Skills chỉ chạy với nguồn OCI ở 1.0.1 | `_assets/snippets/artifact-sources.md`, kagent#3435 | 23 | ✅ OCI chạy; nguồn git → golden snapshot hỏng (`Could not resolve host`, sandbox không có egress tới github) |
| H8 | Scheduled run có thể kẹt RUNNING khi Actor crash | REVIEW ẩn trong `agents/scheduled-runs` | 28 | ✅ tái hiện 30/11: xoá cưỡng bức pod Worker → Actor `CRASHED`, execution vẫn `RUNNING` sau khi quá hạn |
| H9 | Rủi ro độ trưởng thành: API alpha, CI 1.0.x test K8s 1.35 trong khi docs yêu cầu 1.37 | `reference/versions`, Makefile tag v1.0.1 | 10 | 🔄 lab 10: thêm dấu hiệu — CLI `kagent install` hỏng với Helm 4 (thông báo lỗi sai lệch) và trên cluster PodSecurity `baseline`; docs không nhắc. Gắn `privileged` trước thì CLI cài trọn trong 88 s (30/11) |
| H10 | Docs site chưa theo kịp bản vá (vẫn ghim digest 1.0.0) | `_assets/versions/*`, ghcr.io | 33 | ✅ registry: `sandbox-guest:1.0.1` = `sha256:16e84a22…` ≠ digest trong docs; lab 33: bản cài dùng `…16e84a22…`, docs ghim `…35482570…` |
| H11 | Yêu cầu của node chưa được tài liệu hoá: gVisor cần user namespace; Talos (KSPP) tắt mặc định → agent không bao giờ Ready | log worker, `talosctl read /proc/sys/user/max_user_namespaces` | 10 | ✅ tái hiện và sửa trên homelab 2026-11-26 |
| H12 | Phân loại issuer (in-cluster/external) dễ chọn sai trên distro không dùng `kubernetes.default.svc` | `setup/installation` | 10 | ✅ Talos: issuer `https://<ip>:6443` cần dạng in-cluster; sai → `invalid bearer token` — `kagent install` cũng chọn sai trên Talos (30/11) |
| H13 | Có tính năng được phát hành ở mức API nhưng chưa có phần xử lý | CRD `ModelProviderConfig`, PR #3752 | 11 | ✅ ModelProviderConfig: object được nhận, `status` mãi `null` |
| H14 | Credential của model không bao giờ vào Actor | `setup/model-providers/about-model-providers#credential-injection` | 11 | ✅ Actor chỉ thấy placeholder, kể cả khi agent tự in env bằng bash (chạy lại trên Substrate 1.0.0: vẫn đúng) |
| H15 | Phải dùng đúng cặp phiên bản kagent/Substrate | `_assets/versions/agent-substrate.md`, `reference/versions` | 10 | ✅ kagent 1.0.1 ghim Substrate 1.0.0 (docs, `go.mod`, CLI); repo đã chạy 1.0.1 (chỉ khác công cụ) rồi đổi về 1.0.0 — lab 10–14 chạy lại trên 1.0.0 cho cùng kết quả |
| H16 | Docs có chỗ sai/mâu thuẫn về hành vi runtime | so sánh các trang docs | 12, 21, 22, 23, 30, 32, 34, 35, 50, 51 | ✅ đã xác nhận 13: số condition (docs 4, thực tế 5); ActorTemplate có giới hạn CPU/RAM (trang vận hành nói không); ví dụ documentation-agent dùng URL tên ngắn — sandbox không phân giải (lab 21); subagent không trả kết quả về agent cha — core-concepts sai (lab 22); skill "read-only" nhưng ghi được (lab 23); BYO "giữ cả bộ nhớ" nhưng chỉ giữ `/data` (lab 32); release notes 1.0 "ghi bộ nhớ và filesystem của Actor" nhưng kagent dùng scope `Data`, resume là khởi động lại (lab 30); log 403 cho request bị chặn không tồn tại — chặn ở DNS (lab 34); glossary "mỗi Worker tối đa 1 Actor" sai — capacity 1000, chạy 2 Actor cùng lúc (lab 33, 35); pool thiếu Worker báo `input was not accepted` sau 60 s, không phải `request timed out` (lab 35); `trusted-proxy` "không kiểm hạn token" nhưng thực tế kiểm `exp` (lab 50); namespace chạy agent cần PodSecurity `privileged` — docs không nói (lab 51); ví dụ CLI `kagent -n <namespace>` hỏng khi không có port-forward cố định (lab 51) |

## 5. Khi nào đánh giá lại

- kagent ra minor mới (1.1): chạy `scripts/snapshot-upstream.sh` rồi diff `upstream/`.
- kagent#3435 được merge (skills từ git/S3).
- Có authorizer cắm được hoặc phân quyền API theo namespace.
- CI của dòng release test đúng phiên bản Kubernetes mà docs yêu cầu.
