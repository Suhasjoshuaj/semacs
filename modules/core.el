;;; core.el --- Package manager, defaults, leader map, shared helpers  -*- lexical-binding: t; -*-
;;; Loads FIRST (after settings.el and local.el). Everything depends on it.

;; UTF-8 everywhere (it also makes UTF-8 the preferred coding system).
;; Before the platform setup, which may refine it (windows.el: new files
;; get LF line endings, `utf-8-unix').
(set-language-environment "UTF-8")

;; Platform module (modules/windows.el) setup, now that local.el was read.
(run-hooks 'suhas/platform-setup-hook)

;;; ============================================================
;;; PACKAGE MANAGER — built-in package.el + use-package
;;; ============================================================

;; package.el itself is NOT loaded on a normal start (it is big): the
;; quickstart file has already put every installed package on the load
;; path. It is only pulled in when something has to be installed.
(setq package-archives suhas/package-archives
      ;; MELPA versions are date-stamped snapshots and would always outrank
      ;; the released versions on GNU/NonGNU ELPA. Prefer releases.
      package-archive-priorities '(("gnu" . 30) ("nongnu" . 20) ("melpa" . 10))
      package-check-signature suhas/package-check-signature)

;; Emacs activates packages itself before init.el (see early-init.el).
;; This only matters when the config is loaded by hand (emacs -q -l init.el).
(unless (bound-and-true-p package--activated)
  (package-activate-all))

(setq use-package-always-ensure t   ; install what is missing
      use-package-always-defer t)   ; load nothing until it is needed

(defvar suhas--package-install-failed nil
  "Non-nil once a package failed to install in this session.")

(defvar package--initialized)
(defvar package-archive-contents)
(defun suhas/--package-available-p (package)
  "Non-nil if PACKAGE is in the archive listings, fetching them if needed.
The fetch is abandoned after 30 seconds, so a dead network or a
blocking proxy cannot hang the start."
  (require 'package)
  (unless package--initialized (package-initialize t))
  (unless (assq package package-archive-contents)
    (message "semacs: fetching package lists...")
    (with-timeout (30 nil)
      (ignore-errors (package-refresh-contents))))
  (assq package package-archive-contents))

(defun suhas/ensure-package (name args state &optional _no-refresh)
  "Install package NAME if it is missing; the `use-package-ensure-function'.
An activated package costs one `memq' (package.el is not even loaded).
After ONE failure the remaining installs of this session are skipped:
without that, an unreachable archive is retried for every missing package."
  (dolist (ensure args)
    (let ((package (if (eq ensure t) name ensure)))
      (when (consp package) (setq package (car package)))
      (when (and package (symbolp package)
                 (not (memq package package-activated-list))
                 (not suhas--package-install-failed))
        (when (suhas/--package-available-p package)
          (use-package-ensure-elpa name (list ensure) state t))
        (unless (package-installed-p package)
          (setq suhas--package-install-failed t)
          (display-warning
           'semacs
           (format "Could not install `%s' (no network, or a proxy in the way?). \
Skipping the remaining package installs; restart Emacs once the archives are reachable." package)
           :warning))))))
