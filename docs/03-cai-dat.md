# 03 — Cài đặt

> Trạng thái: 🔄 đang viết (phần Helm đã kiểm chứng ở lab 10, 2026-11-26 và 2026-11-29) · Giải thích
> [`scripts/kagent-setup.sh`](../scripts/kagent-setup.sh), bám theo `setup/installation#install-with-helm`. Lab: 10

## Yêu cầu
- Kubernetes ≥ 1.37 (API PodCertificateRequest, ClusterTrustBundle) — lưu ý CI của tag v1.0.1 test K8s 1.35
- StorageClass (Postgres và rustfs cần PVC)
- **Node worker cho phép user namespace** (`user.max_user_namespaces` > 0) — gVisor cần; docs **không nhắc**
  (✅ lab 10). Talos mặc định = 0 → áp [`scripts/talos/userns-patch.yaml`](../scripts/talos/userns-patch.yaml).
  Script kiểm tra trên mọi node trước khi cài.
- `kubectl`, `helm` (3 hoặc 4), `jq`, `openssl`, `curl`; `talosctl` nếu cluster là Talos

## Hai cách cài (📄 `setup/installation`)

| | `kagent install` (CLI) | Helm (script của repo) |
|---|---|---|
| Database | dev DB `kagent-postgresql`, image `postgres` gốc, **không pgvector**, xác thực bằng Pod Certificate | Postgres tự dựng `pgvector/pgvector:pg16`, mật khẩu, có pgvector |
| Harness mặc định | bật | phải đặt `harnesses.enabled=true` (chart ≥ 1.0.1) |
| gRPC reflection | bật | tắt mặc định — script bật |
| Sandbox guest image | — | script tự tra digest đúng release |
| Chuyển đổi | `operations/export-to-helm` | — |

## Các bước của script
0. Kiểm tra điều kiện: công cụ, kết nối cluster, API key của `PROVIDER`, StorageClass, API PodCertificateRequest/ClusterTrustBundle
1. Namespace và nhãn (`ate.dev/api-access=true`, PodSecurity)
   - 1b. Kiểm tra `user.max_user_namespaces` trên mọi node lập lịch được (pod busybox tạm); bằng 0 thì dừng
2. PostgreSQL test (+ extension `vector` trong schema `extensions`)
3. CRD (`kagent-crds`, `substrate-crds`)
4. Chứng chỉ và định danh (`kubectl ate`, CA pool, JWT pool, issuer)
5. `setup.sql` của kagent và Substrate + Secret kết nối
6. Agent Substrate (atelet, substrate, rustfs)
7. kagent (Helm, values trong [`scripts/values/kagent.yaml`](../scripts/values/kagent.yaml)) + Secret API key
8. kagent CLI + `kubectl-ate` vào `~/bin` (kiểm tra sha256; đúng phiên bản thì không tải lại)

