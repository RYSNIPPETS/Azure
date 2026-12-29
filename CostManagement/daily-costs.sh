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

active_subscription_id() {
  az account show --query id --output tsv
}

resource_manager_endpoint() {
  az cloud show --query endpoints.resourceManager --output tsv
}

validate_positive_integer() {
  case "$2" in
    '' | *[!0-9]*) die "$1 must be a positive integer" ;;
  esac
  (( 10#$2 > 0 )) || die "$1 must be greater than zero"
}

utc_date() {
  date -u '+%Y-%m-%d'
}

utc_days_ago() {
  local days="$1"
  if date -u -d "$days days ago" '+%Y-%m-%d' >/dev/null 2>&1; then
    date -u -d "$days days ago" '+%Y-%m-%d'
  else
    date -u -v-"${days}"d '+%Y-%m-%d'
  fi
}

usage() {
  cat <<'EOF'
Usage: daily-costs.sh [--days N]

Show daily Azure usage cost for the last N UTC dates, including today. The default
is 14 days. Cost Management data can lag, and the current day is normally incomplete.
Output is TSV.
EOF
}

days=14
while (( $# > 0 )); do
  case "$1" in
    --days) [[ $# -ge 2 ]] || die "--days requires a value"; days="$2"; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "Unknown argument: $1" ;;
  esac
done

validate_positive_integer "--days" "$days"
days=$((10#$days))
require_az
require_jq
start="$(utc_days_ago "$((days - 1))")"
end="$(utc_date)"
subscription_id="$(active_subscription_id)"
arm_endpoint="$(resource_manager_endpoint)"
request="$(jq -nc \
  --arg from "${start}T00:00:00Z" \
  --arg to "${end}T23:59:59Z" \
  '{
    type: "Usage",
    timeframe: "Custom",
    timePeriod: {from: $from, to: $to},
    dataset: {
      granularity: "Daily",
      aggregation: {
        totalCost: {name: "PreTaxCost", function: "Sum"}
      }
    }
  }')"

costs="$(az rest --method post \
  --url "${arm_endpoint%/}/subscriptions/${subscription_id}/providers/Microsoft.CostManagement/query?api-version=2025-03-01" \
  --body "$request" --output json)"

printf 'DATE\tAMOUNT\tCURRENCY\n'
jq -r '
  .properties as $result
  | ($result.columns | map(.name) | index("PreTaxCost")) as $amount
  | ($result.columns | map(.name) | index("UsageDate")) as $date
  | ($result.columns | map(.name) | index("Currency")) as $currency
  | if $amount == null or $date == null or $currency == null
    then error("Cost Management response did not contain the expected columns")
    else $result.rows[]
    end
  | (.[ $date ] | tostring) as $yyyymmdd
  | [($yyyymmdd[0:4] + "-" + $yyyymmdd[4:6] + "-" + $yyyymmdd[6:8]),
     (.[ $amount ] | tostring), .[ $currency ]]
  | @tsv
' <<<"$costs"
