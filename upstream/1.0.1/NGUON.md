# Nguồn gốc snapshot — kagent 1.0.1 / Agent Substrate 1.0.0

> File tự sinh bởi `scripts/snapshot-upstream.sh` lúc 2026-11-29T13:07:31Z. Đừng sửa tay — chạy lại script.

## Phiên bản và commit

| Thành phần | Phiên bản | Commit |
|---|---|---|
| kagent | `v1.0.1` | [`558e3d761d8e`](https://github.com/kagent-dev/kagent/tree/558e3d761d8ed2b0d23bfef1867a9d1915210121) |
| Agent Substrate | `v1.0.0` | [`563df06f6be7`](https://github.com/kagent-dev/substrate/tree/563df06f6be751c101539986896c17c55aa22a9d) |
| Docs (kagent-dev/website) | `54d3eb31eaa9d930220f5b2459ed9c07b58cf9aa` lúc 2026-11-25T20:58:37Z | [`54d3eb31eaa9`](https://github.com/kagent-dev/website/tree/54d3eb31eaa9d930220f5b2459ed9c07b58cf9aa) |

## Chart Helm (OCI)

| Chart | Phiên bản | Digest |
|---|---|---|
| `kagent-crds` | 1.0.1 | `sha256:6fda1c3d10ebc67b7e38dc8361700aebbe5ee73fcc205c5fd2cc2de9e1b85eeb` |
| `kagent` | 1.0.1 | `sha256:1c491dde742b91acd8056786177279d3ba8d61fc2c314f6dce66d00ea4bfe9c1` |
| `substrate-crds` | 1.0.0 | `sha256:2d1b331c4774dcb88d2d5ebcb017b294a43b4bfb5abeca719534bbc73c14c8d4` |
| `substrate-podcert` | 1.0.0 | `sha256:b21ec973ad28c9a417ce7167269bdf403a338ce96ff72cd422b5da987f9247cd` |
| `substrate-atelet` | 1.0.0 | `sha256:d1f92b24afe45c34b87f56446fb450f46c3e13869951df475867c7096ddf403f` |
| `substrate` | 1.0.0 | `sha256:2098ad8f79e8d00ffe5647286745ed1bf65531ce0b930175d83c8645345ac546` |

## Image runtime mặc định của Harness (`charts/kagent/builtin-harness-images.json`)

| Harness | Image |
|---|---|
| `kagent` | `ghcr.io/kagent-dev/kagent/golang-adk@sha256:d3b1151d39c529a6f921a58a995ff699963012001d2e5075f69bf613abebc24d` |
| `claude` | `ghcr.io/kagent-dev/kagent/claude-harness@sha256:111d28bc8552469b028d91ecd2352c9d44811aba07be12b1e6868db7948f904e` |
| `codex` | `ghcr.io/kagent-dev/kagent/codex-harness@sha256:6885f229b4ee70c9babf37f89ef5d93438eab049875e5bc129799fef6e4cfd19` |

## Nội dung

| Đường dẫn | Là gì |
|---|---|
| `crds/kagent/` | 8 CRD của kagent: Agent, AgentTemplate, EgressPolicy, Harness, ModelConfig, ModelProviderConfig, RemoteMCPServer, SandboxTemplate |
| `crds/substrate/` | 3 CRD của Substrate: CSIDriverConfig, SandboxConfig, WorkerPool |
| `charts/<chart>/values.yaml` | values mặc định của từng chart |
| `rendered/` | `helm template` với values mặc định (xem RBAC, Deployment, ConfigMap thật sự được tạo) |
| `release-notes/` | release notes GitHub của dòng 1.0.x |
| `docs-index.md` | 149 trang docs, link cố định theo commit |
| `docs/` | bản offline của docs (không commit, tạo lại bằng script) |

## Tạo lại đúng snapshot này

```bash
KAGENT_VERSION=1.0.1 SUBSTRATE_VERSION=1.0.0 WEBSITE_REF=54d3eb31eaa9d930220f5b2459ed9c07b58cf9aa ./scripts/snapshot-upstream.sh
```
