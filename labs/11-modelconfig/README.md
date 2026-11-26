# Lab 11 — ModelConfig và ModelProviderConfig

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Cấu hình Gemini qua `providers.default` của chart và qua ModelConfig viết tay
- Xác nhận API key không nằm trong Actor (credential injection ở egress gateway)
- Thử ModelProviderConfig tự khám phá model qua endpoint tương thích OpenAI của Gemini
- Quan sát lỗi khi ModelConfig không hợp harness

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `MD-01`, `MD-02`, `MD-03`, `MD-04`, `MD-05`, `MD-06`, `MD-07`, `AG-08` · Use case: UC01, UC04

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Gemini chỉ chạy trên harness `kagent` và `byo` | `agents/agent-harness#model-provider-support` | 📄 |
| 2 | API key do gateway chèn vào header, Actor không giữ key | `setup/model-providers/about-model-providers#credential-injection` | 📄 |
| 3 | ModelProviderConfig ở v1alpha3 chỉ nhận type `OpenAI` | `operations/upgrade-from-0x` | 📄 |
| 4 | `tokenPassthrough` bị cấm với provider Gemini (CEL) | `crds/kagent/ModelConfig.yaml` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `setup/model-providers/about-model-providers`
- `setup/model-providers/gemini`
- `setup/model-providers/byo-openai`
- `setup/model-providers/xai`

## Chuẩn bị
- Lab 10 xong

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
