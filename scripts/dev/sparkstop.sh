#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

PROJECT="sparklive-dev"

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

echo "Stopping SparkLive development environment"

"${COMPOSE[@]}" down

echo "SparkLive development environment stopped."
