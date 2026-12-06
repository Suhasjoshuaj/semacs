;;; devtools.el --- Everyday professional tooling  -*- lexical-binding: t; -*-
;;;
;;;   editorconfig   obey the project's .editorconfig (built in)
;;;   envrc          per-project environment from direnv (.envrc)
;;;   spellcheck     commit messages and prose (needs aspell/hunspell)
;;;   dape           debugger (Debug Adapter Protocol), SPC d ...

;;; ------------------------------------------------------------
;;; EditorConfig
;;; ------------------------------------------------------------

(editorconfig-mode 1)

;;; ------------------------------------------------------------
;;; envrc -- direnv per project (only when direnv is installed)
;;; ------------------------------------------------------------

;; Each buffer gets the environment of its own directory: the language
;; server finds the project's virtualenv, `node' is the project's version.
;; Switched on at the first keypress (a PATH search costs ~5 ms on
;; Windows); language servers start after that command, so they still see
;; the project's environment.
(declare-function envrc-global-mode "envrc")
(defun suhas/--envrc-first-input ()
  "Turn on direnv support when direnv is installed."
  (when (executable-find "direnv")
    (use-package envrc
      :demand t
      :config (envrc-global-mode 1))))
(add-hook 'suhas/first-input-hook #'suhas/--envrc-first-input)

;;; ------------------------------------------------------------
;;; Spellcheck -- prose only, never code
;;; ------------------------------------------------------------

(defvar suhas--spell-checker 'unknown
  "The spell checker program found, nil if none; looked up on first use.")

(defun suhas/--prose-spellcheck ()
  "Spell-check this prose buffer when aspell, hunspell or ispell is installed."
  (when (eq suhas--spell-checker 'unknown)
    (setq suhas--spell-checker
          (seq-some #'executable-find '("aspell" "hunspell" "ispell"))))
  (when suhas--spell-checker
    (flyspell-mode 1)))

(dolist (hook '(git-commit-setup-hook markdown-mode-hook org-mode-hook))
  (add-hook hook #'suhas/--prose-spellcheck))

;;; ------------------------------------------------------------
;;; Debugger
;;; ------------------------------------------------------------

;; Needs a debug adapter per language (debugpy, codelldb, delve, ...); see
;; the dape README.
(use-package dape
  :commands (dape dape-breakpoint-toggle dape-continue dape-next
             dape-step-in dape-step-out dape-restart dape-quit))

(suhas/leader
 "d"   "debug"
 "d d" #'dape
 "d b" #'dape-breakpoint-toggle
 "d c" #'dape-continue
 "d n" #'dape-next
 "d i" #'dape-step-in
 "d o" #'dape-step-out
 "d r" #'dape-restart
 "d q" #'dape-quit)

;;; devtools.el ends here
