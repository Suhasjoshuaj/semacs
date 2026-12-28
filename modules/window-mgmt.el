;;; window-mgmt.el --- Workspaces (perspective.el) and window helpers  -*- lexical-binding: t; -*-
;;;
;;; ONE workspace system: perspective.el. Each perspective is a named
;;; workspace with its OWN buffer list and window layout (a project, its
;;; files, its terminals). `SPC p p' makes one per project automatically.
;;;
;;;   SPC v n   switch / create by name           M-1 .. M-9  jump by number
;;;   SPC v l/h next / previous                   SPC v b     buffers of THIS one
;;;   SPC v k   kill                              SPC v r     rename
;;;   SPC v a   pull an existing buffer in

;; Switched on at the first keypress (55 ms less startup); the first
;; workspace takes every buffer that exists by then.
(use-package perspective
  :custom
  (persp-suppress-no-prefix-key-warning t)
  ;; Oldest first, so M-2 keeps meaning "the second one I opened".
  (persp-sort 'oldest)
  (persp-initial-frame-name "1")
  (persp-state-default-file (expand-file-name "persp-state" user-emacs-directory)))
(when (fboundp 'persp-mode)               ; installed
  (add-hook 'suhas/first-input-hook #'persp-mode))

;;; ============================================================
;;; SAVED WORKSPACES — survive a restart or a crash
;;; ============================================================

;; Each workspace's files, dired buffers and window layout (terminals are
;; not restorable). Saved on exit and while idle, but only when there is
;; more than the initial workspace: a quick one-file session must not
;; overwrite a real saved state. SPC v s saves by hand, SPC v o restores.

(defun suhas/workspace-save ()
  "Save every workspace's buffers and layout (SPC v s)."
  (interactive)
  (persp-state-save persp-state-default-file)
  (message "Workspaces saved"))

(defun suhas/workspace-restore ()
  "Reopen the workspaces saved last time (SPC v o)."
  (interactive)
  (unless (file-exists-p persp-state-default-file)
    (user-error "No saved workspaces yet (SPC v s saves them)"))
  (persp-state-load persp-state-default-file)
  ;; Terminals and the sidebar cannot be restored; their (dedicated)
  ;; windows came back locked on *scratch*. Remove them.
  (let ((current (persp-current-name)))
    (dolist (name (persp-names))
      (persp-switch name 'norecord)
      (dolist (win (seq-filter #'window-dedicated-p (window-list)))
        (set-window-dedicated-p win nil)
        (ignore-errors (delete-window win))))
    (persp-switch current 'norecord)))

(defun suhas/--workspace-autosave ()
  "Save the workspaces quietly when there is more than the initial one."
  (when (and (bound-and-true-p persp-mode)
             (cdr (persp-names)))
    (let ((inhibit-message t)
          (message-log-max nil))
      (with-demoted-errors "semacs workspace save: %S"
        (persp-state-save persp-state-default-file)))))
(add-hook 'kill-emacs-hook #'suhas/--workspace-autosave)

(defvar suhas--workspace-timer nil
  "Idle timer for `suhas/--workspace-autosave' (kept so a reload replaces it).")
(when (timerp suhas--workspace-timer)
  (cancel-timer suhas--workspace-timer))
(setq suhas--workspace-timer
      (and suhas/workspace-autosave-interval
           (run-with-idle-timer suhas/workspace-autosave-interval t
                                #'suhas/--workspace-autosave)))

(suhas/leader
 "v s" #'suhas/workspace-save
 "v o" #'suhas/workspace-restore)

(defun suhas/persp-switch-nth (n)
  "Switch to the Nth workspace (1-based) in creation order."
  (unless (bound-and-true-p persp-mode)
    (user-error "Workspaces are off (perspective not installed yet?)"))
  (let ((name (nth (1- n) (persp-names))))
    (if name
        (persp-switch name)
      (message "No workspace %d (there are %d)" n (length (persp-names))))))

(defun suhas/persp-switch-by-key ()
  "Switch to the workspace whose number is the digit just typed (M-1 .. M-9)."
  (interactive)
  (suhas/persp-switch-nth (- (event-basic-type last-command-event) ?0)))

(dotimes (i 9)
  (keymap-global-set (format "M-%d" (1+ i)) #'suhas/persp-switch-by-key))

(defun suhas/rotate-windows ()
  "Rotate the buffers of the editing windows (SPC w r)."
  (interactive)
  (let* ((windows (seq-remove #'window-dedicated-p   ; not the terminal panel
                              (window-list nil 'no-minibuffer)))
         (buffers (mapcar #'window-buffer windows)))
    (dotimes (i (length windows))
      (set-window-buffer (nth i windows)
                         (nth (mod (1+ i) (length windows)) buffers)))))

(keymap-global-set "C-x -" #'shrink-window)
(keymap-global-set "C-x |" #'shrink-window-horizontally)

;;; window-mgmt.el ends here
