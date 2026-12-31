# Omarchy for Fedora 45

**Version 0.1.0 Beta**, based on Omarchy 4.6.3 · [Changelog](CHANGELOG.md) · [Releases](https://github.com/ccoussa717/omarchy-fedora/releases)

[Omarchy](https://omarchy.org) as one more desktop on the Fedora you already use. It appears in the session menu of your login screen, next to GNOME or KDE, and leaves both as they were.

This is the real thing: Omarchy's own Hyprland, shell, menus, themes and apps, built as Fedora packages. The `omarchy` command uses `dnf`.

![Omarchy on Fedora 45](docs/fedora/screenshots/desktop.jpg)

![Omarchy menu, file manager, calculator and terminal on Fedora 45](docs/fedora/screenshots/menu.jpg)

## Install

On Fedora 45 Workstation or another regular (not Atomic) edition, `x86_64`:

```bash
curl -fsSL https://raw.githubusercontent.com/ccoussa717/omarchy-fedora/fedora/install/fedora/boot.sh | bash
```

Then log out, choose **Omarchy** from the session menu (the gear on GNOME's login screen), and log in.

To read it before you run it: [boot.sh](install/fedora/boot.sh) fetches this repository, and [install.sh](install/fedora/install.sh) does the rest. The packages come from this repository's releases and are checked against [a pinned checksum](packaging/fedora/release.sha256). To build them yourself, with Docker:

```bash
git clone --branch fedora https://github.com/ccoussa717/omarchy-fedora.git
cd omarchy-fedora
./packaging/fedora/scripts/build-all.sh
./install/fedora/install.sh
```

## Beta: what has been tested

In clean Fedora 45 virtual machines: installing, logging in from GNOME's login screen and back, the menu, several apps, themes, the lock screen, updating, uninstalling, and 17 community plugins.

Not yet: real computers and their graphics cards (NVIDIA included), KDE, and suspend. If you try it, please [say how it went](https://github.com/ccoussa717/omarchy-fedora/issues).

## What it leaves alone

- Your login screen, GNOME, KDE, and an existing `~/.config/hypr/hyprland.conf`.
- The bootloader, kernel, initramfs and disk encryption. Omarchy's commands for those do nothing here.
- `sshd`, Tailscale, SELinux and the firewall.
- The power profile: Omarchy picks its own, and the old one returns when you log out.
- Your browser choice, keyring, `~/Desktop` and other home folders.

What it adds: its packages, `/usr/share/omarchy`, the session, fonts, two small files in `/etc` (`pam.d/omarchy-lock-password` for its lock screen and `fonts/conf.d/50-omarchy.conf`), and its settings in your home folder.

## Which Fedora port?

There is another good one, [whelanh/omarchy-fedora](https://github.com/whelanh/omarchy-fedora). It turns the machine into an Omarchy machine: login screen, boot splash, snapshots and more of Omarchy's apps, with nightly updates, on Fedora 44 and 45. Choose it if Omarchy is what you want the computer to be. Choose this one to add Omarchy beside a desktop you keep. Don't install both.

## Update

```bash
omarchy update
```

This installs the newest release of this port and your Fedora updates. An icon in the bar tells you when a release is out. It never restarts the machine by itself.

Quickshell, which draws Omarchy's bar and menus, is tied to the Qt series it was built with, 6.12. Qt fixes within it arrive as usual. Should Fedora 45 move to a newer series, `dnf` holds that back until a release here is built for it.

`omarchy version` prints both versions: `4.6.3 (Fedora port 0.1.0)`.

## Plugins

Plugins from [plugins.omarchy.org](https://plugins.omarchy.org) install the usual way:

```bash
omarchy plugin add https://github.com/28allday/Quattrolitaire --enable
```

Many call `pacman`. A small translator at `/usr/local/bin/pacman` turns the common forms into `dnf`, using [this list of names](packaging/fedora/pkg-map.tsv). A plugin that builds from the AUR, or needs Arch itself, will not work. Plugins are their authors' code and run without a sandbox, so add only those you trust.

## Not included

- Omarchy's installers for things Fedora does not package, such as Ghostty, may fail or do nothing. `foot` is the terminal.
- Fedora's own `folio`, a note-taking app, cannot be installed together with Omarchy's file manager of the same name.
- Omarchy's settings for specific laptops, which are made for its own kernel.

## Shortcuts

| Keys | |
| :--- | :--- |
| `Super + Space` | Omarchy menu |
| `Super + Return` | Terminal |
| `Super + K` | All shortcuts |
| `Super + Ctrl + T` | Themes |
| `Super + Esc` | Lock, log out, power |

## Remove

```bash
cd ~/.local/share/omarchy-fedora
./install/fedora/uninstall.sh                    # Omarchy itself
./install/fedora/uninstall.sh --purge-packages   # and the packages built here
```

Ordinary Fedora packages it installed stay, because something else may use them by now. So do your settings.

## Credits

[Omarchy](https://github.com/omacom/omarchy) is by DHH and its contributors, and this is an independent port, not affiliated with them. It grew out of [Omarchy for Ubuntu](https://github.com/ccoussa717/omarchy-ubuntu). [whelanh/omarchy-fedora](https://github.com/whelanh/omarchy-fedora) (MIT) was a useful reference for Fedora's package names.

Omarchy's manual is in [`manual/`](manual/), starting with [Getting Started](manual/02-getting-started.md). [Maintaining](docs/fedora/maintaining.md) describes how this port is built.

## License

MIT, like Omarchy. Each package carries its own license in `/usr/share/licenses`.
