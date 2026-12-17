# scrub — reclaim the gigabytes your old projects are sitting on

[![CI](https://github.com/monsefknk/Scrub/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Scrub/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![macOS | Linux](https://img.shields.io/badge/macOS%20%7C%20Linux-lightgrey)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

Every project you've ever run leaves build output behind: `node_modules`, Rust's `target`, Swift's
`.build`, Xcode's DerivedData, Python virtualenvs, Gradle caches… On a laptop with a 256 GB disk, that
adds up fast. **scrub** finds all of it, in every ecosystem at once, in projects you haven't
touched lately, and moves it to the Trash. Everything it removes can be rebuilt with one command.

```
$ scrub
  1.4 GB  python     ~/code/ml-experiments/.venv                  idle 94 days
  812 MB  node       ~/code/old-portfolio/node_modules            idle 211 days
  640 MB  rust       ~/code/raytracer/target                      idle 63 days
  402 MB  xcode      Xcode: Weatherly                             idle 120 days
  174 MB  swift      ~/code/cli-toy/.build                        idle 45 days

3.4 GB reclaimable in 5 folders untouched for 30 days+. (scanned in 2.2 s)
Run again with --clean to move them to the Trash. Every one can be rebuilt (npm install, cargo build, …).
```

<!-- A short terminal recording goes here: docs/demo.gif -->

## Why another cleaner?

- `npkill` only knows `node_modules`. DevCleaner only knows Xcode. `cargo clean` works one project
  at a time. scrub covers **27 kinds of build output across 14 ecosystems** in one pass.
- It's **safe by construction.** A folder only counts when the file that proves what it is sits next
  to it: `target` needs a `Cargo.toml` or `pom.xml`, `build` needs a Gradle file, `deps` needs `mix.exs`.
  A folder that just happens to be called `build` is never touched.
- It's **age-aware.** "Idle" means the newest file in the project itself, with build output and `.git`
  ignored. Reinstalling dependencies or a background `git fetch` doesn't make a dead project look
  alive.
- It's **one self-contained binary** with no dependencies, for macOS (Apple Silicon and Intel) and Linux.

## What it finds

| Ecosystem | Folders (and the marker that must sit next to them) |
|---|---|
| Node | `node_modules`, `.next`, `.nuxt`, `.svelte-kit`, `.parcel-cache`, `.turbo` (package.json) |
| Rust | `target` (Cargo.toml) |
| Java / Maven | `target` (pom.xml) |
| Gradle | `build`, `.gradle` (build.gradle[.kts] / settings.gradle[.kts]) |
| Swift | `.build` (Package.swift) |
| Xcode (macOS) | each project's folder in `~/Library/Developer/Xcode/DerivedData` |
| CocoaPods | `Pods` (Podfile) |
| Python | any virtualenv (found by its `pyvenv.cfg`), `__pycache__`, `.pytest_cache`, `.mypy_cache`, `.ruff_cache`, `.tox` |
| Dart / Flutter | `.dart_tool` (pubspec.yaml) |
| Zig | `.zig-cache`, `zig-cache` (build.zig) |
| Elixir | `_build`, `deps` (mix.exs) |
| Haskell | `.stack-work` (stack.yaml) |
| Elm | `elm-stuff` (elm.json) |
| Terraform | `.terraform` |

## Install

With [Homebrew](https://brew.sh):

```bash
brew install monsefknk/tap/scrub
```

**Or download** the binary from the [latest release](https://github.com/monsefknk/Scrub/releases/latest):

```bash
# macOS (universal)
curl -L https://github.com/monsefknk/Scrub/releases/latest/download/scrub-macos-universal.tar.gz | tar xz
# Linux (x86_64)
curl -L https://github.com/monsefknk/Scrub/releases/latest/download/scrub-linux-x86_64.tar.gz | tar xz

sudo mv scrub /usr/local/bin/
```

## Usage

```bash
scrub                       # scan your home folder; list build output in projects idle for 30+ days
scrub ~/code ~/work         # scan specific folders
scrub --older-than 6m       # only projects untouched for six months (d, w, m, y)
scrub --all                 # every build folder, whatever its age
scrub --only node,rust      # limit to some ecosystems
scrub --clean               # move what's listed to the Trash (asks first)
scrub --clean --yes         # ... without asking
scrub --clean --delete      # delete permanently instead of using the Trash
scrub --json                # machine-readable output
```

On macOS, `--clean` uses Finder's Trash. On Linux it uses the freedesktop.org Trash
(`~/.local/share/Trash`), so GNOME Files, Dolphin and friends can restore it. Folders on another drive
than the Trash need `--delete`.

## How it works

- **Search:** a depth-limited walk that never descends into a match, so a `node_modules` inside a
  `node_modules` is counted once, as part of the outer one. It also skips `.git`, `~/Library` and hidden
  tool folders like `~/.vscode` or `~/.cursor`, whose own `node_modules` are *not* disposable.
- **Size:** allocated blocks (`st_blocks × 512`, like `du`) via `lstat`/`readdir`. Symlinks aren't
  followed, and files with several hard links count once, so a pnpm store isn't double-counted.
- **Age:** the newest modification time among the project's files, up to three levels deep and capped
  at 3,000 entries, so a huge project can't stall the scan.
- All filesystem code is plain POSIX, so macOS and Linux run the same logic. CI runs the tests on both.

```bash
swift test
```

The tests build real folder trees in a temp directory: markers, nesting, virtualenvs, hidden tool
folders, hard links, symlinks and the Trash.

## Build from source

```bash
git clone https://github.com/monsefknk/Scrub && cd Scrub
swift build -c release
.build/release/scrub --help
```

Requires Swift 6 (Xcode 16+ on macOS, or a [swift.org toolchain](https://www.swift.org/install/) on Linux).

## Roadmap

- [x] Homebrew tap: `brew install monsefknk/tap/scrub`
- [ ] Interactive picker (choose which folders to clean)
- [ ] More ecosystems: CMake build trees, Unity `Library`, Bazel output
- [ ] Windows support

## Known limitations

- **macOS:** the binary isn't notarized. If Gatekeeper blocks it, run
  `xattr -d com.apple.quarantine /usr/local/bin/scrub`.
- **macOS privacy:** scanning `~/Desktop`, `~/Documents` or `~/Downloads` may make macOS ask your
  terminal for access the first time.
- **Windows** isn't supported yet.
- "Idle" is based on modification times. A project you only *read* recently may still be listed.
  Check the list before `--clean --yes`.

## Contributing

New ecosystems are one line in `Rules.all` plus a test. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT © Monsef Kounka
