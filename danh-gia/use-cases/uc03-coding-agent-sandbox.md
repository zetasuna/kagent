# UC03 — Coding agent chạy trong sandbox

> Kết luận: 🟡 dùng có điều kiện (sau lab 31, 33, 34 — 2026-11-30; điểm có trọng số 3,3/5) · Sơ bộ theo tài liệu: 🟡 dùng có điều kiện

## Bối cảnh

Agent viết và chạy code (script, test) trong môi trường cô lập, có thể là Claude Code hoặc Codex chạy như harness được quản lý. Agent cần kéo mã nguồn từ git và cài package, nhưng không được chạm tới phần còn lại của mạng hay các bí mật.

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

- Mặc định cô lập bằng gVisor, egress default-deny, credential được inject ở gateway nên bí mật không vào sandbox (`about/substrate-runtime/sandboxing`, `agents/egress-policies#inject-a-credential`).
- Truy cập sandbox qua CLI, gRPC hoặc MCP; suspend/resume giữ lại file (`sandboxes/about`).
- Chạy được Claude Code và Codex như harness có quản lý (`agents/agent-harness`).

**Rủi ro**

- CPU/RAM/TTL của sandbox là **cấu hình toàn cục** (1 CPU, 1 GiB, tối đa 24 giờ), template không ghi đè được (`sandboxes/about#interfaces-and-limits`).
- Qua MCP chỉ chuyển được 1 MiB mỗi lần (`sandboxes/mcp-clients#limits`).
- Harness `claude`/`codex` cần key Anthropic/OpenAI/Bedrock. Homelab chỉ có Gemini, nên chỉ thử được harness `kagent` kèm sandbox tools.
- Origin của egress không được là IP. Skills lấy từ git chưa chạy ở bản 1.0.1 (kagent#3435).
- Harness `claude` bỏ qua việc chọn tool một phần (`agents/agent-harness#tool-and-skill-support`).

## Trọng số tiêu chí

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 10 | 25 | 5 | 15 | 15 | 15 | 5 | 5 | 5 |

## Cần kiểm chứng

- [x] Tạo SandboxTemplate với `guestImage` đúng 1.0.1, chạy lệnh qua CLI — lab 33 ✅: template `Ready [Prepared]` sau 19 s; exec, upload/download (≤ 64 MiB), process nền + `wait`/`kill`; không có mạng nếu chưa cấp
- [x] Agent harness `kagent` dùng sandbox tools để chạy code — lab 33 ✅: `gemini-3.1-flash-lite` viết và chạy Python trong Sandbox riêng (23–31 s một lượt), tự xoá hoặc giữ Sandbox theo yêu cầu. Lượt hỏng (429/503) để lại Sandbox chiếm chỗ
- [x] Egress: tải package bị chặn khi chưa có EgressPolicy, chạy được sau khi cấp; inject token — lab 34 ✅ (thử bằng `pip install` thay cho `git clone`, cùng cơ chế): chặn từ DNS, cấp xong áp ngay cho Sandbox đang chạy; header giữ chỗ được thay bằng `Bearer <Secret>`, giá trị không vào env
- [x] Tiến trình chạy lâu sống qua suspend/resume? — lab 33 ❌: resume giữ `/data`, **mất** mọi tiến trình và file ngoài `/data`
- [ ] Harness `claude`/`codex` (một phần) — lab 31: chỉ kiểm được các ràng buộc lúc biên dịch (không có key Anthropic/OpenAI); Gemini bị từ chối (`UnsupportedConfiguration`)

## Kết luận

**🟡 Dùng có điều kiện** — cô lập tốt (gVisor, default-deny từ DNS, credential không vào sandbox), nhưng tài nguyên và vòng đời sandbox phải được quản lý chặt.

| | T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 | Tổng |
|---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| Trọng số | 10 | 25 | 5 | 15 | 15 | 15 | 5 | 5 | 5 | 100 |
| Điểm (lab 33, 34) | 3 | 4 | 2 | 3 | 4 | 3 | 2 | 3 | 3 | **3,3** |

T9 = 3 cho đường harness `kagent` (dùng được Gemini); nếu cần Claude Code/Codex thì khoá vào Anthropic/OpenAI (lab 31: 2).

**Điều kiện áp dụng**

- Tính đủ Worker: mỗi Actor đang chạy (Session của agent hoặc Sandbox) giữ 1 CPU / 1Gi; một Worker trên node ~3 CPU / 3 GB chỉ chạy được 2 Actor cùng lúc, cái thứ 3 kẹt `CREATING` (lab 33). Tài nguyên sandbox là cấu hình toàn cục, template không đổi được.
- Có cơ chế dọn Sandbox: Sandbox do agent tạo không thuộc vòng đời Session; đặt TTL ngắn (mặc định 1 giờ, tối đa 24 giờ).
- Giới hạn bộ nhớ ngay trong chương trình: vượt 1Gi làm hỏng cả Sandbox (lệnh sau treo `DeadlineExceeded`), phải tạo lại.
- Thiết kế tác vụ dài để chạy lại được từ file trong `/data` — suspend/resume không giữ tiến trình.
- Chấp nhận không có log cho lần bị chặn egress (lab 34); để ý stdout lưu trong `/data/guest-logs` có thể giữ giá trị bí mật mà dịch vụ ngoài trả lại.

**Điều gì làm thay đổi kết luận:** request/limit riêng cho từng template, Sandbox gắn với Session (tự xoá), log cho lần bị chặn egress → có thể lên 🟢.
