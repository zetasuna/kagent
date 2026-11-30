# Lab 54 — Sự cố và vận hành

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Diễn tập sự cố: xoá pod worker giữa lượt, drain node, scale-down WorkerPool, kill pod Postgres
- Xoay API key: có restart egress gateway và không
- Chạy 2 replica controller; debug bằng status condition

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `RT-07`, `OP-01`, `OP-02`, `OP-03` · Use case: tất cả

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Xoá pod worker an toàn (drain ≤ 30 phút) | `operations/operational-considerations#graceful-pod-deletion` | 📄 |
| 2 | Scale-down WorkerPool làm kẹt Session | `operations/operational-considerations#workerpool-scale-down` | 📄 |
| 3 | Xoay key phải restart egress gateway | `operations/operational-considerations#rotate-the-model-provider-api-key` | 📄 |
| 4 | Dev DB là điểm hỏng duy nhất dù có nhiều replica controller | `operations/operational-considerations#run-multiple-controller-replicas` | 📄 |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `operations/operational-considerations`
- `operations/debug`

## Chuẩn bị

- Các lab 1x xong; chấp nhận gián đoạn cluster homelab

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
