#!/usr/bin/env bash
# snapshot-upstream.sh - Luu "anh chup" nguon goc (upstream) cua mot cap phien ban kagent + Agent Substrate
# vao upstream/<KAGENT_VERSION>/, de moi nhan dinh trong docs/ va danh-gia/ tro ve mot nguon co dinh.
#
# Cach dung (chay tu thu muc goc repo):
#   ./scripts/snapshot-upstream.sh
#   KAGENT_VERSION=1.1.0 SUBSTRATE_VERSION=1.1.0 ./scripts/snapshot-upstream.sh
#   diff -ru upstream/1.0.1 upstream/1.1.0          # xem phien ban moi thay doi gi
#
# Bien tuy chon:
#   KAGENT_VERSION=1.0.1       chart kagent / kagent-crds
#   SUBSTRATE_VERSION=1.0.0    chart substrate / substrate-atelet / substrate-podcert / substrate-crds (ban kagent 1.0.1 ghim)
#   WEBSITE_REF=main           nhanh hoac commit cua repo kagent-dev/website (chua docs)
#   WITH_DOCS=true             tai noi dung docs vao upstream/<ver>/docs/ (bi .gitignore, chi de tra cuu offline)
#   GITHUB_TOKEN=              tuy chon, tranh gioi han 60 request/gio cua GitHub API (khong bao gio in ra)
#
# Ket qua - file trong upstream/<ver>/ la TU SINH, dung sua tay (chay lai script):
#   NGUON.md                   phien ban, commit, digest chart, image runtime, cach tao lai
#   docs-index.md              danh sach trang docs + link co dinh theo commit website
#   crds/{kagent,substrate}/   moi CRD mot file
#   charts/<chart>/            values.yaml mac dinh (+ builtin-harness-images.json cua kagent)
#   rendered/                  manifest `helm template` voi values mac dinh
#   release-notes/             release notes GitHub cua dong <major>.<minor>.x den phien ban chon
#   docs/                      (khong commit) docs-site/content/kagent/latest + versions/snippets
#
# Can: helm, curl, jq, yq (mikefarah v4)

set -euo pipefail

KAGENT_VERSION="${KAGENT_VERSION:-1.0.1}"
SUBSTRATE_VERSION="${SUBSTRATE_VERSION:-1.0.0}"
WEBSITE_REF="${WEBSITE_REF:-main}"
WITH_DOCS="${WITH_DOCS:-true}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${OUT_DIR:-$ROOT/upstream/$KAGENT_VERSION}"

KAGENT_OCI="oci://ghcr.io/kagent-dev/kagent/helm"
SUB_OCI="oci://ghcr.io/kagent-dev/substrate/helm"
DOCS_PREFIX="docs-site/content/kagent/latest/"
ASSETS_PREFIX="docs-site/assets/kagent-docs/"
DOCS_URL="https://kagent.dev/docs/kagent/latest"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() {
  printf '\033[1;31mLOI: %s\033[0m\n' "$*" >&2
  exit 1
}

for bin in helm curl jq yq; do
  command -v "$bin" >/dev/null 2>&1 || die "Thieu lenh: $bin"
done
yq --version 2>/dev/null | grep -q 'mikefarah' || die "Can yq ban mikefarah v4 (https://github.com/mikefarah/yq)"

gh_api() { # path
  local auth=()
  [[ -n "${GITHUB_TOKEN:-}" ]] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
  curl -fsSL -H 'Accept: application/vnd.github+json' ${auth[@]+"${auth[@]}"} "https://api.github.com/$1"
}

tag_commit() { # owner/repo tag -> commit sha (giai ca annotated tag)
  local ref type sha
  ref="$(gh_api "repos/$1/git/ref/tags/$2")" || die "Khong tim thay tag $2 trong $1"
  type="$(jq -r .object.type <<<"$ref")"
  sha="$(jq -r .object.sha <<<"$ref")"
  if [[ "$type" == "tag" ]]; then sha="$(gh_api "repos/$1/git/tags/$sha" | jq -r .object.sha)"; fi
  echo "$sha"
}

