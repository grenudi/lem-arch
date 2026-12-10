# lem-arch - Lem for Arch Linux

[Lem](https://github.com/lem-project/lem), the Common Lisp editor and IDE, packaged for Arch Linux
(and CachyOS, Manjaro, ...) with [qlot](https://github.com/fukamachi/qlot), the Lisp library manager
its build needs and Arch does not carry. Both are served signed from `[grenudi]`, the shared pacman
repository of [grenudi/arch-repository](https://github.com/grenudi/arch-repository), so `pacman -Syu`
updates them with the rest of the system.

| Package | What it is | Upstream release |
|---|---|---|
| `lem` | `lem` opens a window (SDL2, upstream's default); `lem-ncurses` runs in a terminal | lem-project/lem v2.3.0 |
| `qlot` | `qlot`, project-local Lisp libraries | fukamachi/qlot 1.8.4 |

## Install

If `[grenudi]` is not in your `/etc/pacman.conf` yet, add it first; the lines are in
[grenudi/arch-repository's README](https://github.com/grenudi/arch-repository#use-it) (one key, trusted
once). Then:

```sh
sudo pacman -Sy lem
```

`lem` starts the window, `lem-ncurses` the terminal editor; both are in the applications menu (Lem, and
Lem (terminal)). Optional: `wl-clipboard` or `xclip` (the clipboard in `lem-ncurses`), `fd` (fuzzy file
search). On its first start for each user, Lem sets up its own Quicklisp in `~/.lem` (upstream's way,
for extensions); that needs the network once.

## How it is made

- **The packages.** [`packaging/arch/lem/PKGBUILD`](packaging/arch/lem/PKGBUILD) builds from Lem's
  release tag: qlot fetches the Lisp libraries Lem's `qlfile.lock` pins (each by git commit or by
  Quicklisp dist version), then upstream's own build scripts make two SBCL images, one per frontend.
  [`relocate.lisp`](packaging/arch/lem/relocate.lisp), loaded first, makes each image open its foreign
  libraries from `/usr/lib/lem/`, its fonts from `/usr/share/lem/sdl2/` and micros (for `M-x slime`)
  from `/usr/share/lem/micros/` instead of the build tree.
  [`packaging/arch/qlot/PKGBUILD`](packaging/arch/qlot/PKGBUILD) installs qlot's release, which carries
  its own libraries.
- **CI** builds qlot, then Lem with it, in a clean Arch container, and proves both in another
  ([`packaging/test/prove.sh`](packaging/test/prove.sh)): installed by pacman, `lem-ncurses` opening a
  Lisp, JSON, Markdown and YAML file and quitting on C-x C-c, `lem` opening its window on a virtual
  display and closing on C-x C-c, `qlot init` making a project.
- **Upstream watch.** Once a day, a newer release of Lem or qlot becomes a branch with the new `pkgver`,
  is built and proven by CI, and only then proposed as a pull request.
- **Release.** Merging a change to a package tags `NAME-v$pkgver-$pkgrel` and attaches its PKGBUILD;
  the [package conveyor](https://github.com/linux-package-distribution-oco/conveyor)'s `arch-release.yml`
  builds it in a clean container and attaches the package, unsigned, with its sha256. `[grenudi]` takes
  it from there, signs it with its one key and serves it.

## Not done here

What the AUR's `lem` and `lem-sdl2` leave to the person who builds them, this package answers for:
the paths Lem uses at run time - its foreign libraries, the SDL2 fonts, and micros, which `M-x slime`
loads into an external SBCL - are installed and the images point at them (a jump to the source of
Lem's own functions still names the build tree, which is not installed); `openssl-3` is a dependency (the `cl+ssl` that Lem v2.3.0's lock
pins opens `libcrypto.so.3`; Arch's `openssl` is 4), and both frontends are in one package. The
webview frontend (upstream's newer default) is not built: it is not in the v2.3.0 release.

## Licence

The files of this repository are 0BSD ([LICENSE](LICENSE)). Lem and qlot are MIT, by their authors;
their licences are installed with them.
