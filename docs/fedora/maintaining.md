# Maintaining the Fedora port

The port has its own version (`VERSION`). `packaging/fedora/UPSTREAM` names the
Omarchy release it is built on. A new Omarchy release is a minor bump; fixes to
the port alone are a patch bump.

## Bringing in a new Omarchy release

`packaging/fedora/scripts/sync-upstream.sh check` says whether there is one, and
`prepare` puts our changes on top of it in a new worktree with a report of what
needs attention. Then:

1. Resolve the conflicts.
2. If the Hyprland stack or Quickshell changed, refresh `packaging/fedora/patches`
   from [omarchy-pkgs](https://github.com/omacom/omarchy-pkgs). Each folder's
   `series` file lists the patches in the order they apply.
3. Copy the new migrations that apply on Fedora into `migrations-fedora/`.
4. Add new base packages to `pkg-map.tsv` and `install/fedora/install.sh`.
5. Build with `build-all.sh`. Unchanged packages are reused.
6. Write the changelog entry, test in clean VMs (`test/vm.sh fresh` and `update`),
   and run `sync-upstream.sh finish`.

## When Fedora updates Qt

Quickshell uses private parts of Qt. Its package requires the Qt series it was
built with (6.12), so `dnf` keeps a newer series out until ours follows. Raise the
release number of `quickshell` in `packages.tsv`, rebuild the builder image without
Dockers cache, build, test and release. Do this soon: users wait for Qts fixes
until then. After a point update (6.12.1 to 6.12.2) nothing is held back, but run
`test/vm.sh fresh` once, because private parts may change there too.

## Releasing

```bash
./release.sh bundle     # packs the RPMs, pins their checksum; commit the result
./release.sh publish    # public: tag, release, then the fedora branch
```

The branch moves last, because installs read it.

## How the pieces fit

| File | Purpose |
| :--- | :--- |
| `packaging/fedora/scripts/packages.tsv` | The version of every package we build |
| `packaging/fedora/pkg-map.tsv` | Arch package names to Fedora ones |
| `packaging/fedora/extras.tsv` | Packages Fedora lacks, pinned to a checksum |
| `migrations-fedora/` | The only migrations that run on Fedora |
| `install/fedora/compat/pacman` | Turns plugins' `pacman` calls into `dnf` |
