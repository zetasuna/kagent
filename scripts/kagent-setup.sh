#!/usr/bin/env bash
# kagent-setup.sh - Cai kagent 1.0.x + Agent Substrate (rustfs local) + Postgres test (co pgvector).
#
# Bam theo tai lieu: https://kagent.dev/docs/kagent/latest/setup/installation/  (muc "Install with Helm")
# Helm values nam trong scripts/values/*.yaml (doc file do de biet chinh xac script bat nhung gi).
#
# Cach dung (chay tu thu muc goc repo):
#   export OPENAI_API_KEY="sk-..."                      # PROVIDER mac dinh = openAI (dung nhu tai lieu)
#   ./scripts/kagent-setup.sh
#
#   export GEMINI_API_KEY="AIza..." ; PROVIDER=gemini ./scripts/kagent-setup.sh
#   source .env && ./scripts/kagent-setup.sh            # dung bien trong .env
#
# Bien tuy chon:
#   NS=kagent                  namespace kagent
#   KAGENT_VERSION=1.0.1       phien ban chart kagent / kagent-crds
#   SUBSTRATE_VERSION=1.0.0    phien ban chart substrate* va kubectl-ate. LUON di cap voi kagent: kagent 1.0.1 build
#                              tren substrate v1.0.0 (go.mod), docs va `kagent install` cung dung 1.0.0
#                              (substrate 1.0.1 chi them lenh kubectl ate install/upgrade/uninstall)
#                              (tai lieu: khong nang Substrate tach rieng, checkpoint se hong am tham)
#   PROVIDER=openAI            openAI | gemini  -> providers.default cua chart (ModelConfig default-model-config)
#   GEMINI_MODEL=gemini-3.5-flash-lite  model dung khi PROVIDER=gemini (trung mac dinh chart 1.0.1).
#                              gemini-2.5-flash da bi Google ngung voi project moi (404 "no longer available
#                              to new users", 2026-11). Manh hon: gemini-3.8-flash
#   ENABLE_MEMORY=true         tao extension pgvector (schema extensions) + bat config.database.vectorEnabled
#   SANDBOX_GUEST_IMAGE=       guest image cho Sandbox, pin digest (repo@sha256:...). Rong = tu tra tren
#                              ghcr.io theo KAGENT_VERSION; tra khong duoc thi Sandbox se khong dung duoc
#   CLUSTER_DOMAIN=cluster.local    doi neu cluster domain khac
#   ISSUER_TYPE=auto           auto | in-cluster | external  (cach xac thuc JWT cua k8s)
#   PG_STORAGE=2Gi             dung luong PVC Postgres
#   PG_IMAGE=pgvector/pgvector:pg16
#   PG_RESTRICTED=false        true = securityContext cho PodSecurity "restricted"
#   KAGENT_SQL_FILE=           duong dan setup.sql cua kagent (neu may khong ra duoc GitHub)
#                              ban luu san: scripts/sql/setup-postgres.sql
#   SUBSTRATE_SQL_FILE=        duong dan setup.sql cua substrate
#   ATE_PSA_PRIVILEGED=true    dat PodSecurity "privileged" cho ate-system (atelet can hostPath;
#                              cluster mac dinh "baseline" nhu Talos se chan). false = khong dong vao
#   KAGENT_PSA_PRIVILEGED=true dat PodSecurity "privileged" cho namespace kagent (pod worker gVisor can
#                              NET_ADMIN/SYS_ADMIN/hostPath; baseline se chan). false = khong dong vao
#   SKIP_K8S_CHECK=false       true = bo qua kiem tra API certificates (K8s >= 1.37)
#   SKIP_USERNS_CHECK=false    true = bo qua kiem tra user.max_user_namespaces tren node (gVisor can > 0)
#   CHECK_IMAGE=busybox:1.36   image cua pod tam dung de doc sysctl tren tung node
#   INSTALL_CLI=true           cai kagent CLI bang get-kagent (cua dung tag release) vao $HOME/bin;
#                              false = bo qua (lab session/sandbox/checkpoint can CLI)
#   TIMEOUT=300s               thoi gian cho rollout
#
# Object storage: DUNG rustfs local (S3-tuong-thich) di kem chart `substrate` trong cluster.
# KHONG dung AWS. Thong tin dang nhap mac dinh rustfsadmin/rustfsadmin chi noi bo cluster.
# Postgres: 1 pod trong namespace kagent, chi de TEST (khong HA, khong TLS).

set -euo pipefail

NS="${NS:-kagent}"
ATE_NS="ate-system"
PODCERT_NS="podcertificate-controller-system"
KAGENT_VERSION="${KAGENT_VERSION:-1.0.1}"
SUBSTRATE_VERSION="${SUBSTRATE_VERSION:-1.0.0}"
PROVIDER="${PROVIDER:-openAI}"
GEMINI_MODEL="${GEMINI_MODEL:-gemini-3.5-flash-lite}"
ENABLE_MEMORY="${ENABLE_MEMORY:-true}"
SANDBOX_GUEST_IMAGE="${SANDBOX_GUEST_IMAGE:-}"
CLUSTER_DOMAIN="${CLUSTER_DOMAIN:-cluster.local}"
ISSUER_TYPE="${ISSUER_TYPE:-auto}"
PG_STORAGE="${PG_STORAGE:-2Gi}"
PG_IMAGE="${PG_IMAGE:-pgvector/pgvector:pg16}"
PG_RESTRICTED="${PG_RESTRICTED:-false}"
SKIP_K8S_CHECK="${SKIP_K8S_CHECK:-false}"
SKIP_USERNS_CHECK="${SKIP_USERNS_CHECK:-false}"
CHECK_IMAGE="${CHECK_IMAGE:-busybox:1.36}"
ATE_PSA_PRIVILEGED="${ATE_PSA_PRIVILEGED:-true}"
KAGENT_PSA_PRIVILEGED="${KAGENT_PSA_PRIVILEGED:-true}"
INSTALL_CLI="${INSTALL_CLI:-true}"
TIMEOUT="${TIMEOUT:-300s}"
VALUES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/values"

