# UC05 — Nền tảng dùng chung cho nhiều team

> Kết luận: 🔴 không nên nếu các team không tin nhau, 🟡 dùng có điều kiện nếu các team tin nhau (sau lab 50, 51 — 2026-12-01; điểm có trọng số 2,6/5, chưa có T7) · Sơ bộ theo tài liệu: 🔴 không nên nếu các team không tin nhau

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

- [x] Hai namespace `team-a`, `team-b`: từ "user" team khác gọi agent của team A qua API — lab 51 ✅ (xác nhận rủi ro): người không có quyền RBAC nào trong `team-a` (`kubectl auth can-i` → `no`) mở Session và trò chuyện được với agent của `team-a` — namespace không tách người gọi API
- [x] Tạo AgentTemplate qua API bằng user không có quyền RBAC trên namespace — lab 41, 50 ✅ (xác nhận rủi ro): `kagent apply --user-id khach@…` sửa AgentTemplate (lab 41); tạo/xoá EgressPolicy, Harness qua API (lab 50), ghi bằng field manager `app` của controller
- [x] `trusted-proxy` + oauth2-proxy: gọi thẳng cổng 8083 với token giả — lab 50 ✅ (xác nhận rủi ro): token tự viết, không chữ ký vẫn được nhận (chỉ token hết hạn bị từ chối); oauth2-proxy của chart chỉ đứng trước giao diện (render chart, không cài IdP) — Service `kagent-controller` vẫn là cửa riêng
- [x] Secret của team được tách — lab 51 ✅: credential policy của Agent Substrate chặn độc lập với kagent (thiếu policy → `403` cả với Secret của chính namespace); mượn ModelConfig hay tool server của namespace khác cần `allowedNamespaces`; thu hẹp lại không cắt agent đang dùng
- [x] Thêm team mới bằng quy trình lặp lại được — lab 51 ✅: namespace (`privileged`, `ate.dev/api-access`) → ServiceAccount + WorkerPool → gộp credential policy vào values Substrate → Harness → ModelConfig; `global.watchNamespaces` đổi ClusterRole thành Role từng namespace
- [ ] Token usage có tách được theo namespace/team không — lab 52

## Kết luận

**🔴 Không nên nếu các team không tin nhau · 🟡 dùng có điều kiện nếu các team tin nhau** — namespace tách được resource (Kubernetes RBAC), tham chiếu chéo (`allowedNamespaces`) và Secret (credential policy của Agent Substrate, chặn độc lập với kagent); nhưng lớp API (cổng 8083) không tách người gọi: ai tới được controller là trò chuyện với agent của mọi namespace được theo dõi và ghi được Harness/AgentTemplate/EgressPolicy, còn `trusted-proxy` nhận token tự viết.

| | T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 | Tổng |
|---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| Trọng số | 15 | 35 | 15 | 5 | 5 | 5 | 10 | 10 | 0 | 100 |
| Điểm (lab 50, 51) | 3 | 2 | 3 | 4 | 3 | 2 | — | 3 | — | **2,6** |

T7 (token theo team) chờ lab 52; tổng tính trên 90 điểm trọng số đã chấm. T2 = 2 vì yêu cầu "kể cả qua API" không đạt; T6 = 2 vì CLI không dùng được khi bật xác thực và với `-n` khi thiếu port-forward cố định.

**Điều kiện áp dụng (các team tin nhau)**

- Đặt API sau cổng đăng nhập (`trusted-proxy` + oauth2-proxy) **và** NetworkPolicy chỉ cho cổng đăng nhập tới `kagent-controller` — `trusted-proxy` không kiểm chữ ký (lab 50).
- Mỗi team: namespace gắn `privileged` + `ate.dev/api-access`, WorkerPool riêng (thêm một pod Worker chạy thường trực), mục credential policy riêng — gộp danh sách cẩn thận vì values Substrate thay thế toàn bộ (lab 51).
- Ghi Harness/AgentTemplate/EgressPolicy bằng GitOps qua Kubernetes RBAC; coi quyền tới API gRPC là quyền admin.
- Chọn chế độ xác thực từ đầu: đổi chế độ làm Session cũ mất chủ (lab 50).
- Không mở `kagent-tool-server` (admin) cho namespace của team khác; với `global.watchNamespaces`, tool server là admin trong từng namespace được liệt kê (lab 51).

**Điều gì làm thay đổi kết luận:** bộ phân quyền thật ở lớp API (theo namespace hoặc người dùng), `trusted-proxy` kiểm chữ ký (hoặc OIDC ngay trong controller), CLI nhận bearer token → có thể lên 🟡 cho cả các team không tin nhau.
