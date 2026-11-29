# Troubleshooting

> Tích luỹ dần. Mỗi mục theo khung: **Triệu chứng → Nguyên nhân → Cách sửa → Nguồn** (lab / issue / docs).
> Mục chỉ lấy từ docs (chưa gặp thật) ghi 📄; gặp thật trên homelab thì ghi lab và đổi thành ✅.

## Lệnh chẩn đoán hay dùng

```bash
./scripts/kagent-verify.sh
kubectl -n kagent logs -l app.kubernetes.io/component=controller --tail=200
kubectl -n kagent logs -l app.kubernetes.io/component=controller --since=5m   # bỏ qua lỗi lúc khởi động
kubectl -n kagent get events --sort-by=.lastTimestamp | tail -20
kubectl -n kagent get agents.api.kagent.dev,harnesses.api.kagent.dev
kubectl -n kagent get agents.api.kagent.dev <ten> -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.message}{"\n"}{end}'
kagent agent session list                              # cần port-forward controller 8083
kubectl -n ate-system get pods
kubectl -n kagent describe workerpool kagent-default
```

## Cài đặt

### Controller báo `dial ate-api ... context deadline exceeded`
- **Nguyên nhân:** namespace `kagent` thiếu nhãn `ate.dev/api-access=true`
- **Cách sửa:** `kubectl label ns kagent ate.dev/api-access=true --overwrite` rồi restart controller
- **Nguồn:** `setup/installation`

### Pod atelet / worker gVisor không tạo được
- **Nguyên nhân:** PodSecurity `baseline` chặn hostPath / capability
- **Cách sửa:** gán `pod-security.kubernetes.io/enforce=privileged` cho namespace rồi rollout restart
- **Nguồn:** ❓ docs không nhắc — script luôn gán sẵn nên chưa tái hiện được (lab 10)

### `kubectl ate get actors` → `Unauthenticated desc = invalid bearer token` (✅ lab 10, 2026-11-26)
- **Triệu chứng:** controller kagent vẫn chạy bình thường (dùng mTLS SPIFFE), nhưng mọi client dùng token
  ServiceAccount (`kubectl ate`, `ate-system/ate-client`) bị Substrate API từ chối.
- **Nguyên nhân:** ConfigMap `ate-system/ate-api-authentication` dùng dạng issuer *external* trong khi issuer của
  cluster là *in-cluster*. Talos quảng bá issuer `https://<ip-control-plane>:6443` — không phải
  `kubernetes.default.svc` nhưng vẫn là in-cluster (chứng chỉ tự ký, client công khai không đọc được discovery).
- **Cách sửa:** dùng dạng in-cluster (có `certificateAuthorityFile` + `discoveryTokenFile`) rồi restart
  `ate-api-server`. Script setup giờ tự nhận diện bằng cách thử tải discovery qua TLS công khai và tự restart khi
  cấu hình đổi; ép tay: `ISSUER_TYPE=in-cluster ./scripts/kagent-setup.sh`.
- **Nguồn:** `setup/installation` (bước "Determine whether the issuer… internal or external")

### Log controller có `connection refused` tới `kagent-api` / `kagent-tool-server` ngay sau khi cài (✅ 2026-11-26)
- **Triệu chứng:** ~10 dòng `ERROR "Reconciler error" … discover RemoteMCPServer tools … connection refused` trong
  khoảng 15 s đầu sau khi pod controller start.
- **Nguyên nhân:** controller reconcile RemoteMCPServer trước khi MCP server của chính nó (cổng 8083) và pod
  `kagent-tools` (8084) mở cổng; nó thử lại mỗi ~2 s và hết lỗi đúng lúc hai pod Ready.
- **Cách sửa:** không cần. Kiểm tra: `kubectl -n kagent get remotemcpservers.api.kagent.dev` → cả hai `ACCEPTED=True`;
  lỗi còn xuất hiện **sau** khi pod Ready mới đáng xem. `kagent-verify.sh` chỉ xét log sau thời điểm Ready.

