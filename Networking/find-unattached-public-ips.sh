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

validate_output() {
  case "$1" in
    table | json | tsv) ;;
    *) die "Unsupported output format '$1' (expected table, json, or tsv)" ;;
  esac
}

usage() {
  cat <<'EOF'
Usage: find-unattached-public-ips.sh [--resource-group NAME]
                                     [--output table|json|tsv]

List Public IP resources that are not associated with an IP configuration or NAT
gateway. Review their intended use and current Azure pricing before deleting them.
EOF
}

resource_group=""
output=table
while (( $# > 0 )); do
  case "$1" in
    --resource-group) [[ $# -ge 2 ]] || die "--resource-group requires a name"; resource_group="$2"; shift 2 ;;
    --output) [[ $# -ge 2 ]] || die "--output requires a value"; output="$2"; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "Unknown argument: $1" ;;
  esac
done

validate_output "$output"
require_az
args=(--output "$output")
if [[ -n "$resource_group" ]]; then
  args+=(--resource-group "$resource_group")
fi

# The backticks delimit JMESPath literals for Azure CLI.
# shellcheck disable=SC2016
az network public-ip list "${args[@]}" \
  --query '[?ipConfiguration==`null` && natGateway==`null`].{Name:name,ResourceGroup:resourceGroup,Location:location,IPAddress:ipAddress,SKU:sku.name,Allocation:publicIPAllocationMethod,Version:publicIPAddressVersion,Zones:join(`,`,zones || `[]`)}'
