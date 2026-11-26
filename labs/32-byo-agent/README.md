# Lab 32 — Bring your own agent (BYO)

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `byo` · Model: Gemini

## Mục tiêu
- Chạy ví dụ `examples/a2a-byo` (helper Go)
- Bọc một agent Python nhỏ bằng server A2A gRPC tự viết
- Thử adapter `kagent-langgraph`: xác nhận không đạt contract

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `RT-11`, `IF-05` · Use case: UC06

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | A2A gRPC cố định tại `127.0.0.1:80` | `agents/bring-your-own-agent#known-limitations` | 📄 |
| 2 | Adapter LangGraph/CrewAI/OpenAI không đạt contract | `agents/bring-your-own-agent#known-limitations` | 📄 |
| 3 | Helper Python không đọc skills; BYO không có memory | `agents/bring-your-own-agent#known-limitations` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `agents/bring-your-own-agent`
- `examples/a2a-byo`

## Chuẩn bị
- Registry OCI, docker/podman, Go toolchain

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
