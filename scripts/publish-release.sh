#!/bin/bash
set -euo pipefail

[[ -n "${GITHUB_SHA:-}" && -n "${GITHUB_REPOSITORY:-}" && -n "${GH_TOKEN:-}" ]] ||
    { echo "GITHUB_SHA, GITHUB_REPOSITORY and GH_TOKEN are required" >&2; exit 1; }
[[ "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid commit SHA" >&2; exit 1; }
[[ $# -eq 2 ]] || { echo "Usage: $0 archive.zip archive.zip.sha256" >&2; exit 1; }
archive="$1"
checksum="$2"
[[ -s "$archive" && -s "$checksum" ]] || { echo "Release assets are missing" >&2; exit 1; }
archive_name="$(basename "$archive")"
checksum_name="$(basename "$checksum")"
(cd "$(dirname "$archive")" && shasum -a 256 -c "$(basename "$checksum")")

tag="build-$GITHUB_SHA"
short_sha="$(printf '%.7s' "$GITHUB_SHA")"
title="Mac Dynamic Island $short_sha"
tag_commit() {
    git ls-remote --tags origin "refs/tags/$tag" "refs/tags/$tag^{}" |
        awk -v ref="refs/tags/$tag" '$2 == ref { direct=$1 } $2 == ref "^{}" { peeled=$1 } END { print peeled ? peeled : direct }'
}
check_tag() {
    local actual
    actual="$(tag_commit)"
    if [[ -n "$actual" && "$actual" != "$GITHUB_SHA" ]]; then
        echo "Tag $tag points to a different commit; refusing to publish." >&2
        exit 1
    fi
}
check_tag

notes="$(mktemp)"
trap '/bin/rm -f -- "$notes"' EXIT
cat > "$notes" <<EOF
Автоматическая сборка Mac Dynamic Island для Apple Silicon.

Коммит: $GITHUB_SHA

ZIP содержит приложение с локальной ad-hoc подписью. Оно не нотарифицировано Apple. Проверь файл SHA-256 перед запуском. Инструкции по установке и разрешениям находятся в README.
EOF

if release="$(gh release view "$tag" --repo "$GITHUB_REPOSITORY" --json isDraft,assets,targetCommitish)"; then
    draft="$(printf '%s' "$release" | jq -r '.isDraft')"
    if [[ "$draft" == "false" ]]; then
        [[ "$(tag_commit)" == "$GITHUB_SHA" ]] || { echo "Published tag does not match the commit." >&2; exit 1; }
        printf '%s' "$release" | jq -e --arg zip "$archive_name" --arg sum "$checksum_name" \
            '([.assets[] | select(.size > 0) | .name] | index($zip) != null and index($sum) != null)' >/dev/null ||
            { echo "Published release is missing assets; refusing to replace them." >&2; exit 1; }
        echo "Release $tag is already published."
        exit 0
    fi
    [[ "$(printf '%s' "$release" | jq -r '.targetCommitish')" == "$GITHUB_SHA" || "$(tag_commit)" == "$GITHUB_SHA" ]] ||
        { echo "Existing draft targets a different commit." >&2; exit 1; }
else
    gh release create "$tag" --repo "$GITHUB_REPOSITORY" --draft --target "$GITHUB_SHA" \
        --title "$title" --notes-file "$notes"
fi

# Only drafts are updated on retry. Published assets and tags are never replaced.
gh release upload "$tag" --repo "$GITHUB_REPOSITORY" --clobber "$archive" "$checksum"
head="$(git ls-remote origin refs/heads/main | awk '{ print $1 }')"
latest=false
if [[ "$head" == "$GITHUB_SHA" ]]; then latest=true; fi
gh release edit "$tag" --repo "$GITHUB_REPOSITORY" --draft=false --latest="$latest"
[[ "$(tag_commit)" == "$GITHUB_SHA" ]] || { echo "Published tag verification failed." >&2; exit 1; }
gh release view "$tag" --repo "$GITHUB_REPOSITORY" --json isDraft,assets,url \
    --jq 'if .isDraft then error("Release is still a draft") else .url end'
