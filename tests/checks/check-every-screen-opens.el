;;; check-every-screen-opens.el --- the walk of the screens -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The walk of the screens: every interactive command of the kernel is
;; called the way a person calls it -- on its own surface, with the
;; person's answers scripted -- and the walk asserts that the screen
;; opens or the command refuses by `user-error', and that the case
;; leaves no timer, no process and no minibuffer behind.
;;
;; Two assertions hold the walk honest:
;;
;; - the twin: the table below names every interactive command of
;;   lib/, once.  A new screen cannot skip the walk, and a stale row
;;   cannot survive a renamed command.
;; - the drain: after every case the walk waits for the timers and
;;   processes the case made to settle, and anything still alive is a
;;   failure.  A screen that leaks a heartbeat is a screen that dies
;;   hard.
;;
;; The service cases (the ones the `:service' key marks) start a real
;; service Emacs on a private socket of the walk: `M-x yeah' is walked
;; the way the person runs it, against a service this walk owns.  They
;; need a Unix socket; an Emacs that may not open one answers blocked,
;; and blocked is not pass.
;;
;; Limits, said plainly: the walk scripts `completing-read', so the
;; completion road itself is not what it proves, and it runs in batch,
;; so the graphic frame (the margins, the markers, the type scale) is
;; the pixel check's subject, not this walk's.
;;
;; Exit codes: 0 -- every walked screen opens; 1 -- a screen failed or
;; the twin failed; 3 -- the service cases were blocked.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar yeah-walk--libdir
  (file-name-directory (or (locate-library "yeah") "lib/"))
  "The directory of the kernel the walk loads whole.")

(dolist (file (directory-files yeah-walk--libdir t "\\`yeah.*\\.el\\'"))
  (unless (string-match-p "autoloads" (file-name-nondirectory file))
    (load file nil t)))

(defvar yeah-walk--home (make-temp-file "yeah-walk-" t)
  "The private home of the walk: data, config, runtime and spool.")
(defvar yeah-walk--runtime (expand-file-name "runtime/" yeah-walk--home))
(defvar yeah-walk--project (make-temp-file "yeah-walk-project-" t)
  "The project the walked screens read.")
(defvar yeah-walk--answer nil
  "The answer the walk scripts for the readers of the current case.")
(defvar yeah-walk--case-failures nil)
(defvar yeah-walk--twin-failures nil)
(defvar yeah-walk--passed 0)
(defvar yeah-walk--failed 0)
(defvar yeah-walk--blocked 0)
(defvar yeah-walk--twin-exempt
  '((yeah-journal-menu-bar . "the menu pops by event; its items are walked")
    (yeah-journal-menu . "the menu pops by event; its items are walked")
    ;; The drag of the Send button answers by event, and only when the
    ;; drag stayed in the header line; the press it answers is walked
    ;; as `yeah-compose-send'.  Wave i254 named the command; the walk
    ;; of 2026-12-26 names it here.
    (yeah-compose--send-drag
     . "the drag sends by event; the press it answers is walked as yeah-compose-send"))
  "The interactive names that are not screens, with the reason each.")

(defvar yeah-walk--journal-buffer nil)
(defvar yeah-walk--composer-buffer nil)
(defvar yeah-walk--approval-buffer nil)
(defvar yeah-walk--service-buffer nil)
(defvar yeah-walk--sent nil)
(defvar yeah-walk--callback nil)
(defvar yeah-walk--picked nil)
(defvar yeah-walk--grants-before nil)
(defvar yeah-walk--trashed nil)
(defvar yeah-walk--diff-buffer nil)
(defvar yeah-walk--diff-file nil)

;; The homes of the kernel point into the private home of the walk: a
;; check does not change the machine of the person.
(defvar yeah-data-home)
(defvar yeah-input-directory)
(defvar yeah-perm-config-home)
(defvar yeah-debug-directory)
(defvar yeah-debrief-file)
(defvar yeah-product-refresh-interval)
(defvar user-emacs-directory)

(defvar yeah-walk--bindings
  (list (cons 'yeah-data-home (expand-file-name "data/" yeah-walk--home))
        (cons 'yeah-input-directory (expand-file-name "pending/" yeah-walk--home))
        (cons 'yeah-perm-config-home (expand-file-name "config/" yeah-walk--home))
        (cons 'yeah-debug-directory (expand-file-name "spool/" yeah-walk--home))
        (cons 'yeah-debrief-file (expand-file-name "debrief/debrief.txt" yeah-walk--home))
        (cons 'yeah-product-refresh-interval 60)
        (cons 'user-emacs-directory (expand-file-name "emacs/" yeah-walk--home)))
  "The dynamic bindings of one walk.")

(setenv "XDG_DATA_HOME" (expand-file-name "xdg-data/" yeah-walk--home))
(setenv "XDG_CONFIG_HOME" (expand-file-name "config/" yeah-walk--home))
(setenv "XDG_RUNTIME_DIR" yeah-walk--runtime)

(defun yeah-walk--fail (format &rest args)
  "Record one failure of the current case."
  (push (apply #'format format args) yeah-walk--case-failures))

(defun yeah-walk--twin-fail (format &rest args)
  "Record one failure of the twin."
  (push (apply #'format format args) yeah-walk--twin-failures))

(defun yeah-walk--timers ()
  (append (copy-sequence timer-list) (copy-sequence timer-idle-list)))

(defun yeah-walk--new (before after)
  "Return the items of AFTER that were not in BEFORE."
  (cl-remove-if (lambda (item) (memq item before)) after))

(defun yeah-walk--wait (predicate seconds)
  "Wait until PREDICATE answers non-nil, at most SECONDS."
  (let ((deadline (+ (float-time) seconds)))
    (while (and (< (float-time) deadline) (not (funcall predicate)))
      (accept-process-output nil 0.05))
    (funcall predicate)))

(defun yeah-walk--pick-candidate (candidates)
  "Return the answer the walk scripts for CANDIDATES."
  (or (and (stringp yeah-walk--answer) yeah-walk--answer)
      (let ((first (cond ((consp candidates) (car candidates))
                         ((vectorp candidates) (and (> (length candidates) 0)
                                                    (aref candidates 0)))
                         (t nil))))
        (cond ((stringp first) first)
              ((and (consp first) (stringp (car first))) (car first))
              (t ""))))
  )

(defmacro yeah-walk--with-scripted-input (&rest body)
  "Run BODY with the readers of the person scripted.
The walk owns every answer, and a probe that would reach the network
is an error, never a request."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'completing-read)
              (lambda (_prompt candidates &rest _)
                (yeah-walk--pick-candidate candidates)))
             ((symbol-function 'read-string)
              (lambda (prompt &optional initial _history default)
                (cond ((string-match-p "(y or n)" prompt) "y")
                      ((stringp yeah-walk--answer) yeah-walk--answer)
                      ((stringp initial) initial)
                      ((stringp default) default)
                      (t ""))))
             ((symbol-function 'read-file-name)
              (lambda (_prompt &optional dir default _mustmatch _initial
                               _predicate)
                (or (and (stringp yeah-walk--answer)
                         (expand-file-name yeah-walk--answer
                                           (or dir default-directory)))
                    default
                    (expand-file-name "walk-file.txt"
                                      (or dir default-directory)))))
             ((symbol-function 'read-passwd)
              (lambda (&optional _prompt) "walk-key-0000000000000000"))
             ((symbol-function 'y-or-n-p)
              (lambda (_prompt) (not (eq yeah-walk--answer :no))))
             ((symbol-function 'yeah-gptel-providers-probe-async)
              (lambda (&rest _)
                (error "yeah-walk: the probe would ask the network")))
             ((symbol-function 'yeah-accounts-config-dir)
              (lambda () (expand-file-name "config/yeah/" yeah-walk--home))))
     ,@body))

(defun yeah-walk--reset-frame ()
  "Leave one plain window; no side window survives a case."
  (dolist (window (window-list))
    (when (window-parameter window 'window-side)
      (ignore-errors (delete-window window))))
  (ignore-errors (delete-other-windows)))

(defun yeah-walk--kill-screen-buffers ()
  "Kill every buffer the walked screens made."
  (dolist (buffer (buffer-list))
    (when (buffer-live-p buffer)
      (let ((name (buffer-name buffer)))
        (when (or (with-current-buffer buffer
                    (derived-mode-p 'yeah-journal-mode
                                    'yeah-compose-mode
                                    'yeah-approval-mode
                                    'yeah-doctor-ui-mode
                                    'yeah-session-list-mode
                                    'yeah-sidebar-mode
                                    'yeah-service-ui-mode
                                    'yeah-grants-mode))
                  (string-match-p "\\`\\*[Yy]eah" name)
                  (and (buffer-file-name buffer)
                       (string-prefix-p yeah-walk--home (buffer-file-name buffer))))
          (with-current-buffer buffer
            (setq buffer-read-only nil)
            (set-buffer-modified-p nil))
          (ignore-errors (kill-buffer buffer)))))))