# ---------- 1. Chart Helm ----------
log "Tai chart Helm (kagent $KAGENT_VERSION, substrate $SUBSTRATE_VERSION)"
mkdir -p "$TMP_DIR/charts"
: >"$TMP_DIR/chart-digests.md"
pull_chart() { # oci-repo chart version
  local out digest
  out="$(helm pull "$1/$2" --version "$3" --untar -d "$TMP_DIR/charts" 2>&1)" || die "helm pull $2 $3 loi: $out"
  digest="$(sed -n 's/^Digest: //p' <<<"$out")"
  printf '| `%s` | %s | `%s` |\n' "$2" "$3" "${digest:-?}" >>"$TMP_DIR/chart-digests.md"
  echo "  $2 $3 ${digest:-}"
}
pull_chart "$KAGENT_OCI" kagent-crds "$KAGENT_VERSION"
pull_chart "$KAGENT_OCI" kagent "$KAGENT_VERSION"
for c in substrate-crds substrate-podcert substrate-atelet substrate; do
  pull_chart "$SUB_OCI" "$c" "$SUBSTRATE_VERSION"
done

# Thu muc dich: xoa phan tu sinh cu (giu docs/ neu WITH_DOCS=false)
mkdir -p "$OUT"
rm -rf "$OUT/crds" "$OUT/charts" "$OUT/rendered" "$OUT/release-notes"
mkdir -p "$OUT/crds/kagent" "$OUT/crds/substrate" "$OUT/charts" "$OUT/rendered" "$OUT/release-notes"

log "Luu values mac dinh"
for c in kagent substrate substrate-atelet substrate-podcert; do
  mkdir -p "$OUT/charts/$c"
  cp "$TMP_DIR/charts/$c/values.yaml" "$OUT/charts/$c/values.yaml"
done
HARNESS_IMAGES="$TMP_DIR/charts/kagent/files/builtin-harness-images.json"
[[ -f "$HARNESS_IMAGES" ]] && cp "$HARNESS_IMAGES" "$OUT/charts/kagent/"

