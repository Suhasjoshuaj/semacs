;;; init.el --- Entry point. Loads modules in dependency order.  -*- lexical-binding: t; -*-
;;; NO configuration lives here. This file is a table of contents.
;;;
;;;   early-init.el         before the frame exists (GC, package quickstart, chrome)
;;;   modules/settings.el   defaults for every knob
;;;   modules/windows.el    Windows defaults (loaded on Windows only)
;;;   local.el              YOUR overrides (untracked; see local.example.el)
;;;   modules/core.el       package manager, defaults, leader map, helpers
;;;   modules/*.el          one concern each, in the order of `suhas/modules'
;;;
;;; Modules load COMPILED (.elc, then native code) and recompile by
;;; themselves in the background after you edit one (`suhas/compile-modules').

(when (version< emacs-version "31.1")
  (error "semacs needs Emacs 31.1 or newer (this is %s)" emacs-version))

;; Customize and package.el write here, never into this file. ui.el loads
;; it (it holds the saved theme, which must come after the theme options).
(setq custom-file (expand-file-name "custom.el" user-emacs-directory)
      ;; The saved theme is re-enabled without a "really load?" prompt.
      custom-safe-themes t)

;;; ============================================================
;;; MODULE LOADER
;;; ============================================================

(defconst suhas/modules-directory
  (expand-file-name "modules/" user-emacs-directory)
  "Where the modules live.")

(defun suhas/load-module (name)
  "Load module NAME: modules/NAME.elc when it is newer than the source
\(its native code, when compiled), else modules/NAME.el.
A missing file or an error is REPORTED, not fatal; the name is
remembered in `suhas/failed-modules' for `suhas/doctor'."
  (condition-case err
      (let ((load-prefer-newer t))
        (load (expand-file-name name suhas/modules-directory) nil t))
    (error
     (add-to-list 'suhas/failed-modules name t)
     (display-warning 'semacs
                      (format "Module `%s' failed to load: %s"
                              name (error-message-string err))
                      :error))))

;; Emacs would native-compile each loaded .elc by itself (JIT), from the
;; SOURCE and in a clean Emacs without core.el's use-package defaults:
;; every `use-package' then loads its package at startup (measured 0.4 s
;; -> 1.45 s). So modules get their native code from the step below.
(with-eval-after-load 'comp-run
  (add-to-list 'native-comp-jit-compilation-deny-list
               (regexp-quote suhas/modules-directory)))

(defun suhas/compile-modules ()
  "Compile every module whose .elc is missing, older than its .el, or
older than the last package install/update: byte code, plus native code
where Emacs supports it.
Runs in a separate Emacs, so this session never waits; the next start
loads the compiled files. Called by itself after startup and after SPC c r."
  (interactive)
  (let* ((packages (expand-file-name "package-quickstart.el" user-emacs-directory))
         (stale (seq-filter
                 (lambda (el)
                   (let ((elc (concat el "c")))
                     (or (file-newer-than-file-p el elc)
                         ;; Packages installed or updated since: the .elc
                         ;; holds their macros (use-package, Evil) expanded.
                         (file-newer-than-file-p packages elc))))
                 (directory-files suhas/modules-directory t "\\.el\\'"))))
    (cond
     ((process-live-p (get-process "semacs-compile")))  ; already at it
     ((not stale)
      (when (called-interactively-p 'interactive)
        (message "Modules are compiled and up to date")))
     (t
      (make-process
       :name "semacs-compile" :buffer " *semacs-compile*" :noquery t
       :command `(,(expand-file-name invocation-name invocation-directory)
                  "--batch" "-Q"
                  "--eval" ,(format "(setq package-user-dir %S)" package-user-dir)
                  ;; The use-package defaults of core.el: compiled without
                  ;; them, every `use-package' would load its package at
                  ;; startup. use-package installs while COMPILING and
                  ;; leaves no install check in the .elc: a package missing
                  ;; then (a first start offline, a deleted elpa/) would
                  ;; never be installed. Keep the runtime check instead
                  ;; (`suhas/ensure-package': one memq per package).
                  "--eval" "(progn (package-activate-all) (require 'use-package)
                              (require 'bytecomp)
                              (setq use-package-always-defer t
                                    use-package-always-ensure t
                                    use-package-ensure-function 'suhas/ensure-package)
                              (advice-add 'use-package-handler/:ensure :around
                                          (lambda (fn &rest args)
                                            (let ((byte-compile-current-file nil))
                                              (apply fn args)))))"
                  "--eval" "(let ((failed nil))
                              (dolist (file command-line-args-left)
                                (if (byte-compile-file file)
                                    (when (native-comp-available-p)
                                      (condition-case nil (native-compile file)
                                        (error (setq failed t))))
                                  (setq failed t)))
                              (setq command-line-args-left nil)
                              (kill-emacs (if failed 1 0)))"
                  ,@stale)
       :sentinel (lambda (proc _event)
                   (unless (process-live-p proc)
                     (unless (zerop (process-exit-status proc))
                       (display-warning 'semacs "Compiling modules failed; their source \
is loaded instead. Details in buffer \" *semacs-compile*\"." :warning)))))))))

(defun suhas/compile-modules-when-idle ()
  "Check the modules' compiled files once Emacs has been idle a moment."
  (run-with-idle-timer 3 nil #'suhas/compile-modules))
(add-hook 'emacs-startup-hook #'suhas/compile-modules-when-idle)

(defun suhas/load-optional (file)
  "Load FILE (relative to the config directory) if it exists; report errors."
  (let ((file (expand-file-name file user-emacs-directory)))
    (when (file-exists-p file)
      (condition-case err
          (load file nil t)
        (error
         (display-warning 'semacs
                          (format "%s failed: %s" (file-name-nondirectory file)
                                  (error-message-string err))
                          :error))))))

;;; ============================================================
;;; SETTINGS, PLATFORM DEFAULTS, THEN LOCAL OVERRIDES
;;; ============================================================

(setq suhas/failed-modules nil)
(suhas/load-module "settings")
(unless (boundp 'suhas/modules)
  (error "semacs: modules/settings.el is missing or failed to load (looked in %s)"
         (expand-file-name "modules/" user-emacs-directory)))

;; The ONLY Windows hook-up. To drop Windows: delete this line and
;; modules/windows.el.
(when suhas/windows-p (suhas/load-module "windows"))

(suhas/load-optional "local.el")

;;; ============================================================
;;; STARTUP DIAGNOSTICS AND GC
;;; ============================================================

(defvar suhas--gc-timer nil
  "Idle timer that collects garbage while you are not typing.")

(defun suhas/gc-restore ()
  "Leave startup GC settings: collect rarely, and preferably while idle."
  (setq gc-cons-threshold (* 64 1024 1024)
        gc-cons-percentage 0.1)
  (when (timerp suhas--gc-timer) (cancel-timer suhas--gc-timer))
  (setq suhas--gc-timer (run-with-idle-timer 15 t #'garbage-collect)))
;; Depth -90: an error in a later function on the hook cannot skip it.
(add-hook 'emacs-startup-hook #'suhas/gc-restore -90)

(defun suhas/display-startup-time ()
  "Report startup time in *Messages*."
  (message "semacs: ready in %.2fs (%d packages, %d GCs)"
           (float-time (time-subtract after-init-time before-init-time))
           (length package-activated-list)
           gcs-done))
(add-hook 'emacs-startup-hook #'suhas/display-startup-time)

;;; ============================================================
;;; LOAD ORDER
;;; ============================================================

;; CORE always loads first and cannot be switched off.
(suhas/load-module "core")

;; Everything else: the list lives in settings.el (override in local.el).
(dolist (module suhas/modules)
  (suhas/load-module module))

(when suhas/failed-modules
  (display-warning 'semacs
                   (format "Modules that failed to load: %s. Run M-x suhas/doctor."
                           (mapconcat #'identity suhas/failed-modules ", "))
                   :warning))

;;; init.el ends here
