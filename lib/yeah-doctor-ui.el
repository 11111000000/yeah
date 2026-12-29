;;; yeah-doctor-ui.el --- actionable Yeah diagnostics -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Commentary:
;;
;; Doctor explains whether Yeah can run and what the person can do next.
;; It never prints a backend object, an API key, or auth-source data.

;;; Code:

(require 'cl-lib)
(require 'yeah-i18n)
(require 'subr-x)
(require 'yeah-faces)
(require 'yeah-gptel)
(require 'yeah-input)
(require 'yeah-layout)
(require 'yeah-result)
(require 'yeah-service)
(require 'yeah-service-ui)

(defgroup yeah-doctor-ui nil
  "The Yeah diagnostic interface."
  :group 'yeah)

(defun yeah-doctor-ui--data-home ()
  "Return Yeah's durable data directory without printing its contents."
  (if (boundp 'yeah-data-home)
      yeah-data-home
    (expand-file-name "yeah/" user-emacs-directory)))

(defun yeah-doctor-ui--version-ok-p ()
  "Return non-nil when the running Emacs is supported."
  (not (version< emacs-version "30.2")))

(defvar yeah-doctor-ui-cgroup-root "/sys/fs/cgroup"
  "Root of the cgroup v2 filesystem the doctor reads.
The variable names the root so a check can hand the doctor a tree of
fake cgroup files; the default is the root of the host.")

(defvar yeah-doctor-ui-self-cgroup "/proc/self/cgroup"
  "The file that names the cgroup of this Emacs process.
A check hands the doctor a fake file of the same shape.")

(defun yeah-doctor-ui--cgroup-path ()
  "Return the path of the cgroup of this Emacs, or nil when it names none.
The file of cgroup v2 holds lines of the shape ID:KEYWORDS:PATH; the
path of the last line is the cgroup of the process."
  (condition-case nil
      (with-temp-buffer
        (insert-file-contents yeah-doctor-ui-self-cgroup)
        (let* ((lines (split-string (buffer-string) "\n" t))
               (line (and lines (car (last lines)))))
          (when (and line (string-match "\\`[0-9]+:[^:]*:\\(.*\\)\\'" line))
            (let ((path (match-string 1 line)))
              (and (stringp path)
                   (not (string-empty-p path))
                   path)))))
    (error nil)))

(defun yeah-doctor-ui--cgroup-number (path)
  "Return the number stored in the file at PATH, or nil when there is none."
  (condition-case nil
      (with-temp-buffer
        (insert-file-contents path)
        (let ((text (string-trim (buffer-string))))
          (and (string-match-p "\\`[0-9]+\\'" text)
               (string-to-number text))))
    (error nil)))

(defun yeah-doctor-ui--cgroup-gib (bytes)
  "Return BYTES as a Gibibyte number with one decimal."
  (/ bytes 1073741824.0))

(defun yeah-doctor-ui--cgroup-report ()
  "Return the memory report of the cgroup of this Emacs as a plist.
The cgroup of the service is shared with the rest of the orchestrator:
the doctor does not own the memory of the host, it names the room the
harness lives in.  The report carries `:status', `:detail' and, when
the room is near its high bound, an `:action'."
  (let* ((path (yeah-doctor-ui--cgroup-path))
         (directory (and path
                         (not (string-empty-p path))
                         (expand-file-name
                          (string-remove-prefix "/" path)
                          yeah-doctor-ui-cgroup-root)))
         (current (and directory
                       (file-exists-p (expand-file-name "memory.current"
                                                        directory))
                       (yeah-doctor-ui--cgroup-number
                        (expand-file-name "memory.current" directory))))
         (high (and directory
                    (file-exists-p (expand-file-name "memory.high"
                                                     directory))
                    (yeah-doctor-ui--cgroup-number
                     (expand-file-name "memory.high" directory))))
         (max (and directory
                   (file-exists-p (expand-file-name "memory.max"
                                                    directory))
                   (yeah-doctor-ui--cgroup-number
                    (expand-file-name "memory.max" directory)))))
    (cond
     ((not (and path current))
      (list :status :unavailable
            :detail (yeah-tr "The cgroup of this Emacs is not readable")))
     ((and (numberp high) (> high 0) (>= current (* 0.9 high)))
      (list :status :action
            :detail (yeah-tr "Cgroup %s: %.1f GiB of %.1f GiB high (%d%%)"
                            path
                            (yeah-doctor-ui--cgroup-gib current)
                            (yeah-doctor-ui--cgroup-gib high)
                            (round (* 100 (/ current (float high)))))
            :action (yeah-tr "The cgroup is near its high bound; other processes share it")))
     (t
      (list :status :ok
            :detail (yeah-tr "Cgroup %s: %.1f GiB%s%s"
                            path
                            (yeah-doctor-ui--cgroup-gib current)
                            (if (and (numberp high) (> high 0))
                                (yeah-tr " of %.1f GiB high"
                                        (yeah-doctor-ui--cgroup-gib high))
                              "")
                            (if (and (numberp max) (> max 0))
                                (yeah-tr ", %.1f GiB max"
                                        (yeah-doctor-ui--cgroup-gib max))
                              "")))))))

(defun yeah-doctor-ui--directory-status (directory)
  "Return the status of DIRECTORY as a plist."
  (cond ((not (stringp directory))
         (list :status :unavailable :detail (yeah-tr "Directory is not configured")))
        ((not (file-directory-p directory))
         (list :status :unavailable :detail (yeah-tr "Directory does not exist")))
        ((not (file-writable-p directory))
         (list :status :action :detail (yeah-tr "Directory is not writable")))
        (t (list :status :ok :detail (yeah-tr "Directory is writable")))))

(defun yeah-doctor-ui--report ()
  "Return every diagnostic of the doctor as a list of plists.
Each check has `:name', `:status', `:detail' and optional `:action'."
  (let ((checks nil))
    (cl-labels ((add (name status detail &optional action)
               (push (list :name name :status status :detail detail
                           :action action)
                     checks)))
      (add "Emacs"
           (if (yeah-doctor-ui--version-ok-p) :ok :action)
           (format "Emacs: %s" emacs-version)
           (and (not (yeah-doctor-ui--version-ok-p))
                (yeah-tr "Yeah requires Emacs 30.2 or newer")))
      (let ((gptel
             (condition-case err
                 (if (yeah-gptel-check-contract) :ok :action)
               (user-error (error-message-string err)))))
        (add "gptel"
             (if (eq gptel :ok) :ok :action)
             (if (eq gptel :ok)
                 (yeah-tr "supported gptel %s" gptel-version)
               (format "%s" gptel))
             (and (not (eq gptel :ok))
                  (yeah-tr "Configure a supported gptel version, then run M-x yeah-doctor"))))
      (add (yeah-tr "Model backend")
           (if (and (boundp 'gptel-backend) gptel-backend) :ok :action)
           (if (and (boundp 'gptel-backend) gptel-backend)
               (yeah-tr "A backend is configured")
             (yeah-tr "No backend is configured"))
           (yeah-tr "This Emacs serves the attached placement; M-x yeah runs the agent in a clean service Emacs whose model comes from yeah-service-init-file (M-x yeah-configure-model creates one)"))
      (add (yeah-tr "Model")
           (if (and (boundp 'gptel-model) gptel-model) :ok :action)
           (if (and (boundp 'gptel-model) gptel-model)
               (yeah-tr "A model is configured")
             (yeah-tr "No model is configured"))
           (yeah-tr "M-x yeah takes the model from the service init file, not from this Emacs"))
      (let* ((file (bound-and-true-p yeah-service-init-file))
             (ok (and (stringp file) (file-exists-p file))))
        (add (yeah-tr "Service model init")
             (if ok :ok :action)
             (if ok
                 (yeah-tr "Service init file: %s" file)
               (yeah-tr "No service init file is set: the service starts clean with no model"))
             (and (not ok)
                  (yeah-tr "Run M-x yeah-configure-model to create one; it sets yeah-service-init-file"))))
      (dolist (item
               (list (list (yeah-tr "Session data") (yeah-doctor-ui--data-home))
                     (list (yeah-tr "Pending input") yeah-input-directory)
                     (list (yeah-tr "Output artifacts") yeah-result-artifact-directory)))
        (let ((report (yeah-doctor-ui--directory-status (cadr item))))
          (add (car item)
               (plist-get report :status)
               (plist-get report :detail)
               (and (not (eq (plist-get report :status) :ok))
                    (yeah-tr "Choose a writable data directory")))))
      (add (yeah-tr "Service Emacs")
           (if (and (file-executable-p yeah-service-emacs)
                    (fboundp 'make-network-process))
               :ok :action)
           (if (file-executable-p yeah-service-emacs)
               (yeah-tr "%s is executable" yeah-service-emacs)
             (yeah-tr "No executable service Emacs was found"))
           (unless (and (file-executable-p yeah-service-emacs)
                        (fboundp 'make-network-process))
             (yeah-tr "Set yeah-service-emacs or install Emacs 30.2")))
      (let ((report (yeah-doctor-ui--cgroup-report)))
        (add (yeah-tr "Cgroup memory")
             (plist-get report :status)
             (plist-get report :detail)
             (plist-get report :action)))
      (add (yeah-tr "Icons")
           :ok
           (if (or (featurep 'nerd-icons) (locate-library "nerd-icons"))
               (yeah-tr "Optional nerd-icons are available")
             (yeah-tr "Text labels will be used; nerd-icons is optional")))
      (add (yeah-tr "Debrief")
           :ok
           (yeah-tr "M-x yeah-debrief reports recent errors and stalls as one copyable report"))
      (nreverse checks))))

(defun yeah-doctor-ui--status-label (status)
  "Return a readable label and face for STATUS."
  (pcase status
    (:ok (cons (yeah-tr "OK") 'yeah-faces-success))
    (:action (cons (yeah-tr "ACTION NEEDED") 'yeah-faces-warning))
    (:unavailable (cons (yeah-tr "UNAVAILABLE") 'yeah-faces-metadata))
    (:warning (cons (yeah-tr "WARNING") 'yeah-faces-warning))
    (:error (cons (yeah-tr "ERROR") 'yeah-faces-error))
    (_ (cons (yeah-tr "UNKNOWN") 'yeah-faces-metadata))))

(defun yeah-doctor-ui--render (checks)
  "Return the rendered diagnostic report of the doctor.
CHECKS are the diagnostics that were run."
  (concat
   (propertize (yeah-tr "Yeah Doctor\n\n") 'face 'yeah-faces-user-heading)
   (yeah-tr "No API keys or secrets are printed.\n\n")
   (mapconcat
    (lambda (check)
      (let* ((status (plist-get check :status))
             (label (yeah-doctor-ui--status-label status))
             (action (plist-get check :action)))
        (concat
         (propertize (format "%-14s" (car label)) 'face (cdr label))
         (format " %s\n" (plist-get check :name))
         (format "  %s\n" (plist-get check :detail))
         (when action
           (yeah-tr "  Next: %s\n" action))
         "\n")))
    checks
    "\n")))

(defvar yeah-doctor-ui-mode-map
  (make-sparse-keymap)
  "Keymap for `yeah-doctor-ui-mode'.")

(define-derived-mode yeah-doctor-ui-mode special-mode "Yeah-Doctor"
  "Show Yeah's local diagnostics."
  (setq-local buffer-read-only t)
  (visual-line-mode 1)
  (yeah-faces-adopt))

;;;###autoload
(defun yeah-doctor-ui-open ()
  "Open Yeah's local diagnostic report."
  (let* ((checks (yeah-doctor-ui--report))
         (buffer (get-buffer-create "*Yeah Doctor*")))
    (with-current-buffer buffer
      (yeah-doctor-ui-mode)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (yeah-doctor-ui--render checks)))
      (goto-char (point-min)))
    ;; the report is read whole: it takes the main window instead of
    ;; sharing it with scratch -- on a 24-row terminal the bottom
    ;; window showed three checks of eleven
    (yeah-layout-show buffer t)
    buffer))

(provide 'yeah-doctor-ui)
;;; yeah-doctor-ui.el ends here