log "Tach CRD (moi kind mot file)"
split_crds() { # chart-dir out-dir
  helm template x "$1" --include-crds >"$TMP_DIR/crds.yaml"
  (cd "$2" && yq -s '.spec.names.kind' 'select(.kind == "CustomResourceDefinition")' "$TMP_DIR/crds.yaml")
  local f
  for f in "$2"/*.yml; do mv "$f" "${f%.yml}.yaml"; done
}
split_crds "$TMP_DIR/charts/kagent-crds" "$OUT/crds/kagent"
split_crds "$TMP_DIR/charts/substrate-crds" "$OUT/crds/substrate"
kinds() { find "$1" -name '*.yaml' -printf '%f\n' | sed 's/\.yaml$//' | sort | paste -sd, - | sed 's/,/, /g'; }
echo "  kagent: $(kinds "$OUT/crds/kagent")"
echo "  substrate: $(kinds "$OUT/crds/substrate")"

log "Render manifest voi values mac dinh"
helm template kagent "$TMP_DIR/charts/kagent" --namespace kagent >"$OUT/rendered/kagent.default.yaml"
RENDER_NOTE=""
if ! helm template substrate "$TMP_DIR/charts/substrate" --namespace ate-system \
  >"$OUT/rendered/substrate.default.yaml" 2>"$TMP_DIR/sub-render.err"; then
  rm -f "$OUT/rendered/substrate.default.yaml"
  RENDER_NOTE="Chart \`substrate\` khong render duoc voi values mac dinh: $(head -c 300 "$TMP_DIR/sub-render.err")"
fi

# ---------- 2. Release notes + commit cua tag ----------
log "Lay release notes va commit cua tag"
release_notes() { # owner/repo version prefix-file
  local minor="${2%.*}" tags t
  tags="$(gh_api "repos/$1/releases?per_page=100" |
    jq -r --arg m "v$minor." '.[] | select(.draft | not) | .tag_name | select(startswith($m))' |
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V)"
  for t in $tags; do
    # chi lay cac ban <= phien ban duoc chon
    [[ "$(printf '%s\n%s\n' "$t" "v$2" | sort -V | tail -n1)" == "v$2" ]] || continue
    gh_api "repos/$1/releases/tags/$t" | jq -r .body >"$OUT/release-notes/$3-$t.md"
    echo "  $3-$t.md"
  done
}
release_notes kagent-dev/kagent "$KAGENT_VERSION" kagent
release_notes kagent-dev/substrate "$SUBSTRATE_VERSION" substrate
KAGENT_COMMIT="$(tag_commit kagent-dev/kagent "v$KAGENT_VERSION")"
SUB_COMMIT="$(tag_commit kagent-dev/substrate "v$SUBSTRATE_VERSION")"

# ---------- 3. Docs (kagent-dev/website) ----------
log "Lay danh sach trang docs (kagent-dev/website @ $WEBSITE_REF)"
WEB_COMMIT_JSON="$(gh_api "repos/kagent-dev/website/commits/$WEBSITE_REF")"
WEBSITE_SHA="$(jq -r .sha <<<"$WEB_COMMIT_JSON")"
WEBSITE_DATE="$(jq -r .commit.committer.date <<<"$WEB_COMMIT_JSON")"
gh_api "repos/kagent-dev/website/git/trees/$WEBSITE_SHA?recursive=1" >"$TMP_DIR/tree.json"
[[ "$(jq -r .truncated "$TMP_DIR/tree.json")" == "false" ]] || echo "  Canh bao: cay thu muc website bi cat bot (truncated)"
jq -r --arg p "$DOCS_PREFIX" '.tree[] | select(.type == "blob") | .path | select(startswith($p) and endswith(".md"))' \
  "$TMP_DIR/tree.json" | LC_ALL=C sort >"$TMP_DIR/pages.txt"
jq -r --arg p "$ASSETS_PREFIX" '.tree[] | select(.type == "blob") | .path | select(startswith($p) and endswith(".md"))' \
  "$TMP_DIR/tree.json" | LC_ALL=C sort >"$TMP_DIR/assets.txt"
echo "  $(wc -l <"$TMP_DIR/pages.txt") trang, $(wc -l <"$TMP_DIR/assets.txt") file versions/snippets"

if [[ "$WITH_DOCS" == "true" ]]; then
  log "Tai noi dung docs vao $OUT/docs (khong commit)"
  rm -rf "$OUT/docs"
  mkdir -p "$OUT/docs"
  {
    while read -r p; do
      printf 'url = "https://raw.githubusercontent.com/kagent-dev/website/%s/%s"\noutput = "%s/docs/%s"\n' \
        "$WEBSITE_SHA" "$p" "$OUT" "${p#"$DOCS_PREFIX"}"
    done <"$TMP_DIR/pages.txt"
    while read -r p; do
      printf 'url = "https://raw.githubusercontent.com/kagent-dev/website/%s/%s"\noutput = "%s/docs/_assets/%s"\n' \
        "$WEBSITE_SHA" "$p" "$OUT" "${p#"$ASSETS_PREFIX"}"
    done <"$TMP_DIR/assets.txt"
  } >"$TMP_DIR/curl.cfg"
  curl -fsSL --parallel --parallel-max 8 --create-dirs -K "$TMP_DIR/curl.cfg" || die "Tai docs loi"
  GOT="$(find "$OUT/docs" -type f -name '*.md' | wc -l)"
  WANT="$(($(wc -l <"$TMP_DIR/pages.txt") + $(wc -l <"$TMP_DIR/assets.txt")))"
  [[ "$GOT" == "$WANT" ]] || die "Tai docs thieu: $GOT/$WANT file"
fi

log "Viet docs-index.md"
page_title() { # file -> title trong front matter (neu co)
  [[ -f "$1" ]] || return 0
  awk 'NR==1 && $0!="---"{exit} NR>1 && $0=="---"{exit} /^title:/{sub(/^title:[ ]*/,""); gsub(/^"|"$/,""); print; exit}' "$1"
}
{
  echo "# Mục lục docs kagent (latest) — kagent-dev/website @ \`${WEBSITE_SHA:0:12}\`"
  echo
  echo "> File tự sinh bởi \`scripts/snapshot-upstream.sh\`. Link GitHub cố định theo commit; link kagent.dev"
  echo "> trỏ tới bản *latest* hiện hành nên có thể đã khác. Bản offline: \`docs/\` cùng thư mục (không commit)."
  echo
  echo "| Trang | Tiêu đề | Đọc |"
  echo "|---|---|---|"
  while read -r p; do
    rel="${p#"$DOCS_PREFIX"}"
    slug="${rel%.md}"
    slug="${slug%_index}"
    slug="${slug%/}"
    title="$(page_title "$OUT/docs/$rel")"
    printf '| `%s` | %s | [site](%s/%s) · [gh@commit](https://github.com/kagent-dev/website/blob/%s/%s) |\n' \
      "$rel" "${title:-—}" "$DOCS_URL" "${slug:+$slug/}" "$WEBSITE_SHA" "$p"
  done <"$TMP_DIR/pages.txt"
} >"$OUT/docs-index.md"

