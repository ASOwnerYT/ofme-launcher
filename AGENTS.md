# AGENTS.md

Notes for AI coding agents working on this repository.

## Project

`ofme-launch.sh` is a single Bash script that users copy next to a game's `.exe`.
It launches the game through Proton and handles OnlineFix/FreeTP fixes,
redistributable installs, Proton selection, and menu/Steam shortcuts.
`README.md` is the user-facing documentation.

Keep it a single file. Users drop it into a game folder, so there are no
modules to source, no install step and no build.

## Releases and updates

The script updates itself from GitHub releases at
https://github.com/ASOwnerYT/ofme-launcher. To publish a release:

1. Bump `OFME_VERSION` near the top of `ofme-launch.sh`. Keep the line exactly
   `OFME_VERSION="X.Y.Z"` with no comment after it; the updater reads it with `sed`.
2. Commit, then tag the commit `vX.Y.Z`, matching `OFME_VERSION`.
3. Create a GitHub release from the tag and attach `ofme-launch.sh`. The README
   install command downloads that attachment.

The updater finds the latest release by following the `/releases/latest`
redirect, then downloads `ofme-launch.sh` from the tag (`/raw/vX.Y.Z/...`).
It only installs the download if it passes `bash -n` and its `OFME_VERSION`
matches the tag, so a release whose tag and version disagree is never installed.

When changing the updater:

- Replace the script with `mv`, never by writing over it. Bash reads a script
  while running it, and overwriting the running file breaks it.
- A failed check or download must never stop the game from launching. Warn
  and carry on.
- Test it against a local HTTP server that imitates the GitHub URLs above,
  with `UPDATE_REPO` pointing at it, not against the real repository.

## Code style

The code is written for humans to read and edit first. Follow the existing style:

- `set -euo pipefail`, Bash 4.4+.
- The file is split into sections with `════` banner comments. CONFIGURATION is
  first and holds every user setting, each with a short comment.
- One small function per job, named for what it does (`select_proton`,
  `patch_fix_config`). `main()` at the bottom calls them in order and should
  read like a table of contents.
- Comments explain *why*, not what. Don't add comments that restate the code.
- Use `info`, `warn` and `die` for messages. Messages go to stderr; stdout is
  for values that functions return to callers via `$(...)`.
- Quote everything. Use `local` for function variables.
- Python is allowed only where Bash can't do the job safely (binary
  `shortcuts.vdf`, nested `installscript.vdf`, JSON). It goes in a commented
  heredoc inside a Bash function. `python3` is always available because Proton
  needs it.
- New user-facing behaviour gets a setting in CONFIGURATION or a command-line
  option, a `--dry-run` path, and a line in `README.md` if users need to know.

## Things that will bite you

- **Proton doesn't return exit codes.** `proton run` always exits 0. To get a
  Windows program's exit code, run it from a batch file that writes
  `%errorlevel%` to a file (see `run_command_line_in_prefix`).
- **Wine can swallow stdin.** Anything run through Proton inside a
  `while read` loop must get `< /dev/null` (`run_in_prefix` does this).
- **Paths with `&`.** `cmd` misreads them when starting a batch file, so
  temporary batch files go in `mktemp -d`, not the game folder.
- **Windows' 260-character path limit.** Very long paths make Windows
  programs fail with "file not found" (error 2). Keep test folders short.
- **`set -e` and `&&`.** `[[ cond ]] && action` as the *last* line of a function
  makes the function return 1 when `cond` is false. Use `if` there.
- **Steam rewrites `shortcuts.vdf` when it exits**, so Steam must be closed
  while editing it (`close_steam` / `reopen_steam`).
- **awk `-v` processes backslash escapes.** Pass Windows paths and registry
  keys through `ENVIRON` instead.
- Proton always puts the Wine prefix in a `pfx` folder inside
  `STEAM_COMPAT_DATA_PATH`, with its own files (`version`, `tracked_files`...)
  beside it. So `STEAM_COMPAT_DATA_PATH` is `.ofme/compat` (`COMPAT_DATA_DIR`),
  keeping Proton's files apart from ours, and the Wine prefix, with
  `system.reg`, is `.ofme/compat/pfx` (`PREFIX_DIR`).

## Testing

There is no test suite. Check changes like this:

1. `bash -n ofme-launch.sh`, and `shellcheck ofme-launch.sh` if it's installed.
2. Make a fake game folder somewhere with a short path: a copy of the script,
   any small `.exe` (Proton's `hostname.exe` from `files/lib/wine/x86_64-windows/`
   exits straight away), and whatever fix files or `installscript.vdf` you're testing.
3. Run it with `--dry-run` first, then for real.

Don't touch the user's real setup while testing:

- Set `STEAM_DIR` in `ofme-launch.conf` to a fake folder containing
  `userdata/<id>/config/localconfig.vdf` when testing `--add-to-steam`, and put
  a `pgrep` that exits 1 first on `PATH`, so the script doesn't close the real Steam.
- Set `XDG_DATA_HOME` to a temporary folder when testing `--add-to-menu`.
- Delete test prefixes afterwards; each one is several hundred MB.
