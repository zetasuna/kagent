# Lab 51 — Nhiều namespace

> Trạng thái: ✅ xong (vòng 1 sạch; Helm values đã trả nguyên, `team-a`/`team-b` đã xoá) · Ngày: 2026-12-01 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: **mock LLM của [lab 42](../42-a2a-grpc-api/)** — không gọi model thật · **Lab tạo namespace `team-a` gắn PodSecurity `privileged` (người dùng cho phép tạm), đổi tạm Helm values của kagent và Agent Substrate rồi trả lại**

## Mục tiêu

- Chuẩn bị một namespace chạy được agent: WorkerPool, Harness, credential policy của Agent Substrate
- Xem hai lớp chặn khi dùng chung ModelConfig giữa namespace: `allowedNamespaces` của kagent và credential policy của Substrate
- Dùng chung tool server của chart từ namespace khác
- Giới hạn controller vào một số namespace; xem namespace không được theo dõi
- Kiểm namespace **không** tách được người gọi API

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `NS-01`, `NS-02`, `NS-03`, `NS-04`, `MD-08`, `TL-05` · Use case: UC05

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Namespace chạy agent cần WorkerPool **trong chính nó**; Harness chỉ chọn được WorkerPool cùng namespace | `operations/multiple-namespaces#prepare-a-namespace-to-run-agents` | B, D | ✅ `WorkerPoolNotFound`; pod Worker cần namespace `privileged` |
| 2 | Thiếu credential policy cho namespace: Agent vẫn `Ready` nhưng mọi lượt gọi model lỗi `403 Forbidden` | `operations/multiple-namespaces#prepare-a-namespace-to-run-agents` | B, C | ✅ `Ready` nhưng `403`; log credential provider nói rõ |
| 3 | Dùng ModelConfig của namespace khác cần đủ 4 điều: tham chiếu ghi namespace, `allowedNamespaces` cho phép, Substrate cho đọc Secret của namespace đó, controller theo dõi cả hai namespace; thiếu `allowedNamespaces` → `ResolvedRefs=False … denied by allowedNamespaces`; thiếu quyền Secret → `Ready` nhưng `403` | `setup/model-providers/about-model-providers#share-a-modelconfig-across-namespaces` | E | ✅ đủ 4 điều kiện, đúng thông báo docs |
| 4 | `allowedNamespaces` chỉ chặn lúc dựng revision: thu hẹp lại thì Agent `Ready=False` nhưng Session mới vẫn chạy bằng revision cũ | `setup/model-providers/about-model-providers#share-a-modelconfig-across-namespaces` (IMPORTANT) | E | ✅ `Ready=False` nhưng Session mới vẫn trả lời |
| 5 | `kagent-tool-server` mặc định chỉ nhận tham chiếu cùng namespace; mở bằng `kagent-tools.remoteMCPServer.allowedNamespaces`; không cần quyền Secret | `reference/tools-ecosystem#reach-kagent-tool-server-from-another-namespace` | E, F | ✅ cần đổi Helm value; tool tới được model |
| 6 | `global.watchNamespaces`: thay ClusterRole bằng Role trong từng namespace được liệt kê (tự thêm namespace cài đặt); Agent ở namespace khác không được xử lý (không có status) | `operations/multiple-namespaces#restrict-kagent-to-specific-namespaces` | F | ✅ 0 ClusterRole, 7 Role; Agent không theo dõi không có status |
| 7 | Khi giới hạn namespace, `allowedNamespaces.from: Selector` cần quyền list/watch Namespace (`requires Namespace list/watch access`); cấp ClusterRole là chạy, không cần khởi động lại | `operations/multiple-namespaces#grant-namespace-access-for-selector-based-sharing` | F | ✅ `ResolvedRefs=True` sau vài giây |
| 8 | Namespace không tách người gọi API: ai tới được controller đều mở Session với Agent ở mọi namespace được theo dõi | `operations/multiple-namespaces#namespace-isolation` | G | ✅ khách không RBAC vẫn trò chuyện được |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `operations/multiple-namespaces`
- `setup/model-providers/about-model-providers#share-a-modelconfig-across-namespaces`
- `reference/tools-ecosystem#reach-kagent-tool-server-from-another-namespace`

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh`, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Credential policy hiện có chỉ một mục cho `kagent` ([`scripts/values/substrate.yaml`](../../scripts/values/substrate.yaml)) — hai file [`substrate-policy-1.yaml`](manifests/substrate-policy-1.yaml), [`substrate-policy-2.yaml`](manifests/substrate-policy-2.yaml) giữ nguyên mục đó; bản cài khác thì phải gộp danh sách như docs (dùng `yq`). **Không cần key Gemini.**
- Node đủ chỗ cho thêm một pod Worker (pool `team-a-pool`, 1 Worker).
- **Terminal 1** — **bắt buộc**. CLI có `-n team-a` mà cổng 8083 trống thì nó tìm Service `kagent-controller` **trong `team-a`** để tự port-forward và hỏng (`services "kagent-controller" not found`). Bước F, H khởi động lại controller: chạy lại lệnh khi lab nhắc.
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/51-multi-namespace/manifests
  M42=labs/42-a2a-grpc-api/manifests
  B=.runs/lab51; mkdir -p $B
  C=oci://ghcr.io/kagent-dev/kagent/helm/kagent
  CS=oci://ghcr.io/kagent-dev/substrate/helm/substrate
  printf '\x00\x00\x00\x00\x00' >| $B/rong.bin
  # dk <namespace>/<agent>: các condition KHÔNG True của Agent (lý do hỏng)
  dk() { kubectl -n ${1%/*} get agents.api.kagent.dev ${1#*/} -o json | jq -r '.status.conditions[]? | select(.status != "True") | "\(.type)=\(.status) [\(.reason)] \(.message)"' | cut -c1-220; }
  # hoi <namespace> <agent> <câu> [cờ thêm của CLI]: mở Session mới rồi gửi một lượt
  hoi() { local s; s=$(kagent -n $1 agent session create --agent $2 ${@:4} -o json | jq -r .session.id) && kagent -n $1 agent invoke --session $s ${@:4} -t "$3" 2>&1 | tail -2; }
  # tu_choi: dòng từ chối gần nhất của credential provider (Agent Substrate)
  tu_choi() { kubectl -n ate-system logs deploy/k8s-credential-provider --since=2m | grep 'credential request denied' | tail -1 | jq -c '{msg, atespace, namespace}'; }
  # cho_api: đợi cổng 8083 trả lời lại (sau khi controller khởi động lại)
  cho_api() { for i in {1..60}; do curl -s -o /dev/null -X POST http://localhost:8083/api/kagent.api.v1.SystemService/GetVersion -H 'Content-Type: application/grpc-web+proto' -H 'X-Grpc-Web: 1' --data-binary @$B/rong.bin && echo "8083 tra loi sau ~$(( i * 2 )) s" && return 0; sleep 2; done; echo "8083 chua tra loi"; }
  ```

