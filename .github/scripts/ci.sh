#!/usr/bin/env bash
# Single source of the CI checks, used by .github/workflows/ci.yml and by the
# Claude Code hooks in .claude/hooks/.
#
# Usage: ci.sh [install|quick|full]
#   install  install dependencies (CI only)
#   quick    lint, type checks and fast tests (before every commit)
#   full     everything in quick plus the full test suite and build (CI, end of task)
#
# Detects the stacks at the repository root: Node (package.json), Python
# (pyproject.toml / requirements.txt), Go (go.mod), Rust (Cargo.toml).
# Exit codes: 0 ok, 1 a check failed, 2 bad usage, 3 no known stack.
set -uo pipefail

MODE="${1:-full}"
case "$MODE" in install|quick|full) ;; *) echo "usage: $0 [install|quick|full]" >&2; exit 2 ;; esac

cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

FAILED=()
DETECTED=()

run() {
  local name="$1"; shift
  [[ -n "${CI:-}" ]] && echo "::group::$name"
  echo "+ $*"
  "$@"
  local rc=$?
  [[ -n "${CI:-}" ]] && echo "::endgroup::"
  if [[ $rc -ne 0 ]]; then
    echo "FAILED: $name (exit $rc)" >&2
    FAILED+=("$name")
  fi
}

# pytest exits 5 when no test is collected or all are deselected: not an error here.
pytest_ok() { "$@"; local rc=$?; [[ $rc -eq 5 ]] && return 0; return $rc; }

# ---------- Node ----------
if [[ -f package.json ]]; then
  DETECTED+=(node)
  if   [[ -f pnpm-lock.yaml ]]; then PM=pnpm
  elif [[ -f yarn.lock ]]; then PM=yarn
  elif [[ -f bun.lock || -f bun.lockb ]]; then PM=bun
  else PM=npm; fi

  has_script() { node -e 'const s=require("./package.json").scripts||{};process.exit(s[process.argv[1]]?0:1)' "$1"; }

  if [[ $MODE == install ]]; then
    case $PM in
      pnpm) run node:install pnpm install --frozen-lockfile ;;
      yarn) if [[ -f .yarnrc.yml ]]; then run node:install yarn install --immutable
            else run node:install yarn install --frozen-lockfile; fi ;;
      bun)  run node:install bun install --frozen-lockfile ;;
      npm)  if [[ -f package-lock.json ]]; then run node:install npm ci
            else run node:install npm install; fi ;;
    esac
  else
    scripts=(lint typecheck test)
    if [[ $MODE == quick ]] && has_script test:quick; then scripts=(lint typecheck test:quick); fi
    # This repo's ci.yml runs `npm run check` (syntax checks + tests) instead of lint/typecheck/test.
    if has_script check; then scripts=(check); fi
    [[ $MODE == full ]] && scripts+=(build)
    for s in "${scripts[@]}"; do
      if has_script "$s"; then run "node:$s" "$PM" run "$s"; fi
    done
  fi
fi

# ---------- Python ----------
if [[ -f pyproject.toml || -f requirements.txt ]]; then
  DETECTED+=(python)
  if   [[ -f uv.lock ]]; then PY=(uv run)
  elif [[ -f poetry.lock ]]; then PY=(poetry run)
  else PY=(); fi
  pyconf() { grep -q "^\[$1" pyproject.toml 2>/dev/null; }

  if [[ $MODE == install ]]; then
    if   [[ -f uv.lock ]]; then run py:install uv sync --frozen
    elif [[ -f poetry.lock ]]; then run py:install poetry install
    else
      for f in requirements.txt requirements-dev.txt; do
        if [[ -f $f ]]; then run "py:install:$f" python -m pip install -r "$f"; fi
      done
      if [[ -f pyproject.toml ]]; then run py:install python -m pip install -e .; fi
    fi
  else
    if pyconf 'tool\.ruff' || [[ -f ruff.toml || -f .ruff.toml ]]; then
      run py:ruff-check  ${PY[@]+"${PY[@]}"} ruff check .
      run py:ruff-format ${PY[@]+"${PY[@]}"} ruff format --check .
    fi
    if pyconf 'tool\.mypy' || [[ -f mypy.ini ]]; then
      run py:mypy ${PY[@]+"${PY[@]}"} mypy .
    fi
    if [[ -d tests ]] || pyconf 'tool\.pytest'; then
      if [[ $MODE == quick ]]; then
        run py:pytest pytest_ok ${PY[@]+"${PY[@]}"} pytest -q -x -m "not slow"
      else
        run py:pytest pytest_ok ${PY[@]+"${PY[@]}"} pytest -q
      fi
    fi
    if [[ $MODE == full ]] && pyconf 'build-system'; then
      if [[ -f uv.lock ]]; then run py:build uv build
      else run py:build ${PY[@]+"${PY[@]}"} python -m build; fi
    fi
  fi
fi

# ---------- Go ----------
if [[ -f go.mod ]]; then
  DETECTED+=(go)
  if [[ $MODE == install ]]; then
    run go:install go mod download
  else
    run go:gofmt bash -c 'out=$(gofmt -l .); [[ -z "$out" ]] || { echo "Not gofmt-ed:"; echo "$out"; exit 1; }'
    run go:vet go vet ./...
    if [[ -f .golangci.yml || -f .golangci.yaml || -f .golangci.toml ]]; then
      run go:golangci-lint golangci-lint run
    fi
    if [[ $MODE == quick ]]; then run go:test go test -short ./...
    else run go:test go test ./...; fi
    [[ $MODE == full ]] && run go:build go build ./...
  fi
fi

# ---------- Rust ----------
if [[ -f Cargo.toml ]]; then
  DETECTED+=(rust)
  if [[ $MODE == install ]]; then
    run rust:install cargo fetch
  else
    run rust:fmt cargo fmt --all -- --check
    run rust:clippy cargo clippy --all-targets -- -D warnings
    run rust:test cargo test
    [[ $MODE == full ]] && run rust:build cargo build --release
  fi
fi

# ---------- Result ----------
if [[ ${#DETECTED[@]} -eq 0 ]]; then
  echo "ci.sh: no known stack at the repo root (package.json, pyproject.toml, requirements.txt, go.mod, Cargo.toml)" >&2
  exit 3
fi
if [[ ${#FAILED[@]} -gt 0 ]]; then
  echo "ci.sh $MODE: FAILED: ${FAILED[*]}" >&2
  exit 1
fi
echo "ci.sh $MODE: ok (${DETECTED[*]})"
