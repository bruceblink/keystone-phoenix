#!/usr/bin/env bash
# Exercise actual Git trees without touching the application or a real remote.
set -euo pipefail
script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ci_should_deploy.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
git config user.name "CI fixture"
git config user.email "ci-fixture@example.invalid"
git config commit.gpgsign false

commit() {
  git add -A
  git commit -qm "$1"
  git rev-parse HEAD
}

expect() {
  local expected="$1" before="$2" after="$3" actual
  actual="$(bash "$script" "$before" "$after")"
  if [[ "$actual" != "$expected" ]]; then
    printf 'Expected %s, got %s (%s..%s)\n' "$expected" "$actual" "$before" "$after" >&2
    exit 1
  fi
}

mkdir -p lib test docs .github/workflows scripts
printf 'source\n' > lib/application.ex
printf 'test\n' > test/application_test.exs
printf 'notes\n' > docs/notes.md
initial="$(commit initial)"
expect false "$initial" "$initial"
expect true 0000000000000000000000000000000000000000 "$initial"
expect true ffffffffffffffffffffffffffffffffffffffff "$initial"
expect true invalid "$initial"

printf 'new notes\n' >> docs/notes.md
printf 'new tests\n' >> test/application_test.exs
printf 'release-only\n' > .github/workflows/release-image.yml
test_only="$(commit test-only)"
expect false "$initial" "$test_only"

printf 'source change\n' >> lib/application.ex
runtime="$(commit runtime)"
expect true "$test_only" "$runtime"

printf 'another test\n' >> test/application_test.exs
after="$(commit later-test)"
expect false "$runtime" "$after"
expect true "$test_only" "$after"

git mv lib/application.ex docs/archived-source.txt
renamed="$(commit rename-runtime)"
expect true "$after" "$renamed"

printf 'deployment config\n' > fly.toml
fly="$(commit fly-config)"
expect true "$renamed" "$fly"

printf 'ci config\n' > .github/workflows/test.yml
workflow="$(commit workflow)"
expect true "$fly" "$workflow"

printf 'scope helper\n' > scripts/ci_should_deploy.sh
helper="$(commit helper)"
expect true "$workflow" "$helper"

printf 'future input\n' > future-runtime-input.conf
unknown="$(commit unknown-input)"
expect true "$helper" "$unknown"

printf 'formatting config\n' > .formatter.exs
printf 'test helper\n' > scripts/test_ci_should_deploy.sh
checks="$(commit test-config)"
expect false "$unknown" "$checks"

mkdir -p config
printf 'test environment\n' > config/test.exs
printf 'dev environment\n' > config/dev.exs
test_config="$(commit test-environment-config)"
expect false "$checks" "$test_config"

printf 'prod environment\n' > config/prod.exs
prod_config="$(commit prod-environment-config)"
expect true "$test_config" "$prod_config"

printf 'runtime environment\n' > config/runtime.exs
runtime_config="$(commit runtime-environment-config)"
expect true "$prod_config" "$runtime_config"
expect true "$checks" "$runtime_config"

git mv config/runtime.exs config/dev_runtime.exs
renamed_config="$(commit rename-runtime-config)"
expect true "$runtime_config" "$renamed_config"

printf 'CI deployment scope tests passed\n'
