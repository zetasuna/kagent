#!/usr/bin/env bash
# kagent-cleanup.sh - Xoa kagent 1.0 + Agent Substrate (rustfs local) + Postgres test.
# Di cung kagent-setup.sh (ban bam tai lieu kagent 1.0).
#
# Cach dung:
#   ./scripts/kagent-cleanup.sh        # hien danh sach, hoi xac nhan truoc khi xoa
#   ./scripts/kagent-cleanup.sh -y     # xoa luon, khong hoi
#
# Bien tuy chon:
#   NS=kagent                  namespace cua kagent
#   KEEP_SUBSTRATE=true        giu lai Agent Substrate (ate-system, podcert, CRD cua no)
#   KEEP_NAMESPACE=true        giu lai namespace kagent (chi xoa tai nguyen ben trong)
#   KEEP_CRDS=true             giu lai CRD cua kagent
#   REMOVE_CLI=true            xoa them kagent CLI va $HOME/bin/kubectl-ate (cai boi INSTALL_CLI=true)
#   PURGE_NODE_DATA=true       xoa them /var/lib/ate tren moi node (hostPath cua atelet: cache image/asset gVisor,
#                              snapshot cuc bo; vai tram MB/node; helm KHONG xoa). Chay pod privileged tam tren tung
#                              node trong namespace tam. Mac dinh false: giu cache de lan cai sau nhanh hon.
#   CHECK_IMAGE=busybox:1.36   image cua pod tam (PURGE_NODE_DATA)
#
# Luu y: xoa Substrate se mat snapshot trong rustfs (nam trong ate-system).
# Chart substrate 1.0.0 (ban di cap kagent 1.0.1): `helm uninstall substrate` XOA luon PVC rustfs-data; tu chart 1.0.1
# thi GIU LAI (helm.sh/resource-policy: keep). Ca hai truong hop script deu xoa namespace ate-system ngay sau do.

set -uo pipefail

NS="${NS:-kagent}"
ATE_NS="ate-system"
PODCERT_NS="podcertificate-controller-system"
KEEP_SUBSTRATE="${KEEP_SUBSTRATE:-false}"
KEEP_NAMESPACE="${KEEP_NAMESPACE:-false}"
KEEP_CRDS="${KEEP_CRDS:-false}"
REMOVE_CLI="${REMOVE_CLI:-false}"
PURGE_NODE_DATA="${PURGE_NODE_DATA:-false}"
CHECK_IMAGE="${CHECK_IMAGE:-busybox:1.36}"
ASSUME_YES="false"
[[ "${1:-}" == "-y" || "${1:-}" == "--yes" ]] && ASSUME_YES="true"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
indent() { sed 's/^/      /'; }

# Go finalizer cua moi CR thuoc mot CRD (dung khi controller xu ly finalizer da bi go truoc)
strip_finalizers() { # ten-crd (vd workerpools.ate.dev)
  local crd="$1" ns name
  kubectl get "$crd" -A --no-headers -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name 2>/dev/null |
    while read -r ns name; do
      [[ -z "$name" ]] && continue
      if [[ "$ns" == "<none>" ]]; then
        kubectl patch "$crd" "$name" --type merge -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1
      else
        kubectl patch "$crd" "$name" -n "$ns" --type merge -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1
      fi
    done
}

# Xoa CRD khong dung doi vo han: neu ket thi go finalizer cua CR con lai (toi da ~30s doi)
delete_crd() { # customresourcedefinition.apiextensions.k8s.io/<ten>
  local crd="${1##*/}"
  kubectl delete "$1" --ignore-not-found --wait=false >/dev/null 2>&1
  for _ in {1..15}; do
    kubectl get crd "$crd" >/dev/null 2>&1 || {
      echo "  da xoa CRD $crd"
      return 0
    }
    sleep 2
  done
  echo "  CRD $crd ket (con CR co finalizer) -> go finalizer cua CR con lai"
  strip_finalizers "$crd"
  sleep 3
  if kubectl get crd "$crd" >/dev/null 2>&1; then
    kubectl patch crd "$crd" --type merge -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1
  fi
  kubectl get crd "$crd" >/dev/null 2>&1 && echo "  CANH BAO: CRD $crd van con, kiem tra thu cong" || echo "  da xoa CRD $crd"
}

for bin in kubectl helm; do
  command -v "$bin" >/dev/null 2>&1 || {
    echo "Thieu lenh: $bin" >&2
    exit 1
  }
done
kubectl cluster-info >/dev/null 2>&1 || {
  echo "Khong ket noi duoc cluster" >&2
  exit 1
}

