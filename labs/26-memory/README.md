# Lab 26 — Memory dài hạn

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Bật memory với embedding của Gemini
- Kiểm chứng agent nhớ thông tin qua nhiều Session của cùng user
- Thử `ttlDays`, xoá memory, và memory giữa hai agent

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-12`, `MD-01` · Use case: UC04

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Cần pgvector trong schema `extensions` + `config.database.vectorEnabled=true` | `operations/operational-considerations#use-an-external-postgresql-instance` | 📄 |
| 2 | Vector được cắt về 768 chiều | `agents/agent-memory#choose-an-embedding-model` | 📄 |
| 3 | Memory không chia sẻ giữa agent; chỉ xoá theo cặp agent+user | `agents/agent-memory#known-limitations` | 📄 |
| 4 | Đổi `ttlDays` chỉ áp dụng cho Session mới | `agents/agent-memory#memory-lifetime` | 📄 |
| 5 | Embedding Gemini dùng được (docs không có ví dụ — ❓) | `agents/agent-memory` | ❓ |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `agents/agent-memory`

## Chuẩn bị
- Script đã bật pgvector và `vectorEnabled` (kiểm tra bằng `scripts/kagent-verify.sh`)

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
