# UC06 — Đưa agent viết bằng framework khác vào kagent (BYO)

> Kết luận: ⬜ chưa đánh giá · Sơ bộ theo tài liệu: 🟡 tốn công hơn mong đợi

## Bối cảnh

Team đã có agent viết bằng LangGraph, CrewAI hoặc OpenAI Agents SDK. Họ muốn chạy trên kagent để có sandbox, egress control, Session, UI, suspend/resume mà không viết lại logic agent.

## Yêu cầu

| Loại | Yêu cầu |
|---|---|
| Chức năng | Giữ nguyên code agent; dùng được MCP tools, skills; có memory |
| Tích hợp | Ít code "keo" nhất có thể; dùng adapter có sẵn |
| Vận hành | Build và deploy như agent khai báo (declarative) |

## Tính năng liên quan

RT-11, IF-05, TL-08, TL-11, TL-12, EG-01, SE-01, RT-01.

## Đánh giá sơ bộ (📄)

**Được gì**

- Sandbox, egress default-deny, Session, UI, suspend/resume giống agent khai báo (`agents/bring-your-own-agent`).

**Rào cản**

- Contract cố định: A2A **qua gRPC** tại `127.0.0.1:80`; image chỉ phục vụ HTTP JSON-RPC thì không chạy được (`agents/bring-your-own-agent#known-limitations`).
- Các adapter `kagent-langgraph`, `kagent-crewai`, `kagent-openai` chỉ dựng FastAPI JSON-RPC nên **không đạt** contract; phải tự viết server A2A gRPC.
- Helper Python không đọc skills; BYO không có memory, không có structured output.
- Map cổng sai thì agent vẫn trông "khoẻ" nhưng không chạy được.

## Trọng số tiêu chí

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 15 | 10 | 10 | 5 | 30 | 20 | 5 | 0 | 5 |

## Cần kiểm chứng

- [x] Chạy theo ví dụ `examples/a2a-byo` (helper Go) — lab 32 ✅: agent Go dựng theo ví dụ chạy trong sandbox; Agent "mờ" chỉ cần `description`, không cần `modelConfig`; agent card không khai báo extension nào (không có HITL)
- [x] Agent BYO tự viết bằng helper Go: đọc cấu hình AgentTemplate, đếm lượt trong RAM và `/data`, lỗi sai cổng — lab 32 ✅: đọc được prompt/model/tool (nhưng `name` rỗng); chỉ `/data` được giữ qua lượt (RAM mất); sai cổng vẫn `Ready`, lượt hỏi lỗi sau 30 s `input was not accepted; retry after the session becomes available`
- [ ] Bọc một agent Python nhỏ bằng server A2A gRPC tự viết — chưa có lab
- [ ] Thử adapter `kagent-langgraph`: xác nhận thất bại như tài liệu mô tả — chưa có lab (lab 32 không thử)

## Kết luận

*(điền sau lab)*
