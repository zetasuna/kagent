# Lab 10 — Cài đặt: Helm và CLI

> Trạng thái: ✅ xong (Helm và CLI đều cài trọn từ cluster trống, `kagent-verify.sh` 0 FAIL cho cả hai; trên Talos, CLI cần làm trước 2 việc — bước C) · Ngày: 2026-11-26, chạy lại 2026-11-29 (lần 2, lần 3, vòng kiểm 1–2), 2026-11-30 (vòng kiểm 3) · Phiên bản: kagent 1.0.1 / Substrate **1.0.0** (lần 1–2 dùng Substrate 1.0.1) · Harness: `kagent` · Model: Gemini `gemini-3.5-flash-lite`

## Mục tiêu

- Cài bằng `scripts/kagent-setup.sh` (Helm) và ghi lại: thời gian, số thành phần, tài nguyên tiêu thụ khi rảnh
- So sánh với `kagent install` (CLI) trên cùng cluster, và `export-to-helm`
- Xác nhận các bẫy đã biết: nhãn `ate.dev/api-access`, PodSecurity, Harness mặc định

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IN-01`, `IN-02`, `IN-03`, `IN-06`, `IN-08`, `IN-09`, `AG-02`, `MD-06` · Use case: tất cả

## Nhận định cần kiểm chứng

| # | Nhận định | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Cần Kubernetes ≥ 1.37 (PodCertificateRequest, ClusterTrustBundle) | `setup/installation` | ✅ chạy được trên 1.37.1 (chưa thử bản thấp hơn) |
| 2 | `kagent install` dùng dev DB image `postgres` gốc, không có pgvector | `setup/installation#install-kagent` | ✅ `postgres:18-alpine` (ghim digest), `pg_available_extensions` không có `vector` ([evidence](evidence/2026-11-29-r3-cli-install.log)) |
| 3 | Cài bằng Helm mặc định không tạo Harness (`harnesses.enabled=false`) | `charts/kagent/values.yaml` | ✅ render mặc định không có Harness; bật lên thì có đủ 3 |
| 4 | Thiếu nhãn `ate.dev/api-access=true` thì controller không tới được Substrate API | `setup/installation` | 📄 script luôn gán, chưa tái hiện |
| 5 | PodSecurity `baseline` chặn atelet và worker gVisor | `docs/troubleshooting.md` | ✅ cả hai. atelet: `kagent install` trên Talos (mặc định `enforce: baseline`) bị `violates PodSecurity "baseline:latest": hostPath volumes` → Helm chờ quá hạn ([evidence](evidence/2026-11-29-r3-cli-install.log)); worker `kagent-default`: dry-run `baseline` báo vi phạm *AppArmor profile, non-default capabilities, hostPath volumes, seccompProfile* ([vòng 3](evidence/2026-11-30-vong3.log)). Docs **không nhắc** |
| 6 | *(phát hiện)* Node phải cho phép **user namespace** — docs không nhắc | log worker, `talosctl` | ✅ Talos mặc định `0` → `GoldenActorCrashed` ([evidence](evidence/2026-11-26-userns-enospc.txt)) |
| 7 | *(phát hiện)* Talos có issuer `https://<ip>:6443` nhưng phải dùng dạng **in-cluster** | `setup/installation` | ✅ chọn sai → `kubectl ate`: `invalid bearer token` ([evidence](evidence/2026-11-26-issuer-va-model.txt)) |
| 8 | kagent-tool-server phục vụ khoảng 126 tool | `reference/tools-ecosystem` | ✅ 126 tool; MCP server của kagent: 27 tool |
| 9 | Docs ghim digest `sandbox-guest` của 1.0.0 | `_assets/versions/sandbox-guest-image.md` | ✅ registry: 1.0.1 = `sha256:16e84a22…` |
| 10 | *(phát hiện)* Gỡ bằng Helm để lại ClusterTrustBundle `*.ate.dev` và `/var/lib/ate` trên node | quan sát | ✅ 4 bundle sót từ lần cài trước; ~480 MB/node |
| 11 | *(phát hiện)* `gemini-2.5-flash` không còn cấp cho project mới | API Gemini | ✅ 404 → dùng `gemini-3.5-flash-lite` (mặc định của chart) |
| 12 | CLI cần **Helm 3** | `setup/installation#install-kagent`, `operations/export-to-helm` | ✅ Helm 4.2.2 in `Pulled:/Digest:` ra stdout, CLI đọc như YAML → lỗi gây hiểu nhầm `invalid Helm values or chart input`; Helm 3.22.1 thì chạy ([evidence](evidence/2026-11-29-r3-cli-helm4.txt)) |
| 13 | *(phát hiện)* kagent 1.0.1 đi cặp Substrate **1.0.0** | `_assets/versions/agent-substrate.md`, `go.mod` của kagent | ✅ `kagent install` cài chart Substrate 1.0.0, worker `ateworker-gvisor:v1.0.0`; `go.mod`: `replace … substrate v1.0.0` → script đổi mặc định sang 1.0.0 (1.0.1 chỉ thêm lệnh `kubectl ate install/upgrade/uninstall`) |
| 14 | `kagent install --dry-run` xuất lệnh Helm + values (export-to-helm) | `operations/export-to-helm` | ✅ với Helm 3: `install.sh`, `README.md`, 6 file values, không chứa key ([export](evidence/2026-11-29-r3-cli-dry-run/)) |
| 15 | `kagent uninstall` gỡ release, CRD, dev DB, `ate-system`, `podcertificate-controller-system`; giữ namespace `kagent` | `operations/uninstall` | ✅ 12 s (sau lần cài lỗi), 41 s (sau lần cài trọn); chỉ còn namespace `kagent` ([evidence](evidence/2026-11-29-r3-cli-uninstall.log), [vòng 3](evidence/2026-11-30-vong3.log)) |
| 16 | *(phát hiện)* Chart `substrate` 1.0.0 **xoá** PVC `rustfs-data` khi `helm uninstall`, 1.0.1 mới giữ lại | render chart | 📄 `helm template` 1.0.0 không có `helm.sh/resource-policy: keep` (khác duy nhất ngoài log level) |
| 17 | *(phát hiện)* Gắn `privileged` cho `kagent`, `ate-system` trước thì `kagent install` cài trọn trên Talos | thử | ✅ 88 s; WorkerPool, 3 Harness, `default-model-config` sẵn; agent dùng chúng Ready sau 17 s, trả lời `pong` ([vòng 3](evidence/2026-11-30-vong3.log)) |
| 19 | *(phát hiện)* `kagent install` ghi xác thực JWT của Substrate dạng **external** dù issuer Talos là in-cluster → token ServiceAccount bị từ chối (`kubectl ate`: `invalid bearer token`); tạo sẵn ConfigMap `ate-api-authentication` dạng in-cluster trước khi cài thì CLI giữ nguyên | thử | ✅ verify bản cài CLI: trước 4 FAIL, sau khi tạo sẵn ConfigMap (và verify biết kiểu cài CLI) 0 FAIL |
| 18 | *(phát hiện)* `kagent uninstall` sau khi cài trọn xoá cả ClusterTrustBundle `*.ate.dev` (gỡ bằng `helm uninstall` thì sót — nhận định 10) | thử | ✅ không còn release, CRD, ClusterTrustBundle ([vòng 3](evidence/2026-11-30-vong3.log)) |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `setup/installation`
- `operations/export-to-helm`
- `reference/helm`
- `reference/versions`

