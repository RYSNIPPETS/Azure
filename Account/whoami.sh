#!/usr/bin/env bash
set -Eeuo pipefail

export AZURE_CORE_ONLY_SHOW_ERRORS=true
export AZURE_CORE_NO_COLOR=true

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

require_az() {
  local version
  require_command az
  version="$(az version --query '"azure-cli"' --output tsv 2>/dev/null)" \
    || die "Azure CLI version check failed."
  case "$version" in
    2.*) ;;
    *) die "Azure CLI 2.x is required (found: ${version:-unknown})" ;;
  esac
  az account show --output none \
    || die "Azure identity check failed. Run 'az login' and select a subscription."
}

require_jq() {
  require_command jq
}

configured_location() {
  local location
  location="${AZURE_DEFAULTS_LOCATION:-}"
  if [[ -z "$location" ]]; then
    location="$(az config get defaults.location --query value --output tsv 2>/dev/null || true)"
  fi
  [[ "$location" != "null" ]] || location=""
  printf '%s\n' "$location"
}

usage() {
  cat <<'EOF'
Usage: whoami.sh

Show the active Azure identity, tenant, subscription, cloud, and configured default
location. This is a read-only preflight check to run before operating on Azure.
EOF
}

case "${1:-}" in
  -h | --help) usage; exit 0 ;;
  '') ;;
  *) usage >&2; die "Unknown argument: $1" ;;
esac

require_az
require_jq

account="$(az account show --output json)"
location="$(configured_location)"

jq -n \
  --argjson account "$account" \
  --arg location "$location" \
  '{
    subscription_id: $account.id,
    subscription_name: $account.name,
    tenant_id: $account.tenantId,
    principal: $account.user.name,
    principal_type: $account.user.type,
    cloud: $account.environmentName,
    state: $account.state,
    default_location: (if $location == "" then null else $location end)
  }'
