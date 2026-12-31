#!/usr/bin/env bash
# Regenerate nix/template-inputs.nix from Comfy-Org/workflow_templates manifest.
# Reuses existing hashes for files whose git blob OID is unchanged; passes --full to re-fetch all.
set -euo pipefail

GIT_URL="https://github.com/Comfy-Org/workflow_templates.git"
RAW_BASE="https://raw.githubusercontent.com/Comfy-Org/workflow_templates"
OUTPUT_FILE="nix/template-inputs.nix"
JOBS="${TEMPLATE_INPUT_JOBS:-8}"
FULL_REFRESH=0
for arg in "$@"; do
  case "$arg" in
    --full) FULL_REFRESH=1 ;;
    *)
      echo "Usage: $0 [--full]" >&2
      exit 2
      ;;
  esac
done

cd "$(dirname "$0")/.."

for cmd in git curl jq nix nix-prefetch-url python3; do
  command -v "$cmd" >/dev/null || { echo "Missing required command: $cmd" >&2; exit 1; }
done

MAIN_SHA="$(git ls-remote "$GIT_URL" refs/heads/main | head -n1 | cut -f1)"
[[ -n "$MAIN_SHA" ]] || { echo "Failed to resolve main SHA from $GIT_URL" >&2; exit 1; }
BASE_URL="${RAW_BASE}/${MAIN_SHA}/input"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
curl -fsSL "${RAW_BASE}/${MAIN_SHA}/workflow_template_input_files.json" -o "$TMP/manifest.json"

TOTAL=$(jq '.assets | length' "$TMP/manifest.json")
echo "Found $TOTAL template input files (rev $MAIN_SHA)"

OLD_SHA=""
if [[ "$FULL_REFRESH" == "0" && -f "$OUTPUT_FILE" ]]; then
  OLD_SHA=$(sed -nE "s#.*${RAW_BASE}/([0-9a-f]{40})/input.*#\1#p" "$OUTPUT_FILE" | head -n1 || true)
fi

TREE_REPO="$TMP/repo.git"
if [[ -n "$OLD_SHA" ]]; then
  git init --bare -q "$TREE_REPO"
  if git -C "$TREE_REPO" fetch -q --filter=blob:none --no-tags --depth=1 "$GIT_URL" "$MAIN_SHA" \
    && { [[ "$OLD_SHA" == "$MAIN_SHA" ]] || git -C "$TREE_REPO" fetch -q --filter=blob:none --no-tags --depth=1 "$GIT_URL" "$OLD_SHA"; }; then
    git -C "$TREE_REPO" ls-tree -z "${OLD_SHA}:input" > "$TMP/old.tree" 2>/dev/null || : > "$TMP/old.tree"
    git -C "$TREE_REPO" ls-tree -z "${MAIN_SHA}:input" > "$TMP/new.tree" 2>/dev/null || : > "$TMP/new.tree"
  else
    echo "Warning: blobless git fetch failed; falling back to full parallel prefetch" >&2
    : > "$TMP/old.tree"
    : > "$TMP/new.tree"
  fi
else
  : > "$TMP/old.tree"
  : > "$TMP/new.tree"
fi

OUT="$TMP/template-inputs.nix"
python3 - "$TMP/manifest.json" "$OUTPUT_FILE" "$TMP/old.tree" "$TMP/new.tree" \
  "$RAW_BASE" "$MAIN_SHA" "$BASE_URL" "$OUT" "$JOBS" "$FULL_REFRESH" <<'PY'
import concurrent.futures
import json
import os
import re
import subprocess
import sys
import urllib.parse

(
    manifest_path,
    output_file,
    old_tree_path,
    new_tree_path,
    raw_base,
    main_sha,
    base_url,
    out_path,
    jobs_str,
    full_refresh_str,
) = sys.argv[1:]
jobs = max(1, int(jobs_str))
full_refresh = full_refresh_str == "1"


def parse_ls_tree(path: str) -> dict[str, str]:
    blobs: dict[str, str] = {}
    with open(path, "rb") as f:
        data = f.read()
    for entry in data.split(b"\0"):
        if not entry or b"\t" not in entry:
            continue
        meta, name_b = entry.split(b"\t", 1)
        parts = meta.decode("utf-8", "replace").split()
        if len(parts) >= 3 and parts[1] == "blob":
            blobs[name_b.decode("utf-8")] = parts[2]
    return blobs


def parse_existing_hashes(path: str) -> dict[str, str]:
    if full_refresh or not os.path.isfile(path):
        return {}
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    return dict(re.findall(r'"((?:[^"\\]|\\.)+)"\s*=\s*"(sha256-[A-Za-z0-9+/=]+)";', text))