Số đo thực tế trên homelab (✅ 4 lần): cài trên cluster trống 97–140 s, chạy lại 41–60 s, gỡ ~54 s,
agent Ready 10–20 s — chi tiết ở [lab 10](../labs/10-cai-dat-helm-vs-cli/README.md#kết-quả).

## Values được bật và lý do

| Value | Vì sao | Tính năng |
|---|---|---|
| `harnesses.enabled=true` | Có Harness sẵn để tạo Agent ngay | AG-02 |
| `config.database.vectorEnabled=true` | Memory dài hạn | TL-12 |
| `config.sandboxes.guestImage` | Thiếu thì SandboxTemplate không Ready | SB-02 |
| `config.server.grpcReflection=true` | Dùng grpcurl cho scheduled runs, Sandbox API | IF-06 |
| `providers.default=gemini` | ModelConfig mặc định trỏ Gemini | MD-06 |

## Các "bẫy"
- **Node tắt user namespace** (Talos) → mọi Agent kẹt `GoldenActorCrashed` (✅ lab 10, xem troubleshooting)
- **Issuer JWT in-cluster và external**: Talos có issuer `https://<ip>:6443` nhưng phải dùng dạng in-cluster;
  chọn sai thì `kubectl ate` bị `invalid bearer token` (✅ lab 10). Script tự nhận diện bằng cách thử TLS công khai
- **Model Gemini bị ngừng**: `gemini-2.5-flash` trả 404 với project mới (✅ lab 10) → mặc định `gemini-3.5-flash-lite`
- PodSecurity `baseline` chặn atelet / worker gVisor → cần `privileged` (❓ docs không nhắc; script luôn gán nên chưa tái hiện)
- Thiếu nhãn `ate.dev/api-access=true` → controller lỗi `context deadline exceeded` (📄; script luôn gán)
- Gỡ để lại ClusterTrustBundle `*.ate.dev` và `/var/lib/ate` trên node (✅ lab 10) — cleanup đã xử lý
- Guest image phải đúng release: docs ghim digest của 1.0.0, release là 1.0.1 (✅ registry)
- Không nâng Substrate tách khỏi kagent (📄 `reference/versions`)
- `helm uninstall substrate` (1.0.1) giữ PVC `rustfs-data` (📄 chart); cleanup xoá cả namespace nên PVC đi theo (✅)
- Log controller có `connection refused` tới `kagent-api`/`kagent-tool-server` trong ~15 s đầu: bình thường, controller
  reconcile trước khi chính nó và `kagent-tools` mở cổng (✅ 2026-11-26) — verify chỉ xét log sau khi controller Ready

## Kiểm tra sau cài — [`scripts/kagent-verify.sh`](../scripts/kagent-verify.sh)
Chỉ đọc (trừ khi `SMOKE=true`). Chờ tối đa `WAIT_SECONDS` (180 s) cho pod ổn định rồi kiểm tra 16 nhóm:
cluster và API certificates · namespace + PodSecurity · 6 Helm release đúng phiên bản · 11 CRD · Secret/ConfigMap ·
Deployment/DaemonSet · WorkerPool · Pod · Postgres (role, schema, pgvector, đăng nhập bằng từng Secret) · cấu hình
controller (guest image, vectorEnabled, grpcReflection; `[INFO]` về auth/share/tool server) · log controller **sau khi
Ready** · Warning event còn hiệu lực · ModelConfig/Harness/MCP server/Agent · UI qua port-forward · kagent CLI ·
`kubectl ate` (xác thực token ServiceAccount với Substrate API).
`SMOKE=true` thêm mục 17: tạo agent tạm, hỏi 2 lượt qua model, đo suspend/resume, rồi xoá (✅ 91 OK / 0 FAIL).
Mã thoát: 0 = không FAIL, 1 = có FAIL, 2 = thiếu công cụ/không tới được cluster.

## Gỡ cài đặt — [`scripts/kagent-cleanup.sh`](../scripts/kagent-cleanup.sh)
Thứ tự: Helm `kagent`, `kagent-crds` → Postgres test + Secret → CRD kagent (gỡ finalizer nếu kẹt) → namespace `kagent`
→ CR của Substrate (khi controller còn chạy) → Helm Substrate → namespace `ate-system`, `podcertificate-controller-system`
→ CRD Substrate → ClusterRole/Binding sót → ClusterTrustBundle `*.ate.dev` → kiểm tra còn sót.
Tuỳ chọn: `KEEP_SUBSTRATE`, `KEEP_NAMESPACE`, `KEEP_CRDS`, `REMOVE_CLI` (xoá `kagent` + `~/bin/kubectl-ate`),
`PURGE_NODE_DATA` (xoá `/var/lib/ate` trên node, ~480 MB). **Không** hoàn tác patch user namespace của Talos.
Đã thử trên cluster trống, trên bản cài đầy đủ và khi còn agent do người dùng tạo (✅ lab 10).
