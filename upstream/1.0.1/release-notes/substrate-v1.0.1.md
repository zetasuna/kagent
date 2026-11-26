<!-- Release notes generated using configuration in .github/release.yml at v1.0.1 -->

## What's Changed
### Other Changes
* [release-1.0] Backport kubectl ate install, upgrade and uninstall by @EItanya in https://github.com/kagent-dev/substrate/pull/148
* [release-1.0] Skip third-party images in the upgrade e2e image check by @EItanya in https://github.com/kagent-dev/substrate/pull/150


**Full Changelog**: https://github.com/kagent-dev/substrate/compare/v1.0.0...v1.0.1

## Images

Container images for this release are published as `ghcr.io/kagent-dev/substrate/<image>:v1.0.1` for `linux/amd64` and `linux/arm64`. The images a release publishes are listed in [Release images](https://github.com/kagent-dev/substrate/blob/v1.0.1/docs/dev/releasing.md#release-images).

## Install

From a checkout of `v1.0.1`, with Go, install the release images into the current kubectl context. On GKE, the default `--sandbox-classes=gvisor,microvm` downloads microVM guest assets from GitHub and uploads them with `gcloud` to `gs://<bucket>-assets` (created with atelet read access by `tools/setup-gcp create bucket` and `create iam` in https://github.com/ai-on-gke/substrate-gke). Add `--kind` for a kind cluster, or `--sandbox-classes=gvisor` to skip microVM staging.

```sh
git clone --depth 1 --branch v1.0.1 https://github.com/kagent-dev/substrate.git
cd substrate
go run ./cmd/ate-setup deploy ate-system \
  --image-repo ghcr.io/kagent-dev/substrate --image-tag v1.0.1 \
  --storage-bucket-name=<bucket> \
  --credential-provider='{"name":"k8s.io"}' \
  --ingress-allowed-spiffe-ids=<SPIFFE IDs of your ingress clients>
```

See [Installing pre-built images](https://github.com/kagent-dev/substrate/blob/v1.0.1/cmd/ate-setup/commands.md#installing-pre-built-images) for the flags.

## kubectl-ate

`kubectl-ate` is attached for Linux and macOS on amd64 and arm64. Download the binary for your platform and its `.sha256` file, check it, and put it on your `PATH` as `kubectl-ate`:

```sh
shasum -a 256 -c kubectl-ate-linux-amd64.sha256
install -m 0755 kubectl-ate-linux-amd64 ~/.local/bin/kubectl-ate
```

## Helm charts

Charts are published at `oci://ghcr.io/kagent-dev/substrate/helm` with version `1.0.1`:

- `substrate-crds`
- `substrate`
- `substrate-podcert`
- `substrate-atelet`

## Committers in this release

- @EItanya
- @TarasLykhenko