def nix_escape(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("${", "\\${")


def prefetch(item: tuple[str, str]) -> tuple[str, str | None, str | None]:
    filename, url_enc = item
    safe_name = re.sub(r"[^A-Za-z0-9+._?=-]", "_", filename)
    proc = subprocess.run(
        ["nix-prefetch-url", "--type", "sha256", "--name", safe_name, url_enc],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        return filename, None, proc.stderr.strip() or "nix-prefetch-url failed"
    raw_hash = proc.stdout.strip().splitlines()[-1]
    sri_proc = subprocess.run(
        ["nix", "hash", "convert", "--hash-algo", "sha256", "--to", "sri", raw_hash],
        capture_output=True,
        text=True,
        check=False,
    )
    if sri_proc.returncode == 0 and sri_proc.stdout.strip():
        return filename, sri_proc.stdout.strip(), None
    fallback = subprocess.run(
        ["nix", "hash", "to-sri", "--type", "sha256", raw_hash],
        capture_output=True,
        text=True,
        check=False,
    )
    sri = fallback.stdout.strip() if fallback.returncode == 0 else f"sha256-{raw_hash}"
    return filename, sri, None


with open(manifest_path, "r", encoding="utf-8") as f:
    manifest = json.load(f)

old_blobs = parse_ls_tree(old_tree_path)
new_blobs = parse_ls_tree(new_tree_path)
existing_hashes = parse_existing_hashes(output_file)

results: dict[str, str] = {}
to_fetch: list[tuple[str, str]] = []
failed = 0
reused = 0
total = 0

raw_prefix = f"{raw_base}/refs/heads/main/"
pinned_prefix = f"{raw_base}/{main_sha}/"

for asset in manifest.get("assets", []):
    url = asset.get("url") or ""
    if not url:
        continue
    if url.startswith(raw_prefix):
        url = pinned_prefix + url[len(raw_prefix):]
    filename = os.path.basename(asset["file_path"])
    url_enc = f"{base_url}/{urllib.parse.quote(filename)}"
    if url != url_enc and url != f"{base_url}/{filename}":
        print(f" WARN: unexpected URL layout for {filename} ({url})", file=sys.stderr)
        failed += 1
        continue
    total += 1
    if (
        not full_refresh
        and filename in existing_hashes
        and filename in old_blobs
        and filename in new_blobs
        and old_blobs[filename] == new_blobs[filename]
    ):
        results[filename] = existing_hashes[filename]
        reused += 1
    else:
        to_fetch.append((filename, url_enc))

print(f"Reusing {reused} unchanged hashes; prefetching {len(to_fetch)} new/changed files (jobs={jobs})")

if to_fetch:
    done = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        for filename, sri, err in pool.map(prefetch, to_fetch):
            done += 1
            if sri is not None:
                results[filename] = sri
                print(f"\r  [{done}/{len(to_fetch)}] {filename:<60}", end="", flush=True)
            else:
                failed += 1
                print(f"\n WARN: failed {filename}: {err}", file=sys.stderr)
    print(f"\r{' ' * 80}\r", end="", flush=True)

with open(out_path, "w", encoding="utf-8") as f:
    f.write("# AUTO-GENERATED by scripts/update-template-inputs.sh — do not edit manually\n")
    f.write("{ pkgs }:\n")
    f.write("let\n")
    f.write(f'  baseUrl = "{nix_escape(base_url)}";\n')
    f.write("  hashes = {\n")
    for filename in sorted(results):
        f.write(f'    "{nix_escape(filename)}" = "{results[filename]}";\n')
    f.write(
        """  };
  encode =
    name: builtins.replaceStrings [ " " "#" "%" "&" "+" ] [ "%20" "%23" "%25" "%26" "%2B" ] name;
  inputFiles = pkgs.lib.mapAttrs (name: hash: {
    url = "${baseUrl}/${encode name}";
    inherit hash;
  }) hashes;
  fetchedInputs = pkgs.lib.mapAttrsToList (name: spec: {
    inherit name;
    src = pkgs.fetchurl { inherit (spec) url hash; };
  }) inputFiles;
in
pkgs.runCommand "comfyui-template-inputs"
  {
    passthru = {
      fileCount = builtins.length fetchedInputs;
      files = inputFiles;
    };
  }
  ''
    mkdir -p $out/input
    ${pkgs.lib.concatMapStrings (f: ''
      ln -s ${f.src} "$out/input/${f.name}"
    '') fetchedInputs}
  ''
"""
    )

print(f"Generated {output_file} ({len(results)}/{total} succeeded, {reused} reused, {failed} failed)")
if failed > 0:
    sys.exit(1)
PY

mv "$OUT" "$OUTPUT_FILE"
