# Changelog

Omarchy for Fedora has its own version numbers. Each entry names the
[Omarchy release](https://github.com/omacom/omarchy/releases) it is built on.

## 0.1.0 Beta (2026-12-30)

Based on Omarchy 4.6.3. First release, for Fedora 45 on `x86_64`. Tested in virtual machines, not yet on real hardware.

- Omarchy as a session beside GNOME or KDE, with its own Hyprland, shell, 24 themes and apps, in 35 packages.
- `omarchy update`, `omarchy pkg` and the menus work with `dnf`. Plugins that call `pacman` get the matching Fedora package.
- The login screen, bootloader, SELinux, `sshd` and your home folders are left as they are.
