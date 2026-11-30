# Tiêu chí đánh giá

Bộ tiêu chí dùng chung cho **mọi** lab, use case và kết luận, để các đánh giá so sánh được với nhau. Phiên bản đang đánh giá: **kagent 1.0.1 / Agent Substrate 1.0.0** (bản kagent 1.0.1 ghim; trước 2026-11-29 repo dùng Substrate 1.0.1) (nguồn: [`upstream/1.0.1/`](../upstream/1.0.1/NGUON.md)).

---

## 1. Mức bằng chứng

Mọi nhận định (trong lab, `docs/`, ma trận, use case) phải gắn một mức bằng chứng:

| Ký hiệu | Mức | Điều kiện |
|:---:|---|---|
| ✅ | Đã kiểm chứng | Chạy trên cluster homelab, có output/log/ảnh trong `labs/NN-*/evidence/` |
| 📄 | Theo tài liệu | Có nguồn cụ thể trong `upstream/1.0.1/` (trang docs, CRD, values, release notes), chưa tự chạy |
| ❓ | Giả thuyết | Suy luận, nguồn chưa rõ hoặc mâu thuẫn — cần lab để xác nhận |
| ❌ | Trái tài liệu | Đã chạy và thấy **khác** tài liệu — ghi rõ khác thế nào, kèm evidence |

Quy tắc:

- Nhận định 📄 phải ghi nguồn dạng `agents/agent-memory#known-limitations` (tra link trong [`upstream/1.0.1/docs-index.md`](../upstream/1.0.1/docs-index.md)) hoặc đường dẫn file CRD/values.
- Ghi chú `REVIEW:` ẩn trong mã nguồn docs (không hiển thị trên kagent.dev) được tính là 📄 nhưng phải ghi "(REVIEW ẩn)" — đây là vấn đề nhóm viết docs biết nhưng chưa công bố chính thức.
- Khi lab xác nhận một nhận định 📄, đổi thành ✅ (hoặc ❌) ở **cả** lab lẫn ma trận.

---

## 2. Thang điểm 1–5

| Điểm | Ý nghĩa chung |
|:---:|---|
| 5 | Vượt kỳ vọng cho môi trường production, gần như không phải bù đắp |
| 4 | Tốt, có vài hạn chế nhỏ, xử lý được bằng cấu hình |
| 3 | Dùng được nhưng có hạn chế rõ ràng, cần quy trình hoặc công cụ bù đắp |
| 2 | Hạn chế lớn, chỉ hợp cho thử nghiệm hoặc phạm vi hẹp |
| 1 | Không đáp ứng, hoặc thiếu hẳn |

- Điểm chỉ dựa trên tài liệu ghi trong ngoặc: **(3)**. Điểm có ✅ ghi không ngoặc: **3**.
- Không chấm tiêu chí không liên quan tới tính năng — để `—`.
- Mỗi điểm đi kèm **một câu lý do** trỏ tới bằng chứng.

---

## 3. Chín tiêu chí

Mốc 2 và 4 nằm giữa các mốc mô tả.

### T1. Độ trưởng thành

| 1 | 3 | 5 |
|---|---|---|
| Alpha, hay đổi API, bug chặn luồng chính, docs thiếu | API alpha nhưng có cam kết tương thích; bug đã biết có cách tránh; docs đủ cho luồng chính | API ổn định (v1), nhiều phiên bản không phá vỡ, docs đầy đủ, ít bug đã biết |

Câu hỏi gợi ý: API group/version? Có ghi chú REVIEW/known limitation nào chặn luồng chính? CI có test đúng phiên bản K8s mình dùng?

### T2. Bảo mật & cô lập

| 1 | 3 | 5 |
|---|---|---|
| Không xác thực/phân quyền, quyền mặc định quá rộng, bí mật lộ | Có cơ chế an toàn nhưng **mặc định không bật**, phải tự cứng hoá | An toàn mặc định (secure by default), phân quyền chi tiết, cô lập mạnh, audit được |

