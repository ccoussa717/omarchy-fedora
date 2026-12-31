#!/usr/bin/env bash
source "$(dirname "$0")/rpm-helper.sh"

built quickshell && exit
unpack quickshell "https://github.com/quickshell-mirror/quickshell/archive/$(pkg_field quickshell 5).tar.gz"
cmake_install -DDISTRIBUTOR=Omarchy -DCRASH_HANDLER=OFF -DCRASH_REPORTER=OFF -DINSTALL_QML_PREFIX=lib64/qt6/qml
install -Dm644 "$work/src/LICENSE" "$work/stage/usr/share/licenses/quickshell/LICENSE"
make_rpm quickshell "Toolkit for desktop shells in QtQuick, with Omarchy's patches" --requires qt6-qtsvg --requires qt6-qtwayland
