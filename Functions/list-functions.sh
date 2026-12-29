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
Usage: list-functions.sh --app NAME --resource-group NAME
                         [--output table|json|tsv]

List the functions, binding count, disabled state, and invoke URL template for one
Function App. The command does not retrieve function keys or invoke a trigger.
EOF
}

app=""
resource_group=""
output=table
while (( $# > 0 )); do
  case "$1" in
    --app) [[ $# -ge 2 ]] || die "--app requires a name"; app="$2"; shift 2 ;;
    --resource-group) [[ $# -ge 2 ]] || die "--resource-group requires a name"; resource_group="$2"; shift 2 ;;
    --output) [[ $# -ge 2 ]] || die "--output requires a value"; output="$2"; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "Unknown argument: $1" ;;
  esac
done

[[ -n "$app" ]] || die "--app is required"
[[ -n "$resource_group" ]] || die "--resource-group is required"
validate_output "$output"
require_az

# The backticks delimit JMESPath literals for Azure CLI.
# shellcheck disable=SC2016
az functionapp function list --name "$app" --resource-group "$resource_group" \
  --query '[].{Function:name,Language:config.language,Disabled:config.disabled,Bindings:length(config.bindings || `[]`),InvokeURL:invokeUrlTemplate}' \
  --output "$output"