## Các bước

Chạy **theo thứ tự**. C, E, F đổi Helm values; H trả lại. Dừng giữa chừng thì chạy phần **Dọn dẹp** — nó tự trả values nếu chưa trả.

### A — Mock LLM và lưu Helm values gốc

```bash
kubectl create namespace lab42 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n lab42 create configmap mock-llm --from-file=labs/42-a2a-grpc-api/mock-llm.py --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f $M42/01-mock-llm.yaml -f $M42/02-model.yaml
kubectl -n lab42 rollout status deploy/mock-llm --timeout=180s
helm get values kagent -n kagent -o yaml >| $B/kagent-values-goc.yaml
helm get values substrate -n ate-system -o yaml >| $B/substrate-values-goc.yaml
kubectl -n ate-system get cm k8s-credential-provider-namespace-policy -o jsonpath='{.data.namespace-policy\.yaml}'
kubectl get clusterroles -o name | grep -c kagent
```

Mong đợi: mock chạy; credential policy hiện tại `policies: [{"allowedNamespaces":["kagent"],"atespace":"kagent"}]`; 3 ClusterRole mang tên kagent.

### B — Namespace `team-a`: WorkerPool, Harness, ModelConfig riêng — chưa có credential policy

```bash
kubectl apply -f $M/01-team-a.yaml
kubectl -n team-a wait --for=jsonpath='{.status.readyReplicas}'=1 workerpools.ate.dev/team-a-pool --timeout=180s
kubectl -n team-a get workerpools.ate.dev,pods
kubectl -n team-a wait --for=condition=Ready agents.api.kagent.dev/team-a-agent --timeout=300s
hoi team-a team-a-agent "chua co credential policy"
tu_choi
```

