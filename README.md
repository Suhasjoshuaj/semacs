# semacs

A fast, small, readable Emacs config for daily professional development: Vim
keys (Evil), a real terminal (ghostel), tree-sitter, LSP, magit. Linux first;
Windows is supported from one removable file.

**Requires Emacs 31.1+** built with dynamic modules, tree-sitter and sqlite,
plus `git`, `ripgrep` and `fd` on your PATH. `SPC c h` (the doctor) tells you
what is present and what is missing.

**What was actually tested:** semacs is used daily on Linux and Windows
(Emacs 31.1). Every command described here was also run on Linux with the
real packages, in terminal Emacs (`emacs -nw`) and in a graphical frame.
Native compilation: tested on Windows (the modules run as native code).

---

## Quick start

1. Put this folder at `~/.config/emacs` (Linux) or `~/.emacs.d` (back up an
   old one first).
2. Run the installer from that folder. It installs everything the config
   uses, then the Emacs packages, the terminal's native module and the
   tree-sitter grammars, and ends with the `SPC c h` health report:
   ```
   bash install.sh          # Linux (apt, dnf or pacman; asks for sudo)
   install.cmd              # Windows (double-click works too; not as admin)
   ```
   Safe to run again: it skips whatever is present. Options:
   `--skip=rust,java` / `-Skip rust,java` leaves groups out (python, go,
   rust, java, cpp, fonts, extras); `--config-only` / `-ConfigOnly` does
   only the Emacs side; `--dry-run` / `-DryRun` shows what it would do.
   On Linux it checks for Emacs 31.1+ but does not install it.
3. Log out and in (Linux) or open a new terminal (Windows) for the PATH
   changes, then start Emacs.
4. `SPC c o` creates `local.el`, the one place for machine-specific settings:
   ```elisp
   (setq suhas/repo-root-candidates '("~/work" "~/code"))
   ```

| Installed | Linux | Windows |
|---|---|---|
| git, ripgrep, fd, C compiler | distro packages | Git for Windows (winget), Scoop, MSYS2 gcc if none |
| Node.js 20+ | official build in `~/.local` if the distro's is older | Scoop |
| TS/JS, YAML, Bash, JSON/CSS, Dockerfile, TOML servers, prettier | npm (no sudo) | npm |
| Python: pyright, black | npm, pipx | npm, pipx |
| Go 1.24+, gopls, delve | official build in `~/.local/go` if older | Scoop, `go install` |
| Rust: rust-analyzer, rustfmt | rustup | rustup (GNU toolchain: no Visual Studio needed) |
| Java: JDK 21, jdtls | distro JDK, jdtls in `~/.local/share` | Temurin 21 (Scoop), jdtls in `%LOCALAPPDATA%` |
| C/C++: clangd, clang-format | distro packages | MSYS2 if missing |
| direnv, aspell, graphviz, shfmt | distro packages | Scoop |
| Iosevka Nerd Font | `~/.local/share/fonts` | Scoop (nerd-fonts) |

Manual route instead: install `git`, `rg`, `fd` and a C compiler, start
Emacs (the first start downloads packages), `SPC c g` builds the grammars,
the first `SPC t t` offers the terminal module, `SPC c h` lists the rest.

---

## Layout

```
early-init.el        GC, package quickstart, frame chrome
init.el              loader only: settings -> (windows) -> local.el -> core -> modules
local.example.el     template for local.el (yours, gitignored)
KEYS.org             every key (SPC c k)
modules/
  settings.el        every knob and its default
  windows.el         ALL Windows-specific code (loaded on Windows only)
  core.el            packages, defaults, the leader keymap, shared helpers
  ui.el              theme, font, modeline (only package: gruber-darker theme)
  completion.el      vertico, orderless, marginalia, consult, embark, corfu, cape
  search.el          projects, find-anywhere, grep, recent files, speedbar
  evil.el            Vim layer, general key bindings
  window-mgmt.el     workspaces (perspective)
  buffer-nav.el      buffer cycling and toggle
  terminal.el        ghostel terminal panel
  lsp.el             eglot, flymake, yasnippet (server snippets)
  langs.el           tree-sitter modes, folding, dtrt-indent, per-language settings
  formatter.el       SPC e f, opt-in format on save
  devtools.el        editorconfig, direnv, spellcheck, debugger
  remote.el          TRAMP
  magit.el           magit, diff-hl
  forge.el           pull requests and issues
  org.el             org + org-roam
  doctor.el          health check, package snapshot
```

