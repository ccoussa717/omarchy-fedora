#!/usr/bin/env bash
# Publish the checked-out version.
#
#   release.sh bundle     Pack out/*.rpm, pin the checksum in release.sha256
#   release.sh publish    Push the tag, the release with its assets, then the branch
#
# Users install from the fedora branch, so it moves last: by then everything it
# points at can be downloaded.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
REPO="${OMARCHY_RELEASE_SLUG:-ccoussa717/omarchy-fedora}"
cd "$ROOT"
tag="v$(<VERSION)"
asset="omarchy-fedora-rpms-$tag-x86_64.tar.gz"
dist=packaging/fedora/dist

case "${1:-}" in
  bundle)
    expected=$(awk -F'\t' '!/^#/ { print $1 "-" $2 "-" $3 }' packaging/fedora/scripts/packages.tsv | sort)
    present=$(cd packaging/fedora/out && printf '%s\n' *.rpm | sed -E 's/\.fc45\.(x86_64|noarch)\.rpm$//' | sort)
    if [[ $expected != "$present" ]]; then
      echo "out/ does not match packages.tsv (< expected, > present):" >&2
      diff <(echo "$expected") <(echo "$present") >&2 || true
      exit 1
    fi
    mkdir -p "$dist"
    # The packages are already compressed, so spend no time on it.
    (cd packaging/fedora/out && tar --owner=0 --group=0 -cf - *.rpm) | gzip -1n >"$dist/$asset"
    (cd "$dist" && sha256sum "$asset") | tee packaging/fedora/release.sha256
    ;;
  publish)
    [[ -z $(git status --porcelain --untracked-files=no) ]] || { echo "Uncommitted changes" >&2; exit 1; }
    (cd "$dist" && sha256sum --check --quiet "$ROOT/packaging/fedora/release.sha256")
    # Refuse before anything is public if users could not fast-forward.
    if git ls-remote --exit-code origin fedora >/dev/null; then
      git fetch --quiet origin fedora
      git merge-base --is-ancestor origin/fedora HEAD || { echo "HEAD does not contain origin/fedora" >&2; exit 1; }
    fi
    cp packaging/fedora/release.sha256 "$dist/SHA256SUMS.txt"
    notes="$dist/release-notes.md"
    # The release notes are this version's changelog entry.
    awk -v version="$(<VERSION)" '/^## / { on = ($2 == version); next } on' CHANGELOG.md >"$notes"
    [[ -n $(tr -d '[:space:]' <"$notes") ]] || { echo "CHANGELOG.md has no entry for $(<VERSION)" >&2; exit 1; }
    if grep -q "^## $(<VERSION) (unreleased)" CHANGELOG.md; then echo "Date the changelog entry first" >&2; exit 1; fi
    git tag "$tag"
    git push origin "refs/tags/$tag"
    gh release create "$tag" --repo "$REPO" --draft --verify-tag --title "$(<VERSION) Beta (Omarchy $(sed s/^v// packaging/fedora/UPSTREAM))" --notes-file "$notes" "$dist/$asset" "$dist/SHA256SUMS.txt"
    gh release edit "$tag" --repo "$REPO" --draft=false --latest
    git push origin HEAD:fedora
    echo "Published https://github.com/$REPO/releases/tag/$tag"
    ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
