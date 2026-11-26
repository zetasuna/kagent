# Lab 20 — Built-in tools (kagent-tool-server)

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Liệt kê tool mà server thật sự phục vụ, so với danh sách trong docs
- Cho agent chẩn đoán một sự cố giả (pod CrashLoopBackOff)
- Thu hẹp: `enabledTools`, `--read-only`, `rbac.readOnly` — kiểm chứng từng lớp
- Thử built-in tool của runtime: bash, file search, `ask_user`

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-01`, `TL-02`, `TL-03`, `RT-08` · Use case: UC01

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Tool server mặc định bind ClusterRole `*/*/*` (cluster-admin) | `rendered/kagent.default.yaml` | 📄 |
| 2 | `--read-only` bỏ các tool ghi ngay lúc đăng ký | `reference/tools-ecosystem` | 📄 |
| 3 | `rbac.readOnly` đổi sang ClusterRole chỉ get/list/watch | `reference/tools-ecosystem` | 📄 |
| 4 | bash, file search, `ask_user` chỉ tắt được toàn cục | `charts/kagent/values.yaml` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `reference/tools-ecosystem`
- `get-started/your-first-mcp-tool`

## Chuẩn bị
- Lab 12 xong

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