Switch a module off in `local.el`: `(setq suhas/modules (delete "org" suhas/modules))`.

On Windows, new files get LF line endings (existing files keep theirs);
program output (git, rg, compilers) is still read with CRLF detection.

**Dropping Windows later:** delete `modules/windows.el` and the single line in
`init.el` that loads it. No other file contains Windows code.

---

## Why it starts fast

- `package-quickstart`: one autoload file, and `package.el` itself is not
  loaded on a normal start.
- The modules load compiled (native code where Emacs has it). After you edit
  one, its source is loaded until a background Emacs has recompiled it,
  3 s after startup or after `SPC c r` (`M-x suhas/compile-modules`). They
  are also recompiled after any package install or upgrade, because compiled
  code holds the packages' macros (use-package, Evil).
- Nothing loads until it is needed. The completion UI, which-key, auto-revert,
  recent files and history switch on at the first keypress (or after half a
  second of idle time). Consult, magit, org, eglot, the terminal and the
  formatter load on first use.
- The login-shell PATH import (no package: the shell prints `env`) is cached
  in `env-cache.el` and only repeated when a shell startup file changes
  (`M-x suhas/env-refresh` forces it).
- Evil loads just after the first frame is drawn, not before it: the window
  appears sooner, and keys typed in that moment wait for it. With Vim keys
  off (`suhas/vim-mode-enabled`), Evil does not load at all.
- Keys are bound with Emacs's own `keymap-set`; `bind-key` and the
  Customize UI are never loaded.
- `*scratch*` starts in fundamental-mode, so no programming-mode machinery
  loads before you open a file.

Measured on the same machine and Emacs 31.1 (terminal frame, byte-compiled
packages, no native compilation), time until Evil is on and the editor is
ready: **about 0.50 s before, about 0.20 s now**. What remains is mostly Evil
(~0.08 s) and the theme (~0.03 s). On Windows (graphical frame), native-compiled
modules start in 0.28-0.35 s against 0.45 s for the uncompiled source.

For large files and long lines: bidirectional text scanning is off,
`so-long` is on, fontification is skipped while you type, and only Git is
probed as a version control system.

---

## Keys

**Every key, stock Emacs and Vim included, is in `KEYS.org` (`SPC c k`).**
The essentials:

`SPC` is the leader in normal/visual state, and also in dired and magit
buffers. **`C-c SPC` is the same leader everywhere else**
(insert state, the terminal, Vim mode off). Press it and wait: which-key
lists what follows.

