# Lab 10 — Cài đặt: Helm và CLI

> Trạng thái: 🔄 phần Helm xong, chưa so sánh `kagent install` · Ngày: 2026-11-26 (chạy lại 2026-11-29) · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini `gemini-3.5-flash-lite`

## Mục tiêu
- Cài bằng `scripts/kagent-setup.sh` (Helm) và ghi lại: thời gian, số thành phần, tài nguyên tiêu thụ khi rảnh
- So sánh với `kagent install` (CLI) — trên cluster kind riêng hoặc theo tài liệu — và `export-to-helm`
- Xác nhận các bẫy đã biết: nhãn `ate.dev/api-access`, PodSecurity, Harness mặc định

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IN-01`, `IN-02`, `IN-03`, `IN-06`, `IN-08`, `AG-02`, `MD-06` · Use case: tất cả

## Nhận định cần kiểm chứng

| # | Nhận định | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Cần Kubernetes ≥ 1.37 (PodCertificateRequest, ClusterTrustBundle) | `setup/installation` | ✅ chạy được trên 1.37.1 (chưa thử bản thấp hơn) |
| 2 | `kagent install` dùng dev DB image `postgres` gốc, không có pgvector | `setup/installation#install-kagent` | 📄 chưa thử CLI |
| 3 | Cài bằng Helm mặc định không tạo Harness (`harnesses.enabled=false`) | `charts/kagent/values.yaml` | ✅ render mặc định không có Harness; bật lên thì có đủ 3 |
| 4 | Thiếu nhãn `ate.dev/api-access=true` thì controller không tới được Substrate API | `setup/installation` | 📄 script luôn gán, chưa tái hiện |
| 5 | PodSecurity `baseline` chặn atelet và worker gVisor | `docs/troubleshooting.md` | ❓ script luôn gán `privileged`, chưa tái hiện |
| 6 | *(phát hiện)* Node phải cho phép **user namespace** — docs không nhắc | log worker, `talosctl` | ✅ Talos mặc định `0` → `GoldenActorCrashed` ([evidence](evidence/2026-11-26-userns-enospc.txt)) |
| 7 | *(phát hiện)* Talos có issuer `https://<ip>:6443` nhưng phải dùng dạng **in-cluster** | `setup/installation` | ✅ chọn sai → `kubectl ate`: `invalid bearer token` ([evidence](evidence/2026-11-26-issuer-va-model.txt)) |
| 8 | kagent-tool-server phục vụ khoảng 126 tool | `reference/tools-ecosystem` | ✅ 126 tool; MCP server của kagent: 27 tool |
| 9 | Docs ghim digest `sandbox-guest` của 1.0.0 | `_assets/versions/sandbox-guest-image.md` | ✅ registry: 1.0.1 = `sha256:16e84a22…` |
| 10 | *(phát hiện)* Gỡ bằng Helm để lại ClusterTrustBundle `*.ate.dev` và `/var/lib/ate` trên node | quan sát | ✅ 4 bundle sót từ lần cài trước; ~480 MB/node |
| 11 | *(phát hiện)* `gemini-2.5-flash` không còn cấp cho project mới | API Gemini | ✅ 404 → dùng `gemini-3.5-flash-lite` (mặc định của chart) |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `setup/installation`
- `operations/export-to-helm`
- `reference/helm`
- `reference/versions`

## Chuẩn bị
- Cluster homelab: 3 node Talos v1.14.6, K8s v1.37.1, containerd 2.3.7; 2 worker ~3 CPU / 3 GB, control-plane bị taint
- StorageClass `local-path`; `.env` có `GEMINI_API_KEY`
- **Bật user namespace trên 2 worker** (đã làm 2026-11-26, người dùng đồng ý):
  `talosctl -n 192.168.1.202,192.168.1.203 patch machineconfig --patch @scripts/talos/userns-patch.yaml --mode=no-reboot`

