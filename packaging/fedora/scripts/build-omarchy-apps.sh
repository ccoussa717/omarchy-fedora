#!/usr/bin/env bash
source "$(dirname "$0")/rpm-helper.sh"

github() { echo "https://github.com/$1/archive/refs/tags/${3-v}$(pkg_ver "$2").tar.gz"; }
docs() { # NAME: license and readme, wherever the project has them
  local f
  for f in LICENSE NOTICE COPYING; do [[ ! -f $work/src/$f ]] || install -Dm644 "$work/src/$f" "$work/stage/usr/share/licenses/$1/$f"; done
  [[ ! -f $work/src/README.md ]] || install -Dm644 "$work/src/README.md" "$work/stage/usr/share/doc/$1/README.md"
}

# qt_app NAME REPO SUMMARY ICON DESKTOP [make_rpm options]: Omarchy's Qt apps all build with bin/build.
qt_app() {
  local name="$1" repo="$2" summary="$3" icon="$4" desktop="$5"; shift 5
  built "$name" && return
  unpack "$name" "$(github "$repo" "$name")"
  (cd "$work/src" && ./bin/build)
  install -Dm755 "$work/src/build/$name" "$work/stage/usr/bin/$name"
  install -Dm644 "$work/src/$icon" "$work/stage/usr/share/icons/hicolor/scalable/apps/$name.svg"
  install -Dm644 "$work/src/$desktop" "$work/stage/usr/share/applications/$name.desktop"
  [[ ! -f $work/src/fonts/OFL.txt ]] || install -Dm644 "$work/src/fonts/OFL.txt" "$work/stage/usr/share/licenses/$name/OFL.txt"
  docs "$name"
  make_rpm "$name" "$summary" --requires hicolor-icon-theme --requires qt6-qtwayland --requires xdg-desktop-portal "$@"
}
qt_app hype omacom/hype "Markdown presentations with a visual slide editor" pkgbuild/hype.svg pkgbuild/hype.desktop \
  --requires /usr/bin/ffmpeg --requires qt6-qtmultimedia --requires source-highlight
qt_app monologue omacom/monologue "Theme-synced webcam recorder" pkgbuild/monologue.svg pkgbuild/monologue.desktop \
  --requires /usr/bin/ffmpeg --requires qt6-qtmultimedia
qt_app omawrite omacom/omawrite "Markdown writing app" pkgbuild/omawrite.svg pkgbuild/omawrite.desktop
qt_app omaview omacom/omaview "Picture viewer and media player" share/omaview.svg share/omaview.desktop \
  --requires /usr/bin/ffmpeg --requires qt6-qtmultimedia --requires wl-clipboard
qt_app omacalc omacom-io/omacalc "Calculator" pkgbuild/omacalc.svg pkgbuild/omacalc.desktop

if ! built disktree; then
  unpack disktree "https://github.com/tobi/disktree/releases/download/v$(pkg_ver disktree)/disktree-$(pkg_ver disktree)-$ARCH-linux.tar.gz"
  install -Dm755 "$work/src/disktree" "$work/stage/usr/bin/disktree"
  install -d "$work/stage/usr/share/applications"
  sed -e 's|@BINDIR@/||' -e "s|@VERSION@|$(pkg_ver disktree)|" "$work/src/disktree.desktop.in" >"$work/stage/usr/share/applications/disktree.desktop"
  install -Dm644 "$work/src/disktree.svg" "$work/stage/usr/share/icons/hicolor/scalable/apps/disktree.svg"
  docs disktree
  make_rpm disktree "Disk space treemap" --provides disktree-bin --requires vulkan-loader --requires libxkbcommon-x11
fi

if ! built omasnap; then
  unpack omasnap "$(github omacom/omasnap omasnap)"
  cmake_install
  docs omasnap
  make_rpm omasnap "Screenshot and annotation overlay for Hyprland" --requires tesseract-langpack-eng \
    --requires wl-clipboard --requires xdg-utils --requires qt6-qtwayland
fi

if ! built owe; then
  unpack owe "$(github omacom/owe owe)"
  meson setup "$work/build" "$work/src" -Dbuildtype=release -Dprefix=/usr -Dlibdir=lib64
  ninja -C "$work/build" -j "$JOBS"
  DESTDIR="$work/stage" ninja -C "$work/build" install
  install -d "$work/stage/usr/lib/systemd/user"
  sed 's|%h/.local/bin/owed|/usr/bin/owed|' "$work/src/systemd/owed.service" >"$work/stage/usr/lib/systemd/user/owed.service"
  install -Dm755 "$work/src/hooks/owe-idle" "$work/stage/usr/bin/owe-idle"
  install -Dm644 "$work/src/hooks/theme-set.d/10-owe-sync" "$work/stage/usr/share/owe/10-owe-sync"
  install -Dm644 "$work/src/config/config.toml" "$work/stage/usr/share/doc/owe/config.toml.example"
  docs owe
  make_rpm owe "Wallpaper engine for Omarchy" --requires /usr/bin/ffmpeg --requires socat
fi

if ! built qtengine; then
  unpack qtengine "$(github kossLAN/qtengine qtengine "")"
  cmake_install -DCMAKE_SKIP_INSTALL_RPATH=ON -DCMAKE_REQUIRE_FIND_PACKAGE_Qt6QuickControls2=ON -DBUILD_QT5=OFF \
    -DQT6_PLUGINDIR=lib64/qt6/plugins
  docs qtengine
  make_rpm qtengine "Qt 6 platform theme using KDE color schemes"
fi

