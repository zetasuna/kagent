# Lab 52 — Observability

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Dựng stack OTel nhẹ (Jaeger + Prometheus)
- Trace đầu–cuối một lượt chat có tool call; metrics; telemetry Substrate
- Bật audit prompt; tách token usage theo agent/namespace

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `OB-01`, `OB-02`, `OB-03`, `OB-04`, `OB-05`, `SC-07` · Use case: UC01, UC05

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Có trace cả khi Actor đã suspend | `observability/tracing` | 📄 |
| 2 | Substrate ghi bản ghi suspend/resume và usage của Actor | `observability/substrate-telemetry` | 📄 |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `observability/lightweight-otel-stack`
- `observability/tracing`
- `observability/metrics`
- `observability/substrate-telemetry`
- `observability/audit-prompts`

## Chuẩn bị

- Đủ tài nguyên cho Jaeger + Prometheus + OTel collector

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
