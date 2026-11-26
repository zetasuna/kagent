# Kết luận — kagent 1.0.1

> Trạng thái: ⬜ chưa kết luận. File này viết **sau cùng**, tổng hợp từ ma trận và use case. Hiện chỉ có
> giả thuyết ban đầu từ tài liệu (📄) để các lab kiểm chứng.

## 1. Tóm tắt điều hành

*(viết sau khi hoàn thành phần lớn lab — 5–10 dòng: nên dùng kagent cho việc gì, không nên cho việc gì,
điều kiện đi kèm)*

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
| [UC03 Coding agent trong sandbox](use-cases/uc03-coding-agent-sandbox.md) | 🟡 | ⬜ | Cô lập tốt nhưng tài nguyên sandbox là cấu hình toàn cục |
| [UC04 Hỏi đáp tài liệu nội bộ](use-cases/uc04-hoi-dap-tai-lieu-noi-bo.md) | 🟡 | ⬜ | Truy hồi phải qua MCP server riêng; memory không phải kho tài liệu |
| [UC05 Nền tảng nhiều team](use-cases/uc05-nen-tang-nhieu-team.md) | 🔴 | ⬜ | Lớp API không phân quyền (authorizer OSS cho phép mọi thao tác) |
| [UC06 BYO từ framework khác](use-cases/uc06-byo-tu-framework-khac.md) | 🟡 | ⬜ | Phải tự viết server A2A gRPC; adapter có sẵn không đạt |

## 4. Giả thuyết ban đầu (📄 → cần lab)

| # | Giả thuyết | Nguồn | Lab | Kết quả |
|---|---|---|:---:|:---:|
| H1 | Mô hình Actor suspend/resume cho mật độ cao, cô lập mạnh; đổi lại cài đặt nặng | `about/substrate-runtime/suspend-and-resume`, `setup/installation` | 10, 30 | 🔄 cài: ✅ 6 chart, 3 namespace, ~2 phút trên homelab — nặng nhưng tự động hoá được |
| H2 | Không có số liệu độ trễ resume chính thức — độ trễ thực tế là ẩn số lớn nhất về hiệu năng | REVIEW ẩn trong `about/substrate-runtime/suspend-and-resume` | 30 | 🔄 smoke test (n nhỏ): suspend ~0,1 s; lượt sau resume ~1,6 s (ấm) nhưng 48 s ở lần đầu sau khi xoá cache node — cần lab 30 đo phân phối |
| H3 | Mặc định không an toàn cho môi trường chung: auth `insecure`, authorizer cho phép mọi thao tác | `about/substrate-runtime/identity`, `operations/multiple-namespaces` | 50 | ⬜ |
| H4 | kagent-tools mặc định là cluster-admin, có `shell` | `rendered/kagent.default.yaml` | 20 | ⬜ |
| H5 | Gemini chỉ dùng được trên harness `kagent`/`byo` | `agents/agent-harness#model-provider-support` | 11, 31 | ✅ lab 11: codex/claude báo `UnsupportedConfiguration`; đi qua endpoint tương thích OpenAI cũng không cứu được codex (Gemini không có Responses API) |
| H6 | Sửa cấu hình không ảnh hưởng Session đang chạy (revision bất biến) | `operations/debug` | 13 | ⬜ |
| H7 | Skills chỉ chạy với nguồn OCI ở 1.0.1 | `_assets/snippets/artifact-sources.md`, kagent#3435 | 23 | ⬜ |
| H8 | Scheduled run có thể kẹt RUNNING khi Actor crash | REVIEW ẩn trong `agents/scheduled-runs` | 28 | ⬜ |
| H9 | Rủi ro độ trưởng thành: API alpha, CI 1.0.x test K8s 1.35 trong khi docs yêu cầu 1.37 | `reference/versions`, Makefile tag v1.0.1 | 10 | ⬜ |
| H10 | Docs site chưa theo kịp bản vá (vẫn ghim digest 1.0.0) | `_assets/versions/*`, ghcr.io | 33 | ✅ registry: `sandbox-guest:1.0.1` = `sha256:16e84a22…` ≠ digest trong docs |
| H11 | Yêu cầu của node chưa được tài liệu hoá: gVisor cần user namespace; Talos (KSPP) tắt mặc định → agent không bao giờ Ready | log worker, `talosctl read /proc/sys/user/max_user_namespaces` | 10 | ✅ tái hiện và sửa trên homelab 2026-11-26 |
| H12 | Phân loại issuer (in-cluster/external) dễ chọn sai trên distro không dùng `kubernetes.default.svc` | `setup/installation` | 10 | ✅ Talos: issuer `https://<ip>:6443` cần dạng in-cluster; sai → `invalid bearer token` |
| H13 | Có tính năng được phát hành ở mức API nhưng chưa có phần xử lý | CRD `ModelProviderConfig`, PR #3752 | 11 | ✅ ModelProviderConfig: object được nhận, `status` mãi `null` |
| H14 | Credential của model không bao giờ vào Actor | `setup/model-providers/about-model-providers#credential-injection` | 11 | ✅ Actor chỉ thấy placeholder, kể cả khi agent tự in env bằng bash |

## 5. Khi nào đánh giá lại

- kagent ra minor mới (1.1): chạy `scripts/snapshot-upstream.sh` rồi diff `upstream/`.
- kagent#3435 được merge (skills từ git/S3).
- Có authorizer cắm được hoặc phân quyền API theo namespace.
- CI của dòng release test đúng phiên bản Kubernetes mà docs yêu cầu.
