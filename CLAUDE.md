# semacs — Emacs 31 config

Personal Emacs config (Windows first, also Linux/macOS). Evil + SPC leader,
ghostel terminal, eglot, vertico/consult/corfu, magit, org.

## Layout

- `early-init.el`: GC, package quickstart, frame chrome. Nothing else.
- `init.el`: module loader only. Loads `modules/NAME.elc` when it is newer
  than the source, else `.el`; recompiles stale modules (byte + native) in
  a background Emacs 3 s after startup. No configuration here.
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
  default; UI modes start from `suhas/first-input-hook`.
- Every private function of another package that we call or advise is
  listed in `suhas/doctor--internals` (doctor.el). Add new ones there.
- Comments explain WHY, briefly, in the existing plain style.

## Verify a change

```sh
# loads every module in batch; exit 1 if one fails
emacs --batch -l early-init.el --eval '(package-activate-all)' -l init.el \
  --eval '(kill-emacs (if suhas/failed-modules 1 0))'
```

Then in Emacs: `M-x suhas/doctor` (SPC c h), checking the MODULES and
PACKAGE INTERNALS sections. Terminal or Claude Code behaviour (terminal.el)
can only be checked in a GUI session with a live ghostel terminal.
Startup time is printed in *Messages* ("semacs: ready in ...").
