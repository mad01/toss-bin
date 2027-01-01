# toss-bin, safe rm replacement for macOS

Swift CLI that moves files to `~/.Trash/my-trash/YYYY-MM-DD/` instead of deleting them. The shell wires `rm` to `toss-bin --safe-mode` (via the toss-bin recipe), so everyday deletes become recoverable trash moves with a system-path deny-list in front.

## Module layout

```
.
  Sources/
    toss-bin/
      main.swift        Argument parsing, toss(), validatePaths(), main dispatch
      Utilities.swift   CLI helpers (arguments, sudo revert, stderr printing)
    TossBinCore/
      Safety.swift      PathSafety — the deny-list and validate(). Edit built-in protected paths here.
      Config.swift      TossConfig + ConfigLoader — machine-local deny-list additions (YAML via Yams)
      TempOnly.swift    TempOnly: the fixed temp roots and the --temp-only containment check
      TempOnlyMove.swift  TempOnlyMove: the --temp-only move by file descriptor; TrashName
      Doctor.swift      Doctor: the read-only checks behind `toss-bin doctor`
      OperatingDoc.generated.swift  Codegenned from operating.md — never edit by hand
  Tests/TossBinTests/
    SafetyTests.swift   XCTest suite for PathSafety
    DoctorTests.swift   XCTest suite for Doctor (scratch homes and configs)
    TempOnlyTests.swift XCTest suite for TempOnly (fresh scratch dirs only)
    TempOnlyMoveTests.swift  XCTest suite for TempOnlyMove (fresh scratch dirs, scratch trash)
  operating.md          Agent-facing runtime doc, embedded via codegen (`toss-bin docs`)
  scripts/gen-operating-doc.sh  operating.md -> OperatingDoc.generated.swift
  scripts/temp-only-race.sh     races a --temp-only run against a parent swap (run by ./test; skips, not fails, when no swap lands mid-run)
  Package.swift         swift-tools-version 6.4, macOS 12+
  Makefile              build / test / test-integration / install / gen-operating-doc
  test                  Shell suite: builds a fresh binary, exercises --validate paths
  recipes/toss-bin/     ralph recipe: build/install plus the rm shell function
  .github/workflows/    ci.yml (make test, generated-file check, make build, llms.txt check, ci-ok) and release.yml
```

CI builds and tests on a macOS runner through the Makefile (`.github/workflows/ci.yml`). The one required check on pull requests to main is `ci-ok`; wait on its conclusion, not the full check list. Of the two test suites CI runs only `make test`: the shell suite (`make test-integration`) stays a local gate.

## Releases

release-please runs on every merge to main (`.github/workflows/release.yml`) with a single root package (`release-please-config.json`, `.release-please-manifest.json`). Conventional commits drive the bump; merging the release PR cuts a plain `vX.Y.Z` tag and GitHub Release. release.yml turns on auto-merge for the release PR, so it lands once `ci-ok` passes. The artifacts job then builds `toss-bin_vX.Y.Z_darwin_arm64.tar.gz` on a macOS arm64 runner, writes `checksums.txt`, signs it keyless with cosign (`checksums.txt.bundle`) and uploads all three. Never hand-edit `.release-please-manifest.json` or `CHANGELOG.md`. `bootstrap-sha` in the config names the 1.5.1 release commit: until this repo has a release of its own, it stops release-please from reading older commits. Every action in the workflows is pinned by full commit SHA; the repo allows only GitHub-owned actions, verified creators, `googleapis/release-please-action` and `sigstore/cosign-installer`.

Merging to main is the deploy: machines that consume the recipe pull main and rebuild on every `ralph up`, release tag or not. A change that breaks a working setup (a renamed or removed flag or config key) is a `feat!:` commit, and the PR body lists the steps a machine needs.

## How it works

Files land in `~/.Trash/my-trash/<YYYY-MM-DD>/`, so recovery is a Finder trip away. toss-bin only creates the dated directory when something actually gets trashed. Name conflicts get a counter appended (`file.1.txt`, `file.2.txt`, ...) rather than overwriting.

### Safe mode

