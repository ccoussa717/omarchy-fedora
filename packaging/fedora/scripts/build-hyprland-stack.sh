#!/usr/bin/env bash
source "$(dirname "$0")/rpm-helper.sh"

# hypr NAME SUMMARY [REPO]: a Hyprland project released as a plain vX.Y.Z tag.
hypr() {
  local name="$1" summary="$2"; shift 2
  if built "$name"; then use_rpm "$name"; return; fi
  unpack "$name" "https://github.com/hyprwm/$name/archive/refs/tags/v$(pkg_ver "$name").tar.gz"
  cmake_install
  [[ ! -f $work/src/LICENSE ]] || install -Dm644 "$work/src/LICENSE" "$work/stage/usr/share/licenses/$name/LICENSE"
  make_rpm "$name" "$summary" --install "$@"
}

hypr hyprland-protocols "Wayland protocol extensions for Hyprland"
hypr hyprwayland-scanner "Hyprland implementation of wayland-scanner"
hypr hyprutils "Hyprland utilities library"
hypr hyprgraphics "Hyprland graphics and resource utilities"
hypr hyprlang "Hyprland configuration language library"
hypr hyprcursor "Hyprland cursor format, library and utilities"
hypr hyprwire "Fast and consistent wire protocol for IPC"
hypr aquamarine "Light Linux rendering backend library, with Omarchy's patches"

if built hyprland; then use_rpm hyprland; else
  unpack hyprland "https://github.com/hyprwm/Hyprland/releases/download/v$(pkg_ver hyprland)/source-v$(pkg_ver hyprland).tar.gz"
  # As Omarchy's own package does.
  sed -i -e '/find_package.glaze/s/7\.\.\.<8 //' "$work"/src/{,hyprpm/,start/}CMakeLists.txt
  cmake_install -DCMAKE_SKIP_RPATH=ON -DNO_UWSM=OFF -DBUILD_TESTING=OFF
  rm -f "$work/stage/usr/include/hyprland/src/version.h.in"
  # The session this port installs is its own.
  rm -rf "$work/stage/usr/share/wayland-sessions"
  install -Dm644 "$work/src/LICENSE" "$work/stage/usr/share/licenses/hyprland/LICENSE"
  make_rpm hyprland "Dynamic tiling Wayland compositor, with Omarchy's patches" --install \
    --provides wayland-compositor --requires xorg-x11-server-Xwayland
fi

if ! built omarchy-hyprland-titlebars; then
  unpack omarchy-hyprland-titlebars "https://github.com/omacom/omarchy-hyprland-titlebars/archive/refs/tags/v$(pkg_ver omarchy-hyprland-titlebars).tar.gz"
  cmake_install
  # Omarchy loads it from this path on every distribution.
  so=/usr/lib/omarchy-hyprland-titlebars/titlebars.so
  if [[ ! -f $work/stage$so ]]; then
    found=$(find "$work/stage" -name titlebars.so -print -quit)
    install -Dm755 "${found:?titlebars.so was not built}" "$work/stage$so"
    rm "$found"
    find "$work/stage" -type d -empty -delete
  fi
  # A plugin only loads into the exact Hyprland it was built for.
  make_rpm omarchy-hyprland-titlebars "Titlebars for Omarchy's floating workspaces" \
    --requires "hyprland = $(pkg_field hyprland 4):$(pkg_ver hyprland)-$(pkg_rel hyprland)"
fi

hypr hyprtoolkit "Wayland-native GUI toolkit for Hyprland"
hypr hyprland-guiutils "Hyprland's dialogs"
hypr xdg-desktop-portal-hyprland "xdg-desktop-portal backend for Hyprland"
hypr hyprpicker "Wayland color picker"
hypr hyprsunset "Blue-light filter for Hyprland"