PG_ADMIN_USER="${PG_ADMIN_USER:-kagent}"
PG_DB="${PG_DB:-kagent}"
PG_HOST="kagent-postgres.${NS}.svc.${CLUSTER_DOMAIN}"

KAGENT_SQL_FILE="${KAGENT_SQL_FILE:-}"
SUBSTRATE_SQL_FILE="${SUBSTRATE_SQL_FILE:-}"
KAGENT_SQL_URL="https://raw.githubusercontent.com/kagent-dev/kagent/refs/tags/v${KAGENT_VERSION}/go/core/pkg/postgressetup/setup.sql"
SUBSTRATE_SQL_URL="https://raw.githubusercontent.com/kagent-dev/substrate/refs/tags/v${SUBSTRATE_VERSION}/pkg/postgressetup/setup.sql"
# get-kagent lay theo dung tag release (khong lay tu nhanh main); script tu kiem tra sha256 cua binary
GET_KAGENT_URL="https://raw.githubusercontent.com/kagent-dev/kagent/refs/tags/v${KAGENT_VERSION}/scripts/get-kagent"
SANDBOX_GUEST_REPO="kagent-dev/kagent/sandbox-guest"

KAGENT_CRDS_CHART="oci://ghcr.io/kagent-dev/kagent/helm/kagent-crds"
KAGENT_CHART="oci://ghcr.io/kagent-dev/kagent/helm/kagent"
SUB_CRDS_CHART="oci://ghcr.io/kagent-dev/substrate/helm/substrate-crds"
SUB_PODCERT_CHART="oci://ghcr.io/kagent-dev/substrate/helm/substrate-podcert"
SUB_ATELET_CHART="oci://ghcr.io/kagent-dev/substrate/helm/substrate-atelet"
SUB_CHART="oci://ghcr.io/kagent-dev/substrate/helm/substrate"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() {
  printf '\033[1;31mLOI: %s\033[0m\n' "$*" >&2
  exit 1
}

download() {
  local url="$1" out="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$url" -o "$out"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$out" "$url"
  else return 1; fi
}

apply_secret() { # ns name key value
  kubectl -n "$1" create secret generic "$2" "--from-literal=$3=$4" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
}

# Doc scripts/values/<file>, thay placeholder ${BIEN} bang gia tri bien shell cung ten (chi cac bien
# duoc liet ke), ghi ra file tam. Bash thuan, khong can envsubst. Con placeholder sot -> dung lai.
render_values() { # ten-file-trong-values-dir file-dich BIEN...
  local src="$VALUES_DIR/$1" dst="$2" content var
  shift 2
  [[ -f "$src" ]] || die "Khong thay file values: $src"
  content="$(<"$src")"
  for var in "$@"; do content="${content//"\${$var}"/"${!var}"}"; done
  if grep -q '\${' <<<"$content"; then
    die "Con placeholder chua thay trong $src: $(grep -o '\${[A-Za-z_]*}' <<<"$content" | sort -u | tr '\n' ' ')"
  fi
  printf '%s\n' "$content" >"$dst"
}

# Digest cua image tren ghcr.io (token an danh). In ra "sha256:..." hoac rong neu loi.
ghcr_digest() { # repo (vd kagent-dev/kagent/sandbox-guest) tag
  local token
  command -v curl >/dev/null 2>&1 || return 0
  token="$(curl -fsSL "https://ghcr.io/token?scope=repository:$1:pull" 2>/dev/null | jq -r '.token // empty' 2>/dev/null)"
  [[ -n "$token" ]] || return 0
  curl -fsSI -H "Authorization: Bearer $token" \
    -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    "https://ghcr.io/v2/$1/manifests/$2" 2>/dev/null | tr -d '\r' |
    awk -F': ' 'tolower($1)=="docker-content-digest"{print $2; exit}'
}

diag_ns() { # ns
  echo "--- Pod trong $1 ---"
  kubectl -n "$1" get pods 2>&1 || true
  echo "--- Event gan nhat ---"
  kubectl -n "$1" get events --sort-by=.lastTimestamp 2>/dev/null | tail -n 15 || true
}

# ---------- 0. Kiem tra dieu kien ----------
for bin in kubectl helm jq openssl; do
  command -v "$bin" >/dev/null 2>&1 || die "Thieu lenh: $bin"
done
command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || die "Can curl hoac wget"
kubectl cluster-info >/dev/null 2>&1 || die "Khong ket noi duoc cluster (kiem tra kubeconfig)"

case "$PROVIDER" in
openAI)
  API_KEY="${OPENAI_API_KEY:-}"
  KEY_ENV="OPENAI_API_KEY"
  ;;
gemini)
  API_KEY="${GEMINI_API_KEY:-}"
  KEY_ENV="GEMINI_API_KEY"
  ;;
*) die "PROVIDER khong ho tro: $PROVIDER (openAI | gemini)" ;;
esac
[[ -n "$API_KEY" ]] || die "Chua dat $KEY_ENV (export $KEY_ENV=...)"

