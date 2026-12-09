#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v php >/dev/null
command -v node >/dev/null
while IFS= read -r -d '' file; do
  case "$file" in
    *.php) php -l "$file" >/dev/null ;;
    *.js) node --check "$file" ;;
  esac
done < <(git ls-files -z)
printf 'PHP and JavaScript syntax checks passed.\n'
