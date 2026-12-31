#!/usr/bin/env bash
# Install Omarchy beside the desktop that is already here.
#
# It never touches the login screen, the bootloader, the initramfs, disk
# encryption, sshd or Tailscale, and never overwrites an existing config file.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OMARCHY_VERSION="$(<"$REPO_ROOT/VERSION")"
LOCAL_RPMS="$REPO_ROOT/packaging/fedora/out"
if [[ -n ${OMARCHY_RPM_DIR:-} ]]; then
  RPM_DIR="$OMARCHY_RPM_DIR"
# build-all.sh stamps the packages it built with their version.
elif [[ $(cat "$LOCAL_RPMS/.version" 2>/dev/null) == "$OMARCHY_VERSION" ]]; then
  RPM_DIR="$LOCAL_RPMS"
else
  RPM_DIR="$REPO_ROOT/packaging/fedora/download/v$OMARCHY_VERSION"
fi
TARGET_USER="${SUDO_USER:-$USER}"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
RELEASE_REPO="${OMARCHY_RELEASE_REPO:-https://github.com/ccoussa717/omarchy-fedora}"
RELEASE_ASSET="omarchy-fedora-rpms-v$OMARCHY_VERSION-x86_64.tar.gz"
PACKAGES="$REPO_ROOT/packaging/fedora/scripts/packages.tsv"

. /etc/os-release
if [[ ${ID:-} != "fedora" || ${VERSION_ID:-} != "45" ]]; then
  echo "Omarchy for Fedora $OMARCHY_VERSION needs Fedora 45 (detected: ${PRETTY_NAME:-unknown})." >&2
  exit 1
fi
if [[ $TARGET_USER == "root" ]]; then
  echo "Run this as yourself, not as root." >&2
  exit 1
fi
if rpm -q folio &>/dev/null; then
  echo "Fedora's note-taking app 'folio' installs the same command as Omarchy's file manager." >&2
  echo "Remove it first if you want Omarchy: sudo dnf remove folio" >&2
  exit 1
fi

fetch_rpms() {
  local tmp sha
  sha="$(awk -v f="$RELEASE_ASSET" '$2 == f { print $1 }' "$REPO_ROOT/packaging/fedora/release.sha256")"
  [[ -n $sha ]] || { echo "No checksum for $RELEASE_ASSET in release.sha256" >&2; exit 1; }
  # Unpacked beside the target and renamed, so an interrupted run leaves no partial set.
  tmp="$RPM_DIR.partial"
  rm -rf "$tmp"
  mkdir -p "$tmp"
  echo "==> Downloading the packages ($RELEASE_ASSET)..."
  curl -fL --retry 3 --retry-delay 2 "${RELEASE_REPO%/}/releases/download/v$OMARCHY_VERSION/$RELEASE_ASSET" -o "$tmp/$RELEASE_ASSET"
  (cd "$tmp" && echo "$sha  $RELEASE_ASSET" | sha256sum -c - && tar -xzf "$RELEASE_ASSET" && rm "$RELEASE_ASSET")
  mv "$tmp" "$RPM_DIR"
}