(setq use-package-ensure-function #'suhas/ensure-package)

;;; ============================================================
;;; FIRST INPUT — things nobody needs before the first keypress
;;; ============================================================

(defvar suhas/first-input-hook nil
  "Functions run ONCE: before your first command, or after half a second of
idle time, whichever comes first. Completion UI, which-key and friends are
switched on here instead of during startup.")

(defun suhas/--run-first-input ()
  "Run `suhas/first-input-hook' once; one failing function never blocks the rest."
  (remove-hook 'pre-command-hook #'suhas/--run-first-input)
  (let ((functions suhas/first-input-hook))
    (setq suhas/first-input-hook nil)
    (dolist (fn (reverse functions))
      (with-demoted-errors "semacs first-input: %S"
        (funcall fn)))))
(add-hook 'pre-command-hook #'suhas/--run-first-input)
(run-with-idle-timer 0.5 nil #'suhas/--run-first-input)

;;; ============================================================
;;; ENVIRONMENT — PATH, proxies etc. from your login shell, cached
;;; ============================================================

;; A GUI Emacs started from a desktop icon has a bare PATH: language
;; servers, git hooks and agents are not found. Asking a login shell costs
;; 0.2-1s on EVERY start, so the answer is cached in env-cache.el and only
;; asked again when a shell startup file is newer than the cache.

(defconst suhas/env-cache-file
  (expand-file-name "env-cache.el" user-emacs-directory)
  "Cache of the variables in `suhas/shell-env-variables'.")

(defun suhas/--env-apply (pairs)
  "Set each (NAME . VALUE) of PAIRS in Emacs's environment."
  (dolist (pair pairs)
    (let ((name (car pair)) (value (cdr pair)))
      (cond
       ((null value))
       ;; A socket path is per login session: never replace a live one,
       ;; never install a dead one.
       ((equal name "SSH_AUTH_SOCK")
        (when (and (not (getenv name)) (file-exists-p value))
          (setenv name value)))
       (t
        (setenv name value)
        (when (equal name "PATH")
          (setq exec-path (append (parse-colon-path value)
                                  (list exec-directory)))))))))

(defun suhas/--env-cache-read ()
  "Return the cached plist (:variables NAMES :env PAIRS), or nil."
  (when (file-readable-p suhas/env-cache-file)
    (ignore-errors
      (with-temp-buffer
        (insert-file-contents suhas/env-cache-file)
        (read (current-buffer))))))

(defun suhas/--env-cache-stale-p (cache)
  "Non-nil if CACHE is missing, for other variables, or older than a shell rc file."
  (let ((cached-at (file-attribute-modification-time
                    (file-attributes suhas/env-cache-file))))
    (or (null cache)
        (not (equal (plist-get cache :variables) suhas/shell-env-variables))
        (seq-some (lambda (rc)
                    (when-let* ((changed (file-attribute-modification-time
                                          (file-attributes
                                           (file-truename (expand-file-name rc "~"))))))
                      (time-less-p cached-at changed)))
                  '(".profile" ".bash_profile" ".bashrc" ".zshenv" ".zprofile"
                    ".zshrc" ".config/fish/config.fish")))))

(defun suhas/--shell-getenvs (names)
  "Return (NAME . VALUE) for each of NAMES as your login shell sets it.
VALUE is nil when the shell does not set NAME. The shell runs as an
interactive login shell (fish: login, csh: -d), as a terminal would, and
prints its environment with env: the same command in every shell."
  (let* ((shell (or (getenv "SHELL") shell-file-name))
         (args (cond ((string-match-p "t?csh\\'" shell) '("-d"))
                     ((string-match-p "\\(?:fish\\|nu\\)\\'" shell) '("-l"))
                     (t '("-l" "-i"))))
         ;; Never run on a remote host (Tramp), always from home.
         (default-directory (expand-file-name "~/")))
    (with-temp-buffer
      ;; stderr dropped: an interactive shell without a terminal complains.
      (let ((status (apply #'call-process shell nil '(t nil) nil
                           (append args '("-c" "exec env")))))
        (unless (eql status 0)
          (error "%s exited with %s while listing its environment" shell status)))
      (mapcar (lambda (name)
                (goto-char (point-max))
                ;; The last match: rc files may print before env does.
                (cons name (and (re-search-backward
                                 (concat "^" (regexp-quote name) "=\\(.*\\)$") nil t)
                                (match-string-no-properties 1))))
              names))))

(defun suhas/env-refresh ()
  "Import `suhas/shell-env-variables' from your login shell and cache them."
  (interactive)
  (let ((pairs (suhas/--shell-getenvs suhas/shell-env-variables)))
    (suhas/--env-apply pairs)
    (with-temp-file suhas/env-cache-file
      (insert ";; Written by suhas/env-refresh. Delete to force a re-import.\n")
      (prin1 (list :variables suhas/shell-env-variables :env pairs)
             (current-buffer))
      (insert "\n"))
    (when (called-interactively-p 'interactive)
      (message "Environment imported from your login shell"))))

(when (and suhas/shell-env-variables
           (or initial-window-system (daemonp)))
  (let ((cache (suhas/--env-cache-read)))
    (if (suhas/--env-cache-stale-p cache)
        (with-demoted-errors "semacs env import: %S"
          (suhas/env-refresh))
      (suhas/--env-apply (plist-get cache :env)))))

;;; ============================================================
;;; FILES — no litter in project directories
;;; ============================================================

(defun suhas/--temp-file-p (file)
  "Non-nil if FILE is in the system temp folder (on Windows too).
Programs' edit-in-Emacs files (C-. e, git's) live there and are gone a
moment later: no language server, no recent-files entry."
  (string-prefix-p (expand-file-name temporary-file-directory)
                   (expand-file-name file) suhas/windows-p))

(setq backup-directory-alist
      `(("." . ,(expand-file-name "backups/" user-emacs-directory)))
      auto-save-file-name-transforms
      `((".*" ,(expand-file-name "auto-saves/" user-emacs-directory) t))
      lock-file-name-transforms
      `((".*" ,(expand-file-name "locks/" user-emacs-directory) t))
      ;; Copy, so symlinks and hard links in a repo are never replaced.
      backup-by-copying t
      ;; No backups of git's own files (commit messages, rebase todo):
      ;; they are throwaway, and only filled backups/.
      backup-enable-predicate
      (lambda (name)
        (and (normal-backup-enable-predicate name)
             (not (string-match-p "/\\.git/" name)))))
(dolist (dir '("backups" "auto-saves" "locks"))
  (make-directory (expand-file-name dir user-emacs-directory) t))

;; This config is your own code: let Flymake check it. (Emacs disables
;; Elisp diagnostics in files it has not been told to trust.)
(add-to-list 'trusted-content
             (file-name-as-directory (abbreviate-file-name user-emacs-directory)))

;; Git is the only version control system looked for. The default list
;; probes eight others on every file open (slow, slower over TRAMP).
(setq vc-handled-backends '(Git)
      vc-follow-symlinks t)

;;; ============================================================
;;; AUTO-REVERT — reload files changed on disk
;;; ============================================================

;; When git, a formatter or a coding agent rewrites a file that is open,
;; the buffer follows (unless it has unsaved edits). File notifications
;; make that immediate; polling stays off where notifications work.
(setq auto-revert-verbose nil
      auto-revert-avoid-polling t)
(add-hook 'suhas/first-input-hook #'global-auto-revert-mode)

;; Buffers you can SEE are reverted at once; hidden ones when Emacs has
;; been idle for a second, or when they are shown. A revert is not free:
;; the language server gets the whole file again and re-analyses it. An
;; agent rewriting 25 open files kept Emacs busy for over half a second in
;; small chunks while you typed; now that work waits for a pause.
;;
;; The idle sweep also catches buffers auto-revert itself gives up on: it
;; stops when you type and, without polling, only resumes on the next file
;; event, which can leave buffers silently out of date.

(defvar suhas--revert-now nil
  "Non-nil while the idle sweep reverts: revert even if hidden.")

(defvar suhas--revert-soon-timer nil
  "One-shot idle timer: a sweep one second after a hidden file changed.")

(defun suhas/--revert-visible-only (fn &rest args)
  "Around `auto-revert-handler': leave hidden file buffers to the idle sweep."
  (if (or suhas--revert-now
          (not buffer-file-name)
          (get-buffer-window (current-buffer) t))
      (apply fn args)
    ;; Files often change while you are already idle (an agent at work);
    ;; a repeating idle timer would wait for your next keypress.
    (unless (timerp suhas--revert-soon-timer)
      (setq suhas--revert-soon-timer
            (run-with-idle-timer (time-add (or (current-idle-time) 0) 1) nil
                                 #'suhas/--revert-sweep)))))

(defun suhas/--revert-stale-p (buf)
  "Non-nil if BUF is an unmodified local file buffer whose file changed."
  (and (buffer-local-value 'auto-revert--global-mode buf)
       (not (buffer-modified-p buf))
       (let ((file (buffer-file-name buf)))
         (and file
              (not (file-remote-p file))
              (file-exists-p file)
              (not (verify-visited-file-modtime buf))))))

(defun suhas/--revert-sweep ()
  "Revert stale file buffers while Emacs is idle; stop as soon as you type."
  (setq suhas--revert-soon-timer nil)
  (let ((suhas--revert-now t))
    (dolist (buf (buffer-list))
      (when (and (not (input-pending-p))
                 (suhas/--revert-stale-p buf))
        (with-current-buffer buf
          (auto-revert-handler))))))

(defun suhas/--revert-on-display (frame)
  "Revert stale buffers the moment they are shown in FRAME."
  (dolist (win (window-list frame 'no-minibuffer))
    (let ((buf (window-buffer win)))
      (when (suhas/--revert-stale-p buf)
        (let ((suhas--revert-now t))
          (with-current-buffer buf
            (auto-revert-handler)))))))

(defvar suhas--revert-sweep-timer nil
  "Idle timer for `suhas/--revert-sweep' (kept so a reload replaces it).")

(defun suhas/--revert-setup ()
  "Install the deferred-revert behaviour (with `global-auto-revert-mode')."
  (advice-add 'auto-revert-handler :around #'suhas/--revert-visible-only)
  (add-hook 'window-buffer-change-functions #'suhas/--revert-on-display)
  (when (timerp suhas--revert-sweep-timer)
    (cancel-timer suhas--revert-sweep-timer))
  (setq suhas--revert-sweep-timer
        (run-with-idle-timer 1 t #'suhas/--revert-sweep)))
(add-hook 'suhas/first-input-hook #'suhas/--revert-setup)

;;; ============================================================
;;; HEAVY BUFFERS — stay responsive
;;; ============================================================

;; Language servers and terminals talk in big chunks.
(setq read-process-output-max (* 4 1024 1024)
      process-adaptive-read-buffering nil)

;; Left-to-right text only: skips the bidirectional reordering scan, the
;; single biggest cost of very long lines.
(setq-default bidi-display-reordering 'left-to-right
              bidi-paragraph-direction 'left-to-right)
(setq bidi-inhibit-bpa t)

(setq fast-but-imprecise-scrolling t
      redisplay-skip-fontification-on-input t
      jit-lock-defer-time 0
      large-file-warning-threshold (* 50 1024 1024))

;; Minified files and logs with enormous lines: switch off the expensive
;; minor modes there instead of freezing.
(add-hook 'suhas/first-input-hook #'global-so-long-mode)

;;; ============================================================
;;; INTERACTION AND EDITING
;;; ============================================================

(setq use-short-answers t
      use-dialog-box nil
      ring-bell-function #'ignore
      show-paren-delay 0
      ;; Searching (/ ? C-s C-r) shows "3/12" before what you type.
      isearch-lazy-count t
      sentence-end-double-space nil
      ;; POSIX wants a final newline; git flags its absence in every diff.
      require-final-newline t
      undo-limit (* 10 1024 1024)
      undo-strong-limit (* 15 1024 1024)
      ;; Text copied in another program is kept in the kill ring before
      ;; an Emacs kill replaces it on the clipboard; no duplicate entries.
      save-interprogram-paste-before-kill t
      kill-do-not-save-duplicates t
      ;; C-w without a visible region kills the word before point (as in
      ;; Vim's insert state and every shell), not everything back to an
      ;; invisible mark: Evil moves the mark, so that could take a screenful.
      kill-region-dwim 'emacs-word
      ;; `select-enable-primary' stays off (Emacs's default): Evil puts each
      ;; visual selection in PRIMARY, so with it on, viwp pasted the
      ;; selection over itself instead of what you yanked.
      ;; A stray C-x C-c would kill every terminal and agent at once.
      confirm-kill-emacs #'y-or-n-p)

;; Pop-up buffers (help, grep results, a file opened from the terminal
;; panel) go to ANOTHER existing window instead of splitting again: the
;; least recently used one, never a dedicated one (the terminal panel). A
;; split only happens when the frame has no other usable window.
(setq display-buffer-base-action '(display-buffer-use-least-recent-window))

;; Spaces, 4 wide. A project's .editorconfig overrides this per project;
;; go-ts-mode and makefile-mode keep their own (tab) rules.
(setq-default indent-tabs-mode nil
              tab-width 4)

(electric-pair-mode 1)
(add-hook 'suhas/first-input-hook #'repeat-mode)

;; M-x compile: follow the output, jump to the first error (only when its
;; file location is known), render colours.
(setq compilation-ask-about-save nil
      compilation-scroll-output 'first-error
      compilation-auto-jump-to-first-error 'if-location-known)
(add-hook 'compilation-filter-hook #'ansi-color-compilation-filter)

;;; ============================================================
;;; SECRETS — tokens (forge, TRAMP, SQL) stay encrypted
;;; ============================================================

;; auth-source reads ~/.authinfo.gpg first and saves new entries there;
;; the plain file is only a fallback. The gpg passphrase is asked in the
;; minibuffer, so it also works in a daemon and over SSH.
(setq auth-sources '("~/.authinfo.gpg" "~/.authinfo")
      epg-pinentry-mode 'loopback)

;; which-key (built in): shows what can follow SPC or any prefix.
(setq which-key-idle-delay 0.5)
(add-hook 'suhas/first-input-hook #'which-key-mode)

;;; ============================================================
;;; LEADER — one keymap, reachable everywhere
;;; ============================================================

;; `suhas/leader-map' holds every SPC binding. It is a plain keymap, so it
;; works with or without Evil:
;;   SPC       in Evil's normal / visual / motion state      (evil.el)
;;   SPC       in dired and magit buffers                    (evil.el)
;;   C-c SPC   everywhere: insert state, terminals, Vim mode off

(defvar-keymap suhas/leader-map
  :doc "Every leader (SPC) binding of this config.")

(defun suhas/leader (&rest bindings)
  "Bind KEY DEFINITION pairs in `suhas/leader-map'.
KEY is a string such as \"f f\". DEFINITION is a command, or a STRING that
names the prefix KEY for which-key: (suhas/leader \"f\" \"files\")."
  (while bindings
    (let ((key (pop bindings))
          (def (pop bindings)))
      (if (stringp def)
          (let ((existing (keymap-lookup suhas/leader-map key)))
            (keymap-set suhas/leader-map key
                        (cons def (if (keymapp existing) existing
                                    (make-sparse-keymap)))))
        (keymap-set suhas/leader-map key def)))))

(keymap-global-set "C-c SPC" suhas/leader-map)

;;; ============================================================
;;; SHARED HELPERS — used by terminal.el, buffer-nav.el, completion.el ...
;;; ============================================================

(defun suhas/persp-buffer-p (buf)
  "Non-nil if BUF belongs to the current perspective.
Always t when `persp-mode' is off, so callers need no special case."
  (if (bound-and-true-p persp-mode)
      (persp-is-current-buffer buf)
    t))

(defun suhas/terminal-buffer-p (buf)
  "Non-nil if BUF is a live terminal (ghostel) buffer."
  (and (buffer-live-p buf)
       (provided-mode-derived-p (buffer-local-value 'major-mode buf)
                                'ghostel-mode)))

(defun suhas/ring-step (buffers current step)
  "The buffer STEP places after CURRENT among BUFFERS sorted by name, wrapping.
The same order both ways, like editor tabs. The first buffer when CURRENT
is not among them; nil when BUFFERS is empty."
  (when buffers
    (let* ((ring (sort buffers :key #'buffer-name :lessp #'string<))
           (pos (seq-position ring current)))
      (if pos (nth (mod (+ pos step) (length ring)) ring) (car ring)))))

(defun suhas/project-dir ()
  "Root of the current project, or `default-directory' outside one."
  (if-let* ((pr (project-current)))
      (project-root pr)
    default-directory))

(defun suhas/kill-buffer-here ()
  "Kill this buffer (SPC k). In magit buffers, also restore the window
layout from before magit opened."
  (interactive)
  (if (derived-mode-p 'magit-mode)
      (magit-mode-bury-buffer t)
    (kill-current-buffer)))

(defun suhas/line-range ()
  "(FIRST . LAST) line of the active region, or (LINE . LINE) of point.
A region ending at the start of a line does not include that line."
  (if (use-region-p)
      (cons (line-number-at-pos (region-beginning) t)
            (line-number-at-pos (max (region-beginning) (1- (region-end))) t))
    (let ((line (line-number-at-pos nil t))) (cons line line))))

(defun suhas/location ()
  "`path:line' of point relative to the project root (`path:first-last'
with an active region)."
  (unless buffer-file-name
    (user-error "This buffer is not visiting a file"))
  (let ((path (file-relative-name buffer-file-name (suhas/project-dir)))
        (lines (suhas/line-range)))
    (if (= (car lines) (cdr lines))
        (format "%s:%d" path (car lines))
      (format "%s:%d-%d" path (car lines) (cdr lines)))))

(defun suhas/copy-location ()
  "Copy `path:line' of point to the kill ring (SPC f y).
For a review comment, a commit message or a coding agent's prompt."
  (interactive)
  (let ((ref (suhas/location)))
    (kill-new ref)
    (message "Copied %s" ref)))

;;; ============================================================
;;; CONFIG MANAGEMENT — open and reload this config
;;; ============================================================

(defvar project-current-directory-override)

(defun suhas/open-config ()
  "Fuzzy-find a file inside the Emacs config directory (SPC c e)."
  (interactive)
  (let ((dir (expand-file-name user-emacs-directory)))
    (if (project-current nil dir)
        (let ((project-current-directory-override dir))
          (call-interactively #'project-find-file))
      (let ((default-directory dir))
        (call-interactively #'find-file)))))

(defun suhas/open-local ()
  "Open local.el (your machine-specific settings), creating it from the template."
  (interactive)
  (let ((local (expand-file-name "local.el" user-emacs-directory))
        (example (expand-file-name "local.example.el" user-emacs-directory)))
    (when (and (not (file-exists-p local)) (file-exists-p example))
      (copy-file example local))
    (find-file local)))

(defun suhas/open-keys ()
  "Open the key cheat sheet, KEYS.org (SPC c k)."
  (interactive)
  (find-file (expand-file-name "KEYS.org" user-emacs-directory)))

(defun suhas/reload-config ()
  "Reload init.el (settings, local.el and every module).
Hooks and advice are named functions, so reloading does not stack
duplicates; a restart is still the only truly clean slate."
  (interactive)
  (load (expand-file-name "init.el" user-emacs-directory))
  (suhas/compile-modules)               ; edited modules: compiled for next start
  (message "Config reloaded."))

(suhas/leader
 "c"   "config"
 "c k" #'suhas/open-keys
 "c e" #'suhas/open-config
 "c o" #'suhas/open-local
 "c r" #'suhas/reload-config
 "k"   #'suhas/kill-buffer-here)

;;; core.el ends here
