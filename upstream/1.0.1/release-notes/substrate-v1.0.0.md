<!-- Release notes generated using configuration in .github/release.yml at v1.0.0 -->

## What's Changed
### Other Changes
* Sync upstream v1 APIs and sandbox lifecycle fixes by @EItanya in https://github.com/kagent-dev/substrate/pull/97
* Sync upstream runtime, release, and Helm updates by @EItanya in https://github.com/kagent-dev/substrate/pull/103
* Sync upstream runtime, AgentGateway, and documentation updates by @EItanya in https://github.com/kagent-dev/substrate/pull/104
* Sync release-1.0 with upstream backports by @EItanya in https://github.com/kagent-dev/substrate/pull/108
* [release-1.0] Maintain fork release branches and unify publishing by @EItanya in https://github.com/kagent-dev/substrate/pull/109
* feat(helm): configure the router request parking budget on release-1.0 by @renato0307 in https://github.com/kagent-dev/substrate/pull/118
* Sync release-1.0 with upstream by @EItanya in https://github.com/kagent-dev/substrate/pull/120
* Sync release-1.0 to upstream rc2 by @EItanya in https://github.com/kagent-dev/substrate/pull/121
* [backport] charts/substrate: expose router timeouts with 60s defaults by @shashankram in https://github.com/kagent-dev/substrate/pull/134
* Sync release-1.0 with upstream by @EItanya in https://github.com/kagent-dev/substrate/pull/133
* Add a substrate-atelet chart for upgrading atelet separately by @iplay88keys in https://github.com/kagent-dev/substrate/pull/135
* Sync release-1.0 copyright and documentation updates by @EItanya in https://github.com/kagent-dev/substrate/pull/136


**Full Changelog**: https://github.com/kagent-dev/substrate/compare/v0.6.0...v1.0.0

## Images

Container images for this release are published as `ghcr.io/kagent-dev/substrate/<image>:v1.0.0` for `linux/amd64` and `linux/arm64`. The images a release publishes are listed in [Release images](https://github.com/kagent-dev/substrate/blob/v1.0.0/docs/dev/releasing.md#release-images).

## Install

From a checkout of `v1.0.0`, with Go, install the release images into the current kubectl context. On GKE, the default `--sandbox-classes=gvisor,microvm` downloads microVM guest assets from GitHub and uploads them with `gcloud` to `gs://<bucket>-assets` (created with atelet read access by `tools/setup-gcp create bucket` and `create iam` in https://github.com/ai-on-gke/substrate-gke). Add `--kind` for a kind cluster, or `--sandbox-classes=gvisor` to skip microVM staging.

```sh
git clone --depth 1 --branch v1.0.0 https://github.com/kagent-dev/substrate.git
cd substrate
go run ./cmd/ate-setup deploy ate-system \
  --image-repo ghcr.io/kagent-dev/substrate --image-tag v1.0.0 \
  --storage-bucket-name=<bucket> \
  --credential-provider='{"name":"k8s.io"}' \
  --ingress-allowed-spiffe-ids=<SPIFFE IDs of your ingress clients>
```

See [Installing pre-built images](https://github.com/kagent-dev/substrate/blob/v1.0.0/cmd/ate-setup/commands.md#installing-pre-built-images) for the flags.

## kubectl-ate

`kubectl-ate` is attached for Linux and macOS on amd64 and arm64. Download the binary for your platform and its `.sha256` file, check it, and put it on your `PATH` as `kubectl-ate`:

```sh
shasum -a 256 -c kubectl-ate-linux-amd64.sha256
install -m 0755 kubectl-ate-linux-amd64 ~/.local/bin/kubectl-ate
```

## Helm charts

Charts are published at `oci://ghcr.io/kagent-dev/substrate/helm` with version `1.0.0`:

- `substrate-crds`
- `substrate`
- `substrate-podcert`
- `substrate-atelet`

## Committers in this release

- @adamwathieu
- @aditya-shantanu
- @adrianludwin
- @annapendleton
- @aramase
- @BenTheElder
- @bochengchu
- @chuangw6
- @chw120
- @cloudonly
- @dberkov
- @destijl
- @dims
- @EItanya
- @ericcurtin
- @fvoznika
- @haiyanmeng
- @HavenXia
- @hdp617
- @igooch
- @iplay88keys
- @jiayimeow
- @juli4n
- @keithmattix
- @laoj2
- @LiorLieberman
- @mastersingh24
- @maxsmythe
- @mikedickey
- @moficodes
- @msau42
- @MushuEE
- @noahlwest
- @nybidari
- @QuentinBisson
- @renato0307
- @rikatz
- @roycaihw
- @sairajp-rewind
- @sfunkenhauser
- @shashankram
- @SHRUTI6991
- @shrutiyam-glitch
- @Sneha-at
- @stshrive
- @teemow
- @thockin
- @thompsonmax
- @tjorourke
- @ygao-g
- @yufan-su
- @zoez7