### Còn ClusterTrustBundle `*.ate.dev` sau khi gỡ (✅ lab 10)
- **Nguyên nhân:** podcert controller tạo ClusterTrustBundle cho các signer của Substrate, không có ownerReference
  nên xoá namespace/Helm release không dọn. Để lại thì lần cài sau có thể tin nhầm CA cũ.
- **Cách sửa:** `scripts/kagent-cleanup.sh` giờ xoá các bundle có `signerName` thuộc `*.ate.dev` (sau khi gỡ
  podcert controller), không đụng bundle hệ thống `kubernetes.io/...`.

## Node / Runtime

### Agent kẹt `Ready=False (ActorTemplateRetrying)`: `golden build failed (GoldenActorCrashed)` (✅ lab 10)
- **Triệu chứng:** Accepted/ResolvedRefs/Compatible đều True; log worker
  (`kubectl -n kagent logs -l ate.dev/worker-pool=kagent-default --all-containers`) có
  `fork/exec .../gvisor-sentry-prewarmer: no space left on device`.
- **Nguyên nhân:** gVisor tạo **user namespace** cho mỗi sandbox, nhưng node đặt `user.max_user_namespaces=0`
  (mặc định cứng hoá của **Talos**). `ENOSPC` ở đây là "hết hạn mức namespace", không phải đầy đĩa.
  Docs kagent 1.0.1 **không nhắc** điều kiện này.
- **Cách sửa (Talos, không reboot):**
  `talosctl -n <ip-worker-1>,<ip-worker-2> patch machineconfig --patch @scripts/talos/userns-patch.yaml --mode=no-reboot`
  rồi kiểm tra `talosctl -n <ip-worker> read /proc/sys/user/max_user_namespaces` (mong đợi `11255`).
  Distro khác: `sysctl -w user.max_user_namespaces=11255` và lưu vào `/etc/sysctl.d/`.
- **Đánh đổi:** bật user namespace làm tăng bề mặt tấn công của kernel — xem [05 — Bảo mật](05-bao-mat.md).
- **Phòng ngừa:** setup kiểm tra sysctl này trên mọi node trước khi cài (bỏ qua: `SKIP_USERNS_CHECK=true`);
  verify tự chỉ ra nguyên nhân khi thấy `GoldenActorCrashed`.

### Dữ liệu `/var/lib/ate` còn lại trên node sau khi gỡ (✅ lab 10)
- **Nguyên nhân:** atelet ghi cache image/asset gVisor và snapshot cục bộ qua hostPath; Helm không xoá (~480 MB/node).
- **Cách sửa:** `PURGE_NODE_DATA=true ./scripts/kagent-cleanup.sh -y` (pod privileged tạm, chỉ mount `/var/lib/ate`).
  Mặc định giữ lại để lần cài sau nhanh hơn.

## Agent / Model

### Agent `ResolvedRefs=False … resolve ModelConfig "kagent/<tên>": not found` (✅ lab 11, 2026-11-29)
- **Nguyên nhân:** Agent/AgentTemplate được apply trước ModelConfig mà nó tham chiếu (ví dụ chạy `02-agents.yaml`
  của lab 11 mà chưa chạy `01-modelconfig-viet-tay.yaml`); `Compatible`, `Ready` bị chặn theo.
- **Cách sửa:** apply ModelConfig còn thiếu — **không cần tạo lại Agent**: controller tự reconcile, Agent `Ready=True`
  sau ~5 s (đã thử). Secret thiếu thì báo tương tự với `secret <tên> not found`.

### Agent `Compatible=False`, reason `UnsupportedConfiguration` (✅ lab 11)
- **Triệu chứng:** `Codex does not support ModelConfig provider "Gemini"`, `Claude does not support…`, hoặc
  `Codex OpenAI requires openAI.apiFormat responses`.
- **Nguyên nhân:** ModelConfig dùng provider mà harness không hỗ trợ (Gemini chỉ chạy trên `kagent`/`byo`).
- **Cách sửa:** đổi sang Harness `kagent-default` — bảng ở `agents/agent-harness#model-provider-support`

### Agent trả lời `Error 404 … models/gemini-2.5-flash is no longer available to new users` (✅ lab 10)
- **Nguyên nhân:** Google ngừng cấp `gemini-2.5-flash` cho project mới (11/2026); model vẫn hiện trong danh sách
  `models` nhưng `generateContent` trả 404. Lỗi đến từ provider — chứng tỏ egress + chèn key đã chạy đúng.
