# 00 — Tổng quan kagent

> Trạng thái: ⬜ dàn ý · Phiên bản: kagent 1.0.1 · Mọi nhận định gắn mức bằng chứng ✅/📄/❓
> theo [`danh-gia/tieu-chi.md`](../danh-gia/tieu-chi.md)

## kagent là gì
- Định nghĩa ngắn gọn — nguồn: `about/what-is-kagent`
- Ai phát triển, tình trạng dự án, giấy phép — nguồn: `reference/community`, repo GitHub

## Giải quyết vấn đề gì
- Vì sao chạy AI agent trên Kubernetes — `about/what-is-kagent#benefits`
- Các tình huống cụ thể và đánh giá: [`danh-gia/use-cases/`](../danh-gia/use-cases/)

## Mô hình cốt lõi (tóm tắt)
- Harness (chạy thế nào) · AgentTemplate (làm gì) · Agent (ghép hai thứ) · Session → Actor
- Chi tiết: [01 — Khái niệm cốt lõi](01-khai-niem-cot-loi.md)

## Bản đồ tính năng
- 94 tính năng trong 12 nhóm: [`danh-gia/ma-tran-tinh-nang.md`](../danh-gia/ma-tran-tinh-nang.md)

## Khác gì so với 0.x (📄 `reference/release-notes/1.0#removed-and-replaced-resources`)
- 1.0 là bản "clean break": không nâng cấp tại chỗ, cần DB mới, API group `api.kagent.dev/v1alpha3`
- Agent cũ → AgentTemplate + Harness + Agent mới; ToolServer → RemoteMCPServer; Memory → `Harness.spec.kagent.memory`
- Bỏ hẳn: SandboxAgent (mọi agent 1.0 đều chạy trong sandbox), MCPServer/kmcp, AgentHarness
- A2A luôn bật: `/agents/{namespace}/{name}`

## Đánh giá tổng quan
- [`danh-gia/ket-luan.md`](../danh-gia/ket-luan.md)

## Tham khảo
- [`upstream/1.0.1/NGUON.md`](../upstream/1.0.1/NGUON.md) — phiên bản, commit, digest được dùng làm nguồn
