#!/usr/bin/env bash
set -euo pipefail

# Import an avatar from the reference SparkLive installation
# into the development installation.
#
# Usage:
#   ./import-avatar.sh alice
#   ./import-avatar.sh wendy

# Locate the development repository from this script's location.
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Default reference repository is the main Git worktree.
GIT_COMMON_DIR="$(git -C "$REPO_DIR" rev-parse --path-format=absolute --git-common-dir)"
REFERENCE_DIR="$(dirname "$GIT_COMMON_DIR")"

# Allow explicit overrides for other installations.
SOURCE="${SPARKLIVE_REFERENCE_DIR:-$REFERENCE_DIR}/deploy"
DEST="${SPARKLIVE_DEV_ROOT:-$REPO_DIR}/deploy"
AVATAR="${1:?Usage: $0 <avatar-name>}"

if [[ ! "$AVATAR" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "Error: Invalid avatar name: $AVATAR" >&2
    exit 1
fi

SOURCE_AVATAR="$SOURCE/state/avatars/${AVATAR}-avatar"
DEST_AVATAR="$DEST/state/avatars/${AVATAR}-avatar"

SOURCE_MINDS="$SOURCE/state/minds.json"
DEST_MINDS="$DEST/state/minds.json"

if [[ ! -d "$SOURCE_AVATAR" ]]; then
    echo "Error: Avatar not found: $SOURCE_AVATAR" >&2
    exit 1
fi

echo "Importing avatar: $AVATAR"

# 1. Copy avatar source files.
mkdir -p "$DEST_AVATAR"

rsync -av \
    "$SOURCE_AVATAR/" \
    "$DEST_AVATAR/"

# 2. Copy compiled voice and motion banks.
mkdir -p "$DEST/assets/banks"

shopt -s nullglob
BANK_FILES=( "$SOURCE/assets/banks/${AVATAR}_"* )
shopt -u nullglob

if (( ${#BANK_FILES[@]} > 0 )); then
    rsync -av \
        "${BANK_FILES[@]}" \
        "$DEST/assets/banks/"
else
    echo "No compiled bank files found for $AVATAR."
fi

# 3. Copy dynamic gesture cache.
SOURCE_CACHE="$SOURCE/assets/scene_cache/dynamic_pack/$AVATAR"
DEST_CACHE="$DEST/assets/scene_cache/dynamic_pack/$AVATAR"

if [[ -d "$SOURCE_CACHE" ]]; then
    mkdir -p "$DEST_CACHE"

    rsync -av \
        "$SOURCE_CACHE/" \
        "$DEST_CACHE/"
else
    echo "No dynamic gesture cache found for $AVATAR."
fi

# 4. Merge avatar mind configuration.
python3 - "$AVATAR" "$SOURCE_MINDS" "$DEST_MINDS" <<'PY'
import json
import os
import sys
import tempfile
from pathlib import Path

avatar, source_path, dest_path = sys.argv[1:]
source_path = Path(source_path)
dest_path = Path(dest_path)

with source_path.open(encoding="utf-8") as f:
    source = json.load(f)

if not isinstance(source, dict):
    raise SystemExit("Error: Source minds.json must contain a JSON object.")

if avatar not in source:
    raise SystemExit(f"Error: Avatar '{avatar}' is missing from source minds.json.")

if dest_path.exists():
    with dest_path.open(encoding="utf-8") as f:
        dest = json.load(f)
else:
    dest = {}

if not isinstance(dest, dict):
    raise SystemExit("Error: Destination minds.json must contain a JSON object.")

if avatar in dest:
    print(f"Mind configuration for '{avatar}' already exists. Leaving unchanged.")
    raise SystemExit(0)

dest[avatar] = source[avatar]

# Sort avatar names, preserving each entry's internal field ordering.
ordered = {key: dest[key] for key in sorted(dest, key=str.casefold)}

dest_path.parent.mkdir(parents=True, exist_ok=True)

# Write a temporary file in the same directory, then replace atomically.
fd, temp_name = tempfile.mkstemp(
    prefix=".minds-",
    suffix=".json",
    dir=dest_path.parent,
    text=True,
)

try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(ordered, f, indent=2, ensure_ascii=False)
        f.write("\n")

    os.replace(temp_name, dest_path)
except Exception:
    if os.path.exists(temp_name):
        os.unlink(temp_name)
    raise

print(f"Added '{avatar}' to minds.json (alphabetically sorted).")
PY

echo
echo "Avatar import completed: $AVATAR"