# ---------- 4. NGUON.md ----------
log "Viet NGUON.md"
{
  echo "# Nguồn gốc snapshot — kagent $KAGENT_VERSION / Agent Substrate $SUBSTRATE_VERSION"
  echo
  echo "> File tự sinh bởi \`scripts/snapshot-upstream.sh\` lúc $(date -u +%Y-%m-%dT%H:%M:%SZ). Đừng sửa tay — chạy lại script."
  echo
  echo "## Phiên bản và commit"
  echo
  echo "| Thành phần | Phiên bản | Commit |"
  echo "|---|---|---|"
  echo "| kagent | \`v$KAGENT_VERSION\` | [\`${KAGENT_COMMIT:0:12}\`](https://github.com/kagent-dev/kagent/tree/$KAGENT_COMMIT) |"
  echo "| Agent Substrate | \`v$SUBSTRATE_VERSION\` | [\`${SUB_COMMIT:0:12}\`](https://github.com/kagent-dev/substrate/tree/$SUB_COMMIT) |"
  echo "| Docs (kagent-dev/website) | \`$WEBSITE_REF\` lúc $WEBSITE_DATE | [\`${WEBSITE_SHA:0:12}\`](https://github.com/kagent-dev/website/tree/$WEBSITE_SHA) |"
  echo
  echo "## Chart Helm (OCI)"
  echo
  echo "| Chart | Phiên bản | Digest |"
  echo "|---|---|---|"
  cat "$TMP_DIR/chart-digests.md"
  echo
  if [[ -f "$OUT/charts/kagent/builtin-harness-images.json" ]]; then
    echo "## Image runtime mặc định của Harness (\`charts/kagent/builtin-harness-images.json\`)"
    echo
    echo "| Harness | Image |"
    echo "|---|---|"
    jq -r 'to_entries[] | select(.key != "release") | "| `\(.key)` | `\(.value)` |"' "$OUT/charts/kagent/builtin-harness-images.json"
    echo
  fi
  echo "## Nội dung"
  echo
  echo "| Đường dẫn | Là gì |"
  echo "|---|---|"
  echo "| \`crds/kagent/\` | $(find "$OUT/crds/kagent" -name '*.yaml' | wc -l) CRD của kagent: $(kinds "$OUT/crds/kagent") |"
  echo "| \`crds/substrate/\` | $(find "$OUT/crds/substrate" -name '*.yaml' | wc -l) CRD của Substrate: $(kinds "$OUT/crds/substrate") |"
  echo "| \`charts/<chart>/values.yaml\` | values mặc định của từng chart |"
  echo "| \`rendered/\` | \`helm template\` với values mặc định (xem RBAC, Deployment, ConfigMap thật sự được tạo) |"
  echo "| \`release-notes/\` | release notes GitHub của dòng ${KAGENT_VERSION%.*}.x |"
  echo "| \`docs-index.md\` | $(wc -l <"$TMP_DIR/pages.txt") trang docs, link cố định theo commit |"
  echo "| \`docs/\` | bản offline của docs (không commit, tạo lại bằng script) |"
  [[ -n "$RENDER_NOTE" ]] && printf '\n> %s\n' "$RENDER_NOTE"
  echo
  echo "## Tạo lại đúng snapshot này"
  echo
  echo '```bash'
  echo "KAGENT_VERSION=$KAGENT_VERSION SUBSTRATE_VERSION=$SUBSTRATE_VERSION WEBSITE_REF=$WEBSITE_SHA ./scripts/snapshot-upstream.sh"
  echo '```'
} >"$OUT/NGUON.md"

log "Xong: $OUT"
find "$OUT" -maxdepth 2 -not -path "$OUT/docs/*" | sed "s#^$ROOT/##" | sort