- **Cách sửa:** dùng model còn cấp, ví dụ `gemini-3.5-flash-lite` (mặc định của chart 1.0.1, là mặc định mới của
  script) hoặc `gemini-3.8-flash`: `GEMINI_MODEL=... ./scripts/kagent-setup.sh`, rồi tạo Session mới
  (Session cũ ghim revision cũ).

### Lượt hỏi thất bại ngay: `Error 503 … currently experiencing high demand` (✅ lab 11)
- **Nguyên nhân:** provider quá tải tạm thời (gặp với `gemini-3.8-flash`); runtime **không tự retry** — task `FAILED` ngay.
- **Cách sửa:** gửi lại từ client (CLI/A2A); hoặc dùng model ít tải hơn (`gemini-3.5-flash-lite`). Với lịch chạy tự
  động (scheduled runs) cần tính tới việc một lần lỗi tạm thời là mất lượt chạy.

### Agent `Ready=True` nhưng mọi lượt hỏi lỗi `404 … models/<tên> is not found` (✅ lab 11)
- **Nguyên nhân:** kagent không kiểm tra tên model trong ModelConfig — lỗi chỉ lộ ra khi gọi provider.
- **Cách sửa:** sửa `spec.model` (xem danh sách: `GET https://generativelanguage.googleapis.com/v1beta/models`), tạo Session mới.

### ModelProviderConfig không có condition, `MODELS` trống (✅ lab 11)
- **Nguyên nhân:** kagent 1.0.1 **chưa có phần xử lý** ModelProviderConfig (CRD có, reconciler chưa) — PR #3752 đang mở.
- **Cách sửa:** chưa có; tạo ModelConfig bằng tay. Đánh giá lại khi lên bản có #3752.

### Agent harness `codex` lỗi `unexpected status 404 Not Found … /responses` (✅ lab 11)
- **Nguyên nhân:** codex chỉ nói Responses API (`openAI.apiFormat: responses`); endpoint tương thích OpenAI của
  Gemini không có `/responses`.
- **Cách sửa:** dùng provider có Responses API (OpenAI, Azure…) hoặc gateway dịch được; harness `kagent` thì dùng
  `/chat/completions` bình thường.

### `kagent agent session delete --force` lỗi `session has an active checkpoint or idle lifecycle operation` (✅ lab 11, 2026-11-29)
- **Triệu chứng:** `Error: delete Session: work is active or pending; stop active turns or use --force … resource
  conflict` — dù đã có `--force`; Session còn nằm lại `READY` trong `kagent agent session list`.
- **Nguyên nhân:** ngay sau một lượt, Session đang chạy thao tác vòng đời (suspend/checkpoint của Actor); xoá xung
  đột với thao tác đó. Thông báo lỗi gợi ý `--force` là gây hiểu nhầm.
- **Cách sửa:** đợi vài giây rồi xoá lại (lab 11 dùng hàm `del` thử 5 lần, cách 2 s; verify cũng thử lại).

### Sửa AgentTemplate nhưng agent vẫn trả lời như cũ (📄)
- **Nguyên nhân:** Session ghim revision lúc tạo
- **Cách sửa:** tạo Session mới — `operations/debug#an-edit-to-an-agenttemplate-has-no-effect`

## MCP / Tools / Skills

### Agent gắn skill nguồn `git`/`bucket.s3` không Ready, `GoldenActorCrashed` (📄)
- **Nguyên nhân:** Actor dựng golden snapshot không có egress policy nên bị chặn tải nguồn (kagent#3435 chưa merge ở 1.0.1)
- **Cách sửa:** dùng nguồn `oci` pin digest — `_assets/snippets/artifact-sources.md`

## Sandbox

### SandboxTemplate không bao giờ Ready (📄)
- **Nguyên nhân:** chưa đặt `config.sandboxes.guestImage`
- **Cách sửa:** đặt guest image pin digest **đúng release** — `sandboxes/templates`

## Egress

## Substrate