[[ -n "$(kubectl get sc -o name 2>/dev/null)" ]] ||
  die "Cluster chua co StorageClass. Postgres/rustfs can PVC (vi du local-path-provisioner)."

# Tai lieu: Agent Substrate can API PodCertificateRequest va ClusterTrustBundle (GA o Kubernetes 1.37)
if [[ "$SKIP_K8S_CHECK" != "true" ]]; then
  CERT_APIS="$(kubectl api-resources --api-group=certificates.k8s.io -o name 2>/dev/null || true)"
  if ! grep -q 'podcertificaterequests' <<<"$CERT_APIS" || ! grep -q 'clustertrustbundles' <<<"$CERT_APIS"; then
    kubectl version 2>/dev/null | grep -i 'server' || true
    die "Cluster thieu API PodCertificateRequest/ClusterTrustBundle (tai lieu yeu cau Kubernetes 1.37+). Nang cap cluster, hoac dat SKIP_K8S_CHECK=true neu da bat tinh nang nay."
  fi
fi

# ---------- 1. Namespace ----------
log "Tao namespace $NS va $PODCERT_NS"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl create namespace "$PODCERT_NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Danh dau namespace do script nay tao de cleanup biet duong xoa
kubectl label namespace "$PODCERT_NS" kagent-setup/managed=true --overwrite >/dev/null
# Tai lieu: bat buoc, neu khong controller loi "context deadline exceeded"
kubectl label namespace "$NS" ate.dev/api-access=true --overwrite >/dev/null
# Pod worker gVisor (WorkerPool kagent-default) chay trong namespace kagent va can hostPath, NET_ADMIN,
# SYS_ADMIN, AppArmor/seccomp Unconfined -> bi PodSecurity "baseline" chan. Tai lieu khong de cap.
# Worker phai cung namespace voi Harness nen khong tach ra duoc -> noi long namespace kagent.
if [[ "$KAGENT_PSA_PRIVILEGED" == "true" ]]; then
  kubectl label namespace "$NS" \
    pod-security.kubernetes.io/enforce=privileged \
    pod-security.kubernetes.io/warn=privileged \
    pod-security.kubernetes.io/audit=privileged --overwrite >/dev/null
fi

