;;; completion.el --- Vertico, Orderless, Marginalia, Consult, Corfu, Cape  -*- lexical-binding: t; -*-
;;;
;;;   vertico     vertical list for every minibuffer prompt
;;;   orderless   space-separated words in any order
;;;   marginalia  annotations next to candidates
;;;   consult     search/navigation commands with live preview
;;;   embark      actions on a candidate or the thing at point; export
;;;   corfu      in-buffer completion popup (LSP, words, paths)
;;;   cape        extra completion sources for corfu
;;;
;;; None of them load during startup: the UI modes switch on at the first
;;; keypress (`suhas/first-input-hook'), consult loads on its first command.
;;; Projects, find-anywhere and grep wrappers live in search.el.

;;; ============================================================
;;; VERTICO
;;; ============================================================

(use-package vertico
  :custom
  (vertico-count 12)
  (vertico-resize nil)      ; fixed height, no jumping while typing
  (vertico-cycle t)
  :config
  (keymap-set vertico-map "C-j" #'vertico-next)
  (keymap-set vertico-map "C-k" #'vertico-previous)
  ;; DEL at a directory boundary goes up one level.
  (keymap-set vertico-map "RET" #'vertico-directory-enter)
  (keymap-set vertico-map "DEL" #'vertico-directory-delete-char)
  (keymap-set vertico-map "M-DEL" #'vertico-directory-delete-word))

(defun suhas/completion-first-input ()
  "Switch the completion UI on (first keypress).
Each piece is optional: a package that is not installed yet (first start
without network) is skipped and the built-in completion keeps working."
  (require 'orderless nil t)
  (dolist (mode '(vertico-mode
                  vertico-reverse-mode   ; list above the prompt
                  marginalia-mode
                  global-corfu-mode
                  corfu-popupinfo-mode
                  minibuffer-depth-indicate-mode))
    (when (fboundp mode)
      (funcall mode 1))))
(add-hook 'suhas/first-input-hook #'suhas/completion-first-input)

;; ~/ or / typed after a path drops the old path. (Only when installed: a
;; failing hook here would break every file prompt.)
(when (fboundp 'vertico-directory-tidy)
  (add-hook 'rfn-eshadow-update-overlay-hook #'vertico-directory-tidy))

;;; ============================================================
;;; ORDERLESS
;;; ============================================================

(use-package orderless
  :custom
  ;; Words as literals, regexps or initials. Flex is deliberately not
  ;; global (it turns M-x into noise); end a word with ~ to ask for it.
  (orderless-matching-styles
   '(orderless-literal orderless-regexp orderless-initialism))
  :config
  ;; True fuzzy, for project files only ("srcmain" finds src/main.c).
  (orderless-define-completion-style suhas-fuzzy
    (orderless-matching-styles
     '(orderless-literal orderless-regexp orderless-flex)))
  (setq completion-styles '(orderless basic)
        ;; Emacs ships per-category defaults (buffer, project-file, ...)
        ;; that take priority over `completion-styles'. nil = every list
        ;; uses the styles here and behaves the same way.
        completion-category-defaults nil
        completion-category-overrides
        '(;; partial-completion as fallback: "us/lo/bin" -> /usr/local/bin
          (file (styles orderless partial-completion))
          (project-file (styles suhas-fuzzy))
          ;; Language-server completion: the server already matched
          ;; fuzzily ("gtUsr" -> getUser) and ranked; Eglot's own style
          ;; keeps that list. (Eglot registers this itself, but the nil
          ;; defaults above would wipe it on a reload.)
          (eglot-capf (styles eglot--dumb-flex)))))

;; M-x lists only commands that apply to this buffer's modes.
(setq read-extended-command-predicate #'command-completion-default-include-p
      ;; A command that asks for input works from inside another prompt
      ;; (the depth shows as [2] at the prompt).
      enable-recursive-minibuffers t)

;;; ============================================================
;;; MARGINALIA
;;; ============================================================

(use-package marginalia)

;;; ============================================================
;;; CONSULT
;;; ============================================================

