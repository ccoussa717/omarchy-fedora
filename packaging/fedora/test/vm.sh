#!/usr/bin/env bash
# Test the committed version in a throwaway VM, before anything is published.
#
#   vm.sh fresh      One-line install on a clean Fedora, then the checks
#   vm.sh update     The same, then `omarchy update` to a mock next release
#   vm.sh gnome      Beside GNOME: log in to Omarchy, then GNOME, from GDM
#
# On a machine that has to stay cool or responsive, cap it:
#   systemd-run --user -p CPUQuota=85% -p WorkingDirectory=$PWD packaging/fedora/test/vm.sh fresh
#
# Needs release.sh bundle to have run, and OF_VM_SEED: a directory holding the
# Fedora Cloud image, a cloud-init seed.iso and its id_ed25519 (user omarchy).
# KEEP=1 leaves the VM running.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SEED="${OF_VM_SEED:-$HOME/vms/omarchy-fedora-ci}"
WORK="${OF_VM_WORK:-$HOME/vms/omarchy-fedora-ci}"
mode="${1:?fresh, update or gnome}"
case $mode in
  fresh) port=2261 ;;
  update) port=2262 ;;
  gnome) port=2263 ;;
  *) sed -n '2,16p' "$0"; exit 1 ;;
esac
base=$(ls "$SEED"/Fedora-Cloud-Base-Generic-45-*.qcow2)
run="$WORK/$mode"
server_port=$((port + 100))
url="http://10.0.2.2:$server_port/omarchy-fedora"
version="$(git -C "$ROOT" show HEAD:VERSION)"
upstream="$(git -C "$ROOT" show HEAD:packaging/fedora/UPSTREAM)"
upstream=${upstream#v}

say() { echo "[$mode $(date +%T)] $*"; }
vm() { ssh -i "$SEED/id_ed25519" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o ConnectTimeout=20 -o ServerAliveInterval=15 -p "$port" omarchy@127.0.0.1 "$@"; }
omarchy() { vm "export OMARCHY_PATH=/usr/share/omarchy OMARCHY_RELEASE_REPO=$url XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=\$(ls -t /run/user/\$(id -u)/hypr 2>/dev/null | head -1) PATH=/usr/share/omarchy/bin:/usr/local/bin:\$PATH; $*"; }
wait_for() { local tries=$1; shift; for _ in $(seq "$tries"); do "$@" &>/dev/null && return; sleep 1; done; say "FAIL: timed out: $*"; return 1; }
type_password() { for key in $(sed 's/./& /g' <<<"$1") ret; do echo "sendkey $key"; sleep 0.2; done | socat - UNIX-CONNECT:"$run/monitor" >/dev/null; sleep 5; }
cleanup() {
  [[ ${KEEP:-0} != 1 ]] || return 0
  [[ -z ${server:-} ]] || kill "$server" 2>/dev/null || true
  [[ ! -f $run/vm.pid ]] || kill "$(<"$run/vm.pid")" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "$run"
rm -rf "$run/repo.git" "$run/assets"
git init -q --bare "$run/repo.git"
git -C "$ROOT" push -q "$run/repo.git" "HEAD:refs/heads/fedora" "HEAD:refs/tags/v$version"
git -C "$run/repo.git" symbolic-ref HEAD refs/heads/fedora
mkdir "$run/assets"
ln -s "$ROOT"/packaging/fedora/dist/*.gz "$run/assets/"
python3 "$ROOT/packaging/fedora/test/release-server.py" "$server_port" "$run/repo.git" "$run/assets" &
server=$!

rm -f "$run/disk.qcow2"
qemu-img create -q -f qcow2 -F qcow2 -b "$base" "$run/disk.qcow2" 60G
qemu-system-x86_64 -name "of-$mode" -enable-kvm -cpu host -smp 8 -m 8192 -machine q35,accel=kvm \
  -drive file="$run/disk.qcow2",if=virtio,format=qcow2 -drive file="$SEED/seed.iso",if=virtio,media=cdrom,readonly=on \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:"$port"-:22 -device virtio-net-pci,netdev=net0 \
  -device virtio-vga,xres=1920,yres=1080 -display none -monitor unix:"$run/monitor",server,nowait -serial file:"$run/console.log" -pidfile "$run/vm.pid" -daemonize
wait_for 300 vm true
vm 'cloud-init status --wait >/dev/null 2>&1; true'

# What another desktop shares with Omarchy in the home folder.
home="(cd; ls -d */; cat .config/user-dirs.dirs .config/gtk-3.0/bookmarks; md5sum .bashrc .bash_profile; ls -d .XCompose .claude .codex .agents; ls .local/share/keyrings
  xdg-mime query default x-scheme-handler/https; gsettings get org.gnome.desktop.wm.preferences button-layout) 2>/dev/null"
system="systemctl list-unit-files --state=enabled --no-legend | cut -d' ' -f1 | sort; systemctl get-default; sudo md5sum /etc/default/grub /etc/ssh/sshd_config; sudo find /boot -type f -not -path '*/grub2/grubenv' -printf '%p %s\n' | sort"
vm 'sudo dnf install -y -q --setopt=install_weak_deps=False xdg-user-dirs xdg-utils glib2 gsettings-desktop-schemas >/dev/null 2>&1; xdg-user-dirs-update; mkdir -p ~/.local/share'
omarchy "$home" >"$run/home-before" || true
grep -q "^Desktop/" "$run/home-before" || { say "FAIL: no home folder to compare with"; exit 1; }
if [[ $mode == gnome ]]; then
  say "installing GNOME"
  vm 'sudo dnf install -y -q --setopt=install_weak_deps=False gdm gnome-shell gnome-session-wayland-session gnome-control-center ptyxis >/dev/null 2>&1; sudo systemctl enable gdm; sudo systemctl set-default graphical.target; echo omarchy:omarchy | sudo chpasswd' >/dev/null 2>&1
fi
vm "$system" >"$run/system-before"

say "installing $version with the one-line installer"
vm "curl -fsSL $url/raw/install/fedora/boot.sh | OMARCHY_FEDORA_GIT_URL=$url OMARCHY_RELEASE_REPO=$url bash" >"$run/install.log" 2>&1 ||
  { say "FAIL: installer"; tail -25 "$run/install.log"; exit 1; }

failed=0
expect() {
  local what=$1 want=$2 got; shift 2
  got=$(omarchy "$*" 2>&1) || true
  # shellcheck disable=SC2053
  if [[ $got == $want ]]; then say "ok: $what"; else say "FAIL: $what: wanted '$want', got '${got:0:600}'"; failed=1; fi
}
vm "$system" >"$run/system-after"
if grep -vxFf "$run/system-after" "$run/system-before"; then say "FAIL: boot files, sshd or enabled services changed (above)"; failed=1; else say "ok: boot files, sshd and enabled services kept"; fi
say "newly enabled: $(grep -vxFf "$run/system-before" "$run/system-after" | tr '\n' ' ')"
expect "home folder left alone" "$(grep -v '^Downloads/$' "$run/home-before")" "$home | grep -v '^Downloads/\$'"

if [[ $mode == gnome ]]; then
  shot() { echo "screendump $run/$1.ppm" | socat - UNIX-CONNECT:"$run/monitor" >/dev/null; sleep 1; }
  # log_in SESSION PROCESS: GDM remembers the last session chosen; choose it there, then log in by hand.
  log_in() {
    vm "sudo mkdir -p /var/lib/AccountsService/users; printf '[User]\nSession=$1\nSystemAccount=false\n' | sudo tee /var/lib/AccountsService/users/omarchy >/dev/null; sudo systemctl restart accounts-daemon; sudo systemctl restart gdm"
    sleep 25; shot "gdm-$1"
    echo "sendkey ret" | socat - UNIX-CONNECT:"$run/monitor" >/dev/null; sleep 4
    type_password omarchy
    wait_for 60 vm "pgrep -u omarchy -x $2"
  }
  if log_in omarchy Hyprland && wait_for 60 omarchy 'omarchy-plugin-list --json | jq -e length'; then say "ok: GDM starts Omarchy"; else say "FAIL: GDM does not start Omarchy"; failed=1; fi
  sleep 8; shot omarchy
  expect "Omarchy picks its power profile" performance powerprofilesctl get
  omarchy omarchy-system logout || true
  if wait_for 30 vm "! pgrep -u omarchy -x Hyprland" && wait_for 30 vm "pgrep -f gdm-session-worker"; then say "ok: Log Out returns to GDM"; else say "FAIL: Log Out does not return to GDM"; failed=1; fi
  expect "nothing of Omarchy's stays in the user's environment" "" "systemctl --user show-environment | grep -E 'OMARCHY|HYPRLAND|qtengine|XKB_CONFIG'"
  expect "the power profile is back" balanced powerprofilesctl get
  if log_in gnome gnome-shell; then say "ok: GNOME still starts"; else say "FAIL: GNOME does not start"; failed=1; fi
  sleep 8; shot gnome
  expect "GNOME runs without Omarchy's settings" "" "tr '\\0' '\\n' </proc/\$(pgrep -u omarchy -x gnome-shell | head -1)/environ | grep -E 'OMARCHY|HYPRLAND|qtengine|XKB_CONFIG'"
  if (( failed )); then say "FAILED"; else say "PASSED"; fi
  exit $failed
fi

say "logging in to the desktop"
vm 'sudo mkdir -p /etc/systemd/system/getty@tty1.service.d
    printf "[Service]\nExecStart=\nExecStart=-/sbin/agetty --autologin omarchy --noclear %%I linux\n" | sudo tee /etc/systemd/system/getty@tty1.service.d/auto.conf >/dev/null
    printf "[[ \$(tty) == /dev/tty1 ]] && exec /usr/local/bin/omarchy-session\n" >>~/.bash_profile
    sudo systemctl daemon-reload; sudo systemctl restart getty@tty1'
wait_for 90 omarchy 'omarchy-plugin-list --json | jq -e length'

expect "version" "$upstream (Fedora port $version)" omarchy version
expect "packages match packages.tsv" "" "$(awk -F'\t' '!/^#/ { printf "[[ $(rpm -q --qf \"%%{VERSION}-%%{RELEASE}\" %s) == \"%s-%s.fc45\" ]] || echo %s; ", $1, $2, $3, $1 }' "$ROOT/packaging/fedora/scripts/packages.tsv")"
expect "no broken packages" "" "dnf -q check --dependencies 2>&1"
expect "no Omarchy file fails to load" "" "quickshell log -p /usr/share/omarchy/shell --newest 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'file:///usr/share/omarchy.*(Expected token|Unexpected token|not installed|unavailable|not a type)'"
expect "no migrations left, none from Arch" "" "omarchy-migrate --pending; ls ~/.local/state/omarchy/migrations | grep -vxF -f <(ls /usr/share/omarchy/migrations-fedora)"
expect "up to date" "Omarchy is up to date" omarchy-update-available
expect "pacman translator" "jq *" pacman -Q jq
expect "Omarchy knows what is installed" "yes no" "echo \$(omarchy-pkg-present imagemagick ffmpeg folio && echo yes) \$(omarchy-pkg-present gimp || echo no)"
expect "omarchy pkg add installs from Fedora" "cava*" "omarchy-pkg-add cava >/dev/null 2>&1; rpm -q cava"
expect "omarchy pkg add refuses what Fedora lacks" "*not available for Fedora: no-such-package*" "omarchy-pkg-add no-such-package"
expect "Hyprland finds its dialogs" "hyprland-dialog, part of hyprland-guiutils*" "hyprland-dialog --help | head -1"
expect "no warning about start-hyprland" true "hyprctl getoption misc:disable_watchdog_warning -j | jq -r '.bool // (.int == 1)'"
expect "no errors in Hyprland's configuration" "" "hyprctl configerrors | grep -v '^no errors' | grep ."
expect "first login finished" "ok active" "for _ in {1..30}; do omarchy-done check first-run-user && break; sleep 1; done; omarchy-done check first-run-user && echo ok \$(systemctl --user is-active omarchy-sleep-lock)"
sleep 5
expect "the lock before sleep stays running" "active 0" "echo \$(systemctl --user is-active omarchy-sleep-lock) \$(systemctl --user show -P NRestarts omarchy-sleep-lock)"
expect "the compose key option is known" "" "journalctl --user -b -t omarchy-session | grep 'Unrecognized RMLVO'"
# Only a program in the session on the screen may change the profile, so Hyprland starts it.
set_profile() { omarchy "hyprctl dispatch 'hl.dsp.exec_cmd(\"omarchy-powerprofiles-set autodetect $1\")' >/dev/null; sleep 3; powerprofilesctl get" 2>&1; }
expect "power profiles are listed" 3 "omarchy-powerprofiles-list | wc -l"
got="$(set_profile power-saver) $(set_profile balanced)"
if [[ $got == "power-saver balanced" ]]; then say "ok: power profiles change"; else say "FAIL: power profiles change: got '$got'"; failed=1; fi
expect "terminals accept the theme" "" "foot --check-config 2>&1; grep -q theme ~/.config/btop/themes/current.theme || echo btop"
expect "a terminal opens" ok "omarchy-launch-terminal >/dev/null 2>&1 & for _ in {1..20}; do hyprctl clients -j | jq -e 'any(.[]; .class | test(\"foot|terminal\"; \"i\"))' >/dev/null && { echo ok; break; }; sleep 1; done"
for app in folio omacalc omawrite; do
  expect "$app opens" ok "uwsm-app -- $app >/dev/null 2>&1 & for _ in {1..25}; do hyprctl clients -j | jq -e 'any(.[]; .class | test(\"$app\"; \"i\"))' >/dev/null && { echo ok; break; }; sleep 1; done"
done
omarchy "timeout 10 grim /tmp/desktop.png" || true
vm 'cat /tmp/desktop.png' >"$run/desktop.png" || true
omarchy "omarchy-menu >/dev/null 2>&1 & sleep 3; timeout 10 grim /tmp/menu.png; omarchy-menu >/dev/null 2>&1 &" || true
vm 'cat /tmp/menu.png' >"$run/menu.png" || true
omarchy "pkill -x folio; pkill -x omacalc; pkill -x omawrite; pkill -x foot" || true

vm "echo omarchy:omarchy | sudo chpasswd"
locked="omarchy-hyprland-session-locked && echo locked || echo unlocked"
omarchy omarchy-system-lock || true; sleep 3
expect "the screen locks" locked "$locked"
type_password wrong
expect "a wrong password does not unlock it" locked "$locked"
type_password omarchy
expect "the right password does" unlocked "$locked"
expect "sshd untouched" "active" systemctl is-active sshd
expect "SELinux on, and nothing of ours refused" "Enforcing" "getenforce; sudo ausearch -m avc,user_avc -ts boot 2>/dev/null | grep -iE 'omarchy|hypr|quickshell|owed'"

theme="cat ~/.local/state/omarchy/current/theme.name"
omarchy "omarchy-theme-set gruvbox" >/dev/null 2>&1 || true
expect "the theme changes" gruvbox "$theme"

if [[ $mode == update ]]; then
  next="${version%.*}.$(( ${version##*.} + 1 ))"
  say "publishing a mock $next and running omarchy update"
  mock="$run/mock"; rm -rf "$mock"
  git clone -q --branch fedora "$run/repo.git" "$mock"
  asset="omarchy-fedora-rpms-v$version-x86_64.tar.gz" next_asset="omarchy-fedora-rpms-v$next-x86_64.tar.gz"
  echo "$next" >"$mock/VERSION"
  sed -i "s/$asset/$next_asset/" "$mock/packaging/fedora/release.sha256"
  ln -s "$ROOT/packaging/fedora/dist/$asset" "$run/assets/$next_asset"
  git -C "$mock" -c user.name=t -c user.email=t@example.com commit -qam "Mock $next"
  git -C "$mock" tag "v$next"
  git -C "$mock" push -q origin fedora "v$next"
  expect "update offered" "omarchy-fedora $version -> $next" omarchy-update-available
  omarchy 'omarchy update -y' >"$run/update.log" 2>&1 ||
    { say "FAIL: omarchy update"; tail -15 "$run/update.log"; failed=1; }
  expect "updated" "$upstream (Fedora port $next)" omarchy version
  expect "up to date after updating" "Omarchy is up to date" omarchy-update-available
  expect "the theme survives an update" gruvbox "$theme"
  expect "old releases cleaned up" "v$next" "ls ~/.cache/omarchy-fedora"
  if grep -q "Downloading the packages" "$run/update.log"; then say "FAIL: downloaded packages that were already installed"; failed=1; else say "ok: unchanged packages not downloaded again"; fi
  expect "still our own Hyprland and Quickshell" "1 1" "echo \$(rpm -q --qf '%{EPOCH} ' hyprland quickshell)"
fi

if [[ -n ${PLUGIN_URLS:-} ]]; then
  say "plugins"
  vm 'sudo dnf install -y -q qt6-qtdeclarative-devel >/dev/null 2>&1'
  vm 'cat >plugins.sh' <"$ROOT/packaging/fedora/test/plugins.sh"
  vm 'bash plugins.sh' <"$PLUGIN_URLS" 2>&1 | sed "s/^/[$mode] /" || failed=1
fi

# This VM logs in again by itself, so look for the session that ended.
session=$(vm 'pgrep -o -x Hyprland')
omarchy omarchy-system logout || true
if [[ -n $session ]] && wait_for 20 vm "! kill -0 $session"; then say "ok: Log Out ends the session"; else say "FAIL: Log Out does nothing"; failed=1; fi
wait_for 90 omarchy "omarchy-plugin-list --json | jq -e length"
expect "the theme survives a new login" gruvbox "$theme"
# A crash while locked has to end the session, not leave a lock that only a text console opens.
session=$(vm 'pgrep -o -x Hyprland')
omarchy omarchy-system-lock || true; sleep 3
vm "kill -SEGV $session"
if wait_for 40 vm "! kill -0 $session" && wait_for 90 omarchy "omarchy-plugin-list --json | jq -e length"; then
  expect "a crash while locked ends the session" "unlocked 0" "echo \$($locked) \$(pgrep -cf -- '--safe-[m]ode')"
else
  say "FAIL: no session after a crash"; failed=1
fi

if [[ $mode == fresh ]]; then
  # Out again, with the machine as it was.
  vm 'sudo rm -r /etc/systemd/system/getty@tty1.service.d; sudo systemctl daemon-reload; sudo systemctl restart getty@tty1; cd ~/.local/share/omarchy-fedora && ./install/fedora/uninstall.sh --purge-packages' >"$run/uninstall.log" 2>&1 ||
    { say "FAIL: uninstall"; tail -15 "$run/uninstall.log"; failed=1; }
  expect "uninstall leaves nothing in the system" "" "ls -d /usr/share/omarchy /usr/share/wayland-sessions/omarchy.desktop /usr/local/bin/omarchy* /etc/pam.d/omarchy* 2>/dev/null; rpm -q hyprland quickshell omarchy-folio | grep -v 'not installed'"
fi
(( failed )) && say "FAILED" || say "PASSED"
exit $failed
