# UC05 — Nền tảng dùng chung cho nhiều team

> Kết luận: ⬜ chưa đánh giá · Sơ bộ theo tài liệu: 🔴 không nên nếu các team không tin nhau

## Bối cảnh

Team platform chạy **một** cài đặt kagent. Mỗi team có namespace riêng, tự tạo agent, ModelConfig, MCP server. Cần cô lập agent, dữ liệu hội thoại, credential và theo dõi chi phí theo team.

## Yêu cầu

| Loại | Yêu cầu |
|---|---|
| Bảo mật | Team A không đọc/gọi/sửa được agent, Session, Secret của team B — kể cả qua API |
| Vận hành | Thêm team mới bằng quy trình lặp lại được; nâng cấp không làm gián đoạn các team |
| Chi phí | Đo được token và tài nguyên theo team |

## Tính năng liên quan

SC-01 → SC-06, NS-01 → NS-04, MD-08, TL-05, EG-02, OB-05, IN-07, OP-02.

## Đánh giá sơ bộ (📄)

**Có cô lập ở các lớp**

- Kubernetes RBAC cho CRD, credential policy của Substrate, EgressPolicy chỉ trong namespace, `allowedNamespaces` cho ModelConfig/RemoteMCPServer (`operations/multiple-namespaces#namespace-isolation`).
- Runtime plane có Actor JWT, phạm vi theo Session (`about/architecture/kagent#two-authorization-planes`).

**Điểm chặn ở lớp API**

- Authorizer bản OSS **cho phép mọi thao tác**: ai tới được controller là tạo được Session với agent ở mọi namespace đang watch, và ghi được AgentTemplate/Harness **không qua Kubernetes RBAC** (`operations/multiple-namespaces#namespace-isolation`).
- `insecure` là mặc định, người gọi tự khai danh tính. `trusted-proxy` thì không verify token (`about/substrate-runtime/identity`).
- Creator ownership không phải ranh giới bảo mật. ✅ lab 14: người dùng khác gửi `allCreators: true` là liệt kê được Session của admin; tự khai `x-user-id` của chủ Session là đọc được task, không cần token.
- Nhiều replica controller không có ý nghĩa HA nếu dùng dev DB (`operations/operational-considerations#run-multiple-controller-replicas`).

→ Với bản 1.0.1 OSS, mô hình an toàn hơn là **mỗi team một cài đặt** (hoặc một cluster), hoặc đặt toàn bộ API sau một lớp xác thực và phân quyền tự xây.

## Trọng số tiêu chí

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 15 | 35 | 15 | 5 | 5 | 5 | 10 | 10 | 0 |

## Cần kiểm chứng

- [ ] Hai namespace `team-a`, `team-b`: từ "user" team A gọi agent team B qua API — lab 51, 50
- [ ] Tạo AgentTemplate qua API bằng user không có quyền RBAC trên namespace — lab 50
- [ ] `trusted-proxy` + oauth2-proxy: gọi thẳng cổng 8083 với token giả — lab 50
- [ ] Token usage có tách được theo namespace/team không — lab 52

## Kết luận

*(điền sau lab)*