## Chuẩn bị

- Cluster homelab: 3 node Talos v1.14.6, K8s v1.37.1, containerd 2.3.7; 2 worker ~3 CPU / 3 GB, control-plane bị taint
- StorageClass `local-path`; `.env` có `GEMINI_API_KEY`
- Cho phần CLI (bước B–D): **Helm 3** riêng (máy đang dùng Helm 4) — tải vào `.runs/helm3/` (đã nằm trong `.gitignore`):
  ```bash
  mkdir -p .runs/helm3 && cd .runs/helm3 && V=v3.22.1
  curl -fsSLo helm.tgz https://get.helm.sh/helm-$V-linux-amd64.tar.gz
  curl -fsSLo helm.tgz.sha256sum https://get.helm.sh/helm-$V-linux-amd64.tar.gz.sha256sum
  echo "$(awk '{print $1}' helm.tgz.sha256sum)  helm.tgz" | sha256sum -c - && tar -xzf helm.tgz --strip-components=1 linux-amd64/helm
  rm -f helm.tgz helm.tgz.sha256sum && ./helm version --short && cd ../..
  ```
- **Bật user namespace trên 2 worker** (đã làm 2026-11-26, người dùng đồng ý): `talosctl -n 192.168.1.202,192.168.1.203 patch machineconfig --patch @scripts/talos/userns-patch.yaml --mode=no-reboot`

## Các bước

Chạy từ thư mục gốc repo. Thứ tự: gỡ bản cũ → thử CLI (dry-run, cài, gỡ) → cài lại bằng Helm (để làm lab 11 trở đi).

### A — Gỡ bản cũ, xoá cả cache trên node

```bash
PURGE_NODE_DATA=true ./scripts/kagent-cleanup.sh -y
```

Mong đợi: khoảng 2 phút, cuối log `helm/namespace/crd/pv/clustertrustbundle: sach`.

### B — CLI: xuất lệnh Helm mà `kagent install` sẽ chạy (không đụng cluster)

```bash
source .env && export GOOGLE_API_KEY="$GEMINI_API_KEY"      # CLI đọc key Gemini từ GOOGLE_API_KEY
rm -rf .runs/kagent-install                                  # --output-dir không được tồn tại sẵn
PATH=$PWD/.runs/helm3:$PATH kagent --config labs/10-cai-dat-helm-vs-cli/manifests/kagent-config.yaml \
  install --provider Gemini --namespace kagent --dry-run --output-dir .runs/kagent-install
grep -E '^helm|^kubectl' .runs/kagent-install/install.sh | cut -c1-120
yq '.' .runs/kagent-install/values/kagent.yaml               # không dùng cat: máy này alias cat=bat (có pager)
```

Mong đợi: `Wrote Helm commands and values to …`; 6 lệnh `helm upgrade --install`, chart Substrate `--version 1.0.0`; values có `grpcReflection: true`, `harnesses.enabled: true`, `providers.default: gemini`, worker `ateworker-gvisor:v1.0.0`, **không** có `sandboxes.guestImage` hay `vectorEnabled`. Bỏ `PATH=…helm3…` (dùng Helm 4) thì lỗi `failed to plan Helm export: invalid Helm values or chart input`.

