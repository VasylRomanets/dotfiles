## Overview

Personal, macOS-only dotfiles repo — shell scripts and config files, applied to the live system via a small custom package manager (not GNU Stow or a framework). `require_macos` in `scripts/_lib.zsh` hard-exits on any non-Darwin `uname`.

The owner intends to try a Linux distro at some undetermined future point, and if that happens, the plan is to extend this single repo (matching how `chezmoi`/`yadm` handle multi-OS) rather than fork a separate one — not to maintain two repos. No Linux work is planned right now, and don't start any unprompted. What this means day to day: most of `packages/*/shell` and `packages/*/link` content has no OS dependency and should stay that way where it's free to do so; the genuinely macOS-only chokepoints are `scripts/macos.zsh`, the `cask` and `mas` entries in `Brewfile`, and the `/Applications/*.app` checks in `sync.zsh`.

## Commands

No build or test suite exists in this repo — there's nothing to "run tests" for; `dots lint` only parses the shell scripts. The relevant commands apply configuration to the actual machine:

```zsh
dots bootstrap            # ./scripts/bootstrap.zsh — full fresh-machine setup; asks before each step (the SSH key also signs commits)
dots sync [package...]    # ./scripts/sync.zsh — re-symlink/copy after adding or editing package files; the command you run after most changes. `-v` also lists unchanged files and hook output, `-n` only previews
dots unlink <package>...  # ./scripts/unlink.zsh — remove the named packages' symlinks (only links to this repo's files), `-n` previews
dots pull [-n]            # ./scripts/pull.zsh — fast-forward the repo (refuses on a dirty tree). A pull never touches links, it just suggests `dots sync` when package files were added/renamed/removed or a `copy/` file or sync hook changed
dots prune-symlinks [-n]  # ./scripts/prune-symlinks.zsh — remove orphaned symlinks left by renamed/removed package files (not run by sync); `-n` only lists them
dots setup-macos          # ./scripts/macos.zsh — apply the macOS `defaults write` settings only (bootstrap runs it too)
dots build-themes         # ./scripts/build-themes.zsh — regenerate every per-theme file from the schemes (needs only `python3`; see Theming)
dots lint [file...]       # ./scripts/lint.zsh — check the shell scripts without running them: zsh files with `zsh -n`, sh and bash files with ShellCheck (accepted exceptions are `# shellcheck disable=` comments in the scripts); run it after editing scripts
```

`dots` (`packages/bin/link/.local/bin/dots`) runs these scripts from any directory. It finds the repo through `$DOTFILES`, which `.zshenv` derives from its own symlink into the repo, and passes extra arguments on (`dots sync -v`). A fresh machine starts with `install.sh` at the repo root (`sh -c "$(curl -fsSL …/HEAD/install.sh)"`): it installs the Xcode Command Line Tools, clones the repo to `~/.dotfiles` (or pulls it), and runs `scripts/bootstrap.zsh`. `dots` itself exists only after the first sync.

`sync.zsh` behavior worth knowing:

- It prints one section per package, listing every link or copy it creates or changes (`[+]` new, `[~]` relinked or changed). A hook's output is hidden unless it fails. `-v` adds the unchanged files (`[=]`) and hook output, `-n` previews without changing anything.
- `dots sync atuin bat` syncs only those packages; named packages ignore the config file below.
- An optional per-machine `~/.config/dots/config.toml` (not in the repo) can hold `allow = ["atuin", "bat"]` (sync only these) and `deny = ["ghostty"]` (never sync these; deny wins over allow). A name that isn't a package is reported as a warning.
- To take a package off a machine that already has it, add it to `deny` and run `dots unlink <package>`. A denied package that is still linked is flagged in its section of the sync output, and every denied package is listed after the summary.
- The link targets come from `package_links` in `scripts/_lib.zsh`, shared by sync and unlink.
- It is idempotent and safe to re-run. It exits 1 when there were problems (a regular file where a link belongs, a failed link or copy, a failed hook) and 0 otherwise; warnings alone don't change the exit status. It needs `toml2json` and `jq` (installed by `bootstrap.zsh`) and exits early with an error if they're missing.

## Architecture

### Package structure

Each `packages/<pkg>/` directory is independent and can contain any of:

- `link/` — files mirrored via symlink into the target (default `~`), preserving relative path structure under `link/`.
- `shell/*.zsh` — symlinked into `$ZDOTDIR/source/` (i.e. `~/.config/zsh/source/`) and sourced by `.zshrc`'s loop over that directory. This is how a package hooks into the interactive shell (aliases, `eval "$(tool init zsh)"`, env vars).
- `copy/` — files copied (not symlinked) into `[copy].target`, keeping their paths under `copy/`. Only used when symlinking is impossible, e.g. a macOS-sandboxed Mac App Store app that resolves symlinks outside its container.
- `hooks/pre-sync.zsh` / `hooks/post-sync.zsh` — arbitrary setup steps beyond linking/copying (e.g. `yazi`'s `post-sync.zsh` runs `ya pkg install` to resolve plugins). Both run inside `sync.zsh`, only for packages that pass `[requires]`.
- `hooks/theme-changed.zsh` — the package's reaction to `theme`; `sync.zsh` symlinks it to `~/.local/share/theme/hooks.d/<pkg>.zsh` (see Theming).
- `theme-templates/` — inputs to `dots build-themes` (see Theming): the Mustache templates and their `config.toml`; `sync.zsh` ignores it.
- `sync.toml` — optional. Packages without one are always processed. Schema:
  ```toml
  [requires]
  command = "bat"  # gate on `command -v` — package skipped entirely if absent
  app = "Ghostty"  # gate on /Applications/Ghostty.app (or ~/Applications)

  [copy]
  target = "~/Library/..."
  ```

### `sync.zsh` per-package order

For each `packages/*/`: check `[requires]` (skip package entirely if command/app missing) → run `pre-sync` hook → symlink `link/**` and `shell/*.zsh` → copy `copy/**` → run `post-sync` hook. `link` and `shell` are independent and a package can have either, both, or neither.

### Theming

`theme` (`packages/theme/link/.local/bin/theme`) picks a theme slug, writes it to `~/.local/state/theme/current-theme.txt`, and runs every `~/.local/share/theme/hooks.d/*.zsh` with the slug — in parallel, so hooks must not depend on each other, and under a lock (`~/.local/state/theme/lock`) so an overlapping run stops with an error instead of waiting. Each theme-aware package reacts through its own `hooks/theme-changed.zsh` — `theme` doesn't know the packages exist. The hooks point each tool at the new theme without relying on shell reactivity: `current` symlinks (bat's `current.tmTheme`, micro's `current.micro`, cava's `themes/current`, which also gets a `SIGUSR1` so a running cava reloads its config; `SIGUSR2` would leave the old background), small generated files under `~/.local/state/theme/generated/` (fzf options, delta's `[delta]` block, vivid's `LS_COLORS`, lazygit's selection color), or a rewritten `theme.toml` plus `ya emit-to 0 app:theme` (yazi). The themes `theme` offers are the `colors/<slug>.env` files `dots build-themes` exports. `theme pick [dark|light]` opens the fuzzy picker on all themes or only the dark or light ones. `theme go dark`, `theme go light` and `theme toggle` jump to the current theme's counterpart, as listed by hand in `packages/theme/link/.local/share/theme/pairs.txt` (one pair of slugs per line; themes without a line have no counterpart).

**Source of truth.** One scheme per theme: `packages/theme/schemes/<slug>.toml`, a small subset of TOML (`[section]` headers and `key = "string"` lines). It has `name`, `variant` (`dark` or `light`) and `url` (the theme's homepage) and `description` (one sentence, shown by `theme info` and in the picker's preview; all required) on top, then three sections of `#rrggbb` colors: `[ansi]` (the terminal's 16 colors: `black`, `red` … `white`, then the same eight as `bright-*`, in ANSI order), `[ui]` (background, foreground, accent, selection, cursor, border, gutter, chrome, status and diff colors; `diff-added` and `diff-removed` normally equal the ANSI green and red, and differ only when a theme's red and green aren't distinguishable, like Hackerman's) and `[syntax]` (105 keys named like TextMate scopes, each listed explicitly with no inheritance). Everything else per theme is *generated* by `dots build-themes` (`scripts/build-themes.zsh`, which runs `packages/theme/tools/render-themes.py` for every package that has `theme-templates/config.toml`) and committed — don't edit those files by hand, edit the scheme or the template and rebuild. Generated: bat `.tmTheme` (in `themes/<slug>-generated.tmTheme`, unless a theme has its own, see below; also copied into each generated yazi flavor as `tmtheme.xml`), micro colorscheme (in `colorschemes/<slug>-generated.micro`, unless a theme has its own, see below), cava gradient, vivid theme, fzf options, lazygit selection color, yazi `flavor.toml` (in `flavors/<slug>-generated.yazi`), and `colors/<slug>.env` (values the hooks and `theme-preview` read, including `ANSI_0` to `ANSI_15`).

**Templates.** `theme-templates/config.toml` has one section per template file (`[tmtheme]` renders `tmtheme.mustache`) with an `output` path relative to the package, where `{{slug}}` is the scheme's file name. A template is plain text with `{{section.key}}` placeholders (`{{ui.accent}}`, `{{ansi.bright-red}}`, `{{syntax.constant.numeric}}`, `{{name}}`, `{{variant}}`); `{{ui.accent|nohash}}` drops the `#`. There are no sections or loops. A placeholder with no value, or a color that isn't `#rrggbb`, stops the build with the file and line.

**What a scheme can't express** is handled outside it, in templates and hooks: delta's added/removed tints are blended from `diff-added` and `diff-removed` in `packages/delta/hooks/theme-changed.zsh`, file-type colors are chosen in the vivid template, and bold/italic/underline are fixed in the bat template.

**Hand-written overrides.** A tool's file written by a theme's author can sit next to the generated one, and the build never touches it. Generated files are named `<slug>-generated…`; a hand-written one takes the plain `<slug>` name, and the hook uses it when it exists. `dots build-themes` deletes a generated file that a hand-written one shadows. To hand a theme back to its scheme, delete the hand-written file (or directory).

- **bat:** `packages/bat/link/.config/bat/themes/<slug>.tmTheme`. A `.tmTheme` names any scope while a scheme has only 105 syntax keys, so an upstream one is more precise. The bat hook, the delta hook and `theme-preview` use it, and yazi's previews get the same file as `tmtheme.xml`. Today: Catppuccin, Tokyo Night, Nord, Noctis, the Nightfox family and Coppernight.
- **yazi:** `flavors/<slug>.yazi`, used when it has a `flavor.toml`.
- **micro:** `colorschemes/<slug>.micro`. Today: the three Rosé Pine variants, ported from `rose-pine-micro`. The scheme still carries approximate syntax colors, which micro uses for themes without one.

**Adding a theme:** write `packages/theme/schemes/<slug>.toml` (copy a similar one, or `packages/theme/tools/tmtheme-to-scheme.py <slug> <file.tmTheme> <ghostty-theme-file> --credit <url> --description <text>` to extract one; its output is the whole scheme), add `packages/bat/link/.config/bat/themes/<slug>.tmTheme` if it has an upstream one, run `dots build-themes`, `dots sync` and `bat cache --build`. Ghostty is separate: a built-in theme named like the title-cased slug works as is (Nightfox, Rose Pine Moon, ...); otherwise add `packages/ghostty/link/.config/ghostty/themes/<slug>.ghostty` — a local file named after the slug is picked up by the hook automatically (and wins over a built-in of the same name). A built-in whose name isn't the title-cased slug (TokyoNight) needs a line in `packages/ghostty/hooks/theme-changed.zsh`.

### Local-override pattern for secrets/machine-specific values

Committed config files `include`/reference a sibling `*.local` file that is gitignored (`.gitignore`: `config.local`, `settings.local.json`) and never committed. `bootstrap.zsh` generates these interactively (git identity → `~/.config/git/config.local`, SSH key path → `~/.ssh/config.local`). Follow this pattern for any new secret or per-machine value instead of hardcoding it into a committed file.

### Shell startup chain

`.zshenv` (`packages/zsh/link/.zshenv`) sets `DOTFILES`, XDG_* dirs and `ZDOTDIR`, and is sourced for *every* zsh invocation (interactive, scripts, subshells) — keep it limited to genuinely global env vars. `.zprofile` (`packages/zsh/link/.zprofile`) loads next, for login shells only, and is where `PATH` is set instead of `.zshenv` — macOS's `path_helper` runs between the two, re-prepending system dirs ahead of anything `.zshenv` already exported, so a `PATH` entry only actually ends up in front of the system dirs if it's set in `.zprofile`. `.zshrc` sources the core config files, then `zsh-autosuggestions`/`zsh-syntax-highlighting`, then every `$ZDOTDIR/source/*.zsh` file — which is how each package's own `shell/*.zsh` actually gets loaded into a real shell session.

## Conventions

- **Guarding a package that might not be installed**: in `.zsh` files (anything under `shell/` or a zsh `hooks/*.zsh`), use zsh's native `(( $+commands[name] ))` — see `packages/fzf/shell/fzf-core.zsh` (guards `fd`, `eza`, `bat`, `atuin`, each with a fallback) and `packages/cowsay/shell/cowsay.zsh`. In POSIX `.sh` scripts (e.g. Claude Code hook scripts under `packages/claude/link/.config/claude/hooks/`), use `command -v name` instead, since these aren't zsh and must stay portable to whatever shell actually invokes them. Skip guarding tools confirmed to always be present (macOS system binaries, or the package's own binary in its own `shell/*.zsh` — that file is only symlinked in if the package itself was set up).
- **Invoking a script from a non-interactive/external-tool context** (a hook `"command"` in JSON config, etc.): use an absolute path (`/bin/sh`, not bare `sh`) and prefer resolving directories through whatever env var already governs them, with a fallback to the tool's real unconfigured default — e.g. `${CLAUDE_CONFIG_DIR:-$HOME/.claude}` rather than hardcoding `~/.config/claude`. Don't rely on `~` inside a shell parameter-expansion default (`${VAR:-~/path}`) — tilde does not expand there; use `$HOME` instead.
- **macOS defaults (`scripts/macos.zsh`)**: organized into `# --- Label ---...---` (80-char) section headers by feature area, one `defaults write` (or small group) per comment explaining *why*, not what. Settings that were deliberately considered but left off are kept as commented-out lines rather than deleted, so the option stays visible for later. Preserve this style when adding entries.
- **Comment style**:
  - *Section headers* (`# --- Label ---...---`, used in `Brewfile`, `scripts/macos.zsh`, and the zsh package's own files): always plain ASCII dashes — not Unicode box-drawing (`─`), which is reserved for actual visual art (the starship prompt, the fastfetch logo, README's directory tree) — always Title Case, exactly 80 characters wide, and followed directly by content with no blank line after the header. A blank line goes above a header when it isn't the first line of the file (separating it from the previous section); no blank line above it if it opens the file.
  - *Trailing/inline comments* (same line as code, Brewfile-alignment style, e.g. `brew "yazi"  # file manager`): lowercase start, fragment style, no period required — unless the first word is inherently capitalized on its own merits (a proper noun, a product/file name, an env var like `PATH`/`HOME`).
  - *Standalone comments* (their own line(s) above a command, `export`, function, etc.): follow PEP 8's block-comment rule — first word capitalized (same identifier exception as above), a complete sentence, ending in a period, even when it's a single short sentence — PEP 8 makes no brevity exception. A short bare category/step label (e.g. `# Errors`, `# Step 1`) isn't prose and is exempt from the period. A blank line separates a standalone comment (plus the line(s) it explains, as one semantic unit) from unrelated preceding code.
  - *File-top docblocks* (a prose description right after a shebang) are optional, and when present also follow PEP 8 (capitalized, complete sentences, periods).
  - Every file starting with a shebang gets a blank line right after it, before anything else.
