#!/usr/bin/env bash
set -euo pipefail

mode="fast"
dry_run="0"
verbosity="-vv"
match_test=""
match_contract=""

usage() {
  cat <<'USAGE'
Usage: run_checks.sh [options]

Options:
  --fast                   Run build + tests (default)
  --full                   Run fmt check + build + tests + snapshot
  --match-test PATTERN     Pass through to forge test --match-test
  --match-contract PATTERN Pass through to forge test --match-contract
  --verbosity LEVEL        One of: -v, -vv, -vvv, -vvvv (default: -vv)
  --dry-run                Print commands without executing
  -h, --help               Show this help
USAGE
}

run_cmd() {
  if [[ "$dry_run" == "1" ]]; then
    printf '+ '
    printf '%q ' "$@"
    printf '\n'
    return 0
  fi
  "$@"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --fast)
      mode="fast"
      shift
      ;;
    --full)
      mode="full"
      shift
      ;;
    --match-test)
      [[ $# -ge 2 ]] || { echo "Missing value for --match-test" >&2; exit 1; }
      match_test="$2"
      shift 2
      ;;
    --match-contract)
      [[ $# -ge 2 ]] || { echo "Missing value for --match-contract" >&2; exit 1; }
      match_contract="$2"
      shift 2
      ;;
    --verbosity)
      [[ $# -ge 2 ]] || { echo "Missing value for --verbosity" >&2; exit 1; }
      verbosity="$2"
      shift 2
      ;;
    --dry-run)
      dry_run="1"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

case "$verbosity" in
  -v|-vv|-vvv|-vvvv) ;;
  *)
    echo "Invalid --verbosity value: $verbosity" >&2
    exit 1
    ;;
esac

if [[ "$dry_run" != "1" ]] && ! command -v forge >/dev/null 2>&1; then
  echo "forge not found in PATH" >&2
  exit 127
fi

if [[ "$mode" == "full" ]]; then
  run_cmd forge fmt --check
fi

run_cmd forge build

test_cmd=(forge test "$verbosity")
if [[ -n "$match_test" ]]; then
  test_cmd+=(--match-test "$match_test")
fi
if [[ -n "$match_contract" ]]; then
  test_cmd+=(--match-contract "$match_contract")
fi
run_cmd "${test_cmd[@]}"

if [[ "$mode" == "full" ]]; then
  run_cmd forge snapshot
fi