### C — CLI: cài thật (làm trước 2 việc CLI không tự làm đúng trên Talos)

```bash
source .env && export GOOGLE_API_KEY="$GEMINI_API_KEY"      # lặp lại phòng khi mở terminal mới
# 1. Nhãn PodSecurity privileged: Talos mặc định enforce: baseline, chặn atelet (hostPath) và worker gVisor. Đây là hạ chính
#    sách của 2 namespace (người dùng đồng ý ngày 30/11/2026) — script repo cũng gắn như vậy
for ns in kagent ate-system; do kubectl create namespace $ns --dry-run=client -o yaml | kubectl apply -f - && kubectl label namespace $ns pod-security.kubernetes.io/enforce=privileged --overwrite; done
# 2. Xác thực JWT của Substrate dạng in-cluster (docs setup/installation): issuer Talos https://<ip>:6443 tự ký, client công khai
#    không đọc được; CLI lại ghi dạng external → token ServiceAccount bị từ chối. CLI giữ nguyên ConfigMap có sẵn
kubectl -n ate-system create configmap ate-api-authentication --from-file=authentication.yaml=/dev/stdin <<EOF
jwtProviders:
- name: kubernetes
  issuer: $(kubectl get --raw /.well-known/openid-configuration | jq -r .issuer)
  audiences: [api.ate-system.svc]
  certificateAuthorityFile: /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
  discoveryTokenFile: /var/run/secrets/kubernetes.io/serviceaccount/token
EOF
t=$(date +%s); PATH=$PWD/.runs/helm3:$PATH kagent --config labs/10-cai-dat-helm-vs-cli/manifests/kagent-config.yaml install --provider Gemini --namespace kagent; echo "kagent install: $(( $(date +%s) - t )) s"
kubectl get ns kagent ate-system podcertificate-controller-system --show-labels
kubectl -n kagent get deploy kagent-postgresql -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
# Kiểm tra trọn bản cài CLI (script tự nhận kiểu cài) + agent thật: 2 lượt hỏi, suspend/resume
SMOKE=true ./scripts/kagent-verify.sh
# Pod nào sẽ vi phạm nếu 2 namespace để baseline? (dry-run phía server: chỉ in cảnh báo, không đổi gì)
kubectl label namespace kagent ate-system pod-security.kubernetes.io/enforce=baseline --overwrite --dry-run=server
```

Mong đợi:

- vòng `for`: mỗi namespace `created` rồi `labeled`; `configmap/ate-api-authentication created`
- `kagent installed successfully` sau khoảng 1,5 phút; `kagent`, `ate-system` mang `pod-security.kubernetes.io/enforce=privileged`
- dev DB: `postgres:18-alpine@sha256:…`
- verify: `[INFO] Kieu cai dat: cli`; các dòng INFO của bản cài CLI (nhãn PodSecurity do mình gắn, Postgres **không có** extension `vector`, DB đăng nhập bằng Pod Certificate, `guestImage` trống); `kubectl ate get actors -A` được Substrate API chấp nhận; smoke: agent Ready, lượt 1 `pong`, Actor suspend, lượt 2 `ping`; tóm tắt `FAIL: 0`
- dry-run `baseline`: `labeled (server dry run)` kèm cảnh báo — worker `kagent-default` vi phạm (AppArmor, capabilities, hostPath, seccomp), atelet vi phạm (hostPath)

Bỏ việc 1 thì trên Talos `kagent install` thất bại sau khoảng 5–6 phút: `Error: failed to install substrate-atelet: … context deadline exceeded`, event `violates PodSecurity "baseline:latest": hostPath volumes` (tái hiện 3 lần — [r3](evidence/2026-11-29-r3-cli-install.log), [vòng 1](evidence/2026-11-29-vong1.log), [vòng 2](evidence/2026-11-29-vong2.log)). Bỏ việc 2 thì cài xong nhưng verify báo `Substrate API tu choi token ServiceAccount (invalid bearer token)` và không đọc được trạng thái Actor qua `kubectl ate` (gặp 30/11).

### D — CLI: gỡ

```bash
PATH=$PWD/.runs/helm3:$PATH kagent uninstall --namespace kagent
helm list -A | grep -E 'kagent|substrate' || echo "khong con release"
kubectl get ns | grep -E 'kagent|ate-system|podcertificate'
kubectl get crd -o name | grep -E 'kagent|ate\.dev' || echo "khong con CRD"
kubectl get clustertrustbundles -o name | grep ate.dev || echo "khong con ClusterTrustBundle"
./scripts/kagent-cleanup.sh -y          # xoá namespace kagent còn lại
```

Mong đợi: `kagent uninstalled successfully` sau khoảng 1 phút (đo được 41–58 s sau khi cài trọn; 11–12 s nếu bước C lỗi giữa chừng), không còn release/CRD/ClusterTrustBundle; chỉ còn namespace `kagent`.

### E — Cài bằng Helm (script repo), chạy lại, kiểm tra

