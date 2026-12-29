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
Usage: list-owner-assignments.sh [--output table|json|tsv]

List Azure RBAC Owner assignments at or inherited into scopes under the active
subscription. Owner can manage resources and grant access to others.

This is a focused signal, not a complete effective-permissions or privilege-
escalation analysis. Custom roles and other highly privileged built-in roles are not
included.
EOF
}

output=table
while (( $# > 0 )); do
  case "$1" in
    --output) [[ $# -ge 2 ]] || die "--output requires a value"; output="$2"; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "Unknown argument: $1" ;;
  esac
done

validate_output "$output"
require_az

az role assignment list --all --include-inherited --role Owner \
  --query '[].{Principal:principalName,PrincipalType:principalType,PrincipalId:principalId,Role:roleDefinitionName,Scope:scope,Condition:condition}' \
  --output "$output"
