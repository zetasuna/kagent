# Lab 50 — Xác thực và danh tính

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Chế độ `insecure`: giả danh bằng `X-User-Id`
- `trusted-proxy` + oauth2-proxy: gọi thẳng cổng 8083 với token giả
- Xác nhận authorizer cho phép mọi thao tác; quan sát Actor JWT ở runtime plane

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `SC-01`, `SC-02`, `SC-03`, `SC-04`, `SC-05`, `SC-06`, `TL-02` · Use case: UC01, UC05

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | `insecure`: thiếu header thì chạy như `admin@kagent.dev` | `about/substrate-runtime/identity` | 📄 |
| 2 | `trusted-proxy` không verify token | `about/substrate-runtime/identity` | 📄 |
| 3 | Ghi AgentTemplate/Harness qua API không qua Kubernetes RBAC | `operations/multiple-namespaces#namespace-isolation` | 📄 |
| 4 | Actor JWT sống 5 phút, audience `kagent-runtime` | `about/architecture/kagent#two-authorization-planes` | 📄 |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `about/substrate-runtime/identity`
- `about/architecture/kagent`
- `operations/multiple-namespaces`
- `ui/reverse-proxy`

## Chuẩn bị

- Lab 12 xong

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
