#!/usr/bin/env bash
# Remove Omarchy. The other desktops, and everything in your home folder, stay.
#   uninstall.sh                    the session and its files
#   uninstall.sh --purge-packages   also the packages this port built
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

echo "==> Removing Omarchy..."
sudo rm -f \
  /usr/share/wayland-sessions/omarchy.desktop \
  /usr/local/bin/omarchy-session \
  /usr/local/bin/omarchy \
  /etc/fonts/conf.d/50-omarchy.conf \
  /usr/share/fontconfig/conf.avail/50-omarchy.conf \
  /usr/share/pixmaps/omarchy.png \
  /etc/pam.d/omarchy-lock-password \
  /etc/pam.d/omarchy-lock-fingerprint \
  /usr/share/icons/hicolor/256x256/apps/omarchy.png
if grep -q "Omarchy Fedora: pacman-to-dnf" /usr/local/bin/pacman 2>/dev/null; then
  sudo rm -f /usr/local/bin/pacman
fi

if [[ ${1:-} == "--purge-packages" ]]; then
  mapfile -t built < <(awk -F'\t' '!/^#/ { print $1 }' "$ROOT/packaging/fedora/scripts/packages.tsv" | xargs -n1 rpm -q --qf '%{NAME}\n' 2>/dev/null | grep -v 'not installed')
  (( ${#built[@]} == 0 )) || sudo dnf remove -y --no-autoremove "${built[@]}"
fi
sudo rm -rf /usr/share/omarchy /usr/share/fonts/omarchy
sudo fc-cache -f >/dev/null 2>&1 || true
echo "Done. Your settings are still in ~/.config and ~/.local/state/omarchy."
