# Nhật ký học kagent

> Mới nhất ở trên cùng. Mỗi buổi: đã làm gì · thấy gì · câu hỏi mở · việc tiếp theo.

## 2026-11-29 — chạy lại lab 10, lab 11 và rà tài liệu liên quan
- **Lab 10** (đúng lệnh trong README): cleanup 54 s (còn 2 agent lab 11 sót) → setup 97 s → chạy lại 41 s →
  verify + smoke 91 OK / 0 FAIL. Không phải sửa script.
- **Lab 11**: README chỉ có bảng tóm tắt; trên cluster còn `02-agents.yaml` đã apply mà thiếu `01` → `lab11-flash`
  `ResolvedRefs=False` suốt 2,5 ngày. Đã viết lại "Các bước" thành lệnh chạy được theo thứ tự + "Mong đợi", rồi chạy
  nguyên văn: A–E ra đúng kết quả cũ.
- **Mới thấy:** xoá Session ngay sau một lượt bị từ chối kể cả `--force` (`active checkpoint or idle lifecycle
  operation`) → thêm hàm `del` thử lại; Agent thiếu ModelConfig **tự hồi phục** ~5 s sau khi ModelConfig được tạo;
  `gemini-3.8-flash` vẫn 503 lúc đầu.
- **Upstream:** kagent mới nhất vẫn v1.0.1; PR #3752, #3435 vẫn mở → kết luận cũ còn đúng.
- **Tài liệu đã sửa:** docs/03 (bước 0, số đo, mục verify/cleanup), docs/05 (credential, egress, Actor JWT),
  troubleshooting (+4 mục), ma trận SE-01, UC02, template lab, README.
- **Hiện trạng cluster:** kagent 1.0.1 đang cài (sạch, chỉ còn `default-model-config`).

## 2026-11-26 (buổi 4) — lab 11: ModelConfig và ModelProviderConfig
- **Đã làm:** cài lại (86 s, không phải sửa script), 5 thí nghiệm A–E, ghi lab 11 + evidence, dọn tài nguyên.
- **Thấy gì:**
  - Credential injection đúng như docs: Actor chỉ có placeholder `kagent-credential-injected`, egress policy giữ
    tham chiếu `ate-secret://…`; agent tự in env bằng bash cũng không thấy key.
  - **ModelProviderConfig chưa chạy ở 1.0.1** (status `null`; PR #3752 đang mở: "can't be used today").
  - Tên model sai không bị phát hiện tới khi gọi; lỗi 503 của provider không được retry.
  - Gemini qua endpoint tương thích OpenAI chạy trên harness `kagent`; codex vẫn không dùng được (thiếu `/responses`).
- **Câu hỏi mở:** golden snapshot dùng chung giữa agent? agentgateway dịch Responses API? xung đột credential khi memory dùng Gemini?
- **Tiếp theo:** lab 12 (agent đầu tiên).

## 2026-11-26 (buổi 3) — chạy thật setup → verify → cleanup đến khi chuẩn
- **Đã làm:** lặp cài/kiểm tra/gỡ trên homelab, sửa 3 script sau mỗi vòng; vòng xác nhận cuối không phải sửa
  (checksum script không đổi): cài 105 s, chạy lại 54 s, verify + smoke 91 OK / 0 FAIL, gỡ 54 s, quét sót sạch.
- **Lỗi thật đã gặp và sửa:**
  - Node Talos `user.max_user_namespaces=0` → golden actor crash (`no space left on device`). **Đã patch 2 worker**
    (`scripts/talos/userns-patch.yaml`, 11255, không reboot) sau khi hỏi ý kiến. Docs kagent không nhắc.
  - Issuer Talos `https://192.168.1.201:6443` bị xếp nhầm "external" → `kubectl ate`: invalid bearer token.
  - `gemini-2.5-flash` hết cấp cho project mới → mặc định `gemini-3.5-flash-lite`.
  - Helm 4 bỏ `helm list -a`; `pipefail` + `grep -q` làm verify bỏ sót; restart controller thừa khi cài mới.
  - 4 ClusterTrustBundle `*.ate.dev` sót từ lần cài trước; ~480 MB `/var/lib/ate` còn trên node sau khi gỡ.
- **Script mới có:** preflight user namespace, nhận diện issuer bằng TLS công khai, smoke test (`SMOKE=true`),
  chẩn đoán GoldenActorCrashed, `kubectl ate` kiểm tra xác thực, `PURGE_NODE_DATA`, không tải lại CLI/kubectl-ate.
- **Thấy gì:** restore của Substrate ~0,16 s; độ trễ mỗi lượt do API Gemini quyết định (đôi khi treo 50–100 s,
  gọi thẳng cũng treo 1/3 lần).
- **Hiện trạng cluster:** đã gỡ sạch (giữ cache `/var/lib/ate`); user namespace vẫn BẬT trên 2 worker.
- **Tiếp theo:** `./scripts/kagent-setup.sh` rồi làm lab 11, 12.

## 2026-11-26 (buổi 2) — tái cấu trúc theo mục tiêu "khám phá toàn bộ + đánh giá"
- **Đã làm:**
  - `scripts/snapshot-upstream.sh` → `upstream/1.0.1/` (CRD, values, rendered, release notes, mục lục 149 trang docs @ website `54d3eb31`).
  - `danh-gia/`: tiêu chí (mức bằng chứng, 9 tiêu chí 1–5), ma trận 93 tính năng, 6 use case, khung so sánh, kết luận.
  - `docs/` đánh số lại 00–06; `labs/` 30 lab theo nhóm 1x–5x, template mới có mục Đánh giá + `manifests/` `evidence/`.
  - Script: lên kagent/Substrate **1.0.1**, values tách ra `scripts/values/`, bật Harness mặc định, pgvector + `vectorEnabled`,
    `guestImage` tự tra digest đúng release, `grpcReflection`, Gemini qua `providers.default`, cài CLI mặc định; verify kiểm tra thêm.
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
