;;; magit.el --- Git: magit and change marks (diff-hl)  -*- lexical-binding: t; -*-
;;;
;;; Magit buffers run in Emacs state with magit's own keys (see evil.el);
;;; SPC is the normal leader there too. Cheat sheet in README.md.

(use-package magit
  :custom
  ;; Status takes the whole frame (it needs the room)...
  (magit-display-buffer-function #'magit-display-buffer-fullframe-status-v1)
  ;; ...and `q' puts your previous window layout (terminal panel
  ;; included) back.
  (magit-bury-buffer-function #'magit-restore-window-configuration)
  ;; Over TRAMP: git output through a pty, faster with direct async
  ;; processes (remote.el).
  (magit-tramp-pipe-stty-settings 'pty))

;; SPC g r and `magit-status' outside a repo offer all your repos.
;; Set when magit-repos loads: SPC g r loads only that file, not magit.
(with-eval-after-load 'magit-repos
  (setq magit-repository-directories
        (mapcar (lambda (dir) (cons dir suhas/repo-root-depth)) (suhas/repo-roots))))

;; ESC closes magit's popup menus (c, P, F, b, l, ...) like C-g does.
(with-eval-after-load 'transient
  (keymap-set transient-map "<escape>" #'transient-quit-one))

;; ---------------------------------------------------------------------------
;; Commit message buffers (COMMIT_EDITMSG, rebase todo, tag messages...)
;; ---------------------------------------------------------------------------
;; These are "with-editor" buffers: git is WAITING for Emacs, and only
;; `with-editor-finish' (C-c C-c) or `with-editor-cancel' (C-c C-k) tells it
;; to continue. A plain `:w' only writes the file -- git is never told, the
;; commit does not happen. So inside a with-editor buffer Evil's commands are
;; mapped to the right thing:
;;   :wq  :x  ZZ   -> finish (commit)
;;   :q   :q!  ZQ  -> cancel (abort the commit)
;;   :w            -> just save the draft (git keeps waiting; finish later)
;; Everywhere else they behave exactly as before.
(defun suhas/with-editor-finish-advice (orig &rest args)
  "Around advice: finish the edit session in with-editor buffers."
  (if (bound-and-true-p with-editor-mode)
      (with-editor-finish nil)
    (apply orig args)))

(defun suhas/with-editor-cancel-advice (orig &rest args)
  "Around advice: cancel the edit session in with-editor buffers."
  (if (bound-and-true-p with-editor-mode)
      (with-editor-cancel nil)
    (apply orig args)))

(with-eval-after-load 'evil
  (advice-add 'evil-save-and-close          :around #'suhas/with-editor-finish-advice)
  (advice-add 'evil-save-modified-and-close :around #'suhas/with-editor-finish-advice)
  (advice-add 'evil-quit                    :around #'suhas/with-editor-cancel-advice))

;; Change marks in the fringe, and the review loop for edits you did not
;; type yourself (a formatter, a merge, a coding agent):
;;   ]c / [c   next / previous changed hunk
;;   SPC g h   show the hunk's diff inline       SPC g x   revert the hunk
(use-package diff-hl
  :commands (diff-hl-next-hunk diff-hl-previous-hunk diff-hl-revert-hunk)
  :custom
  (diff-hl-disable-on-remote t)
  ;; Run git without blocking Emacs (needs Emacs 31): marks update after
  ;; every pause in typing, on save, and on revert.
  (diff-hl-update-async t)
  :config
  ;; Marks follow unsaved edits too.
  (diff-hl-flydiff-mode 1)
  ;; No fringe in terminal Emacs: use the margin there.
  (unless (display-graphic-p)
    (diff-hl-margin-mode 1))
  ;; Refresh the marks right after staging/committing in magit.
  (with-eval-after-load 'magit
    (add-hook 'magit-post-refresh-hook #'diff-hl-magit-post-refresh)))

;; Only when installed: a hook to a missing function fails in every file
;; and skips the mode's other hooks (line numbers, Flymake).
(when (fboundp 'turn-on-diff-hl-mode)
  (dolist (hook '(prog-mode-hook text-mode-hook conf-mode-hook))
    (add-hook hook #'turn-on-diff-hl-mode)))

(with-eval-after-load 'evil
  (evil-define-key* 'normal 'global
    (kbd "]c") #'diff-hl-next-hunk
    (kbd "[c") #'diff-hl-previous-hunk))

;; ---------------------------------------------------------------------------
;; Ediff -- in this frame, side by side, and the layout back afterwards
;; ---------------------------------------------------------------------------
(declare-function ediff-setup-windows-plain "ediff-wind")
(setq ediff-window-setup-function #'ediff-setup-windows-plain
      ediff-split-window-function #'split-window-horizontally)

(defvar suhas--ediff-window-config nil
  "Window layout from before the current ediff session.")

(defun suhas/--ediff-save-windows ()
  "Remember the window layout before ediff rearranges it."
  (setq suhas--ediff-window-config (current-window-configuration)))

(defun suhas/--ediff-restore-windows ()
  "Put back the window layout from before ediff."
  (when (window-configuration-p suhas--ediff-window-config)
    (set-window-configuration suhas--ediff-window-config)
    (setq suhas--ediff-window-config nil)))

(add-hook 'ediff-before-setup-hook #'suhas/--ediff-save-windows)
(add-hook 'ediff-quit-hook #'suhas/--ediff-restore-windows 90)

;; ---------------------------------------------------------------------------
;; Merge conflicts (smerge turns itself on in a file with conflict markers)
;; ---------------------------------------------------------------------------
;; Upper = the checked-out side (HEAD; during a rebase, the branch you are
;; rebasing onto), lower = the side being merged in.
(use-package smerge-mode
  :ensure nil
  :commands (smerge-next smerge-prev smerge-keep-upper smerge-keep-lower
             smerge-keep-base smerge-keep-all smerge-refine
             smerge-vc-next-conflict))

;; ---------------------------------------------------------------------------
;; Permalink -- browser link to this line on GitHub / GitLab / Bitbucket
;; ---------------------------------------------------------------------------
(defun suhas/--git-lines (&rest args)
  "Output lines of git ARGS in `default-directory' (also over TRAMP), or nil
on failure."
  (with-temp-buffer
    (when (eq 0 (apply #'process-file "git" nil t nil args))
      (split-string (buffer-string) "\n" t))))

(defun suhas/--git-string (&rest args)
  "First output line of git ARGS, or nil."
  (car (apply #'suhas/--git-lines args)))

(defun suhas/--repo-web-url (remote-url)
  "Browser URL of the repository behind REMOTE-URL (ssh or https form)."
  (let ((url (string-remove-suffix ".git" (string-remove-suffix "/" remote-url))))
    (cond
     ;; git@host:org/repo
     ((string-match "\\`[^@/:]+@\\([^:/]+\\):\\(.+\\)\\'" url)
      (format "https://%s/%s" (match-string 1 url) (match-string 2 url)))
     ;; https://[user@]host[:port]/org/repo, ssh://git@host[:port]/org/repo
     ((string-match "\\`[a-z+]+://\\(?:[^@/]+@\\)?\\([^:/]+\\)\\(?::[0-9]+\\)?/\\(.+\\)\\'" url)
      (format "https://%s/%s" (match-string 1 url) (match-string 2 url)))
     (t (user-error "Unrecognised remote URL: %s" remote-url)))))

(defun suhas/copy-permalink ()
  "Copy a link to this line (or the region's lines) at this commit (SPC g y).
Uses the remote of the branch's upstream, else `origin'."
  (interactive)
  (unless buffer-file-name
    (user-error "This buffer is not visiting a file"))
  (let* ((top (or (suhas/--git-string "rev-parse" "--show-toplevel")
                  (user-error "Not in a git repository")))
         (root (concat (file-remote-p default-directory) top))
         (upstream (suhas/--git-string "rev-parse" "--abbrev-ref" "@{upstream}"))
         (remote (if upstream (car (split-string upstream "/")) "origin"))
         (base (suhas/--repo-web-url
                (or (suhas/--git-string "remote" "get-url" remote)
                    (user-error "No remote `%s'" remote))))
         (commit (suhas/--git-string "rev-parse" "HEAD"))
         (path (mapconcat #'url-hexify-string
                          (split-string (file-relative-name
                                         (file-truename buffer-file-name)
                                         (file-truename root))
                                        "/")
                          "/"))
         (lines (suhas/line-range))
         (from (car lines))
         (to (cdr lines))
         (link (cond
                ((string-search "gitlab" base)
                 (format "%s/-/blob/%s/%s#L%d%s" base commit path from
                         (if (= from to) "" (format "-%d" to))))
                ((string-search "bitbucket" base)
                 (format "%s/src/%s/%s#lines-%d%s" base commit path from
                         (if (= from to) "" (format ":%d" to))))
                (t
                 (format "%s/blob/%s/%s#L%d%s" base commit path from
                         (if (= from to) "" (format "-L%d" to)))))))
    (kill-new link)
    (message "Copied %s%s" link
             (if (suhas/--git-string "branch" "-r" "--contains" "HEAD")
                 ""
               "  (this commit is not pushed yet)"))))

;; ---------------------------------------------------------------------------
;; Agent tasks -- one git worktree, workspace and terminal per task
;; ---------------------------------------------------------------------------
;; SPC p w   new task: branch + worktree beside the repo (REPO.worktrees/TASK),
;;           its own workspace, a terminal there running `suhas/agent-command'.
;;           Several agents work in parallel without touching each other's
;;           files; each worktree is a project of its own (SPC p p).
;; SPC g d   review: everything changed since the task began (commits and
;;           uncommitted edits) as one magit diff. Outside a task: since the
;;           branch left the default branch.
;; SPC p W   done: remove this task's worktree (its branch stays, to merge).

(defun suhas/agent-task (task)
  "Start agent TASK in a new worktree, workspace and terminal (SPC p w)."
  (interactive
   (list (let ((name (string-trim (read-string "Task (branch name): "))))
           (when (string-empty-p name) (user-error "No task name"))
           (replace-regexp-in-string "[^[:alnum:]._/-]+" "-" name))))
  (let* ((root (or (suhas/--git-string "rev-parse" "--show-toplevel")
                   (user-error "Not in a git repository")))
         ;; git's paths are on the host the repo is on; Emacs's names a
         ;; remote one with its /ssh:host: prefix.
         (local-dir (concat (directory-file-name root) ".worktrees/"
                            (string-replace "/" "-" task)))
         (dir (concat (file-remote-p default-directory) local-dir))
         (base (suhas/--git-string "rev-parse" "HEAD")))
    (when (file-exists-p dir)
      (user-error "%s exists already" (abbreviate-file-name dir)))
    (with-temp-buffer
      (unless (eq 0 (process-file "git" nil t nil "worktree" "add" "-b" task local-dir "HEAD"))
        (user-error "git worktree add: %s" (string-trim (buffer-string)))))
    ;; Where the task began, for SPC g d.
    (let ((default-directory (file-name-as-directory dir)))
      (process-file "git" nil nil nil "config" (format "branch.%s.semacs-base" task) base))
    (when (bound-and-true-p persp-mode)
      (persp-switch (format "%s:%s" (file-name-nondirectory root) task)))
    (let ((default-directory (file-name-as-directory dir)))
      (suhas/terminal-new task)
      (when (and suhas/agent-command (suhas/terminal-buffer-p (current-buffer)))
        (ghostel--send-string (concat suhas/agent-command "\r"))))
    (message "Task %s in %s" task (abbreviate-file-name dir))))

(defun suhas/agent-review ()
  "Diff of everything changed since the task began (SPC g d)."
  (interactive)
  (let* ((branch (or (suhas/--git-string "symbolic-ref" "--short" "HEAD")
                     (user-error "Not on a branch")))
         (base (or (suhas/--git-string "config" (format "branch.%s.semacs-base" branch))
                   (seq-some (lambda (ref) (suhas/--git-string "merge-base" "HEAD" ref))
                             '("origin/HEAD" "origin/main" "origin/master" "main" "master"))
                   (user-error "Cannot tell where %s began" branch))))
    (magit-diff-working-tree base)))

(defun suhas/agent-task-remove ()
  "Remove this task's worktree and its workspace (SPC p W).
The branch is kept for merging. git refuses while there are uncommitted
changes."
  (interactive)
  (let* ((top (or (suhas/--git-string "rev-parse" "--show-toplevel")
                  (user-error "Not in a git repository")))
         (remote (file-remote-p default-directory))
         (root (concat remote top))
         (common (or (suhas/--git-string "rev-parse" "--path-format=absolute"
                                         "--git-common-dir")
                     (user-error "git is too old for worktrees (needs 2.31+)")))
         (main (concat remote (file-name-directory (directory-file-name common))))
         ;; The workspace SPC p w made for it: REPO:BRANCH.
         (workspace (format "%s:%s" (file-name-nondirectory (directory-file-name main))
                            (suhas/--git-string "symbolic-ref" "--short" "HEAD"))))
    (when (file-equal-p main root)
      (user-error "This is the main checkout, not a task worktree"))
    (when (yes-or-no-p (format "Remove worktree %s (the branch stays)? "
                               (abbreviate-file-name root)))
      (let ((default-directory main))
        (with-temp-buffer
          (unless (eq 0 (process-file "git" nil t nil "worktree" "remove" top))
            (user-error "git worktree remove: %s" (string-trim (buffer-string))))))
      ;; With the slash: task "fix" must not take buffers of "fix-2". Case
      ;; ignored where file names do (Windows: git says C:/, Emacs c:/).
      (let ((prefix (file-name-as-directory (expand-file-name root)))
            (fold (file-name-case-insensitive-p main)))
        (dolist (buf (buffer-list))
          (when (string-prefix-p prefix
                                 (expand-file-name
                                  (buffer-local-value 'default-directory buf))
                                 fold)
            (let ((kill-buffer-query-functions nil)) (kill-buffer buf)))))
      (when (and (bound-and-true-p persp-mode)
                 (member workspace (persp-names))
                 (cdr (persp-names)))
        (persp-kill workspace))
      (message "Removed %s" (abbreviate-file-name root)))))

(suhas/leader
 "p w" #'suhas/agent-task
 "p W" #'suhas/agent-task-remove
 "g d" #'suhas/agent-review)

(suhas/leader
 "g"   "git"
 "g s" #'magit-status
 "g l" #'magit-log-current
 "g b" #'magit-blame
 "g r" #'magit-list-repositories
 "g h" #'diff-hl-show-hunk
 "g x" #'diff-hl-revert-hunk
 "g y" #'suhas/copy-permalink
 "g m"   "merge conflicts"
 "g m n" #'smerge-next
 "g m p" #'smerge-prev
 "g m u" #'smerge-keep-upper
 "g m l" #'smerge-keep-lower
 "g m b" #'smerge-keep-base
 "g m a" #'smerge-keep-all
 "g m e" #'smerge-ediff
 "g m r" #'smerge-refine
 "g m f" #'smerge-vc-next-conflict)

;;; magit.el ends here
