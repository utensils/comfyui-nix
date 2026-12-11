#!/usr/bin/env bash
# Push Nix build artifacts to Cachix.
# Usage: ./scripts/push-to-cachix.sh [-c cache] [-b|--build-deps] [-n|--dry-run] [result-path]
set -euo pipefail

CACHE_NAME="comfyui"
RESULT_PATH="./result"
PUSH_BUILD_DEPS=false
DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      sed -n '2,3p' "$0"
      exit 0
      ;;
    -c|--cache) CACHE_NAME="$2"; shift 2 ;;
    -b|--build-deps) PUSH_BUILD_DEPS=true; shift ;;
    -n|--dry-run) DRY_RUN=true; shift ;;
    -*) echo "Unknown option: $1" >&2; exit 1 ;;
    *) RESULT_PATH="$1"; shift ;;
  esac
done

[[ -e "$RESULT_PATH" ]] || { echo "Result path does not exist: $RESULT_PATH" >&2; exit 1; }
STORE_PATH=$(readlink -f "$RESULT_PATH")
[[ "$STORE_PATH" == /nix/store/* ]] || { echo "Not a Nix store path: $STORE_PATH" >&2; exit 1; }
for cmd in cachix nix-store; do
  command -v "$cmd" >/dev/null || { echo "Missing required command: $cmd" >&2; exit 1; }
done

RUNTIME_PATHS=$(nix path-info -r "$RESULT_PATH" 2>/dev/null)
if [[ "$PUSH_BUILD_DEPS" == true ]]; then
  DRV_PATH=$(nix path-info --derivation "$RESULT_PATH" 2>/dev/null)
  BUILD_PATHS=$(nix-store -qR --include-outputs "$DRV_PATH" 2>/dev/null | grep -v '\.drv$' || true)
  ALL_PATHS=$(printf '%s\n%s\n' "$RUNTIME_PATHS" "$BUILD_PATHS" | sort -u | grep -v '^$')
else
  ALL_PATHS="$RUNTIME_PATHS"
fi

# Skip intermediate Rust/Cargo artifacts that aren't useful to consumers.
ALL_PATHS=$(grep -vE '/(Cargo\.lock|Cargo\.toml|\.cargo-checksum\.json)$' <<< "$ALL_PATHS" || true)
TOTAL_COUNT=$(grep -c '^' <<< "$ALL_PATHS" || echo 0)
echo "Cache: $CACHE_NAME | Paths: $TOTAL_COUNT | Build deps: $PUSH_BUILD_DEPS | Dry run: $DRY_RUN"

if [[ "$DRY_RUN" == true ]]; then
  head -20 <<< "$ALL_PATHS"
  exit 0
fi

cachix push "$CACHE_NAME" <<< "$ALL_PATHS"
echo "Pushed $TOTAL_COUNT paths to $CACHE_NAME"
