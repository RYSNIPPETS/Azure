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

usage() {
  cat <<'EOF'
Usage: tail-logs.sh --app NAME --resource-group NAME [--provider NAME]

Stream live logs from an Azure Function App until interrupted. App Service logging
must already be enabled. --provider can narrow the stream, for example to
"application" or "http".
EOF
}

app=""
resource_group=""
provider=""
while (( $# > 0 )); do
  case "$1" in
    --app) [[ $# -ge 2 ]] || die "--app requires a name"; app="$2"; shift 2 ;;
    --resource-group) [[ $# -ge 2 ]] || die "--resource-group requires a name"; resource_group="$2"; shift 2 ;;
    --provider) [[ $# -ge 2 ]] || die "--provider requires a name"; provider="$2"; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "Unknown argument: $1" ;;
  esac
done

[[ -n "$app" ]] || die "--app is required"
[[ -n "$resource_group" ]] || die "--resource-group is required"
require_az

args=(--name "$app" --resource-group "$resource_group")
if [[ -n "$provider" ]]; then
  args+=(--provider "$provider")
fi
az webapp log tail "${args[@]}"