# ---------- 1b. Node: user namespace cho gVisor ----------
# gVisor cua Substrate tao user namespace cho moi sandbox. Distro cung hoa tat tinh nang nay (vd Talos mac dinh
# user.max_user_namespaces=0) -> golden actor crash "fork/exec ...: no space left on device", Agent ket
# Ready=False (GoldenActorCrashed) mai mai. Docs kagent 1.0.1 KHONG nhac dieu kien nay (da gap tren homelab).
# Doc sysctl bang pod tam tren moi node lap lich duoc (pod thuong o user namespace goc nen thay gia tri cua node).
# Tao pod tam (khong attach: `run -i` + doi ten container lam kubectl in gia tri 2 lan), cho xong, doc log,
# lay DONG DAU TIEN toan chu so. securityContext hop PSA "restricted" de chay ca khi namespace khong noi long.
read_node_userns() { # node -> gia tri (rong neu khong doc duoc)
  local pn="userns-check-$RANDOM" ph=""
  kubectl -n "$NS" run "$pn" --restart=Never --image="$CHECK_IMAGE" \
    --overrides="{\"apiVersion\":\"v1\",\"spec\":{\"nodeName\":\"$1\",
      \"securityContext\":{\"runAsNonRoot\":true,\"runAsUser\":65534,\"seccompProfile\":{\"type\":\"RuntimeDefault\"}},
      \"containers\":[{\"name\":\"$pn\",\"image\":\"$CHECK_IMAGE\",\"command\":[\"cat\",\"/proc/sys/user/max_user_namespaces\"],
        \"securityContext\":{\"allowPrivilegeEscalation\":false,\"capabilities\":{\"drop\":[\"ALL\"]}}}]}}" \
    >/dev/null 2>&1 || return 0
  for _ in {1..90}; do
    ph="$(kubectl -n "$NS" get pod "$pn" -o jsonpath='{.status.phase}' 2>/dev/null)"
    [[ "$ph" == "Succeeded" || "$ph" == "Failed" ]] && break
    sleep 1
  done
  [[ "$ph" == "Succeeded" ]] && kubectl -n "$NS" logs "$pn" 2>/dev/null | grep -m1 -E '^[0-9]+$'
  kubectl -n "$NS" delete pod "$pn" --ignore-not-found --wait=false >/dev/null 2>&1
  return 0
}
if [[ "$SKIP_USERNS_CHECK" != "true" ]]; then
  log "Kiem tra user.max_user_namespaces tren cac node (gVisor can > 0)"
  USERNS_BAD=()
  USERNS_UNKNOWN=0
  for node in $(kubectl get nodes -o json | jq -r '.items[]
      | select(.spec.unschedulable != true)
      | select([.spec.taints[]? | select(.effect == "NoSchedule" or .effect == "NoExecute")] | length == 0)
      | .metadata.name'); do
    v="$(read_node_userns "$node")"
    echo "  $node: user.max_user_namespaces=${v:-?}"
    if [[ -z "$v" ]]; then
      USERNS_UNKNOWN=$((USERNS_UNKNOWN + 1))
    elif [[ "$v" == "0" ]]; then
      USERNS_BAD+=("$node")
    fi
  done
  [[ "$USERNS_UNKNOWN" -gt 0 ]] && echo "  Canh bao: khong doc duoc tren $USERNS_UNKNOWN node (pull $CHECK_IMAGE loi?) - bo qua kiem tra o node do"
  if [[ "${#USERNS_BAD[@]}" -gt 0 ]]; then
    die "Node ${USERNS_BAD[*]}: user.max_user_namespaces=0 -> gVisor khong tao duoc sandbox, Agent se khong bao gio Ready.
  Talos: them vao machine config cua cac node worker roi apply (khong can reboot):
      machine:
        sysctls:
          user.max_user_namespaces: \"11255\"
      talosctl -n <ip-node-worker> patch machineconfig --patch @userns-patch.yaml
  Distro khac: sysctl -w user.max_user_namespaces=11255 (va luu vao /etc/sysctl.d/).
  Van muon cai (agent se khong chay): SKIP_USERNS_CHECK=true"
  fi
fi

# ---------- 2. PostgreSQL (test) ----------
ensure_pw() { # key
  local key="$1"
  if ! kubectl -n "$NS" get secret kagent-pg-passwords >/dev/null 2>&1; then
    kubectl -n "$NS" create secret generic kagent-pg-passwords "--from-literal=${key}=$(openssl rand -hex 16)" >/dev/null
    return 0
  fi
  if [[ -z "$(kubectl -n "$NS" get secret kagent-pg-passwords -o "jsonpath={.data.${key}}" 2>/dev/null)" ]]; then
    kubectl -n "$NS" patch secret kagent-pg-passwords --type merge \
      -p "{\"stringData\":{\"${key}\":\"$(openssl rand -hex 16)\"}}" >/dev/null
  fi
}
getpw() { kubectl -n "$NS" get secret kagent-pg-passwords -o "jsonpath={.data.$1}" | base64 -d; }

log "Tao mat khau Postgres (giu nguyen neu da co)"
if ! kubectl -n "$NS" get secret pg-admin >/dev/null 2>&1; then
  kubectl -n "$NS" create secret generic pg-admin "--from-literal=POSTGRES_PASSWORD=$(openssl rand -hex 16)" >/dev/null
fi
for k in owner readwrite substrate_owner substrate_readwrite; do ensure_pw "$k"; done

POD_SC=""
CTR_SC=""
if [[ "$PG_RESTRICTED" == "true" ]]; then
  POD_SC=$'      securityContext:\n        runAsNonRoot: true\n        runAsUser: 999\n        runAsGroup: 999\n        fsGroup: 999\n        seccompProfile:\n          type: RuntimeDefault'
  CTR_SC=$'          securityContext:\n            allowPrivilegeEscalation: false\n            capabilities:\n              drop: ["ALL"]'
fi

log "Trien khai Postgres ($PG_IMAGE, PVC $PG_STORAGE)"
kubectl -n "$NS" apply -f - <<EOF
apiVersion: v1
kind: Service
metadata:
  name: kagent-postgres
spec:
  selector:
    app: kagent-postgres
  ports:
    - port: 5432
---
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: kagent-postgres
spec:
  serviceName: kagent-postgres
  replicas: 1
  selector:
    matchLabels:
      app: kagent-postgres
  template:
    metadata:
      labels:
        app: kagent-postgres
    spec:
${POD_SC}
      containers:
        - name: postgres
          image: ${PG_IMAGE}
${CTR_SC}
          env:
            - name: POSTGRES_USER
              value: "${PG_ADMIN_USER}"
            - name: POSTGRES_DB
              value: "${PG_DB}"
            - name: POSTGRES_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: pg-admin
                  key: POSTGRES_PASSWORD
            - name: PGDATA
              value: "/var/lib/postgresql/data/pgdata"
          ports:
            - containerPort: 5432
          volumeMounts:
            - name: data
              mountPath: /var/lib/postgresql/data
          readinessProbe:
            exec:
              command: ["pg_isready", "-U", "${PG_ADMIN_USER}", "-d", "${PG_DB}"]
            periodSeconds: 5
  volumeClaimTemplates:
    - metadata:
        name: data
      spec:
        accessModes: ["ReadWriteOnce"]
        resources:
          requests:
            storage: ${PG_STORAGE}
EOF

log "Cho Postgres san sang (toi da $TIMEOUT)"
kubectl -n "$NS" rollout status statefulset/kagent-postgres --timeout="$TIMEOUT" ||
  die "Postgres chua san sang. Xem: kubectl -n $NS describe pod kagent-postgres-0 ; kubectl -n $NS logs kagent-postgres-0"

# ---------- 3. CRD (tai lieu 3a) ----------
log "Cai CRD: kagent-crds va substrate-crds (phien ban $KAGENT_VERSION / $SUBSTRATE_VERSION)"
helm upgrade --install kagent-crds "$KAGENT_CRDS_CHART" --version "$KAGENT_VERSION" \
  --namespace "$NS" --create-namespace --wait || die "Cai kagent-crds loi"
helm upgrade --install substrate-crds "$SUB_CRDS_CHART" --version "$SUBSTRATE_VERSION" \
  --namespace "$ATE_NS" --create-namespace --wait || die "Cai substrate-crds loi"

# ---------- 4. Chung chi va dinh danh (tai lieu 3b) ----------
# Luon dung kubectl-ate DUNG phien ban Substrate (ban cu trong PATH co the khong khop), kiem tra sha256
# theo release notes. INSTALL_CLI=true thi buoc 8 cai luon ban nay vao $HOME/bin (lab 30 can `kubectl ate`).
log "Chuan bi kubectl-ate v${SUBSTRATE_VERSION} (kiem tra sha256)"
OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
ARCH="$(uname -m | sed 's/x86_64/amd64/; s/aarch64/arm64/')"
ATE_URL="https://github.com/kagent-dev/substrate/releases/download/v${SUBSTRATE_VERSION}/kubectl-ate-${OS}-${ARCH}"
mkdir -p "$TMP_DIR/bin"
sha256_of() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
download "$ATE_URL.sha256" "$TMP_DIR/kubectl-ate.sha256" || die "Khong tai duoc file sha256 cua kubectl-ate"
ATE_SHA="$(cut -d' ' -f1 "$TMP_DIR/kubectl-ate.sha256")"
if [[ -x "$HOME/bin/kubectl-ate" && "$(sha256_of "$HOME/bin/kubectl-ate")" == "$ATE_SHA" ]]; then
  # Ban da cai lan truoc dung sha256 cua release -> khong tai lai (~130 MB)
  cp "$HOME/bin/kubectl-ate" "$TMP_DIR/bin/kubectl-ate"
  echo "  dung lai \$HOME/bin/kubectl-ate (khop sha256 cua v${SUBSTRATE_VERSION})"
else
  download "$ATE_URL" "$TMP_DIR/bin/kubectl-ate" || die "Khong tai duoc kubectl-ate (kiem tra truy cap github.com)"
  [[ "$(sha256_of "$TMP_DIR/bin/kubectl-ate")" == "$ATE_SHA" ]] || die "kubectl-ate sai checksum sha256 - khong dung"
fi
chmod +x "$TMP_DIR/bin/kubectl-ate"
export PATH="$TMP_DIR/bin:$PATH"
kubectl ate --help >/dev/null 2>&1 || die "kubectl-ate khong chay duoc"

ensure_ca_pool() { # name namespace key-type
  if kubectl -n "$2" get secret "$1" >/dev/null 2>&1; then return 0; fi
  kubectl ate admin make-ca-pool --ca-id=1 "--key-type=$3" "--name=$1" "--secret-namespace=$2" ||
    die "Tao CA pool $1 loi"
}

log "Tao cac signer pool (bo qua pool da ton tai)"
for pool in service-dns-ca-pool postgres-ca-pool pod-identity-ca-pool; do
  ensure_ca_pool "$pool" "$PODCERT_NS" ED25519
done
if ! kubectl -n "$ATE_NS" get secret actor-id-jwt-pool >/dev/null 2>&1; then
  kubectl ate admin make-jwt-pool --key-id=1 --name=actor-id-jwt-pool "--secret-namespace=$ATE_NS" ||
    die "Tao JWT pool loi"
fi
ensure_ca_pool actor-id-ca-pool "$ATE_NS" ED25519
ensure_ca_pool egress-mitm-ca-pool "$ATE_NS" ECDSAP256 # can cho HTTPS di ra tu agent (model/MCP)

log "Cau hinh xac thuc cho Agent Substrate API"
ACTOR_CA_ROOT="$(kubectl get secret actor-id-ca-pool -n "$ATE_NS" -o jsonpath='{.data.pool}' | base64 --decode |
  jq -r '.CAs[0].RootCertificateDER' | base64 --decode | openssl x509 -inform der -outform pem)"
