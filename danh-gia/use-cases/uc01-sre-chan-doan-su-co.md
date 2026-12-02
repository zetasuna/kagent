# UC01 — SRE chẩn đoán sự cố Kubernetes

> Kết luận: ⬜ chưa đánh giá · Sơ bộ theo tài liệu: 🟡 dùng có điều kiện

## Bối cảnh

Kỹ sư trực (on-call) hỏi agent: *"Vì sao pod X CrashLoopBackOff?"*. Agent đọc trạng thái cluster, event, log, metrics Prometheus, đề xuất cách sửa; mọi thao tác **ghi** phải được người duyệt.

## Yêu cầu

| Loại | Yêu cầu |
|---|---|
| Chức năng | Đọc tài nguyên K8s, log, event, metrics; đề xuất sửa; thao tác ghi cần duyệt |
| Bảo mật | Agent không tự ý ghi; ai gọi được agent thì phải được xác thực; không đọc Secret |
| Vận hành | Trả lời trong vài chục giây; xem lại được agent đã gọi tool nào |

## Tính năng liên quan

TL-01, TL-02, TL-03, TL-06, TL-10, AG-05, RT-01, IF-01, IF-04, OB-01, SC-01, SC-02, EG-01 (xem [ma trận](../ma-tran-tinh-nang.md)).

## Đánh giá sơ bộ (📄)

**Điểm mạnh**

- Có sẵn khoảng 126 tool cho k8s, helm, istio, argo, cilium, prometheus, kubescape (`reference/tools-ecosystem`).
- `requireApproval` theo từng tool để chặn thao tác ghi (`agents/human-in-the-loop`).
- Có thể tách agent chuyên môn bằng subagent (k8s, metrics) (`examples/agent-delegation`).

**Rủi ro**

- Tool server mặc định bind **cluster-admin** và có tool `shell` (`rendered/kagent.default.yaml`). Phải bật cả `--read-only` lẫn `rbac.readOnly` (`reference/tools-ecosystem#narrow-what-kagent-tool-server-serves`).
- `auth.mode: insecure` là mặc định, authorizer cho phép mọi thao tác. Ai tới được API là gọi được agent có quyền cluster-admin (`about/substrate-runtime/identity`, `operations/multiple-namespaces#namespace-isolation`).
- CLI không trả lời được yêu cầu duyệt, nên luồng duyệt phải chạy qua UI hoặc client A2A/MCP (`agents/human-in-the-loop#client-support`).
- Subagent nhận luôn cuộc hội thoại chứ không trả kết quả về agent cha, nên phải thiết kế luồng hỏi–đáp cho phù hợp (`examples/agent-delegation`). ❓ `about/core-concepts` lại viết ngược lại (agent cha nhận kết quả) → lab 22 bước B; nếu cần kết quả quay về, dùng `invoke_agent` của `kagent-api` (lab 22 bước E).

## Trọng số tiêu chí

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 10 | 25 | 10 | 5 | 15 | 10 | 15 | 5 | 5 |

## Cần kiểm chứng

- [x] `--read-only` + `rbac.readOnly` thật sự chặn ghi — lab 20 ✅: `--read-only` bỏ tool ghi (80 tool); `rbac.readOnly` làm xoá và đọc Secret thất bại (`exit status 1`, không kèm `Forbidden`)
- [x] Gây CrashLoopBackOff giả, xem agent (Gemini) chẩn đoán đúng không — lab 20 ✅: `gemini-3.5-flash-lite` đọc log, ra đúng thiếu `DB_HOST` trong một lượt, kể cả khi tool server chỉ đọc; lab 22 (subagent) còn chờ
- [ ] Luồng duyệt tool ghi trên UI — lab 40 (phần trình duyệt viết sẵn, chưa chạy; lab 24 ✅ qua A2A/gRPC: duyệt/từ chối chạy, Actor suspend trong lúc chờ người; CLI chỉ dừng ở bước chờ, không duyệt được; lab 43 ✅ qua MCP: elicitation `accept`/`decline`)
- [x] Gọi API với `X-User-Id` tuỳ ý khi `insecure` — lab 40–43 ✅: danh tính tự khai được qua CLI (`--user-id`), gRPC, MCP và cả giao diện web (nginx không xoá `X-User-Id`); người không có RBAC sửa được AgentTemplate, tạo/xoá SandboxTemplate, thấy mọi namespace và Actor của người khác — nhưng không đọc được Session/Sandbox của người khác (`NotFound`). Chế độ xác thực thật: lab 50
- [ ] Trace thấy đủ chuỗi tool call — lab 52
- [x] Độ trễ mỗi lượt, kể cả khi Actor phải resume — lab 30 ✅: restore p50 160–170 ms, p95 184 ms (49 lượt), nhỏ so với thời gian của model (vài giây); lab 35: sang node khác vẫn ~0,2 s nếu node có image

## Kết luận

*(điền sau khi làm các lab trên: bảng điểm có trọng số, 🟢/🟡/🔴, điều kiện áp dụng)*
