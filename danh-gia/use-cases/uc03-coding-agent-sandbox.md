# UC03 — Coding agent chạy trong sandbox

> Kết luận: ⬜ chưa đánh giá · Sơ bộ theo tài liệu: 🟡 dùng có điều kiện

## Bối cảnh

Agent viết và chạy code (script, test) trong môi trường cô lập, có thể là Claude Code hoặc Codex chạy như
harness được quản lý. Agent cần kéo mã nguồn từ git và cài package, nhưng không được chạm tới phần còn lại
của mạng hay các bí mật.

## Yêu cầu

| Loại | Yêu cầu |
|---|---|
| Chức năng | Chạy lệnh, đọc/ghi file, tiến trình chạy lâu; giữ được trạng thái giữa các lượt |
| Bảo mật | Cô lập kernel; egress chỉ tới đích cho phép; token git không lộ vào sandbox |
| Tài nguyên | Chỉnh được CPU/RAM theo tác vụ; sandbox sống đủ lâu cho tác vụ dài |

## Tính năng liên quan

SB-01 → SB-06, RT-05, RT-09, RT-10, EG-01, EG-02, EG-03, TL-08, TL-09, MD-01.

## Đánh giá sơ bộ (📄)

**Điểm mạnh**
- Mặc định cô lập bằng gVisor, egress default-deny, credential được inject ở gateway nên bí mật không vào
  sandbox (`about/substrate-runtime/sandboxing`, `agents/egress-policies#inject-a-credential`).
- Truy cập sandbox qua CLI, gRPC hoặc MCP; suspend/resume giữ lại file (`sandboxes/about`).
- Chạy được Claude Code và Codex như harness có quản lý (`agents/agent-harness`).

**Rủi ro**
- CPU/RAM/TTL của sandbox là **cấu hình toàn cục** (1 CPU, 1 GiB, tối đa 24 giờ), template không ghi đè
  được (`sandboxes/about#interfaces-and-limits`).
- Qua MCP chỉ chuyển được 1 MiB mỗi lần (`sandboxes/mcp-clients#limits`).
- Harness `claude`/`codex` cần key Anthropic/OpenAI/Bedrock. Homelab chỉ có Gemini, nên chỉ thử được harness
  `kagent` kèm sandbox tools.
- Origin của egress không được là IP. Skills lấy từ git chưa chạy ở bản 1.0.1 (kagent#3435).
- Harness `claude` bỏ qua việc chọn tool một phần (`agents/agent-harness#tool-and-skill-support`).

## Trọng số tiêu chí

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 10 | 25 | 5 | 15 | 15 | 15 | 5 | 5 | 5 |

## Cần kiểm chứng

- [ ] Tạo SandboxTemplate với `guestImage` đúng 1.0.1, chạy lệnh qua CLI — lab 33
- [ ] Agent harness `kagent` dùng sandbox tools để chạy test — lab 33
- [ ] Egress: `git clone` bị chặn khi chưa có EgressPolicy, chạy được sau khi cấp; inject token — lab 34
- [ ] Tiến trình chạy lâu sống qua suspend/resume? — lab 33
- [ ] (nếu có key) Harness `claude`/`codex` — lab 31

## Kết luận

*(điền sau lab)*
