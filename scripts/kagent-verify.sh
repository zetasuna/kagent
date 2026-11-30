#!/usr/bin/env bash
# kagent-verify.sh - Kiem tra kagent 1.0.x + Agent Substrate sau khi cai bang kagent-setup.sh HOAC `kagent install` (CLI).
#   Tu nhan kieu cai (INSTALL_MODE=auto): co Deployment kagent-postgresql (dev DB cua CLI) ma khong co StatefulSet
#   kagent-postgres (Postgres cua script) -> cli. Ban cai CLI: khong pgvector, khong guestImage (chi INFO), DB dang nhap bang
#   Pod Certificate (khong thu mat khau), nhan PodSecurity do nguoi dung tu gan (chi INFO).
#
# Cach dung:
#   ./scripts/kagent-verify.sh                  # cho toi da 180s cho pod on dinh, roi kiem tra
#   WAIT_SECONDS=0 ./scripts/kagent-verify.sh   # khong cho, kiem tra ngay
#   NO_HTTP=true ./scripts/kagent-verify.sh     # bo qua thu UI qua port-forward
#
# Ma thoat: 0 = khong co FAIL (co the co WARN) | 1 = co FAIL | 2 = thieu cong cu/khong ket noi cluster.
# Script CHI DOC, khong thay doi cluster. [INFO] = thong tin (vd cau hinh chua cung hoa), khong tinh la loi.
#
# Nguyen tac: loi tam thoi luc khoi dong (event/log cu cua pod da khoe lai) KHONG bi tinh la loi.
#
# Bien tuy chon (nen trung voi luc chay kagent-setup.sh):
#   NS=kagent  PG_ADMIN_USER=kagent  PG_DB=kagent
#   KAGENT_VERSION=1.0.1  SUBSTRATE_VERSION=1.0.1   phien ban chart mong doi (khac -> WARN)
#   PROVIDER=                    openAI | gemini: provider mong doi cua default-model-config (rong = khong so)
#   INSTALL_MODE=auto            auto | script | cli
#   EXPECT_MEMORY=               true/false: kiem tra pgvector + config.database.vectorEnabled (mac dinh: true voi script, false voi cli)
#   EXPECT_SANDBOX=              true/false: kiem tra config.sandboxes.guestImage (mac dinh: true voi script, false voi cli)
#   EXPECT_HARNESSES=true        kiem tra Harness kagent-default / codex-default / claude-default
#   EXPECT_PSA_PRIVILEGED=       true/false: thieu nhan privileged la FAIL (mac dinh: true voi script, false voi cli -> INFO)
#   WAIT_SECONDS=180             thoi gian cho toi da cho pod san sang truoc khi kiem tra
#   EVENT_WINDOW=900             chi xet Warning event trong N giay gan nhat
#   UI_PORT=18082  NO_HTTP=false
#   SMOKE=false                  true = them buoc thu THAT end-to-end (muc 17): tao AgentTemplate + Agent tam
#                                `verify-smoke` (Harness kagent-default + default-model-config), tao Session, hoi
#                                2 luot qua kagent CLI, roi xoa sach. Ton vai token cua model; buoc nay KHONG chi doc.
#   SMOKE_TIMEOUT=300            giay cho Agent Ready / cho moi luot tra loi
#   SMOKE_PORT=18083             cong local de port-forward toi kagent-controller

set -uo pipefail

NS="${NS:-kagent}"
ATE_NS="ate-system"
PODCERT_NS="podcertificate-controller-system"
PG_ADMIN_USER="${PG_ADMIN_USER:-kagent}"
PG_DB="${PG_DB:-kagent}"
EXPECT_PSA_PRIVILEGED="${EXPECT_PSA_PRIVILEGED:-}"
INSTALL_MODE="${INSTALL_MODE:-auto}"
KAGENT_VERSION="${KAGENT_VERSION:-1.0.1}"
SUBSTRATE_VERSION="${SUBSTRATE_VERSION:-1.0.0}"
PROVIDER="${PROVIDER:-}"
EXPECT_MEMORY="${EXPECT_MEMORY:-}"
EXPECT_SANDBOX="${EXPECT_SANDBOX:-}"
EXPECT_HARNESSES="${EXPECT_HARNESSES:-true}"
WAIT_SECONDS="${WAIT_SECONDS:-180}"
EVENT_WINDOW="${EVENT_WINDOW:-900}"
UI_PORT="${UI_PORT:-18082}"
NO_HTTP="${NO_HTTP:-false}"
SMOKE="${SMOKE:-false}"
SMOKE_TIMEOUT="${SMOKE_TIMEOUT:-300}"
SMOKE_PORT="${SMOKE_PORT:-18083}"
SMOKE_PF_PID=""
SMOKE_CREATED="false"

PASS=0
WARN=0
FAIL=0
FAIL_MSGS=()
PF_PID=""
TMP_DIR="$(mktemp -d)"

