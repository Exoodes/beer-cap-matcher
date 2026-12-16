#!/usr/bin/env bash
# Deploys GitHub's `master` of beer-cap-matcher and beer-cap-frontend to the live stack on delphi: pulls both
# checkouts in /srv/beer-caps (fast-forward only), builds, migrates, restarts and waits until everything is healthy.
# Never touches the volumes. First time: README.md, "Live".
#
# Everything is in main(), which bash reads completely before running it, so the pull can replace this file.
set -euo pipefail

# Fast-forwards the checkout $1 to origin/master; refuses another branch or local changes.
pull() {
  local dir=$1 branch
  branch=$(git -C "$dir" symbolic-ref --quiet --short HEAD || true)
  if [[ "$branch" != master ]]; then
    echo "deploy: $dir is not on branch master (HEAD: ${branch:-detached})." >&2
    exit 1
  fi
  if [[ -n "$(git -C "$dir" status --porcelain)" ]]; then
    echo "deploy: local changes in $dir, refusing:" >&2
    git -C "$dir" status --short >&2
    exit 1
  fi
  local before
  before=$(git -C "$dir" rev-parse --short HEAD)
  git -C "$dir" fetch --quiet origin
  git -C "$dir" merge --ff-only --quiet origin/master
  echo "deploy: $(basename "$dir") $before -> $(git -C "$dir" rev-parse --short HEAD)"
}

main() {
  local root=/srv/beer-caps
  local api=$root/api before
  if [[ ! -f $root/.env ]]; then
    echo "deploy: $root/.env is missing (see deploy/.env.example)." >&2
    exit 1
  fi

  before=$(git -C "$api" rev-parse HEAD)
  pull "$api"
  # The pull changed this script: run the new one from the start instead. Once only.
  if [[ -z "${DEPLOY_REEXEC:-}" ]] && ! git -C "$api" diff --quiet "$before" HEAD -- deploy/deploy.sh; then
    echo "deploy: deploy.sh changed, running the new version"
    DEPLOY_REEXEC=1 exec "$api/deploy/deploy.sh" "$@"
  fi
  pull "$root/web"

  local compose=(docker compose -p beercaps -f "$api/deploy/compose.yaml" --env-file "$root/.env")
  "${compose[@]}" build
  # One-off containers, not a service: a finished one would show as a problem on the dashboard's Server card.
  "${compose[@]}" run --rm -T api python -m scripts.create_tables
  "${compose[@]}" run --rm -T api python -m scripts.setup_minio
  if ! "${compose[@]}" up -d --remove-orphans --wait --wait-timeout 180; then
    echo "deploy: FAILED, not everything is healthy:" >&2
    "${compose[@]}" ps -a >&2
    exit 1
  fi
  echo "deploy: healthy"
}

main "$@"