[[ -n "$ACTOR_CA_ROOT" ]] || die "Khong lay duoc root CA cua actor-id-ca-pool"
apply_secret "$ATE_NS" actor-id-ca-certs ca.crt "$ACTOR_CA_ROOT"

K8S_ISSUER="$(kubectl get --raw /.well-known/openid-configuration | jq -r .issuer)"
[[ -n "$K8S_ISSUER" && "$K8S_ISSUER" != "null" ]] || die "Khong doc duoc issuer tu /.well-known/openid-configuration"
echo "  issuer: $K8S_ISSUER"

if [[ "$ISSUER_TYPE" == "auto" ]]; then
  # Tai lieu (setup/installation): issuer "external" = client CONG KHAI doc duoc discovery qua TLS cong khai
  # (vd GKE). Issuer chi toi duoc bang CA cua cluster la "in-cluster": kind (https://kubernetes.default.svc...),
  # Talos/kubeadm (https://<ip-control-plane>:6443, chung chi tu ky). Chon sai -> Substrate API tu choi token
  # ServiceAccount ("invalid bearer token", vd `kubectl ate get actors`). Thu tai discovery bang TLS cong khai:
  if command -v curl >/dev/null 2>&1; then
    if curl -fsS --max-time 10 -o /dev/null "${K8S_ISSUER%/}/.well-known/openid-configuration" 2>/dev/null; then
      ISSUER_TYPE="external"
    else
      ISSUER_TYPE="in-cluster"
    fi
  elif [[ "$K8S_ISSUER" == *"kubernetes.default.svc"* ]]; then
    ISSUER_TYPE="in-cluster"
  else
    ISSUER_TYPE="external"
  fi
fi
echo "  loai issuer: $ISSUER_TYPE (doi bang ISSUER_TYPE=in-cluster|external neu sai)"

AUTH_FILE="$TMP_DIR/authentication.yaml"
if [[ "$ISSUER_TYPE" == "in-cluster" ]]; then
  cat >"$AUTH_FILE" <<EOF
jwtProviders:
- name: kubernetes
  issuer: ${K8S_ISSUER}
  audiences: [api.ate-system.svc]
  certificateAuthorityFile: /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
  discoveryTokenFile: /var/run/secrets/kubernetes.io/serviceaccount/token
EOF
else
  cat >"$AUTH_FILE" <<EOF
jwtProviders:
- name: kubernetes
  issuer: ${K8S_ISSUER}
  audiences: [api.ate-system.svc]
