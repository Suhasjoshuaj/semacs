;;; lsp.el --- Eglot language server client  -*- lexical-binding: t; -*-
;;;
;;; Eglot (built in) already knows the usual server for every language:
;;; rust-analyzer, gopls, clangd, jdtls, typescript-language-server,
;;; yaml-language-server, bash-language-server ... Install a server and it
;;; is used; nothing has to be registered here. Only the exceptions are:
;;; `suhas/python-lsp-command' and `suhas/lsp-server-overrides' (settings.el).
;;; SPC c h lists which servers are installed.

(use-package eglot
  :ensure nil
  ;; SPC e a / e r load eglot if nothing has yet (then it says whether
  ;; this buffer has a server).
  :commands (eglot-code-actions eglot-rename)
  :custom
  (eglot-confirm-server-edits suhas/lsp-confirm-edits)
  (eglot-ignored-server-capabilities '(:documentHighlightProvider))
  ;; Shut a server down when its last buffer is closed.
  (eglot-autoshutdown t)
  ;; A definition inside a dependency (Go module cache, a JDK or Maven
  ;; jar's sources, site-packages) stays connected to the project's
  ;; server, so gd / M-? keep working from there.
  (eglot-extend-to-xref t)
  ;; Never freeze the editor while a server starts (jdtls takes seconds).
  (eglot-sync-connect nil)
  ;; No log of every JSON message.
  (eglot-events-buffer-config '(:size 0 :format full))
  :config
  ;; TypeScript/JavaScript: prefer tsgo (Microsoft's native server) when it
  ;; is installed, else typescript-language-server.
  (add-to-list 'eglot-server-programs
               `(((js-mode :language-id "javascript")
                  (js-ts-mode :language-id "javascript")
                  (tsx-ts-mode :language-id "typescriptreact")
                  (typescript-ts-mode :language-id "typescript"))
                 . ,(eglot-alternatives
                     '(("tsgo" "--lsp" "--stdio")
                       ("typescript-language-server" "--stdio")))))
  (when suhas/python-lsp-command
    (add-to-list 'eglot-server-programs
                 `((python-mode python-ts-mode) . ,suhas/python-lsp-command)))
  ;; Your own entries (local.el) go in front of everything.
  (dolist (entry (reverse suhas/lsp-server-overrides))
    (add-to-list 'eglot-server-programs entry))
  ;; Safety net: a change announced but never completed (seen with clangd
  ;; on Windows) made eglot send a broken message and error with
  ;; (wrong-type-argument consp #<marker>). Send the whole file instead,
  ;; as eglot itself does when changes get out of step.
  (advice-add 'eglot--signal-textDocument/didChange :before
              #'suhas/--lsp-check-changes))

;; Snippets from the language server: completing a function call inserts
;; its arguments as placeholders; TAB / S-TAB move between them. Eglot
;; uses yasnippet only when it is installed, and yasnippet itself loads
;; on the first such completion, never at startup. No snippet
;; collection: only what the server sends.
;; No `:commands' here: Eglot checks (fboundp 'yas-minor-mode), and an
;; autoload made for a missing yasnippet would make it offer snippets.
(use-package yasnippet)

(defun suhas/--lsp-check-changes (&rest _)
  "Resend the whole file when a recorded change was never completed."
  (when (and (listp eglot--recent-changes)
             (seq-some (lambda (change) (consp (nth 2 change)))
                       eglot--recent-changes))
    (setq eglot--recent-changes :emacs-messup)))

;;; ============================================================
;;; AUTO-START — only when it is cheap and certain to work
;;; ============================================================

;; `eglot-ensure' in a mode hook complains on every file whose server is
;; not installed, and starts servers on remote hosts. This variant starts
;; one only for local files, only when the server program exists, and says
;; so ONCE per language when it does not.

(defvar suhas/--lsp-reported nil
  "Major modes already reported as having no language server installed.")

(defun suhas/--lsp-start ()
  "Connect this buffer to its language server, if one is installed."
  (remove-hook 'post-command-hook #'suhas/--lsp-start t)
  (when (and buffer-file-name
             (not (bound-and-true-p eglot--managed-mode))
             (require 'eglot nil t))
    (condition-case err
        (let* ((guess (eglot--guess-contact))
               (contact (nth 3 guess))
               (program (car-safe contact)))
          (cond
           ((null contact))             ; Eglot knows no server for this mode
           ((and (stringp program) (not (executable-find program)))
            (error "`%s' is not installed" program))
           (t (apply #'eglot--connect guess))))
      (error
       (unless (memq major-mode suhas/--lsp-reported)
         (push major-mode suhas/--lsp-reported)
         (message "No language server for %s: %s  (SPC c h lists them)"
                  major-mode (error-message-string err)))))))

(defun suhas/lsp-ensure ()
  "Arrange for a language server to start for this buffer.
Deferred to the end of the current command, so per-directory environments
\(direnv) are already in place when the server is looked up."
  (when (and suhas/lsp-auto-start
             buffer-file-name
             (not (file-remote-p buffer-file-name))
             ;; Not for throwaway files (C-. e, git's own temp files): a
             ;; server would start for one edit.
             (not (suhas/--temp-file-p buffer-file-name))
             (not (derived-mode-p 'emacs-lisp-mode)))
    (add-hook 'post-command-hook #'suhas/--lsp-start 'append t)))

;; yaml-ts-mode and toml-ts-mode are text modes, hence the extra hooks
;; (yaml-language-server; tombi for Cargo.toml / pyproject.toml).
(add-hook 'prog-mode-hook #'suhas/lsp-ensure)
(add-hook 'yaml-ts-mode-hook #'suhas/lsp-ensure)
(add-hook 'toml-ts-mode-hook #'suhas/lsp-ensure)

;;; ============================================================
;;; FLYMAKE — diagnostics
;;; ============================================================

(use-package flymake
  :ensure nil
  :hook (prog-mode . flymake-mode)
  :commands (flymake-goto-next-error flymake-goto-prev-error)   ; SPC e n / p
  :custom
  (flymake-fringe-indicator-position 'right-fringe)
  (flymake-no-changes-timeout 0.5))

;;; lsp.el ends here
