# Lab 22 — Subagent và gọi agent khác

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Dựng agent tiếp nhận + các agent chuyên môn bằng `subAgent`
- Quan sát cách chuyển lượt (hand-off) giữa các agent
- Thử lồng 2 cấp; so sánh với gọi agent qua `invoke_agent`

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-06`, `TL-07` · Use case: UC01

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Subagent chỉ lồng 1 cấp, cả cây chạy trong một Actor | `about/core-concepts#subagent-tools` | 📄 |
| 2 | Subagent nhận luôn cuộc hội thoại, không trả kết quả về agent cha | `examples/agent-delegation` | 📄 |
| 3 | `invoke_agent` của kagent MCP server gọi agent khác như một client | `examples/agents-via-mcp` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `examples/agent-delegation`
- `skills-and-mcp/about-tools`
- `about/core-concepts`

## Chuẩn bị
- Lab 12 xong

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
