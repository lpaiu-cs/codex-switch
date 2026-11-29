# Changelog

All notable changes to this project are documented here.

This project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
Release tags are `v<version>` (e.g. `v1.0.0`); `codex-switch.ps1 -Version` and
`codex-switch.sh --version` report the version of the copy you have.

## [Unreleased]

### Fixed

- **Started from inside Codex, a switch moved `auth.json` out from under a live Codex.**
  codex-switch never stops its own process or the shells it was started from, and it used to
  leave them out without a word. When one of them was Codex itself, that Codex was never stopped
  but the stop still reported success. This happens when a `codex` CLI session runs the script, or
  it is run from a terminal of the desktop app or by a runtime Codex runs commands in. The switch
  then moved `auth.json` while that process could still rewrite it in place on its next token
  refresh. Now codex-switch stops with an error that names the process, before anything is closed
  or moved. Close Codex, then run codex-switch from Explorer (Finder on macOS) or a separate
  terminal. `-Stop` / `--stop` refuse the same way instead of reporting a partial stop as success.
- **The `.cmd` launchers now reach you with CRLF line endings.** They were stored with LF only,
  so `git clone` and GitHub's **Code → Download ZIP** gave LF-only batch files, which cmd.exe
  misreads. `시작하기.cmd` ran its first line, then jumped into the middle of a later one and ran
  fragments of lines as commands. In an LF-only file `goto` can also miss a label that sits just
  past a 512-byte boundary. A new `.gitattributes` (`*.cmd -text`, `*.bat -text`) stores them byte
  for byte, whatever `core.autocrlf` the committer or the downloader has. Only the line endings
  changed.

### Added

- **`tools/test-detect.ps1`**: runs the real `Get-CodexProcesses` and `Stop-Codex` against fake
  process tables. The cases are: started from the desktop app's terminal, from a CLI session, from
  an npm install, by a Codex runtime, and from Explorer with Codex running elsewhere. Every stop
  action is stubbed out. `tools/test-codex-switch.sh` has the same cases for macOS.

## [1.1.1] - 2026-11-27

### Fixed

- **A switch could sit for ~1.5 minutes before Codex closed (Windows).** Since the November 2026
  Codex builds, the package also carries the Chrome / Edge extension's native host
  (`extension-host.exe`), which the browsers start inside the Codex package. When one was started
  while the 1.0.1 package shutdown (`Add-AppxPackage -Register -ForceApplicationShutdown`) was
  under way, Windows waited ~96 s for it, until it declared the host hung (`MoAppHang`), and only
  then closed Codex. codex-switch printed nothing in between, so the switch looked frozen. A Codex
  opened by hand during that wait still ran on the outgoing account's `auth.json`.
- **Windows relaunched Codex in the middle of every switch.** On the same builds the
  re-registration starts the app again the moment it returns, still on the outgoing account's
  `auth.json`. codex-switch then killed that fresh instance process by process, which is the kind
  of stop 1.0.1 had moved away from.
- Both are gone. The desktop app is now ended through the package lifetime API
  (`IPackageDebugSettings::TerminateAllProcesses`, the same kind of stop as Settings → Apps →
  Advanced options → Terminate). It ends every process of the package in ~0.1 s, including the app,
  its app-server, the browser native hosts and helpers. It waits on nothing, nothing is relaunched,
  and the next launch starts normally. Stopping a running Codex now takes about a second in all.
  That call answers success even for a package it did nothing to, so it is judged by what survives.
  If a package process is still standing after it, or a retry of the call fails, codex-switch falls
  back to the re-registration, and only then to per-process termination. The re-registration also
  remains the repair for a stalled launch.

### Added

- **`tools/test-stop.ps1`**: a self-check for that fallback order. It drives `Stop-Codex` through
  every way the package route can end (it works, it fails at once, it reports success while a
  process survives, the retry fails) against a throwaway process, with no Codex process touched.

### Changed

- `[stop] closing Codex...` is printed before Codex is closed, so a slow stop never looks frozen.
- The standalone `codex` CLI under `%LOCALAPPDATA%\Programs\OpenAI\Codex` (a link into
  `~\.codex\packages`) is matched by its path, not only by its file name.
- The package's new Windows service, `CodexSandboxService` (LocalSystem), is deliberately left
  running: a user cannot stop it, and it serves the command sandbox, not an account.
- macOS: unchanged apart from the version number.

## [1.1.0] - 2026-09-12

### Added

- **macOS support** — `codex-switch.sh`, the same tool with `--flags` instead of `-Flags`, sharing
  the profile store, the layout and the move-never-copy rule with the Windows script (which is
  unchanged). Nothing to install: bash, `plutil` and `base64` ship with macOS.
  - The desktop app is resolved by **bundle id `com.openai.codex`**. On macOS it installs as
    `ChatGPT.app` - the same file name the regular ChatGPT app (`com.openai.chat`) uses, and that
    one is never touched. Processes are also matched through `Codex Framework.framework`, so a
    second, older or relocated copy of the app is found wherever it lives, and its main process
    with it.
  - macOS has no MSIX container, so 1.0.1's package shutdown and wedged-launch repair have no
    counterpart here: every Codex process gets SIGTERM, so the app can flush its state, then
    SIGKILL if it is still standing ~2 s later, verified against the concrete PIDs as before.
  - Account e-mail / plan / refresh age are decoded from the `id_token` exactly as on Windows,
    using `plutil` and `base64` instead of PowerShell's JSON parser. Still no network call.
  - The profile store is `chmod 700`; Codex already writes `auth.json` as `0600` on Unix.
