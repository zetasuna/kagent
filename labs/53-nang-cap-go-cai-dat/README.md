# Lab 53 — Nâng cấp và gỡ cài đặt

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Cài 1.0.0 rồi nâng lên 1.0.1 đúng thứ tự: CRD → Substrate → kagent
- Xem trạng thái migration (`kagent db migrate status`)
- Gỡ sạch; xác nhận PVC `rustfs-data` bị giữ lại

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IN-04`, `IN-06`, `IN-07`, `OP-05` · Use case: tất cả

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Không nâng Substrate tách khỏi kagent (checkpoint hỏng âm thầm) | `reference/versions` | 📄 |
| 2 | Chart `substrate` 1.0.1 giữ PVC `rustfs-data` khi `helm uninstall` — **1.0.0 (bản đi cặp kagent 1.0.1) thì xoá** | render chart 1.0.0 và 1.0.1 (lab 10) | 📄 |
| 3 | Migration append-only từ 1.0 | `reference/versions` | 📄 |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `operations/upgrade`
- `operations/uninstall`
- `reference/versions`

## Chuẩn bị

- `KAGENT_VERSION=1.0.0 SUBSTRATE_VERSION=1.0.0 ./scripts/kagent-setup.sh` để có bản cũ

## Các bước

1. ...

## Kết quả

- Quan sát thực tế; lưu output/log/ảnh vào `evidence/` và trỏ tới đây

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm** -

**Nhược điểm / giới hạn** -

**Tradeoff** -

**Nên dùng khi / Không nên dùng khi** -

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
