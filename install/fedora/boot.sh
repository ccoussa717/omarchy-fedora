#!/usr/bin/env bash
# One-line installer for Omarchy on Fedora 45 (x86_64)
#   curl -fsSL https://raw.githubusercontent.com/ccoussa717/omarchy-fedora/fedora/install/fedora/boot.sh | bash
set -euo pipefail

REPO_URL="${OMARCHY_FEDORA_GIT_URL:-https://github.com/ccoussa717/omarchy-fedora.git}"
REPO_BRANCH="${OMARCHY_FEDORA_BRANCH:-fedora}"
INSTALL_DIR="${OMARCHY_FEDORA_DIR:-$HOME/.local/share/omarchy-fedora}"

echo "============================================================"
echo "  Omarchy for Fedora 45"
echo "============================================================"

if (( EUID == 0 )); then
  echo "Run this as yourself, not as root: it sets up your own account and asks for sudo when needed." >&2
  exit 1
fi
if [[ $(uname -m) != "x86_64" ]]; then
  echo "The packages are for x86_64 (detected: $(uname -m))." >&2
  exit 1
fi
if [[ -e /run/ostree-booted ]]; then
  echo "This is an Atomic Fedora (Silverblue, Kinoite and so on), whose system files cannot be changed this way." >&2
  exit 1
fi
. /etc/os-release
if [[ ${ID:-} != "fedora" || ${VERSION_ID:-} != "45" ]]; then
  echo "The packages are built for Fedora 45 (detected: ${PRETTY_NAME:-unknown})." >&2
  exit 1
fi

if ! command -v git >/dev/null; then
  echo "==> Installing git..."
  sudo dnf install -y --setopt=install_weak_deps=False git-core
fi

if [[ -d $INSTALL_DIR/.git ]]; then
  echo "==> Updating $INSTALL_DIR..."
  git -C "$INSTALL_DIR" fetch origin "$REPO_BRANCH" --depth=1
  git -C "$INSTALL_DIR" checkout --quiet --force -B "$REPO_BRANCH" FETCH_HEAD
else
  echo "==> Cloning $REPO_URL into $INSTALL_DIR..."
  mkdir -p "$(dirname "$INSTALL_DIR")"
  git clone --depth=1 --branch "$REPO_BRANCH" "$REPO_URL" "$INSTALL_DIR"
fi

cd "$INSTALL_DIR"
if [[ ${OMARCHY_FEDORA_BUILD_FROM_SOURCE:-0} == "1" ]]; then
  ./packaging/fedora/scripts/build-all.sh
fi
exec ./install/fedora/install.sh