`--safe-mode` runs every path through `PathSafety.validate()` before touching it. The deny-list blocks system roots (`/`, `/System`, `/usr`, ...), macOS metadata paths, and the home directory plus its standard folders (`~/Documents`, `~/Desktop`, ...), `~/.ssh`, `~/.config` and `~/code`. Files *inside* an exact-match entry still pass; a subtree entry blocks everything beneath it. `/usr/local` is exempt from the `/usr` tree block for Homebrew. The `rm` shell function always passes `--safe-mode`.

`~/.config/toss-bin/config.yaml` (override with `$TOSS_BIN_CONFIG`) can add machine-local protected paths on top of the built-ins — see Configuration. Extend-only by construction: `PathSafety.ExtraProtections` is additive and nothing in the config can unblock a built-in entry.

### Temp-only mode

`--temp-only` exists so an agent harness can allow exactly `toss-bin --temp-only ...` without a permission prompt. `main.swift` runs `TempOnly.locate()` plus the deny-list over every path and refuses the whole run (nothing trashed, exit 1, each offending path and the allowed roots on stderr) unless all pass. The roots are `/tmp`, `/var/tmp`, `~/.tmp`, `~/code/tmp` and the macOS real paths `/private/tmp`, `/private/var/tmp`; a root itself never passes. The two home roots are built on the resolved home with `.tmp` and `code/tmp` appended as written, so a symlink at either is judged by where it points. The check judges the real location: it expands a leading `~` against the account's home from the password database (not `$HOME`), resolves the parent chain with realpath(3) so `..` climbs from a symlink's target the way the kernel does, and keeps the final component as written so a link is judged where it lives. The flag counts anywhere before `--` and implies `--safe-mode`; `--dry-run` and `--validate` work with it. A folder needs no `-r` in this mode: the mode already refuses everything outside the roots and only moves to the trash, so the flag guards nothing there. Outside `--temp-only` a folder still needs `-r`, as with `rm`.

The move then goes through `tossTempOnly()` and `TempOnlyMove`, not `toss()`. It walks the real directory the check returned from `/` with openat(O_NOFOLLOW | O_DIRECTORY), the root's own real path included, and renames the entry from that directory fd into the trash directory fd with renameatx_np(RENAME_EXCL). A component swapped for a symlink after the check is refused, a name clash counts up instead of overwriting, and a cross-volume entry (EXDEV) is refused rather than copied. The trash directory is reached the same way: the home (as Foundation reports it, so `CFFIXED_USER_HOME` still redirects tests) is the trusted start and is resolved once with realpath(3), then `.Trash`, `my-trash` and the dated directory are created with mkdirat and opened with openat(O_NOFOLLOW | O_DIRECTORY). A symlink or non-directory at any of the three refuses the run before anything moves. Plain `toss()` still creates the trash with `FileManager`.

### rm compatibility

- Unknown flags are silently ignored so the `rm` wrapper can pass normal `rm` flags through without errors.
- `-h`/`-v` act as help/version only when they are the sole argument — `rm -v file` means verbose remove.
- An empty path is a missing file: an error, or nothing with `-f`. `toss()` checks it before building a URL, because `URL(fileURLWithPath: "")` is the working directory.
- `-d` without `-r` takes a directory only when it is empty.
- `.` and `..` are refused, same as `rm`.
- Symlinks are trashed as links: the link moves, the target is never touched. Safe mode validates a symlink by where the link lives, not what it points at.

## Configuration

Optional; toss-bin runs with the built-in deny-list when no file exists.

```yaml
# ~/.config/toss-bin/config.yaml
protected_paths:        # exact match — the path itself, contents still pass
  - /Volumes/backup
protected_trees:        # the path and everything under it
  - ~/code/archive
```

Entries take a leading `~`, trailing slashes are stripped, duplicates (including of built-ins) are harmless. A parent of a config entry is blocked too. Config-added trees get no `treeAllowList` exemptions: those carve-outs exist for built-in system trees only. A malformed config prints a warning to stderr and the run continues on built-ins alone, so a YAML typo never breaks `rm`. The config is read only when safe mode (including `--temp-only`), `--validate` or `doctor` runs.

## Build / install / test

```bash
make check              # build, test and llms: the gate
make build              # swift build --configuration=release
make test               # swift test (XCTest suite for TossBinCore)
make test-integration   # ./test — shell suite over --validate paths
make llms               # check that llms.txt covers the docs and its links resolve
make install            # install to ~/.local/bin/toss-bin + codesign resign
```

A change is done when `make check` passes after the last edit. Report its last lines and its exit code.