**Vim states.** Normal, visual and operator keys are pure Vim. Insert state
types with Emacs keys (`C-a` `C-e` line start/end, `C-k` kill, `C-y` paste,
`C-w` cut the region or else the word before, `M-f` `M-b` words) but is
still Vim's insert state: `.` repeats it, counts
work (`3ihello`), one `u` undoes it, `ESC` goes back. In normal state `C-n`
/ `C-p` move a line (right after `p` / `P` they cycle the paste through older
kills), and `g ;` / `g ,` walk back and forth through your last edits (`` `. ``
jumps to the newest), built in, without the goto-chg package. Reading
buffers (help,
Info, compilation, grep, xref results, occur, `*Messages*`, man, the flymake
list, nov EPUBs) are in Emacs state with their own keys (`q` quit, `RET`
follow, `SPC` scroll, `n`/`p`, `g` re-run, Info's `l`/`u`); the leader there
is `C-c SPC`. dired, magit and the agenda keep their Emacs keys, with `SPC`
as the leader. The terminal sends every key to the program (see Terminal).

| Key | Action |
|---|---|
| `C-c ESC` / `C-x ESC` | Vim normal state from anywhere, also from a terminal's insert state |
| `C-c o` / `C-x o` | next window |
| `M-n` / `M-p` | line down / up everywhere (minibuffer: history; completion popup: candidates; terminal: leaves insert state first) |
| `C-.` | terminal commands (see Terminal) |

### Files, buffers, search
| Key | Action |
|---|---|
| `SPC SPC` | this workspace's buffers + recent files (`t` + space: terminals, `b` + space: all buffers) |
| `SPC f f` / `f s` / `f r` / `f d` | find file / save / recent / dired |
| `SPC f y` | copy `path:line` of point (or `path:from-to` of the region) |
| `SPC k` | kill buffer |
| `C-,` / `C-'` | next / previous file or dired buffer of this workspace (stable order, like tabs) |
| `C-;` | the buffer this window showed before |
| `C-c n` / `p` / `b` | the same three in terminal Emacs |
| `SPC s s` / `s i` | search this buffer / symbols in this file |
| `SPC s g` / `s G` | ripgrep in the project / in all repos |
| `SPC s f` | file by name in all repos (fd) |
| `C-x l` | sidebar: files and buffers (`?` lists its keys) |

### Projects and workspaces
A project is a folder with `.git`, or with an empty `.project` file
(`SPC p n` creates it). Repos under `suhas/repo-root-candidates` are found
automatically.

| Key | Action |
|---|---|
| `SPC p p` | switch project (opens its own workspace) |
| `SPC p f` / `p b` / `p d` / `p k` / `p r` | file / buffer / dired / kill buffers / query-replace in project |
| `SPC p c` / `p t` | build / run the tests from the project root (test command guessed from the build files, editable; per project: `suhas/test-command` in .dir-locals.el) |
| `SPC v n` / `v k` / `v r` | switch-or-create / kill / rename workspace |
| `SPC v l` / `v h` / `M-1`..`M-9` | next / previous / by number (creation order) |
| `SPC v b` / `v a` | buffers of this workspace / pull a buffer in |
| `SPC v s` / `v o` | save / restore all workspaces (also saved on exit and when idle) |

### Windows
`SPC w h/j/k/l` move, `w s` / `w v` split, `w q` close, `w o` only this,
`w =` balance, `w r` rotate. Pop-up buffers (help, results) reuse another
existing window instead of splitting again.

### Code
| Key | Action |
|---|---|
| `gd` / `M-.`, `M-,`, `M-?` | definition, back, references (with preview) |
| `SPC e a` / `e r` | code action / rename |
| `SPC e f` | format (language server if it can, else black/prettier/clang-format/...) |
| `SPC e n` / `e p` / `e l` | next / previous diagnostic / list |
| `SPC d d` `b` `c` `n` `i` `o` `r` `q` | debugger (dape) |
| `M-x compile` | builds; output is coloured and jumps to the first error |

### Git
| Key | Action |
|---|---|
| `SPC g s` / `g l` / `g b` / `g r` | status / log / blame / all repos |
| `]c` / `[c` | next / previous changed hunk |
| `SPC g h` / `g x` | show hunk diff / revert hunk |
| `SPC g f` / `N` | forge (PRs, issues; needs a token in `~/.authinfo.gpg`, see `modules/forge.el`). Loads on first use |
| `SPC g y` | copy a GitHub / GitLab / Bitbucket link to this line or region |
| `SPC g m ...` | merge conflicts: `n`/`p` next/previous, `u`/`l` keep upper/lower, `a` both, `e` ediff, `f` next conflicted file |

Magit buffers use magit's own keys (`s` stage, `u` unstage, `k` discard,
`c c` commit, `P` push, `F` pull, `q` quit and restore the layout, `?` for
everything). `k` does nothing there, so a Vim-habit `k` never discards.
In the commit message buffer `:wq` commits and `:q` aborts.

### Config
| Key | Action |
|---|---|
| `SPC c k` | the key cheat sheet (`KEYS.org`) |
| `SPC c o` / `c e` / `c r` | open `local.el` / any config file / reload |
| `SPC c h` | doctor |
| `SPC c g` | build missing tree-sitter grammars |
| `SPC c s` / `c d` | snapshot package versions / show drift from the snapshot |
| `SPC c v` / `C-c v`, `SPC c l` | Vim keys on/off globally, in this buffer |
| `SPC u t` / `u n` / `u p` | theme menu / next / previous (remembered) |
| `SPC l w` | toggle line wrap |

Org: `SPC o ...` (in `KEYS.org`).

---

## Terminal

One panel, below or on the right. Every terminal buffer appears there, no
matter how it is shown. Each workspace has its own terminals; a new one starts
in the project root as `*term:PROJECT*`. The prompt is your shell's own.

**Coloured prompt.** Git Bash's prompt is coloured already. On
Debian/Ubuntu the stock `~/.bashrc` only colours it when `TERM` ends in
`-256color`, and ghostel reports `xterm-ghostty`, so the prompt is as white
as what you type. Uncomment one line in `~/.bashrc`:
`force_color_prompt=yes`. (Any other shell: colour it in its own config.)

