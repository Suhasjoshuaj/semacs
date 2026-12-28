# semacs — Emacs 31 config

Personal Emacs config (Windows first, also Linux/macOS). Evil + SPC leader,
ghostel terminal, eglot, vertico/consult/corfu, magit, org.

## Layout

- `early-init.el`: GC, package quickstart, frame chrome. Nothing else.
- `init.el`: module loader only. Loads `modules/NAME.elc` when it is newer
  than the source, else `.el`; recompiles stale modules (byte + native) in
  a background Emacs 3 s after startup. Stale = `.el` newer than its `.elc`,
  or `package-quickstart.el` newer (a package was installed or upgraded).
  The compile keeps use-package's install check in the `.elc` (it would
  otherwise run only at compile time, and a package missing then would
  never be installed). No configuration here.
- `modules/settings.el`: every user knob (`defvar`, plain variables, no
  defcustom). `modules/windows.el`: Windows-only defaults and setup.
- `local.el`: the user's untracked overrides (template: `local.example.el`).
- `modules/core.el`: package manager, defaults, `suhas/leader`, shared
  helpers (`suhas/ring-step`, `suhas/line-range`, `suhas/project-dir`...).
- `modules/*.el`: one concern each, loaded in the order of `suhas/modules`.
- `KEYS.org` (key cheat sheet) and `README.md`: keep in step with bindings.

## Rules

- **No new packages.** Prefer what Emacs 31 ships; the user wants it lean.
- **Never remove a feature or change an existing key binding.** New keys
  only in free slots, and only when asked.
- Names: `suhas/` public, `suhas/--` private. Hooks and advice use named
  functions (reloading with SPC c r must not stack duplicates).
- Nothing loads at startup that can wait: `use-package` is deferred by
  default; UI modes start from `suhas/first-input-hook`. Bind keys with
  `keymap-set` in `:config`, not `:bind`/`bind-key*` (they load bind-key at
  startup); set another package's options with `setq` or its setter, not
  `customize-set-variable` (loads the Customize UI).
- Every private function of another package that we call or advise is
  listed in `suhas/doctor--internals` (doctor.el). Add new ones there.
- Comments explain WHY, briefly, in the existing plain style.
- Degrade, never break: Emacs must work when a package is not installed
  (first start offline). Don't remap a built-in command or add a global hook
  to a package command unless it is installed: guard with
  `(when (fboundp 'pkg-command) ...)` (installed packages' autoloads are
  defined at startup). Leader keys to commands that are not autoloaded get
  `:commands` in their `use-package`; never list one the package autoloads,
  nor use `:hook`/`:mode` for a package: they define the names even when it
  is missing, and `fboundp` guards (ours, Eglot's) then pass and fail.
- Per-buffer keys go in a buffer-local minor mode, never `local-set-key`
  (that edits the major mode's map, shared by every buffer of the mode).
- `let`-binding another package's variable only works if the compiler knows
  it is special: in a lexical file an unknown one binds lexically and does
  nothing in the `.elc`. `use-package` loads the package at compile time;
  elsewhere add `(defvar the-variable)`. "Unused lexical variable" in the
  compile output means this bug.
- Every command named in KEYS.org must exist (Evil binds some to optional
  packages, e.g. `g ;` -> `goto-last-change`, provided in evil.el).

## Verify a change

```sh
# loads every module in batch; exit 1 if one fails
emacs --batch -l early-init.el --eval '(package-activate-all)' -l init.el \
  --eval '(kill-emacs (if suhas/failed-modules 1 0))'
```

Compile output of the last background run is in the hidden buffer
` *semacs-compile*` (`M-x suhas/compile-modules` starts one). In it, look
for "Unused lexical variable" (see Rules) and for functions "not known to be
defined" that are typos; "free variable" notes for other packages' options
are expected.

Then in Emacs: `M-x suhas/doctor` (SPC c h), checking the MODULES and
PACKAGE INTERNALS sections. Terminal or Claude Code behaviour (terminal.el)
can only be checked in a GUI session with a live ghostel terminal.
Startup time is printed in *Messages* ("semacs: ready in ...").