# Most releases change no package, so skip the download when all are installed.
packages_installed() {
  local name version release rest
  while IFS=$'\t' read -r name version release rest; do
    [[ $name != \#* ]] || continue
    [[ $(rpm -q --qf '%{VERSION}-%{RELEASE}' "$name" 2>/dev/null) == "$version-$release.fc45" ]] || return 1
  done <"$PACKAGES"
}

if [[ -z ${OMARCHY_RPM_DIR:-} ]] && packages_installed; then
  RPM_DIR=""
elif ! compgen -G "$RPM_DIR/*.rpm" >/dev/null; then
  rm -rf "$RPM_DIR"
  fetch_rpms
fi

# An existing install already has its migrations; a new one starts past them all.
FRESH_INSTALL=1
[[ ! -f /usr/share/omarchy/VERSION ]] || FRESH_INSTALL=0

echo "==> [1/5] Installing packages..."
runtime=(
  adwaita-cursor-theme adwaita-icon-theme alsa-utils bash-completion bat bc bluez brightnessctl btop
  dbus-tools dconf ddcutil eza fastfetch fcitx5 fcitx5-gtk3 fcitx5-gtk4 fcitx5-qt6 fd-find ffmpegthumbnailer
  fontawesome-fonts-all fontconfig foot fzf gawk git-core gnome-disk-utility gnome-keyring
  google-noto-color-emoji-fonts google-noto-sans-fonts grim gum gvfs-mtp gvfs-smb hicolor-icon-theme
  hostname ImageMagick inotify-tools inxi jetbrains-mono-fonts jq lazygit less libcanberra liberation-mono-fonts
  liberation-sans-fonts liberation-serif-fonts libnotify libsecret libxkbcommon-utils
  mesa-dri-drivers mesa-vulkan-drivers neovim pamixer perl-interpreter pipewire pipewire-alsa pipewire-utils
  plocate polkit procps-ng psmisc pulseaudio-utils python3 python3-dbus python3-gobject qrencode
  qt6-qt5compat qt6-qtdeclarative qt6-qtimageformats qt6-qtmultimedia qt6-qtquick3d
  qt6-qtquicktimeline qt6-qtshadertools qt6-qtsvg qt6-qtwayland ripgrep rsync slurp socat
  tesseract tesseract-langpack-eng tmux udisks2 unzip upower util-linux-script vim-enhanced
  wireplumber wl-clipboard wtype xdg-desktop-portal xdg-desktop-portal-gtk xdg-terminal-exec
  xdg-user-dirs xdg-utils xrandr yt-dlp zbar zip zoxide
)
# Where the machine already has one of two rivals, dnf must not be asked for the other:
# RPM Fusion's ffmpeg, PulseAudio, and power-profiles-daemon instead of tuned.
rpm -q --whatprovides /usr/bin/ffmpeg &>/dev/null || runtime+=(ffmpeg-free)
rpm -q --whatprovides pulseaudio-daemon &>/dev/null || runtime+=(pipewire-pulseaudio)
rpm -q --whatprovides ppd-service &>/dev/null || runtime+=(tuned-ppd)
command -v curl >/dev/null || runtime+=(curl)

if [[ -n $RPM_DIR ]]; then runtime+=("$RPM_DIR"/*.rpm); else echo "  Omarchy's own are already at the right versions."; fi
sudo dnf install -y --setopt=install_weak_deps=False "${runtime[@]}"

echo "==> [2/5] Installing Omarchy to /usr/share/omarchy..."
sudo mkdir -p /usr/share/omarchy/packaging/fedora
for dir in agents applications bin config default docs icons migrations migrations-fedora shell; do
  [[ ! -d $REPO_ROOT/$dir ]] || sudo rsync -a --chown=root:root --delete "$REPO_ROOT/$dir/" "/usr/share/omarchy/$dir/"
done
# Of install/, only what the desktop itself runs.
for f in install/helpers/{as-root,browser-policy}.sh install/user/first-run/welcome.sh install/fedora/first-login.sh \
  icon.png icon.txt logo.svg logo.txt version VERSION packaging/fedora/{pkg-map.tsv,extras.tsv,UPSTREAM}; do
  [[ ! -f $REPO_ROOT/$f ]] || sudo install -Dm644 "$REPO_ROOT/$f" "/usr/share/omarchy/$f"
done
# Omarchy hides the launcher entry Hermes makes for itself, in favor of its own package's.
# Fedora has no such package, so that entry is the only one.
sudo sed -i -E '/^(hermes|com\.nousresearch\.hermes)$/d' /usr/share/omarchy/default/omarchy/launcher.hides
# The compose key on Shift + Caps Lock, for Omarchy's session only: see omarchy-session.
sudo rsync -a --chown=root:root --delete "$REPO_ROOT/etc/xkb/" /usr/share/omarchy/xkb/
sudo install -m755 "$REPO_ROOT/install/fedora/compat/powerprofilesctl" /usr/share/omarchy/bin/powerprofilesctl
# Without --delete: the omarchy-themes packages put their media here too.
sudo rsync -a --chown=root:root "$REPO_ROOT/themes/" /usr/share/omarchy/themes/
sudo chmod -R a+rX /usr/share/omarchy
sudo chmod a+rx /usr/share/omarchy/bin/*

sudo install -Dm644 "$REPO_ROOT/default/fonts/omarchy/omarchy.ttf" /usr/share/fonts/omarchy/omarchy.ttf
sudo install -Dm644 "$REPO_ROOT/default/fontconfig/conf.avail/50-omarchy.conf" /usr/share/fontconfig/conf.avail/50-omarchy.conf
sudo ln -sf /usr/share/fontconfig/conf.avail/50-omarchy.conf /etc/fonts/conf.d/50-omarchy.conf
sudo install -Dm644 "$REPO_ROOT/icon.png" /usr/share/pixmaps/omarchy.png
sudo install -Dm644 "$REPO_ROOT/icon.png" /usr/share/icons/hicolor/256x256/apps/omarchy.png
sudo fc-cache -f >/dev/null 2>&1 || true

echo "==> [3/5] Adding Omarchy to the login screen's session menu..."
sudo ln -sf /usr/share/omarchy/bin/omarchy /usr/local/bin/omarchy
# Community plugins install their dependencies with pacman; translate those to dnf.
if [[ -e /usr/bin/pacman ]] || { [[ -e /usr/local/bin/pacman ]] && ! grep -q "Omarchy Fedora: pacman-to-dnf" /usr/local/bin/pacman; }; then
  echo "  Another pacman is installed; leaving it alone. Plugins that install packages may not work."
else
  sudo install -Dm755 "$REPO_ROOT/install/fedora/compat/pacman" /usr/local/bin/pacman
fi
sudo install -Dm755 "$REPO_ROOT/install/fedora/omarchy-session" /usr/local/bin/omarchy-session
sudo install -Dm644 "$REPO_ROOT/install/fedora/omarchy.desktop" /usr/share/wayland-sessions/omarchy.desktop
# Without this the shell refuses to lock the screen.
OMARCHY_PATH=/usr/share/omarchy PATH="/usr/share/omarchy/bin:$PATH" OMARCHY_INSTALL_USER="$TARGET_USER" /usr/share/omarchy/bin/omarchy-apply-lock
if command -v restorecon >/dev/null; then
  sudo restorecon -RF /usr/share/omarchy /usr/share/fonts/omarchy /usr/local/bin /usr/share/wayland-sessions /etc/pam.d /etc/fonts/conf.d
fi

echo "==> [4/5] Setting up $TARGET_USER's account..."
sudo -u "$TARGET_USER" env HOME="$TARGET_HOME" FRESH_INSTALL="$FRESH_INSTALL" OMARCHY_PATH=/usr/share/omarchy \
  PATH="/usr/share/omarchy/bin:/usr/local/bin:/usr/bin:/bin" bash -s <<'USER_SETUP'
set -e
cd "$HOME"
if (( FRESH_INSTALL )); then
  mkdir -p ~/.local/state/omarchy/migrations
  for migration in "$OMARCHY_PATH"/migrations-fedora/*.sh; do
    [[ ! -f $migration ]] || touch ~/.local/state/omarchy/migrations/"${migration##*/}"
  done
fi

# Someone else's Hyprland setup keeps its hyprland.conf; ours then lives beside it.
mkdir -p ~/.config/hypr
if [[ -f ~/.config/hypr/hyprland.conf && ! -f ~/.config/hypr/hyprland.lua ]]; then
  mkdir -p ~/.config/omarchy-hypr
  cp -a --update=none "$OMARCHY_PATH/config/hypr/hyprland.lua" ~/.config/omarchy-hypr/
  for f in "$OMARCHY_PATH"/config/hypr/*.lua; do
    [[ ${f##*/} == "hyprland.lua" ]] || cp -a --update=none "$f" ~/.config/hypr/
  done
else
  cp -a --update=none "$OMARCHY_PATH/config/hypr/." ~/.config/hypr/
fi
for cfg in foot ghostty btop fastfetch omarchy qtengine; do
  [[ -d $OMARCHY_PATH/config/$cfg ]] || continue
  mkdir -p ~/.config/"$cfg"
  cp -a --update=none "$OMARCHY_PATH/config/$cfg/." ~/.config/"$cfg/"
done

if (( ! FRESH_INSTALL )); then omarchy-migrate; fi
[[ -e ~/.local/state/omarchy/current/theme ]] || omarchy-theme-set tokyo-night || true
USER_SETUP

echo "==> [5/5] Checking..."
missing=0
for app in Hyprland quickshell folio hype monologue disktree omawrite omaview omacalc omasnap owed ttfx starship uwsm-app; do
  command -v "$app" >/dev/null || { echo "  MISSING: $app"; missing=1; }
done
(( ! missing )) || exit 1

echo
echo "Omarchy for Fedora $OMARCHY_VERSION (Omarchy $(<"$REPO_ROOT/packaging/fedora/UPSTREAM")) is installed."
echo "Log out, and pick Omarchy from the session menu on the login screen (the gear icon on GNOME's)."
