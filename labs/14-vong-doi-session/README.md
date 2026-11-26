# Lab 14 — Vòng đời Session

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Tạo, đổi tên, liệt kê, xoá Session bằng CLI và UI
- Quan sát Session nhàn rỗi bị dọn sau `idleTtl`
- Chia sẻ Session: có `ttl` và không có `ttl`; thu hồi share

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `SE-01`, `SE-02`, `SE-03`, `AG-06` · Use case: UC04

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Session nhàn rỗi bị xoá sau `idleTtl` (mặc định 7 ngày), quét mỗi phút | `operations/operational-considerations#expire-idle-sessions` | 📄 |
| 2 | `shareMaxTtl` mặc định `0s` → share không hết hạn nếu client không đặt `ttl` | `agents/share-a-session` | 📄 |
| 3 | Share là token read-only, không phải quyền cấp cho một user | `agents/share-a-session` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `agents/share-a-session`
- `operations/operational-considerations`
- `reference/cli/kagent-agent-session-create`

## Chuẩn bị
- Lab 12 xong
- Tạm đặt `config.sessions.idleTtl` ngắn (vd `600s`) để kịp quan sát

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