`C-.` works in every state, inside terminals too (`SPC t` is the same map;
terminal Emacs: `C-c SPC t`):

| Key | Action |
|---|---|
| `` C-` `` / `C-c t` / `C-. t` | go to the terminal; from the terminal, hide the panel |
| `C-. n` | new terminal (asks for a name) |
| `C-. l` / `C-. h` / `C-. s` | next / previous / pick by name |
| `C-. r` / `C-. k` / `C-. K` | rename / kill / kill all in this workspace |
| `C-. p` | panel below or right |
| `C-. y` | paste the region (or `path:line`) into the terminal and go there |
| `C-. a` | jump to the terminal that asked for attention |
| `C-. e` | edit the input in a buffer (bash, Claude Code) |

Inside the terminal **every key goes to the program, ESC included**, as in
any terminal emulator. So Claude Code, other coding agents, vim, lazygit and
the rest work without special handling.

| Key (while typing in the terminal) | Action |
|---|---|
| `C-c ESC` / `C-x ESC` | Vim normal state: move, search, yank; `i` / `a` to type again |
| `C-c SPC` | the leader |
| `C-y` / `M-y` | paste from your kill ring / an older kill |
| click | moves the cursor there (on the line you are typing; in Claude Code, on any row of its input box) |
| `C-u` | goes to the program: clears the line |
| mouse drag | selects and copies (plain text); middle-click pastes |
| `C-c C-t` | copy mode (frozen view) |
| `C-c C-c` | send Ctrl-C |
| `M-1`..`M-9` | switch workspace |
| `C-c C-r` | ESC to the other side in this one terminal (in Claude Code: to Vim normal state); again: back to auto |

**Editing what you type.** A shell owns its command line and edits one
line at a time: to it, Up/Down mean history. So at a shell prompt the cursor
never moves across lines (that is what used to drop pastes into a history
entry). Claude Code's input box is a real multi-line editor, and there every
line is editable with Vim keys (`i` `a` `I` `A` `x` `dd` `dj` `p` on any line);
the cursor is driven there and never leaves the box. Pasting works as in a
file: `p` / `P` at the cursor, then `C-p` / `M-y` for older kills; `p` on a
selection replaces it; `yy` copies a whole line even where the terminal
wrapped it. For long input, edit it
in a real buffer: `C-. e` (bash and Claude Code). `C-c C-c` (or `:wq`) sends it back, `C-c C-k` aborts. Anything a
program opens with `$EDITOR` (`git commit` and the like) opens in this Emacs
the same way.

Prefer ESC to mean "Evil normal state" at a shell prompt? Set
`(setq suhas/terminal-escape 'auto)` in `local.el`.

A file opened while you stand in the panel appears in an editing window; the
panel is never replaced. When a shell exits, its buffer and the panel close.

### Working with coding agents

Nothing is specific to one agent; it is the terminal plus a few editor habits:

- Run the agent in a terminal (`C-. n`, name it, start the CLI).
- Files it edits **reload in your buffers** by themselves: the ones on
  screen at once, the rest as soon as you pause (or when you show them), so
  an agent rewriting many files never makes typing stutter.
- Review: fringe marks show what changed; `]c` / `[c` walk the hunks,
  `SPC g h` shows one, `SPC g x` reverts one, `SPC g s` is the whole picture.
- Give it context: `C-. y` pastes the selected code or the `path:line`
  under the cursor into its prompt. `SPC f y` copies the reference instead.
- Know when it needs you: a bell from a terminal you are not looking at shows
  a message, and programs that report their status (blocked, done, failed)
  show an indicator in the modeline. `C-. a` jumps there.
- Claude Code started from these terminals draws **inline**
  (`suhas/terminal-agent-inline`): the whole conversation is buffer text, so
  `k`, `gg`, `/`, `SPC s s` and copying reach all of it. `/tui fullscreen`
  inside Claude Code switches one session back.
- Long prompts: `C-. e` (or `Ctrl+G`) opens Claude Code's input in an Emacs
  buffer.
- Several agents at once: `SPC p w` starts a task: a branch and a git worktree
  beside the repo (`REPO.worktrees/TASK`), its own workspace, and a terminal
  there running `claude` (`suhas/agent-command`). Agents never touch each
  other's files. `SPC g d` reviews everything the task changed (commits and
  uncommitted edits) in one magit diff; `SPC p W` removes the worktree when
  you are done (the branch stays, to merge).