Installs to `~/.local/bin/`: that is the path the shell `rm` wrapper has always resolved `toss-bin` from.

## Commands

Single command: `toss-bin [flags] <path> [...]`

| Flag | What it does |
|------|---------------|
| `--safe-mode` | Block trashing protected system paths and home directory |
| `--temp-only` | Refuse the whole run unless every path sits strictly inside `/tmp`, `/var/tmp`, `~/.tmp` or `~/code/tmp`; implies `--safe-mode` |
| `--dry-run` | Print what would happen without doing anything |
| `--validate` | Check whether paths would be blocked; no file operations |
| `-r`, `-R`, `--recursive` | Allow trashing directories (`--temp-only` takes them without it) |
| `-d` | Allow trashing empty directories |
| `-f` | Suppress errors for nonexistent files (matches `rm -f`) |
| `--help`, `-h` | Usage (`-h` only as the sole argument) |
| `--version`, `-v` | Version (`-v` only as the sole argument) |
| `docs` | Print the embedded operating doc (only as the sole argument, so a file named `docs` stays trashable) |
| `doctor` | Check the config, the protected paths and the trash; read-only, exit 1 on a failure (only as the sole argument, like `docs`) |

## Gotchas

- **Runtime debugging lives in `operating.md`** (embedded via codegen,
  printed by `toss-bin docs`): safe-mode block messages, codesign/quarantine
  kills, trash recovery paths, version-skew checks. Keep those facts there,
  not here. Swift has no `go:embed`, so `scripts/gen-operating-doc.sh`
  regenerates `Sources/TossBinCore/OperatingDoc.generated.swift` before
  every `make build`/`make test`; the generated file is committed, and an
  XCTest asserts the constant carries the doc's heading.
- **Run both test suites before touching the deny-list.** `make test` covers `PathSafety` at unit level; `make test-integration` builds a fresh binary and exercises every blocked and allowed path end to end.
- **Don't hand-bump `VERSION` in `main.swift`.** The `// x-release-please-version` annotation lets release-please's generic updater manage it (`extra-files` in `release-please-config.json`); there is no ldflags injection for Swift.
- **Silently-ignored unknown flags are deliberate.** They keep the `rm` wrapper transparent. Don't "fix" argument parsing to reject them.
- **Config extends, never weakens.** There is deliberately no way to unblock a built-in deny-list entry from config; loosening the default net is a code change in `Safety.swift`, not a config edit. The config file itself is machine wiring and ships from the consuming repo when a machine wants one.
- **The temp-only roots stay in code, never config.** An allow rule for `toss-bin --temp-only` is safe only because the binary refuses everything else, and config is a file an agent could edit. Don't add a config key or env var that widens them.
- **Temp-only containment is physical, not lexical.** Don't swap realpath(3) for `standardizingPath` or `URL.resolvingSymlinksInPath()`: a lexical `..` passes `/tmp/link/../x` when the link points outside, and `resolvingSymlinksInPath()` strips `/private`. The all-or-nothing refusal is deliberate too: a caller never gets a half-done cleanup.
- **The temp-only move never takes a path string.** `moveItem`, `rename(2)` or any path-based call resolves the parents again at move time, and a process that can write /tmp can swap one for a symlink between the check and the move (`scripts/temp-only-race.sh` reproduces it: the old path-string move trashed nearly every outside file). Keep the fd walk and renameatx_np, and never add a copy fallback for EXDEV. The same holds for the destination: opening the trash by path, or creating it with `createDirectory`, follows a link planted at `~/.Trash/my-trash` or the dated directory, and the allow rule then creates files wherever the link points.
- **The integration suite never trashes into the real `~/.Trash`.** Every `./test` case that really moves a file runs through `toss_scratch` (a scratch home via `CFFIXED_USER_HOME`). The `--validate` cases for the real `$HOME` deny-list call `$TOSS` directly, because the redirect moves the home the deny-list sees.
- **The rm wrapper lives in the recipe, not in the binary.** `recipes/toss-bin/recipe.toml` ships `shell.functions.rm`; consuming machines get it through ralph. Its item keys carry ralph state, so never rename them (`recipes/toss-bin/CLAUDE.md`).

## See also

- `README.md`: usage reference, full protected-path listing, develop loop.
- `recipes/toss-bin/`: build/install recipe plus the `rm` shell function.
