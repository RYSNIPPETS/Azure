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

utc_date() {
  date -u '+%Y-%m-%d'
}

utc_first_day_of_month() {
  date -u '+%Y-%m-01'
}

usage() {
  cat <<'EOF'
Usage: month-to-date.sh

Show month-to-date Azure usage cost grouped by service name. Cost Management data can
lag behind current usage. Output is TSV, sorted from highest to lowest amount.
EOF
}

case "${1:-}" in
  -h | --help) usage; exit 0 ;;
  '') ;;
  *) usage >&2; die "Unknown argument: $1" ;;
esac

require_az
require_jq
start="$(utc_first_day_of_month)"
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
      granularity: "None",
      aggregation: {
        totalCost: {name: "PreTaxCost", function: "Sum"}
      },
      grouping: [
        {type: "Dimension", name: "ServiceName"}
      ]
    }
  }')"

costs="$(az rest --method post \
  --url "${arm_endpoint%/}/subscriptions/${subscription_id}/providers/Microsoft.CostManagement/query?api-version=2025-03-01" \
  --body "$request" --output json)"

printf 'SERVICE\tAMOUNT\tCURRENCY\tPERIOD_START\tPERIOD_END\n'
jq -r --arg start "$start" --arg end "$end" '
  .properties as $result
  | ($result.columns | map(.name) | index("PreTaxCost")) as $amount
  | ($result.columns | map(.name) | index("ServiceName")) as $service
  | ($result.columns | map(.name) | index("Currency")) as $currency
  | if $amount == null or $service == null or $currency == null
    then error("Cost Management response did not contain the expected columns")
    else $result.rows
    end
  | sort_by(.[ $amount ]) | reverse[]
  | [.[ $service ], (.[ $amount ] | tostring), .[ $currency ], $start, $end]
  | @tsv
' <<<"$costs"
