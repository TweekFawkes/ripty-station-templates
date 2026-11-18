#!/usr/bin/env bash
# Ripty Headquarters on one Google Compute Engine VM.
#
# Creates a firewall rule for a network tag and one Ubuntu 24.04 LTS VM (e2-small, 2 GB of memory).
# The VM runs Ripty's one-line installer with your license key at its first boot, from its user-data
# metadata (cloud-init runs that once; a startup-script would run at every boot). Run it in Google
# Cloud Shell, or anywhere gcloud is signed in:
#
#   bash deploy.sh --dry-run    # print the gcloud commands only
#   bash deploy.sh              # asks for the license key (hidden), uses the gcloud default project
#
# The key comes from RIPTY_LICENSE_KEY if it is set, else from a hidden prompt: a key on the
# command line stays in shell history and `ps`. Then open the console URL it prints and choose
# "Sign in with your license key".
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: deploy.sh [options]

The license key: RIPTY_LICENSE_KEY in the environment, else a hidden prompt.

Options:
  --project ID        The Google Cloud project (default: the project gcloud is set to)
  --zone ZONE         The zone of the VM (default us-central1-a)
  --machine-type T    The machine type (default e2-small, 2 GB of memory; x86_64 only)
  --allowed-cidr C    Who may reach Headquarters (default 0.0.0.0/0). Stations dial port 12199 from
                      wherever they run, so a narrower range must include them.
  --network N         The VPC network (default "default")
  --subnet S          Optional. The subnet, for a custom-mode network
  --name NAME         The VM name, and the name of its firewall rule and network tag
                      (default ripty-hq)
  --dry-run           Print the gcloud commands (and the user data, the key hidden) and run none
  -h, --help          This text
USAGE
}

die() {
  printf 'deploy.sh: %s\n' "$*" >&2
  exit 2
}

PROJECT=
ZONE=us-central1-a
MACHINE_TYPE=e2-small
ALLOWED_CIDR=0.0.0.0/0
NETWORK=default
SUBNET=
NAME=ripty-hq
DRY_RUN=0
LICENSE_KEY=${RIPTY_LICENSE_KEY:-}

while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    --dry-run) DRY_RUN=1; shift; continue ;;
  esac
  [ $# -ge 2 ] || die "$1 needs a value (see --help)"
  case "$1" in
    --project) PROJECT=$2 ;;
    --zone) ZONE=$2 ;;
    --machine-type) MACHINE_TYPE=$2 ;;
    --allowed-cidr) ALLOWED_CIDR=$2 ;;
    --network) NETWORK=$2 ;;
    --subnet) SUBNET=$2 ;;
    --name) NAME=$2 ;;
    *) die "unknown option $1 (see --help)" ;;
  esac
  shift 2
done

check() { # check LABEL VALUE ERE MESSAGE
  [[ $2 =~ $3 ]] || die "$1: $4"
}

check --allowed-cidr "$ALLOWED_CIDR" '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$' \
  "an IPv4 CIDR range, for example 10.0.0.0/8"
check --name "$NAME" '^[a-z]([-a-z0-9]{0,40}[a-z0-9])?$' \
  "lower-case letters, digits and hyphens, starting with a letter"
check --zone "$ZONE" '^[a-z]+-[a-z]+[0-9]+-[a-z]$' "a zone such as us-central1-a"
check --machine-type "$MACHINE_TYPE" '^[a-z0-9][a-z0-9-]{0,40}$' "a machine type such as e2-small"
check --network "$NETWORK" '^[A-Za-z0-9][A-Za-z0-9/_.-]{0,200}$' "a network name"
if [ -n "$SUBNET" ]; then
  check --subnet "$SUBNET" '^[A-Za-z0-9][A-Za-z0-9/_.-]{0,200}$' "a subnet name"
fi

if [ -z "$PROJECT" ]; then
  PROJECT=${CLOUDSDK_CORE_PROJECT:-}
fi
if [ -z "$PROJECT" ] && command -v gcloud >/dev/null 2>&1; then
  PROJECT=$(gcloud config get-value project 2>/dev/null || true)
fi
if [ -z "$PROJECT" ]; then
  if [ "$DRY_RUN" = 1 ]; then
    PROJECT=YOUR_PROJECT_ID
  else
    die "no project: pass --project ID, or run gcloud config set project ID"
  fi
fi
check --project "$PROJECT" '^[a-zA-Z0-9][a-zA-Z0-9:._-]{0,100}$' "a project ID"

# The key. A dry run never asks: it shows a placeholder.
if [ "$DRY_RUN" = 1 ] && [ -z "$LICENSE_KEY" ]; then
  LICENSE_KEY=RIPTY_LICENSE_KEY_REDACTED
fi
if [ -z "$LICENSE_KEY" ]; then
  [ -r /dev/tty ] || die "no license key: set RIPTY_LICENSE_KEY, or run this in a terminal"
  printf 'Ripty license key (input is hidden): ' >/dev/tty
  IFS= read -rs LICENSE_KEY </dev/tty || true
  printf '\n' >/dev/tty
