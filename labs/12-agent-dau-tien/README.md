# Lab 12 — Agent đầu tiên

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Tạo Harness + AgentTemplate + Agent bằng YAML và bằng UI
- Đọc 4 điều kiện status và hiểu mỗi điều kiện kiểm tra gì
- Đo thời gian từ `kubectl apply` tới `Ready` và tới câu trả lời đầu tiên

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `AG-01`, `AG-02`, `AG-03`, `AG-04`, `AG-07`, `AG-08`, `RT-08` · Use case: tất cả

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Agent có các điều kiện Accepted, ResolvedRefs, Compatible, Ready | `operations/debug#read-the-readiness-conditions` | 📄 |
| 2 | `harnessRef` chỉ trỏ tới Harness cùng namespace | `charts/kagent/values.yaml` (`harnesses`) | 📄 |
| 3 | Mỗi runtime mặc định được 1 CPU / 1 GiB | `charts/kagent/values.yaml` (`config.runtimeDefaults`) | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `get-started/your-first-agent`
- `agents/declarative-agents`
- `agents/agent-harness`
- `about/core-concepts`

## Chuẩn bị
- Lab 10, 11 xong; Harness `kagent-default` Ready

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
