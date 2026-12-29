#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/azure-snippet.XXXXXXXX")"
trap 'rm -f -- "$scratch/snippet.sh"; rmdir -- "$scratch"' EXIT
failures=0
scripts=()

while IFS= read -r script; do
  scripts+=("$script")
  if ! bash -n "$script"; then
    failures=$((failures + 1))
    continue
  fi
  [[ "$script" != "$ROOT_DIR"/Tests/* ]] || continue

  if [[ ! -x "$script" ]]; then
    printf 'Not executable: %s\n' "${script#"$ROOT_DIR"/}" >&2
    failures=$((failures + 1))
  fi
  if grep -Eq '^[[:space:]]*(source|\.)[[:space:]]' "$script"; then
    printf 'Snippet loads another file: %s\n' "${script#"$ROOT_DIR"/}" >&2
    failures=$((failures + 1))
  fi
  # The only file available next to the script is the downloaded snippet itself.
  cp "$script" "$scratch/snippet.sh"
  if ! (cd "$scratch" && bash ./snippet.sh --help >/dev/null); then
    printf 'Isolated help check failed: %s\n' "${script#"$ROOT_DIR"/}" >&2
    failures=$((failures + 1))
  fi
done < <(find "$ROOT_DIR" -type f -name '*.sh' -not -path '*/.git/*' | sort)

if command -v shellcheck >/dev/null 2>&1; then
  shellcheck "${scripts[@]}" || failures=$((failures + 1))
else
  printf 'ShellCheck not installed; skipping lint.\n' >&2
fi

(( failures == 0 )) || exit 1
printf 'All smoke checks passed.\n'
