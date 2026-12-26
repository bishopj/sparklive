#!/usr/bin/env bash
set -euo pipefail

# Locate the repository from this script's location.
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

PROJECT="sparklive-dev"
# Optional bundle override.
if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [bundle.json]" >&2
    exit 1
fi

if [[ $# -eq 1 ]]; then
    export SPARKLIVE_BUNDLE="$1"
fi

# Git worktrees store their shared metadata in the main worktree.
GIT_COMMON_DIR="$(git -C "$REPO_DIR" rev-parse --path-format=absolute --git-common-dir)"
GIT_ROOT="$(dirname "$GIT_COMMON_DIR")"

export SPARKLIVE_DEV_ROOT="$REPO_DIR"
export SPARKLIVE_GIT_ROOT="$GIT_ROOT"

cd "$REPO_DIR"

COMPOSE=(
    docker compose
    -p "$PROJECT"
    -f deploy/docker-compose.yml
    -f scripts/dev/docker-compose.dev.yml
)

echo "Starting SparkLive development environment"
echo "Repository: $REPO_DIR"
echo "Git metadata: $GIT_COMMON_DIR"
echo "Bundle: ${SPARKLIVE_BUNDLE:-configured in deploy/.env}"

"${COMPOSE[@]}" up -d

echo
echo "Development containers:"
"${COMPOSE[@]}" ps