ok() {
  printf '  \033[32m[OK]\033[0m   %s\n' "$*"
  PASS=$((PASS + 1))
}
wn() {
  printf '  \033[33m[WARN]\033[0m %s\n' "$*"
  WARN=$((WARN + 1))
}
ko() {
  printf '  \033[31m[FAIL]\033[0m %s\n' "$*"
  FAIL=$((FAIL + 1))
  FAIL_MSGS+=("$*")
}
inf() { printf '  \033[36m[INFO]\033[0m %s\n' "$*"; }
sec() { printf '\n\033[1;34m== %s\033[0m\n' "$*"; }
cleanup() {
  [[ -n "$PF_PID" ]] && kill "$PF_PID" >/dev/null 2>&1
  [[ -n "$SMOKE_PF_PID" ]] && kill "$SMOKE_PF_PID" >/dev/null 2>&1
  # Dung giua chung (Ctrl-C, loi) van xoa tai nguyen smoke test
  [[ "$SMOKE_CREATED" == "true" ]] && smoke_delete
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

# ---------- 0. Dieu kien ----------
for bin in kubectl helm jq; do
  command -v "$bin" >/dev/null 2>&1 || {
    echo "Thieu lenh: $bin" >&2
    exit 2
  }
done
kubectl cluster-info >/dev/null 2>&1 || {
  echo "Khong ket noi duoc cluster (kiem tra kubeconfig)" >&2
  exit 2
}

# Kieu cai dat: script (kagent-setup.sh, Postgres StatefulSet) hay cli (kagent install, dev DB Deployment)
if [[ "$INSTALL_MODE" == "auto" ]]; then
  if kubectl -n "$NS" get deploy kagent-postgresql >/dev/null 2>&1 && ! kubectl -n "$NS" get statefulset kagent-postgres >/dev/null 2>&1; then
    INSTALL_MODE="cli"
  else
    INSTALL_MODE="script"
  fi
fi
def_cli_false() { [[ "$INSTALL_MODE" == "cli" ]] && echo false || echo true; }
EXPECT_MEMORY="${EXPECT_MEMORY:-$(def_cli_false)}"
EXPECT_SANDBOX="${EXPECT_SANDBOX:-$(def_cli_false)}"
EXPECT_PSA_PRIVILEGED="${EXPECT_PSA_PRIVILEGED:-$(def_cli_false)}"
if [[ "$INSTALL_MODE" == "cli" ]]; then
  PG_POD="$(kubectl -n "$NS" get pods -o name 2>/dev/null | grep -m1 kagent-postgresql | sed 's#^pod/##')"
  PG_EXEC=(kubectl -n "$NS" exec "$PG_POD" -c postgresql --)
  PG_USER="postgres"
else
  PG_POD="kagent-postgres-0"
  PG_EXEC=(kubectl -n "$NS" exec "$PG_POD" --)
  PG_USER="$PG_ADMIN_USER"
fi

# So pod chua san sang (khong tinh Succeeded) trong 3 namespace
pods_not_ready() {
  local n total=0 c
  for n in "$NS" "$ATE_NS" "$PODCERT_NS"; do
    c="$(kubectl get pods -n "$n" -o json 2>/dev/null | jq '[.items[]
        | select(.status.phase != "Succeeded")
        | select(((.status.phase == "Running")
                  and ([.status.containerStatuses[]? | select(.ready | not)] | length == 0)
                  and ([.status.containerStatuses[]?] | length > 0)) | not)] | length' 2>/dev/null)"
    total=$((total + ${c:-0}))
  done
  echo "$total"
}

if [[ "$WAIT_SECONDS" -gt 0 ]]; then
  printf 'Cho toi da %ss cho pod on dinh...' "$WAIT_SECONDS"
  waited=0
  while [[ "$waited" -lt "$WAIT_SECONDS" ]]; do
    [[ "$(pods_not_ready)" == "0" ]] && break
    sleep 5
    waited=$((waited + 5))
    printf '.'
  done
  echo " xong (${waited}s)"
fi

# ---------- 1. Cluster ----------
sec "1. Cluster"
SRV="$(kubectl version -o json 2>/dev/null | jq -r '.serverVersion.gitVersion // empty')"
[[ -n "$SRV" ]] && ok "Kubernetes server: $SRV" || wn "Khong doc duoc phien ban Kubernetes server"
CERT_APIS="$(kubectl api-resources --api-group=certificates.k8s.io -o name 2>/dev/null || true)"
if grep -q podcertificaterequests <<<"$CERT_APIS" && grep -q clustertrustbundles <<<"$CERT_APIS"; then
  ok "Co API PodCertificateRequest + ClusterTrustBundle (yeu cau cua Substrate)"
else
  ko "Thieu API PodCertificateRequest/ClusterTrustBundle (can Kubernetes 1.37+)"
fi
[[ -n "$(kubectl get sc -o name 2>/dev/null)" ]] && ok "Co StorageClass" || ko "Khong co StorageClass (Postgres/rustfs can PVC)"

# ---------- 2. Namespace va PodSecurity ----------
sec "2. Namespace va PodSecurity"
ns_label() { kubectl get ns "$1" -o json 2>/dev/null | jq -r --arg k "$2" '.metadata.labels[$k] // ""'; }
for n in "$NS" "$ATE_NS" "$PODCERT_NS"; do
  phase="$(kubectl get ns "$n" -o jsonpath='{.status.phase}' 2>/dev/null)"
  if [[ "$phase" == "Active" ]]; then
    ok "Namespace $n: Active"
  elif [[ -z "$phase" ]]; then
    ko "Namespace $n khong ton tai"
  else ko "Namespace $n dang $phase"; fi
done
[[ "$(ns_label "$NS" ate.dev/api-access)" == "true" ]] &&
  ok "Namespace $NS co nhan ate.dev/api-access=true" ||
  ko "Namespace $NS thieu nhan ate.dev/api-access=true (controller se loi 'dial ate-api ... deadline exceeded')"
inf "Kieu cai dat: $INSTALL_MODE (INSTALL_MODE=auto|script|cli)"
if [[ "$EXPECT_PSA_PRIVILEGED" != "true" ]]; then
  for n in "$NS" "$ATE_NS"; do
    inf "Namespace $n: PodSecurity enforce='$(ns_label "$n" pod-security.kubernetes.io/enforce)' (ban cai CLI: CLI khong tu gan; Talos can privileged)"
  done
else
  for n in "$NS" "$ATE_NS"; do
    e="$(ns_label "$n" pod-security.kubernetes.io/enforce)"
    [[ "$e" == "privileged" ]] &&
      ok "Namespace $n: PodSecurity enforce=privileged" ||
      ko "Namespace $n: PodSecurity enforce='${e:-(mac dinh cluster)}' - atelet/worker gVisor can privileged"
    w="$(ns_label "$n" pod-security.kubernetes.io/warn)"
    [[ "$w" == "privileged" ]] || wn "Namespace $n: warn='${w:-(mac dinh)}' (se con canh bao PodSecurity khi helm upgrade; chi la canh bao)"
  done
fi

# ---------- 3. Helm release ----------
sec "3. Helm release"
check_release() { # name namespace phien-ban-mong-doi
  local j st ver
  # Khong dung -a/--all: Helm 4 da bo (mac dinh liet ke moi trang thai); Helm 3 mac dinh co deployed + failed
  j="$(helm list -n "$2" -o json 2>/dev/null | jq -c --arg n "$1" '.[] | select(.name == $n)')"
  if [[ -z "$j" ]]; then
    ko "helm $1 ($2): khong ton tai"
    return
  fi
  st="$(jq -r '.status' <<<"$j")"
  ver="$(jq -r '.chart' <<<"$j" | sed "s/^$1-//")"
  if [[ "$st" != "deployed" ]]; then
    ko "helm $1 ($2): trang thai $st"
  elif [[ "$ver" != "$3" ]]; then
    wn "helm $1 ($2): deployed nhung chart $ver (mong doi $3)"
  else
    ok "helm $1 ($2): deployed, chart $ver"
  fi
}
check_release kagent-crds "$NS" "$KAGENT_VERSION"
check_release kagent "$NS" "$KAGENT_VERSION"
check_release substrate-crds "$ATE_NS" "$SUBSTRATE_VERSION"
check_release substrate-atelet "$ATE_NS" "$SUBSTRATE_VERSION"
check_release substrate "$ATE_NS" "$SUBSTRATE_VERSION"
check_release substrate-podcert "$PODCERT_NS" "$SUBSTRATE_VERSION"

