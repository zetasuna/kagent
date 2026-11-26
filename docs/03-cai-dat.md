# 03 — Cài đặt

> Trạng thái: ⬜ dàn ý · Giải thích [`scripts/kagent-setup.sh`](../scripts/kagent-setup.sh), bám theo
> `setup/installation#install-with-helm`. Lab: 10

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
1. Namespace và nhãn (`ate.dev/api-access=true`, PodSecurity)
   - 1b. Kiểm tra `user.max_user_namespaces` trên mọi node lập lịch được (pod busybox tạm); bằng 0 thì dừng
2. PostgreSQL test (+ extension `vector` trong schema `extensions`)
3. CRD (`kagent-crds`, `substrate-crds`)
4. Chứng chỉ và định danh (`kubectl ate`, CA pool, JWT pool, issuer)
5. `setup.sql` của kagent và Substrate + Secret kết nối
6. Agent Substrate (atelet, substrate, rustfs)
7. kagent (Helm, values trong [`scripts/values/kagent.yaml`](../scripts/values/kagent.yaml)) + Secret API key
8. kagent CLI + `kubectl-ate` vào `~/bin` (kiểm tra sha256; đúng phiên bản thì không tải lại)

Số đo thực tế trên homelab (cài ~105 s, chạy lại ~54 s, gỡ ~54 s, agent Ready ~10–19 s): [lab 10](../labs/10-cai-dat-helm-vs-cli/README.md#kết-quả).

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
- PodSecurity `baseline` chặn atelet / worker gVisor → cần `privileged` (❓ docs không nhắc)
- Thiếu nhãn `ate.dev/api-access=true` → controller lỗi `context deadline exceeded`
- Gỡ để lại ClusterTrustBundle `*.ate.dev` và `/var/lib/ate` trên node (✅ lab 10) — cleanup đã xử lý
- Guest image phải đúng release: docs ghim digest của 1.0.0, release là 1.0.1
- Không nâng Substrate tách khỏi kagent (`reference/versions`)
- Gỡ chart `substrate` 1.0.1 vẫn giữ PVC `rustfs-data`

## Kiểm tra sau cài
- [`scripts/kagent-verify.sh`](../scripts/kagent-verify.sh) kiểm tra những gì

## Gỡ cài đặt
- [`scripts/kagent-cleanup.sh`](../scripts/kagent-cleanup.sh): thứ tự gỡ, vì sao, xử lý finalizer, PVC giữ lại