EOF
fi
OLD_AUTH="$(kubectl -n "$ATE_NS" get configmap ate-api-authentication -o jsonpath='{.data.authentication\.yaml}' 2>/dev/null || true)"
kubectl -n "$ATE_NS" create configmap ate-api-authentication \
  --from-file=authentication.yaml="$AUTH_FILE" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Chay lai setup ma cau hinh doi (vd sua loai issuer) -> ate-api-server phai restart moi nhan (buoc 6)
AUTH_CHANGED="false"
[[ -n "$OLD_AUTH" && "$OLD_AUTH" != "$(<"$AUTH_FILE")" ]] && AUTH_CHANGED="true"

log "Cai PodCertificate controller (substrate-podcert)"
helm upgrade --install substrate-podcert "$SUB_PODCERT_CHART" --version "$SUBSTRATE_VERSION" \
  --namespace "$PODCERT_NS" --create-namespace --wait --timeout 5m ||
  {
    diag_ns "$PODCERT_NS"
    die "Cai substrate-podcert loi"
  }

# ---------- 5. PostgreSQL setup + Secret ket noi (tai lieu 3c) ----------
fetch_sql() { # file-override url out
  if [[ -n "$1" ]]; then
    [[ -f "$1" ]] || die "Khong thay file: $1"
    echo "$1"
    return 0
  fi
  download "$2" "$3" || die "Khong tai duoc $2 (dat bien *_SQL_FILE neu may khong ra duoc GitHub)"
  [[ -s "$3" ]] || die "File tai ve bi rong: $2"
  echo "$3"
}

# Dat bien psql bang \set o dau stdin (mat khau khong nam trong tham so dong lenh);
# setup.sql yeu cau chay trong MOT transaction.
run_sql() { # sql_file name=value ...
  local sql_file="$1"
  shift
  local kv
  {
    for kv in "$@"; do printf '\\set %s %s\n' "${kv%%=*}" "'${kv#*=}'"; done
    cat "$sql_file"
  } | kubectl -n "$NS" exec -i kagent-postgres-0 -- \
    psql -U "$PG_ADMIN_USER" -d "$PG_DB" --no-psqlrc \
    -v ON_ERROR_STOP=1 --single-transaction -f -
}

KAGENT_OWNER_PW="$(getpw owner)"
KAGENT_RW_PW="$(getpw readwrite)"
SUB_OWNER_PW="$(getpw substrate_owner)"
SUB_RW_PW="$(getpw substrate_readwrite)"

log "Chay setup.sql chinh thuc cua kagent (schema kagent)"
SQL1="$(fetch_sql "$KAGENT_SQL_FILE" "$KAGENT_SQL_URL" "$TMP_DIR/kagent-setup.sql")"
run_sql "$SQL1" \
  kagent_schema=kagent \
  kagent_owner_role=kagent_owner kagent_owner_user=kagent_owner_user "kagent_owner_password=$KAGENT_OWNER_PW" \
  kagent_readwrite_role=kagent_readwrite kagent_readwrite_user=kagent_readwrite_user "kagent_readwrite_password=$KAGENT_RW_PW" ||
  die "setup.sql cua kagent bi loi (xem thong bao o tren)"

log "Chay setup.sql chinh thuc cua Agent Substrate (schema substrate)"
SQL2="$(fetch_sql "$SUBSTRATE_SQL_FILE" "$SUBSTRATE_SQL_URL" "$TMP_DIR/substrate-setup.sql")"
run_sql "$SQL2" \
  substrate_schema=substrate \
  substrate_owner_role=substrate_owner substrate_owner_user=substrate_owner_user "substrate_owner_password=$SUB_OWNER_PW" \
  substrate_readwrite_role=substrate_readwrite substrate_readwrite_user=substrate_readwrite_user "substrate_readwrite_password=$SUB_RW_PW" ||
  die "setup.sql cua substrate bi loi (xem thong bao o tren)"

# Memory dai han can pgvector trong schema config.database.vectorSchema (mac dinh `extensions`), va ca hai
# role kagent can USAGE tren schema do. Migration cua kagent KHONG tu tao extension.
# SQL nguyen van theo tai lieu: agents/agent-memory#before-you-begin
VECTOR_ENABLED="false"
if [[ "$ENABLE_MEMORY" == "true" ]]; then
  log "Tao extension pgvector cho memory dai han (schema extensions)"
  if printf '%s\n' \
    'CREATE SCHEMA IF NOT EXISTS extensions;' \
    'CREATE EXTENSION IF NOT EXISTS vector SCHEMA extensions;' \
    'GRANT USAGE ON SCHEMA extensions TO kagent_owner, kagent_readwrite;' |
    kubectl -n "$NS" exec -i kagent-postgres-0 -- \
      psql -U "$PG_ADMIN_USER" -d "$PG_DB" --no-psqlrc -v ON_ERROR_STOP=1 --single-transaction -q -f -; then
    VECTOR_ENABLED="true"
  else
    echo "  Canh bao: khong tao duoc extension vector (PG_IMAGE=$PG_IMAGE co pgvector khong?)."
    echo "  -> cai tiep voi config.database.vectorEnabled=false; memory dai han se khong dung duoc."
  fi
fi

