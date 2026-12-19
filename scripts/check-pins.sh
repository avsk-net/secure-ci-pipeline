#!/usr/bin/env bash
# check-pins.sh [dir]  -  fail if anything that pulls code is not pinned to an immutable reference.
#   * every `uses:` in a workflow must be a local path or end in @<40 hex chars> (a tag can be moved, a SHA cannot)
#   * every Dockerfile FROM must carry an @sha256:<64 hex> digest (build stages referenced by name are fine)
# Exit 0 = all pinned, 1 = at least one violation (each is printed with file:line).
set -euo pipefail
ROOT="${1:-.}"
bad=0

while IFS= read -r hit; do
  file="${hit%%:*}"; rest="${hit#*:}"; line="${rest%%:*}"; text="${rest#*:}"
  ref="$(sed -E 's/^[[:space:]-]*uses:[[:space:]]*//; s/[[:space:]]+#.*$//' <<<"${text}")"
  case "${ref}" in
    ./*) continue ;;                                  # local reusable workflow or action: same commit as the caller
  esac
  if ! grep -Eq '@[0-9a-f]{40}$' <<<"${ref}"; then
    echo "UNPINNED action  ${file}:${line}  ${ref}"; bad=1
  fi
done < <(grep -rnE '^[[:space:]-]*uses:' "${ROOT}/.github" 2>/dev/null || true)

while IFS= read -r hit; do
  file="${hit%%:*}"; rest="${hit#*:}"; line="${rest%%:*}"; text="${rest#*:}"
  img="$(awk '{print $2}' <<<"${text}")"
  [[ "${img}" == --* ]] && img="$(awk '{print $3}' <<<"${text}")"
  # a stage name from an earlier "FROM x AS name" is not an image
  if grep -qiE "^FROM .* AS ${img}\$" "${file}" 2>/dev/null; then continue; fi
  if ! grep -Eq '@sha256:[0-9a-f]{64}' <<<"${text}"; then
    echo "UNPINNED image   ${file}:${line}  ${text}"; bad=1
  fi
done < <(grep -rniE '^FROM ' --include=Dockerfile --include='Dockerfile.*' "${ROOT}" 2>/dev/null | grep -v '/examples/' || true)

if [[ "${bad}" -eq 0 ]]; then echo "all actions and base images are pinned"; fi
exit "${bad}"