```bash
source .env
./scripts/kagent-setup.sh                 # cluster trống: tự kiểm tra user namespace, issuer, guest image
./scripts/kagent-setup.sh                 # chạy lại: phải idempotent, không restart thừa
SMOKE=true ./scripts/kagent-verify.sh     # kiểm tra + thử agent thật (2 lượt hỏi, đo suspend/resume)
```

Mong đợi: setup EXIT=0 trong khoảng 1–2,5 phút (lần 2 dưới 1 phút); log có `substrate v1.0.0 installed`; verify `FAIL: 0` (số `OK` là 91 hoặc 92 tuỳ controller có log sau lúc Ready hay không). Script đã được chạy lặp setup → verify → cleanup và sửa cho tới khi một vòng trọn vẹn đạt mà không phải sửa.

## Kết quả

Vòng xác nhận (log đầy đủ trong `evidence/`):

| Bước | Kết quả | Evidence |
|---|---|---|
| cleanup + xoá dữ liệu node | sạch | [xn0](evidence/2026-11-26-xn0-cleanup-purge.log) |
| setup trên cluster trống | EXIT=0, 105 s | [xn1](evidence/2026-11-26-xn1-setup-cluster-trong.log) |
| setup chạy lại | EXIT=0, 54 s, không restart thừa | [xn2](evidence/2026-11-26-xn2-setup-chay-lai.log) |
| verify + smoke test | 91 OK · 0 WARN · 0 FAIL | [xn3](evidence/2026-11-26-xn3-verify-smoke.log) |
| cleanup | sạch (quét độc lập cũng sạch) | [xn4](evidence/2026-11-26-xn4-cleanup.log) |

Chạy lại 2026-11-29 đúng các lệnh ở mục "Các bước", từ bản cài cũ còn sót 2 agent của lab 11 — không phải sửa gì:

| Bước | Kết quả | Evidence |
|---|---|---|
| cleanup (còn agent sót) | sạch, 54 s | [r2-cleanup](evidence/2026-11-29-r2-cleanup.log) |
| setup trên cluster trống | EXIT=0, 97 s | [r2-setup](evidence/2026-11-29-r2-setup-cluster-trong.log) |
| setup chạy lại | EXIT=0, 41 s | [r2-setup-chay-lai](evidence/2026-11-29-r2-setup-chay-lai.log) |
| verify + smoke test | 91 OK · 0 WARN · 0 FAIL | [r2-verify](evidence/2026-11-29-r2-verify-smoke.log) |

Chạy lại lần 3 ngày 2026-11-29, theo đúng các bước A–E ở trên, sau khi đổi script sang **Substrate 1.0.0**:

| Bước | Kết quả | Evidence |
|---|---|---|
| A — gỡ bản 1.0.1 + xoá cache node | sạch, 118 s | [r3-cleanup-purge](evidence/2026-11-29-r3-cleanup-purge.log) |
| B — `kagent install --dry-run` | Helm 4: lỗi `invalid Helm values or chart input`; Helm 3.22.1: xuất được `install.sh` + 6 values | [r3-cli-helm4](evidence/2026-11-29-r3-cli-helm4.txt), [export](evidence/2026-11-29-r3-cli-dry-run/) |
| C — `kagent install` (Helm 3) | EXIT=1 sau 339 s: atelet bị PodSecurity `baseline` của Talos chặn; dev DB `postgres:18-alpine` không có `vector` | [r3-cli-install](evidence/2026-11-29-r3-cli-install.log) |
| D — `kagent uninstall` + cleanup | 12 s, chỉ sót namespace `kagent` trống; cleanup 7 s | [r3-cli-uninstall](evidence/2026-11-29-r3-cli-uninstall.log), [r3-cleanup-sau-cli](evidence/2026-11-29-r3-cleanup-sau-cli.log) |
| E — setup trên cluster trống | EXIT=0, 98 s, image Substrate `v1.0.0`, `kubectl-ate` v1.0.0 | [r3-setup](evidence/2026-11-29-r3-setup-cluster-trong.log) |
| E — setup chạy lại | EXIT=0, 40 s | [r3-setup-chay-lai](evidence/2026-11-29-r3-setup-chay-lai.log) |
| E — verify + smoke test | 92 OK · 0 WARN · 0 FAIL, 25 s | [r3-verify](evidence/2026-11-29-r3-verify-smoke.log) |

