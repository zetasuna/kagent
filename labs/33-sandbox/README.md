# Lab 33 — Sandbox

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Tạo SandboxTemplate (guest image đúng 1.0.1); dùng CLI: create, exec, upload/download, process, suspend/resume
- Cho agent dùng sandbox tools để chạy code; xem ai sở hữu Sandbox
- Kiểm tra giới hạn tài nguyên và thời gian sống

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `SB-01`, `SB-02`, `SB-03`, `SB-04` · Use case: UC03

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Thiếu `config.sandboxes.guestImage` thì SandboxTemplate không bao giờ Ready | `_assets/snippets/sandbox-config-step.md` | 📄 |
| 2 | 1 CPU / 1 GiB / TTL 1 giờ / tối đa 24 giờ — toàn cục | `sandboxes/about#interfaces-and-limits` | 📄 |
| 3 | CLI chuyển file ≤ 64 MiB | `sandboxes/about#interfaces-and-limits` | 📄 |
| 4 | Docs ghim guest image của 1.0.0 trong khi release là 1.0.1 | `_assets/versions/sandbox-guest-image.md` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `sandboxes/about`
- `sandboxes/templates`
- `sandboxes/cli`
- `sandboxes/agent-sandbox-tools`

## Chuẩn bị
- Script đã đặt `guestImage` theo digest của release (kiểm tra bằng verify)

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