log "Tao Secret ket noi database (kagent va substrate)"
conn() { echo "postgresql://$1:$2@${PG_HOST}:5432/${PG_DB}?sslmode=disable"; }
apply_secret "$NS" kagent-postgres-owner ownerConnectionString "$(conn kagent_owner_user "$KAGENT_OWNER_PW")"
apply_secret "$NS" kagent-postgres-readwrite readWriteConnectionString "$(conn kagent_readwrite_user "$KAGENT_RW_PW")"
apply_secret "$ATE_NS" substrate-postgres-owner ownerConnectionString "$(conn substrate_owner_user "$SUB_OWNER_PW")"
apply_secret "$ATE_NS" substrate-postgres-readwrite readWriteConnectionString "$(conn substrate_readwrite_user "$SUB_RW_PW")"

# ---------- 6. Agent Substrate voi rustfs local (tai lieu 3d) ----------
# atelet la agent chay tren node, can hostPath (/dev, kubelet plugins...). Cluster co PodSecurity
# mac dinh "baseline" (vd Talos) se CHAN no. Tai lieu kagent khong de cap -> noi long RIENG ate-system.
if [[ "$ATE_PSA_PRIVILEGED" == "true" ]]; then
  log "Noi long PodSecurity cho namespace $ATE_NS (enforce=privileged) de atelet dung duoc hostPath"
  kubectl label namespace "$ATE_NS" \
    pod-security.kubernetes.io/enforce=privileged \
    pod-security.kubernetes.io/warn=privileged \
    pod-security.kubernetes.io/audit=privileged --overwrite >/dev/null
fi

log "Tao thong tin dang nhap object store (rustfs local, khong phai AWS)"
kubectl -n "$ATE_NS" create secret generic kagent-rustfs-credentials \
  --from-literal=AWS_ACCESS_KEY_ID=rustfsadmin \
  --from-literal=AWS_SECRET_ACCESS_KEY=rustfsadmin \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null

render_values substrate-atelet.yaml "$TMP_DIR/substrate-atelet-values.yaml" ATE_NS

log "Cai atelet (release phai ten dung 'substrate-atelet')"
helm upgrade --install substrate-atelet "$SUB_ATELET_CHART" --version "$SUBSTRATE_VERSION" \
  --namespace "$ATE_NS" --wait --timeout 10m -f "$TMP_DIR/substrate-atelet-values.yaml" ||
  {
    diag_ns "$ATE_NS"
    die "Cai substrate-atelet loi. Neu pod bi chan boi PodSecurity, xem: kubectl get ns $ATE_NS --show-labels"
  }
kubectl rollout status daemonset/atelet -n "$ATE_NS" --timeout=5m ||
  {
    diag_ns "$ATE_NS"
    die "DaemonSet atelet chua san sang"
  }

log "Cai Substrate control plane + data plane (release phai ten dung 'substrate')"
render_values substrate.yaml "$TMP_DIR/substrate-values.yaml" NS ATE_NS CLUSTER_DOMAIN
helm upgrade --install substrate "$SUB_CHART" --version "$SUBSTRATE_VERSION" \
  --namespace "$ATE_NS" --wait --timeout 10m -f "$TMP_DIR/substrate-values.yaml" || {
  diag_ns "$ATE_NS"
  die "Cai substrate loi"
}
if [[ "$AUTH_CHANGED" == "true" ]]; then
  log "Cau hinh xac thuc Substrate API vua doi -> restart ate-api-server"
  kubectl -n "$ATE_NS" rollout restart deploy/ate-api-server >/dev/null
  kubectl -n "$ATE_NS" rollout status deploy/ate-api-server --timeout="$TIMEOUT" || {
    diag_ns "$ATE_NS"
    die "ate-api-server chua san sang sau khi restart"
  }
fi
kubectl -n "$ATE_NS" get pods

# ---------- 7. kagent (tai lieu 3e) ----------
log "Tao Secret API key cho provider $PROVIDER"
if [[ "$PROVIDER" == "openAI" ]]; then
  KEY_SECRET=kagent-openai KEY_NAME=OPENAI_API_KEY
else
  KEY_SECRET=kagent-gemini KEY_NAME=GOOGLE_API_KEY
fi
# So sanh dang hash (khong in key) de biet key co doi khong khi chay lai setup
key_sum() { kubectl -n "$NS" get secret "$KEY_SECRET" -o "jsonpath={.data.$KEY_NAME}" 2>/dev/null | cksum; }
OLD_KEY_SUM="$(kubectl -n "$NS" get secret "$KEY_SECRET" >/dev/null 2>&1 && key_sum || true)"
apply_secret "$NS" "$KEY_SECRET" "$KEY_NAME" "$API_KEY"
KEY_ROTATED="false"
[[ -n "$OLD_KEY_SUM" && "$OLD_KEY_SUM" != "$(key_sum)" ]] && KEY_ROTATED="true"

# Sandbox can guest image pin digest DUNG release (chart khong co mac dinh; controller khong tu giai tag).
# Trang docs co the con ghim digest cua ban cu -> tu tra digest cua tag $KAGENT_VERSION tren ghcr.io.
log "Xac dinh guest image cho Sandbox"
if [[ -z "$SANDBOX_GUEST_IMAGE" ]]; then
  GUEST_DIGEST="$(ghcr_digest "$SANDBOX_GUEST_REPO" "$KAGENT_VERSION")"
  if [[ "$GUEST_DIGEST" == sha256:* ]]; then
    SANDBOX_GUEST_IMAGE="ghcr.io/${SANDBOX_GUEST_REPO}@${GUEST_DIGEST}"
  else
    echo "  Canh bao: khong tra duoc digest cua ghcr.io/${SANDBOX_GUEST_REPO}:${KAGENT_VERSION}."
    echo "  -> Sandbox se khong dung duoc. Dat SANDBOX_GUEST_IMAGE=ghcr.io/${SANDBOX_GUEST_REPO}@sha256:... roi chay lai."
  fi
