#!/usr/bin/env bash
# Shared by the build scripts, which run inside the builder container.
set -euo pipefail
# Packages must come out the same whoever builds them.
umask 022

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="${OUT_DIR:-/out}" CACHE_DIR="${CACHE_DIR:-/cache}" PATCH_DIR="${PATCH_DIR:-/patches}"
BUILD_ROOT="${BUILD_ROOT:-/tmp/build}"
JOBS="${JOBS:-$(nproc)}"
ARCH="$(uname -m)"
DIST="$(rpm -E '%{?dist}')"
mkdir -p "$OUT_DIR" "$CACHE_DIR" "$BUILD_ROOT"
export CMAKE_BUILD_PARALLEL_LEVEL="$JOBS" MAKEFLAGS="-j$JOBS" CARGO_BUILD_JOBS="$JOBS"

# packages.tsv is the one place package versions are set.
pkg_field() {
  awk -F'\t' -v name="$1" -v field="$2" '$1 == name { print $field; found = 1 } END { exit !found }' "$SCRIPT_DIR/packages.tsv" ||
    { echo "No $1 in packages.tsv" >&2; return 1; }
}
pkg_ver() { pkg_field "$1" 2; }
pkg_rel() { echo "$(pkg_field "$1" 3)$DIST"; }

rpm_path() { echo "$OUT_DIR/$1-$(pkg_ver "$1")-$(pkg_rel "$1").${2:-$ARCH}.rpm"; }

# built NAME [ARCH]: already in out/? Then there is nothing to do.
built() {
  [[ -f $(rpm_path "$@") ]] || return 1
  echo "==> $1 $(pkg_ver "$1") is already built"
}

fetch() {
  local url="$1" dest="$2"
  [[ -f $dest ]] && return
  echo "Fetching $url"
  curl -fsSL --retry 3 --retry-delay 2 -o "$dest.tmp.$$" "$url"
  mv "$dest.tmp.$$" "$dest"
}

# unpack NAME URL: sources in $work/src, with patches/NAME/series applied, and an empty $work/stage.
unpack() {
  local name="$1" url="$2" ver file p
  ver="$(pkg_ver "$name")"
  file="$CACHE_DIR/$name-$ver.tar.gz"
  echo "==> Building $name $ver"
  fetch "$url" "$file"
  work="$BUILD_ROOT/$name"
  rm -rf "$work"
  mkdir -p "$work/src" "$work/stage"
  tar -xf "$file" --no-same-owner -C "$work/src" --strip-components=1
  if [[ -f $PATCH_DIR/$name/series ]]; then
    while read -r p; do
      [[ -n $p && $p != \#* ]] || continue
      echo "   $p"
      patch -d "$work/src" -Np1 --fuzz=0 -i "$PATCH_DIR/$name/$p"
    done <"$PATCH_DIR/$name/series"
  fi
}

# cmake_install [cmake options]
cmake_install() {
  cmake -S "$work/src" -B "$work/build" -G Ninja -W no-dev -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib64 "$@"
  cmake --build "$work/build" -j "$JOBS"
  DESTDIR="$work/stage" cmake --install "$work/build"
}

# make_rpm NAME SUMMARY [--noarch] [--install] [--requires X]... [--provides X]... [--obsoletes X]... [--conflicts X]...
# Packs $work/stage. rpm itself works out which libraries the programs need.
make_rpm() {
  local name="$1" summary="$2" ver epoch arch="$ARCH" install=0 tags="" top spec
  shift 2
  ver="$(pkg_ver "$name")"
  epoch="$(pkg_field "$name" 4)"
  while (( $# )); do
    case $1 in
      --noarch) arch=noarch ;;
      --install) install=1 ;;
      --requires) tags+="Requires: $2"$'\n'; shift ;;
      --provides) tags+="Provides: $2"$'\n'; shift ;;
      --obsoletes) tags+="Obsoletes: $2"$'\n'; shift ;;
      --conflicts) tags+="Conflicts: $2"$'\n'; shift ;;
      *) echo "make_rpm: unknown option $1" >&2; return 1 ;;
    esac
    shift
  done
  # Fedora splits headers into -devel packages; ours carry them.
  if [[ -d $work/stage/usr/include || -d $work/stage/usr/share/pkgconfig ]]; then
    tags+="Provides: $name-devel = $epoch:$ver-$(pkg_rel "$name")"$'\n'
    tags+="Obsoletes: $name-devel < $epoch:$ver-$(pkg_rel "$name")"$'\n'
  fi

  find "$work/stage" -type f -print0 | while IFS= read -r -d '' f; do
    if [[ $(head -c4 "$f" | tr -d '\0') == $'\x7fELF' ]]; then strip --strip-unneeded "$f"; fi
  done

  # Folders shared with Fedora's packages have to match theirs exactly.
  find "$work/stage" -type d -exec chmod 755 {} +
  find "$work/stage" -type f -exec chmod go-w {} +

  top="$work/rpm" spec="$work/$name.spec"
  mkdir -p "$top"
  {
    echo "%global debug_package %{nil}"
    echo "%global __os_install_post %{nil}"
    echo "%global _build_id_links none"
    # The headers in these packages would make every user install Fedora's -devel packages.
    echo '%global __requires_exclude ^(pkgconfig\\(.*|cmake\\(.*|/usr/bin/pkg-config)$'
    echo "Name: $name"
    echo "Epoch: $epoch"
    echo "Version: $ver"
    echo "Release: $(pkg_rel "$name")"
    echo "Summary: $summary"
    echo "License: LicenseRef-see-usr-share-licenses"
    echo "URL: https://github.com/ccoussa717/omarchy-fedora"
    [[ $arch != noarch ]] || echo "BuildArch: noarch"
    printf '%s' "$tags"
    printf '%%description\n%s, packaged for Omarchy on Fedora.\n' "$summary"
    printf '%%install\ncp -a "%s/." "%%{buildroot}/"\n' "$work/stage"
    echo "%files"; echo "%defattr(-,root,root,-)"
    # Own the directories no installed package has, and every file.
    (cd "$work/stage" && find . -mindepth 1 -type d -printf '/%P\n') | while IFS= read -r d; do
      rpm -qf "$d" &>/dev/null || echo "%dir \"$d\""
    done
    (cd "$work/stage" && find . -mindepth 1 ! -type d -printf '"/%P"\n')
  } >"$spec"
  rpmbuild -bb --quiet --define "_topdir $top" --define "_rpmdir $top/out" "$spec"
  mv "$top/out/$arch/"*.rpm "$OUT_DIR/"
  echo "BUILT: $(rpm_path "$name" "$arch")"
  rm -rf "$work"
  (( ! install )) || use_rpm "$name" "$arch"
}

# Later packages in the same stage build against this one.
use_rpm() { rpm -U --quiet --nosignature --oldpackage --replacepkgs --replacefiles --nodeps "$(rpm_path "$@")"; }
