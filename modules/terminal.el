;;; terminal.el --- ghostel terminal: one panel, terminals per workspace  -*- lexical-binding: t; -*-
;;;
;;; ghostel (libghostty) on every OS. It needs an Emacs with dynamic-module
;;; support; the first SPC t t offers to DOWNLOAD the prebuilt native module
;;; (answer yes). Install ghostel from MELPA as below, never with :vc, and
;;; leave `ghostel-module-directory' alone.
;;;
;;; THE MODEL
;;;   - Terminal buffers always appear in ONE panel (below or right), no
;;;     matter which command shows them. C-` / SPC t t toggles it.
;;;   - Every workspace (perspective) has its own terminals; a new one
;;;     starts in the project root and is named *term:PROJECT*.
;;;   - It behaves like a normal terminal emulator: every key, ESC included,
;;;     goes to the program. That is what coding agents and TUIs expect, so
;;;     none of them needs special handling.
;;;
;;;
;;; EDITING THE COMMAND LINE
;;;   - Click on the line you are typing to move the shell's cursor there
;;;     (in Claude Code: on any row of its input box).
;;;   - A shell's cursor only moves along its current line: to a shell,
;;;     Up/Down mean history, never "the line above".
;;;   - Claude Code's input box is different: its lines are editable with
;;;     Vim keys (i a I A x d c p j k on any line of the box). The cursor is
;;;     driven there with arrow keys, never past the box.
;;;   - Long or multi-line input: C-. e edits it in a real Emacs buffer
;;;     (bash and Claude Code; `git commit' opens one by itself).
;;;     Finish with C-c C-c (or :wq), abort with C-c C-k.
;;;   - Claude Code started here draws inline (`suhas/terminal-agent-inline'):
;;;     the whole conversation is buffer text, so k / gg / SPC s s reach it.
;;;
;;; KEYS (C-. works in every state, inside terminals too; SPC t is the same map)
;;;   C-`  or C-c t   go to the terminal / hide the panel
;;;   C-. n s l h     new / pick / next / previous
;;;   C-. r k K       rename / kill / kill all of this workspace
;;;   C-. p y a e     panel side / send region or path:line / attention / edit input
;;;
;;; WHILE TYPING IN A TERMINAL
;;;   C-c ESC or C-x ESC   Evil normal state (move, search, yank; i/a to type again)
;;;   C-c SPC              the leader          C-c C-t   copy mode (frozen view)
;;;   C-y / M-y            paste / older kills (p and P in normal state)
;;;   C-u                  goes to the program (clears the line)
;;;   mouse drag           select = copy (y in normal state also copies)
;;;   C-c C-r              change where ESC goes in this terminal
;;;
;;; Position, size and ESC routing are knobs in settings.el. The prompt is
;;; your shell's own (see README, Terminal, to colour it).

(use-package ghostel
  :commands (ghostel-create ghostel-paste-string ghostel-status-next
             ghostel-buffer-focused-p)
  :custom
  (ghostel-kill-buffer-on-exit t)
  ;; Keys Emacs keeps for itself: ghostel's defaults minus C-u (it clears
  ;; the line in bash and Claude Code, as in any terminal), the terminal
  ;; map, buffer cycling and workspace switching. Everything else goes to
  ;; the program.
  (ghostel-keymap-exceptions
   '("C-c" "C-x" "C-h" "M-x" "M-:" "C-\\"
     "C-." "C-`" "C-;" "C-'" "C-,"
     "M-1" "M-2" "M-3" "M-4" "M-5" "M-6" "M-7" "M-8" "M-9"))
  ;; A click on the line you are typing moves the shell's cursor
  ;; (`suhas/terminal-click'); a click anywhere else just sets point. No
  ;; switch to a frozen copy mode on click: drag to select instead.
  (ghostel-mouse-drag-input-mode nil)
  ;; `ring-bell-function' is `ignore', so a BEL would vanish. Say it instead.
  (ghostel-bell-functions '(suhas/terminal-bell))
  :config
  (add-hook 'ghostel-mode-hook #'suhas/terminal-buffer-setup)
  (advice-add 'ghostel-mouse-release-or-set-point :around #'suhas/terminal-click)
  ;; Modeline indicator when a program in any terminal reports that it is
  ;; blocked / done / failed (OSC status reports; coding agents send them).
  (ghostel-status-indicator-mode 1))

(use-package evil-ghostel
  :custom
  (evil-ghostel-escape suhas/terminal-escape)
  :config
  ;; C-y pastes YOUR kill ring (evil-ghostel sends it to the shell's own,
  ;; separate one).
  (evil-define-key* 'insert evil-ghostel-mode-map
    (kbd "C-y") #'ghostel-yank
    (kbd "M-y") #'ghostel-yank-pop)
  ;; Middle-click pastes into the program in normal state too; Evil's own
  ;; binding wrote the text into the terminal's display instead.
  (evil-define-key* 'normal evil-ghostel-mode-map
    [mouse-2] #'ghostel-mouse-paste-primary-or-release)
  ;; Right after p / P, C-p and M-y swap the paste for an older kill (C-n
  ;; newer), as in any buffer; p on a selection replaces it; yy takes a
  ;; whole line, not one screen row.
  (dolist (cmd '(evil-ghostel-paste-after evil-ghostel-paste-before))
    (advice-add cmd :after #'suhas/terminal--note-paste)
    (advice-add cmd :around #'suhas/terminal--visual-paste))
  (advice-add 'ghostel-yank-pop :around #'suhas/terminal--yank-pop)
  (advice-add 'evil-yank :filter-args #'suhas/terminal--whole-lines)
  ;; Normal and visual state read the buffer, so Emacs's movement and copy
  ;; keys act on it as in any other buffer. They used to go to the program:
  ;; M-< recalled bash's oldest command, C-s froze the output (XOFF), M-w
  ;; copied nothing. In insert state every key still goes to the program.
  (dolist (key '("C-a" "C-s" "M-f" "M-b" "M-a" "M-e" "M-{" "M-}" "M-<" "M->"
                 "M-v" "M-w" "C-M-f" "C-M-b"))
    (evil-define-key* '(normal visual) evil-ghostel-mode-map
      (kbd key) (keymap-lookup global-map key)))
  ;; A shell's cursor never moves across lines; Claude Code's input box
  ;; is edited line by line (see below).
  (advice-add 'evil-ghostel-goto-input-position :around #'suhas/terminal--goto)
  (advice-add 'evil-ghostel-delete-input-region :around #'suhas/terminal--delete)
  (advice-add 'evil-ghostel--clamp :around #'suhas/terminal--clamp)
  (advice-add 'evil-ghostel-next-line :around #'suhas/terminal--next-line)
  (dolist (cmd '(evil-ghostel-insert evil-ghostel-append))
    (advice-add cmd :around #'suhas/terminal--box-insert))
  (advice-add 'evil-ghostel-insert-line :around #'suhas/terminal--box-insert-line)
  (advice-add 'evil-ghostel-append-line :around #'suhas/terminal--box-append-line)
  ;; `auto' ESC: to any running program (Claude Code, less, a REPL), not
  ;; only to full-screen ones; Evil normal state only at a bare prompt.
  (advice-add 'evil-ghostel--escape :around #'suhas/terminal--escape)
  (advice-add 'evil-ghostel-toggle-send-escape :around #'suhas/terminal--toggle-escape)
  (advice-add 'evil-ghostel-undo :around #'suhas/terminal--undo)
  (advice-add 'evil-ghostel-redo :around #'suhas/terminal--redo))

(defun suhas/terminal-buffer-setup ()
  "Per-terminal-buffer setup."
  (setq-local scroll-margin 0
              ;; A terminal buffer always counts as modified: show "--".
              mode-line-modified "--"
              ;; Selecting with the mouse copies, like any terminal
              ;; emulator (keys such as M-w belong to the program).
              mouse-drag-copy-region t)
  ;; Copies are plain text: pasted into a file with C-y, the terminal's
  ;; colours came along.
  (add-function :filter-return (local 'filter-buffer-substring-function)
                #'substring-no-properties)
  (when (and (bound-and-true-p evil-mode) (fboundp 'evil-ghostel-mode))
    (evil-ghostel-mode 1))
  (unless suhas/terminal--preloaded
    (setq suhas/terminal--preloaded t)
    (run-with-timer 3 nil #'suhas/terminal--preload-editors)))

;; C-. e opens the command line in Emacs: Claude Code's as Markdown, bash's
;; as a shell script. Loading those modes on that first C-. e took 0.2-0.7 s;
;; they are loaded beforehand instead, one at a time, only while you are
;; idle (and never at startup).
(defvar suhas/terminal--preloaded nil
  "Non-nil once the editor modes for C-. e have been scheduled to load.")

(defvar suhas/terminal--preload-queue '(markdown-mode sh-script)
  "Modes C-. e will need that are still to be loaded.")

(defun suhas/terminal--preload-editors ()
  "Load the next mode C-. e will need, while Emacs is idle.
Each is tried once: one that is not installed is skipped, not retried."
  (when suhas/terminal--preload-queue
    ;; Only after a second of idleness; otherwise retry a little later.
    (when (time-less-p 1 (or (current-idle-time) 0))
      (with-demoted-errors "semacs preload: %S"
        (let ((inhibit-message t))
          (require (pop suhas/terminal--preload-queue) nil t))))
    (run-with-timer 2 nil #'suhas/terminal--preload-editors)))

;;; ============================================================
;;; CURSOR FIXES — the shell owns its cursor
;;; ============================================================

;; evil-ghostel moves the shell's cursor to point by sending arrow keys.
;; Left/Right are safe; Up/Down are not: to bash (readline) they mean
;; "previous/next command", so a paste on an earlier line of a multi-line
;; command recalled history and landed after it. Outside Claude Code's
;; input box, a move stays on the cursor's row.
;;
;; Claude Code's input box (between two ──── rules, every row starting
;; with a 2-column prompt: "> " then "  ") is a real multi-line editor:
;; Up/Down move between its lines, and only past its first line do they
;; mean history. So inside the box the cursor may change rows. Claude
;; Code wraps long lines itself, so a row break may or may not be a
;; newline: every move and delete is checked against where the cursor
;; really is, never trusted to a character count.

(defun suhas/terminal--claude-p ()
  "Non-nil while Claude Code runs in this terminal (it reports itself)."
  (seq-some (lambda (record) (equal (plist-get (cdr record) :app) "claude-code"))
            ghostel-program-status))

(defconst suhas/terminal--rule-regexp "^─\\{8,\\}"
  "A horizontal rule: the top or bottom edge of Claude Code's input box.")

(defun suhas/terminal--agent-box ()
  "Claude Code's input box around the terminal cursor, or nil.
A cons of the line starts of its first and last row."
  (when (and ghostel--cursor-char-pos (suhas/terminal--claude-p))
    (save-excursion
      (goto-char ghostel--cursor-char-pos)
      (let ((first (save-excursion
                     (when (re-search-backward suhas/terminal--rule-regexp
                                               (max (point-min) (- (point) 20000)) t)
                       (line-beginning-position 2))))
            (last (save-excursion
                    (forward-line 1)
                    (when (re-search-forward suhas/terminal--rule-regexp
                                             (min (point-max) (+ (point) 20000)) t)
                      (line-beginning-position 0)))))
        (when (and first last (<= first last)
                   (<= first ghostel--cursor-char-pos))
          (cons first last))))))

(defun suhas/terminal--in-box-p (box pos)
  "Non-nil if POS is on a row of BOX."
  (and box
       (<= (car box)
           (save-excursion (goto-char pos) (line-beginning-position))
           (cdr box))))

(defun suhas/terminal--box-clamp (pos)
  "POS kept between the row's 2-column prompt and the end of its text."
  (save-excursion
    (goto-char pos)
    (let* ((bol (line-beginning-position))
           (text-start (min (line-end-position) (+ bol 2)))
           (text-end (progn (end-of-line)
                            (skip-chars-backward " " text-start)
                            (point))))
      (max text-start (min pos text-end)))))

(defun suhas/terminal--cursor-column ()
  "Buffer column of the terminal cursor."
  (save-excursion (goto-char ghostel--cursor-char-pos) (current-column)))

(defun suhas/terminal--box-goto (pos)
  "Drive Claude Code's cursor to POS (inside its input box); return POS.
Rows first, re-checked after each batch of keys, then columns."
  (let* ((pos (suhas/terminal--box-clamp pos))
         (row (ghostel--viewport-row-at pos))
         (col (save-excursion (goto-char pos) (current-column))))
    ;; Up/Down: one batch, then single steps while they still make progress.
    (let ((tries 0) (last-row nil))
      (while (and row (/= row (cdr ghostel--cursor-pos))
                  (not (eql last-row (cdr ghostel--cursor-pos)))
                  (< tries 4))
        (setq last-row (cdr ghostel--cursor-pos))
        (let ((dy (- row last-row)))
          (dotimes (_ (if (zerop tries) (abs dy) 1))
            (ghostel--send-encoded (if (> dy 0) "down" "up") "")))
        (evil-ghostel--sync-render)
        (incf tries)))
    ;; Left/Right on the row the cursor reached.
    (let ((dx (- col (suhas/terminal--cursor-column))))
      (unless (zerop dx)
        (dotimes (_ (abs dx))
          (ghostel--send-encoded (if (> dx 0) "right" "left") ""))
        (evil-ghostel--sync-render)))
    (goto-char pos)))

(defun suhas/terminal--goto (fn pos &rest args)
  "Around `evil-ghostel-goto-input-position': rows only inside Claude's box.
Elsewhere a target on another row becomes the shell cursor itself, so a
paste or insert happens where the shell's cursor is."
  (let ((box (suhas/terminal--agent-box)))
    (cond
     ((and box (suhas/terminal--in-box-p box pos))
      (let ((pos (suhas/terminal--box-clamp pos)))
        (if (ghostel-point-on-cursor-row-p pos)
            (apply fn pos args)
          (suhas/terminal--box-goto pos)
          t)))
     ((or (null ghostel--cursor-char-pos) (ghostel-point-on-cursor-row-p pos))
      (apply fn pos args))
     (t (apply fn ghostel--cursor-char-pos args)))))

(defun suhas/terminal--clamp (fn beg end)
  "Around `evil-ghostel--clamp': a range in Claude's box may span its rows."
  (let ((box (suhas/terminal--agent-box)))
    (if (and box beg end
             (suhas/terminal--in-box-p box beg)
             (not (and (ghostel-point-on-cursor-row-p beg)
                       (ghostel-point-on-cursor-row-p (max beg (1- end))))))
        (let* ((last-end (save-excursion (goto-char (cdr box))
                                         (suhas/terminal--box-clamp (line-end-position))))
               (b (suhas/terminal--box-clamp beg))
               (e (if (suhas/terminal--in-box-p box end)
                      (suhas/terminal--box-clamp end)
                    last-end)))
          (cons b (max b e)))
      (funcall fn beg end))))

(defun suhas/terminal--box-delete (beg end)
  "Delete BEG..END of Claude's input box with backspaces; return the count.
Sends the characters that are certainly there, then one at a time until
the cursor stands at BEG (a wrapped row break holds no character, a
newline does)."
  (let* ((beg (suhas/terminal--box-clamp beg))
         (target (cons (save-excursion (goto-char beg) (current-column))
                       (ghostel--viewport-row-at beg)))
         (known 0))
    ;; Visible characters of each row, without the 2-column prompts.
    (save-excursion
      (goto-char beg)
      (while (< (point) end)
        (let ((stop (min end (suhas/terminal--box-clamp (line-end-position)))))
          (incf known (max 0 (- stop (point))))
          (forward-line 1)
          (goto-char (suhas/terminal--box-clamp (point))))))
    (suhas/terminal--box-goto end)
    (dotimes (_ known) (ghostel--send-encoded "backspace" ""))
    (evil-ghostel--sync-render)
    (let ((extra 0))
      ;; Only while the cursor is still AFTER the start of the range.
      (while (and (let ((row (cdr ghostel--cursor-pos)))
                    (or (> row (cdr target))
                        (and (= row (cdr target))
                             (> (suhas/terminal--cursor-column) (car target)))))
                  (< extra 50))
        (ghostel--send-encoded "backspace" "")
        (evil-ghostel--sync-render)
        (incf extra))
      (goto-char beg)
      (+ known extra))))

(defun suhas/terminal--delete (fn beg end)
  "Around `evil-ghostel-delete-input-region'.
Within Claude's box any range; elsewhere one row only (the shell cannot
delete across lines safely)."
  (let ((one-row (and (ghostel-point-on-cursor-row-p beg)
                      (ghostel-point-on-cursor-row-p (max beg (1- end)))))
        (box (suhas/terminal--agent-box)))
    (cond
     ((and box (suhas/terminal--in-box-p box beg) (not one-row))
      (suhas/terminal--box-delete beg end))
     (one-row (funcall fn beg end))
     (t (user-error "The shell edits one line at a time: C-. e edits the input in a buffer")))))

(defun suhas/terminal--box-row-p ()
  "Non-nil if point is on a row of Claude's input box (and that box exists)."
  (when-let* (((evil-ghostel--prompt-active-p))
              (box (suhas/terminal--agent-box)))
    (suhas/terminal--in-box-p box (point))))

(defun suhas/terminal--box-insert (fn &rest args)
  "Around `evil-ghostel-insert' / `-append': i / a on any line of the box.
The cursor is moved to point's row first; FN then works on that row."
  (when (and (suhas/terminal--box-row-p)
             (not (ghostel-point-on-cursor-row-p)))
    (suhas/terminal--box-goto (point)))
  (apply fn args))

(defun suhas/terminal--box-insert-line (fn &rest args)
  "Around `evil-ghostel-insert-line': I at the start of point's box line."
  (if (suhas/terminal--box-row-p)
      (progn (suhas/terminal--box-goto (line-beginning-position))
             (evil-insert-state 1))
    (apply fn args)))

(defun suhas/terminal--box-append-line (fn &rest args)
  "Around `evil-ghostel-append-line': A at the end of point's box line."
  (if (suhas/terminal--box-row-p)
      (progn (suhas/terminal--box-goto (line-end-position))
             (evil-insert-state 1))
    (apply fn args)))

(defun suhas/terminal--next-line (fn &rest args)
  "Around `evil-ghostel-next-line': j may go down to the box's last line.
evil-ghostel stops j at the cursor's row, which is right for a shell."
  (let ((box (and (evil-ghostel--prompt-active-p) (suhas/terminal--agent-box))))
    (if (suhas/terminal--in-box-p box (point))
        (let ((col (current-column)))
          (condition-case nil
              (evil-next-line (car args))
            ((beginning-of-buffer end-of-buffer) nil))
          (when (> (line-beginning-position) (cdr box))
            (goto-char (cdr box))
            (move-to-column col)))
      (apply fn args))))

(defun suhas/terminal--auto-to-program-p ()
  "Non-nil when `auto' ESC goes to the program: any program is running.
evil-ghostel's own `auto' asks only whether it is full-screen; inline ones
\(Claude Code's dialogs, a REPL) then lost ESC to Evil."
  (or (ghostel-alt-screen-p) (ghostel-command-running-p)))

(defun suhas/terminal--escape (fn &rest args)
  "Around `evil-ghostel--escape': `auto' as `suhas/terminal--auto-to-program-p'.
C-c ESC still reaches normal state from anywhere."
  (let ((evil-ghostel--escape-mode
         (if (and (eq evil-ghostel--escape-mode 'auto)
                  (suhas/terminal--auto-to-program-p))
             'terminal
           evil-ghostel--escape-mode)))
    (apply fn args)))

(defun suhas/terminal--toggle-escape (fn &optional arg)
  "Around `evil-ghostel-toggle-send-escape' (C-c C-r), with this `auto'.
From `auto' it switches to the routing auto is NOT using right now: Evil
while a program runs (e.g. Claude Code), the program at a bare prompt.
Without this, inside Claude Code it only went auto <-> terminal, which
both send ESC to Claude, so Evil was unreachable."
  (if (or arg (not (eq evil-ghostel--escape-mode 'auto)))
      (progn
        (funcall fn arg)
        (when (eq evil-ghostel--escape-mode 'auto)
          (message "ESC in this terminal: auto (now to %s)"
                   (if (suhas/terminal--auto-to-program-p) "the program" "Evil"))))
    ;; Numeric prefix of the toggle: 2 = terminal, 3 = evil.
    (funcall fn (if (suhas/terminal--auto-to-program-p) 3 2))))

;; u at a prompt sends the program's own undo (Ctrl-_), which in bash and
;; Claude Code often takes back everything typed; neither has a redo. So u
;; remembers the input it undid, and C-r types it back, as long as the
;; input has not changed since.

(defvar-local suhas/terminal--redo-stack nil
  "Undos at this terminal's prompt, newest first: (BEFORE . AFTER) texts.")

(defun suhas/terminal--input-text ()
  "The input being typed: Claude Code's whole box, else the shell's line."
  (if-let* ((box (suhas/terminal--agent-box)))
      (let ((rows nil))
        (save-excursion
          (goto-char (car box))
          (while (and (<= (point) (cdr box)) (not (eobp)))
            (push (string-trim-right
                   (buffer-substring-no-properties
                    (min (line-end-position) (+ (point) 2)) (line-end-position)))
                  rows)
            (forward-line 1)))
        (setq rows (nreverse rows))
        ;; Claude Code wraps long lines itself, dropping the space at the
        ;; break: a row continues the previous one when its first word
        ;; would not have fitted there. Its text area is a few columns
        ;; narrower than the terminal (prompt plus right margin; measured
        ;; 74 columns -> rows of at most 67-70 characters).
        (let ((text (car rows)) (len (length (car rows))))
          (dolist (row (cdr rows) text)
            (let ((word (car (split-string row))))
              (setq text (concat text
                                 (if (and word ghostel--term-cols
                                          (> (+ len 1 (length word))
                                             (- ghostel--term-cols 6)))
                                     " " "\n")
                                 row)
                    len (length row))))))
    (when-let* ((start (evil-ghostel--input-start))
                (end (evil-ghostel--input-end)))
      (buffer-substring-no-properties start end))))

(defun suhas/terminal--undo (fn &rest args)
  "Around `evil-ghostel-undo': remember the input it takes back, for C-r."
  (if (not (evil-ghostel--prompt-active-p))
      (apply fn args)
    (let ((before (suhas/terminal--input-text)))
      (apply fn args)
      (evil-ghostel--sync-render)
      (when before
        (push (cons before (suhas/terminal--input-text))
              suhas/terminal--redo-stack)))))

(defun suhas/terminal--redo (fn count)
  "Around `evil-ghostel-redo': at a prompt, type back what u took away."
  (if (not (evil-ghostel--prompt-active-p))
      (funcall fn count)
    (dotimes (_ (or count 1))
      (let ((entry (car suhas/terminal--redo-stack)))
        (unless (and entry (equal (cdr entry) (suhas/terminal--input-text)))
          (setq suhas/terminal--redo-stack nil)
          (user-error "Nothing to redo"))
        (pop suhas/terminal--redo-stack)
        ;; Clear what is there, then paste the text from before the undo.
        (if-let* ((box (suhas/terminal--agent-box)))
            (suhas/terminal--box-delete
             (car box) (save-excursion (goto-char (cdr box)) (line-end-position)))
          (ghostel--send-encoded "e" "ctrl")
          (ghostel--send-encoded "u" "ctrl"))
        (unless (string-empty-p (car entry))
          (ghostel-paste-string (car entry)))
        (evil-ghostel--sync-render)))))

(defvar-local suhas/terminal--paste-index nil
  "Kill-ring index of what the last p / P sent; nil if it can't be swapped.")

(defun suhas/terminal--note-paste (&optional count register &rest _)
  "After p / P: a plain paste at the prompt may be swapped by C-p, C-n, M-y.
Not one from a register or repeated COUNT times (REGISTER, COUNT)."
  (setq suhas/terminal--paste-index
        (and (null register) (memq count '(nil 1))
             (evil-ghostel--prompt-active-p) 0)))

(defun suhas/terminal--visual-paste (fn &optional count register &rest args)
  "Around p / P: at the prompt, in visual state, replace the selection.
FN pasted after it and stayed in visual state. As in Vim the replaced
text goes to the kill ring; a selection in the output is left alone and
the paste lands at the cursor. COUNT, REGISTER and ARGS are FN's."
  (if (not (and (evil-visual-state-p) (evil-ghostel--prompt-active-p)))
      (apply fn count register args)
    (let ((text (if register (evil-get-register register) (current-kill 0)))
          (range (evil-visual-range)))
      (evil-exit-visual-state)
      (let* ((beg (nth 0 range))
             (last (max beg (1- (nth 1 range))))
             (box (suhas/terminal--agent-box))
             (input (evil-ghostel--clamp beg (nth 1 range))))
        (when (and (if box
                       (and (suhas/terminal--in-box-p box beg)
                            (suhas/terminal--in-box-p box last))
                     (and (ghostel-point-on-cursor-row-p beg)
                          (ghostel-point-on-cursor-row-p last)))
                   (< (car input) (cdr input)))
          (evil-ghostel-delete (car input) (cdr input) (nth 2 range))))
      (when text
        (dotimes (_ (prefix-numeric-value count))
          (ghostel-paste-string text)))
      (setq suhas/terminal--paste-index nil))))

(defun suhas/terminal-paste-pop (n)
  "Swap the paste p / P just sent for the kill N older (N < 0: newer).
Return nil, doing nothing, when the last command was no such paste."
  (when (and suhas/terminal--paste-index
             (memq last-command '(evil-ghostel-paste-after
                                  evil-ghostel-paste-before)))
    (let ((old (current-kill suhas/terminal--paste-index t)))
      (setq suhas/terminal--paste-index (+ suhas/terminal--paste-index n))
      (ghostel--send-string (make-string (length old) ?\x7f))
      (ghostel-paste-string (current-kill suhas/terminal--paste-index t))
      ;; So the next C-p / C-n / M-y keeps cycling.
      (setq this-command 'evil-ghostel-paste-after))))

(defun suhas/terminal--yank-pop (fn)
  "Around `ghostel-yank-pop': after p / P swap that paste, as after C-y.
It opened a kill-ring prompt instead."
  (or (suhas/terminal-paste-pop 1) (funcall fn)))

(defun suhas/terminal--whole-lines (args)
  "Filter ARGS of `evil-yank': in a terminal, a line yank takes whole lines.
The terminal splits a line wider than the window into rows: yy took one."
  (pcase-let ((`(,beg ,end ,type . ,rest) args))
    (if (not (and (eq type 'line) (derived-mode-p 'ghostel-mode)))
        args
      (save-excursion
        (goto-char beg)
        (while (and (not (bobp)) (get-text-property (1- (point)) 'ghostel-wrap))
          (forward-line -1))
        (setq beg (point))
        (goto-char end)
        (while (and (not (eobp)) (not (bobp))
                    (get-text-property (1- (point)) 'ghostel-wrap))
          (forward-line 1))
        `(,beg ,(point) ,type ,@rest)))))

(defun suhas/terminal-click (fn event &rest args)
  "Around `ghostel-mouse-release-or-set-point': click to move the shell cursor.
FN runs first: it hands the click to a mouse-aware program, or sets
point. When point is now where you clicked, on the row you are typing on
\(insert state, or Vim keys off), the shell's cursor follows, so typing
and pasting happen there."
  (let ((clicked (posn-point (event-end event))))
    (apply fn event args)
    (when (and clicked
               (= (point) clicked)
               (= (event-click-count event) 1)
               (eq ghostel--input-mode 'semi-char)
               (not (and (bound-and-true-p evil-local-mode)
                         (not (eq evil-state 'insert))))
               (require 'evil-ghostel nil t)
               ;; The shell's row, or any row of Claude Code's input box
               ;; (a long prompt wraps over several rows).
               (or (ghostel-point-on-cursor-row-p (point))
                   (suhas/terminal--box-row-p)))
      (evil-ghostel-goto-input-position (point)))))

;;; ============================================================
;;; THE PANEL — where terminal buffers are displayed
;;; ============================================================

(defun suhas/terminal-window ()
  "The window showing a terminal in this frame, or nil.
Found by its content, so there is no state to go stale."
  (seq-find (lambda (w) (suhas/terminal-buffer-p (window-buffer w)))
            (window-list nil 'no-minibuffer)))

(defun suhas/terminal--display (buffer alist)
  "`display-buffer' action: show terminal BUFFER in the terminal panel.
Reuses the window that already shows a terminal; otherwise splits the
whole frame below or right (`suhas/terminal-position'). The panel is
dedicated: a file you open while standing in it appears in an editing
window, never in place of the terminal."
  (let ((win (or (get-buffer-window buffer) (suhas/terminal-window))))
    (if win
        (progn (set-window-dedicated-p win nil)
               (window--display-buffer buffer win 'reuse alist))
      (setq win (display-buffer-in-direction
                 buffer
                 (append (if (eq suhas/terminal-position 'right)
                             `((direction . rightmost)
                               (window-width . ,suhas/terminal-width-fraction))
                           `((direction . bottom)
                             (window-height . ,suhas/terminal-height-fraction)))
                         alist))))
    (when win (set-window-dedicated-p win t))
    win))

;; Every way of showing a terminal buffer goes through the rule: ghostel's
;; own commands, SPC SPC, links, `pop-to-buffer' ...
(add-to-list 'display-buffer-alist
             '((derived-mode . ghostel-mode) (suhas/terminal--display)))
;; ... including plain `switch-to-buffer'. And switching to some other
;; buffer from inside the (dedicated) panel uses an editing window.
(setq switch-to-buffer-obey-display-actions t
      switch-to-buffer-in-dedicated-window 'pop)

(defun suhas/terminal--show (buffer)
  "Show terminal BUFFER in the panel, select it, ready to type."
  (pop-to-buffer buffer)
  (when (and (bound-and-true-p evil-local-mode)
             (not (memq evil-state '(insert emacs))))
    (evil-insert-state)))

;;; ============================================================
;;; TERMINALS OF THIS WORKSPACE
;;; ============================================================

(defun suhas/persp-terminal-buffers ()
  "This workspace's terminal buffers, most recently used first."
  (seq-filter (lambda (b) (and (suhas/terminal-buffer-p b)
                               (suhas/persp-buffer-p b)))
              (buffer-list)))

(defun suhas/terminal--target ()
  "The terminal to act on: this buffer, else the one in the panel, else nil."
  (cond ((suhas/terminal-buffer-p (current-buffer)) (current-buffer))
        ((suhas/terminal-window) (window-buffer (suhas/terminal-window)))))

(defun suhas/terminal-new (&optional name)
  "SPC t n -- start a new terminal in the project root.
NAME (asked for interactively; empty = the project's name) goes into the
buffer name: *term:NAME*."
  (interactive
   (list (let ((n (read-string "Terminal name (empty = project): ")))
           (unless (string-empty-p n) n))))
  (let* ((default-directory (suhas/project-dir))
         (name (or name (file-name-nondirectory
                         (directory-file-name default-directory)))))
    (suhas/terminal--prepare-environment)
    (suhas/terminal--show
     (ghostel-create (format "*term:%s*" name) '(suhas/terminal--display)))))

(defun suhas/terminal-toggle ()
  "C-` / SPC t t -- go to this workspace's terminal; from it, hide the panel.
Creates the first terminal of a workspace on demand."
  (interactive)
  (cond
   ((suhas/terminal-buffer-p (current-buffer))
    (if (one-window-p)
        (progn
          (set-window-dedicated-p nil nil)
          (switch-to-buffer
         (or (seq-find (lambda (b)
                         (and (suhas/persp-buffer-p b)
                              (not (suhas/terminal-buffer-p b))
                              (not (string-prefix-p " " (buffer-name b)))))
                       (buffer-list))
             (get-scratch-buffer-create))))
      (delete-window)))
   ((suhas/terminal-window)
    (suhas/terminal--show (window-buffer (suhas/terminal-window))))
   ((suhas/persp-terminal-buffers)
    (suhas/terminal--show (car (suhas/persp-terminal-buffers))))
   (t (suhas/terminal-new))))

(defun suhas/terminal-switch ()
  "SPC t s -- pick one of this workspace's terminals by name."
  (interactive)
  (let ((bufs (suhas/persp-terminal-buffers)))
    (if (null bufs)
        (suhas/terminal-new)
      (suhas/terminal--show
       (completing-read "Terminal: " (mapcar #'buffer-name bufs) nil t)))))

(defun suhas/terminal-cycle (step)
  "Show the terminal STEP places along this workspace's terminals (wraps)."
  (if-let* ((buf (suhas/ring-step (suhas/persp-terminal-buffers)
                                  (suhas/terminal--target) step)))
      (suhas/terminal--show buf)
    (suhas/terminal-new)))

(defun suhas/terminal-next ()
  "SPC t l -- next terminal of this workspace."
  (interactive)
  (suhas/terminal-cycle 1))

(defun suhas/terminal-prev ()
  "SPC t h -- previous terminal of this workspace."
  (interactive)
  (suhas/terminal-cycle -1))

(defun suhas/terminal-kill ()
  "SPC t k -- kill the current (or displayed) terminal.
The panel then shows another terminal of this workspace, or closes."
  (interactive)
  (let ((target (suhas/terminal--target)))
    (if (not target)
        (message "No terminal to kill")
      (let ((others (remq target (suhas/persp-terminal-buffers)))
            (win (get-buffer-window target))
            (kill-buffer-query-functions nil))
        (cond ((and others (window-live-p win))
               (display-buffer (car others)))
              ((and (window-live-p win) (not (one-window-p)))
               (delete-window win))
              ((window-live-p win)
               (set-window-dedicated-p win nil)))
        (kill-buffer target)))))

(defun suhas/terminal-kill-all ()
  "SPC t K -- kill every terminal of this workspace and close the panel."
  (interactive)
  (let ((bufs (suhas/persp-terminal-buffers))
        (win (suhas/terminal-window))
        (kill-buffer-query-functions nil))
    (when win
      (if (one-window-p)
          (set-window-dedicated-p win nil)
        (delete-window win)))
    (mapc #'kill-buffer bufs)
    (message "Killed %d terminal(s)" (length bufs))))

(defun suhas/terminal-rename (name)
  "SPC t r -- rename the current (or displayed) terminal to *term:NAME*."
  (interactive
   (list (if (suhas/terminal--target)
             (read-string "Rename terminal to: ")
           (user-error "No terminal to rename"))))
  (unless (string-empty-p name)
    (with-current-buffer (suhas/terminal--target)
      (rename-buffer (format "*term:%s*" name) t))))

(defun suhas/terminal-set-position (position)
  "SPC t p -- put the terminal panel `below' or `right', now and from now on."
  (interactive
   (list (intern (completing-read "Terminal position: " '("below" "right") nil t))))
  (setq suhas/terminal-position position)
  (when-let* ((win (suhas/terminal-window))
              (buf (window-buffer win))
              ((not (one-window-p))))
    (delete-window win)
    (suhas/terminal--show buf))
  (message "Terminal panel: %s" position))

;;; ============================================================
;;; TALKING TO WHATEVER RUNS IN THE TERMINAL
;;; ============================================================

(defun suhas/terminal-send ()
  "SPC t y -- paste into this workspace's terminal, then go there.
With a region: its text. Without: `path:line' of point. A bracketed paste,
so shells and coding agents receive it as one block and nothing runs
until you press RET."
  (interactive)
  (let ((text (if (use-region-p)
                  (string-trim-right
                   (buffer-substring-no-properties (region-beginning) (region-end))
                   "\n+")
                (suhas/location)))
        (term (or (and (suhas/terminal-window)
                       (window-buffer (suhas/terminal-window)))
                  (car (suhas/persp-terminal-buffers))
                  (user-error "No terminal in this workspace (SPC t t)"))))
    (deactivate-mark)
    (with-current-buffer term
      (ghostel-paste-string text))
    (suhas/terminal--show term)))

(defvar suhas/terminal--bell-buffer nil
  "The terminal that rang the bell most recently while you were elsewhere.")

(defun suhas/terminal-bell ()
  "A program rang the bell: if you are not looking at it, say so."
  (unless (ghostel-buffer-focused-p (current-buffer))
    (setq suhas/terminal--bell-buffer (current-buffer))
    (message "%s wants attention (SPC t a)" (buffer-name))))

(defun suhas/terminal-attention ()
  "SPC t a -- jump to the terminal that asked for attention.
First the one that rang the bell, otherwise the next terminal whose
program reported being blocked, done or failed."
  (interactive)
  (if (buffer-live-p suhas/terminal--bell-buffer)
      (let ((buf suhas/terminal--bell-buffer))
        (setq suhas/terminal--bell-buffer nil)
        (when (and (bound-and-true-p persp-mode)
                   (not (suhas/persp-buffer-p buf)))
          (persp-switch-to-buffer buf))
        (suhas/terminal--show buf))
    (ghostel-status-next)))

;;; ============================================================
;;; ENVIRONMENT — Emacs as the editor
;;; ============================================================

(defun suhas/terminal--editor ()
  "emacsclient, as a path without spaces (Windows: 8.3 short name)."
  (let ((client (or (seq-find #'file-executable-p
                              (mapcar (lambda (n) (expand-file-name n invocation-directory))
                                      '("emacsclient" "emacsclient.exe")))
                    (executable-find "emacsclient"))))
    (when client
      (if (fboundp 'w32-short-file-name)
          (or (w32-short-file-name client) client)
        client))))

(defun suhas/terminal--remove-dead-servers ()
  "Delete the server files of semacs sessions that no longer run.
A crashed Emacs leaves its semacs-PID file behind, one per crash."
  (dolist (dir (list (bound-and-true-p server-auth-dir)
                     (bound-and-true-p server-socket-dir)))
    (when (and (stringp dir) (file-directory-p dir))
      (dolist (file (directory-files dir t "\\`semacs-[0-9]+\\'"))
        (unless (process-attributes
                 (string-to-number (substring (file-name-nondirectory file) 7)))
          (ignore-errors (delete-file file)))))))

(defun suhas/terminal--prepare-environment ()
  "Set `ghostel-environment' before a terminal starts.
Starts the Emacs server (once, under a name only this Emacs uses), so
programs in the terminal open files in THIS Emacs: EDITOR and VISUAL
point at emacsclient."
  (require 'server)
  (let ((env (and suhas/terminal-agent-inline
                  (list "CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1")))
        (editor (suhas/terminal--editor)))
    (when editor
      (unless (process-live-p server-process)
        (suhas/terminal--remove-dead-servers)
        (setq server-name (format "semacs-%d" (emacs-pid)))
        (let ((inhibit-message t)) (server-start)))
      (when (process-live-p server-process)
        (push (concat "EDITOR=" editor) env)
        (push (concat "VISUAL=" editor) env)
        (push (if server-use-tcp
                  (concat "EMACS_SERVER_FILE="
                          (expand-file-name server-name server-auth-dir))
                (concat "EMACS_SOCKET_NAME="
                        (expand-file-name server-name server-socket-dir)))
              env)))
    (setq ghostel-environment env)))

(defvar-local suhas/terminal--edit-origin nil
  "The terminal buffer that asked for this file to be edited (server).")

;; The keys live in a buffer-local minor mode: `local-set-key' would have
;; put them in the MAJOR mode's shared map, i.e. in every sh-mode or
;; markdown buffer from then on.
(defvar-keymap suhas/terminal-edit-mode-map
  "C-c C-c" #'suhas/terminal-edit-finish
  "C-c C-k" #'suhas/terminal-edit-abort)

(define-minor-mode suhas/terminal-edit-mode
  "A file a terminal program is waiting for: C-c C-c finishes, C-c C-k aborts."
  :lighter nil)

(defun suhas/terminal--edit-setup ()
  "A program in a terminal opened this file: C-c C-c finishes, C-c C-k aborts.
That is: you were in a terminal, or the file is a throwaway temp file (C-. e,
bash's C-x C-e). A file opened with emacsclient from elsewhere keeps its
mode's own C-c C-c (finish it with C-x #)."
  (let ((origin (window-buffer (selected-window))))
    (when (suhas/terminal-buffer-p origin)
      (setq suhas/terminal--edit-origin origin))
    (when (or suhas/terminal--edit-origin
              (and buffer-file-name (suhas/--temp-file-p buffer-file-name)))
      (suhas/terminal-edit-mode 1)
      (message "C-c C-c (or :wq) to finish, C-c C-k to abort"))))

(defun suhas/terminal-edit-finish ()
  "Save and hand the file back to the program that asked for it."
  (interactive)
  (if (bound-and-true-p with-editor-mode)
      (with-editor-finish nil)          ; magit's commit message & co.
    (save-buffer)
    (server-edit)))

(defun suhas/terminal-edit-abort ()
  "Discard the edit: the program gets an error, so nothing runs."
  (interactive)
  (if (bound-and-true-p with-editor-mode)
      (with-editor-cancel nil)
    (let ((term suhas/terminal--edit-origin))
      (server-edit-abort)
      (when (buffer-live-p term)
        (run-at-time 0 nil #'suhas/terminal--show term)))))

(defun suhas/terminal--edit-return ()
  "After a terminal program's file is done, go back to that terminal."
  (when (buffer-live-p suhas/terminal--edit-origin)
    (let ((term suhas/terminal--edit-origin))
      (run-at-time 0 nil #'suhas/terminal--show term))))

(add-hook 'server-visit-hook #'suhas/terminal--edit-setup)
(add-hook 'server-done-hook #'suhas/terminal--edit-return)

(defun suhas/terminal-edit-input ()
  "C-. e -- edit the current input in an Emacs buffer.
Sends C-x C-e, the edit-in-editor key of bash and of Claude Code. bash
runs the command when you finish (C-c C-c); Claude Code puts the text
back in its input box. The program writes the text to a temp file and
deletes it afterwards; Emacs never backs it up, never starts a language
server for it, and has its mode loaded already (see above)."
  (interactive)
  (let ((term (or (suhas/terminal--target)
                  (user-error "No terminal in this workspace"))))
    (with-current-buffer term
      (ghostel--send-string "\C-x\C-e"))))

;;; ============================================================
;;; KEYS
;;; ============================================================

(defvar-keymap suhas/terminal-map
  :doc "Terminal commands: C-. anywhere, SPC t in Evil states."
  "t" #'suhas/terminal-toggle
  "n" #'suhas/terminal-new
  "s" #'suhas/terminal-switch
  "l" #'suhas/terminal-next
  "h" #'suhas/terminal-prev
  "r" #'suhas/terminal-rename
  "k" #'suhas/terminal-kill
  "K" #'suhas/terminal-kill-all
  "p" #'suhas/terminal-set-position
  "y" #'suhas/terminal-send
  "a" #'suhas/terminal-attention
  "e" #'suhas/terminal-edit-input)

(keymap-set suhas/leader-map "t" (cons "terminal" suhas/terminal-map))

;; Every state, also while typing in a terminal. (Terminal Emacs cannot
;; send C-. or C-`: use C-c t and C-c SPC t there.)
(keymap-global-set "C-." (cons "terminal" suhas/terminal-map))
(keymap-global-set "C-`" #'suhas/terminal-toggle)
(keymap-global-set "C-c t" #'suhas/terminal-toggle)

;;; terminal.el ends here
