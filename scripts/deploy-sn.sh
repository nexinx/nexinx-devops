#!/usr/bin/env bash
# Single-node production for Nexinx ePaper (Hetzner Cloud + Ansible).
#
#   scripts/deploy-sn.sh infra            create/update the server, firewall and DNS (Terraform)
#   scripts/deploy-sn.sh deploy [args]    set up the server and deploy the stack (Ansible)
#                                         e.g. deploy --tags app   (only code + rebuild + restart)
#   scripts/deploy-sn.sh all              infra, then deploy
#   scripts/deploy-sn.sh status           containers on the server
#   scripts/deploy-sn.sh logs [service]   follow logs (api, worker, web, caddy, mosquitto, db, website)
#   scripts/deploy-sn.sh backup           run a backup now
#   scripts/deploy-sn.sh seed             load demo data (areas, racks, products, labels, templates)
#   scripts/deploy-sn.sh ssh              open a shell on the server
#
# Works from Git Bash on Windows, WSL, macOS and Linux. Needs Docker; Terraform and Ansible are
# used when installed, otherwise they run in containers.
set -euo pipefail

DEVOPS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECTS="$(cd "$DEVOPS/.." && pwd)"
TF_DIR="$DEVOPS/terraform-sn"
AN_DIR="$DEVOPS/ansible-sn"
RUNNER_IMAGE="nexinx-ansible-runner"
export MSYS_NO_PATHCONV=1 # Git Bash: don't rewrite /projects/... container paths

say() { printf '\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mError: %s\033[0m\n' "$*" >&2; exit 1; }

# Path as Docker on this OS wants it in -v (Windows paths under Git Bash).
host_path() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi; }
tty_flag() { if [ -t 0 ] && [ -t 1 ]; then printf -- '-it'; else printf -- '-i'; fi; }

proxy_args() {
  local v
  for v in HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy; do
    if [ -n "${!v:-}" ]; then printf -- '--build-arg %s=%s ' "$v" "${!v}"; fi
  done
}

server_ip() {
  [ -f "$AN_DIR/inventory/hosts.yml" ] || die "No inventory yet. Run: scripts/deploy-sn.sh infra"
  # Terraform's yamlencode quotes the keys: "ansible_host": "1.2.3.4"
  sed -n 's/.*ansible_host"\{0,1\}: *"\{0,1\}\([^"]*\)"\{0,1\}.*/\1/p' "$AN_DIR/inventory/hosts.yml" | head -n1
}

terraform_cmd() {
  if command -v terraform >/dev/null 2>&1; then
    (cd "$TF_DIR" && terraform "$@")
  else
    docker run --rm $(tty_flag) \
      -v "$(host_path "$DEVOPS"):/devops" -w /devops/terraform-sn \
      -v "$(host_path "$HOME/.ssh"):/root/.ssh:ro" \
      -e HCLOUD_TOKEN -e TF_IN_AUTOMATION \
      hashicorp/terraform:1.10 "$@"
  fi
}

cmd_infra() {
  if [ ! -f "$TF_DIR/terraform.tfvars" ] && [ -z "${HCLOUD_TOKEN:-}" ]; then
    die "Create terraform-sn/terraform.tfvars from terraform.tfvars.example (or export HCLOUD_TOKEN)."
  fi
  say "Terraform: server, firewall and DNS"
  terraform_cmd init -input=false -upgrade=false
  terraform_cmd apply
  say "Point the domain's nameservers at:"
  terraform_cmd output -json nameservers
}

cmd_deploy() {
  [ -f "$AN_DIR/inventory/hosts.yml" ] || die "No inventory yet. Run: scripts/deploy-sn.sh infra"
  mkdir -p "$AN_DIR/secrets"
  if command -v ansible-playbook >/dev/null 2>&1 && [ "${NEXINX_ANSIBLE_DOCKER:-0}" != "1" ]; then
    say "Ansible (local)"
    (cd "$AN_DIR" && ANSIBLE_CONFIG="$AN_DIR/ansible.cfg" \
      ansible-playbook site.yml --ssh-common-args "-o UserKnownHostsFile=$AN_DIR/secrets/known_hosts" "$@")
  else
    say "Building the Ansible runner image (cached after the first time)"
    # shellcheck disable=SC2046
    docker build -q $(proxy_args) -t "$RUNNER_IMAGE" "$(host_path "$AN_DIR")" >/dev/null
    say "Ansible (in Docker)"
    docker run --rm $(tty_flag) \
      -v "$(host_path "$PROJECTS"):/projects" \
      -v "$(host_path "$HOME/.ssh"):/ssh-src:ro" \
      -e ANSIBLE_CONFIG=/projects/nexinx-devops/ansible-sn/ansible.cfg \
      -e ANSIBLE_FORCE_COLOR=1 \
      "$RUNNER_IMAGE" sh -c '
        # Windows mounts make every file 0777; ssh only accepts private keys that are 0600.
        mkdir -p /root/.ssh && chmod 700 /root/.ssh
        for k in /ssh-src/id_*; do [ -f "$k" ] && cp "$k" /root/.ssh/; done
        chmod 600 /root/.ssh/* 2>/dev/null || true
        exec ansible-playbook site.yml \
          --ssh-common-args "-o UserKnownHostsFile=/projects/nexinx-devops/ansible-sn/secrets/known_hosts" "$@"
      ' sh "$@"
  fi
}

# remote [-t] command...   (-t: interactive terminal, for logs -f and shells)
remote() {
  local tty=()
  if [ "${1:-}" = "-t" ]; then tty=(-t); shift; fi
  mkdir -p "$AN_DIR/secrets"
  ssh "${tty[@]}" -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$AN_DIR/secrets/known_hosts" \
    "root@$(server_ip)" "$@"
}

case "${1:-}" in
  infra) shift; cmd_infra "$@" ;;
  deploy) shift; cmd_deploy "$@" ;;
  all) shift; cmd_infra; cmd_deploy "$@" ;;
  status) remote nexinx-compose ps ;;
  logs) shift; remote -t nexinx-compose logs -f --tail 200 "$@" ;;
  backup) remote nexinx-backup ;;
  seed) remote nexinx-compose exec -T api python -m app.scripts.seed ;;
  ssh) remote -t ;;
  *) sed -n '2,14p' "$0"; exit 1 ;;
esac