Mong đợi (nhận định 1, 2):

- `team-a-pool` `READY 1`, `RESOLVED True`, một pod `team-a-pool-…` `Running` trong `team-a` (pod Worker cần `privileged` nên namespace có nhãn đó).
- Agent `Ready`, nhưng lượt gửi lỗi `llm error response (code STREAM_ERROR): "OpenAI API error: 403 Forbidden"` → `TASK_STATE_FAILED`.
- Credential provider ghi `credential request denied: atespace not permitted for namespace` với `atespace` `team-a`, `namespace` `team-a` — Substrate từ chối cả Secret **của chính** `team-a`.

### C — Thêm credential policy cho `team-a`

```bash
helm upgrade substrate $CS --version 1.0.0 -n ate-system --reuse-values -f $M/substrate-policy-1.yaml --wait --timeout 5m | tail -1
kubectl -n ate-system rollout status deploy/k8s-credential-provider --timeout=180s
kubectl -n ate-system get cm k8s-credential-provider-namespace-policy -o jsonpath='{.data.namespace-policy\.yaml}'
hoi team-a team-a-agent "da co credential policy"
```

Mong đợi (nhận định 2): policy có thêm `{"allowedNamespaces":["team-a"],"atespace":"team-a"}`; credential provider khởi động lại (vài giây); lượt gửi trả `mock tra loi #1: da co credential policy`.

### D — Harness chỉ dùng được WorkerPool (và Agent chỉ dùng được Harness) cùng namespace

```bash
kubectl apply -f $M/03-team-b.yaml
kubectl -n team-b wait --for=condition=ResolvedRefs=False agents.api.kagent.dev/team-b-agent agents.api.kagent.dev/team-b-harness-kagent --timeout=120s
dk team-b/team-b-agent
dk team-b/team-b-harness-kagent
```

Mong đợi (nhận định 1): `team-b-agent` (Harness trỏ `workerPoolRef.name: kagent-default`) → `ResolvedRefs=False [WorkerPoolNotFound] WorkerPool "team-b/kagent-default" not found`; `team-b-harness-kagent` (`harnessRef: kagent-default`) → `ResolvedRefs=False [ReferenceResolutionFailed] resolve Harness "team-b/kagent-default": not found`; cả hai `Compatible`, `Ready` = `False [Blocked]`. `team-b` không cần nhãn `privileged` vì không chạy Worker nào.

### E — Dùng ModelConfig và tool server của namespace `kagent`

```bash
kubectl apply -f $M/02-team-a-dung-chung.yaml
kubectl -n team-a wait --for=condition=ResolvedRefs=False agents.api.kagent.dev/team-a-chung agents.api.kagent.dev/team-a-tool --timeout=120s
dk team-a/team-a-chung
dk team-a/team-a-tool
kubectl -n kagent patch modelconfigs.api.kagent.dev lab42-mock --type merge -p '{"spec":{"allowedNamespaces":{"from":"All"}}}'
kubectl -n team-a wait --for=condition=Ready agents.api.kagent.dev/team-a-chung --timeout=300s
hoi team-a team-a-chung "model chung, chua cho doc Secret cua kagent"
tu_choi
helm upgrade substrate $CS --version 1.0.0 -n ate-system --reuse-values -f $M/substrate-policy-2.yaml --wait --timeout 5m | tail -1
kubectl -n ate-system rollout status deploy/k8s-credential-provider --timeout=180s
hoi team-a team-a-chung "model chung, da cho doc Secret cua kagent"
kubectl -n kagent patch modelconfigs.api.kagent.dev lab42-mock --type merge -p '{"spec":{"allowedNamespaces":{"from":"Same"}}}'
kubectl -n team-a wait --for=condition=Ready=False agents.api.kagent.dev/team-a-chung --timeout=120s
hoi team-a team-a-chung "da thu hep allowedNamespaces"
kubectl -n kagent patch modelconfigs.api.kagent.dev lab42-mock --type merge -p '{"spec":{"allowedNamespaces":{"from":"All"}}}'
```

Mong đợi (nhận định 3, 4, 5):

