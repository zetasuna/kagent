# Lab 30 — Suspend/resume, checkpoint và fork

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Quan sát Actor suspend sau mỗi lượt và resume khi có tin nhắn
- Đo độ trễ resume (p50/p95) — docs không công bố con số
- Checkpoint một Session rồi fork; xác định trạng thái nào được giữ

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `RT-01`, `RT-02`, `RT-03` · Use case: tất cả

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Actor suspend giữa các lượt, resume khi có tin nhắn | `about/substrate-runtime/suspend-and-resume` | 📄 |
| 2 | Không có số liệu độ trễ chính thức (mục tiêu 100 ms bị gỡ — REVIEW ẩn) | `about/substrate-runtime/suspend-and-resume` | 📄 |
| 3 | Chưa xác nhận resume khôi phục trạng thái thực thi hay chỉ filesystem (REVIEW ẩn) | `about/architecture/agent-substrate` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `about/substrate-runtime/suspend-and-resume`
- `examples/agent-substrate`
- `observability/substrate-telemetry`

## Chuẩn bị
- Lab 12 xong; CLI kagent; MCP client hoặc grpcurl cho checkpoint/fork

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