(use-package consult
  :custom
  ;; Debounced preview: without it every cursor move through a big result
  ;; list opens a file.
  (consult-preview-key '(:debounce 0.3 any))
  ;; fd: file NAMES only, dotfiles included. (Consult's default matches the
  ;; absolute path, so "cpp" inside ~/cpp matched every file.)
  (consult-fd-args
   '((if (executable-find "fdfind" 'remote) "fdfind" "fd")
     "--color=never --hidden --type f --exclude .git --exclude node_modules --exclude __pycache__ --exclude .venv"))
  :config
  ;; ripgrep: dotfiles too (.github, .env), never .git.
  (when (and (stringp consult-ripgrep-args)
             (not (string-search "--hidden" consult-ripgrep-args)))
    (setq consult-ripgrep-args
          (concat consult-ripgrep-args " --hidden --glob=!.git/")))

  (dolist (regexp '("\\`\\*Messages\\*\\'"
                    "\\`\\*Warnings\\*\\'"
                    "\\`\\*EGLOT.*\\*\\'"
                    "\\`\\*eglot.*\\*\\'"
                    "\\`\\*Flymake.*\\*\\'"
                    "\\`\\*Compile-Log\\*\\'"))
    (add-to-list 'consult-buffer-filter regexp))

  ;; SPC SPC shows: this workspace's buffers, then recent files.
  ;; Narrow with:  t = this workspace's terminals   b = ALL buffers
  ;;               SPC = hidden buffers (*Messages*, *Warnings*, Eglot ...)
  (consult-customize consult-source-buffer :hidden t :default nil)
  (setq consult-buffer-sources
        (list (suhas/--consult-workspace-source "Workspace" ?w nil :default t)
              'consult-source-recent-file
              (suhas/--consult-workspace-source "Terminal" ?t t :hidden t)
              'consult-source-buffer
              'consult-source-hidden-buffer)))

;; Emacs's own commands go through consult once it is installed: C-x b,
;; M-g g, imenu, and definitions / references as one list with live
;; preview instead of an *xref* buffer. Not before (a first start without
;; network): then they stay Emacs's own and keep working. An installed
;; package's commands are already defined (autoloads); nothing loads here.
(when (fboundp 'consult-buffer)
  (keymap-global-set "<remap> <switch-to-buffer>" #'consult-buffer)
  (keymap-global-set "<remap> <goto-line>" #'consult-goto-line)
  (keymap-global-set "<remap> <imenu>" #'consult-imenu)
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref))

(defun suhas/--consult-workspace-source (name narrow terminals &rest props)
  "Consult buffer source NAME (key NARROW): this workspace's terminals
when TERMINALS is non-nil, else its other buffers. PROPS are added."
  (append props
          `( :name ,name :narrow ,narrow :category buffer :face consult-buffer
             :history buffer-name-history :state ,#'consult--buffer-state
             :items
             ,(lambda ()
                (consult--buffer-query
                 :sort 'visibility :as #'buffer-name
                 :predicate (lambda (buf)
                              (and (suhas/persp-buffer-p buf)
                                   (eq (not terminals)
                                       (not (suhas/terminal-buffer-p buf))))))))))

;;; ============================================================
;;; EMBARK — act on the candidate (or the thing at point)
;;; ============================================================

;; M-o   on a candidate in any list, or on a file / URL / symbol in a
;;       buffer: a menu of what can be done with it (open in other window,
;;       copy, delete, rename, grep there, describe ...). C-h in the menu
;;       lists every action.
;; C-c C-e  (in a list) export every candidate to a buffer. From SPC s g
;;       that is a grep buffer: press e to edit all the matches at once,
;;       C-c C-c to save them (Emacs 31's grep-edit-mode).
;; Not C-.: that is the terminal map.
(use-package embark
  :config
  ;; Consult's grep / line / location lists export to real grep and
  ;; occur buffers.
  (require 'embark-consult nil t))

;; Installed together with embark; loaded by it (above).
(use-package embark-consult)

(when (fboundp 'embark-act)             ; installed (see consult above)
  (keymap-global-set "M-o" #'embark-act)
  (keymap-set minibuffer-local-map "C-c C-e" #'embark-export))

;;; ============================================================
;;; CORFU — in-buffer completion popup
;;; ============================================================

(use-package corfu
  :init
  ;; Not in terminals: every key there belongs to the shell.
  (setq global-corfu-modes '((not ghostel-mode) t))
  ;; In the minibuffer, but not on top of Vertico and not in Evil's `:'
  ;; prompt (its completion function misbehaves under an auto popup).
  (setq global-corfu-minibuffer
        (lambda ()
          (not (or (bound-and-true-p vertico--input)
                   (bound-and-true-p evil-ex-current-buffer)))))
  :custom
  (corfu-auto t)
  (corfu-auto-delay 0.2)
  (corfu-auto-prefix 2)
  (corfu-cycle t)
  (corfu-quit-no-match t)
  ;; Documentation beside the popup once you rest on a candidate.
  (corfu-popupinfo-delay '(1.0 . 0.3))
  :config
  ;; RET always means newline; TAB accepts.
  (keymap-unset corfu-map "RET")
  (keymap-unset corfu-map "<return>"))
;; ESC (back to Vim normal state) also closes the popup; it stayed open
;; and kept the arrow keys.
(with-eval-after-load 'evil
  (with-eval-after-load 'corfu
    (add-hook 'evil-insert-state-exit-hook #'corfu-quit)))

;; Emacs 30+ adds dictionary words to completion in every text buffer
;; (commit messages, markdown, org). That needs a word list most machines
;; lack: completion then failed with "No plain word-list found". Words come
;; from cape-dabbrev (below) instead, as the Corfu manual recommends.
(setq text-mode-ispell-word-completion nil)

;; If the popup lags with a slow server (jdtls), raise `corfu-auto-prefix'
;; to 3 in local.el: every key past the prefix is a completion request.

;;; ============================================================
;;; CAPE — extra sources
;;; ============================================================

;; File paths and words from the buffers on screen, after whatever the mode
;; itself offers (LSP). Both are autoloaded: cape loads on first use.
(defun suhas/cape-visible-buffers ()
  "Buffers shown in this frame's windows: where cape looks for words.
Every buffer of the same mode (cape's default) took 0.6 s per lookup
with 26 large files open."
  (delete-dups (mapcar #'window-buffer (window-list nil 'no-minibuffer))))

(use-package cape
  :custom
  ;; Scanning buffers for 2-letter prefixes stutters on big files.
  (cape-dabbrev-min-length 4)
  (cape-dabbrev-buffer-function #'suhas/cape-visible-buffers))
(when (fboundp 'cape-file)             ; installed (see consult above)
  (add-hook 'completion-at-point-functions #'cape-file t)
  (add-hook 'completion-at-point-functions #'cape-dabbrev t))

;; Evil's `:' completion reads one position before point and signals
;; args-out-of-range on an empty line. No completions is the right answer.
(defun suhas/evil-ex-completion-safe (fn &rest args)
  "Call FN with ARGS; an `args-out-of-range' just means no completions."
  (condition-case nil (apply fn args)
    (args-out-of-range nil)))

(with-eval-after-load 'evil-ex
  (advice-add 'evil-ex-command-completion-at-point :around
              #'suhas/evil-ex-completion-safe))

;;; completion.el ends here
