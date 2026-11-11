#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

MESSAGE=
ALL=0
SKIP_CHECK=0
DRY_RUN=0
PATHS=

usage() {
  cat >&2 <<'EOF'
Usage: sh scripts/ship.sh --message "type(scope): summary" [--all | -- path ...]
       [--skip-check] [--dry-run]
EOF
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --message) [ $# -ge 2 ] || usage; MESSAGE=$2; shift 2 ;;
    --all) ALL=1; shift ;;
    --skip-check) SKIP_CHECK=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --) shift; while [ $# -gt 0 ]; do PATHS="$PATHS
$1"; shift; done ;;
    -h|--help) usage ;;
    *) echo "Unknown argument: $1" >&2; usage ;;
  esac
done

[ -n "$MESSAGE" ] || usage
printf '%s' "$MESSAGE" | grep -Eq '^(feat|fix|docs|test|refactor|chore|style|perf|build|ci|revert)(\([^)]+\))?: .+' \
  || { echo "Use conventional commits: type(scope): summary" >&2; exit 2; }

[ -z "$(git ls-files -u)" ] || { echo "Unmerged paths; resolve conflicts first." >&2; exit 1; }

if [ -z "$(git status --porcelain)" ]; then
  echo "Nothing to commit."
  exit 0
fi

if [ "$ALL" -eq 0 ] && [ -z "$PATHS" ]; then
  echo "Refusing to stage everything implicitly. Pass --all or explicit paths." >&2
  git status --short >&2
  exit 2
fi

if [ "$DRY_RUN" -eq 1 ]; then
  git status --short
  echo "Would run checks: $([ "$SKIP_CHECK" -eq 0 ] && echo yes || echo no)"
  echo "Would commit: $MESSAGE"
  echo "Would push: $(git remote get-url origin 2>/dev/null || echo 'no origin')"
  exit 0
fi

if [ "$SKIP_CHECK" -eq 0 ]; then
  sh scripts/check.sh
fi

if [ "$ALL" -eq 1 ]; then
  git add -A
else
  printf '%s\n' "$PATHS" | while IFS= read -r path; do
    [ -n "$path" ] && git add -- "$path"
  done
fi

STAGED=$(git diff --cached --name-only)
[ -n "$STAGED" ] || { echo "Nothing staged." >&2; exit 1; }

BAD=$(printf '%s\n' "$STAGED" | grep -E \
  '(^|/)(\.env($|\..*)|[^/]*\.(log|pem|key)|id_rsa|[^/]*\.DS_Store|s5-acceptance\.txt)$|^\.build/|^characters/[^/]+/sprites/|(^|/)[^/]*\.app/' \
  || true)
if [ -n "$BAD" ]; then
  echo "Refusing to commit sensitive/generated paths:" >&2
  printf '%s\n' "$BAD" >&2
  git reset >/dev/null
  exit 1
fi

git diff --cached --check
git commit -m "$MESSAGE"

if git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
  git push || { echo "Push failed; commit is local. Do not force-push." >&2; exit 1; }
else
  git push -u origin HEAD || { echo "Push failed; commit is local. Do not force-push." >&2; exit 1; }
fi

echo "Shipped $(git rev-parse --short HEAD) to $(git rev-parse --abbrev-ref --symbolic-full-name '@{u}')"