# --- Thu thap tai nguyen se xoa ---
KAGENT_CRDS="$(kubectl get crd -o name 2>/dev/null | grep -i kagent || true)"
KAGENT_CROLES="$(kubectl get clusterrole,clusterrolebinding -o name 2>/dev/null | grep -i kagent || true)"
# CRD Substrate: group dang *.ate.dev hoac ten chua "substrate"
SUB_CRDS="$(kubectl get crd -o name 2>/dev/null | grep -i -E '\.ate\.dev|substrate' || true)"
# ClusterRole Substrate: ten bat dau bang ate-/atelet/atenet/substrate/podcert (sau dau "/")
SUB_CROLES="$(kubectl get clusterrole,clusterrolebinding -o name 2>/dev/null | grep -i -E '/(ate-|atelet|atenet|substrate|podcert)' || true)"
# ClusterTrustBundle do podcert controller tao cho cac signer cua Substrate (*.ate.dev/...). Khong co
# ownerReference nen xoa namespace KHONG don duoc; de lai thi lan cai sau co the tin nham CA cu.
# Chi chon theo signerName thuoc ate.dev - khong dung toi bundle he thong (kubernetes.io/...).
list_sub_ctbs() {
  kubectl get clustertrustbundles -o json 2>/dev/null |
    jq -r '.items[] | select((.spec.signerName // "") | test("(^|\\.)ate\\.dev/")) | "clustertrustbundle/" + .metadata.name' 2>/dev/null || true
}
SUB_CTBS="$(list_sub_ctbs)"
# Namespace podcert chi xoa neu do kagent-setup.sh tao (co nhan kagent-setup/managed=true)
PODCERT_MANAGED="$(kubectl get ns "$PODCERT_NS" -l kagent-setup/managed=true -o name 2>/dev/null || true)"
PODCERT_EXISTS="$(kubectl get ns "$PODCERT_NS" -o name 2>/dev/null || true)"
# Namespace tao truoc khi co nhan (hoac tao tay theo tai lieu) van coi la cua Substrate neu trong do
# co Helm release substrate-podcert. Ep xoa bat ke: FORCE_PODCERT_NS=true
if [[ -z "$PODCERT_MANAGED" && -n "$PODCERT_EXISTS" ]]; then
  if helm status substrate-podcert -n "$PODCERT_NS" >/dev/null 2>&1 || [[ "${FORCE_PODCERT_NS:-false}" == "true" ]]; then
    PODCERT_MANAGED="$PODCERT_EXISTS"
  fi
fi

echo "Se xoa:"
echo "  - Helm release: kagent, kagent-crds (namespace $NS)"
echo "  - Postgres test: statefulset/service/pvc/secret trong namespace $NS"
[[ "$KEEP_NAMESPACE" == "true" ]] && echo "  - (giu lai namespace $NS)" || echo "  - Namespace: $NS (xoa het du lieu ben trong)"
if [[ "$KEEP_CRDS" == "true" ]]; then
  echo "  - (giu lai CRD kagent)"
else
  echo "  - CRD kagent:"
  echo "${KAGENT_CRDS:-(khong co)}" | indent
fi
echo "  - ClusterRole/Binding kagent:"
echo "${KAGENT_CROLES:-(khong co)}" | indent

if [[ "$KEEP_SUBSTRATE" == "true" ]]; then
  echo "  - (giu lai Agent Substrate)"
else
  echo "  - Helm release: substrate, substrate-atelet, substrate-crds (namespace $ATE_NS), substrate-podcert (namespace $PODCERT_NS)"
  echo "  - Namespace: $ATE_NS (gom rustfs, PVC rustfs-data va snapshot)"
  if [[ -n "$PODCERT_MANAGED" ]]; then
    echo "  - Namespace: $PODCERT_NS (do kagent-setup.sh tao)"
  elif [[ -n "$PODCERT_EXISTS" ]]; then
    echo "  - (giu lai namespace $PODCERT_NS vi khong phai do kagent-setup.sh tao)"
  fi
  echo "  - CRD Substrate:"
  echo "${SUB_CRDS:-(khong co)}" | indent
  echo "  - ClusterRole/Binding Substrate:"
  echo "${SUB_CROLES:-(khong co)}" | indent
  echo "  - ClusterTrustBundle cua signer *.ate.dev:"
  echo "${SUB_CTBS:-(khong co)}" | indent
fi

