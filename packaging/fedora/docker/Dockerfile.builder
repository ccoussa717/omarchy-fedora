FROM fedora:45

RUN dnf -y --setopt=install_weak_deps=False install \
    gcc gcc-c++ make cmake ninja-build meson git patch file findutils unzip rpm-build python3 pkgconf-pkg-config \
    cargo rust nasm clang \
    # Hyprland and its libraries
    wayland-devel wayland-protocols-devel libdrm-devel mesa-libgbm-devel mesa-libEGL-devel mesa-libGLES-devel \
    libglvnd-devel libinput-devel libseat-devel systemd-devel libdisplay-info-devel hwdata hwdata-devel pixman-devel \
    cairo-devel pango-devel libxkbcommon-devel libxkbcommon-x11-devel libX11-devel libXcomposite-devel \
    libXcursor-devel libXfixes-devel libXrender-devel xorg-x11-proto-devel libxcb-devel xcb-util-devel \
    xcb-util-errors-devel xcb-util-image-devel xcb-util-keysyms-devel xcb-util-renderutil-devel xcb-util-wm-devel \
    lcms2-devel libcanberra-devel libei-devel libeis-devel lua-devel muParser-devel re2-devel readline-devel \
    sdbus-cpp-devel tomlplusplus-devel libuuid-devel glslang glslang-devel spirv-tools spirv-tools-devel \
    vulkan-headers vulkan-loader-devel file-devel libzip-devel libarchive-devel librsvg2-devel \
    libjpeg-turbo-devel turbojpeg-devel libwebp-devel libjxl-devel pugixml-devel libspng-devel iniparser-devel \
    libliftoff-devel giflib-devel libpng-devel \
    # Quickshell and Omarchy's Qt apps
    qt6-qtbase-devel qt6-qtbase-private-devel qt6-qtdeclarative-devel qt6-qtdeclarative-private-devel \
    qt6-qtwayland-devel qt6-qtsvg-devel qt6-qtshadertools-devel qt6-qtmultimedia-devel qt6-qtpdf-devel qt6-qttools-devel \
    cli11-devel pipewire-devel pam-devel polkit-devel jemalloc-devel dbus-devel pulseaudio-libs-devel \
    source-highlight-devel boost-devel mpv-devel libepoxy-devel ffmpeg-free-devel tesseract-devel libdeflate-devel \
    layer-shell-qt-devel extra-cmake-modules kf6-kcolorscheme-devel kf6-kconfig-devel kf6-kiconthemes-devel \
    fontconfig-devel scdoc python3-dbus python3-pyxdg \
  && dnf clean all

WORKDIR /work