- Trước khi mở: `team-a-chung` → `resolve ModelConfig "kagent/lab42-mock": reference from namespace "team-a" denied by allowedNamespaces`; `team-a-tool` → `resolve RemoteMCPServer "kagent/kagent-tool-server": reference from namespace "team-a" denied by allowedNamespaces`.
- `allowedNamespaces.from: All` → `team-a-chung` `Ready`, nhưng lượt gửi `403 Forbidden`: credential provider từ chối `atespace` `team-a` đọc `namespace` `kagent`.
- Policy thứ hai (`team-a` đọc `[team-a, kagent]`) → `mock tra loi #1: model chung, da cho doc Secret cua kagent`.
- Thu về `Same` → Agent `Ready=False`, **nhưng** Session mới vẫn trả `mock tra loi #1: da thu hep allowedNamespaces` — revision cũ vẫn dùng; muốn cắt hẳn phải gỡ cả quyền Secret.

### F — Giới hạn controller vào `team-a`, mở tool server cho namespace khác

```bash
helm upgrade kagent $C --version 1.0.1 -n kagent --reuse-values --set 'global.watchNamespaces={team-a}' --set kagent-tools.remoteMCPServer.allowedNamespaces.from=All --wait --timeout 5m | tail -1
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
kubectl -n kagent get cm kagent-controller -o jsonpath='{.data.controller\.yaml}' | grep -A3 'watchNamespaces'
kubectl get clusterroles -o name | grep -c kagent
kubectl get roles -A | grep kagent | awk '{print $1, $2}'
```

Mong đợi (nhận định 6): controller theo dõi `kagent` và `team-a` (chart tự thêm namespace cài đặt); **0** ClusterRole mang tên kagent; thay vào đó Role `kagent-management-role`, `kagent-reconciliation-role`, `kagent-tools-cluster-admin-role` ở cả `kagent` lẫn `team-a` (và `kagent-leader-election-role` ở `kagent`).

Controller vừa khởi động lại nên lệnh ở Terminal 1 đã thoát: **chạy lại port-forward** ở Terminal 1, rồi:

```bash
cho_api
kubectl apply -f $M/04-team-b-moi.yaml
kubectl -n team-a wait --for=condition=Ready agents.api.kagent.dev/team-a-tool --timeout=300s
kubectl -n team-b get agents.api.kagent.dev
kubectl -n team-b get agents.api.kagent.dev team-b-moi -o jsonpath='{.status.conditions}'; echo "<- conditions cua team-b-moi"
hoi team-a team-a-tool "co tool khong?"
kubectl -n lab42 logs deploy/mock-llm --since=1m | grep '"loai": "chat"' | tail -1 | jq -c '.tools'
kubectl -n kagent patch modelconfigs.api.kagent.dev lab42-mock --type merge -p '{"spec":{"allowedNamespaces":{"from":"Selector","selector":{"matchLabels":{"shared-models":"allowed"}}}}}'
kubectl -n team-a wait --for=condition=ResolvedRefs=False agents.api.kagent.dev/team-a-chung --timeout=120s
dk team-a/team-a-chung
kubectl apply -f $M/05-namespace-reader.yaml
kubectl -n team-a wait --for=condition=ResolvedRefs agents.api.kagent.dev/team-a-chung --timeout=120s
```

Mong đợi (nhận định 5, 6, 7):

- `team-b-moi` (tạo sau khi giới hạn) có cột `READY` trống và không có condition nào; hai Agent cũ của `team-b` giữ nguyên status `False` từ trước — không ai cập nhật nữa.
- `team-a-tool` `Ready`; model nhận danh sách tool có thêm `k8s_get_resources` của `kagent-tool-server` (namespace `kagent`).
- `allowedNamespaces.from: Selector` (namespace `team-a` có nhãn `shared-models=allowed`) → `ResolvedRefs=False … requires Namespace list/watch access … namespaces "team-a" is forbidden`; cấp ClusterRole `kagent-namespace-reader` → `ResolvedRefs` về `True` sau vài giây, không cần khởi động lại.

### G — Namespace không tách người gọi API

```bash
kubectl auth can-i create agents.api.kagent.dev -n team-a --as=khach@example.com
hoi team-a team-a-agent "toi la khach, khong co quyen gi trong team-a" --user-id khach@example.com
```

Mong đợi (nhận định 8): `no` — nhưng `khach@example.com` vẫn mở Session và trò chuyện với agent của `team-a` (`mock tra loi #1: …`).