- **`tools/test-codex-switch.sh`** — self-check for the macOS build: stash / activate, the rollback
  when activation fails, the `id_token` decode, name validation and the keyring refusal, all
  against a throwaway `CODEX_HOME` with no process touched. A new macOS CI job runs it before a
  release is built, and fails the release if the two scripts declare different versions.

### Changed

- The release archive also carries `codex-switch.sh`. ZIP entries have no Unix mode bits, so from
  the archive it is started as `bash codex-switch.sh`; a clone keeps the executable bit.

## [1.0.1] - 2026-09-09

### Fixed

- **Codex would not start again after a switch.** Stopping the desktop app by killing its
  processes one by one (the claude-switch approach) races Windows' teardown of the app's MSIX
  container: the AppX runtime logs hundreds of failed "Destroyed Desktop AppX container" attempts,
  keeps the package marked as running, and every later activation yields a `ChatGPT.exe` that stays
  suspended with no window until the user signs out. The app is now shut down through the package
  deployment API (`Add-AppxPackage -Register -ForceApplicationShutdown`), which terminates the whole
  container in order in ~0.4 s; per-process termination is kept only for processes outside the
  container (terminal CLI sessions, the VS Code extension, npm installs).
- **Self-repair on a stalled launch.** After launching, codex-switch waits for the app to actually
  start (several processes with modules loaded). A lone suspended stub is treated as the wedged
  container state: the stub is removed, the package shutdown is run once more, and the launch is
  retried once. This also recovers machines left in that state by 1.0.0.

## [1.0.0] - 2026-09-08

First release. A sibling of [claude-switch](https://github.com/lpaiu-cs/claude-switch) for Codex,
redesigned around how Codex actually stores an account (see [docs/DESIGN.md](docs/DESIGN.md)).

### Added

- **Single-file profile switching.** A Codex profile is `auth.json` and nothing else: everything
  else under `CODEX_HOME` (sessions, sqlite thread index, memories, plugins, skills, config) is
  shared by the desktop app, the CLI and the VS Code extension and carries no account identity.
  Switching **moves** the live `%USERPROFILE%\.codex\auth.json` into `.codex-profiles\<outgoing>\`
  and the target's file back in. Sessions and settings are shared across accounts as a result.
- **Move, never copy.** The ChatGPT refresh token rotates on every use, so a stale copy is a dead
  login. The active profile's folder never holds an `auth.json`; a parked copy found there is
  kept as a dated `.bak` and the live file wins.
- **`-Stop`**: closes the Codex desktop app (MSIX, exe named `ChatGPT.exe`) and every
  `codex.exe` regardless of who started it - terminal sessions, the VS Code extension's
  app-server, node / node_repl / pwsh runtimes, sandbox helpers - matched by image path so the
  regular ChatGPT app (a different package with the same exe name) is left alone. The shell the
  script runs from is protected even when Codex spawned it.
- **Account identity in listings.** `-List`, `-Menu` and `-Status` decode the `id_token` JWT
  locally to show each profile's e-mail, plan and token freshness. No network, no quota.
- **Guards**: refuses to run when `config.toml` sets `cli_auth_credentials_store` to anything but
  `file` (the keyring slot is keyed by the `CODEX_HOME` path, so profiles would collide); profile
  name validation; cross-process lock with 5-minute stale recovery; rollback of a failed
  activation; the profile store is ACL-restricted to the current user because Codex sets no
  Windows permissions on `auth.json`.
- **CLI-only support.** If the desktop app is not installed the switch works the same and just
  skips the launch. `CODEX_HOME` is honoured; the store then lives at `<CODEX_HOME>-profiles`.
- Double-click helpers: `시작하기.cmd`, `menu.cmd`, `list.cmd`, `status.cmd`, `stop.cmd`,
  `1-main.cmd`, `2-work.cmd`; Korean manual `사용설명서.md`; release packaging and workflow ported
  from claude-switch.

### Not included (planned)

- `-Isolated` mode that also moves `sessions/`, `archived_sessions/`, `session_index.jsonl`,
  `thread_history_1.sqlite`, `state_5.sqlite`, `memories/` per profile for users who need thread
  history kept apart between accounts.

[Unreleased]: https://github.com/lpaiu-cs/codex-switch/compare/v1.1.1...HEAD
[1.1.1]: https://github.com/lpaiu-cs/codex-switch/releases/tag/v1.1.1
[1.1.0]: https://github.com/lpaiu-cs/codex-switch/releases/tag/v1.1.0
[1.0.1]: https://github.com/lpaiu-cs/codex-switch/releases/tag/v1.0.1
[1.0.0]: https://github.com/lpaiu-cs/codex-switch/releases/tag/v1.0.0