elif [[ "$SANDBOX_GUEST_IMAGE" != *@sha256:* ]]; then
  echo "  Canh bao: SANDBOX_GUEST_IMAGE khong pin digest (@sha256:...) - controller khong giai tag, Sandbox se loi."
fi
echo "  guestImage: ${SANDBOX_GUEST_IMAGE:-(trong)}"

CONTROLLER_EXISTED="false"
kubectl -n "$NS" get deploy kagent-controller >/dev/null 2>&1 && CONTROLLER_EXISTED="true"

log "Cai kagent $KAGENT_VERSION (values: scripts/values/kagent.yaml)"
echo "  provider: $PROVIDER | harnesses: bat | memory (vectorEnabled): $VECTOR_ENABLED | grpcReflection: bat"
render_values kagent.yaml "$TMP_DIR/kagent-values.yaml" \
  SUBSTRATE_VERSION PROVIDER GEMINI_MODEL VECTOR_ENABLED SANDBOX_GUEST_IMAGE
helm upgrade --install kagent "$KAGENT_CHART" --version "$KAGENT_VERSION" \
  --namespace "$NS" --timeout 12m -f "$TMP_DIR/kagent-values.yaml" || {
  diag_ns "$NS"
  die "Cai kagent loi"
}

# Controller chi doc Secret (connection string DB...) luc khoi dong -> restart khi chay lai setup tren he
# da cai. Cai moi thi khong restart (tranh 2 pod controller chay cung luc tren node nho).
if [[ "$CONTROLLER_EXISTED" == "true" ]]; then
  kubectl -n "$NS" rollout restart deploy/kagent-controller >/dev/null 2>&1 || true
fi
# Tai lieu (operations/operational-considerations#rotate-the-model-provider-api-key): doi API key thi
# restart egress gateway, neu khong Session dang chay van gui key cu.
if [[ "$KEY_ROTATED" == "true" ]]; then
  log "API key vua doi -> restart egress gateway (atenet-egress)"
  kubectl -n "$ATE_NS" rollout restart deployment/atenet-egress >/dev/null
  kubectl -n "$ATE_NS" rollout status deployment/atenet-egress --timeout="$TIMEOUT" ||
    echo "  Canh bao: atenet-egress chua san sang sau restart"
fi
log "Cho controller san sang (toi da $TIMEOUT)"
kubectl -n "$NS" rollout status deployment/kagent-controller --timeout="$TIMEOUT" ||
  {
    diag_ns "$NS"
    die "Controller chua san sang. Xem: kubectl -n $NS logs -l app.kubernetes.io/component=controller"
  }

# ModelConfig mac dinh (default-model-config) do chart tao tu providers.default -> khong can tao tay nua.

# ---------- 8. kagent CLI ----------
if [[ "$INSTALL_CLI" == "true" ]]; then
  CUR_CLI_VER="$("$HOME/bin/kagent" version --client 2>/dev/null | jq -r '.kagent_version // empty' 2>/dev/null || true)"
  if [[ "$CUR_CLI_VER" == "$KAGENT_VERSION" ]]; then
    log "kagent CLI v${KAGENT_VERSION} da co trong \$HOME/bin - khong tai lai"
  else
    log "Cai kagent CLI v${KAGENT_VERSION} bang get-kagent cua dung tag (vao \$HOME/bin)"
    if download "$GET_KAGENT_URL" "$TMP_DIR/get-kagent"; then
      bash "$TMP_DIR/get-kagent" --no-sudo --version "v${KAGENT_VERSION}" ||
        echo "  (cai CLI loi, bo qua - cai lai sau bang INSTALL_CLI=true)"
    else
      echo "  (khong tai duoc $GET_KAGENT_URL, bo qua CLI)"
    fi
  fi
  log "Cai kubectl-ate v${SUBSTRATE_VERSION} (da kiem tra sha256) vao \$HOME/bin"
  mkdir -p "$HOME/bin"
  install -m 0755 "$TMP_DIR/bin/kubectl-ate" "$HOME/bin/kubectl-ate" &&
    echo "  kubectl-ate installed into $HOME/bin/kubectl-ate (dung: kubectl ate ...)"
  [[ ":$PATH:" == *":$HOME/bin:"* ]] || echo "  Luu y: \$HOME/bin chua nam trong PATH -> them vao ~/.zshrc hoac ~/.bashrc"
fi

log "Kiem tra (tai lieu muc 4)"
kubectl get pods -n "$NS"
kubectl get pods -n "$ATE_NS"
kubectl get workerpools -n "$NS" 2>/dev/null || echo "  (chua co workerpools, thu lai sau vai phut)"
kubectl get harnesses.api.kagent.dev,modelconfigs.api.kagent.dev -n "$NS" 2>/dev/null || true
cat <<MSG

Ky vong: moi pod Running (rustfs-bucket-init la Completed); WorkerPool kagent-default co 1 replica ready;
co Harness kagent-default / codex-default / claude-default; ModelConfig default-model-config dung $PROVIDER.
$([[ "$PROVIDER" == "gemini" ]] && echo "Luu y: Gemini chi chay tren harness kagent (va byo) - Agent dung codex-default/claude-default
voi ModelConfig Gemini se bao Compatible=False.")

Mo giao dien:
  kubectl -n $NS port-forward svc/kagent-ui 8082:8080   ->  http://localhost:8082

Kiem tra: ./scripts/kagent-verify.sh
Xoa het:  ./scripts/kagent-cleanup.sh
MSG
