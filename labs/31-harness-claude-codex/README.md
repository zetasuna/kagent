# Lab 31 — Harness Claude và Codex

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `claude`, `codex` · Model: Anthropic / OpenAI (nếu có key)

## Mục tiêu
- Nếu có key: chạy `claude-default` và `codex-default`, so sánh với harness `kagent`
- Nếu chỉ có Gemini: xác nhận `Compatible=False` và ghi lại các ràng buộc

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `RT-09`, `RT-10`, `AG-08`, `MD-03` · Use case: UC03

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | ModelConfig Gemini trên `claude`/`codex` → `Compatible=False`, reason `UnsupportedConfiguration` | `setup/model-providers/about-model-providers#provider-support-by-harness` | 📄 |
| 2 | `claude` bỏ qua chọn tool một phần, cảnh báo trong `status.warnings` | `agents/agent-harness#tool-and-skill-support` | 📄 |
| 3 | `codex` chỉ nhận RemoteMCPServer `STREAMABLE_HTTP` | `agents/agent-harness#tool-and-skill-support` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `agents/agent-harness`
- `setup/model-providers/about-model-providers`

## Chuẩn bị
- Harness `claude-default`, `codex-default` (script bật `harnesses.enabled`)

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
