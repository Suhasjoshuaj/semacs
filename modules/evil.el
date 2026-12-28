;;; evil.el --- Vim layer (toggleable) and the general key bindings  -*- lexical-binding: t; -*-
;;;
;;; The leader keymap itself (`suhas/leader-map', `suhas/leader') lives in
;;; core.el and does not need Evil. This file connects it to SPC and holds
;;; the bindings that do not belong to a single module.

;;; ============================================================
;;; EVIL
;;; ============================================================

;; Evil 1.15 on Emacs 31: `evil-initializing-p' reads the deferred-buffer
;; queue `evil-mode-buffers', which `define-globalized-minor-mode' no
;; longer defines -> "(void-variable evil-mode-buffers)" after every
;; command. `defvar' never overwrites a bound value, so this is harmless
;; once Evil defines it itself.
(defvar evil-mode-buffers nil)

;; Defined before Evil's :config below, which fills its keymap.
(define-minor-mode suhas/leader-mode
  "Global mode whose keymap carries the SPC leader for Evil states."
  :global t
  :group 'convenience
  :keymap (make-sparse-keymap))

;; Reading buffers stay in Emacs state with their own keys (q, RET, n/p,
;; SPC scroll, g, Info's l/u ...); Vim keys only got in their way. The
;; leader is C-c SPC there. Each mode is listed by name: initial states are
;; inherited, so plain `special-mode' would also capture every tabulated
;; list. Derived modes follow their parent (grep from compilation, the
;; grep/xref/occur edit modes).
(defconst suhas/--reading-modes
  '(help-mode Info-mode compilation-mode grep-mode xref--xref-buffer-mode
    messages-buffer-mode shortdoc-mode apropos-mode Man-mode woman-mode
    occur-mode flymake-diagnostics-buffer-mode
    flymake-project-diagnostics-mode nov-mode)
  "Major modes kept in Evil's Emacs state with their native keys.")