if [[ "$ASSUME_YES" != "true" ]]; then
  read -r -p $'\nTiep tuc? Du lieu Postgres va Substrate se mat. [y/N] ' ans
  [[ "$ans" =~ ^[Yy]$ ]] || {
    echo "Da huy."
    exit 0
  }
fi

# --- 1. Go kagent truoc (kagent phu thuoc Substrate) ---
log "Go Helm release kagent"
helm uninstall kagent -n "$NS" 2>/dev/null || echo "  (khong co release kagent)"
helm uninstall kagent-crds -n "$NS" 2>/dev/null || echo "  (khong co release kagent-crds)"

log "Xoa Postgres test va Secret"
kubectl -n "$NS" delete statefulset kagent-postgres --ignore-not-found
kubectl -n "$NS" delete service kagent-postgres --ignore-not-found
kubectl -n "$NS" delete pvc -l app=kagent-postgres --ignore-not-found
kubectl -n "$NS" delete pvc data-kagent-postgres-0 --ignore-not-found
kubectl -n "$NS" delete secret pg-admin kagent-pg-passwords kagent-postgres-owner kagent-postgres-readwrite \
  kagent-openai kagent-gemini --ignore-not-found

# CRD kagent xoa khi Substrate van con chay de finalizer (neu co) duoc xu ly
if [[ "$KEEP_CRDS" != "true" && -n "$KAGENT_CRDS" ]]; then
  log "Xoa CRD kagent"
  echo "$KAGENT_CRDS" | while read -r crd; do delete_crd "$crd"; done
fi

if [[ "$KEEP_NAMESPACE" != "true" ]]; then
  log "Xoa namespace $NS"
  kubectl delete namespace "$NS" --ignore-not-found --timeout=120s ||
    echo "  Namespace co the dang Terminating, kiem tra lai sau bang: kubectl get ns"
fi

# --- 2. Go Agent Substrate (theo thu tu nguoc voi luc cai) ---
if [[ "$KEEP_SUBSTRATE" != "true" ]]; then
  # Xoa CR cua Substrate (WorkerPool, ActorTemplate...) KHI controller con chay de finalizer duoc xu ly sach
  if [[ -n "$SUB_CRDS" ]]; then
    log "Xoa CR cua Substrate khi controller con chay (toi da 60s moi loai)"
    echo "$SUB_CRDS" | while read -r crd; do
      kubectl delete "${crd##*/}" --all -A --ignore-not-found --timeout=60s >/dev/null 2>&1 || true
    done
  fi

  log "Go Helm release Substrate"
  helm uninstall substrate -n "$ATE_NS" 2>/dev/null || echo "  (khong co release substrate)"
  helm uninstall substrate-atelet -n "$ATE_NS" 2>/dev/null || echo "  (khong co release substrate-atelet)"
  helm uninstall substrate-podcert -n "$PODCERT_NS" 2>/dev/null || echo "  (khong co release substrate-podcert)"
  helm uninstall substrate-crds -n "$ATE_NS" 2>/dev/null || echo "  (khong co release substrate-crds)"

  log "Xoa namespace $ATE_NS"
  kubectl delete namespace "$ATE_NS" --ignore-not-found --timeout=180s ||
    echo "  Namespace $ATE_NS co the dang Terminating (finalizer?), kiem tra: kubectl get all,pvc -n $ATE_NS"

  if [[ -n "$PODCERT_MANAGED" ]]; then
    log "Xoa namespace $PODCERT_NS"
    kubectl delete namespace "$PODCERT_NS" --ignore-not-found --timeout=120s ||
      echo "  Namespace $PODCERT_NS co the dang Terminating, kiem tra lai sau"
  fi

  if [[ -n "$SUB_CRDS" ]]; then
    log "Xoa CRD Substrate"
    echo "$SUB_CRDS" | while read -r crd; do delete_crd "$crd"; done
  fi

  if [[ -n "$SUB_CROLES" ]]; then
    log "Xoa ClusterRole/Binding Substrate con sot"
    echo "$SUB_CROLES" | while read -r r; do kubectl delete "$r" --ignore-not-found; done
  fi

  # Xoa SAU khi podcert controller da go (neu khong no se tao lai). Lay lai danh sach luc nay.
  SUB_CTBS="$(list_sub_ctbs)"
  if [[ -n "$SUB_CTBS" ]]; then
    log "Xoa ClusterTrustBundle cua signer *.ate.dev"
    echo "$SUB_CTBS" | while read -r r; do kubectl delete "$r" --ignore-not-found; done
  fi

  # Du lieu hostPath cua atelet tren node (sau khi atelet da go). Chi mount dung /var/lib/ate.
  if [[ "$PURGE_NODE_DATA" == "true" ]]; then
    log "Xoa /var/lib/ate tren cac node (PURGE_NODE_DATA=true)"
    PURGE_NS="kagent-purge-$RANDOM"
    kubectl create namespace "$PURGE_NS" >/dev/null &&
      kubectl label namespace "$PURGE_NS" pod-security.kubernetes.io/enforce=privileged \
        pod-security.kubernetes.io/warn=privileged --overwrite >/dev/null
    for node in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
      out="$(kubectl -n "$PURGE_NS" run "purge-$RANDOM" --rm -i --restart=Never --quiet --image="$CHECK_IMAGE" \
        --overrides="{\"apiVersion\":\"v1\",\"spec\":{\"nodeName\":\"$node\",\"tolerations\":[{\"operator\":\"Exists\"}],
          \"containers\":[{\"name\":\"purge\",\"image\":\"$CHECK_IMAGE\",
            \"command\":[\"sh\",\"-c\",\"du -sh /target 2>/dev/null | cut -f1; find /target -mindepth 1 -maxdepth 1 -exec rm -rf {} +; echo xong\"],
            \"securityContext\":{\"privileged\":true},
            \"volumeMounts\":[{\"name\":\"ate\",\"mountPath\":\"/target\"}]}],
          \"volumes\":[{\"name\":\"ate\",\"hostPath\":{\"path\":\"/var/lib/ate\",\"type\":\"Directory\"}}]}}" \
        2>/dev/null | tr '\n' ' ')"
      if [[ "$out" == *xong* ]]; then
        echo "  $node: da xoa (${out%% *})"
      else
        echo "  $node: bo qua (khong co /var/lib/ate hoac pod tam loi)"
      fi
    done
    kubectl delete namespace "$PURGE_NS" --ignore-not-found --wait=false >/dev/null
  fi
