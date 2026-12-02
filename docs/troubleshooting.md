# Troubleshooting

> Tích luỹ dần. Mỗi mục mở bằng **Nghĩa là gì** — một câu lời thường, giữ nguyên thuật ngữ tiếng Anh (Actor, Worker, Sandbox… — giải thích ở [chương 00](00-tong-quan.md#mo-hinh) và [từ điển](glossary.md)) — rồi tới **Triệu chứng → Nguyên nhân → Cách sửa → Nguồn** (lab / issue / docs). Mục chỉ lấy từ docs (chưa gặp thật) ghi 📄; gặp thật trên homelab thì ghi lab và đổi thành ✅. Gặp từ lạ: tra [từ điển](glossary.md).

## Lệnh chẩn đoán hay dùng

Mọi lệnh dưới đây chỉ đọc, không thay đổi cluster:

```bash
./scripts/kagent-verify.sh                                                    # đi một vòng kiểm toàn bộ bản cài
kubectl -n kagent logs -l app.kubernetes.io/component=controller --tail=200   # nhật ký của controller
kubectl -n kagent logs -l app.kubernetes.io/component=controller --since=5m   # bỏ qua lỗi lúc khởi động
kubectl -n kagent get events --sort-by=.lastTimestamp | tail -20              # sự kiện gần nhất trong namespace
kubectl -n kagent get agents.api.kagent.dev,harnesses.api.kagent.dev          # danh sách Agent và Harness
kubectl -n kagent get agents.api.kagent.dev <ten> -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.message}{"\n"}{end}'   # các condition của một Agent
kagent agent session list                              # các Session; cần đường tới controller 8083 (CLI tự mở)
kubectl -n ate-system get pods                         # thành phần Agent Substrate có chạy đủ không
kubectl -n kagent describe workerpool kagent-default   # WorkerPool và sức chứa
```

## Cài đặt

### Controller báo `dial ate-api ... context deadline exceeded` (📄)

- **Nghĩa là gì:** Controller kagent gọi sang `ate-api-server` của Agent Substrate nhưng không được trả lời: namespace `kagent` chưa có nhãn cho phép gọi API của Agent Substrate.
- **Nguyên nhân:** namespace `kagent` thiếu nhãn `ate.dev/api-access=true`
- **Cách sửa:** `kubectl label ns kagent ate.dev/api-access=true --overwrite` rồi restart controller
- **Nguồn:** `setup/installation`

### Pod atelet / worker gVisor không tạo được (✅ lab 10, 2026-11-29)

- **Nghĩa là gì:** PodSecurity của namespace cấm những việc đặc quyền mà atelet và Worker gVisor cần làm.
- **Nguyên nhân:** PodSecurity `baseline` chặn hostPath / capability
- **Cách sửa:** gán `pod-security.kubernetes.io/enforce=privileged` cho namespace rồi rollout restart
- **Nguồn:** docs không nhắc; tái hiện ở lab 10 với bản cài CLI trên Talos (`enforce: baseline` mặc định) — chi tiết ở mục `kagent install treo ~5 phút…` bên dưới.

### `kubectl ate get actors` → `Unauthenticated desc = invalid bearer token` (✅ lab 10, 2026-11-26)

- **Nghĩa là gì:** Agent Substrate không nhận token ServiceAccount bạn trình, vì nó được cấu hình kiểm token theo một kiểu issuer không đúng với cluster.
- **Triệu chứng:** controller kagent vẫn chạy bình thường (dùng mTLS SPIFFE), nhưng mọi client dùng token ServiceAccount (`kubectl ate`, `ate-system/ate-client`) bị Substrate API từ chối.
- **Nguyên nhân:** ConfigMap `ate-system/ate-api-authentication` dùng dạng issuer *external* trong khi issuer của cluster là *in-cluster*. Talos quảng bá issuer `https://<ip-control-plane>:6443` — không phải `kubernetes.default.svc` nhưng vẫn là in-cluster (chứng chỉ tự ký, client công khai không đọc được discovery).
- **Cách sửa:** dùng dạng in-cluster (có `certificateAuthorityFile` + `discoveryTokenFile`) rồi restart `ate-api-server`. Script setup giờ tự nhận diện bằng cách thử tải discovery qua TLS công khai và tự restart khi cấu hình đổi; ép tay: `ISSUER_TYPE=in-cluster ./scripts/kagent-setup.sh`.
- **Cài bằng `kagent install` (✅ 2026-11-30):** CLI cũng ghi dạng external trên Talos (và không có tuỳ chọn đổi). CLI **giữ nguyên** ConfigMap có sẵn → tạo `ate-system/ate-api-authentication` dạng in-cluster *trước* khi chạy CLI (lệnh ở [lab 10](../labs/10-cai-dat-helm-vs-cli/) bước C); đã cài rồi thì sửa ConfigMap và `kubectl -n ate-system rollout restart deploy/ate-api-server`.
- **Nguồn:** `setup/installation` (bước "Determine whether the issuer… internal or external")

### Log controller có `connection refused` tới `kagent-api` / `kagent-tool-server` ngay sau khi cài (✅ 2026-11-26)

- **Nghĩa là gì:** Lúc mới khởi động, controller gọi tới hai MCP server (`kagent-api`, `kagent-tool-server`) trước khi chúng kịp mở cổng — bình thường, tự hết sau vài giây.
- **Triệu chứng:** ~10 dòng `ERROR "Reconciler error" … discover RemoteMCPServer tools … connection refused` trong khoảng 15 s đầu sau khi pod controller start.
- **Nguyên nhân:** controller reconcile RemoteMCPServer trước khi MCP server của chính nó (cổng 8083) và pod `kagent-tools` (8084) mở cổng; nó thử lại mỗi ~2 s và hết lỗi đúng lúc hai pod Ready.
- **Cách sửa:** không cần. Kiểm tra: `kubectl -n kagent get remotemcpservers.api.kagent.dev` → cả hai `ACCEPTED=True`; lỗi còn xuất hiện **sau** khi pod Ready mới đáng xem. `kagent-verify.sh` chỉ xét log sau thời điểm Ready.

### Còn ClusterTrustBundle `*.ate.dev` sau khi gỡ (✅ lab 10)

- **Nghĩa là gì:** Các ClusterTrustBundle (danh sách CA) của Agent Substrate không bị gỡ theo, có thể khiến bản cài sau tin nhầm CA cũ.
- **Nguyên nhân:** podcert controller tạo ClusterTrustBundle cho các signer của Substrate, không có ownerReference nên xoá namespace/Helm release không dọn. Để lại thì lần cài sau có thể tin nhầm CA cũ.
- **Cách sửa:** `scripts/kagent-cleanup.sh` giờ xoá các bundle có `signerName` thuộc `*.ate.dev` (sau khi gỡ podcert controller), không đụng bundle hệ thống `kubernetes.io/...`.

### `kagent install` (cả `--dry-run`) lỗi `failed to plan Helm export: invalid Helm values or chart input` (✅ lab 10, 2026-11-29)

- **Nghĩa là gì:** Lệnh `kagent install` không đọc được kết quả của Helm bản 4 — nó chỉ chạy đúng với Helm 3, dù câu lỗi không nhắc gì tới Helm.
- **Triệu chứng:** lỗi ngay, không nói gì thêm, dù values đúng (bỏ file config hay bỏ `--provider` vẫn lỗi y hệt).
- **Nguyên nhân:** máy dùng **Helm 4**. Helm 4 in `Pulled: …` và `Digest: …` ra **stdout** khi template chart OCI; CLI đọc stdout như YAML (`controllerServiceAccount()` trong `go/core/pkg/install/charts.go`) nên giải mã thất bại, rồi gói lỗi thành thông báo chung để không lộ values. Docs có ghi "Use Helm 3" nhưng không nói hậu quả.
- **Cách sửa:** đặt Helm 3 lên đầu `PATH` cho riêng lệnh CLI: `PATH=$PWD/.runs/helm3:$PATH kagent install …` (cách tải Helm 3 có kiểm checksum: [lab 10](../labs/10-cai-dat-helm-vs-cli/), mục Chuẩn bị). Script repo không bị ảnh hưởng (dùng Helm 3 hay 4 đều được).

### `kagent install --dry-run` báo `Error: export directory already exists: <dir>` (✅ lab 10, 2026-11-29)

- **Nghĩa là gì:** Thư mục xuất cấu hình đã tồn tại; lệnh không ghi đè.
- **Nguyên nhân:** `--output-dir` phải là thư mục chưa tồn tại — chạy lại lệnh export lần hai là gặp.
- **Cách sửa:** xoá thư mục cũ trước (`rm -rf <dir>`) hoặc chọn thư mục khác.

### `kagent install` treo ~5 phút rồi `failed to install substrate-atelet: … context deadline exceeded` (✅ lab 10, 2026-11-29)

- **Nghĩa là gì:** atelet bị PodSecurity `baseline` của namespace chặn, nên bộ cài chờ mãi rồi bỏ cuộc.
- **Triệu chứng:** DaemonSet `atelet` `DESIRED 2, CURRENT 0`; event `pods "atelet-…" is forbidden: violates PodSecurity "baseline:latest": hostPath volumes (volumes "ate-base", "kubelet-plugins", "device-plugins", "host-dev")`.
- **Nguyên nhân:** cluster áp PodSecurity mặc định `enforce: baseline` (Talos mặc định như vậy); CLI tạo `ate-system` mà không gắn nhãn PodSecurity. Docs cài đặt không nhắc PodSecurity.
- **Cách sửa:** dùng script repo (tự gắn `pod-security.kubernetes.io/enforce=privileged` cho `ate-system` và `kagent`), hoặc tạo namespace và gắn nhãn đó **trước** khi chạy CLI — ✅ 30/11: cài trọn trong 88 s ([lab 10](../labs/10-cai-dat-helm-vs-cli/) bước C). Cần cho cả hai namespace: atelet vi phạm `baseline` vì hostPath, worker gVisor vì AppArmor, capabilities, hostPath, seccomp. Đây là hạ chính sách bảo mật của namespace, cân nhắc trước (xem [10](10-bao-mat.md#co-lap)). Gỡ phần đã cài dở: `PATH=…helm3…:$PATH kagent uninstall` rồi `./scripts/kagent-cleanup.sh -y`.

## Node / Runtime

### Agent kẹt `Ready=False (ActorTemplateRetrying)`: `golden build failed (GoldenActorCrashed)` (✅ lab 10)

- **Nghĩa là gì:** Không dựng được golden snapshot vì node không cho tạo sandbox gVisor (user namespace bị tắt); chữ `no space left on device` ở đây là hết hạn mức, không phải đầy đĩa.
- **Triệu chứng:** Accepted/ResolvedRefs/Compatible đều True; log worker (`kubectl -n kagent logs -l ate.dev/worker-pool=kagent-default --all-containers`) có `fork/exec .../gvisor-sentry-prewarmer: no space left on device`.
- **Nguyên nhân:** gVisor tạo **user namespace** cho mỗi sandbox, nhưng node đặt `user.max_user_namespaces=0` (mặc định cứng hoá của **Talos**). `ENOSPC` ở đây là "hết hạn mức namespace", không phải đầy đĩa. Docs kagent 1.0.1 **không nhắc** điều kiện này.
- **Cách sửa (Talos, không reboot):** `talosctl -n <ip-worker-1>,<ip-worker-2> patch machineconfig --patch @scripts/talos/userns-patch.yaml --mode=no-reboot` rồi kiểm tra `talosctl -n <ip-worker> read /proc/sys/user/max_user_namespaces` (mong đợi `11255`). Distro khác: `sysctl -w user.max_user_namespaces=11255` và lưu vào `/etc/sysctl.d/`.
- **Đánh đổi:** bật user namespace làm tăng bề mặt tấn công của kernel — xem [10 — Bảo mật](10-bao-mat.md).
- **Phòng ngừa:** setup kiểm tra sysctl này trên mọi node trước khi cài (bỏ qua: `SKIP_USERNS_CHECK=true`); verify tự chỉ ra nguyên nhân khi thấy `GoldenActorCrashed`.

### Dữ liệu `/var/lib/ate` còn lại trên node sau khi gỡ (✅ lab 10)

- **Nghĩa là gì:** Cache trên mỗi node (image, checkpoint cục bộ) không bị Helm dọn.
- **Nguyên nhân:** atelet ghi cache image/asset gVisor và snapshot cục bộ qua hostPath; Helm không xoá (~480 MB/node).
- **Cách sửa:** `PURGE_NODE_DATA=true ./scripts/kagent-cleanup.sh -y` (pod privileged tạm, chỉ mount `/var/lib/ate`). Mặc định giữ lại để lần cài sau nhanh hơn.

## Agent / Model

### Agent `ResolvedRefs=False … resolve ModelConfig "kagent/<tên>": not found` (✅ lab 11, 2026-11-29)

- **Nghĩa là gì:** AgentTemplate gọi tên một ModelConfig chưa tồn tại.
- **Nguyên nhân:** Agent/AgentTemplate được apply trước ModelConfig mà nó tham chiếu (ví dụ chạy `02-agents.yaml` của lab 11 mà chưa chạy `01-modelconfig-viet-tay.yaml`); `Compatible`, `Ready` bị chặn theo.
- **Cách sửa:** apply ModelConfig còn thiếu — **không cần tạo lại Agent**: controller tự reconcile, Agent `Ready=True` sau ~5 s (đã thử). Secret thiếu thì báo tương tự với `secret <tên> not found`.

### Agent `Compatible=False`, reason `UnsupportedConfiguration` (✅ lab 11)

- **Nghĩa là gì:** Harness bạn chọn (`codex`, `claude`) không làm việc được với provider này.
- **Triệu chứng:** `Codex does not support ModelConfig provider "Gemini"`, `Claude does not support…`, hoặc `Codex OpenAI requires openAI.apiFormat responses`.
- **Nguyên nhân:** ModelConfig dùng provider mà harness không hỗ trợ (Gemini chỉ chạy trên `kagent`/`byo`).
- **Cách sửa:** đổi sang Harness `kagent-default` — bảng ở `agents/agent-harness#model-provider-support`

### Agent trả lời `Error 404 … models/gemini-2.5-flash is no longer available to new users` (✅ lab 10)

- **Nghĩa là gì:** Google không còn cấp model này cho tài khoản mới; lỗi đến từ Google, tức là đường đi và API key đều đúng.
- **Nguyên nhân:** Google ngừng cấp `gemini-2.5-flash` cho project mới (11/2026); model vẫn hiện trong danh sách `models` nhưng `generateContent` trả 404. Lỗi đến từ provider — chứng tỏ egress + chèn key đã chạy đúng.
- **Cách sửa:** dùng model còn cấp, ví dụ `gemini-3.5-flash-lite` (mặc định của chart 1.0.1, là mặc định mới của script) hoặc `gemini-3.5-flash`: `GEMINI_MODEL=... ./scripts/kagent-setup.sh`, rồi tạo Session mới (Session cũ ghim revision cũ).

### Lượt hỏi thất bại: `Error 503 … currently experiencing high demand` hoặc CLI treo 5 phút rồi `context deadline exceeded` (✅ lab 11)

- **Nghĩa là gì:** Google đang quá tải; harness `kagent` không tự thử lại nên lượt đó thất bại.
- **Nguyên nhân:** provider quá tải (gặp gần như mọi lần với `gemini-3.8-flash` trong 26–29/11/2026: gọi thẳng API cũng 3/3 lần quá 40 s; `gemini-3.7-flash` tương tự); runtime **không tự retry** — task `FAILED`, hoặc CLI hết `--timeout` mặc định 5 phút.
- **Cách sửa:** gửi lại từ client (CLI/A2A); hoặc dùng model ít tải hơn — `gemini-3.5-flash-lite` ổn định nhất trong 26–30/11; `gemini-3.5-flash` cũng có lúc quá tải (30/11: gọi thẳng 503, qua kagent một request bị giữ 86–144 s rồi mới trả lời). Log egress xác nhận runtime `kagent` chỉ gửi **một** request mỗi lượt; harness `codex` thì tự thử lại (6 request cho một lượt lỗi). Với lịch chạy tự động (scheduled runs) cần tính tới việc một lần lỗi tạm thời là mất lượt chạy.

### Agent `Ready=True` nhưng mọi lượt hỏi lỗi `404 … models/<tên> is not found` (✅ lab 11)

- **Nghĩa là gì:** Tên model viết sai; kagent không kiểm tên lúc biên dịch nên chỉ lộ khi gọi Google.
- **Nguyên nhân:** kagent không kiểm tra tên model trong ModelConfig — lỗi chỉ lộ ra khi gọi provider.
- **Cách sửa:** sửa `spec.model` (xem danh sách: `GET https://generativelanguage.googleapis.com/v1beta/models`), tạo Session mới.

### ModelProviderConfig không có condition, `MODELS` trống (✅ lab 11)

- **Nghĩa là gì:** CRD có nhưng chưa có controller xử lý ở bản 1.0.1.
- **Nguyên nhân:** kagent 1.0.1 **chưa có phần xử lý** ModelProviderConfig (CRD có, reconciler chưa) — PR #3752 đang mở.
- **Cách sửa:** chưa có; tạo ModelConfig bằng tay. Đánh giá lại khi lên bản có #3752.

### Agent harness `codex` lỗi `unexpected status 404 Not Found … /responses` (✅ lab 11)

- **Nghĩa là gì:** Codex chỉ dùng Responses API mà endpoint tương thích OpenAI của Gemini không có.
- **Nguyên nhân:** codex chỉ nói Responses API (`openAI.apiFormat: responses`); endpoint tương thích OpenAI của Gemini không có `/responses`.
- **Cách sửa:** dùng provider có Responses API (OpenAI, Azure…) hoặc gateway dịch được; harness `kagent` thì dùng `/chat/completions` bình thường.

### `kagent agent session delete --force` lỗi `session has an active checkpoint or idle lifecycle operation` (✅ lab 11, 2026-11-29)

- **Nghĩa là gì:** Ngay sau một lượt, Actor đang được suspend (ghi snapshot); xoá đúng lúc đó bị từ chối — đợi vài giây.
- **Triệu chứng:** `Error: delete Session: work is active or pending; stop active turns or use --force … resource conflict` — dù đã có `--force`; Session còn nằm lại `READY` trong `kagent agent session list`.
- **Nguyên nhân:** ngay sau một lượt, Session đang chạy thao tác vòng đời (suspend/checkpoint của Actor); xoá xung đột với thao tác đó. Thông báo lỗi gợi ý `--force` là gây hiểu nhầm.
- **Cách sửa:** đợi vài giây rồi xoá lại (lab 11 dùng hàm `del` thử 5 lần, cách 2 s; verify cũng thử lại).

### Agent `Compatible=False [ActorTemplateInvalid] runtime environment "SSL_CERT_FILE" conflicts with gateway trust` (✅ lab 12)

- **Nghĩa là gì:** Bạn đặt một biến môi trường mà kagent dành riêng để Actor tin CA của egress gateway.
- **Nguyên nhân:** Harness đặt trong `spec.env` một biến mà kagent dành cho trust bundle của egress gateway (`SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE`, `NODE_EXTRA_CA_CERTS`, `CURL_CA_BUNDLE`, `GIT_SSL_CAINFO`, `SSL_CERT_DIR`, `AWS_CA_BUNDLE`…).
- **Cách sửa:** bỏ biến đó khỏi Harness — `agents/agent-harness#environment-variables-on-an-actor`.

### Agent `ResolvedRefs=False` với `resolve Harness "<ns>/<ten>": not found` hoặc `WorkerPool "<ns>/<ten>" not found` (✅ lab 12, 51)

- **Nghĩa là gì:** Agent gọi tên một Harness hoặc WorkerPool không có trong cùng namespace.
- **Nguyên nhân:** `harnessRef` chỉ có `name`, luôn tìm trong namespace của Agent; Harness trỏ WorkerPool không tồn tại (reason `WorkerPoolNotFound`) — `workerPoolRef` cũng chỉ tìm trong namespace của Harness, nên namespace mới không mượn được `kagent-default` của namespace `kagent`. Mỗi lần chỉ báo lỗi đầu tiên.
- **Cách sửa:** tạo Harness trong cùng namespace với Agent; sửa `substrate.workerPoolRef`. Namespace mới chạy agent cần WorkerPool riêng (namespace gắn PodSecurity `privileged`) và credential policy — [chương 10](10-bao-mat.md#nhieu-doi), [lab 51](../labs/51-multi-namespace/) bước B, D.

### Agent `Ready` nhưng mọi lượt hỏi lỗi `403 Forbidden`; log `credential request denied: atespace not permitted for namespace` (✅ lab 51, 2026-12-01)

- **Nghĩa là gì:** Agent Substrate không cho agent của namespace này lấy API key trong Secret — kể cả Secret của chính namespace đó.
- **Triệu chứng:** ModelConfig kiểu OpenAI: `llm error response (code STREAM_ERROR): "OpenAI API error: 403 Forbidden"`, `TASK_STATE_FAILED`; Agent vẫn `Ready=True`. Hay gặp ở namespace mới, hoặc khi mượn ModelConfig của namespace khác.
- **Nguyên nhân:** `credentialProvider.namespacePolicies` (values của chart substrate) không có mục cho atespace (= namespace của Agent) với namespace chứa Secret.
- **Chẩn đoán:** `kubectl -n ate-system logs deploy/k8s-credential-provider --since=5m | grep 'credential request denied'` — dòng log ghi `atespace` và `namespace` bị từ chối.
- **Cách sửa:** thêm mục vào `credentialProvider.namespacePolicies` rồi `helm upgrade substrate … --reuse-values -f <file>` (~4 s). Danh sách **thay thế toàn bộ**: chép lại các mục cũ, sót là namespace khác bị `403`. Agent qua agentgateway có thể lỗi `403` vì lý do khác (mục agentgateway ở phần Giao diện và API) — [chương 04](04-model-va-provider.md#chia-se), [lab 51](../labs/51-multi-namespace/) bước B, C, E.

### Agent `ResolvedRefs=False … reference from namespace "<ns>" denied by allowedNamespaces` (✅ lab 51, 2026-12-01)

- **Nghĩa là gì:** Agent mượn ModelConfig hoặc RemoteMCPServer của namespace khác, nhưng bên cho mượn chưa cho phép namespace của Agent.
- **Triệu chứng:** `resolve ModelConfig "kagent/<tên>": reference from namespace "team-a" denied by allowedNamespaces` (hoặc `resolve RemoteMCPServer "kagent/kagent-tool-server": …`); Agent `Ready=False`.
- **Cách sửa:** ModelConfig/RemoteMCPServer tự tạo: đặt `spec.allowedNamespaces` (`from: All`, hoặc `Selector` kèm `selector`); `kagent-tool-server` của chart: Helm value `kagent-tools.remoteMCPServer.allowedNamespaces`. Mượn ModelConfig còn cần credential policy (mục trên). Thu hẹp lại **không** cắt agent đang dùng: Session mới vẫn chạy bằng revision cũ — [chương 04](04-model-va-provider.md#chia-se), [lab 51](../labs/51-multi-namespace/) bước E.

### Agent `ResolvedRefs=False … requires Namespace list/watch access` (✅ lab 51, 2026-12-01)

- **Nghĩa là gì:** Controller bị giới hạn namespace (`global.watchNamespaces`) nên không được xem nhãn của namespace để xét `allowedNamespaces.from: Selector`.
- **Triệu chứng:** `resolve ModelConfig "kagent/<tên>": observe source namespace "team-a" for allowedNamespaces.from=Selector: requires Namespace list/watch access …`.
- **Cách sửa:** ClusterRole cho `list`, `watch` Namespace và ClusterRoleBinding cho ServiceAccount `kagent/kagent-controller` (mẫu: [`05-namespace-reader.yaml`](../labs/51-multi-namespace/manifests/05-namespace-reader.yaml)); có hiệu lực sau vài giây, không cần khởi động lại — [lab 51](../labs/51-multi-namespace/) bước F.

### Agent mới tạo không có status nào (cột `READY` trống) (✅ lab 51, 2026-12-01)

- **Nghĩa là gì:** Không controller nào xử lý Agent này.
- **Nguyên nhân:** namespace của Agent không nằm trong `global.watchNamespaces` (Agent cũ ở namespace đó giữ nguyên status cuối, không ai cập nhật nữa); hoặc controller không chạy.
- **Chẩn đoán:** `kubectl -n kagent get cm kagent-controller -o jsonpath='{.data.controller\.yaml}' | grep -A5 watchNamespaces`.
- **Cách sửa:** thêm namespace vào `global.watchNamespaces` (Helm) — chart tạo Role cho controller và tool server trong namespace đó — [lab 51](../labs/51-multi-namespace/) bước F.

### Agent `ResolvedRefs=False` khi dùng prompt từ ConfigMap hoặc Go template (✅ lab 13)

- **Nghĩa là gì:** System prompt lấy từ ConfigMap bị thiếu, sai tên, hoặc prompt template viết sai cú pháp.
- **Triệu chứng và nguyên nhân** (`ReferenceResolutionFailed`): `resolve systemPromptFrom: ConfigMap "…" does not contain key "…"` (sai key) · `ConfigMap "…" not found` (sai tên) · `error calling include: prompt template "<cm>/<key>" not found, available: [<cm>/<key> …]` (sai `include`, có liệt kê key có thật) · `parse system message template: … unclosed action` (sai cú pháp Go template).
- **Cách sửa:** sửa theo message; ConfigMap phải cùng namespace và được khai trong `promptTemplate.dataSources` — `agents/system-prompts#troubleshooting`.

### Sửa AgentTemplate nhưng agent vẫn trả lời như cũ (✅ lab 13)

- **Nghĩa là gì:** Session cũ dùng revision cũ; revision mới chỉ áp cho Session mở sau.
- **Nguyên nhân:** Session ghim revision lúc tạo — cả khi sửa AgentTemplate lẫn ConfigMap chứa prompt
- **Cách sửa:** tạo Session mới (revision mới sẵn sàng sau 4–20 s) — `operations/debug#an-edit-to-an-agenttemplate-has-no-effect`

### `kagent agent session create` báo `FailedPrecondition … Agent does not have a ready prepared revision` (✅ 2026-11-29)

- **Nghĩa là gì:** Agent chưa có revision sẵn sàng (đang dựng golden snapshot hoặc có condition hỏng) — hoặc bạn gõ sai tên agent.
- **Nguyên nhân:** Agent chưa Ready (đang dựng golden snapshot, hoặc condition hỏng) — **hoặc không tồn tại**: gõ sai tên agent cũng nhận đúng câu này, không phải `NotFound`.
- **Cách sửa:** `kubectl -n kagent get agents.api.kagent.dev` kiểm tra tên; agent có thật thì chờ `kubectl wait --for=condition=Ready`.

### Lượt hỏi lỗi `Error 429 … Quota exceeded for metric: …generate_content_free_tier_requests, limit: 15` (✅ lab 20, 2026-11-30)

- **Nghĩa là gì:** Đã vượt hạn mức của key miễn phí: 15 request mỗi phút (và 500 request mỗi ngày) cho mỗi model.
- **Nguyên nhân:** key Gemini free tier giới hạn 15 request/phút cho mỗi model. Một lượt của agent có tool gọi model nhiều lần (mỗi vòng gọi tool là một request); khi tool lỗi mà agent tự thử lại liên tục thì một lượt đã đủ vượt quota. Runtime không retry → task `FAILED`.
- **Cách sửa:** chờ hết cửa sổ một phút rồi gửi lại (các lab 2x/3x: hàm `ask` tự chờ 60 s, thử tối đa 4 lần); dặn agent trong system prompt "mỗi tool gọi một lần, lỗi thì báo rồi dừng"; dùng key trả phí cho tải thật.
- **Quota theo ngày (✅ 30/11):** free tier còn giới hạn **500 request/ngày mỗi model** (`… requests per day limit exceeded … retry in 11h…`). Một ngày chạy nhiều vòng lab là hết. Mỗi model có quota riêng → đổi model mặc định: `GEMINI_MODEL=gemini-3.1-flash-lite ./scripts/kagent-setup.sh` (giữ biến này khi chạy lại setup), hoặc chờ reset, hoặc dùng key trả phí. Quota ngày reset lúc 0 giờ giờ Thái Bình Dương (15:00 giờ VN): thông báo `retry in 3h50m…` lúc 11:10 trỏ đúng mốc đó (lab 35, 30/11).
- **Lượt hỏng vẫn để lại tin nhắn trong lịch sử (✅ lab 35, 30/11):** sau 9 lượt lỗi 429, lượt thành công đầu tiên trả lời **dồn** mọi tin nhắn chưa được trả lời (`OK 6` ×4, `OK tren node khac` ×4…). Gửi lại sau lỗi làm tin nhắn lặp trong Session — với tác vụ có tác dụng phụ, nên tạo Session mới (hàm `ask` của lab) thay vì gửi lại trong Session cũ (`noi`).

## MCP / Tools / Skills

### Agent trả lời bình thường nhưng không dùng được tool của một MCP server (✅ lab 21, 2026-11-30)

- **Nghĩa là gì:** Ở lượt này Actor không kết nối được tới MCP server nên bỏ cả toolset — không báo gì cho bạn.
- **Triệu chứng:** Agent `Ready`, không lỗi nào tới người gọi; model nói không có tool đó — ✅ lab 21: model còn **bịa** là đã gọi tool.
- **Nguyên nhân:** mỗi lượt agent kết nối lại các MCP server; server không trả lời thì bị **bỏ qua** cho lượt đó. Log Worker có `failed to discover MCP tools; omitting toolset for this invocation` kèm lỗi (`no such host`, `connection refused`, timeout, `401`/`403`, `MCP token passthrough requires a caller bearer token`). Hay gặp: URL dùng tên Service ngắn (sandbox không phân giải được — phải `…svc.cluster.local`). ✅ lab 21: URL `lab21-mcp.lab21` → RemoteMCPServer vẫn `Accepted=True` (controller chạy trong pod nên phân giải được) nhưng worker báo `lookup lab21-mcp.lab21 … no such host` và bỏ toolset.
- **Cách sửa:** `kubectl logs -n kagent -l ate.dev/worker-pool=kagent-default --tail=-1 | grep "omitting toolset"`; sửa `spec.url` hoặc credential; sửa RemoteMCPServer/AgentTemplate thì tạo Session mới — `operations/debug#missing-mcp-tools`, [lab 21](../labs/21-remote-mcp-server/) bước D.

### Tên tool trong binding viết sai: Agent vẫn `Ready`, tool không bao giờ được gọi (✅ lab 21, 2026-11-30)

- **Nghĩa là gì:** Bạn chọn một tool không có trên MCP server; kagent không đối chiếu nên tool đó lặng lẽ biến mất.
- **Nguyên nhân:** kagent phân giải server nhưng không đối chiếu tên tool với `status.discoveredTools`. ✅ lab 21: `Ready=True`, không warning; tool sai tên lặng lẽ biến mất, agent chỉ còn tool built-in.
- **Cách sửa:** chép tên từ `kubectl get remotemcpserver <ten> -o jsonpath='{.status.discoveredTools[*].name}'` — `examples/documentation-agent`, [lab 21](../labs/21-remote-mcp-server/) bước C.

### Agent gắn skill nguồn `git`/`bucket.s3` không Ready, `GoldenActorCrashed` (✅ lab 23, 2026-11-30)

- **Nghĩa là gì:** Actor dựng golden snapshot không có egress nên không tải được skill từ git/S3.
- **Nguyên nhân:** Actor dựng golden snapshot không có egress policy nên bị chặn tải nguồn (kagent#3435 chưa merge ở 1.0.1; phía Substrate đã bật preview `GoldenEgressPolicy` trên homelab). ✅ lab 23: `fatal: unable to access 'https://github.com/…': Could not resolve host`.
- **Cách sửa:** dùng nguồn `oci` pin digest — `_assets/snippets/artifact-sources.md`

### Agent có skill/plugin kẹt `Ready=False [ActorTemplatePending]` (✅ lab 23, 2026-11-30)

- **Nghĩa là gì:** Skill hoặc plugin không tải hay mở được khi dựng golden snapshot.
- **Nguyên nhân:** skill/plugin không tải được khi dựng golden snapshot; condition không nêu tên skill (✅ lab 23: digest sai thì lý do `could not pull image …@sha256:0000…` nằm ngay trong message của `Ready`; plugin Claude-format và >10.000 entry thì phải đọc log). Log Worker có `materialize …`: `401 Unauthorized` (registry cần credential), `x509` (TLS), `SKILL.md is required`, `symlink … escapes artifact root`, `artifact contains more than 10000 filesystem entries`, `plugin is Claude-format; …`.
- **Cách sửa:** `kubectl logs -n kagent -l ate.dev/worker-pool=kagent-default --tail=200 | grep -i materialize`; build image cho đúng kiến trúc node (`--platform`), registry public hoặc cấp credential cho Worker — `examples/skills#troubleshoot-a-skill-that-does-not-load`, [lab 23](../labs/23-skills-plugins/) bước F.

### Lượt hỏi dừng ở `Input required to continue this Session.` (✅ lab 24, 2026-11-30)

- **Nghĩa là gì:** Agent đang chờ bạn duyệt tool hoặc trả lời câu hỏi, nhưng CLI không gửi được câu trả lời HITL.
- **Nguyên nhân:** agent dừng chờ duyệt tool (`requireApproval`) hoặc hỏi lại (`ask_user`), mà client không bật extension HITL (CLI không hỗ trợ) → không có `id` để trả lời, task kẹt `INPUT_REQUIRED`.
- **Cách sửa:** gửi lại lượt đó từ client có header `A2A-Extensions: https://kagent.dev/extensions/hitl/v1` (grpcurl, UI); agent chạy tự động thì `disableAskUser` — `agents/human-in-the-loop#client-support`, [lab 24](../labs/24-human-in-the-loop/). ✅ lab 24: CLI in câu pause (câu mặc định của ADK, khác docs) rồi `Input required…`, task `INPUT_REQUIRED`; grpcurl có header duyệt/từ chối được.

### Task lỗi `output_validation_failed: …` (✅ lab 25, 2026-11-30)

- **Nghĩa là gì:** Câu trả lời không khớp JSON schema bạn yêu cầu (structured output).
- **Nguyên nhân:** agent có `outputSchema` trả lời không khớp schema (`does not conform`), không phải JSON, dừng sớm, không có kết quả, hoặc đã chuyển lượt cho subagent (`root agent produced no result artifact`). Không có fallback về text.
- **Cách sửa:** prompt mô tả đúng JSON cần trả; không gắn subagent nhận hội thoại cho agent có schema — `agents/structured-output#answers-that-fail-validation`, [lab 25](../labs/25-structured-output/). ✅ lab 25: `root agent output does not conform to its schema`; với Gemini câu trả lời sai schema vẫn vào lịch sử Session (qua tool `set_model_response`) dù task lỗi.

### Tool `shell` của kagent-tool-server trả kết quả vô nghĩa khi lệnh có `|` (✅ lab 20, 2026-11-30)

- **Nghĩa là gì:** Tool `shell` chạy thẳng một chương trình, không qua shell, nên dấu `|` không có tác dụng.
- **Nguyên nhân:** image `kagent-tools` là distroless — có `kubectl`, không có `sh`, `wc`, `ls`; tool `shell` chạy thẳng chương trình, không qua shell, nên pipe/redirect không có tác dụng (`kubectl get secrets -A --no-headers | wc -l` → agent trả `0`).
- **Cách sửa:** gọi một lệnh `kubectl` đơn, không pipe; xử lý output ở phía model. Lưu ý thêm: agent có cả built-in `bash` (trong sandbox, **không** có `kubectl`) lẫn `shell` (trên tool server, quyền cluster-admin mặc định) — model có thể chọn nhầm; nói rõ tên tool trong prompt.

### Agent không gọi được tool MCP dù RemoteMCPServer `Accepted=True` và Agent `Ready=True` (✅ lab 21, 2026-11-30)

- **Nghĩa là gì:** Controller phân giải được địa chỉ server nhưng sandbox thì không (tên Service ngắn), hoặc tên tool viết sai.
- **Triệu chứng:** agent trả lời như đã dùng tool (có khi còn bịa), log worker: `failed to discover MCP tools; omitting toolset for this invocation` … `lookup <ten-ngan> … no such host`; hoặc tool vắng mặt hoàn toàn.
- **Nguyên nhân:** (1) URL tên ngắn `svc.ns` — controller (pod) phân giải được nên `Accepted=True`, sandbox thì không; ví dụ `examples/documentation-agent` của docs dùng tên ngắn. (2) Tên tool trong binding viết sai — không condition nào báo.
- **Cách sửa:** URL đầy đủ `…svc.cluster.local`; kiểm bằng cách hỏi agent liệt kê tên tool nó gọi được.

## Sandbox

### SandboxTemplate không bao giờ Ready (📄)

- **Nghĩa là gì:** Thiếu image guest của kagent nên SandboxTemplate không dựng được golden snapshot.
- **Nguyên nhân:** chưa đặt `config.sandboxes.guestImage`
- **Cách sửa:** đặt guest image pin digest **đúng release** — `sandboxes/templates`

### SandboxTemplate `Ready=False [ActorTemplateRetrying]` (✅ lab 33, 2026-11-30)

- **Nghĩa là gì:** Không kéo được image công cụ của SandboxTemplate; kagent thử lại thưa dần.
- **Triệu chứng:** message kiểu `golden build failed (GoldenActorCrashed), retry 1 at …`; thử lại sau 15 s, 1 phút, 4 phút, rồi mỗi 10 phút.
- **Nguyên nhân:** Worker không kéo được image tools (sai digest, registry riêng), hoặc image không hợp yêu cầu (người dùng không ghi được `/data`).
- **Cách sửa:** kiểm image và quyền kéo của node — `sandboxes/templates`, [lab 33](../labs/33-sandbox/) bước I. ✅ lab 33: digest giả → `golden build failed (GoldenActorCrashed): could not pull image docker.io/library/python@sha256:0000…`.

### Lệnh trong Sandbox báo `Name or service not known` / `Could not resolve host` (✅ lab 34, 2026-11-30)

- **Nghĩa là gì:** Sandbox phân giải DNS một đích chưa được EgressPolicy cấp, nên không tra được tên.
- **Nguyên nhân:** Sandbox không có mạng ra ngoài; đích không được EgressPolicy nào cấp thì **không phân giải được tên** (lỗi DNS, không phải lỗi HTTP). Host redirect cũng cần được cấp. ✅ lab 34: `pip` báo `NameResolutionError` rồi `No matching distribution`; gắn policy xong thì `pip install` chạy được ngay trên Sandbox đang chạy.
- **Cách sửa:** tạo EgressPolicy và thêm vào `spec.egressPolicyRefs` của SandboxTemplate (áp dụng ngay cho Sandbox đang chạy) — `sandboxes/about#network-access`, [lab 34](../labs/34-egress-policy/) bước C.

### Lệnh trong Sandbox treo `DeadlineExceeded`, suspend/resume kẹt `Runtime operation is pending` sau khi một tiến trình vượt RAM (✅ lab 33, 2026-11-30)

- **Nghĩa là gì:** Một chương trình ăn quá 1 GiB RAM làm hỏng cả Sandbox, không chỉ chương trình đó.
- **Triệu chứng:** tiến trình cấp phát quá `config.sandboxes.memory` (mặc định 1Gi) → `wait interrupted … rpc error` (`Unavailable`/ `DeadlineExceeded`); sau đó **mọi** lệnh mới của Sandbox treo 30 s rồi `DeadlineExceeded`, `kagent sandbox suspend/resume` báo `Runtime operation is pending; retry the lifecycle request`, upload lỗi `ingress failed` — `get` vẫn có thể hiện `READY`.
- **Nguyên nhân:** vượt RAM làm hỏng cả Sandbox (Actor), không chỉ giết tiến trình như trên máy thường.
- **Cách sửa:** xoá Sandbox đó, tạo cái mới; chạy việc nặng trong Sandbox riêng, giới hạn bộ nhớ ngay trong chương trình.

### Sandbox kẹt `RUNTIME_STATE_CREATING` (`Runtime operation is pending`) (✅ lab 33, 2026-11-30)

- **Nghĩa là gì:** Worker hết chỗ: mỗi Actor (hay Sandbox) đang chạy giữ 1 CPU / 1 GiB, máy nhỏ chỉ chạy được 2 cùng lúc.
- **Nguyên nhân (đo):** Worker không còn chỗ. Mỗi Actor (Sandbox hay Session của agent) giữ 1 CPU / 1Gi; một Worker trên node ~2,95 CPU / 2,9 GB chỉ **chạy** được 2 Actor cùng lúc — tạo 4 Sandbox liên tiếp: 2 `READY`, 2 kẹt `CREATING` (`create` báo `Sandbox operation failed`). Actor suspend không chiếm chỗ. Sandbox do agent tạo trong một lượt hỏng (429/503) **không** bị xoá cùng Session, nên lượt thử lại thấy Worker đã đầy và agent báo không chạy được code.
- **Cách sửa:** xoá Sandbox không dùng (`kagent sandbox list` / `delete`) trước khi thử lại; tăng số Worker (lab 35) hoặc giảm `config.sandboxes.cpu`/`memory`.

## Egress

### Agent không tới được một đích (`blocked`), không có lỗi nào nói lý do (✅ lab 34, 2026-11-30)

- **Nghĩa là gì:** Đích đó chưa được cấp egress; bị chặn ngay ở bước phân giải DNS nên không có log nào.
- **Nguyên nhân:** egress mặc định chặn; đích không nằm trong tập suy ra từ revision và không có EgressPolicy nào cấp.
- **Docs nói:** request bị chặn có dòng `http.status=403`, `reason=Authorization` trong log `atenet-egress` (container `agentgateway`). **Thực tế (lab 34):** bản cài bật `--dns-egress-policy=enforce-in-atunnel` (args của `ate-controller`) → đích không được phép bị chặn ngay ở bước phân giải tên, request không tới gateway, **không có dòng log nào** (atelet/Worker cũng không ghi). Đích được phép thì gateway có hàng chục dòng về host đó.
- **Cách sửa:** thấy `Name or service not known` / `NameResolutionError` trong Actor = đích chưa được cấp; kiểm `EgressPoliciesApplied` của Agent/SandboxTemplate và lấy AgentTemplate + EgressPolicy làm nguồn sự thật (policy của Actor không đọc được bằng `kubectl`). `503` từ gateway là lỗi cài đặt — `networking-and-egress#diagnose-a-denied-request`, [lab 34](../labs/34-egress-policy/) bước G.

### `EgressPoliciesApplied=False` nhưng Agent vẫn `Ready` (✅ lab 34, 2026-11-30)

- **Nghĩa là gì:** EgressPolicy viết sai; agent vẫn chạy nhưng không có quyền egress mới.
- **Nguyên nhân:** `EgressPolicyNotFound` (policy không tồn tại/ở namespace khác), `InvalidEgressPolicy` (Secret/key thiếu, tên trong `egressPolicyRefs` sai định dạng — cả danh sách bị thu hồi), `EgressGrantConflict` (hai policy khác Secret/prefix cho cùng origin + header, hoặc vượt 256 rule).
- **Cách sửa:** sửa theo message của condition; condition này độc lập với `Ready` — `agents/egress-policies#troubleshoot-a-grant`.

### Credential không được chèn (đích nhận placeholder hoặc không có header) (✅ lab 34, 2026-11-30)

- **Nghĩa là gì:** Egress gateway chỉ thay placeholder trong header bạn gửi; không gửi header thì không có gì để thay.
- **Nguyên nhân:** gateway chỉ **thay** header client đã gửi, không thêm header thiếu; chỉ thay trên kết nối nó chấm dứt TLS và khi có credential provider. Client cũng phải tin CA của gateway (biến môi trường CA mà mọi Actor được cấp).
- **Cách sửa:** gửi header với giá trị giữ chỗ (`kagent-credential-injected`) — `agents/egress-policies#inject-a-credential`. ✅ lab 34: có header giữ chỗ → đích nhận `Bearer <Secret>`; không gửi header → đích không nhận gì.

## Substrate

### Lượt hỏi lỗi `input was not accepted; retry after the session becomes available` (hoặc `actor "…" request timed out`) (✅ lab 35, 2026-11-30)

- **Nghĩa là gì:** Không có Worker nào nhận Actor (WorkerPool 0 Worker hoặc hết chỗ) — hoặc agent BYO nghe nhầm cổng.
- **Nguyên nhân:** WorkerPool không còn Worker nhận Actor (hết slot, scale về 0, Worker đang khởi động). ✅ lab 35: pool 0 Worker → lượt chờ 60 s rồi `Error: invoke Session: input was not accepted; retry after the session becomes available` (docs tả câu `request timed out`). Không có log nào nói tới capacity (`no_capacity` chỉ là metric); lượt bị từ chối, không xếp hàng.
- **Cách sửa:** tăng `replicas` của WorkerPool (`kubectl scale workerpool …`), theo dõi `ate_workerpool_workers{state="at_capacity"}` — `operations/tune-agent-substrate#recognize-an-undersized-pool`, [lab 35](../labs/35-workerpool-sandbox-class/) bước D.

### Tạo schedule nhưng không có execution nào, `nextExecutionTime` trống (✅ lab 28, 2026-11-30)

- **Nghĩa là gì:** `request_id` đã dùng rồi (kể cả cho schedule đã xoá), nên kagent trả lại schedule cũ thay vì tạo mới.
- **Nguyên nhân:** `request_id` đã dùng cho một schedule trước đó (kể cả schedule **đã xoá**): `CreateScheduledRun` idempotent theo `request_id`, trả lại schedule cũ (đã xoá mềm, `next: null`) thay vì tạo mới; `TriggerScheduledRun` cũng trả lại execution cũ.
- **Cách sửa:** mỗi schedule một `request_id` mới (lab 28 gắn hậu tố giờ chạy); kiểm `deletedAt` bằng `GetScheduledRun` — [lab 28](../labs/28-scheduled-runs/) (vòng 2).

### Actor `ACTOR_STATE_CRASHED`, Session không trả lời nữa (✅ lab 28, 2026-11-30)

- **Nghĩa là gì:** Worker sập khi Actor đang chạy lượt; kagent không tự sửa — phải gọi `RevertSession` để quay về snapshot gần nhất.
- **Nguyên nhân:** node/Worker mất khi Actor đang chạy lượt (node auto-upgrade, spot bị thu hồi, scale-down pool, xoá pod cưỡng bức). kagent không tự hồi phục.
- **Cách sửa:** `grpcurl -plaintext -d '{"sessionId":"<id>"}' localhost:8083 kagent.api.v1.SessionService/RevertSession` (khôi phục snapshot bền gần nhất); báo `FAILED_PRECONDITION` thì tạo Session mới — `operations/operational-considerations#node-operations`, [lab 28](../labs/28-scheduled-runs/) bước H. ✅ lab 28: xoá cưỡng bức pod Worker giữa execution → Actor `CRASHED`, execution kẹt `RUNNING` quá hạn; `RevertSession` → Session `READY`, Actor chạy lại.

### WorkerPool `RESOLVED=False` / Worker không lên khi đổi sandbox class (✅ lab 35, 2026-11-30)

- **Nghĩa là gì:** Sandbox class của WorkerPool, image Worker và SandboxConfig không khớp nhau.
- **Nguyên nhân:** class của pool, image Worker và SandboxConfig không khớp: thiếu SandboxConfig (`SandboxConfigNotFound`, `DefaultConfigNotFound`), image build cho class khác (Worker không bao giờ đăng ký), hoặc ActorTemplate khác class (`unsupported sandbox class`, `WorkerPoolNotFound`).
- **Cách sửa:** đặt cùng class ở cả ba chỗ; `microvm` cần `ate-setup deploy sandboxconfig --sandbox-classes=microvm` — snapshot không chuyển được giữa các class — `operations/tune-agent-substrate#diagnose-a-class-mismatch`, [lab 35](../labs/35-workerpool-sandbox-class/) bước E. ✅ lab 35: pool `microvm` không có SandboxConfig → `Resolved=False [DefaultConfigNotFound]`; đặt `configRef` tới tên không tồn tại → `[SandboxConfigNotFound]`; pool không tạo pod nào.

### Agent BYO `Ready` nhưng lượt hỏi lỗi `input was not accepted` (docs: `Connect: tunnel failed`) (✅ lab 32, 2026-11-30)

- **Nghĩa là gì:** Agent BYO nghe nhầm cổng (không phải 80); cổng 8081 vẫn trả lời "sẵn sàng" nên Agent trông vẫn khoẻ.
- **Nguyên nhân:** image phục vụ A2A gRPC ở cổng khác 80 (hoặc chỉ JSON-RPC); probe `/readyz` ở 8081 vẫn trả lời nên Agent vẫn Ready. ✅ lab 32: lượt hỏi lỗi sau 30 s với `input was not accepted; retry after the session becomes available` — không nhắc cổng; cùng câu này cũng gặp khi pool không còn Worker (lab 35), nên phải xem cả cấu hình image lẫn WorkerPool.
- **Cách sửa:** phục vụ `lf.a2a.v1.A2AService` qua gRPC ở `127.0.0.1:80` (helper Go: `Port: cmp.Or(runtime.Port, "80")`) — `agents/bring-your-own-agent#the-a2a-contract`, [lab 32](../labs/32-byo-agent/) bước F.

### Xoá namespace xong, `kubectl ate get actor-template -A` vẫn còn ActorTemplate của atespace đó (✅ lab 51, 2026-12-01)

- **Nghĩa là gì:** Agent Substrate dọn ActorTemplate của atespace đã xoá theo chu kỳ, không ngay lúc xoá namespace.
- **Cách sửa:** không cần làm gì — lab 51: còn ở giây thứ 21, hết trước phút thứ 2 sau khi xoá namespace. Snapshot của atespace đó trong kho S3 có được dọn không thì chưa kiểm.

## Giao diện và API

### Gọi A2A bị từ chối `this version is not supported: requested "0.3", served "1.0"` (✅ lab 42, 2026-12-01)

- **Nghĩa là gì:** Lời gọi A2A thiếu header báo phiên bản giao thức, nên controller coi là client đời cũ.
- **Triệu chứng:** gRPC `Code: FailedPrecondition`; HTTP JSON-RPC `{"code":-32009,…}`. Gọi tên phương thức kiểu cũ `message/send` thì `-32601 method not found`.
- **Nguyên nhân:** mọi lời gọi A2A tới kagent 1.0 phải có `A2A-Version: 1.0`; thư viện A2A tự gửi, lệnh tự ghép (grpcurl, curl) thì không.
- **Cách sửa:** thêm `-H 'A2A-Version: 1.0'`; dùng tên phương thức A2A 1.0 (`SendMessage`, `GetTask`…) — `examples/a2a-agents#about-the-kagent-a2a-service`, [lab 42](../labs/42-a2a-grpc-api/).

### Gửi tin vào Session báo `resource conflict` (✅ lab 42, 43, 2026-12-01)

- **Nghĩa là gì:** Session đang chạy dở một lượt; mỗi Session chỉ chạy một lượt (task) một lúc.
- **Triệu chứng:** A2A gRPC `FailedPrecondition` `resource conflict` (lý do `UNSUPPORTED_OPERATION`); MCP `invoke_agent` báo `resource conflict`; CLI `Error: invoke Session: resource conflict`; xoá Session lúc đó báo `session has an active task or checkpoint: resource conflict`.
- **Nguyên nhân:** lượt trước chưa xong (thường gặp khi gửi với `returnImmediately` / extension tasks / `--push-url` rồi gửi tiếp ngay).
- **Cách sửa:** chờ lượt trước xong (`GetTask`, `SubscribeToTask`, `tasks/get`), huỷ nó (`CancelTask`, `tasks/cancel`), hoặc dùng Session khác. Một lượt đang `INPUT_REQUIRED` thì **không** chặn tin mới — nhưng tin mới mở lượt khác và bỏ lại lượt đang chờ ([lab 43](../labs/43-kagent-mcp-server/)).

### Tạo checkpoint báo `snapshot for the expected task is not ready` (✅ lab 30, 43, 2026-12-01)

- **Nghĩa là gì:** Lượt vừa xong chưa kịp được ghi snapshot, nên chưa có gì để ghim.
- **Nguyên nhân:** checkpoint ghim snapshot mà Actor ghi khi suspend sau lượt; gọi ngay sau lượt thì snapshot chưa xong.
- **Cách sửa:** thử lại sau khoảng 1 giây (cùng `request_id` — gọi lặp là an toàn). Lỗi `conversation advanced beyond the expected task` thì khác: Session đã đi tiếp, hoặc bạn đưa ID `v1.…` của MCP tasks thay vì task ID của A2A — [lab 43](../labs/43-kagent-mcp-server/) (hàm `ck`).

### Xoá checkpoint báo `Checkpoint not found` dù `get` vẫn thấy (✅ lab 43, 2026-12-01)

- **Nghĩa là gì:** Còn một Session được fork từ checkpoint đó; kagent không cho xoá nhưng báo sai là "không tìm thấy".
- **Triệu chứng:** MCP `delete_session_checkpoint` → `Checkpoint not found` (`kagent.dev/error-code: not_found`); gRPC `DeleteCheckpoint` → `NotFound`; `get_session_checkpoint` vẫn trả `CHECKPOINT_STATE_READY`.
- **Cách sửa:** xoá các Session fork từ checkpoint trước, rồi xoá checkpoint. Phần Clean up của `examples/agents-via-mcp` không nhắc bước này — [lab 43](../labs/43-kagent-mcp-server/) bước F.

### MCP `tasks/get` báo `-32021 tasks capability required but not declared by client` (✅ lab 43, 2026-12-01)

- **Nghĩa là gì:** Server MCP của kagent không giữ trạng thái, nên mỗi request phải tự nói lại là client hỗ trợ tasks.
- **Cách sửa:** lặp lại `"_meta": {"io.modelcontextprotocol/clientCapabilities": {"extensions": {"io.modelcontextprotocol/tasks": {}}}}` trong **mọi** request `tools/call`, `tasks/get`, `tasks/update`, `tasks/cancel` — [lab 43](../labs/43-kagent-mcp-server/) bước D.

### Agent qua agentgateway: lượt lỗi `OpenAI API error: 403 Forbidden`, rồi mọi lượt sau cũng lỗi (✅ lab 44, 2026-12-01)

- **Nghĩa là gì:** Prompt guard của gateway chặn một tin có thông tin cá nhân; tin đó nằm lại trong transcript nên mỗi lượt sau gửi lại và bị chặn tiếp.
- **Triệu chứng:** `llm error response (code STREAM_ERROR): "OpenAI API error: 403 Forbidden"`, task `TASK_STATE_FAILED`; người dùng không thấy lý do (câu `rejection` của guard không tới agent). Agent có email trong system prompt hỏng ngay lượt đầu.
- **Nguyên nhân:** guard `reject` xét system prompt, tin nhắn **và** kết quả tool (agentgateway 1.7.0 mặc định gồm `toolOutput`); transcript của Session chỉ thêm, không xoá lượt hỏng.
- **Cách sửa:** đổi guard sang `mask` (Session hỏng chạy lại ngay), hoặc tạo Session mới; xem log gateway (`http.status=403 protocol=llm`) — `examples/agentgateway`, [lab 44](../labs/44-agentgateway/).

### `kagent apply` báo `parse Agent manifest "…": … unknown field "…"` với file hợp lệ (✅ lab 41, 2026-12-01)

- **Nghĩa là gì:** File là Harness/ModelConfig/… — `kagent apply` chỉ nhận Agent và AgentTemplate, nhưng thông báo lỗi không nói vậy.
- **Cách sửa:** dùng `kubectl apply -f` cho mọi kiểu khác — [lab 41](../labs/41-cli-tui/) bước D.

### CLI báo `unsupported output format "yaml": must be table or json` (✅ lab 41, 2026-12-01)

- **Nghĩa là gì:** CLI 1.0.1 chỉ in được bảng hoặc JSON, dù phần kiểm cấu hình liệt kê cả `yaml`.
- **Cách sửa:** `-o json` (cần YAML thì `kagent … -o json | yq -P`, hoặc `kubectl get … -o yaml` với resource Kubernetes) — [lab 41](../labs/41-cli-tui/) bước A.

### Đăng ký callback báo `push URL must be an absolute HTTPS URL without credentials (HTTP requires push.allowHttp)` (✅ lab 42, 2026-12-01)

- **Nghĩa là gì:** Mặc định kagent chỉ gọi ngược tới URL HTTPS công khai.
- **Nguyên nhân:** `config.push.allowHttp=false`; URL trỏ địa chỉ nội bộ (`10.x`, `127.0.0.1`, Service trong cluster) **vẫn đăng ký được** nhưng bị chặn lúc giao — log controller: `push delivery attempt failed … resolves to a blocked address range`.
- **Cách sửa:** dùng URL HTTPS công khai; muốn gọi webhook trong cluster thì bật **cả hai** `config.push.allowHttp=true` và `config.push.allowPrivateNetworks=true` (Service trong cluster là địa chỉ nội bộ) — `examples/a2a-agents#secure-callback-deliveries`, [lab 42](../labs/42-a2a-grpc-api/) bước J, O.

### Bên nhận callback nhận cùng một callback nhiều lần (✅ lab 42, 2026-12-01)

- **Nghĩa là gì:** kagent coi lần giao là hỏng và thử lại.
- **Nguyên nhân:** bên nhận trả mã khác `2xx` — kể cả `302` (kagent không đi theo chuyển hướng) — hoặc trả lời chậm hơn `config.push.sendTimeout` (mặc định `5s`). Log controller: `push notification endpoint returned non-success status: …` hoặc `send push notification: Post "…": context deadline exceeded`.
- **Cách sửa:** đăng ký đúng URL cuối (không chuyển hướng), trả `2xx` ngay rồi xử lý sau; vẫn phải chịu được giao lặp, lệch thứ tự (đọc lại bằng `GetTask`) — [lab 42](../labs/42-a2a-grpc-api/) bước O.

### Phơi giao diện web bằng `ui.httpRoute` theo ví dụ docs nhưng không vào được (✅ lab 40 — render, 2026-12-01)

- **Nghĩa là gì:** HTTPRoute được tạo nhưng không trỏ tới service nào.
- **Nguyên nhân:** chart 1.0.1 để `ui.httpRoute.rules` rỗng theo mặc định; ví dụ của docs chỉ đặt `parentRefs` và `hostnames` → `spec.rules:` rỗng, không có `backendRefs`.
- **Cách sửa:** khai ít nhất một rule, ví dụ `--set 'ui.httpRoute.rules[0].matches[0].path.type=PathPrefix' --set 'ui.httpRoute.rules[0].matches[0].path.value=/'` — chart tự điền backend `kagent-ui:8080` ([lab 40](../labs/40-ui/) bước H).

### CLI `kagent -n <namespace> …` lỗi `services "kagent-controller" not found` (✅ lab 51, 2026-12-01)

- **Nghĩa là gì:** Cổng 8083 trên máy bạn đang trống nên CLI tự mở port-forward — nhưng tìm Service `kagent-controller` trong namespace của `-n` thay vì `kagent`.
- **Cách sửa:** giữ một port-forward cố định ở terminal riêng: `kubectl -n kagent port-forward svc/kagent-controller 8083:8083` — [lab 51](../labs/51-multi-namespace/) Chuẩn bị.

### Ở `trusted-proxy`: CLI, giao diện hoặc grpcurl báo `Unauthenticated` · `invalid credentials` (✅ lab 50, 2026-12-01)

- **Nghĩa là gì:** Controller đòi bearer token mà lời gọi không có (hoặc có hai).
- **Nguyên nhân và cách sửa:**
  - CLI `kagent`: không có chỗ khai token → không dùng được ở chế độ này; dùng giao diện qua cổng đăng nhập, hoặc chương trình tự gửi token.
  - Giao diện web mở thẳng (không qua oauth2-proxy): gRPC-web không mang token → `Grpc-Status: 16`; mở qua oauth2-proxy.
  - grpcurl: `-H` gửi header vào **cả** reflection lẫn lời gọi; nếu đã có `-reflect-header 'Authorization: …'` thì reflection nhận hai header `Authorization` → `failed to query for service descriptor … invalid credentials`. Dùng `-rpc-header` cho lời gọi, `-reflect-header` cho reflection.
  - Token không có claim `userIdClaim` lẫn `sub` (ví dụ chỉ có `name`), hoặc đã hết hạn (`exp`), cũng bị từ chối.
- **Nguồn:** [lab 50](../labs/50-auth-identity/) bước E, [chương 10](10-bao-mat.md#mat-phang-nguoi-dung).

### Đổi `config.server.auth.mode` xong, Session cũ biến mất (✅ lab 50, 2026-12-01)

- **Nghĩa là gì:** Session vẫn còn trong database, nhưng không ai còn là "người tạo" của nó nữa.
- **Nguyên nhân:** người tạo được lưu kèm chế độ: `insecure` lưu nguyên chuỗi `X-User-Id`; `trusted-proxy` lưu `base64("trusted-proxy:").base64(danh tính)`; ServiceAccount lưu `base64("kubernetes:<authority>").base64(UID)`. Cùng một người ở hai chế độ là hai danh tính khác nhau.
- **Cách sửa:** chọn chế độ từ đầu. Cần lấy lại: quay về `insecure` và khai `X-User-Id` bằng đúng mã mờ cũ (`ListSessions` với `allCreators: true` cho thấy `creator`), hoặc xoá Session theo người tạo — [lab 50](../labs/50-auth-identity/) bước E, G.
