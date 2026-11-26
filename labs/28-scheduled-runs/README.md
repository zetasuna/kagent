# Lab 28 — Scheduled runs

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Tạo schedule bằng UI và gRPC; xem lịch sử execution
- Tắt controller qua một mốc giờ; kill Actor giữa execution
- Kiểm tra ownership khi auth `insecure`

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-14`, `IF-06` · Use case: UC02

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Lỡ giờ quá 30 giây thì bỏ qua, không chạy bù | `agents/scheduled-runs#execution-behavior` | 📄 |
| 2 | Prompt chỉ gửi một lần, không retry | `agents/scheduled-runs#execution-behavior` | 📄 |
| 3 | Execution có thể kẹt RUNNING quá deadline khi Actor crash (REVIEW ẩn) | `agents/scheduled-runs` | 📄 |
| 4 | Với `insecure`, ai cũng giả được người tạo schedule | `agents/scheduled-runs#schedule-ownership` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `agents/scheduled-runs`

## Chuẩn bị
- `config.server.grpcReflection=true` (script đã bật), `grpcurl`

## Các bước
1. ...

## Kết quả
- Quan sát thực tế; lưu output/log/ảnh vào `evidence/` và trỏ tới đây

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
-

**Nhược điểm / giới hạn**
-

**Tradeoff**
-

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|

## Rút ra
- Cập nhật `docs/` nào, dòng nào trong ma trận, use case nào

## Câu hỏi mở
-

## Dọn dẹp
```bash
kubectl delete -f manifests/
```
