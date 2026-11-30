# Lab 43 — kagent MCP server

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Kết nối Claude Code / Cursor / curl tới MCP server `kagent-api`
- Gọi agent, checkpoint, fork từ MCP client
- Dùng sandbox tools từ MCP client

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IF-07`, `TL-07`, `SB-06`, `RT-03` · Use case: UC03

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Sandbox tools qua MCP giới hạn 1 MiB mỗi lần | `sandboxes/mcp-clients#limits` | 📄 |
| 2 | HITL hiện ra dưới dạng elicitation với MCP client hỗ trợ tasks | `agents/human-in-the-loop#client-support` | 📄 |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `examples/agents-via-mcp`
- `sandboxes/mcp-clients`

## Chuẩn bị

- Một MCP client (Claude Code, Cursor hoặc curl)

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