### H — Trả lại cấu hình

```bash
kubectl delete -f $M/05-namespace-reader.yaml --ignore-not-found
helm upgrade substrate $CS --version 1.0.0 -n ate-system --reset-values -f $B/substrate-values-goc.yaml --wait --timeout 5m | tail -1
helm upgrade kagent $C --version 1.0.1 -n kagent --reset-values -f $B/kagent-values-goc.yaml --wait --timeout 5m | tail -1
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
kubectl -n ate-system rollout status deploy/k8s-credential-provider --timeout=180s
helm get values kagent -n kagent -o yaml | diff - $B/kagent-values-goc.yaml && echo "kagent: values giong het ban goc"
helm get values substrate -n ate-system -o yaml | diff - $B/substrate-values-goc.yaml && echo "substrate: values giong het ban goc"
kubectl -n ate-system get cm k8s-credential-provider-namespace-policy -o jsonpath='{.data.namespace-policy\.yaml}'
kubectl get clusterroles -o name | grep -c kagent
```

Mong đợi: cả hai `values giong het ban goc`; credential policy chỉ còn mục `kagent`; lại 3 ClusterRole mang tên kagent.

Controller lại khởi động lại: **chạy lại port-forward** ở Terminal 1, rồi:

```bash
cho_api
hoi team-a team-a-agent "sau khi tra lai policy"
```

Mong đợi: `403 Forbidden` lại xuất hiện — policy của `team-a` đã bị gỡ.

## Kết quả

Chạy 2026-12-01 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) với mock LLM — evidence: [vòng 1](evidence/2026-12-01-vong1.log) (132 giây; 2 lệnh thoát khác 0 là `grep -c` đếm ra 0 ClusterRole và `kubectl auth can-i` trả `no` — đúng mong đợi). Cuối vòng cả hai release `values giong het ban goc`, credential policy chỉ còn mục `kagent`, 3 ClusterRole như ban đầu.

| Bước | Thấy gì (vòng 1) | Khớp mong đợi? |
|---|---|:---:|
| A | policy gốc chỉ có `kagent`; 3 ClusterRole | ✅ |
| B | pool `team-a-pool` `READY 1`, pod Worker trong `team-a`; Agent `Ready` nhưng lượt gửi `403`; credential provider: `atespace not permitted for namespace` (`team-a` → `team-a`) | ✅ |
| C | `helm upgrade substrate` 3,6 s; policy có `team-a`; lượt gửi trả lời | ✅ |
| D | `WorkerPool "team-b/kagent-default" not found`; `resolve Harness "team-b/kagent-default": not found` | ✅ |
| E | hai tham chiếu chéo `denied by allowedNamespaces`; `All` → `Ready` nhưng `403` (`team-a` → `kagent`); policy thứ hai → trả lời; thu về `Same` → `Ready=False` nhưng Session mới vẫn trả lời | ✅ |
| F | theo dõi `kagent`, `team-a`; 0 ClusterRole, 7 Role; `team-b-moi` không có status; tool server dùng được từ `team-a`; `Selector` → `requires Namespace list/watch access`; cấp ClusterRole → `ResolvedRefs=True` | ✅ |
| G | `can-i` `no` nhưng `khach@…` trò chuyện được với agent của `team-a` | ✅ |
| H | values trả nguyên; policy và ClusterRole như ban đầu; lượt gửi lại `403` (gỡ policy có hiệu lực ngay) | ✅ |

**Docs nói khác hoặc không nói**:

| Điểm | Docs | Thực tế |
|---|---|---|
| CLI với `-n <namespace khác>` | ví dụ `kagent -n team-a agent session create …` | khi cổng 8083 trống, CLI tìm Service `kagent-controller` **trong namespace của `-n`** để tự port-forward → `services "kagent-controller" not found`; phải có port-forward cố định |
| Chẩn đoán lỗi `403` của credential policy | chỉ nói lượt gọi model lỗi `403 Forbidden` | log `k8s-credential-provider` (namespace `ate-system`) có `credential request denied: atespace not permitted for namespace` kèm `atespace` và `namespace` — chỉ đúng chỗ thiếu |
| PodSecurity cho namespace chạy Worker | không nói | pod Worker cần `SYS_ADMIN`, `NET_ADMIN`, seccomp/AppArmor `Unconfined`, hostPath → namespace phải gắn `privileged` (và `ate.dev/api-access=true` như `kagent`) |
| Quyền của tool server khi giới hạn namespace | "thay ClusterRole bằng Role" | đúng — kể cả `kagent-tools-cluster-admin-role`: tool server thành admin **trong từng namespace được liệt kê** |
| Dọn ActorTemplate khi xoá namespace | không nói | ngay sau khi xoá `team-a`, `kubectl ate get actor-template -A` vẫn còn 3 ActorTemplate của atespace `team-a`; Agent Substrate tự dọn sau ít phút (lúc soạn lab: còn ở giây thứ 21, hết trước phút thứ 2 sau khi xoá namespace) |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| khi soạn | B | `kagent -n team-a agent session create …` → `kubectl port-forward exited … services "kagent-controller" not found` | không có port-forward cố định; CLI tự port-forward vào namespace của `-n` | Terminal 1 bắt buộc (ghi rõ ở Chuẩn bị) | hướng dẫn · sản phẩm |
| khi soạn | — | `kubectl apply --dry-run=server -f 01-team-a.yaml` → `namespaces "team-a" not found` | dry-run không tạo namespace, các đối tượng trong namespace mới không kiểm được | bỏ dry-run, kiểm bằng lần chạy thật | hướng dẫn |
| khi soạn | — | lệnh dừng port-forward theo mẫu `svc/kagent-controller 8083` giết luôn shell đang chạy (exit 144) | dòng lệnh của shell chứa chính mẫu đó | chạy lệnh dừng riêng, mẫu `controlle[r]` | hướng dẫn |
| vòng 1 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Tách theo namespace có thật ở ba lớp: Kubernetes RBAC cho resource, `allowedNamespaces` cho tham chiếu chéo (thông báo lỗi rõ), credential policy của Substrate cho Secret — chặn cả khi lớp trên đã cho phép
- `global.watchNamespaces` thu hẹp quyền của controller **và** tool server xuống Role từng namespace bằng một giá trị Helm
- Thay đổi có hiệu lực nhanh: credential policy ~4 s, cấp quyền Namespace vài giây, không cần khởi động lại controller

**Nhược điểm / giới hạn**

- Mỗi namespace chạy agent cần WorkerPool riêng → thêm pod Worker và nhãn PodSecurity `privileged` cho từng namespace
- Credential policy nằm trong Helm values của Agent Substrate dưới dạng **một danh sách thay thế toàn bộ** — thêm một namespace phải gộp đúng danh sách cũ, sai là mất policy của namespace khác
- `allowedNamespaces` không cắt được agent đang chạy (revision cũ vẫn dùng); muốn cắt phải gỡ cả quyền Secret
- Namespace **không** tách người gọi API (mặc định `insecure`): ai cũng mở Session với agent của mọi namespace được theo dõi
- CLI với `-n` hỏng khi không có port-forward cố định; ActorTemplate của namespace đã xoá còn lại ~1–2 phút

**Tradeoff**

- Một bản cài kagent cho nhiều đội: tiết kiệm vận hành, nhưng ranh giới giữa đội chỉ chắc ở lớp Kubernetes và Secret — lớp API vẫn chung; tách hẳn thì mỗi đội một bản cài
- Dùng chung ModelConfig/tool server: một chỗ quản key và tool, đổi lại quyền rộng (tool server admin trong mọi namespace được cho phép)

**Nên dùng khi / Không nên dùng khi**

- Nên: vài đội tin nhau dùng chung một cluster, cần tách Secret và resource; đội nền tảng giữ ModelConfig chung ở một namespace
- Không nên: coi namespace là ranh giới bảo mật giữa đội không tin nhau khi API còn `insecure`; mở `kagent-tool-server` (quyền admin) cho namespace của đội khác

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 4 | 3 | 3 | 4 | 3 | 3 | — | 3 | — |

