#!/usr/bin/env bash
# Print one boolean. Unknown history or diff errors require deployment.
set -euo pipefail

before="${1:-}"
after="${2:-}"

if [[ ! "$before" =~ ^[0-9a-f]{40}$ || ! "$after" =~ ^[0-9a-f]{40}$ ||
      "$before" == "0000000000000000000000000000000000000000" ]]; then
  echo true
  exit 0
fi

if ! git cat-file -e "${before}^{commit}" 2>/dev/null ||
   ! git cat-file -e "${after}^{commit}" 2>/dev/null; then
  echo true
  exit 0
fi

changes="$(mktemp)"
trap 'rm -f "$changes"' EXIT

# Compare both endpoints, not only the final commit of a multi-commit push.
# Treat renames as delete+add so moving a runtime path cannot hide a change.
if ! git diff --name-only --no-renames -z "$before" "$after" -- > "$changes"; then
  echo true
  exit 0
fi

while IFS= read -r -d '' path; do
  case "$path" in
    # Production imports prod.exs; test and development configuration are
    # not runtime inputs for the MIX_ENV=prod image.
    config/test.exs|config/dev.exs)
      ;;
    # Runtime and deployment inputs must take precedence over documentation.
    lib/*|config/*|priv/*|rel/*|vendor/*|mix.exs|mix.lock|Dockerfile|.dockerignore|fly.toml|.github/workflows/test.yml|scripts/ci_should_deploy.sh)
      echo true
      exit 0
      ;;
    test/*|docs/*|*.md|.gitignore|.formatter.exs|.env.example|docker-compose.yml|.github/workflows/release-image.yml|scripts/check_*|scripts/test_*|scripts/release_smoke.sh)
      ;;
    *)
      # New or unclassified inputs must not silently suppress deployment.
      echo true
      exit 0
      ;;
  esac
done < "$changes"

echo false