fi

if [[ -n "$KAGENT_CROLES" ]]; then
  log "Xoa ClusterRole/Binding kagent con sot"
  echo "$KAGENT_CROLES" | while read -r r; do kubectl delete "$r" --ignore-not-found; done
fi

if [[ "$REMOVE_CLI" == "true" ]]; then
  log "Xoa kagent CLI"
  CLI_PATH="$(command -v kagent 2>/dev/null || true)"
  if [[ -n "$CLI_PATH" ]]; then
    echo "  Xoa $CLI_PATH"
    rm -f "$CLI_PATH" 2>/dev/null || sudo rm -f "$CLI_PATH" || echo "  Khong xoa duoc, hay xoa thu cong: $CLI_PATH"
  else
    echo "  (khong thay kagent CLI trong PATH)"
  fi
  # kubectl-ate do kagent-setup.sh cai vao $HOME/bin (chi xoa ban o day, khong dung toi ban cai noi khac)
  if [[ -f "$HOME/bin/kubectl-ate" ]]; then
    echo "  Xoa $HOME/bin/kubectl-ate"
    rm -f "$HOME/bin/kubectl-ate"
  fi
fi

# --- 3. Kiem tra con sot ---
log "Kiem tra con sot"
helm list -A 2>/dev/null | grep -i -E 'kagent|substrate' || echo "  helm: sach"
kubectl get ns 2>/dev/null | grep -i -E "^($NS|$ATE_NS|$PODCERT_NS) " || echo "  namespace: sach"
kubectl get crd 2>/dev/null | grep -i -E 'kagent|\.ate\.dev|substrate' || echo "  crd: sach"
kubectl get pv 2>/dev/null | grep -i -E "kagent|$ATE_NS" || echo "  pv: sach"
if [[ "$KEEP_SUBSTRATE" != "true" ]]; then
  CTB="$(list_sub_ctbs)"
  if [[ -n "$CTB" ]]; then
    echo "  ClusterTrustBundle *.ate.dev con sot:"
    echo "$CTB" | indent
  else
    echo "  clustertrustbundle (*.ate.dev): sach"
  fi
  [[ "$PURGE_NODE_DATA" == "true" ]] ||
    echo "  Luu y: cache cua atelet van o /var/lib/ate tren node (hostPath); xoa han: PURGE_NODE_DATA=true $0 -y"
fi
if [[ -n "$PODCERT_EXISTS" && -z "$PODCERT_MANAGED" ]]; then
  echo
  echo "Luu y: namespace $PODCERT_NS con ton tai (khong do kagent-setup.sh tao nen khong tu xoa)."
fi
echo
echo "Xong."