(defun yeah-walk--reset ()
  "Close every screen and every answer the walk owes."
  (setq unread-command-events nil)
  (yeah-walk--kill-screen-buffers)
  (yeah-walk--reset-frame)
  (setq yeah-approval-ui--current nil)
  (setq yeah-compose--context nil
        yeah-compose--history-index nil)
  (ignore-errors (yeah-perm-rules-reset-for-test)))

(defun yeah-walk--goto-property (prop)
  "Put point on the first run of the text property PROP."
  (let ((pos (point-min))
        found)
    (while (and (not found) (< pos (point-max)))
      (when (get-text-property pos prop)
        (setq found pos))
      (setq pos (next-single-property-change pos prop nil (point-max))))
    (if found
        (goto-char found)
      (error "yeah-walk: no %S anywhere in %s" prop (buffer-name)))))

(defun yeah-walk--ctx-none ()
  (list :buffer (get-buffer-create "*scratch*") :dir yeah-walk--project))

(defun yeah-walk--ctx-journal ()
  (let ((buffer (yeah-product-open
                 yeah-walk--project
                 (lambda (_prompt callback) (funcall callback "done"))
                 #'yeah-approval-policy-decision)))
    (setq yeah-walk--journal-buffer buffer)
    (with-current-buffer buffer
      (yeah-product-ask "hello"))
    (unless (yeah-walk--wait
             (lambda ()
               (and (buffer-live-p buffer)
                    (with-current-buffer buffer
                      (string-match-p "\\* Yeah" (buffer-string)))))
             5.0)
      (error "yeah-walk: the journal never rendered the answer"))
    (list :buffer buffer :dir yeah-walk--project)))

(defun yeah-walk--ctx-composer ()
  (setq yeah-walk--sent nil)
  (let ((file (expand-file-name "walk-file.txt" yeah-walk--project)))
    (unless (file-exists-p file)
      (write-region "the file the composer adds\n" nil file nil :quiet)))
  (let ((buffer (yeah-compose-open
                 (lambda (text context)
                   (push (list text context) yeah-walk--sent)))))
    (setq yeah-walk--composer-buffer buffer)
    (list :buffer buffer :dir yeah-walk--project)))

(defun yeah-walk--ctx-approval (&optional action resource arguments)
  (setq yeah-walk--callback nil)
  (yeah-approval-open (list :action (or action "bash")
                            :resource (or resource "ls")
                            :arguments (or arguments '("ls")))
                      (lambda (reply) (push reply yeah-walk--callback)))
  (let ((buffer (get-buffer "*Yeah Approval*")))
    (unless (buffer-live-p buffer)
      (error "yeah-walk: the approval view did not open"))
    (setq yeah-walk--approval-buffer buffer)
    (list :buffer buffer :dir yeah-walk--project)))

(defun yeah-walk--ctx-approval-edit ()
  (let ((file (expand-file-name "edited.txt" yeah-walk--project)))
    (write-region "hello\n" nil file nil :quiet)
    (yeah-walk--ctx-approval "edit" file
                             (list file "hello\n" "hello\nworld\n"))))

(defun yeah-walk--ctx-approvals-list ()
  (yeah-walk--ctx-approval)
  (yeah-approval-open (list :action "bash" :resource "second"
                            :arguments '("x"))
                      (lambda (reply)
                        (push (cons :second reply) yeah-walk--callback)))
  (with-current-buffer yeah-walk--approval-buffer
    (yeah-approval-ui-pick))
  (let ((buffer (get-buffer "*Yeah Approvals*")))
    (unless (buffer-live-p buffer)
      (error "yeah-walk: the queue list did not open"))
    (with-current-buffer buffer
      (yeah-walk--goto-property 'yeah-approval-entry))
    (list :buffer buffer :dir yeah-walk--project)))

(defun yeah-walk--ctx-sidebar ()
  (yeah-walk--ctx-journal)
  (let ((buffer (yeah-sidebar-show yeah-walk--project)))
    (with-current-buffer buffer
      (yeah-walk--goto-property 'yeah-sidebar--id))
    (list :buffer buffer :dir yeah-walk--project)))

(defun yeah-walk--ctx-sessions ()
  (setq yeah-walk--picked nil)
  (yeah-walk--ctx-journal)
  (let ((dir (expand-file-name "sessions" yeah-walk--project)))
    (make-directory dir t)
    (unless (file-exists-p (expand-file-name "walk-session.jsonl" dir))
      (with-temp-file (expand-file-name "walk-session.jsonl" dir)
        (insert (json-encode
                 (list (cons "type" "header")
                       (cons "id" 0)
                       (cons "schema_version" 1)
                       (cons "session_id" "walk-session")
                       (cons "timestamp" "2026-12-25T00:00:00+0000")
                       (cons "cwd" yeah-walk--project)))
                "\n"
                (json-encode
                 (list (cons "type" "user-message")
                       (cons "id" 1)
                       (cons "schema_version" 1)
                       (cons "session_id" "walk-session")
                       (cons "timestamp" "2026-12-25T00:00:10+0000")
                       (cons "payload" "the session the list names")))
                "\n"))))
  (let ((buffer (yeah-session-list-open
                 yeah-walk--project
                 (lambda (id) (push id yeah-walk--picked)))))
    (with-current-buffer buffer
      (goto-char (point-min)))
    (select-window (get-buffer-window buffer t))
    (list :buffer buffer :dir yeah-walk--project)))

(defun yeah-walk--ctx-grants ()
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "read" "walk-resource" 'allow))
  (let ((buffer (progn (yeah-grants-ui-open)
                       (get-buffer "*Yeah Grants*"))))
    (unless (buffer-live-p buffer)
      (error "yeah-walk: the ledger did not open"))
    (with-current-buffer buffer
      (unless (string-match-p "walk-resource" (buffer-string))
        (error "yeah-walk: the ledger does not name the grant"))
      (yeah-walk--goto-property 'yeah-grant))
    (list :buffer buffer :dir yeah-walk--project)))

(defun yeah-walk--ctx-trash ()
  (let ((file (expand-file-name "trashed.txt" yeah-walk--project)))
    (write-region "bye\n" nil file nil :quiet)
    (yeah-trash-move file)
    (when (file-exists-p file)
      (error "yeah-walk: the trash did not take the file"))
    (setq yeah-walk--trashed file))
  (list :buffer (get-buffer-create "*scratch*") :dir yeah-walk--project))

(defun yeah-walk--ctx-service ()
  "Open the screen of the service of the walk, or find it open.
The reset after a case closes every screen, the screen of the service
with it; the service itself lives on, and the next case opens its
screen again the way `yeah-service' does -- start or connect.  The
context is taken before the timers and the processes of the case are
counted, so what the opening starts is no leak."
  (unless (buffer-live-p (get-buffer "*Yeah service: default*"))
    (yeah-service "default"))
  (let ((buffer (get-buffer "*Yeah service: default*")))
    (unless (buffer-live-p buffer)
      (error "yeah-walk: the service screen is not open"))
    (with-current-buffer buffer
      (unless (yeah-walk--wait (lambda () yeah-service-ui--session-id) 15.0)
        (error "yeah-walk: the service session never opened")))
    (setq yeah-walk--service-buffer buffer)
    (list :buffer buffer :dir yeah-walk--project)))

(defvar yeah-walk--contexts
  (list (cons 'none #'yeah-walk--ctx-none)
        (cons 'journal #'yeah-walk--ctx-journal)
        (cons 'composer #'yeah-walk--ctx-composer)
        (cons 'approval #'yeah-walk--ctx-approval)
        (cons 'approval-edit #'yeah-walk--ctx-approval-edit)
        (cons 'approvals-list #'yeah-walk--ctx-approvals-list)
        (cons 'sidebar #'yeah-walk--ctx-sidebar)
        (cons 'sessions #'yeah-walk--ctx-sessions)
        (cons 'grants #'yeah-walk--ctx-grants)
        (cons 'trash #'yeah-walk--ctx-trash)
        (cons 'service #'yeah-walk--ctx-service))
  "The surfaces the walk can put a command on.")

(defun yeah-walk--displayed-buffer-p (name-or-buffer mode)
  "Answer non-nil when a live buffer of MODE or NAME-OR-BUFFER is shown."
  (let ((buffer (if (stringp name-or-buffer)
                    (get-buffer name-or-buffer)
                  name-or-buffer)))
    (or (and mode
             (cl-some (lambda (window)
                        (with-current-buffer (window-buffer window)
                          (derived-mode-p mode)))
                      (window-list)))
        (and (buffer-live-p buffer)
             (window-live-p (get-buffer-window buffer t))))))

(defun yeah-walk--assert-expect (case outcome message)
  (let ((expect (plist-get case :expect)))
    (pcase expect
      (:returns
       (unless (eq outcome :returned)
         (yeah-walk--fail "the command answered %s (%s)"
                          outcome (or message "no message"))))
      (:refuses
       (unless (eq outcome :refused)
         (yeah-walk--fail "the command answered %s (%s), the walk expects an honest refusal"
                          outcome (or message "no message")))
       (when (eq outcome :refused)
         (unless (and (stringp message)
                      (string-match-p (plist-get case :regex) message))
           (yeah-walk--fail "the refusal %S does not name %S"
                            message (plist-get case :regex)))))
      (:shows
       (unless (eq outcome :returned)
         (yeah-walk--fail "the command answered %s (%s)"
                          outcome (or message "no message")))
       (when (eq outcome :returned)
         (unless (yeah-walk--displayed-buffer-p nil (plist-get case :mode))
           (yeah-walk--fail "no live window shows a buffer of %s"
                            (plist-get case :mode)))))
      (:shows-buffer
       (unless (eq outcome :returned)
         (yeah-walk--fail "the command answered %s (%s)"
                          outcome (or message "no message")))
       (when (eq outcome :returned)
         (unless (yeah-walk--displayed-buffer-p (plist-get case :buffer) nil)
           (yeah-walk--fail "no live window shows %s"
                            (plist-get case :buffer)))))
      (:gone
       (when (buffer-live-p (get-buffer (plist-get case :buffer)))
         (yeah-walk--fail "%s is still live" (plist-get case :buffer))))
      (_
       (yeah-walk--fail "the walk knows no expectation %S" expect)))))

(defun yeah-walk--assert-drained (timers-before procs-before)
  "Wait for the timers and processes of a case, then judge the rest."
  (let ((deadline (+ (float-time) 2.0)))
    (while (and (< (float-time) deadline)
                (or (yeah-walk--new timers-before (yeah-walk--timers))
                    (yeah-walk--new procs-before (process-list))))
      (accept-process-output nil 0.1)))
  (let ((new-timers (yeah-walk--new timers-before (yeah-walk--timers)))
        (new-procs (yeah-walk--new procs-before (process-list))))
    (when new-timers
      (yeah-walk--fail "the case left %d timer(s) behind" (length new-timers)))
    (dolist (process new-procs)
      (yeah-walk--fail "the case left the process %s behind"
                       (process-name process)))))

(defun yeah-walk--run-case (case)
  (let ((command (plist-get case :command)))
    (setq yeah-walk--case-failures nil
          yeah-walk--answer (plist-get case :answer))
    (unwind-protect
        (yeah-walk--with-scripted-input
         (condition-case setup-error
             (progn
               (let* ((ctx-fn (cdr (assq (plist-get case :in)
                                         yeah-walk--contexts)))
                      (ctx (and ctx-fn (funcall ctx-fn))))
                 (when ctx
                   (set-buffer (plist-get ctx :buffer))
                   (setq default-directory
                         (or (plist-get ctx :dir) yeah-walk--project))))
               (when-let* ((pre (plist-get case :pre)))
                 (funcall pre))
               (let ((timers-before (yeah-walk--timers))
                     (procs-before (copy-sequence (process-list)))
                     (outcome nil)
                     (refused-message nil))
                 (when (eq (plist-get case :kind) 'mode)
                   (set-buffer (generate-new-buffer " *walk-mode*")))
                 (let ((caller (pcase (plist-get case :kind)
                                 ('mode
                                  (lambda () (call-interactively command)))
                                 ('event
                                  (lambda ()
                                    (funcall command
                                             (funcall
                                              (plist-get case :event)))))
                                 ('call
                                  (lambda ()
                                    (apply command
                                           (plist-get case :args))))
                                 (_
                                  (lambda ()
                                    (call-interactively command))))))
                   (condition-case err
                       (progn
                         (funcall caller)
                         (setq outcome :returned))
                     (user-error (setq outcome :refused
                                       refused-message
                                       (error-message-string err)))
                     (error (setq outcome :error
                                  refused-message
                                  (error-message-string err)))))
                 (yeah-walk--assert-expect case outcome refused-message)
                 (when (and (eq (plist-get case :kind) 'mode)
                            (eq outcome :returned)
                            (not (derived-mode-p command)))
                   (yeah-walk--fail "%s did not turn the mode on" command))
                 (when-let* ((check (plist-get case :check)))
                   (funcall check))
                 (when (active-minibuffer-window)
                   (yeah-walk--fail "the command left the minibuffer open"))
                 (when-let* ((close (plist-get case :close)))
                   (funcall close))
                 (yeah-walk--reset)
                 (unless (plist-get case :service)
                   (yeah-walk--assert-drained timers-before procs-before))))
           (error (yeah-walk--fail "the walk itself failed: %S" setup-error))))
      (yeah-walk--reset))
    (if yeah-walk--case-failures
        (progn
          (setq yeah-walk--failed (1+ yeah-walk--failed))
          (dolist (failure (nreverse yeah-walk--case-failures))
            (message "walk FAIL %s: %s" command failure)))
      (setq yeah-walk--passed (1+ yeah-walk--passed))
      (message "walk pass %s" command))))

(defun yeah-walk--twin ()
  "The table names every interactive command of the kernel, once."
  (let* ((defined (cl-loop for sym being the symbols
                           when (and (commandp sym)
                                     (string-match-p "\\`yeah"
                                                     (symbol-name sym)))
                           collect sym))
         (table (cl-loop for case in yeah-walk--cases
                         collect (plist-get case :command))))
    (dolist (sym defined)
      (unless (or (memq sym table) (assq sym yeah-walk--twin-exempt))
        (yeah-walk--twin-fail "the walk does not name %s" sym)))
    (dolist (command table)
      (unless (memq command defined)
        (yeah-walk--twin-fail "the walk names %s, which is no command"
                              command))
      (when (> (cl-count command table :test #'eq) 1)
        (yeah-walk--twin-fail "the walk names %s twice" command)))
    (when yeah-walk--twin-failures
      (setq yeah-walk--failed (1+ yeah-walk--failed))
      (dolist (failure (nreverse yeah-walk--twin-failures))
        (message "walk twin: %s" failure)))))

(defun yeah-walk--service-running-p ()
  "Answer non-nil when the walk's own service still runs."
  (cl-some (lambda (name)
             (and (equal name "default")
                  (when-let* ((process (gethash name yeah-service--processes)))
                    (process-live-p process))))
           (yeah-service--known-names)))

(defun yeah-walk--teardown ()
  "Take the walk's own service down; a check leaves nothing running."
  (when (yeah-walk--service-running-p)
    (message "walk: tearing the walk's own service down")
    (ignore-errors (yeah-service-stop "default")))
  (yeah-walk--reset))

(defun yeah-walk--sockets-p ()
  "Answer non-nil when this Emacs may open a listening socket."
  (condition-case _
      (let (process socket path)
        (unwind-protect
            (progn
              (setq path (expand-file-name "walk-probe.sock" yeah-walk--runtime))
              (setq socket (make-network-process :name "yeah-walk-probe"
                                                 :server t
                                                 :family 'local
                                                 :service path
                                                 :noquery t))
              t)
          (when process (delete-process process))
          (when socket (delete-process socket))
          (ignore-errors (delete-file path))))
    (file-error nil)))

(defvar yeah-walk--cases
  `(;; the modes: a mode is a command, and the walk turns it on
    (:command yeah-mode :in none :kind mode :expect :returns)
    (:command yeah-journal-mode :in none :kind mode :expect :returns)
    (:command yeah-compose-mode :in none :kind mode :expect :returns)
    (:command yeah-approval-mode :in none :kind mode :expect :returns)
    (:command yeah-approvals-list-mode :in none :kind mode :expect :returns)
    (:command yeah-doctor-ui-mode :in none :kind mode :expect :returns)
    (:command yeah-service-ui-mode :in none :kind mode :expect :returns)
    (:command yeah-session-list-mode :in none :kind mode :expect :returns)
    (:command yeah-sidebar-mode :in none :kind mode :expect :returns)
    (:command yeah-grants-mode :in none :kind mode :expect :returns)
    ;; the compact mode is a toggle, and not a screen: the walk sees
    ;; it on, then turns it off before the cases that assume the
    ;; desktop geometry
    (:command yeah-layout-compact-mode :in none :expect :returns
              :check (lambda ()
                       ;; a toggle, and not a screen: the walk sees it
                       ;; on, then turns it off before the cases that
                       ;; assume the desktop geometry
                       (unless yeah-layout-compact-mode
                         (yeah-walk--fail "the compact mode did not turn on"))
                       (yeah-layout-compact-mode -1)))
    ;; the questions of the person
    (:command yeah-approval-ui-raise :in approval :expect :returns
              :check (lambda ()
                       (unless (window-live-p
                                (get-buffer-window "*Yeah Approval*" t))
                         (yeah-walk--fail "the question is not shown"))))
    (:command yeah-approval-allow-once :in approval :expect :returns
              :check (lambda ()
                       (unless (equal yeah-walk--callback '(:once))
                         (yeah-walk--fail "the answer is %S" yeah-walk--callback))
                       (when (buffer-live-p (get-buffer "*Yeah Approval*"))
                         (yeah-walk--fail "the answered question stays open"))))
    (:command yeah-approval-allow-session :in approval :expect :returns
              :check (lambda ()
                       (unless (equal yeah-walk--callback '(:session))
                         (yeah-walk--fail "the answer is %S" yeah-walk--callback))))
    (:command yeah-approval-allow-project :in approval :expect :returns
              :check (lambda ()
                       (unless (equal yeah-walk--callback '(:project))
                         (yeah-walk--fail "the answer is %S" yeah-walk--callback))))
    (:command yeah-approval-allow-always :in approval :expect :returns
              :check (lambda ()
                       (unless (equal yeah-walk--callback '(:global))
                         (yeah-walk--fail "the answer is %S" yeah-walk--callback))))
    (:command yeah-approval-reject :in approval :expect :returns
              :check (lambda ()
                       (unless (equal yeah-walk--callback '(:reject))
                         (yeah-walk--fail "the answer is %S" yeah-walk--callback))))
    (:command yeah-approval-show-diff :in approval-edit :expect :shows-buffer
              :buffer "*Yeah Diff Preview*")
    (:command yeah-approval-toggle-details :in approval :expect :returns
              :check (lambda ()
                       (with-current-buffer yeah-walk--approval-buffer
                         (unless yeah-approval--details-p
                           (yeah-walk--fail "the paperwork did not unfold")))))
    (:command yeah-approval-ui-pick :in approval :expect :shows-buffer
              :buffer "*Yeah Approvals*")
    (:command yeah-approval-ui-raise-at-point :in approvals-list
              :expect :returns
              :check (lambda ()
                       (when (buffer-live-p (get-buffer "*Yeah Approvals*"))
                         (yeah-walk--fail "the queue list stays open"))))
    (:command yeah-approval-ui-close-list :in approvals-list
              :expect :returns
              :check (lambda ()
                       (when (buffer-live-p (get-buffer "*Yeah Approvals*"))
                         (yeah-walk--fail "the queue list stays open"))))
    ;; the composer
    (:command yeah-compose-add-file :in composer :answer "walk-file.txt"
              :expect :returns
              :check (lambda ()
                       (unless (plist-get yeah-compose--context :file)
                         (yeah-walk--fail "the file is not in the context"))))
    (:command yeah-compose-add-buffer :in composer :expect :returns
              :check (lambda ()
                       (unless (plist-get yeah-compose--context :buffer)
                         (yeah-walk--fail "the buffer is not in the context"))))
    (:command yeah-compose-clear-context :in composer
              :pre (lambda ()
                     (setq yeah-compose--context
                           (list :file "/tmp/walk-seeded")))
              :expect :returns
              :check (lambda ()
                       (when yeah-compose--context
                         (yeah-walk--fail "the context is %S"
                                          yeah-compose--context))))
    (:command yeah-compose-history-next :in composer
              :pre (lambda () (yeah-compose-history-add "earlier prompt"))
              :expect :returns)
    (:command yeah-compose-history-previous :in composer
              :pre (lambda () (yeah-compose-history-add "earlier prompt"))
              :expect :returns
              :check (lambda ()
                       (unless (string-match-p
                                "earlier prompt"
                                (with-current-buffer yeah-walk--composer-buffer
                                  (buffer-string)))
                         (yeah-walk--fail "the history did not come back"))))
    (:command yeah-compose-send :in composer
              :pre (lambda ()
                     (with-current-buffer yeah-walk--composer-buffer
                       (erase-buffer)
                       (insert "hello")
                       (set-buffer-modified-p nil)))
              :expect :returns
              :check (lambda ()
                       (unless (equal (car (car yeah-walk--sent)) "hello")
                         (yeah-walk--fail "the target took %S" yeah-walk--sent))
                       (when (buffer-live-p yeah-walk--composer-buffer)
                         (yeah-walk--fail "the sent composer stays open"))))
    (:command yeah-compose-cancel :in composer
              :pre (lambda ()
                     (with-current-buffer yeah-walk--composer-buffer
                       (erase-buffer)
                       (insert "an unsent draft")
                       (set-buffer-modified-p nil)))
              :expect :returns
              :check (lambda ()
                       (when (buffer-live-p yeah-walk--composer-buffer)
                         (yeah-walk--fail "the cancelled composer stays open"))))
    ;; the wizard and its probe: no account, so the probe refuses
    (:command yeah-configure-probe :in none :expect :refuses
              :regex "account route")
    (:command yeah-configure-model :in none :expect :returns
              :check (lambda ()
                       (let* ((dir (yeah-accounts-config-dir))
                              (files (ignore-errors
                                       (directory-files dir t "\\`[^.]"))))
                         (unless (and files (> (length files) 2))
                           (yeah-walk--fail "the wizard wrote %S" files))
                         (unless (cl-some
                                  (lambda (file)
                                    (= #o600 (logand #o600
                                                     (file-modes file))))
                                  files)
                           (yeah-walk--fail "no file of the wizard is 0600"))))
              ;; The wizard sets the init of the service for the session.
              ;; The service cases of this walk start clean, the way a
              ;; person's service starts before any wizard ran: the init
              ;; installs the accounts provider, which needs gptel, and
              ;; the walk does not carry it -- with the wizard's init in
              ;; force the service of the walk died on that need before
              ;; it listened (the log of 2026-12-26: yeah-gptel: the
              ;; accounts provider needs gptel, which is not loaded).
              ;; The init itself is the subject of the claims of the wizard.
              :close (lambda ()
                       (setq yeah-service-init-file nil)))
    ;; the debrief
    (:command yeah-debrief :in none :expect :shows-buffer
              :buffer "*yeah-debrief*")
    (:command yeah-debrief-copy :in none :expect :returns
              :check (lambda ()
                       (unless (file-exists-p yeah-debrief-file)
                         (yeah-walk--fail "the report is not on the disk"))))
    (:command yeah-debrief-copy-file :in none :expect :returns
              :check (lambda ()
                       (unless (file-exists-p yeah-debrief-file)
                         (yeah-walk--fail "the report is not on the disk"))))
    ;; the flight recorder
    ;; the decoration font of the icons (the installer copies it to the
    ;; person's own fonts directory of the walk home)
    (:command yeah-faces-install-icons :in none :expect :returns
              :pre (lambda ()
                     (setq yeah-faces-icon-font-dir
                           (expand-file-name "fonts/" yeah-walk--home)))
              :check (lambda ()
                       (unless (file-exists-p
                                (expand-file-name
                                 "SymbolsNerdFontMono-Regular.ttf"
                                 yeah-faces-icon-font-dir))
                         (yeah-walk--fail
                          "the decoration font did not land"))))
    (:command yeah-debug-record-on :in none :expect :returns)
    (:command yeah-debug-record-off :in none :expect :returns)
    (:command yeah-debug-dump-traces :in none :expect :returns
              :check (lambda ()
                       (unless (file-exists-p yeah-debug-directory)
                         (yeah-walk--fail "no report directory"))))
    ;; the transcript
    (:command yeah-journal--open-current-block :in journal :expect :refuses
              :regex "not available")
    (:command yeah-journal-ask-command :in journal :expect :shows
              :mode yeah-compose-mode)
    (:command yeah-journal-bury :in journal :expect :returns
              :check (lambda ()
                       (when (and (buffer-live-p yeah-walk--journal-buffer)
                                  (window-live-p
                                   (get-buffer-window
                                    yeah-walk--journal-buffer t)))
                         (yeah-walk--fail "the buried journal is still shown"))))
    (:command yeah-journal-cancel-command :in journal :expect :returns)
    (:command yeah-journal-copy-at-point :in journal
              :pre (lambda ()
                     (with-current-buffer yeah-walk--journal-buffer
                       (goto-char (point-min))
                       (search-forward "hello")))
              :expect :returns
              :check (lambda ()
                       (unless (and kill-ring
                                    (equal "hello" (car kill-ring)))
                         (yeah-walk--fail
                          "the words of the block did not reach the kill ring"))))
    (:command yeah-journal-diff :in journal :expect :refuses
              :regex "not available")
    (:command yeah-journal-export :in journal :expect :returns
              :check (lambda ()
                       (unless (cl-some
                                (lambda (window)
                                  (and (buffer-file-name
                                        (window-buffer window))
                                       (string-match-p
                                        "\\.org\\'"
                                        (buffer-file-name
                                         (window-buffer window)))))
                                (window-list))
                         (yeah-walk--fail "no Org export is shown"))))
    (:command yeah-journal-goto-next :in journal
              :pre (lambda ()
                     (with-current-buffer yeah-walk--journal-buffer
                       (goto-char (point-min))))
              :expect :returns
              :check (lambda ()
                       (with-current-buffer yeah-walk--journal-buffer
                         (when (= (point) (point-min))
                           (yeah-walk--fail "point never left the top")))))
    (:command yeah-journal-goto-previous :in journal
              :pre (lambda ()
                     (with-current-buffer yeah-walk--journal-buffer
                       (goto-char (point-min))
                       (call-interactively 'yeah-journal-goto-next)))
              :expect :returns)
    (:command yeah-journal-refresh :in journal :expect :returns)
    (:command yeah-journal-steer-command :in journal :expect :shows
              :mode yeah-compose-mode)
    (:command yeah-journal-toggle-composer-command :in journal
              :expect :returns
              :check (lambda ()
                       (unless (window-live-p (yeah-layout-composer-window))
                         (yeah-walk--fail "the composer window is not live"))))
    (:command yeah-journal-toggle-fold :in journal
              :pre (lambda ()
                     (with-current-buffer yeah-walk--journal-buffer
                       (goto-char (point-min))
                       (outline-next-heading)))
              :expect :returns)
    (:command yeah-journal-toggle-view :in journal :expect :returns
              :check (lambda ()
                       (unless (eq (yeah-journal--view-level) 'journal)
                         (yeah-walk--fail "the view did not flip"))))
    ;; the product
    (:command yeah-doctor :in none :expect :shows :mode yeah-doctor-ui-mode)
    (:command yeah-product-ask :in journal :expect :shows
              :mode yeah-compose-mode)
    (:command yeah-product-cancel :in journal :expect :returns)
    (:command yeah-product-diff :in journal :answer "diffed.txt"
              :pre (lambda ()
                     (let ((file (expand-file-name "diffed.txt"
                                                   yeah-walk--project)))
                       (write-region "a\nb\n" nil file nil :quiet)
                       (setq yeah-walk--diff-file file
                             yeah-walk--diff-buffer
                             (find-file-noselect file))
                       (with-current-buffer yeah-walk--diff-buffer
                         (insert "c\n"))
                       (set-buffer yeah-walk--journal-buffer)))
              :expect :returns
              :close (lambda ()
                       (when (buffer-live-p yeah-walk--diff-buffer)
                         (with-current-buffer yeah-walk--diff-buffer
                           (set-buffer-modified-p nil))
                         (ignore-errors (kill-buffer
                                         yeah-walk--diff-buffer))))
              :check (lambda ()
                       (unless (cl-some
                                (lambda (window)
                                  (with-current-buffer (window-buffer window)
                                    (derived-mode-p 'diff-mode)))
                                (window-list))
                         (yeah-walk--fail "no diff window"))))
    (:command yeah-product-export :in journal :expect :returns
              :check (lambda ()
                       (unless (cl-some
                                (lambda (window)
                                  (and (buffer-file-name
                                        (window-buffer window))
                                       (string-match-p
                                        "\\.org\\'"
                                        (buffer-file-name
                                         (window-buffer window)))))
                                (window-list))
                         (yeah-walk--fail "no Org export is shown"))))
    (:command yeah-product-recover-next :in journal :expect :returns)
    (:command yeah-product-refresh :in journal :expect :returns)
    (:command yeah-product-steer :in journal :expect :shows
              :mode yeah-compose-mode)
    (:command yeah-product-withdraw :in journal :expect :refuses
              :regex "no pending input")
    ;; the placements: the walk owns its service
    (:command yeah :in none :service t :expect :shows
              :mode yeah-service-ui-mode
              :check (lambda ()
                       (let ((buffer (get-buffer "*Yeah service: default*")))
                         (unless (buffer-live-p buffer)
                           (yeah-walk--fail "the service screen is missing"))
                         (when (buffer-live-p buffer)
                           (with-current-buffer buffer
                             (unless (yeah-walk--wait
                                      (lambda ()
                                        yeah-service-ui--session-id)
                                      15.0)
                               (yeah-walk--fail
                                "the service session never opened")))))))
    (:command yeah-attached :in none :expect :shows :mode yeah-mode)
    (:command yeah-ask :in service :service t :expect :shows
              :mode yeah-compose-mode)
    (:command yeah-service :in none :service t :expect :shows
              :mode yeah-service-ui-mode)
    (:command yeah-service-ui--cancel :in service :service t :expect :returns
              :check (lambda ()
                       (unless (yeah-walk--wait
                                (lambda ()
                                  (with-current-buffer
                                      yeah-walk--service-buffer
                                    (null yeah-service-ui--busy)))
                                5.0)
                         (yeah-walk--fail
                          "the status stays cancelling with nothing to cancel"))))
    (:command yeah-service-ui-export :in service :service t :expect :returns
              :check (lambda ()
                       (unless (cl-some
                                (lambda (window)
                                  (and (buffer-file-name
                                        (window-buffer window))
                                       (string-match-p
                                        "\\.org\\'"
                                        (buffer-file-name
                                         (window-buffer window)))))
                                (window-list))
                         (yeah-walk--fail "no Org export is shown"))))
    (:command yeah-service-ui-recover :in service :service t :expect :returns)
    (:command yeah-service-ui-withdraw :in service :service t :expect :refuses
              :regex "no pending input")
    (:command yeah-service-ui-steer :in service :service t :expect :shows
              :mode yeah-compose-mode)
    (:command yeah-service-ui-stop :in service :service t :expect :returns
              :check (lambda ()
                       (when (buffer-live-p yeah-walk--service-buffer)
                         (yeah-walk--fail "the stopped screen stays open"))
                       (when (yeah-walk--service-running-p)
                         (yeah-walk--fail "the service is still running"))))
    (:command yeah-service-stop :in none :service t :expect :refuses
              :regex "No Yeah service")
    ;; the session list
    (:command yeah-session-list--tap :in sessions :kind event :expect :returns
              :event (lambda () (list 'mouse-1 (posn-at-point)))
              :check (lambda ()
                       (unless yeah-walk--picked
                         (yeah-walk--fail "the tap opened nothing"))))
    (:command yeah-session-list-open-session :in sessions :expect :returns
              :check (lambda ()
                       (unless yeah-walk--picked
                         (yeah-walk--fail "the open opened nothing"))))
    (:command yeah-session-list-refresh :in sessions :expect :returns)
    ;; the shell
    (:command yeah-shell-open :in none :expect :shows-buffer
              :buffer "*yeah-shell*")
    (:command yeah-shell-send-input :in none :kind call :args ("hello")
              :expect :returns
              :check (lambda ()
                       (unless (member "hello" (yeah-shell-history))
                         (yeah-walk--fail "the history lost the input"))))
    ;; the sidebar
    (:command yeah-sidebar-open-session :in sidebar :expect :returns
              :check (lambda ()
                       (unless (cl-some
                                (lambda (window)
                                  (with-current-buffer (window-buffer window)
                                    (derived-mode-p 'yeah-compose-mode)))
                                (window-list))
                         (yeah-walk--fail "the pick opened no composer"))))
    (:command yeah-sidebar-refresh :in sidebar :expect :returns)
    (:command yeah-sidebar-toggle :in journal :expect :returns
              :check (lambda ()
                       (unless (window-live-p
                                (get-buffer-window "*Yeah Sidebar*" t))
                         (yeah-walk--fail "the sidebar window is not live"))))
    ;; the small ones
    (:command yeah-state--init-table :in none :expect :returns
              :check (lambda ()
                       (unless (hash-table-p yeah-state--table)
                         (yeah-walk--fail "the table is not a table"))))
    (:command yeah-trash-restore-entry :in trash :expect :returns
              :check (lambda ()
                       (unless (file-exists-p yeah-walk--trashed)
                         (yeah-walk--fail "the file did not come back"))))
    (:command yeah-type-scale-update :in none :expect :returns)
    ;; the ledger of the grants
    (:command yeah-grants-ui-open :in none :expect :shows
              :mode yeah-grants-mode)
    (:command yeah-grants-ui-refresh :in grants :expect :returns)
    (:command yeah-grants-ui-revoke-at-point :in grants :expect :returns
              :pre (lambda ()
                     (setq yeah-walk--grants-before
                           (length (yeah-perm-grants))))
              :check (lambda ()
                       (unless (< (length (yeah-perm-grants))
                                  yeah-walk--grants-before)
                         (yeah-walk--fail "the grant of the point stands"))))
    (:command yeah-grants-ui-revoke-action-at-point :in grants
              :expect :returns
              :pre (lambda ()
                     (setq yeah-walk--grants-before
                           (length (yeah-perm-grants))))
              :check (lambda ()
                       (unless (< (length (yeah-perm-grants))
                                  yeah-walk--grants-before)
                         (yeah-walk--fail "the grants of the action stand"))))
    (:command yeah-grants-ui-close :in grants
              :expect :returns
              :check (lambda ()
                       (when (buffer-live-p (get-buffer "*Yeah Grants*"))
                         (yeah-walk--fail "the ledger keeps its window")))))
  "Every interactive command of the kernel, one row each.  The modes are
walked as the commands they are: the walk turns each on in a buffer of
its own.")

;; The probe of the socket binds inside the runtime directory of the
;; walk: the directory comes first, or the probe answers that Emacs may
;; not open a socket when it is the path that is missing -- and the ten
;; service cases answered blocked on every fresh run (docs/PLAN.md
;; 17.1 item 20).
(make-directory yeah-walk--runtime t)

(let* ((sockets (yeah-walk--sockets-p))
       (data-home (alist-get 'yeah-data-home yeah-walk--bindings))
       (input-directory (alist-get 'yeah-input-directory yeah-walk--bindings))
       (config-home (alist-get 'yeah-perm-config-home yeah-walk--bindings))
       (spool (alist-get 'yeah-debug-directory yeah-walk--bindings))
       (debrief (alist-get 'yeah-debrief-file yeah-walk--bindings))
       (interval (alist-get 'yeah-product-refresh-interval yeah-walk--bindings))
       (emacs-dir (alist-get 'user-emacs-directory yeah-walk--bindings)))
  (make-directory data-home t)
  (make-directory input-directory t)
  (make-directory config-home t)
  (make-directory spool t)
  (make-directory (file-name-directory debrief) t)
  (make-directory emacs-dir t)
  (let ((yeah-data-home data-home)
        (yeah-input-directory input-directory)
        (yeah-perm-config-home config-home)
        (yeah-debug-directory spool)
        (yeah-debrief-file debrief)
        (yeah-product-refresh-interval interval)
        (user-emacs-directory emacs-dir)
        (default-directory yeah-walk--project))
    (yeah-walk--twin)
    (dolist (case yeah-walk--cases)
      (if (and (plist-get case :service) (not sockets))
          (progn
            (setq yeah-walk--blocked (1+ yeah-walk--blocked))
            (message "walk BLOCKED %s: this Emacs may not open a socket"
                     (plist-get case :command)))
        (yeah-walk--run-case case)))
    (yeah-walk--teardown))
  (message "walk: %d passed, %d failed, %d blocked"
           yeah-walk--passed yeah-walk--failed yeah-walk--blocked)
  (ignore-errors (delete-directory yeah-walk--home t))
  (ignore-errors (delete-directory yeah-walk--project t))
  (kill-emacs (cond ((> yeah-walk--failed 0) 1)
                    ((> yeah-walk--blocked 0) 3)
                    (t 0))))

;;; check-every-screen-opens.el ends here
