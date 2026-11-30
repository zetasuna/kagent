# Lab NN — Tên lab

> Trạng thái: ⬜ chưa làm · Ngày: YYYY-MM-DD · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Câu hỏi cụ thể mà lab phải trả lời được

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `XX-01`, `XX-02`

## Nhận định cần kiểm chứng

Lấy từ ma trận/use case. Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌.

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | | `docs/...` | 📄 |

## Tài liệu tham khảo

- Đường dẫn trong `upstream/1.0.1/docs/` (link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md))

## Chuẩn bị

- Điều kiện trước (đã cài kagent bằng `scripts/kagent-setup.sh`, `kagent-verify.sh` ra `FAIL: 0`, values cần bật...)
- Chỉ dùng Gemini; bước nào cần provider khác thì ghi ⏭️ và lý do
- Terminal 1 (cần cho grpcurl; CLI `kagent` tự mở port-forward tạm nếu thiếu, nhưng chậm hơn): `kubectl -n kagent port-forward svc/kagent-controller 8083:8083`

## Các bước

Mỗi bước: **lệnh copy-paste chạy được**, đúng thứ tự phụ thuộc (ghi rõ bước nào cần tài nguyên của bước trước), và **Mong đợi** ngay sau đó (output hoặc condition cụ thể). Chạy thử nguyên văn trước khi ghi kết quả: `./scripts/lab-check.py NN --luu vong1` (trích mọi khối ```bash, chạy trong `zsh -i` như khi dán; log vào `evidence/`).

### A — ...

```bash
kubectl apply -f labs/NN-ten-lab/manifests/01-....yaml
```

Mong đợi: ...

## Kết quả

- Quan sát thực tế; lưu output/log/ảnh vào `evidence/` và trỏ tới đây

## Lỗi gặp khi chạy và cách sửa

Mọi lỗi gặp khi làm theo README, kể cả lỗi của người chạy. Loại: **hướng dẫn** · **script** · **sản phẩm** · **môi trường** · **người chạy**.

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| | | | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm** -

**Nhược điểm / giới hạn** -

**Tradeoff**

- Được gì, mất gì, so với cách làm khác

**Nên dùng khi / Không nên dùng khi** -

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|

## Rút ra

- Điều học được → cập nhật `docs/` nào, dòng nào trong ma trận, use case nào

## Câu hỏi mở

-

## Dọn dẹp

```bash
kubectl delete -f manifests/
```
