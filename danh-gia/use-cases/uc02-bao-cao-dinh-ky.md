# UC02 — Báo cáo định kỳ tự động

> Kết luận: ⬜ chưa đánh giá · Sơ bộ theo tài liệu: 🟡 dùng có điều kiện

## Bối cảnh

Mỗi sáng agent tự chạy, kiểm tra sức khoẻ cluster, trả về báo cáo dạng JSON theo schema cố định và đẩy kết quả tới một webhook (chat, hệ thống ticket). Không có người ngồi trước màn hình.

## Yêu cầu

| Loại | Yêu cầu |
|---|---|
| Chức năng | Lịch chạy cron; kết quả JSON hợp lệ theo schema; gửi kết quả ra ngoài |
| Tin cậy | Không bỏ lỡ lần chạy, hoặc ít nhất biết là đã lỡ; không chạy trùng; không kẹt |
| Vận hành | Quản lý lịch như code (GitOps) nếu được; xem lịch sử chạy |

## Tính năng liên quan

TL-14, TL-11, TL-10, SE-04, OP-04, TL-01, TL-02, OB-05, SE-02.

## Đánh giá sơ bộ (📄)

**Điểm mạnh**

- Có sẵn bộ lập lịch, có lịch sử execution với các trạng thái PENDING/RUNNING/SUCCEEDED/FAILED/TIMED_OUT (`agents/scheduled-runs#execution-behavior`).
- Structured output kiểm tra kết quả theo schema, có strict mode (`agents/structured-output`).
- Push callback có ký JWT Ed25519 (`operations/operational-considerations#sign-push-notification-callbacks`).

**Rủi ro**

- Lỡ giờ thì **bỏ qua**, không chạy bù. Prompt chỉ gửi một lần, không retry (`agents/scheduled-runs#execution-behavior`).
- Execution có thể kẹt RUNNING quá deadline khi Actor crash (REVIEW ẩn trong `agents/scheduled-runs`).
- Schedule là đối tượng imperative lưu trong Postgres, **không phải CRD**, nên không quản lý bằng GitOps/kubectl được; CLI cũng không có lệnh schedule (`reference/cli/*`).
- Phải tắt `ask_user` (`disableAskUser`), nếu không task chờ người trả lời mãi ở `INPUT_REQUIRED` (`agents/human-in-the-loop#disable-questions`).
- Push mặc định chặn HTTP và mạng nội bộ, nên webhook trong cluster cần mở `allowHttp`/`allowPrivateNetworks` (`charts/kagent/values.yaml`).
- Structured output chỉ chạy trên harness `kagent`; model `gemini-*` có thêm ràng buộc schema.
- ✅ lab 11: runtime **không tự retry** khi provider trả lỗi tạm thời (Gemini 503 "high demand" gặp ở cả 26/11 và 29/11) — task `FAILED` ngay. Kết hợp với "prompt chỉ gửi một lần", một lần provider quá tải là mất lượt báo cáo. Mức độ: `gemini-3.8-flash` hỏng 7/10 lần gọi trong 26–29/11 (503 hoặc treo 5 phút), `gemini-3.5-flash(-lite)` ổn định → chọn model cho lịch chạy tự động phải dựa vào độ ổn định đo được, không chỉ chất lượng.

## Trọng số tiêu chí

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 20 | 10 | 20 | 0 | 10 | 10 | 15 | 10 | 5 |

## Cần kiểm chứng

- [x] Tạo schedule bằng gRPC, xem lịch sử execution — lab 28 ✅: schedule nằm trong database (không có CRD, không GitOps được); mỗi execution một Session riêng và Session **còn lại** sau khi chạy (phải tự dọn); `request_id` chống chạy trùng
- [ ] Tạo schedule và xem lịch sử trên UI — lab 40 (phần trình duyệt chưa chạy)
- [x] Tắt controller qua một mốc giờ: lần đó bị bỏ qua và không chạy bù — lab 28 ✅: tắt 3 phút → 4 mốc bị bỏ qua, chạy tiếp từ mốc sau, không chạy bù (lab 54 còn chờ)
- [x] Kill Actor giữa chừng (xoá cưỡng bức pod Worker): execution có kẹt RUNNING không; hồi phục bằng `RevertSession` — lab 28 ✅: Actor `CRASHED`, execution **kẹt `RUNNING`** quá hạn (lỗi còn ở 1.0.1); `RevertSession` đưa Session về `READY`
- [x] Schema báo cáo với Gemini: các ràng buộc `gemini-*` — lab 25 ✅: mỗi property đúng một `type`, mảng phải có `items`, không `anyOf`; câu trả lời sai schema làm task `FAILED` nhưng vẫn nằm trong lịch sử Session (qua `set_model_response`)
- [ ] Execution khi provider trả 503: có ghi `FAILED` với lý do rõ ràng không — lab 28 (không gây 503 chủ động được; vòng chạy 30/11 không gặp)
- [ ] Push tới webhook trong cluster, có ký — lab 42 mới kiểm phần mặc định: URL `http://` bị từ chối lúc đăng ký, URL trỏ IP nội bộ đăng ký được nhưng bị chặn lúc giao (log `push delivery attempt failed`), thử lại gấp đôi và dừng khi xoá Session, không ký (`jwks` 404). Giao thật vào webhook trong cluster + ký cần đổi Helm values — chưa làm

## Kết luận

*(điền sau lab)*