fi
[ -n "$LICENSE_KEY" ] || die "the license key is empty"
check "the license key" "$LICENSE_KEY" '^[A-Za-z0-9._-]+$' \
  "a license key holds only letters, digits, dots, underscores and hyphens"

# The ports the Headquarters console role binds (7103 console, 12197 its API, 12199 the Station
# channel) and 80 and 443 for the HTTPS name the installer picks. Port 22 stays closed.
HQ_RULES=tcp:7103,tcp:12197,tcp:12199,tcp:80,tcp:443

# The user data. cloud-init runs it once, as root, at the VM's first boot. $1 is the key to write.
write_user_data() {
  printf '#!/bin/bash\n'
  printf "LICENSE_KEY='%s'\n" "$1"
  cat <<'EOF2'
# Installs Ripty Headquarters with the one-line installer. The log is /var/log/ripty-install.log.
(umask 077; : >>/var/log/ripty-install.log)
exec >>/var/log/ripty-install.log 2>&1
echo "ripty-install: start $(date -u +%Y-%m-%dT%H:%M:%SZ)"
set -o pipefail
curl -fsSL --retry 5 --retry-delay 10 --retry-connrefused https://activation.ripty.io/install.sh | bash -s -- "$LICENSE_KEY"
STATUS=$?
echo "ripty-install: installer exit $STATUS"
exit $STATUS
EOF2
}

# Print one gcloud command (dry run) or run it.
show() {
  local out=gcloud arg
  for arg in "$@"; do
    case "$arg" in
      '' | *[!A-Za-z0-9_@%+=:,./-]*) out="$out '$(printf '%s' "$arg" | sed "s/'/'\\\\''/g")'" ;;
      *) out="$out $arg" ;;
    esac
  done
  printf '%s\n' "$out"
}

gc() {
  if [ "$DRY_RUN" = 1 ]; then
    show "$@"
  else
    gcloud "$@"
  fi
}

USER_DATA_FILE=user-data.sh
if [ "$DRY_RUN" != 1 ]; then
  command -v gcloud >/dev/null 2>&1 || die "gcloud is not installed: run this in Google Cloud Shell"
  USER_DATA_FILE=$(umask 077; mktemp)
  trap 'rm -f "$USER_DATA_FILE"' EXIT
  write_user_data "$LICENSE_KEY" >"$USER_DATA_FILE"
fi

# Create the firewall rule, or keep the one an earlier run made: a rerun after a failed VM create (a
# zone out of capacity, say) must go on to the VM. A dry run asks gcloud nothing.
RULE="$NAME-ports"
if [ "$DRY_RUN" != 1 ] && gcloud compute firewall-rules describe "$RULE" --project "$PROJECT" >/dev/null 2>&1; then
  echo "Firewall rule $RULE exists: kept."
else
  gc compute firewall-rules create "$RULE" --project "$PROJECT" --network "$NETWORK" \
    --direction INGRESS --action ALLOW --rules "$HQ_RULES" --source-ranges "$ALLOWED_CIDR" \
    --target-tags "$NAME" --description "Ripty Headquarters: console, API, Station channel, HTTPS"
fi

CREATE_ARGS=(compute instances create "$NAME" --project "$PROJECT" --zone "$ZONE"
  --machine-type "$MACHINE_TYPE" --image-family ubuntu-2404-lts-amd64 --image-project ubuntu-os-cloud
  --boot-disk-size 30GB --boot-disk-type pd-balanced --network "$NETWORK" --tags "$NAME"
  --no-service-account --no-scopes
  --metadata-from-file "user-data=$USER_DATA_FILE"
  --format 'value(name,networkInterfaces[0].accessConfigs[0].natIP)')
if [ -n "$SUBNET" ]; then
  CREATE_ARGS+=(--subnet "$SUBNET")
fi

if [ "$DRY_RUN" = 1 ]; then
  show "${CREATE_ARGS[@]}"
  echo "# $USER_DATA_FILE, as the VM runs it (the license key is hidden here):"
  write_user_data RIPTY_LICENSE_KEY_REDACTED | sed 's/^/# /'
  exit 0
fi

RESULT=$(gcloud "${CREATE_ARGS[@]}")
VM_NAME=
EXTERNAL_IP=
read -r VM_NAME EXTERNAL_IP <<<"$RESULT" || true
echo
echo "VM name:      ${VM_NAME:-$NAME}"
echo "External IP:  ${EXTERNAL_IP:-none (the VM has no external address)}"
if [ -n "$EXTERNAL_IP" ]; then
  echo "Console URL:  http://$EXTERNAL_IP:7103/"
fi
echo
echo "Headquarters installs itself in a few minutes. Then open the console URL and choose"
echo "\"Sign in with your license key\". The install log on the VM is /var/log/ripty-install.log."
echo "Once it answers, remove the license key from the VM's metadata:"
echo "  gcloud compute instances remove-metadata $NAME --project $PROJECT --zone $ZONE --keys user-data"