## Các bước
```bash
source .env
./scripts/kagent-setup.sh                 # cài bằng Helm (tự kiểm tra user namespace, issuer, guest image)
SMOKE=true ./scripts/kagent-verify.sh     # kiểm tra + thử agent thật (2 lượt hỏi, đo suspend/resume)
./scripts/kagent-cleanup.sh -y            # gỡ; PURGE_NODE_DATA=true để xoá cả cache /var/lib/ate
```
Script đã được chạy lặp setup → verify → cleanup và sửa cho tới khi một vòng trọn vẹn đạt mà không phải sửa
(checksum script không đổi trong vòng xác nhận).

## Kết quả
Vòng xác nhận (log đầy đủ trong `evidence/`):

| Bước | Kết quả | Evidence |
|---|---|---|
| cleanup + xoá dữ liệu node | sạch | [xn0](evidence/2026-11-26-xn0-cleanup-purge.log) |
| setup trên cluster trống | EXIT=0, 105 s | [xn1](evidence/2026-11-26-xn1-setup-cluster-trong.log) |
| setup chạy lại | EXIT=0, 54 s, không restart thừa | [xn2](evidence/2026-11-26-xn2-setup-chay-lai.log) |
| verify + smoke test | 91 OK · 0 WARN · 0 FAIL | [xn3](evidence/2026-11-26-xn3-verify-smoke.log) |
| cleanup | sạch (quét độc lập cũng sạch) | [xn4](evidence/2026-11-26-xn4-cleanup.log) |

Chạy lại 2026-11-29 đúng các lệnh ở mục "Các bước", từ bản cài cũ còn sót 2 agent của lab 11 — không phải sửa gì:

| Bước | Kết quả | Evidence |
|---|---|---|
| cleanup (còn agent sót) | sạch, 54 s | [r2-cleanup](evidence/2026-11-29-r2-cleanup.log) |
| setup trên cluster trống | EXIT=0, 97 s | [r2-setup](evidence/2026-11-29-r2-setup-cluster-trong.log) |
| setup chạy lại | EXIT=0, 41 s | [r2-setup-chay-lai](evidence/2026-11-29-r2-setup-chay-lai.log) |
| verify + smoke test | 91 OK · 0 WARN · 0 FAIL | [r2-verify](evidence/2026-11-29-r2-verify-smoke.log) |

Lỗi gặp trong quá trình (đã sửa trong script, chi tiết ở [`docs/troubleshooting.md`](../../docs/troubleshooting.md)):
user namespace bị tắt trên Talos · nhận diện issuer sai · `helm list -a` không còn ở Helm 4 · model Gemini bị
ngừng · ClusterTrustBundle sót · restart controller thừa khi cài mới · `pipefail` + `grep -q` trong verify.

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md) — chỉ cho **cài/gỡ bằng Helm**.

**Ưu điểm**
- Tự động hoá trọn vẹn được: từ cluster trống tới agent trả lời trong khoảng 3 phút; chạy lại an toàn (idempotent)
- Các bước trong docs cài Helm chính xác; status condition và log đủ để lần ra nguyên nhân
- Harness mặc định (chart 1.0.1) giúp tạo Agent ngay sau khi cài

**Nhược điểm / giới hạn**
- Nhiều thành phần: 6 chart, 3 namespace, PostgreSQL, rustfs, khoảng 15 Deployment/DaemonSet
- Yêu cầu node **không được tài liệu hoá** (user namespace) và cần namespace `privileged` + hostPath
- Phân loại issuer dễ sai trên distro không dùng `kubernetes.default.svc`
- Gỡ để lại tài nguyên cấp cluster (ClusterTrustBundle) và dữ liệu trên node
- Docs chậm theo bản vá (digest guest image), CI của tag 1.0.1 test K8s 1.35

**Tradeoff**
- Đổi cô lập mạnh cho từng Session (gVisor) lấy đặc quyền ở cấp node (privileged, hostPath, user namespace)

