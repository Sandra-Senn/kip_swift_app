#!/usr/bin/env bash
# Checks that every repo path written in backticks in the agent docs exists, so agents are not
# sent to files that were moved or deleted. Only backticked text with a "/" whose first segment is
# a tracked top-level entry counts as a path; placeholders such as <module>, globs and "..." are
# skipped. A trailing "/" means a directory.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

docs=(AGENTS.md docs/state.md)
tracked=$(git ls-files)
top=$(printf '%s\n' "$tracked" | cut -d/ -f1 | sort -u)
missing=0

for doc in "${docs[@]}"; do
  [[ -f $doc ]] || { echo "missing agent doc: $doc"; missing=1; continue; }
  while IFS= read -r token; do
    [[ $token == */* && $token != *[\<\>\*\{\ ]* && $token != *...* ]] || continue
    grep -qxF "${token%%/*}" <<<"$top" || continue
    path=${token%/}
    if ! grep -qxF "$path" <<<"$tracked" && ! grep -q "^$path/" <<<"$tracked"; then
      echo "$doc: \`$token\` does not exist"
      missing=1
    fi
  done < <(grep -o '`[^`]*`' "$doc" | tr -d '`' | sort -u)
done

exit "$missing"
