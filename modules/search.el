;;; search.el --- Find files, projects, text and definitions  -*- lexical-binding: t; -*-
;;;
;;; THE MENTAL MODEL
;;;
;;;   project.el owns  "WHICH project am I in, and which FILE inside it"
;;;       SPC p p   switch project (new repos are discovered automatically)
;;;       SPC p f   fuzzy-find a file in the current project
;;;
;;;   consult owns     "search ACROSS many files / INSIDE files"
;;;       SPC s f   find a file by NAME in ALL your repos   (fd)
;;;       SPC s g   grep inside the current project         (ripgrep)
;;;       SPC s G   grep inside ALL your repos              (ripgrep)
;;;       SPC s s   search the current buffer               (consult-line)
;;;       SPC s i   jump to a symbol in this file           (imenu)
;;;
;;;   recent files:   SPC SPC (also lists recent files) or SPC f r
;;;   definitions:    gd or M-. (jump)   M-, (jump back)   M-? (references)
;;;
;;; A "project" = any folder containing .git OR an empty file named
;;; .project (SPC p n creates it; use it for folders that are not git
;;; repos, e.g. a flat ~/cpp practice folder).
;;;
(require 'cl-lib)

;;; WHERE your repos live is `suhas/repo-root-candidates' in settings.el
;;; (override it in local.el).

;;; ============================================================
;;; REPO ROOTS
;;; ============================================================

(defun suhas/repo-roots ()
  "Existing directories from `suhas/repo-root-candidates' (re-checked each call)."
  (delete-dups
   (seq-filter #'file-directory-p
               (mapcar #'expand-file-name suhas/repo-root-candidates))))

;;; ============================================================
;;; PROJECT.EL
;;; ============================================================

(use-package project
  :ensure nil
  :custom
  (project-list-file (expand-file-name "projects" user-emacs-directory))
  ;; A folder with this file is a project even without git (project.el
  ;; picks the NEAREST marker or .git above the file). Deliberately NOT
  ;; package.json / Makefile / ...: in a monorepo (several services each
  ;; with a package.json) those would split one repo into many projects.
  (project-vc-extra-root-markers '(".project"))
  ;; After switching, go straight to the file list (no command menu).
  (project-switch-commands #'project-find-file)
  ;; One compilation buffer per project (*SERVICE-compilation*): building
  ;; one service never replaces another one's output.
  (project-compilation-buffer-name-function #'project-prefixed-buffer-name))

;; M-? fallbacks and project-find-regexp search with ripgrep when present.
(defun suhas/--xref-use-ripgrep ()
  "Make xref search with ripgrep when it is installed."
  (when (executable-find "rg")
    (setq xref-search-program 'ripgrep)))
(with-eval-after-load 'xref
  (suhas/--xref-use-ripgrep))

;;; ============================================================
;;; BUILD AND TEST — from the project root
;;; ============================================================

(defun suhas/--guess-test-command (root)
  "A test command for the project at ROOT, from its build files, or nil."
  (let ((has (lambda (file) (file-exists-p (expand-file-name file root)))))
    (cond
     ((funcall has "go.mod") "go test ./...")
     ((funcall has "Cargo.toml") "cargo test")
     ((funcall has "mvnw") "./mvnw test")
     ((funcall has "pom.xml") "mvn test")
     ((funcall has "gradlew") "./gradlew test")
     ((or (funcall has "build.gradle") (funcall has "build.gradle.kts")) "gradle test")
     ((funcall has "pnpm-lock.yaml") "pnpm test")
     ((funcall has "yarn.lock") "yarn test")
     ((funcall has "package.json") "npm test")
     ((seq-some has '("pyproject.toml" "pytest.ini" "setup.py" "tox.ini")) "pytest")
     ((funcall has "Makefile") "make test"))))

(defun suhas/project-test ()
  "Run the project's tests from its root (SPC p t).
The command is `suhas/test-command' (settable per project in
.dir-locals.el) or a guess from the build files; you confirm or edit it
first. Output goes to the project's own compilation buffer."
  (interactive)
  (let* ((pr (or (project-current) (user-error "Not in a project")))
         (default-directory (project-root pr))
         (command (read-shell-command
                   "Test command: "
                   (or suhas/test-command
                       (suhas/--guess-test-command default-directory))
                   'compile-history))
         (compilation-buffer-name-function #'project-prefixed-buffer-name))
    (compile command)))

(defvar suhas/--last-project-scan 0
  "`float-time' of the last repo-root scan (throttles `suhas/project-rescan').")

(defun suhas/--project-root-p (dir)
  "Non-nil if DIR is a project root: it has .git (file or folder) or .project."
  (or (file-exists-p (expand-file-name ".git" dir))
      (file-exists-p (expand-file-name ".project" dir))))

(defun suhas/--scan-for-projects (dir depth)
  "Project roots at or below DIR, looking at most DEPTH levels down.
A project root is returned as-is and never searched further, so a
monorepo is one project, not one per subfolder."
  (cond
   ((suhas/--project-root-p dir) (list (file-name-as-directory dir)))
   ((<= depth 0) nil)
   (t
    (let (found)
      (dolist (sub (ignore-errors
                     (directory-files dir t directory-files-no-dot-files-regexp)))
        (let ((name (file-name-nondirectory sub)))
          (when (and (file-directory-p sub)
                     (not (string-prefix-p "." name))
                     (not (member name suhas/repo-scan-ignore)))
            (setq found (nconc found (suhas/--scan-for-projects sub (1- depth)))))))
      found))))

(defun suhas/project-rescan (&optional force)
  "Register every project found under `suhas/repo-roots'.
project.el only learns about a project when you run a project command in
it; this makes freshly cloned repos show up without that. The scan
looks `suhas/repo-root-depth' levels down and is throttled to once per
`suhas/project-rescan-interval' seconds unless FORCE (always, interactively).
Returns the number of newly registered projects."
  (interactive (list t))
  (require 'project)
  (let ((added 0))
    (when (or force
              (> (- (float-time) suhas/--last-project-scan)
                 suhas/project-rescan-interval))
      (setq suhas/--last-project-scan (float-time))
      (let ((known (project-known-project-roots)))
        (dolist (root (suhas/repo-roots))
          (dolist (dir (suhas/--scan-for-projects root suhas/repo-root-depth))
            (unless (seq-some (lambda (k) (file-equal-p k dir)) known)
              (when-let* ((pr (project-current nil dir)))
                (project-remember-project pr)
                (push dir known)
                (cl-incf added)))))))
    (when (called-interactively-p 'interactive)
      (message "Project rescan: %d new project(s) found" added))
    added))

(defun suhas/project-switch ()
  "Pick any project (rescanned first), switch perspective, find a file."
  (interactive)
  (suhas/project-rescan)
  (let ((dir (project-prompt-project-dir)))
    ;; One perspective per project keeps buffers separated (perspective.el).
    (when (bound-and-true-p persp-mode)
      (persp-switch (file-name-nondirectory (directory-file-name dir))))
    (let ((default-directory dir))
      (call-interactively #'project-find-file))))

(defun suhas/project-mark (dir)
  "Make DIR a project even though it is not a git repo (creates .project)."
  (interactive (list (read-directory-name "Mark as project: " default-directory nil t)))
  (let ((marker (expand-file-name ".project" dir)))
    (unless (file-exists-p marker)
      (write-region "" nil marker nil 'silent))
    (message "%s is now a project" (abbreviate-file-name dir))))

;;; ============================================================
;;; SEARCH ACROSS ALL YOUR REPOS (consult + fd / ripgrep)
;;; ============================================================

;; consult-fd / consult-ripgrep accept a LIST of directories. We run them
;; from ~ so the paths shown are short ("code/app/src/main.c").
(defun suhas/with-repo-roots (command)
  "Call consult COMMAND with all existing repo roots as search paths."
  (let ((roots (suhas/repo-roots))
        (default-directory (file-name-as-directory (expand-file-name "~"))))
    (unless roots
      (user-error "No repo roots exist; set `suhas/repo-root-candidates' in local.el"))
    (funcall command roots)))

(defun suhas/find-file-everywhere ()
  "Find a file by NAME in all repos (type 2+ characters; fd regex, AND of words)."
  (interactive)
  (suhas/with-repo-roots #'consult-fd))

(defun suhas/grep-everywhere ()
  "Search file CONTENTS in all repos with ripgrep."
  (interactive)
  (suhas/with-repo-roots #'consult-ripgrep))

(defun suhas/grep-project ()
  "Search file CONTENTS in the current project (all repos if not in one)."
  (interactive)
  (if-let* ((pr (project-current)))
      (consult-ripgrep (project-root pr))
    (message "Not in a project -- searching all repos")
    (suhas/grep-everywhere)))

;; Global fallbacks that also work where the SPC leader does not (magit
;; in emacs state, speedbar, ghostel...).
(global-set-key (kbd "C-c f") #'suhas/find-file-everywhere)
(global-set-key (kbd "C-c g") #'suhas/grep-project)

;;; ============================================================
;;; REMEMBERING THINGS (recent files, cursor position, histories)
;;; ============================================================

(defvar suhas/recentf-timer nil
  "Idle timer that saves the recent-files list (kept so a reload replaces it).")

(defun suhas/recentf-save-quietly ()
  "Save the recent-files list without a message."
  (let ((inhibit-message t))
    (recentf-save-list)))

(use-package recentf
  :ensure nil
  :custom
  ;; Default is 20: far too few for "reopen something from last week".
  (recentf-max-saved-items 500)
  ;; Never stat remote (TRAMP) files while cleaning the list: an unreachable
  ;; host would freeze Emacs. Remote files are not remembered.
  (recentf-auto-cleanup 'never)
  (recentf-exclude `("\\`/[a-z]+:" "\\.elc\\'" "\\.git/" "/node_modules/"
                     "/elpa/" "/eln-cache/" "/backups/" "/auto-saves/"
                     ,#'suhas/--temp-file-p))
  :config
  ;; Normally the list is written only on a clean exit; a crash lost it.
  (when (timerp suhas/recentf-timer)
    (cancel-timer suhas/recentf-timer))
  (setq suhas/recentf-timer
        (run-with-idle-timer 300 t #'suhas/recentf-save-quietly)))

(use-package savehist
  :ensure nil
  :custom
  (history-length 500)
  (savehist-additional-variables '(search-ring regexp-search-ring)))

(defun suhas/memory-first-input ()
  "Start recent-file and history tracking (first keypress)."
  (let ((inhibit-message t))   ; no "Loading recentf..." in the echo area
    (recentf-mode 1))
  ;; Files opened from the command line were visited before this ran.
  (dolist (buf (buffer-list))
    (when-let* ((file (buffer-file-name buf)))
      (recentf-add-file file)))
  (savehist-mode 1))
(add-hook 'suhas/first-input-hook #'suhas/memory-first-input)

;; Reopen a file at the line where you left it. (On from the start: it
;; has to see the very first file.)
(save-place-mode 1)

;; Dired buffers refresh themselves when the directory changed on disk.
(with-eval-after-load 'dired
  (setq dired-auto-revert-buffer #'dired-directory-changed-p)
  ;; `a' (open in THIS buffer) is a "disabled command"; just allow it.
  (put 'dired-find-alternate-file 'disabled nil))

;;; ============================================================
;;; SPEEDBAR -- the sidebar: project tree (f) and buffers (b)
;;; ============================================================

;; Stock speedbar in a window (new in Emacs 31) never runs `speedbar-mode':
;; its buffer stays editable (TAB inserted spaces) and ignores the mouse.
;; Its window also refuses `other-window', and the tree changes root with
;; every file you visit. Here it is a normal read-only window next to the
;; others, rooted at the PROJECT and opened at the current file.

(defvar suhas/speedbar--root nil
  "Project root the tree last switched to by itself.")

(defun suhas/speedbar--window ()
  "The sidebar's window in this frame, or nil.
Also tells speedbar, which loses track when the workspace changes."
  (when (buffer-live-p (bound-and-true-p speedbar-buffer))
    (setq speedbar--window (get-buffer-window speedbar-buffer))))

(defun suhas/speedbar--files-p ()
  "Non-nil when the sidebar shows the file tree."
  (equal speedbar-initial-expansion-list-name "files"))

(defun suhas/speedbar--follow-project (fn &rest args)
  "Around speedbar's idle update FN: change root only with the project.
A root you picked yourself (. or ^) stays until then. Never lists a
remote directory by itself."
  (cond
   ((not (suhas/speedbar--files-p)) (apply fn args))
   ((file-remote-p default-directory) nil)
   (t (let* ((pr (project-current))
             (root (expand-file-name (if pr (project-root pr) default-directory))))
        (unless (and speedbar-shown-directories
                     (equal root suhas/speedbar--root))
          (setq suhas/speedbar--root root)
          (let ((default-directory root)) (apply fn args)))))))

(defun suhas/speedbar--reveal (file)
  "In the tree, open the folders down to FILE and put point on it."
  (when (and file (suhas/speedbar--files-p)
             (file-in-directory-p file default-directory))
    (let ((dir (expand-file-name default-directory)))
      (dolist (part (butlast (split-string (file-relative-name file dir) "/")))
        (setq dir (concat dir part "/"))
        (when (and dir (not (member dir speedbar-shown-directories)))
          (if (ignore-errors (speedbar-directory-line dir))
              (speedbar-expand-line)
            (setq dir "")))))
    (when (speedbar-find-selected-file (expand-file-name file))
      (speedbar-position-cursor-on-line))))

(defun suhas/toggle-speedbar-window-focus ()
  "Open the sidebar / jump into it / jump back where you were (C-x l)."
  (interactive)
  (require 'speedbar)
  (let ((win (suhas/speedbar--window))
        (file (and buffer-file-name (not (file-remote-p buffer-file-name))
                   buffer-file-name)))
    (if (and win (eq win (selected-window)))
        (select-window (or (get-mru-window nil t t) win))
      (unless (buffer-live-p speedbar-buffer)
        (with-current-buffer (setq speedbar-buffer
                                   (get-buffer-create speedbar--buffer-name))
          (speedbar-mode)))
      (unless win
        (speedbar-window-mode 1)
        (setq win (suhas/speedbar--window))
        (set-window-parameter win 'no-other-window nil))
      (speedbar-update-localized-contents)
      (select-window win)
      (speedbar-refresh)                ; files created or deleted meanwhile
      (suhas/speedbar--reveal file))))

(defun suhas/speedbar-close ()
  "Close the sidebar; its tree stays as it is for the next time."
  (interactive)
  (when (suhas/speedbar--window)
    (speedbar-window--close t)))

(defun suhas/speedbar--leave (&rest _)
  "Before opening something from the sidebar: go to the last editing window."
  (when (eq (selected-window) (suhas/speedbar--window))
    (when-let* ((win (get-mru-window nil nil t)))
      (select-window win))))

(defun suhas/speedbar-open (&optional click)
  "Open the file, buffer or tag on this line; fold or unfold a folder.
With CLICK (the mouse), act on what is under the pointer: [+] or name."
  (interactive)
  (cond ((save-excursion (beginning-of-line)
                         (looking-at "[0-9]+: *[<{][-+][>}]"))
         (speedbar-toggle-line-expansion))
        (click (speedbar-do-function-pointer))
        (t (speedbar-edit-line))))

(defun suhas/speedbar-setup ()
  "Sidebar buffer: highlight the line; a click does what RET does."
  (hl-line-mode 1)
  (setq dframe-mouse-click-function #'suhas/speedbar-open))

(defun suhas/speedbar-peek ()
  "Like RET, but stay in the sidebar."
  (interactive)
  (save-selected-window (suhas/speedbar-open)))

(defun suhas/speedbar-set-root ()
  "Make the folder on this line the root of the tree."
  (interactive)
  (speedbar-edit-line))                 ; speedbar's own action on a folder

(defun suhas/speedbar-toggle-buffers ()
  "Switch the sidebar between the buffer list and the file tree."
  (interactive)
  (speedbar-change-initial-expansion-list
   (if (suhas/speedbar--files-p) "quick buffers" "files")))

(defun suhas/speedbar-kill-buffer ()
  "Kill the buffer on this line and stay on the line."
  (interactive)
  (let ((line (line-number-at-pos)))
    (speedbar-buffer-kill-buffer)
    (goto-char (point-min))
    (forward-line (1- line))
    (speedbar-position-cursor-on-line)))

(defun suhas/speedbar-new-file ()
  "Create a file in the folder on this line."
  (interactive)
  (let* ((item (or (speedbar-line-file) default-directory))
         (file (read-file-name "New file: "
                               (if (file-directory-p item)
                                   (file-name-as-directory item)
                                 (file-name-directory item)))))
    (suhas/speedbar--leave)
    (find-file file)))

(defun suhas/speedbar-help ()
  "Show the sidebar's keys in the echo area."
  (interactive)
  (message "%s" "RET open  o open, stay here  TAB fold  n/p move  b buffers/files  C-x l back  q close
Tree: . make this folder the root  ^ parent  N new file  M new folder  R rename  C copy  D delete  g refresh
Buffers: k kill  r revert"))

(use-package speedbar
  :ensure nil
  :bind (("C-x l" . suhas/toggle-speedbar-window-focus)
         :map speedbar-mode-map         ; parent of the tree and buffers maps
         ("<remap> <speedbar-edit-line>" . suhas/speedbar-open)
         ("<remap> <speedbar-buffer-kill-buffer>" . suhas/speedbar-kill-buffer)
         ("TAB" . speedbar-toggle-line-expansion)
         ("o" . suhas/speedbar-peek)
         ("b" . suhas/speedbar-toggle-buffers)
         ("." . suhas/speedbar-set-root)
         ("^" . speedbar-up-directory)
         ("N" . suhas/speedbar-new-file)
         ("?" . suhas/speedbar-help)
         ("q" . suhas/speedbar-close))
  :hook (speedbar-mode . suhas/speedbar-setup)
  :custom
  (speedbar-prefer-window t)
  (speedbar-window-default-width 30)
  (speedbar-use-images nil)
  (speedbar-verbosity-level 0)          ; no "Refreshing speedbar..."
  ;; Every file, dotfiles too; only .git is hidden.
  (speedbar-show-unknown-files t)
  (speedbar-directory-unshown-regexp "\\`\\.git\\'")
  :config
  ;; Files whose functions TAB can list (imenu), besides the built-in ones.
  (speedbar-add-supported-extension
   '(".tsx?" ".jsx" ".go" ".rs" ".css" ".sh" ".org" ".md" ".json" ".ya?ml"))
  ;; While idle only mark the current file: the other checks look for RCS
  ;; and object files next to every single file.
  (setf (alist-get "files" speedbar-stealthy-function-list nil nil #'equal)
        '(speedbar-update-current-file))
  (advice-add 'speedbar-update-localized-contents
              :around #'suhas/speedbar--follow-project)
  ;; Files, tags and buffers (also by mouse) open in an editing window.
  (advice-add 'speedbar-find-file-in-frame :before #'suhas/speedbar--leave)
  (advice-add 'speedbar-buffer-click :before #'suhas/speedbar--leave)
  ;; C-w h / j / k / l ... move between windows from here too.
  (with-eval-after-load 'evil
    (keymap-set speedbar-mode-map "C-w" evil-window-map)))

;;; search.el ends here