**Nên dùng khi / Không nên dùng khi**
- Nên: cluster có node pool riêng cho WorkerPool, chấp nhận nới cứng hoá ở các node đó
- Không nên: cluster cứng hoá chặt không được đổi sysctl/PodSecurity; node rất nhỏ (< 3 GB RAM)

**Điểm** (✅ có evidence, chỉ phần cài/gỡ)

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 2 | 2 | 3 | — | — | 3 | — | — | — |

- T1 = 2: thiếu yêu cầu node trong docs, ghim phiên bản cũ, CI không test đúng bản K8s yêu cầu
- T2 = 2: cần namespace privileged + bật user namespace trên node; auth `insecure` và tool server cluster-admin là mặc định
- T3 = 3: cài/gỡ tự động được (~2 phút) nhưng 3 lỗi phải đọc log sâu mới ra nguyên nhân
- T6 = 3: biết đường thì nhanh; lần đầu mất nhiều thời gian dò lỗi node/issuer

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Cài trên cluster trống (6 chart) | `kagent-setup.sh` | 4 | 140 s · 108 s · 105 s · 97 s | 3 node Talos, worker ~3 CPU / 3 GB |
| Chạy lại setup | `kagent-setup.sh` lần 2 | 4 | 60 s · 51 s · 54 s · 41 s | như trên |
| Gỡ cài đặt | `kagent-cleanup.sh -y` | 4 | 55 s · 54 s · 54 s; 120 s khi `PURGE_NODE_DATA` | như trên |
| Agent Ready (dựng golden snapshot) | smoke test | 5 | 9,6 – 20,0 s | Harness `kagent-default` |
| Tạo Session | smoke test | 5 | 96 – 124 ms | |
| Suspend sau một lượt | smoke test (`kubectl ate`) | 3 | 85 ms · 89 ms · 1 174 ms | |
| Restore của Substrate | log `Restore timing breakdown` | 2 | ~0,16 s (sandbox 18 ms, app 20 ms, wakeup 96 ms) | [evidence](evidence/2026-11-26-do-tre.txt) |
| Một lượt hỏi (model qua egress) | smoke test + log egress | 8 | 1,3 – 2,3 s bình thường; 48 s, 54 s, 106 s khi API Gemini treo | gọi thẳng Gemini cũng treo 1/3 lần |
| Cache trên node | `talosctl usage /var/lib/ate` | 1 | ~480 MB trên node chạy worker | |
| Tài nguyên khi rảnh | — | — | chưa đo (cluster không có metrics-server) | |

## Rút ra
- Đã cập nhật: [`docs/troubleshooting.md`](../../docs/troubleshooting.md), [`docs/03-cai-dat.md`](../../docs/03-cai-dat.md),
  [`docs/05-bao-mat.md`](../../docs/05-bao-mat.md), ma trận (IN-01, IN-06, IN-08, IN-09, AG-02, TL-01, MD-06, RT-01),
  [`danh-gia/ket-luan.md`](../../danh-gia/ket-luan.md) (H1, H2, H10, H11, H12)
- Độ trễ đầu–cuối do model/mạng quyết định; suspend/restore của Substrate rất nhanh → lab 30 đo phân phối

## Câu hỏi mở
- So sánh với `kagent install` (CLI, dev DB) và `export-to-helm` — cần cluster kind riêng
- API Gemini treo không đều (cả khi gọi thẳng) — ảnh hưởng UC02 (báo cáo định kỳ); theo dõi ở lab 11, 52
- Đo tài nguyên khi rảnh cần metrics-server

## Dọn dẹp
```bash
./scripts/kagent-cleanup.sh -y                        # giữ cache node cho lần cài sau
PURGE_NODE_DATA=true ./scripts/kagent-cleanup.sh -y   # xoá sạch cả /var/lib/ate
```