if ! built omarchy-folio; then
  unpack omarchy-folio "$(github omacom/folio omarchy-folio)"
  cmake_install -DBUILD_TESTING=OFF
  # Folio refuses plugins that others could write to.
  chmod -R go-w "$work/stage/usr/share/folio"
  docs omarchy-folio
  # Fedora's own folio is an unrelated note-taking app that installs the same command.
  make_rpm omarchy-folio "Omarchy's file manager" --conflicts folio --requires hicolor-icon-theme --requires xdg-utils \
    --requires qt6-qtpdf --requires qt6-qtmultimedia --requires qt6-qtimageformats --requires qt6-qtwayland
fi

# rust_app NAME PROGRAM INSTALL_PATH SUMMARY
rust_app() {
  local name="$1" program="$2" path="$3" summary="$4"
  built "$name" && return
  unpack "$name" "$(github "omacom/$name" "$name")"
  (cd "$work/src" && cargo build --locked --release -j "$JOBS")
  install -Dm755 "$work/src/target/release/$program" "$work/stage$path"
  if [[ $name == ttfx ]]; then
    install -d "$work"/stage/usr/share/{bash-completion/completions,zsh/site-functions}
    "$work/src/target/release/ttfx" --print-completion bash >"$work/stage/usr/share/bash-completion/completions/ttfx"
    "$work/src/target/release/ttfx" --print-completion zsh >"$work/stage/usr/share/zsh/site-functions/_ttfx"
  fi
  docs "$name"
  make_rpm "$name" "$summary"
}
rust_app ttfx ttfx /usr/bin/ttfx "Terminal text effects"
rust_app omarchy-screensaver omarchy-launch-screensaver /usr/lib/omarchy-screensaver/omarchy-screensaver "Wayland screensaver for Omarchy"

if ! built starship; then
  # Fedora does not package it. This is the project's own static build.
  unpack starship "https://github.com/starship/starship/archive/refs/tags/v$(pkg_ver starship).tar.gz"
  fetch "https://github.com/starship/starship/releases/download/v$(pkg_ver starship)/starship-x86_64-unknown-linux-musl.tar.gz" "$CACHE_DIR/starship-bin-$(pkg_ver starship).tar.gz"
  echo "e37c84a07c3ed34da273934c2474380ddac1f1c67a6593051e8a938b04e3e168  $CACHE_DIR/starship-bin-$(pkg_ver starship).tar.gz" | sha256sum -c -
  install -d "$work/stage/usr/bin"
  tar -xf "$CACHE_DIR/starship-bin-$(pkg_ver starship).tar.gz" -C "$work/stage/usr/bin" --no-same-owner starship
  docs starship
  make_rpm starship "Cross-shell prompt"
fi

if ! built uwsm noarch; then
  unpack uwsm "$(github Vladimir-csp/uwsm uwsm)"
  meson setup "$work/build" "$work/src" -Dprefix=/usr -Duuctl=enabled -Dfumon=disabled -Duwsm-app=enabled
  DESTDIR="$work/stage" ninja -C "$work/build" install
  docs uwsm
  make_rpm uwsm "Universal Wayland session manager" --noarch --requires python3 --requires python3-pyxdg --requires python3-dbus
fi

if ! built omarchy-local-ai noarch; then
  unpack omarchy-local-ai "$(github omacom/omarchy-local-ai omarchy-local-ai)"
  share="$work/stage/usr/share/omarchy-local-ai"
  install -d "$share" "$work/stage/usr/bin"
  (cd "$work/src" && cp -a catalog.toml best.toml recipes runtimes reviews measurements "$share/")
  install -m644 "$work/src/agent_local.py" "$share/"
  install -m755 "$work/src/omarchy-local-ai" "$share/"
  ln -s /usr/share/omarchy-local-ai/omarchy-local-ai "$work/stage/usr/bin/omarchy-local-ai"
  docs omarchy-local-ai
  make_rpm omarchy-local-ai "Open models run locally for Omarchy's coding agents" --noarch --requires python3
fi

# theme_media NAME SUBDIR SUMMARY
theme_media() {
  local name="$1" subdir="$2" summary="$3" item theme
  built "$name" noarch && return
  unpack "$name" "$(github "omacom/$name" "$name")"
  for item in "$work"/src/*/*; do
    [[ -f $item ]] || continue
    theme=$(basename "$(dirname "$item")")
    install -Dm644 "$item" "$work/stage/usr/share/omarchy/themes/$theme/backgrounds/$subdir${subdir:+/}${item##*/}"
  done
  docs "$name"
  make_rpm "$name" "$summary" --noarch
}
theme_media omarchy-themes-backgrounds "" "Backgrounds for Omarchy's themes"
theme_media omarchy-themes-intros intros "Background intro videos for Omarchy's themes"
theme_media omarchy-themes-loops loops "Live backgrounds for Omarchy's themes"

if ! built omarchy-nerd-font noarch; then
  ver=$(pkg_ver omarchy-nerd-font) work="$BUILD_ROOT/omarchy-nerd-font"
  fetch "https://github.com/ryanoasis/nerd-fonts/releases/download/v$ver/JetBrainsMono.zip" "$CACHE_DIR/JetBrainsMono-$ver.zip"
  fonts="$work/stage/usr/share/fonts/omarchy-nerd-font"
  mkdir -p "$fonts" "$work/stage/usr/share/licenses/omarchy-nerd-font"
  unzip -q -o "$CACHE_DIR/JetBrainsMono-$ver.zip" JetBrainsMonoNerdFont-{Regular,Bold,Italic,BoldItalic}.ttf -d "$fonts"
  unzip -q -o "$CACHE_DIR/JetBrainsMono-$ver.zip" OFL.txt -d "$work/stage/usr/share/licenses/omarchy-nerd-font"
  chmod 644 "$fonts"/*.ttf
  make_rpm omarchy-nerd-font "JetBrains Mono Nerd Font, the four styles Omarchy uses" --noarch
fi