**Vòng kiểm 1 — 2026-11-29**: chạy bằng trình chạy trích **nguyên văn mọi khối lệnh** của README, tuần tự trong một phiên `zsh -i` với rc của máy này (noclobber, extendedglob, `cat`=`bat`) — [evidence](evidence/2026-11-29-vong1.log). Mọi bước khớp Mong đợi, không phải sửa lệnh nào (3 chỗ đã sửa trước vòng này nhờ quét tĩnh — xem mục [Lỗi gặp khi chạy](#lỗi-gặp-khi-chạy-và-cách-sửa)).

| Bước | Kết quả |
|---|---|
| Chuẩn bị — tải Helm 3 | checksum OK, `v3.22.1` |
| A | sạch, 114 s |
| B | `Wrote Helm commands…`; 6 `helm upgrade --install` + `kubectl rollout status`; values đúng như mong đợi |
| C | exit 1 sau 331 s, cùng lỗi PodSecurity `baseline`; dev DB `postgres:18-alpine`, `vector` = 0 |
| D | `kagent uninstalled successfully` sau 11 s; chỉ còn namespace `kagent`; cleanup 7 s |
| E | setup 81 s, chạy lại 40 s, verify 91 OK · 0 WARN · 0 FAIL (smoke: Ready 29,2 s, lượt hỏi 1,3 s, suspend 1,1 s, resume 1,5 s) |

**Vòng kiểm 2 — 2026-11-29** (xác nhận, cùng cách chạy; cả chuỗi lab 10 → 14 từ cluster trống) — [evidence](evidence/2026-11-29-vong2.log): mọi bước khớp Mong đợi, **không phải sửa gì**: A sạch 115 s; B như vòng 1; C exit 1 sau 335 s (cùng lỗi PodSecurity); D 11 s + cleanup 7 s; E setup 81 s, chạy lại 40 s, verify 91 OK · 0 WARN · 0 FAIL (smoke: Ready 35,7 s, lượt hỏi 2,4 s, suspend 1,1 s, resume 1,3 s).

**Vòng kiểm 3 — 2026-11-30** (bước C mới: gắn `privileged` trước, người dùng đồng ý; chạy bằng [`scripts/lab-check.py`](../../scripts/lab-check.py)) — [evidence](evidence/2026-11-30-vong3.log): 34 lệnh, **không lệnh nào thoát khác 0**; một mong đợi phải sửa (lần chạy lại setup 38 s).

| Bước | Kết quả |
|---|---|
| A | sạch, 115 s |
| B | như vòng 1–2: 6 `helm upgrade --install`, Substrate `1.0.0`, values đúng |
| C | 2 namespace `created` + `labeled`; `kagent installed successfully` sau **88 s**; `kagent`, `ate-system` mang `enforce=privileged`; WorkerPool `kagent-default` READY 1; 3 Harness; `default-model-config` = Gemini `gemini-3.5-flash-lite`; dev DB `postgres:18-alpine`, `vector` = 0; agent thử Ready sau 17,0 s, trả lời `pong` sau 1,8 s; dry-run `baseline`: worker `kagent-default` vi phạm (AppArmor, capabilities, hostPath, seccomp), atelet vi phạm (hostPath) |
| D | `kagent uninstalled successfully` sau 41 s; không còn release, CRD, ClusterTrustBundle; còn namespace `kagent`; cleanup xoá nốt |
| E | setup 91 s, chạy lại **38 s** (README ghi 40–60 s → sửa 35–60 s), verify 91 OK · 0 WARN · 0 FAIL (smoke: Ready 15,0 s, lượt hỏi 1,3 s, suspend 1,1 s, resume 1,3 s) |

**Vòng kiểm 4 — 2026-11-30** (chuỗi xác nhận lab 10 → 14, chạy bằng [`scripts/lab-check.py`](../../scripts/lab-check.py)) — [evidence](evidence/2026-11-30-vong4.log): mọi bước khớp về chức năng, 34 lệnh đều thoát 0: A 113 s; C `kagent install` 82 s, agent thử Ready 22,3 s, `pong`, dry-run `baseline` như vòng 3; D `kagent uninstall` **49,8 s** (README vừa ghi "khoảng 40 s" → sửa "trong vòng 1 phút"); E setup 101 s, chạy lại 38 s, verify 91 OK · 0 WARN · 0 FAIL (smoke Ready 20,4 s).

**Vòng kiểm 5 — 2026-11-30** (vòng cuối của chuỗi xác nhận 10 → 14, `scripts/lab-check.py`) — [evidence](evidence/2026-11-30-vong5.log): **không phải sửa gì**, 34 lệnh đều thoát 0: A 114 s; C `kagent install` 79 s, agent thử Ready 17,8 s, `pong`; D `kagent uninstall` 57,5 s; E setup 89 s, chạy lại 38 s, verify 91 OK · 0 WARN · 0 FAIL.

**Vòng kiểm 6 — 2026-11-30** (bước C mới: tạo sẵn cấu hình JWT in-cluster, kiểm bản cài CLI bằng `kagent-verify.sh`) — [evidence](evidence/2026-11-30-vong6.log): **không phải sửa gì**, 29 lệnh đều thoát 0. Cả hai cách cài từ cluster trống đều đạt:

| | `kagent install` (CLI) | `kagent-setup.sh` (script) |
|---|---|---|
| Cài | 86 s | 83 s |
| `kagent-verify.sh` (`SMOKE=true`) | `Kieu cai dat: cli` · 82 OK · 0 WARN · 0 FAIL | `Kieu cai dat: script` · 91 OK · 0 WARN · 0 FAIL |
| Smoke: Ready · lượt 1 · suspend · lượt 2 | 7,9 s · `pong` 1,4 s · 1,1 s · `ping` 1,3 s | 21,0 s · `pong` 1,2 s · 1,1 s · `ping` 1,4 s |
| `kubectl ate` (token ServiceAccount) | được chấp nhận (nhờ ConfigMap in-cluster tạo sẵn) | được chấp nhận |

**CLI và Helm (script repo) — khác nhau ở đâu** (bước B, C):

| | `kagent install` (CLI) | `kagent-setup.sh` (Helm) |
|---|---|---|
| Helm cần | **Helm 3** (Helm 4 lỗi) | Helm 3 hoặc 4 |
| Substrate | 1.0.0 | 1.0.0 (từ lần 3) |
| Database | dev DB `kagent-postgresql`, `postgres:18-alpine`, xác thực Pod Certificate, **không** pgvector | `pgvector/pgvector:pg16`, mật khẩu, có pgvector + `vectorEnabled` |
| PodSecurity namespace | không gắn → hỏng trên cluster `enforce: baseline` (Talos); gắn tay trước thì cài trọn trong 88 s | gắn `privileged` cho `kagent`, `ate-system` |
| Gỡ | `kagent uninstall` (~40 s): sạch cả ClusterTrustBundle, giữ namespace `kagent` | `kagent-cleanup.sh` (~54 s), xoá cả namespace |
| Harness, gRPC reflection | bật | bật |
| Xác thực JWT của Substrate | ghi dạng external → trên Talos `kubectl ate`: `invalid bearer token`; tạo sẵn ConfigMap in-cluster thì CLI giữ nguyên | tự nhận in-cluster/external |
| Sandbox guest image | không đặt → SandboxTemplate không bao giờ Ready | tự tra digest đúng release |
| Kiểm tra trước khi cài | không (user namespace, issuer…) | có |

## Lỗi gặp khi chạy và cách sửa

Mọi lỗi gặp khi làm theo README, kể cả lỗi của người chạy, kèm cách đã xử lý. Chi tiết kỹ thuật: [`docs/troubleshooting.md`](../../docs/troubleshooting.md). Loại: **hướng dẫn** (README sai/thiếu) · **script** · **sản phẩm** (kagent/docs) · **môi trường** (cluster, shell, provider) · **người chạy**.

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| 26/11 | E | Agent kẹt `GoldenActorCrashed`, log worker `no space left on device` | Talos đặt `user.max_user_namespaces=0`, gVisor cần user namespace | patch 2 worker ([`userns-patch.yaml`](../../scripts/talos/userns-patch.yaml), người dùng đồng ý); script kiểm tra mọi node trước khi cài | môi trường (docs không nhắc) |
| 26/11 | E | `kubectl ate`: `invalid bearer token` | script xếp issuer `https://<ip>:6443` của Talos vào loại external | script nhận diện issuer qua TLS công khai, dùng dạng in-cluster | script |
| 26/11 | E | lượt hỏi lỗi 404 | `gemini-2.5-flash` không còn cấp cho project mới | dùng `gemini-3.5-flash-lite` (mặc định của chart) | môi trường |
| 26/11 | E | `helm list -a` báo lỗi | Helm 4 bỏ cờ `-a` | script không dùng `-a` | script |
| 26/11 | E | verify bỏ sót lỗi | `pipefail` + `grep -q` (grep thoát sớm → SIGPIPE) | sửa cách lọc output trong verify | script |
| 26/11 | E | controller restart thừa khi cài mới | script luôn restart sau khi cài | chỉ restart khi cấu hình đổi | script |
| 26/11 | A | sót 4 ClusterTrustBundle `*.ate.dev` và ~480 MB `/var/lib/ate` trên node | `helm uninstall` không xoá tài nguyên cấp cluster, dữ liệu hostPath | cleanup xoá bundle; thêm `PURGE_NODE_DATA=true` | script |
| 29/11 lần 3 | — | script cài Substrate 1.0.1, trong khi kagent 1.0.1 ghim 1.0.0 | chọn bản Substrate mới nhất thay vì bản `go.mod`/docs ghim | mặc định `SUBSTRATE_VERSION=1.0.0` (người dùng chọn), chụp lại `upstream/` | script |
| 29/11 lần 3 | B | `failed to plan Helm export: invalid Helm values or chart input` | Helm 4 in `Pulled:`/`Digest:` ra stdout, CLI đọc stdout như YAML | thêm mục tải Helm 3 vào `.runs/helm3/`; chạy CLI với `PATH=$PWD/.runs/helm3:$PATH` | sản phẩm (docs chỉ ghi "Use Helm 3") |
| 29/11 lần 3 | B | chạy lại bước B: `Error: export directory already exists: …` | `--output-dir` không được tồn tại sẵn | thêm `rm -rf .runs/kagent-install` trước lệnh (tái hiện lại ở vòng kiểm 1) | hướng dẫn |
| 29/11 lần 3 | C | cài thất bại sau ~5,5 phút, atelet `violates PodSecurity "baseline:latest": hostPath volumes` | CLI không gắn nhãn PodSecurity; Talos mặc định `enforce: baseline` | 29/11: ghi là kết quả mong đợi (lặp lại ở vòng kiểm 1, 2). **30/11: người dùng đồng ý** → bước C tạo namespace và gắn `privileged` cho `kagent`, `ate-system` trước khi cài → cài trọn (vòng kiểm 3) | sản phẩm |
| 29/11 lần 3 | E | verify 90 OK, kiểm tra provider chỉ `INFO` | người chạy bỏ `source .env` | chạy lại đúng README → 92 OK | người chạy |
| vòng kiểm 1 | B | (quét tĩnh) `cat <file>` in ra terminal có thể mở pager và chờ phím `q` | máy này `alias cat='bat --paging=auto'` | đổi sang `yq '.' <file>` | hướng dẫn |
| vòng kiểm 1 | Dọn dẹp | hai lệnh thay thế nhau trong một khối — dán cả khối thì chạy cả hai | cách trình bày | tách hai khối, ghi "chọn **một**" | hướng dẫn |
| vòng kiểm 1 | E | setup 81 s, README ghi "khoảng 1,5–2 phút" | mong đợi ước lượng từ các lần trước | ghi theo khoảng đo được: 80–140 s | hướng dẫn (mong đợi) |
| vòng kiểm 2 | — | không gặp lỗi (lệnh nào thoát khác 0 cũng là lỗi README đã báo trước: bước C) | | | |
| vòng kiểm 3 (30/11) | C | (thay đổi theo quyết định của người dùng, không phải lỗi) bước C gắn `privileged` trước khi cài | — | cài trọn 88 s; thêm agent thử và dry-run `baseline` để trả lời câu hỏi mở | — |
| vòng kiểm 3 (30/11) | E | lần chạy lại setup mất 38 s, README ghi "khoảng 40–60 s" | mong đợi theo các lần trước (40–60 s) | ghi 35–60 s | hướng dẫn (mong đợi) |
| vòng kiểm 4 (30/11) | D | `kagent uninstall` sau khi cài trọn mất 49,8 s, README ghi "khoảng 40 s" | ghi theo một lần đo (41 s) | ghi "trong vòng 1 phút"; nới luôn E thành "1–2,5 phút, lần 2 dưới 1 phút" để không lệch vì dao động bình thường | hướng dẫn (mong đợi) |
| vòng kiểm 5 (30/11) | — | không gặp lỗi (`kagent uninstall` 57,5 s, vẫn trong mong đợi; ghi lại thành "khoảng 1 phút") | | | |
| 30/11 (kiểm cài đặt) | C | `kagent-verify.sh` trên bản cài CLI: 4 FAIL — Postgres `kagent-postgres-0` không có, `guestImage` trống, `vectorEnabled` false, **Substrate API từ chối token ServiceAccount** (`invalid bearer token`); 1 WARN Actor không đọc được trạng thái | 3 FAIL đầu: verify viết cho bản cài script; FAIL thứ 4: CLI ghi xác thực JWT dạng external dù issuer Talos là in-cluster | verify tự nhận kiểu cài (`INSTALL_MODE`), bản cài CLI chỉ báo INFO cho dev DB/pgvector/guestImage; bước C tạo sẵn ConfigMap `ate-api-authentication` dạng in-cluster (CLI giữ nguyên) → 0 FAIL | script · sản phẩm |
| 30/11 (kiểm cài đặt) | C | verify WARN `Con 1 dong ERROR sau luc Ready` | controller tự gọi MCP endpoint của chính nó lúc cổng 8083 chưa mở (cùng giây với Ready), lần sau thành công | verify bỏ qua ERROR trong 30 s đầu sau Ready | script |
| 30/11 (kiểm cài đặt) | C | `lab-check.py` cắt lệnh tạo ConfigMap ở dòng đầu heredoc | `zsh -n` coi heredoc chưa đóng là hợp lệ | công cụ tự theo dõi dấu kết thúc heredoc | script (công cụ) |
| vòng kiểm 6 (30/11) | — | không gặp lỗi: cả hai cách cài từ cluster trống, verify 0 FAIL | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md) — cho **cài/gỡ bằng Helm**, kèm nhận xét về CLI.

**Ưu điểm**

- Tự động hoá trọn vẹn được: từ cluster trống tới agent trả lời trong khoảng 3 phút; chạy lại an toàn (idempotent)
- Các bước trong docs cài Helm chính xác; status condition và log đủ để lần ra nguyên nhân
- Harness mặc định (chart 1.0.1) giúp tạo Agent ngay sau khi cài
- CLI: khi namespace đã `privileged`, cài trọn trong 88 s và có agent trả lời ngay; `kagent uninstall` gỡ sạch hơn `helm uninstall` (không sót ClusterTrustBundle)

**Nhược điểm / giới hạn**

- Nhiều thành phần: 6 chart, 3 namespace, PostgreSQL, rustfs, khoảng 15 Deployment/DaemonSet
- Yêu cầu node **không được tài liệu hoá** (user namespace) và cần namespace `privileged` + hostPath
- Phân loại issuer dễ sai trên distro không dùng `kubernetes.default.svc`
- Gỡ để lại tài nguyên cấp cluster (ClusterTrustBundle) và dữ liệu trên node
- Docs chậm theo bản vá (digest guest image), CI của tag 1.0.1 test K8s 1.35
- CLI `kagent install`: chỉ chạy với Helm 3 (Helm 4 báo lỗi chung chung, phải đọc mã nguồn mới ra), không gắn PodSecurity cho namespace nên hỏng trên cluster mặc định `enforce: baseline` như Talos (gắn tay trước thì chạy), và chọn sai dạng issuer trên Talos (token ServiceAccount bị từ chối) — cả ba đều không có trong docs
- Dev DB của CLI không có pgvector và không đặt guest image → memory và Sandbox không dùng được ngay sau khi cài

**Tradeoff**

- Đổi cô lập mạnh cho từng Session (gVisor) lấy đặc quyền ở cấp node (privileged, hostPath, user namespace)

**Nên dùng khi / Không nên dùng khi**

- Nên: cluster có node pool riêng cho WorkerPool, chấp nhận nới cứng hoá ở các node đó
- Không nên: cluster cứng hoá chặt không được đổi sysctl/PodSecurity; node rất nhỏ (< 3 GB RAM)

**Điểm** (✅ có evidence, chỉ phần cài/gỡ)

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 2 | 2 | 3 | — | — | 3 | — | — | — |

- T1 = 2: thiếu yêu cầu node trong docs, ghim phiên bản cũ, CI không test đúng bản K8s yêu cầu; CLI hỏng với Helm 4 và PodSecurity `baseline`
- T2 = 2: cần namespace privileged + bật user namespace trên node; auth `insecure` và tool server cluster-admin là mặc định
- T3 = 3: cài/gỡ tự động được (~2 phút) nhưng 3 lỗi phải đọc log sâu mới ra nguyên nhân
- T6 = 3: biết đường thì nhanh; lần đầu mất nhiều thời gian dò lỗi node/issuer

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Cài trên cluster trống (6 chart) | `kagent-setup.sh` | 9 | 140 s · 108 s · 105 s · 97 s · 98 s · 81 s · 81 s · 91 s · 101 s (5 lần cuối: Substrate 1.0.0) | 3 node Talos, worker ~3 CPU / 3 GB |
| Chạy lại setup | `kagent-setup.sh` lần 2 | 9 | 60 s · 51 s · 54 s · 41 s · 40 s · 40 s · 40 s · 38 s · 38 s | như trên |
| Gỡ cài đặt | `kagent-cleanup.sh -y` | 9 | 55 s · 54 s · 54 s; 120 s · 118 s · 114 s · 115 s · 115 s · 113 s khi `PURGE_NODE_DATA` | như trên |
| `kagent install` (CLI) tới lúc lỗi | bước C | 3 | 339 s · 331 s · 335 s (Helm chờ atelet 5 phút) | Helm 3.22.1 |
| `kagent uninstall` | bước D | 6 | 12 s · 11 s · 11 s (sau lần cài lỗi); 41 s · 50 s · 58 s (sau lần cài trọn) | |
| `kagent install` (CLI) cài trọn | bước C, namespace đã `privileged` | 4 | 88 s · 82 s · 79 s · 86 s | Helm 3.22.1 |
| `kagent-verify.sh` (`SMOKE=true`) trên bản cài CLI | bước C | 1 | 82 OK · 0 FAIL; Ready 7,9 s, suspend 1,1 s | |
| Agent trên bản cài CLI → Ready | bước C | 3 | 17,0 s · 22,3 s · 17,8 s; lượt hỏi 1,8 s | Harness `kagent-default` của CLI |
| Agent Ready (dựng golden snapshot) | smoke test | 11 | 9,6 – 35,7 s (29,2 s và 35,7 s: agent đầu tiên sau khi cài lại có xoá cache node; vòng 3, 4: 15,0 s, 20,4 s) | Harness `kagent-default` |
| Tạo Session | smoke test | 9 | 96 – 124 ms | |
| Suspend sau một lượt | smoke test (`kubectl ate`) | 9 | 85 ms · 89 ms · 1 174 ms · 70 ms · 1 132 ms · 1 130 ms · 1 137 ms · 1 129 ms · 69 ms | |
| Restore của Substrate | log `Restore timing breakdown` | 2 | ~0,16 s (sandbox 18 ms, app 20 ms, wakeup 96 ms) | [evidence](evidence/2026-11-26-do-tre.txt) |
| Một lượt hỏi (model qua egress) | smoke test + log egress | 21 | 1,25 – 2,4 s bình thường; 48 s, 54 s, 106 s khi API Gemini treo | gọi thẳng Gemini cũng treo 1/3 lần |
| Cache trên node | `talosctl usage /var/lib/ate` | 1 | ~480 MB trên node chạy worker | |
| Tài nguyên khi rảnh | — | — | chưa đo (cluster không có metrics-server) | |

## Rút ra

- Đã cập nhật: [`docs/troubleshooting.md`](../../docs/troubleshooting.md), [`docs/03-cai-dat.md`](../../docs/03-cai-dat.md), [`docs/10-bao-mat.md`](../../docs/10-bao-mat.md), ma trận (IN-01, IN-06, IN-08, IN-09, AG-02, TL-01, MD-06, RT-01), [`danh-gia/ket-luan.md`](../../danh-gia/ket-luan.md) (H1, H2, H10, H11, H12)
- Độ trễ đầu–cuối do model/mạng quyết định; suspend/restore của Substrate rất nhanh → lab 30 đo phân phối

## Câu hỏi mở

- API Gemini treo không đều (cả khi gọi thẳng) — ảnh hưởng UC02 (báo cáo định kỳ); theo dõi ở lab 11, 52
- Đo tài nguyên khi rảnh cần metrics-server

## Dọn dẹp

Giữ bản cài cho lab 11 trở đi. Khi muốn gỡ, chọn **một** trong hai lệnh:

```bash
./scripts/kagent-cleanup.sh -y                        # gỡ, giữ cache node cho lần cài sau
```

```bash
PURGE_NODE_DATA=true ./scripts/kagent-cleanup.sh -y   # gỡ và xoá sạch cả /var/lib/ate trên node
```