---

## Languages

Tree-sitter modes for Python, JS, TS, TSX, JSON, CSS, HTML, C, C++, CMake, Java,
C#, Rust, Go, Bash, Lua, Ruby, PHP, Elixir, YAML, TOML and Dockerfile;
markdown-mode for Markdown. In every language: folding (`za`, `zM`, `zR`),
`gc` to comment, camelCase-aware word movement, and the file's own
indentation kept when the project has no `.editorconfig` (dtrt-indent).
Language-server completions fill in function arguments as placeholders
(yasnippet; `TAB` jumps to the next one). LSP through
Eglot, which already knows each language's usual server: install the server
and it starts when you open a file (local files only; it never complains
more than once per language when a server is missing).

```bash
npm i -g pyright typescript-language-server typescript yaml-language-server bash-language-server
rustup component add rust-analyzer
go install golang.org/x/tools/gopls@latest
sudo pacman -S clang        # clangd
```

### Tree-sitter and ABI versions

A tree-sitter mode needs a compiled grammar, and a grammar only loads if its
ABI version is one your Emacs's tree-sitter library accepts. Fetching "the
latest" grammar is how this goes wrong. This config:

- builds only the revisions **Emacs 31 itself pins** for its modes
  (`SPC c g`), which already account for older libraries;
- **loads every grammar after building it**, and deletes one that the library
  rejects;
- switches a tree-sitter mode on **only when its grammar file exists**, so
  the worst case is the classic mode, never a broken buffer.

`SPC c h` prints the ABI range your Emacs loads and each grammar's ABI. All the
grammars were built and loaded this way against an old library (ABI 13-14).
Go, Rust, TypeScript, YAML, TOML, Dockerfile, CMake, PHP and Elixir have no classic mode in
Emacs: until their grammar is built those files open as plain text, with a
hint. To keep the classic mode for a language, remove its entry from
`suhas/treesit-modes` in `local.el`.

Also in place: EditorConfig, direnv (`envrc`, when `direnv` is installed),
spellcheck in commit messages and prose (needs `aspell`), TRAMP for
`/ssh:host:/path` and `/docker:container:/path`.

---

## Modeline

Left: Emacs's status block, then Vim state, buffer, line:column, git branch.
Right: workspace, clock, 1-minute system load (these three only in the
selected window), diagnostics, major mode.

The status block reads like `U:**-`: `U` = UTF-8 (`-` plain ASCII, `1`
Latin-1 ...), `:` / `\` / `/` = Unix / DOS / old-Mac line endings, `**`
modified, `%%` read-only, `--` unchanged, last `-` local or `@` remote file.
Hover over any part for a description.

---

## Settings

Everything tunable is a variable in `modules/settings.el`; override it in
`local.el` (see `local.example.el`). The common ones: repo roots, font and
size, default theme, frame padding, terminal position and ESC routing, Python
server, format-on-save modes, package archives (for a company mirror).

Use `local.el` rather than `M-x customize`; `custom.el` only holds the saved
theme.

---

## Troubleshooting

**Packages did not install on the first start.** No network or a proxy. Emacs
still starts, warns once and stays a working plain Emacs: `C-x b`, `M-g g`,
`M-.` and completion keep their built-in versions until consult and cape are
there (Vim keys, the completion UI and the terminal come with their packages).
Fix the network (or set `suhas/package-archives` to a mirror) and restart.

**A file opens as plain text.** Its grammar is missing: `SPC c g`. If the
doctor says a grammar `DOES NOT LOAD`, rebuild it with `C-u SPC c g`.

**Terminal will not start.** `SPC c h` must show dynamic modules available.
Answer `d` at the download prompt. If it still fails, delete `elpa/ghostel-*`
and restart.

**GUI Emacs cannot find a program your shell finds.** `M-x suhas/env-refresh`.

**`SPC p p` does not list a new repo.** It must be inside a repo root, at most
`suhas/repo-root-depth` levels down. `M-x suhas/project-rescan` forces a scan.

**Something behaves oddly after a package upgrade.**
`M-x package-quickstart-refresh`, restart (the modules recompile by
themselves a few seconds later). `SPC c h` names any package internals the
upgrade renamed; `SPC c d` shows what changed against your snapshot.

**A key does nothing.** `C-h k <key>` shows what it runs in this buffer.

---

**Version 4.2** (December 2026) · Emacs 31.1+