- T1 = 4: 8/8 nhận định đúng, thông báo lỗi đúng chữ docs; vài chỗ docs không nói (PodSecurity, CLI `-n`, dọn ActorTemplate)
- T2 = 3: tách Secret và resource chắc (hai lớp độc lập, Substrate chặn cả Secret của chính namespace khi thiếu policy); nhưng API không tách người gọi
- T3 = 3: mọi thứ khai báo được, có hiệu lực nhanh; nhưng credential policy là danh sách thay thế toàn bộ trong Helm values, dễ ghi đè nhầm
- T4 = 4: pool mới sẵn sàng ~12 s (khi soạn), đổi policy ~4 s, cấp quyền vài giây
- T5 = 3: chia sẻ ModelConfig, tool server theo `All`/`Selector`/`Same`; mỗi namespace vẫn phải tự có WorkerPool + Harness
- T6 = 3: lỗi `ResolvedRefs` rõ ràng; lỗi `403` thì phải tìm log `k8s-credential-provider` mới thấy lý do
- T8 = 3: mỗi namespace thêm một pod Worker chạy thường trực

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| WorkerPool mới tới `READY 1` | `kubectl wait` sau khi apply (khi soạn / vòng 1) | 2 | ~12 s / 1,4 s (image đã có) | 3 node Talos |
| `helm upgrade substrate` đổi credential policy (gồm credential provider khởi động lại) | bước C, E, H | 3 | 3,6 s · 3,6 s · 4,4 s | |
| `helm upgrade kagent` giới hạn namespace / trả lại | bước F, H | 2 | 18,6 s / 33,2 s | |
| Agent dùng ModelConfig chung `Ready` sau khi mở `allowedNamespaces` | bước E | 1 | 11,9 s | gồm dựng revision |
| `ResolvedRefs` về `True` sau khi cấp quyền Namespace | bước F | 1 | < 1 s (tính từ lệnh `wait`) | không khởi động lại |

## Rút ra

- Cập nhật ma trận: NS-01, NS-02, NS-03, NS-04, MD-08, TL-05; [chương 10](../../docs/10-bao-mat.md#nhieu-doi) (nhiều đội trên một bản cài), [chương 04](../../docs/04-model-va-provider.md#chia-se) (dùng chung ModelConfig), [chương 05](../../docs/05-tool-mcp-subagent-skill.md) (tool server khác namespace), troubleshooting (`403` do credential policy, CLI `-n`)
- Quy trình thêm một đội: namespace (nhãn `privileged`, `ate.dev/api-access`) → ServiceAccount + WorkerPool (2 nhãn placement) → **gộp** credential policy vào values Substrate → Harness → ModelConfig (riêng hoặc chung) → nếu giới hạn namespace thì thêm vào `global.watchNamespaces`

## Câu hỏi mở

- Snapshot (golden, Session) của atespace đã xoá trong kho S3 (`s3://ate-snapshots/team-a/`) có được dọn không — chưa kiểm
- Chia sẻ một RemoteMCPServer **có** header lấy từ Secret giữa namespace (cần thêm quyền Secret) — chưa thử

## Dọn dẹp

```bash
kubectl delete -f $M/05-namespace-reader.yaml --ignore-not-found
helm get values substrate -n ate-system -o yaml | diff -q - $B/substrate-values-goc.yaml >/dev/null 2>&1 || helm upgrade substrate $CS --version 1.0.0 -n ate-system --reset-values -f $B/substrate-values-goc.yaml --wait --timeout 5m | tail -1
helm get values kagent -n kagent -o yaml | diff -q - $B/kagent-values-goc.yaml >/dev/null 2>&1 || { helm upgrade kagent $C --version 1.0.1 -n kagent --reset-values -f $B/kagent-values-goc.yaml --wait --timeout 5m | tail -1; echo "da tra values kagent - chay lai port-forward o Terminal 1"; }
cho_api
for s in $(kagent -n team-a agent session list -o json | jq -r '.sessions[]?.id'); do for i in 1 2 3 4 5; do kagent -n team-a agent session delete $s --force >/dev/null 2>&1 && break; sleep 2; done; done
for s in $(kagent -n team-a agent session list --user-id khach@example.com -o json | jq -r '.sessions[]?.id'); do for i in 1 2 3 4 5; do kagent -n team-a agent session delete $s --force --user-id khach@example.com >/dev/null 2>&1 && break; sleep 2; done; done
kubectl delete namespace team-a team-b --ignore-not-found
# Mock LLM và ModelConfig của lab 42 — bỏ hai lệnh sau nếu còn chạy lab 40, 42, 43, 44
kubectl delete -f $M42/02-model.yaml --ignore-not-found
kubectl delete namespace lab42 --ignore-not-found
kubectl ate get actor-template -A
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
