#!/bin/bash

# The Fedora port's own commands: the pacman translator, the updater's version
# check, and that upstream's Arch-only paths stay unreachable.

set -euo pipefail

source "$(dirname "$0")/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT
stub="$test_tmp/bin"
mkdir -p "$stub"
export OMARCHY_PATH="$ROOT"
PACMAN="$ROOT/install/fedora/compat/pacman"

cat >"$stub/rpm" <<'SH'
#!/bin/bash
pkg=${!#}
declare -A installed=([jq]=1.8.1-4.fc45 [qt6-qtmultimedia]=6.12.1-1.fc45 [git]=2.53.0-1.fc45)
if [[ $* == *"-qa"* ]]; then printf 'jq\njq(x86-64)\ngit\nlibjq.so.1()(64bit)\nqt6-qtmultimedia\n'; exit; fi
if [[ $* == *"-e --test"* ]]; then echo "jq is needed by (installed) omarchy-thing-1-1"; exit 1; fi
[[ -n ${installed[$pkg]:-} ]] || { echo "no package provides $pkg"; exit 1; }
echo "${installed[$pkg]}"
SH
cat >"$stub/dnf" <<'SH'
#!/bin/bash
if [[ $* == *repoquery* ]]; then printf 'zenity\ngolang\ngolang(x86-64) = 1.27\n'; exit; fi
echo "$*" >>"$TEST_DNF_LOG"
SH
printf '#!/bin/bash\nexec "$@"\n' >"$stub/sudo"
chmod +x "$stub"/*
export TEST_DNF_LOG="$test_tmp/dnf.log" PATH="$stub:$PATH"
: >"$TEST_DNF_LOG"

[[ $("$PACMAN" -Q jq) == "jq 1.8.1-4" ]] || fail "pacman -Q prints an Arch-style version" "$("$PACMAN" -Q jq)"
"$PACMAN" -Qq qt6-multimedia >/dev/null || fail "pacman -Q follows the package map"
! "$PACMAN" -Q zenity &>/dev/null || fail "pacman -Q fails for a missing package"
pass "pacman queries answer from rpm through the package map"

snapshot=$("$ROOT/bin/omarchy-pkg-fedora-snapshot")
grep -qx qt6-multimedia <<<"$snapshot" || fail "the snapshot has Arch names"
! grep -q '(' <<<"$snapshot" || fail "the snapshot leaves capabilities out"
[[ -z $(sort <<<"$snapshot" | uniq -d) ]] || fail "the snapshot names each package once"
pass "the menu sees installed packages by both names"

"$PACMAN" -S --needed --noconfirm go extra/zenity jq >/dev/null
[[ $(<"$TEST_DNF_LOG") == "install -y --setopt=install_weak_deps=False golang zenity" ]] || fail "pacman -S installs what is missing" "$(<"$TEST_DNF_LOG")"
: >"$TEST_DNF_LOG"
! "$PACMAN" -S zenity no-such-package 2>"$test_tmp/err" || fail "pacman -S fails for an unknown package"
grep -q "no-such-package" "$test_tmp/err" || fail "pacman -S names the unknown package"
[[ ! -s $TEST_DNF_LOG ]] || fail "pacman -S installs nothing when a package is unknown"
pass "pacman -S installs mapped packages, all or nothing"

! "$PACMAN" -Rns --noconfirm jq 2>"$test_tmp/err" || fail "pacman -R refuses to remove what others need"
grep -q "omarchy-thing" "$test_tmp/err" || fail "pacman -R names what would break"
[[ ! -s $TEST_DNF_LOG ]] || fail "pacman -R removed packages anyway"
for refused in "-U x.pkg.tar.zst" "-Scc" "-Dk" "-Fy"; do
  # shellcheck disable=SC2086
  ! "$PACMAN" $refused &>/dev/null || fail "pacman $refused is refused"
done
pass "pacman refuses what it cannot do safely"

awk -F'\t' '/^#/ { next } NF != 2 || $2 == "" { print; bad = 1 } seen[$1]++ { print; bad = 1 } END { exit bad }' "$ROOT/packaging/fedora/pkg-map.tsv" ||
  fail "pkg-map.tsv has two columns and no repeats"
pass "the package map is well formed"

printf '#!/bin/bash\nprintf "%%s" "$TEST_LATEST_URL"\n' >"$stub/curl"
chmod +x "$stub/curl"
export HOME="$test_tmp/home"
mkdir -p "$HOME" "$test_tmp/omarchy"
echo 0.1.1 >"$test_tmp/omarchy/VERSION"
check() { OMARCHY_PATH="$test_tmp/omarchy" TEST_LATEST_URL="$1" "$ROOT/bin/omarchy-update-fedora" --check 2>&1; }
[[ $(check https://x/releases/tag/v0.1.10) == "omarchy-fedora 0.1.1 -> 0.1.10" ]] || fail "a newer release is offered"
! check https://x/releases/tag/v0.1.1 >/dev/null || fail "the same release is not an update"
! check https://x/releases/tag/v0.1.0 >/dev/null || fail "an older release is not an update"
status=0; check https://x/login >/dev/null || status=$?
(( status == 2 )) || fail "a failed check is not taken for being up to date" "$status"
pass "the updater offers only newer releases of the port"

mkdir -p "$test_tmp/omarchy/migrations" "$test_tmp/omarchy/migrations-fedora"
echo 'touch "$HOME/arch-ran"' >"$test_tmp/omarchy/migrations/1.sh"
echo 'touch "$HOME/fedora-ran"' >"$test_tmp/omarchy/migrations-fedora/2.sh"
OMARCHY_PATH="$test_tmp/omarchy" "$ROOT/bin/omarchy-migrate" >/dev/null
[[ -f $HOME/fedora-ran && ! -f $HOME/arch-ran ]] || fail "only Fedora migrations run"
pass "Arch migrations never run on Fedora"

# Checking only for a missing pacman would take the Arch path with the translator installed.
! grep -rnE '! command -v pacman' "$ROOT/bin" "$ROOT/shell" || fail "distro checks must recognise the pacman translator"
! grep -rnF '@(|/usr/local/bin/pacman)' "$ROOT/bin" "$ROOT/shell" || fail "distro checks must recognise a real pacman on Fedora"
pass "distro checks recognise the translator and a real pacman"
! grep -rnE 'dpkg|apt-(get|cache|mark)|omarchy-(pkg-)?ubuntu' "$ROOT/bin" "$ROOT/shell" "$ROOT/install/fedora" || fail "something still calls apt"
pass "nothing is left of apt"