# ---------- 4. CRD (ban 1.0.1: 8 CRD kagent + 3 CRD Substrate) ----------
sec "4. CRD"
for c in agents agenttemplates harnesses modelconfigs modelproviderconfigs remotemcpservers egresspolicies sandboxtemplates; do
  kubectl get crd "$c.api.kagent.dev" >/dev/null 2>&1 && ok "CRD $c.api.kagent.dev" || ko "Thieu CRD $c.api.kagent.dev"
done
for c in workerpools sandboxconfigs csidriverconfigs; do
  kubectl get crd "$c.ate.dev" >/dev/null 2>&1 && ok "CRD $c.ate.dev" || ko "Thieu CRD $c.ate.dev"
done

# ---------- 5. Secret / ConfigMap ----------
sec "5. Secret va ConfigMap"
need() { kubectl -n "$2" get "$1" "$3" >/dev/null 2>&1 && ok "$1 $2/$3" || ko "Thieu $1 $2/$3"; }
need secret "$NS" kagent-postgres-owner
need secret "$NS" kagent-postgres-readwrite
need secret "$ATE_NS" substrate-postgres-owner
need secret "$ATE_NS" substrate-postgres-readwrite
need secret "$ATE_NS" kagent-rustfs-credentials
need secret "$ATE_NS" actor-id-ca-certs
need secret "$ATE_NS" actor-id-jwt-pool
need secret "$ATE_NS" actor-id-ca-pool
need secret "$ATE_NS" egress-mitm-ca-pool
need configmap "$ATE_NS" ate-api-authentication
for p in service-dns-ca-pool postgres-ca-pool pod-identity-ca-pool; do need secret "$PODCERT_NS" "$p"; done
if kubectl -n "$NS" get secret kagent-openai >/dev/null 2>&1 || kubectl -n "$NS" get secret kagent-gemini >/dev/null 2>&1; then
  ok "Co Secret API key provider (kagent-openai hoac kagent-gemini)"
else
  ko "Thieu Secret API key provider (kagent-openai / kagent-gemini)"
fi

# ---------- 6. Deployment / DaemonSet ----------
sec "6. Deployment va DaemonSet"
check_deploy() { # ns name
  local j want ready
  j="$(kubectl -n "$1" get deploy "$2" -o json 2>/dev/null)"
  [[ -n "$j" ]] || {
    ko "Deployment $1/$2 khong ton tai"
    return
  }
  want="$(jq '.spec.replicas // 1' <<<"$j")"
  ready="$(jq '.status.readyReplicas // 0' <<<"$j")"
  if [[ "$want" -gt 0 && "$ready" -ge "$want" ]]; then
    ok "Deployment $1/$2: $ready/$want ready"
  else ko "Deployment $1/$2: $ready/$want ready"; fi
}
for d in kagent-controller kagent-ui kagent-tools; do check_deploy "$NS" "$d"; done
for d in ate-api-server ate-controller ate-idp-server atenet-router atenet-egress k8s-credential-provider rustfs; do
  check_deploy "$ATE_NS" "$d"
done
DS="$(kubectl -n "$ATE_NS" get ds atelet -o json 2>/dev/null)"
if [[ -z "$DS" ]]; then
  ko "DaemonSet $ATE_NS/atelet khong ton tai"
else
  want="$(jq '.status.desiredNumberScheduled // 0' <<<"$DS")"
  ready="$(jq '.status.numberReady // 0' <<<"$DS")"
  if [[ "$want" -gt 0 && "$ready" -ge "$want" ]]; then
    ok "DaemonSet atelet: $ready/$want ready"
  else ko "DaemonSet atelet: $ready/$want ready (kubectl -n $ATE_NS describe ds atelet)"; fi
fi

# ---------- 7. WorkerPool ----------
sec "7. WorkerPool kagent-default"
if kubectl -n "$NS" get workerpool kagent-default >/dev/null 2>&1; then
  ok "WorkerPool kagent-default ton tai"
  kubectl -n "$NS" get workerpool kagent-default 2>/dev/null | sed 's/^/        /'
  check_deploy "$NS" kagent-default # worker gVisor chay duoi dang Deployment cung ten
else
  ko "Khong co WorkerPool kagent-default (kubectl -n $NS get workerpools)"
fi