(use-package evil
  :commands (evil-local-mode)
  :init
  ;; All of these are read while Evil loads.
  (setq evil-want-keybinding nil        ; no Vim keys in special buffers
        evil-want-C-u-scroll t          ; C-u scrolls up, as in Vim
        evil-split-window-below t
        evil-vsplit-window-right t
        evil-respect-visual-line-mode t  ; j/k follow wrapped lines
        ;; Insert state types with Emacs keys (C-a, C-e, C-k, C-w, C-y ...).
        ;; Still Evil's insert state: `.', counts (3ihello) and one undo
        ;; step per insert keep working. ESC (to normal) and C-z stay Evil's.
        ;; Read when Evil loads, so it must be set here, not in :config.
        evil-disable-insert-state-bindings t)
  :config
  ;; C-r redoes, with Emacs's built-in undo. Must go through the setter:
  ;; a plain `setq' leaves Evil's redo function unset.
  (evil-set-undo-system 'undo-redo)

  ;; Emacs keys in insert state (see :init) even when Evil was loaded
  ;; before :init ran (a first start byte-compiles it while installing).
  ;; What the option's setter does, without loading the Customize UI
  ;; (`customize-set-variable' cost ~25 ms of startup).
  (evil-update-insert-state-bindings nil t)

  ;; Normal state binds M-. to `evil-repeat-pop-next', hiding xref's
  ;; jump-to-definition (`gd' does the same job), and C-. to
  ;; `evil-repeat-pop', hiding the terminal map (terminal.el).
  (keymap-unset evil-normal-state-map "M-." t)
  (keymap-unset evil-normal-state-map "C-." t)

  ;; dired, magit, ibuffer and speedbar keep their native keys (Emacs
  ;; state), as do the reading buffers (`suhas/--reading-modes' above).
  ;; (`magit-mode' covers every magit buffer; the repo list is separate.)
  (dolist (mode (append '(dired-mode magit-mode magit-repolist-mode ibuffer-mode
                                  speedbar-mode)
                        suhas/--reading-modes))
    (evil-set-initial-state mode 'emacs))

  ;; gc comments: gcc this line, 3gcc three lines, gcap a paragraph, gc in
  ;; visual state the selection. Uncomments when the lines already are.
  (evil-define-operator suhas/evil-comment (beg end)
    "Comment or uncomment the lines from BEG to END."
    :move-point nil
    (comment-or-uncomment-region beg end))
  (evil-define-key* '(normal visual) 'global (kbd "gc") #'suhas/evil-comment)

  ;; C-n / C-p: right after p / P they still cycle the paste through older
  ;; kills (Evil's paste-pop); anywhere else they move a line, as in Vim
  ;; and in Emacs (Evil alone made them an error there). Through the
  ;; mode's remapping, so a terminal's j/k rules apply.
  (evil-define-motion suhas/evil-next-line-or-paste-pop (count)
    "Cycle the paste just made (C-n), else move COUNT lines down."
    :type line
    (cond ((memq last-command '(evil-paste-after evil-paste-before evil-visual-paste))
           (evil-paste-pop-next (or count 1)))
          ((and (fboundp 'suhas/terminal-paste-pop)       ; p / P in a terminal
                (suhas/terminal-paste-pop (- (or count 1)))))
          (t (funcall (or (command-remapping #'evil-next-line) #'evil-next-line)
                      count))))
  (evil-define-motion suhas/evil-previous-line-or-paste-pop (count)
    "Cycle the paste just made backwards (C-p), else move COUNT lines up."
    :type line
    (cond ((memq last-command '(evil-paste-after evil-paste-before evil-visual-paste))
           (evil-paste-pop (or count 1)))
          ((and (fboundp 'suhas/terminal-paste-pop)
                (suhas/terminal-paste-pop (or count 1))))
          (t (funcall (or (command-remapping #'evil-previous-line)
                          #'evil-previous-line)
                      count))))
  (evil-define-key* '(normal visual) 'global
    (kbd "C-n") #'suhas/evil-next-line-or-paste-pop
    (kbd "C-p") #'suhas/evil-previous-line-or-paste-pop)

  ;; / and ? show the match count (3/12) like C-s: Evil's prompt replaced
  ;; the one `isearch-lazy-count' writes it into. Outermost, as Evil's own
  ;; advice is (re)applied when its search code loads.
  (advice-add 'isearch-message-prefix :filter-return #'suhas/--search-count
              '((depth . -90)))

  ;; SPC = leader in normal/visual/motion state. An intercept map, so no
  ;; mode's own SPC binding can shadow it.
  (dolist (state '(normal visual motion))
    (evil-define-key* state suhas/leader-mode-map (kbd "SPC") suhas/leader-map)
    (evil-make-intercept-map
     (evil-get-auxiliary-keymap suhas/leader-mode-map state t t) state))
  (suhas/leader-mode 1))

(defun suhas/--search-count (prompt)
  "Filter PROMPT of `isearch-message-prefix': put the count before Evil's."
  (if (and isearch-lazy-count (bound-and-true-p evil-search-prompt))
      (concat (isearch-lazy-count-format) prompt)
    prompt))

;; Evil binds C-w C-f to ffap's command without loading ffap.
(autoload 'ffap-other-window "ffap" nil t)

(defun suhas/maybe-enable-evil ()
  "Turn Evil on at startup unless `suhas/vim-mode-enabled' is nil.
Not installed yet: nothing (the failed install was reported). An error
here (a broken package) is reported, never fatal."
  (when (and suhas/vim-mode-enabled (fboundp 'evil-mode))
    (with-demoted-errors "semacs: could not start Evil: %S"
      (evil-mode 1))))

;; Loading Evil takes 0.3-0.4 s (it pulls in flyspell, calc, shell ...).
;; Done once the first frame is drawn instead of before it: the window
;; shows that much sooner, and keys typed meanwhile wait for Evil.
(defun suhas/--enable-evil-after-startup ()
  "Turn Evil on as soon as Emacs is idle after startup."
  (run-with-idle-timer 0 nil #'suhas/maybe-enable-evil))
(add-hook 'emacs-startup-hook #'suhas/--enable-evil-after-startup)

(defun suhas/--require-evil ()
  "Load Evil, or say plainly that it is not installed."
  (unless (require 'evil nil t)
    (user-error "Vim keys: the evil package is not installed yet \
\(it installs on a start with network access)")))

(defun suhas/toggle-vim-mode ()
  "Toggle Evil globally (SPC c v / C-c v)."
  (interactive)
  (suhas/--require-evil)
  (setq suhas/vim-mode-enabled (not suhas/vim-mode-enabled))
  (evil-mode (if suhas/vim-mode-enabled 1 -1))
  (message "%s keys" (if suhas/vim-mode-enabled "Vim" "Emacs")))

(defun suhas/evil-local-mode-toggle ()
  "Toggle Evil for the current buffer only (SPC c l)."
  (interactive)
  (suhas/--require-evil)
  (evil-local-mode 'toggle)
  (message "This buffer: %s keys" (if evil-local-mode "Vim" "Emacs")))

;;; ============================================================
;;; LAST CHANGE — g ; g , and the . mark
;;; ============================================================

;; Evil binds g ; / g , and its `. mark to `goto-last-change' from the
;; goto-chg package, which it does not declare as a dependency: without it
;; all three were errors. This is the same idea read straight from the
;; buffer's undo list (built in). goto-chg, if ever installed, wins.

(defvar-local suhas--change-index nil
  "Which change (0 = newest) g ; / g , went to last in this buffer.")

(defun suhas/--change-positions ()
  "Where this buffer changed, newest first: one place per line, at most 100."
  (let ((positions nil) (n 0))
    (catch 'done
      (dolist (entry (and (listp buffer-undo-list) buffer-undo-list))
        (when-let* ((pos (pcase entry
                           ;; Text inserted from BEG to END: its last character.
                           (`(,(and beg (pred integerp)) . ,(and end (pred integerp)))
                            (max beg (1- end)))
                           ;; Text deleted at POS.
                           (`(,(pred stringp) . ,(and pos (pred integerp)))
                            (abs pos)))))
          (setq pos (max (point-min) (min pos (point-max))))
          ;; A run of edits on one line is one change.
          (unless (and positions
                       (save-excursion
                         (goto-char (min pos (car positions)))
                         (<= (max pos (car positions)) (line-end-position))))
            (push pos positions)
            (when (>= (incf n) 100) (throw 'done nil))))))
    (nreverse positions)))

(defun suhas/--goto-change (step)
  "Go STEP changes further back (negative: towards the newest)."
  (let* ((positions (or (suhas/--change-positions)
                        (user-error "No changes in this buffer")))
         (again (memq last-command '(goto-last-change goto-last-change-reverse
                                     suhas/goto-last-change
                                     suhas/goto-last-change-reverse)))
         (index (+ (if (and again suhas--change-index) suhas--change-index -1) step)))
    (cond ((< index 0) (user-error "This is the newest change"))
          ((>= index (length positions)) (user-error "No older change")))
    (setq suhas--change-index index)
    (goto-char (nth index positions))))

(defun suhas/goto-last-change (&optional count)
  "Go to where this buffer last changed (g ;). Again: the change before.
With COUNT, that many changes back."
  (interactive "p")
  (suhas/--goto-change (prefix-numeric-value count)))

(defun suhas/goto-last-change-reverse (&optional count)
  "After g ;, go back towards the newest change (g ,)."
  (interactive "p")
  (suhas/--goto-change (- (prefix-numeric-value count))))

(unless (fboundp 'goto-last-change)
  (defalias 'goto-last-change #'suhas/goto-last-change)
  (defalias 'goto-last-change-reverse #'suhas/goto-last-change-reverse))

;;; ============================================================
;;; PER-MODE TOUCHES
;;; ============================================================

;; Emacs-state buffers have no Evil leader, so SPC opens the same leader
;; map there. A minor mode, because several magit modes bind SPC in their
;; own keymap and minor-mode maps win over every major-mode map.
;; (In magit, scroll the diff with C-v / M-v instead of SPC; in ibuffer,
;; n / p move; in the sidebar, TAB folds.)
(define-minor-mode suhas/emacs-leader-mode
  "SPC opens `suhas/leader-map' in this (Emacs-state) buffer."
  :keymap (let ((map (make-sparse-keymap)))
            (keymap-set map "SPC" suhas/leader-map)
            map))

(dolist (hook '(dired-mode-hook magit-mode-hook magit-repolist-mode-hook
                ibuffer-mode-hook speedbar-mode-hook))
  (add-hook hook #'suhas/emacs-leader-mode))

;; Editing file names in dired (C-x C-q): SPC types a space there. The
;; leader comes back on C-c C-c / C-c C-k, which return to dired without
;; running dired's mode hook.
(defun suhas/--wdired-leader-off ()
  "Let SPC type a space while editing file names (wdired)."
  (suhas/emacs-leader-mode -1))
(defun suhas/--wdired-leader-on (&rest _)
  "Give dired its SPC leader back after editing file names."
  (suhas/emacs-leader-mode 1))
(add-hook 'wdired-mode-hook #'suhas/--wdired-leader-off)
(advice-add 'wdired-change-to-dired-mode :after #'suhas/--wdired-leader-on)

;;; ============================================================
;;; ESCAPE
;;; ============================================================

;; C-c ESC and C-x ESC: back to Evil's normal state from anywhere, also
;; while typing in a terminal (where plain ESC belongs to the program).
;; These bind the Escape KEY, not the Meta prefix: Alt chords such as
;; C-x M-: keep working. Terminal Emacs tells a lone Esc from Alt by a
;; 10 ms pause (Evil's `evil-esc-delay'), in Vim-state buffers.
(defun suhas/normal-state ()
  "Go to Evil's normal state; without Vim keys, act like ESC."
  (interactive)
  (if (and (bound-and-true-p evil-local-mode)
           (not (evil-emacs-state-p)))
      (evil-force-normal-state)
    (suhas/escape)))

(keymap-global-set "C-c <escape>" #'suhas/normal-state)
(keymap-global-set "C-x <escape>" #'suhas/normal-state)

;; ESC quits the region / minibuffer / running command -- but NOT through
;; `keyboard-escape-quit', whose last resort is `delete-other-windows':
;; one stray ESC outside normal state closed every other window.
(defun suhas/escape ()
  "Quit the region / minibuffer / running command; never touches windows."
  (interactive)
  (cond ((region-active-p) (deactivate-mark))
        ((> (minibuffer-depth) 0) (abort-recursive-edit))
        (t (keyboard-quit))))
(keymap-global-set "<escape>" #'suhas/escape)

;;; ============================================================
;;; LEADER BINDINGS (the ones no single module owns)
;;; ============================================================
;; Module-specific keys sit next to their commands: terminal.el (t),
;; magit.el (g), org.el (o), devtools.el (d), doctor.el (c h ...).

(suhas/leader
 ;; ── Files ──────────────────────────────────────────────────
 "f"   "files"
 "f f" #'find-file
 "f s" #'save-buffer
 "f r" #'consult-recent-file
 "f d" #'dired
 "f y" #'suhas/copy-location        ; path:line -> kill ring

 ;; ── Search (search.el) ─────────────────────────────────────
 "s"   "search"
 "s s" #'consult-line               ; text in this buffer
 "s i" #'consult-imenu              ; function/class in this file
 "s g" #'suhas/grep-project         ; text in the project (rg)
 "s G" #'suhas/grep-everywhere      ; text in ALL repos (rg)
 "s f" #'suhas/find-file-everywhere ; file by NAME in ALL repos (fd)

 ;; ── Buffers ────────────────────────────────────────────────
 "SPC" #'consult-buffer
 "b"   "buffers"
 "b i" #'ibuffer
 "b n" #'suhas/next-buffer          ; C-,
 "b p" #'suhas/prev-buffer          ; C-'
 "b b" #'suhas/toggle-last-buffer   ; C-;

 ;; ── Windows ────────────────────────────────────────────────
 "w"   "windows"
 "w v" #'split-window-right
 "w s" #'split-window-below
 "w h" #'windmove-left
 "w j" #'windmove-down
 "w k" #'windmove-up
 "w l" #'windmove-right
 "w q" #'delete-window
 "w o" #'delete-other-windows
 "w =" #'balance-windows
 "w r" #'suhas/rotate-windows

 ;; ── Workspaces (window-mgmt.el; M-1..M-9 jump by number) ───
 "v"   "workspaces"
 "v n" #'persp-switch               ; switch, or create by typing a new name
 "v k" #'persp-kill
 "v r" #'persp-rename
 "v l" #'persp-next
 "v h" #'persp-prev
 "v b" #'persp-switch-to-buffer*
 "v a" #'persp-add-buffer

 ;; ── Projects ───────────────────────────────────────────────
 "p"   "projects"
 "p p" #'suhas/project-switch
 "p f" #'project-find-file
 "p n" #'suhas/project-mark         ; mark a non-git folder as a project
 "p r" #'project-query-replace-regexp
 "p b" #'project-switch-to-buffer
 "p d" #'project-dired
 "p k" #'project-kill-buffers
 "p c" #'project-compile            ; build from the project root
 "p t" #'suhas/project-test         ; tests from the project root

 ;; ── Code (lsp.el, formatter.el) ────────────────────────────
 "e"   "code"
 "e n" #'flymake-goto-next-error
 "e p" #'flymake-goto-prev-error
 "e l" #'consult-flymake
 "e a" #'eglot-code-actions
 "e r" #'eglot-rename
 "e f" #'suhas/format-buffer

 ;; ── Vim mode ───────────────────────────────────────────────
 "c v" #'suhas/toggle-vim-mode
 "c l" #'suhas/evil-local-mode-toggle)

;;; ============================================================
;;; GLOBAL KEYS (any mode, any state)
;;; ============================================================

;; Switch window: C-c o is the same as C-x o, everywhere (C-c LETTER is
;; reserved for the user, so no package binds it).
(keymap-global-set "C-c o" #'other-window)

(keymap-global-set "C-," #'suhas/next-buffer)
(keymap-global-set "C-'" #'suhas/prev-buffer)
(keymap-global-set "C-;" #'suhas/toggle-last-buffer)
(keymap-global-set "C-c v" #'suhas/toggle-vim-mode)

 ;; ── cursor movement with M-p,n ────────────────────────────

(defvar suhas/m-np-keep-modes nil
  "Major modes where M-n / M-p keep their own meaning, e.g. (magit-mode).")

(defun suhas/m-np-override-p ()
  "Non-nil where M-n / M-p should move lines.
In a terminal only with Vim keys: there they leave insert state first."
  (not (or (minibufferp)
           (bound-and-true-p completion-in-region-mode)   ; corfu popup open
           (derived-mode-p suhas/m-np-keep-modes)
           (and (derived-mode-p 'ghostel-mode)
                (not (bound-and-true-p evil-local-mode))))))

(defun suhas/--move-lines (n)
  "Move N lines (negative: up), through the mode's own line command.
In a terminal, insert state is left first: point stays where you moved
while output keeps arriving (i / a type again, at the input)."
  (when (and (derived-mode-p 'ghostel-mode)
             (memq (bound-and-true-p evil-state) '(insert emacs)))
    (evil-normal-state))
  (let ((cmd (if (< n 0) #'previous-line #'next-line)))
    (funcall (or (command-remapping cmd) cmd) (abs n))))

(defun suhas/line-down (&optional n)
  "M-n: N lines down, in every mode and state."
  (interactive "p")
  (suhas/--move-lines (or n 1)))

(defun suhas/line-up (&optional n)
  "M-p: N lines up, in every mode and state."
  (interactive "p")
  (suhas/--move-lines (- (or n 1))))

;; Above every mode's own M-n / M-p, but only where the predicate says so
;; (a filter returning nil lets the key fall through to the mode).
(defun suhas/--m-np-filter (cmd)
  "CMD where M-n / M-p move lines, else nil."
  (and (suhas/m-np-override-p) cmd))

(defvar-keymap suhas/override-map
  :doc "Keys above every mode's own (an emulation keymap)."
  "M-n" '(menu-item "" suhas/line-down :filter suhas/--m-np-filter)
  "M-p" '(menu-item "" suhas/line-up :filter suhas/--m-np-filter))
(add-to-list 'emulation-mode-map-alists `((t . ,suhas/override-map)))

;; org and flyspell (commit messages, org, markdown) bind C-; C-' C-, C-.
;; for themselves, which would silently break the keys above in those
;; buffers. Their commands stay reachable: flyspell's correction on M-TAB,
;; org's agenda cycling from the agenda.
(with-eval-after-load 'flyspell
  (dolist (key '("C-;" "C-," "C-."))
    (keymap-unset flyspell-mode-map key t)))
(with-eval-after-load 'org
  (dolist (key '("C-'" "C-,"))
    (keymap-unset org-mode-map key t)))

;; Terminal Emacs cannot tell C-; C-' C-, from the plain keys.
(keymap-global-set "C-c n" #'suhas/next-buffer)
(keymap-global-set "C-c p" #'suhas/prev-buffer)
(keymap-global-set "C-c b" #'suhas/toggle-last-buffer)

;;; evil.el ends here