Câu hỏi gợi ý: Ai gọi được API? Agent chạm tới được gì (mạng, Secret, Kubernetes API)? Bí mật có vào Actor không?

### T3. Vận hành

| 1 | 3 | 5 |
|---|---|---|
| Cài/nâng cấp/gỡ thủ công nhiều bước dễ hỏng, khó debug | Có quy trình rõ nhưng nhiều thành phần, cần hiểu sâu khi sự cố | Cài/nâng cấp một lệnh, trạng thái tự giải thích, sự cố tự phục hồi |

Câu hỏi gợi ý: Bao nhiêu thành phần/namespace? Status condition có nói rõ lỗi? Mất node/DB thì sao?

### T4. Hiệu năng & tài nguyên

| 1 | 3 | 5 |
|---|---|---|
| Chậm rõ rệt, tốn tài nguyên ngay cả khi rảnh | Chấp nhận được, có chi phí cố định đáng kể | Nhanh, tài nguyên tỉ lệ với tải thực, gần 0 khi rảnh |

**Phải có số đo** (độ trễ resume, thời gian tạo Session, RAM/CPU worker…) mới chấm không ngoặc.

### T5. Khả năng mở rộng & tích hợp

| 1 | 3 | 5 |
|---|---|---|
| Đóng, chỉ dùng được thành phần có sẵn | Có điểm mở rộng (MCP, API) nhưng ràng buộc nhiều | Chuẩn mở (MCP, A2A, OTel), dễ đưa thành phần ngoài vào, nhiều provider |

### T6. Trải nghiệm phát triển (DX)

| 1 | 3 | 5 |
|---|---|---|
| Khó bắt đầu, lỗi khó hiểu, vòng lặp sửa–thử chậm | Bắt đầu được theo docs, lỗi hiểu được khi đọc kỹ | Agent đầu tiên trong vài phút, lỗi chỉ rõ cách sửa, sửa–thử nhanh |

Câu hỏi gợi ý: Từ cài xong tới agent đầu tiên mất bao lâu? Sửa prompt rồi thử lại mất bao lâu?

### T7. Observability

| 1 | 3 | 5 |
|---|---|---|
| Hầu như không thấy gì bên trong | Có log/metrics/trace nhưng phải tự lắp ghép | Trace đầu–cuối (người dùng → model → tool), metrics chuẩn, audit nội dung khi cần |

### T8. Chi phí

| 1 | 3 | 5 |
|---|---|---|
| Chi phí hạ tầng cố định lớn, không kiểm soát được token | Chi phí cố định vừa phải, có vài cơ chế tiết kiệm token | Chi phí cố định thấp, tiết kiệm token tốt (cache, compaction, giới hạn) |

### T9. Mức phụ thuộc nhà cung cấp

| 1 | 3 | 5 |
|---|---|---|
| Gắn chặt một nhà cung cấp model/hạ tầng | Đổi được nhưng mất tính năng hoặc phải sửa nhiều | Đổi provider/harness/hạ tầng dễ, dữ liệu mang đi được |

---

## 4. Trọng số theo use case

Mỗi use case trong [`use-cases/`](use-cases/) tự đặt trọng số (tổng = 100%) cho chín tiêu chí, rồi tính điểm tổng có trọng số. Ví dụ: use case nhiều team dùng chung đặt T2 cao; use case thử nghiệm cá nhân đặt T6 cao.

## 5. Kết luận cho một tính năng hoặc use case

| Ký hiệu | Kết luận |
|:---:|---|
| 🟢 | Nên dùng với phiên bản này |
| 🟡 | Dùng có điều kiện — ghi rõ điều kiện |
| 🔴 | Không nên dùng với phiên bản này — ghi rõ lý do và điều gì làm thay đổi kết luận |

## 6. Số đo

Khi đo, ghi đủ để người khác lặp lại được:

| Đo gì | Cách đo (lệnh) | Số lần | Kết quả (trung vị / p95) | Môi trường |
|---|---|---|---|---|
| ví dụ: độ trễ resume | `time kagent agent invoke …` sau khi Actor đã suspend | 10 | — | node, CPU, RAM, sandbox class |