# ---------- 8. Pod ----------
sec "8. Pod"
check_pods() { # ns
  local ns="$1" name phase ready total restarts bad=0 n=0
  while IFS=$'\t' read -r name phase ready total restarts; do
    [[ -z "$name" ]] && continue
    n=$((n + 1))
    [[ "$phase" == "Succeeded" ]] && continue
    if [[ "$phase" == "Running" && "$total" -gt 0 && "$ready" == "$total" ]]; then
      [[ "$restarts" -gt 3 ]] && wn "Pod $ns/$name: $restarts lan restart"
      continue
    fi
    bad=$((bad + 1))
    ko "Pod $ns/$name: $phase, ready $ready/$total"
  done < <(kubectl get pods -n "$ns" -o json 2>/dev/null | jq -r '.items[] |
      [.metadata.name, .status.phase,
       ([.status.containerStatuses[]? | select(.ready)] | length),
       ([.status.containerStatuses[]?] | length),
       ([.status.containerStatuses[]?.restartCount] | add // 0)] | @tsv')
  if [[ "$n" -eq 0 ]]; then
    ko "Namespace $ns khong co pod nao"
  elif [[ "$bad" -eq 0 ]]; then ok "Namespace $ns: $n pod, tat ca san sang/hoan thanh"; fi
}
for n in "$NS" "$ATE_NS" "$PODCERT_NS"; do check_pods "$n"; done
JOB_OK="$(kubectl -n "$ATE_NS" get pods -o json 2>/dev/null | jq '[.items[]
    | select(.metadata.name | startswith("rustfs-bucket-init")) | select(.status.phase == "Succeeded")] | length')"
[[ "${JOB_OK:-0}" -ge 1 ]] && ok "rustfs-bucket-init: Completed (bucket snapshot da tao)" ||
  ko "rustfs-bucket-init chua Completed (bucket ate-snapshots co the chua co)"

# ---------- 9. Postgres ----------
sec "9. Postgres"
if [[ -n "$PG_POD" ]] && "${PG_EXEC[@]}" pg_isready -U "$PG_USER" -d "$PG_DB" >/dev/null 2>&1; then
  ok "pg_isready: san sang ($PG_POD)"
  psql_q() { "${PG_EXEC[@]}" psql -U "$PG_USER" -d "$PG_DB" --no-psqlrc -Atc "$1" 2>/dev/null; }
  R="$(psql_q "select count(*) from pg_roles where rolname in ('kagent_owner','kagent_readwrite','kagent_owner_user','kagent_readwrite_user','substrate_owner','substrate_readwrite','substrate_owner_user','substrate_readwrite_user')")"
  [[ "${R:-0}" == "8" ]] && ok "Du 8 role/user (kagent_*, substrate_*)" || ko "Chi co ${R:-0}/8 role/user (setup.sql chua chay du?)"
  S="$(psql_q "select count(*) from pg_namespace where nspname in ('kagent','substrate')")"
  [[ "${S:-0}" == "2" ]] && ok "Du 2 schema: kagent, substrate" || ko "Chi co ${S:-0}/2 schema"
  T1="$(psql_q "select count(*) from information_schema.tables where table_schema='kagent'")"
  [[ "${T1:-0}" -gt 0 ]] && ok "Schema kagent co ${T1} bang (migration da chay)" || ko "Schema kagent chua co bang (controller chua migrate?)"
  T2="$(psql_q "select count(*) from information_schema.tables where table_schema='substrate'")"
  [[ "${T2:-0}" -gt 0 ]] && ok "Schema substrate co ${T2} bang" || wn "Schema substrate chua co bang (ate-api-server chua migrate?)"
  if [[ "$EXPECT_MEMORY" != "true" ]]; then
    [[ -n "$(psql_q "select 1 from pg_available_extensions where name = 'vector'")" ]] &&
      inf "Postgres co san extension vector (EXPECT_MEMORY=false nen khong kiem them)" ||
      inf "Postgres KHONG co extension vector -> memory dai han khong dung duoc (dev DB cua CLI, lab 26)"
  else
    # Memory dai han: extension vector phai nam trong config.database.vectorSchema (mac dinh `extensions`)
    VS="$(psql_q "select n.nspname from pg_extension e join pg_namespace n on n.oid = e.extnamespace where e.extname = 'vector'")"
    if [[ "$VS" == "extensions" ]]; then
      ok "Extension vector nam trong schema extensions (memory dai han)"
    elif [[ -n "$VS" ]]; then
      ko "Extension vector nam trong schema '$VS', khong phai 'extensions' (config.database.vectorSchema)"
    else
      ko "Chua co extension vector (memory dai han can pgvector; PG_IMAGE co pgvector khong?)"
    fi
    U="$(psql_q "select has_schema_privilege('kagent_owner','extensions','USAGE') and has_schema_privilege('kagent_readwrite','extensions','USAGE')")"
    [[ "$U" == "t" ]] && ok "kagent_owner va kagent_readwrite co USAGE tren schema extensions" ||
      ko "Thieu quyen USAGE tren schema extensions cho role kagent (memory se loi)"
  fi
  pg_conn_test() { # secret ns key
    local conn
    conn="$(kubectl -n "$2" get secret "$1" -o "jsonpath={.data.$3}" 2>/dev/null | base64 -d)"
    [[ -n "$conn" ]] || {
      ko "Khong doc duoc connection string $2/$1"
      return
    }
    # connection string di qua stdin, khong nam trong tham so dong lenh
    if printf '%s' "$conn" | kubectl -n "$NS" exec -i kagent-postgres-0 -- sh -c 'psql "$(cat)" -Atc "select 1" >/dev/null 2>&1'; then
      ok "Dang nhap duoc bang secret $2/$1"
    else
      ko "Khong dang nhap duoc bang secret $2/$1 (sai mat khau/role?)"
    fi
  }
  if [[ "$INSTALL_MODE" == "cli" ]]; then
    inf "Ban cai CLI: kagent/Substrate dang nhap Postgres bang Pod Certificate - khong thu dang nhap bang chuoi ket noi"
  else
    pg_conn_test kagent-postgres-owner "$NS" ownerConnectionString
    pg_conn_test kagent-postgres-readwrite "$NS" readWriteConnectionString
    pg_conn_test substrate-postgres-owner "$ATE_NS" ownerConnectionString
    pg_conn_test substrate-postgres-readwrite "$ATE_NS" readWriteConnectionString
  fi
else
  ko "Postgres ${PG_POD:-(khong thay pod)} chua san sang"
fi

# ---------- 10. Cau hinh controller ----------
sec "10. Cau hinh controller (ConfigMap kagent-controller)"
CFG="$(kubectl -n "$NS" get configmap kagent-controller -o jsonpath='{.data.controller\.yaml}' 2>/dev/null)"
# Gia tri cua mot key (ten key la duy nhat trong controller.yaml): "  guestImage: x" -> "x"
cfg_val() { awk -v k="$1:" '$1 == k { sub(/^[^:]*:[ ]*/, ""); gsub(/"/, ""); print; exit }' <<<"$CFG"; }
if [[ -z "$CFG" ]]; then
  ko "Khong doc duoc ConfigMap $NS/kagent-controller (key controller.yaml)"
else
  REL="$(cfg_val release)"
  [[ "$REL" == "$KAGENT_VERSION" ]] && ok "Image runtime theo release $REL (harnessImages)" ||
    wn "harnessImages.release='${REL:-?}' (mong doi $KAGENT_VERSION)"
  if [[ "$EXPECT_SANDBOX" != "true" ]]; then
    [[ -n "$(cfg_val guestImage)" ]] && inf "sandboxes.guestImage: $(cfg_val guestImage)" ||
      inf "sandboxes.guestImage trong -> SandboxTemplate se khong Ready (ban cai CLI khong dat; lab 33)"
  else
    GI="$(cfg_val guestImage)"
    if [[ "$GI" == *@sha256:* ]]; then
      ok "sandboxes.guestImage pin digest: ${GI##*/}"
    elif [[ -n "$GI" ]]; then
      ko "sandboxes.guestImage khong pin digest: $GI (controller khong giai tag)"
    else
      ko "sandboxes.guestImage trong -> SandboxTemplate se khong bao gio Ready"
    fi
  fi
  if [[ "$EXPECT_MEMORY" != "true" ]]; then
    inf "database.vectorEnabled=$(cfg_val vectorEnabled) (EXPECT_MEMORY=false)"
  else
    [[ "$(cfg_val vectorEnabled)" == "true" ]] && ok "database.vectorEnabled=true (memory dai han)" ||
      ko "database.vectorEnabled khong phai true -> memory dai han bi tat"
  fi
  [[ "$(cfg_val grpcReflection)" == "true" ]] && ok "server.grpcReflection=true (dung duoc grpcurl)" ||
    wn "server.grpcReflection tat -> grpcurl khong liet ke duoc service"
  # Thong tin cung hoa (homelab de mac dinh co chu dich) - khong tinh la loi
  AUTH="$(cfg_val mode)"
  [[ "$AUTH" == "insecure" ]] &&
    inf "server.auth.mode=insecure: nguoi goi tu khai X-User-Id - chi hop homelab (docs/10-bao-mat.md)" ||
    inf "server.auth.mode=${AUTH:-?}"
  SHARE="$(cfg_val shareMaxTtl)"
  [[ -z "$SHARE" || "$SHARE" == "0s" ]] && inf "sessions.shareMaxTtl=${SHARE:-0s}: share khong het han neu client khong dat ttl"
fi
TOOLS_ADMIN="$(kubectl get clusterrole -o json 2>/dev/null | jq -r '.items[]
  | select(.metadata.name | test("kagent-tools"))
  | select(any(.rules[]?; ((.verbs // []) | index("*")) and ((.resources // []) | index("*"))))
  | .metadata.name' 2>/dev/null | head -n1)"
[[ -n "$TOOLS_ADMIN" ]] && inf "kagent-tools dung ClusterRole $TOOLS_ADMIN (*/*/* = cluster-admin) - thu hep: TL-02 trong ma tran"

# ---------- 11. Log controller ----------
sec "11. Log controller (tu luc pod controller Ready)"
CTRL_JSON="$(kubectl -n "$NS" get pods -l app.kubernetes.io/component=controller -o json 2>/dev/null)"
READY_SINCE="$(jq -r '[.items[] | .status.conditions[]? | select(.type=="Ready" and .status=="True") | .lastTransitionTime] | sort | last // empty' <<<"$CTRL_JSON")"
if [[ -z "$READY_SINCE" ]]; then
  ko "Khong co pod controller Ready (kubectl -n $NS get pods -l app.kubernetes.io/component=controller)"
else
  # Loi luc khoi dong (vd MCP endpoint cua chinh no chua lang nghe) xay ra TRUOC Ready nen khong tinh
  LOGS="$(kubectl -n "$NS" logs -l app.kubernetes.io/component=controller --since-time="$READY_SINCE" --tail=500 2>/dev/null | grep -v -i 'OpenTelemetry')"
  if [[ -z "$LOGS" ]]; then
    ok "Khong co log nao sau luc Ready ($READY_SINCE)"
  else
    FATAL="$(grep -E 'controller stopped|dial ate-api|sync failed' <<<"$LOGS" | tail -n 3)"
    if [[ -n "$FATAL" ]]; then
      ko "Log controller co loi nghiem trong sau luc Ready:"
      sed 's/^/        /' <<<"$FATAL"
    else
      ok "Khong co 'controller stopped' / 'dial ate-api' / 'sync failed' sau luc Ready"
    fi
    # Bo qua ERROR trong 30 giay dau sau Ready (vd discover MCP endpoint cua chinh controller bi 'connection refused'
    # vi cong 8083 chua mo - lan reconcile sau thanh cong); --since-time chi chinh xac toi giay
    GRACE_END="$(date -u -d "$READY_SINCE + 30 seconds" +%Y-%m-%dT%H:%M:%S 2>/dev/null)"
    ERR_LINES="$(grep '"level":"ERROR"' <<<"$LOGS" | jq -c --arg g "${GRACE_END:-0000}" 'select((.time // "")[0:19] > $g)' 2>/dev/null)"
    ERRS="$(grep -c . <<<"$ERR_LINES")"
    if [[ "${ERRS:-0}" -gt 0 ]]; then
      wn "Con ${ERRS} dong ERROR sau luc Ready (xem: kubectl -n $NS logs -l app.kubernetes.io/component=controller --since-time=$READY_SINCE | grep ERROR)"
      tail -n 2 <<<"$ERR_LINES" | cut -c1-300 | sed 's/^/        /'
    else
      ok "Khong co dong ERROR nao tu 30s sau luc Ready"
    fi
  fi
fi

# ---------- 12. Warning event (bo qua event cua doi tuong da khoe lai) ----------
sec "12. Warning event (${EVENT_WINDOW}s gan nhat, bo event cu da het loi)"
kubectl get events -A --field-selector type=Warning -o json >"$TMP_DIR/ev.json" 2>/dev/null || echo '{"items":[]}' >"$TMP_DIR/ev.json"
kubectl get pods,replicasets,daemonsets,statefulsets -A -o json >"$TMP_DIR/obj.json" 2>/dev/null || echo '{"items":[]}' >"$TMP_DIR/obj.json"
EV="$(jq -r --slurpfile o "$TMP_DIR/obj.json" --argjson w "$EVENT_WINDOW" \
  --arg a "$NS" --arg b "$ATE_NS" --arg c "$PODCERT_NS" '
  def ts: (.lastTimestamp // .eventTime // .metadata.creationTimestamp) | sub("\\.[0-9]+";"") | fromdateiso8601;
  def key($k; $ns; $n): "\($k)/\($ns)/\($n)";
  ($o[0].items | map({(key(.kind; .metadata.namespace; .metadata.name)): .}) | add // {}) as $idx
  | def healthy($e):
      ($idx[key($e.involvedObject.kind; $e.involvedObject.namespace; $e.involvedObject.name)]) as $x
      | if $x == null then true   # doi tuong khong con -> event cu
        elif $e.involvedObject.kind == "Pod" then
          ($x.status.phase == "Succeeded") or
          ($x.status.phase == "Running" and (([$x.status.containerStatuses[]? | select(.ready | not)] | length) == 0))
        elif $e.involvedObject.kind == "ReplicaSet" then (($x.status.readyReplicas // 0) >= ($x.spec.replicas // 0))
        elif $e.involvedObject.kind == "DaemonSet" then (($x.status.numberReady // 0) >= ($x.status.desiredNumberScheduled // 0))
        elif $e.involvedObject.kind == "StatefulSet" then (($x.status.readyReplicas // 0) >= ($x.spec.replicas // 0))
        else false end;
  .items[]
  | select(.metadata.namespace == $a or .metadata.namespace == $b or .metadata.namespace == $c)
  | select(.reason | test("FailedCreate|FailedMount|FailedScheduling|FailedAttachVolume|BackOff|Failed$"))
  | select((now - ts) < $w)
  | select(healthy(.) | not)
  | "\(.metadata.namespace)\t\(.reason)\t\(.involvedObject.kind)/\(.involvedObject.name)\t\(.message[0:140])"' \
  "$TMP_DIR/ev.json" 2>/dev/null | sort -u | head -n 10)"
if [[ -z "$EV" ]]; then
  ok "Khong co Warning event nao con hieu luc"
else
  ko "Warning event cua doi tuong CHUA khoe lai:"
  sed 's/^/        /' <<<"$EV"
fi

# ---------- 13. ModelConfig / Harness / RemoteMCPServer / Agent ----------
sec "13. ModelConfig, Harness, MCP server, Agent"
MCS="$(kubectl -n "$NS" get modelconfigs -o json 2>/dev/null)"
if [[ "$(jq '.items | length' <<<"${MCS:-{\}}" 2>/dev/null || echo 0)" -gt 0 ]]; then
  while IFS=$'\t' read -r name acc; do
    if [[ "$acc" == "False" ]]; then
      ko "ModelConfig $name: Accepted=False (kubectl -n $NS describe modelconfig $name)"
    else ok "ModelConfig $name${acc:+: Accepted=$acc}"; fi
  done < <(jq -r '.items[] | [.metadata.name, ((.status.conditions // []) | map(select(.type=="Accepted")) | .[0].status // "")] | @tsv' <<<"$MCS")
  # default-model-config do chart tao tu providers.default
  DMC="$(jq -r '.items[] | select(.metadata.name == "default-model-config") | .spec.provider + " " + .spec.model' <<<"$MCS" 2>/dev/null)"
  if [[ -z "$DMC" ]]; then
    wn "Khong co ModelConfig default-model-config (chart tao tu providers.default)"
  elif [[ -n "$PROVIDER" ]]; then
    want="OpenAI"
    [[ "$PROVIDER" == "gemini" ]] && want="Gemini"
    [[ "${DMC%% *}" == "$want" ]] && ok "default-model-config: $DMC" ||
      wn "default-model-config dung '${DMC%% *}' (PROVIDER=$PROVIDER -> mong doi $want)"
  else
    inf "default-model-config: $DMC"
  fi
else
  ko "Khong co ModelConfig nao trong $NS"
fi
if [[ "$EXPECT_HARNESSES" == "true" ]]; then
  for h in kagent-default codex-default claude-default; do
    if kubectl -n "$NS" get harnesses.api.kagent.dev "$h" >/dev/null 2>&1; then
      ok "Harness $h"
    elif [[ "$h" == "kagent-default" ]]; then
      ko "Thieu Harness kagent-default (can chart >= 1.0.1 va harnesses.enabled=true)"
    else
      wn "Thieu Harness $h"
    fi
  done
  [[ "$PROVIDER" == "gemini" ]] &&
    inf "Gemini chi chay tren harness kagent/byo: Agent dung codex-default/claude-default voi Gemini se Compatible=False"
fi
RMS="$(kubectl -n "$NS" get remotemcpservers -o json 2>/dev/null)"
if [[ "$(jq '.items | length' <<<"${RMS:-{\}}" 2>/dev/null || echo 0)" -gt 0 ]]; then
  while IFS=$'\t' read -r name acc tools; do
    if [[ "$acc" == "False" ]]; then
      ko "RemoteMCPServer $name: Accepted=False (controller chua ket noi duoc)"
    else
      ok "RemoteMCPServer $name${acc:+: Accepted=$acc}"
      [[ "$tools" -gt 0 ]] && printf '        %s tool\n' "$tools"
    fi
  done < <(jq -r '.items[] | [.metadata.name,
      ((.status.conditions // []) | map(select(.type=="Accepted")) | .[0].status // ""),
      ((.status.discoveredTools // []) | length | tostring)] | @tsv' <<<"$RMS")
else
  wn "Khong co RemoteMCPServer nao"
fi
# Hai MCP server chart tao san: tool server co san va MCP server cua chinh kagent
for r in kagent-tool-server kagent-api; do
  jq -e --arg n "$r" 'any(.items[]?; .metadata.name == $n)' <<<"${RMS:-null}" >/dev/null 2>&1 ||
    ko "Thieu RemoteMCPServer $r (chart tao san)"
done
for r in agenttemplates harnesses agents; do
  c="$(kubectl -n "$NS" get "$r.api.kagent.dev" --no-headers 2>/dev/null | wc -l)"
  printf '        %s: %s\n' "$r" "$c"
done
# Golden actor crash: tim nguyen nhan da biet trong log worker
golden_hint() {
  local wlogs
  # Luu vao bien roi moi grep: `kubectl logs | grep -q` + pipefail -> SIGPIPE lam ca pipeline "that bai"
  wlogs="$(kubectl -n "$NS" logs -l ate.dev/worker-pool=kagent-default --all-containers --tail=3000 2>/dev/null)"
  if grep -q 'fork/exec.*no space left on device' <<<"$wlogs"; then
    ko "Golden actor crash do node TAT user namespace (log worker: 'fork/exec ... no space left on device').
        gVisor can user.max_user_namespaces > 0 tren node worker (Talos mac dinh = 0) - xem docs/troubleshooting.md"
  else
    wn "Golden actor crash: xem log worker (kubectl -n $NS logs -l ate.dev/worker-pool=kagent-default --all-containers)"
  fi
}
# Agent da tao (sau cac lab): Ready=False la dau hieu can xem (kubectl -n NS describe agent <ten>)
AGS="$(kubectl -n "$NS" get agents.api.kagent.dev -o json 2>/dev/null)"
GOLDEN_CRASH="false"
while IFS=$'\t' read -r name ready reason msg; do
  [[ -z "$name" ]] && continue
  if [[ "$ready" == "True" ]]; then
    ok "Agent $name: Ready"
  else
    wn "Agent $name: Ready=${ready:-?}${reason:+ ($reason)}${msg:+ - ${msg:0:120}}"
    [[ "$msg" == *GoldenActorCrashed* ]] && GOLDEN_CRASH="true"
  fi
done < <(jq -r '.items[]? | ((.status.conditions // []) | map(select(.type == "Ready")) | .[0]) as $r
    | [.metadata.name, ($r.status // ""), ($r.reason // ""), ($r.message // "" | gsub("[\t\n]"; " "))] | @tsv' \
  <<<"${AGS:-null}" 2>/dev/null)
[[ "$GOLDEN_CRASH" == "true" ]] && golden_hint

# ---------- 14. UI ----------
sec "14. UI kagent"
if [[ "$NO_HTTP" == "true" ]]; then
  wn "Bo qua thu UI (NO_HTTP=true)"
elif ! command -v curl >/dev/null 2>&1; then
  wn "Khong co curl, bo qua thu UI"
elif ! kubectl -n "$NS" get svc kagent-ui >/dev/null 2>&1; then
  ko "Khong co Service kagent-ui"
else
  kubectl -n "$NS" port-forward svc/kagent-ui "$UI_PORT":8080 >/dev/null 2>&1 &
  PF_PID=$!
  UI_OK="false"
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 1
    if curl -fsS -o /dev/null --max-time 3 "http://127.0.0.1:${UI_PORT}/"; then
      UI_OK="true"
      break
    fi
  done
  [[ "$UI_OK" == "true" ]] && ok "UI tra loi HTTP qua port-forward (cong tam $UI_PORT)" ||
    ko "UI khong tra loi qua port-forward (cong $UI_PORT co the dang bi chiem?)"
  kill "$PF_PID" >/dev/null 2>&1
  PF_PID=""
fi

# ---------- 15. kagent CLI ----------
sec "15. kagent CLI"
# get-kagent --no-sudo cai vao $HOME/bin; shell chay script co the chua co thu muc do trong PATH
KAGENT_BIN="$(command -v kagent 2>/dev/null || true)"
[[ -z "$KAGENT_BIN" && -x "$HOME/bin/kagent" ]] && KAGENT_BIN="$HOME/bin/kagent"
if [[ -n "$KAGENT_BIN" ]]; then
  if command -v timeout >/dev/null 2>&1; then
    CV="$(timeout 10 "$KAGENT_BIN" version --client 2>/dev/null | head -n1)"
  else
    CV="$("$KAGENT_BIN" version --client 2>/dev/null | head -n1)"
  fi
  ok "kagent CLI: $KAGENT_BIN${CV:+ ($CV)}"
  command -v kagent >/dev/null 2>&1 || wn "kagent CLI co o $KAGENT_BIN nhung \$HOME/bin chua nam trong PATH"
else
  wn "Khong thay kagent CLI (cai: INSTALL_CLI=true ./scripts/kagent-setup.sh)"
fi

# ---------- 16. kubectl-ate va xac thuc Substrate API ----------
# `kubectl ate` goi Substrate API bang token ServiceAccount (ate-system/ate-client). Token bi tu choi
# ("invalid bearer token") gan nhu luon do ConfigMap ate-api-authentication sai loai issuer.
sec "16. kubectl-ate va xac thuc Substrate API (chi doc)"
ATE_BIN="$(command -v kubectl-ate 2>/dev/null || true)"
[[ -z "$ATE_BIN" && -x "$HOME/bin/kubectl-ate" ]] && ATE_BIN="$HOME/bin/kubectl-ate"
if [[ -z "$ATE_BIN" ]]; then
  wn "Khong thay kubectl-ate (cai: INSTALL_CLI=true ./scripts/kagent-setup.sh) - bo qua thu xac thuc"
else
  ok "kubectl-ate: $ATE_BIN"
  if command -v timeout >/dev/null 2>&1; then
    ATE_OUT="$(timeout 60 "$ATE_BIN" get actors -A 2>&1)"
  else
    ATE_OUT="$("$ATE_BIN" get actors -A 2>&1)"
  fi
  ATE_RC=$?
  if [[ "$ATE_RC" -eq 0 ]]; then
    ok "kubectl ate get actors -A: Substrate API chap nhan token ServiceAccount"
  elif grep -q -i 'unauthenticated\|invalid bearer token' <<<"$ATE_OUT"; then
    ko "Substrate API tu choi token ServiceAccount (invalid bearer token) - kiem tra loai issuer:
        kubectl -n $ATE_NS get cm ate-api-authentication -o yaml ; chay lai setup voi ISSUER_TYPE=in-cluster|external"
  else
    wn "kubectl ate get actors -A loi (rc=$ATE_RC): $(grep -v '^Warning:' <<<"$ATE_OUT" | head -n1 | cut -c1-200)"
  fi
fi

# ---------- 17. Smoke test (SMOKE=true) ----------
ms() { # thoi diem hien tai tinh bang mili giay (GNU date); fallback giay*1000
  local t
  t="$(date +%s%3N 2>/dev/null)"
  [[ "$t" =~ ^[0-9]+$ ]] && echo "$t" || echo "$(($(date +%s) * 1000))"
}
smoke_delete() {
  kubectl -n "$NS" delete agents.api.kagent.dev/verify-smoke agenttemplates.api.kagent.dev/verify-smoke \
    --ignore-not-found --wait=false >/dev/null 2>&1
  SMOKE_CREATED="false"
}
smoke_turn() { # session-id tu-khoa so-luot ghi-chu
  local t0 ans dt
  t0="$(ms)"
  ans="$("$KAGENT_BIN" agent invoke --session "$1" -t "Reply with exactly: $2" "${SMOKE_FLAGS[@]}" 2>"$TMP_DIR/smoke.err")"
  dt=$(($(ms) - t0))
  ans="$(tr -d '\r\n' <<<"$ans" | cut -c1-80)"
  if grep -qi "$2" <<<"$ans"; then
    ok "Luot $3$4: agent tra loi '$ans' sau ${dt} ms"
  else
    ko "Luot $3: tra loi khong dung '$ans' $(tr -d '\n' <"$TMP_DIR/smoke.err" | cut -c1-200)"
  fi
}
smoke_test() {
  local t0 sid cond api
  if [[ -z "$KAGENT_BIN" ]]; then
    ko "Smoke test can kagent CLI"
    return
  fi
  kubectl -n "$NS" get harnesses.api.kagent.dev kagent-default >/dev/null 2>&1 || {
    ko "Smoke test can Harness kagent-default"
    return
  }
  SMOKE_CREATED="true"
  kubectl apply -f - >/dev/null <<EOF || {
apiVersion: api.kagent.dev/v1alpha3
kind: AgentTemplate
metadata:
  name: verify-smoke
  namespace: ${NS}
  labels:
    app.kubernetes.io/managed-by: kagent-verify
spec:
  description: Agent tam cua scripts/kagent-verify.sh (SMOKE=true), tu xoa sau khi thu
  modelConfig:
    name: default-model-config
  systemPrompt: You are a smoke test. Reply with exactly the one word the user asks for, in lowercase, without punctuation.
---
apiVersion: api.kagent.dev/v1alpha3
kind: Agent
metadata:
  name: verify-smoke
  namespace: ${NS}
  labels:
    app.kubernetes.io/managed-by: kagent-verify
spec:
  template:
    ref:
      name: verify-smoke
  harnessRef:
    name: kagent-default
EOF
    ko "Khong tao duoc AgentTemplate/Agent verify-smoke"
    smoke_delete
    return
  }
  t0="$(ms)"
  if kubectl -n "$NS" wait --for=condition=Ready agents.api.kagent.dev/verify-smoke --timeout="${SMOKE_TIMEOUT}s" >/dev/null 2>&1; then
    ok "Agent verify-smoke Ready sau $(($(ms) - t0)) ms (Harness kagent-default + default-model-config)"
  else
    cond="$(kubectl -n "$NS" get agents.api.kagent.dev verify-smoke -o json 2>/dev/null |
      jq -r '[.status.conditions[]? | "\(.type)=\(.status)(\(.reason // ""))"] | join(" ")')"
    ko "Agent verify-smoke chua Ready sau ${SMOKE_TIMEOUT}s: ${cond:-chua co condition}"
    cond="$(kubectl -n "$NS" get agents.api.kagent.dev verify-smoke -o json 2>/dev/null |
      jq -r '.status.conditions[]? | select(.type == "Ready") | .message // ""')"
    [[ "$cond" == *GoldenActorCrashed* ]] && golden_hint
    smoke_delete
    return
  fi
  kubectl -n "$NS" port-forward svc/kagent-controller "$SMOKE_PORT":8083 >/dev/null 2>&1 &
  SMOKE_PF_PID=$!
  api="http://127.0.0.1:$SMOKE_PORT"
  for _ in {1..15}; do
    curl -fsS -o /dev/null --max-time 2 "$api/health" 2>/dev/null && break
    sleep 1
  done
  SMOKE_FLAGS=(-n "$NS" --api-url "$api" --gateway-url "$api" --timeout "${SMOKE_TIMEOUT}s")
  t0="$(ms)"
  sid="$("$KAGENT_BIN" agent session create --agent verify-smoke "${SMOKE_FLAGS[@]}" -o json 2>"$TMP_DIR/smoke.err" |
    jq -r '.session.id // empty' 2>/dev/null)"
  if [[ -z "$sid" ]]; then
    ko "Khong tao duoc Session: $(tr -d '\n' <"$TMP_DIR/smoke.err" | cut -c1-300)"
  else
    ok "Session $sid READY sau $(($(ms) - t0)) ms"
    smoke_turn "$sid" pong 1 ""
    # Sau moi luot Actor suspend (chup snapshot). Cho suspend XONG roi moi do luot 2, de tach rieng
    # thoi gian suspend va thoi gian resume (docs khong cong bo con so nao cho ca hai).
    if [[ -n "$ATE_BIN" ]]; then
      local st=""
      t0="$(ms)"
      for _ in {1..180}; do
        st="$("$ATE_BIN" get actors "session-$sid" --atespace "$NS" 2>/dev/null | awk 'NR == 2 {print $4}')"
        [[ "$st" == "ACTOR_STATE_SUSPENDED" ]] && break
        sleep 1
      done
      if [[ "$st" == "ACTOR_STATE_SUSPENDED" ]]; then
        ok "Actor session-$sid suspend xong sau $(($(ms) - t0)) ms (tinh tu luc luot 1 tra loi)"
      else
        wn "Actor session-$sid chua SUSPENDED sau 180s (trang thai: ${st:-?})"
      fi
    fi
    smoke_turn "$sid" ping 2 " (Actor resume tu snapshot)"
    # Ngay sau mot luot (nhat la luot loi) Actor con dang suspend -> xoa co the loi tam thoi: thu lai
    local delerr="" deleted="false"
    for _ in 1 2 3; do
      if delerr="$("$KAGENT_BIN" agent session delete "$sid" --force "${SMOKE_FLAGS[@]}" 2>&1 >/dev/null)"; then
        deleted="true"
        break
      fi
      sleep 2
    done
    [[ "$deleted" == "true" ]] ||
      wn "Khong xoa duoc Session $sid: $(tr -d '\n' <<<"$delerr" | cut -c1-200) (xoa tay: kagent agent session delete $sid --force)"
  fi
  kill "$SMOKE_PF_PID" >/dev/null 2>&1
  SMOKE_PF_PID=""
  smoke_delete
  ok "Da xoa Session, Agent va AgentTemplate verify-smoke"
}
if [[ "$SMOKE" == "true" ]]; then
  sec "17. Smoke test: agent that tra loi qua model (SMOKE=true)"
  smoke_test
fi

# ---------- Tom tat ----------
sec "Tom tat"
printf '  \033[32mOK: %d\033[0m   \033[33mWARN: %d\033[0m   \033[31mFAIL: %d\033[0m\n' "$PASS" "$WARN" "$FAIL"
if [[ "$FAIL" -gt 0 ]]; then
  echo
  echo "Can xu ly:"
  for m in "${FAIL_MSGS[@]}"; do echo "  - $m"; done
  cat <<'HINT'

Goi y:
  - Pod bi chan boi PodSecurity: kubectl label ns <ns> pod-security.kubernetes.io/enforce=privileged --overwrite
    roi kubectl -n <ns> rollout restart deployment/<ten> (hoac daemonset/atelet)
  - WorkerPool khong co worker: kubectl -n kagent describe workerpool kagent-default
  - Controller 'dial ate-api': kiem tra nhan ate.dev/api-access=true tren namespace kagent
  - Loi dang nhap Postgres: chay lai ./scripts/kagent-setup.sh de dong bo mat khau/Secret
  - Thieu extension vector / vectorEnabled: chay lai ./scripts/kagent-setup.sh (ENABLE_MEMORY=true, PG_IMAGE co pgvector)
  - guestImage trong: SANDBOX_GUEST_IMAGE=ghcr.io/kagent-dev/kagent/sandbox-guest@sha256:... ./scripts/kagent-setup.sh
  - Thieu Harness: can chart kagent >= 1.0.1 va harnesses.enabled=true (scripts/values/kagent.yaml)
  - Cai voi ENABLE_MEMORY=false thi chay verify voi EXPECT_MEMORY=false
  - Agent Ready=False (GoldenActorCrashed) + log 'no space left on device': bat user namespace tren node worker
    (Talos: machine.sysctls user.max_user_namespaces: "11255")
  - Vua cai xong thi chay lai sau vai phut (script da tu cho WAIT_SECONDS giay)
HINT
  exit 1
fi
if [[ "$WARN" -gt 0 ]]; then
  echo "  Khong co FAIL, nhung nen xem cac WARN o tren."
else
  echo "  Moi thu on. Mo UI: kubectl -n $NS port-forward svc/kagent-ui 8082:8080"
fi
[[ "$SMOKE" == "true" ]] || echo "  Thu agent that end-to-end: SMOKE=true ./scripts/kagent-verify.sh"
exit 0
