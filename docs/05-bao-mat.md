# 05 — Bảo mật

> Trạng thái: ⬜ dàn ý · Nguồn chính: `about/substrate-runtime/identity`, `about/architecture/kagent`,
> `operations/multiple-namespaces`. Lab: 20, 34, 50, 51

## Mô hình mối đe doạ
- Ai tới được API controller? Agent chạm tới được gì (mạng, Secret, Kubernetes API)? Bí mật nằm ở đâu?

## Mặt phẳng người dùng (API controller)
- Chế độ xác thực: `insecure` (mặc định, người gọi tự khai `X-User-Id`), `trusted-proxy` (không verify token),
  TokenReview cho ServiceAccount — SC-01
- Authorizer bản OSS cho phép mọi thao tác; ghi AgentTemplate/Harness qua API không qua Kubernetes RBAC — SC-02
- Creator ownership không phải ranh giới bảo mật — SC-03

## Mặt phẳng runtime
- Actor JWT sống 5 phút, audience `kagent-runtime`, chỉ hiệu lực trong Session của chính Actor — SC-04

## Danh tính Substrate
- SPIFFE ID của controller, danh tính Actor
- CA pool: `service-dns`, `postgres`, `pod-identity`, `actor-id`, `egress-mitm`; JWT pool `actor-id-jwt-pool`
- Xác thực Substrate API bằng token ServiceAccount (issuer in-cluster/external)

## Cô lập thực thi
- gVisor mặc định, microVM tuỳ chọn; vì sao namespace của worker cần PodSecurity `privileged`
- **gVisor cần user namespace trên node** (✅ lab 10): Talos mặc định `user.max_user_namespaces=0` theo KSPP →
  agent không chạy được. Homelab đã bật bằng [`scripts/talos/userns-patch.yaml`](../scripts/talos/userns-patch.yaml)
  (`11255`, chỉ 2 node worker, 2026-11-26). Đánh đổi: tăng bề mặt tấn công kernel (nhiều lỗ hổng leo thang đặc
  quyền đi qua user namespace) để đổi lấy lớp cô lập gVisor cho từng Session — với production cần cân nhắc dành
  node pool riêng cho WorkerPool và chỉ bật trên các node đó.

## Mạng
- Ingress: NetworkPolicy theo WorkerPool, chỉ nhận từ `atenet-router`
- Egress: default-deny qua `atenet-egress` (MITM bằng `egress-mitm-ca-pool`), policy suy ra từ AgentTemplate,
  EgressPolicy cấp thêm — EG-01..05

## Bí mật
- API key của provider ở Secret, gateway chèn vào header — Actor không giữ key (MD-04)
- `credentialProvider.namespacePolicies` của Substrate (NS-04)

## Tool server
- Mặc định bind cluster-admin, có tool `shell`; thu hẹp bằng `--read-only` + `rbac.readOnly` (TL-01, TL-02)

## Chia sẻ và callback
- `shareMaxTtl` mặc định `0s` (share không hết hạn) — SE-03
- Push callback mặc định chặn HTTP và mạng nội bộ; ký Ed25519 tuỳ chọn — SE-04

## Database
- Tách role owner / readwrite; TLS `verify-full`; Substrate chưa mount được CA riêng

## Checklist cứng hoá (production khác homelab)
- [ ] Đặt API sau lớp xác thực thật; chặn truy cập thẳng cổng 8083
- [ ] Tool server: `--read-only` + `rbac.readOnly`, chỉ bật tool cần thiết
- [ ] Đặt `config.sessions.shareMaxTtl` dương
- [ ] Agent chạy tự động: `disableAskUser`
- [ ] Database ngoài, TLS, không dùng dev DB
