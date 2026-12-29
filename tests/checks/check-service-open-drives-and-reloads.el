;;; check-service-open-drives-and-reloads.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave F of 2026-12-30: the product opens the service placement without
;; prompting.  `yeah-service-open' starts a clean child Emacs, connects a
;; client, starts (or loads) a session, and returns the journal buffer.
;; This check drives the whole road with a FAKE transport -- no network,
;; no key: open the service, send a prompt, read the answer in the
;; journal, stop it, open again with :session-id (session/load) and read
;; the replayed answer.  The control (always session/new) makes the
;; reload name a fresh session and lose the replay.
;;
;; Exit codes: 0 -- the service opens, answers and reloads; 1 -- not.

;;; Code:

(require 'cl-lib)
(require 'yeah-service)
(require 'yeah-service-ui)

(defun yeah-check--await (predicate &optional timeout)
  "Pump the event loop until PREDICATE holds, at most TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 10))))
    (while (and (not (funcall predicate)) (< (float-time) deadline))
      ;; `sit-for' pumps process output AND runs the coalescing timers of
      ;; the journal (accept-process-output alone leaves the 0.05 s
      ;; update timer unrun).
      (sit-for 0.05))
    (funcall predicate)))

(defun yeah-check--service-emacs ()
  "Bind the program of the service to the Emacs of this process."
  (setq yeah-service-emacs
        (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS"))
                 (getenv "EMACS"))
            (executable-find "emacs")
            (and (file-executable-p "/proc/self/exe") "/proc/self/exe"))))

(let* ((failures nil)
       (yeah-check--service-emacs)
       (root (make-temp-file "yeah-open-root" t))
       (data-home (make-temp-file "yeah-open-data" t))
       (init-file (make-temp-file "yeah-open-init" nil ".el"))
       (name (format "check-open-%d" (random 1000000)))
       (session-id nil)
       (buffer nil))
  (write-region
   (concat "(defun yeah-check-open--transport (prompt callback)\n"
           "  (funcall callback\n"
           "           (list 'tool-call\n"
           "                 (list (list :name \"finish\")\n"
           "                       (list \"done\")\n"
           "                       (lambda (_value) nil)))\n"
           "           (list :yeah-streamed-text\n"
           "                 \"The service placement answered this prompt.\")))\n"
           "(setq yeah-acp-default-transport #'yeah-check-open--transport)\n")
   nil init-file)
  (unwind-protect
      (progn
        ;; 1. open the service without prompting; a new session runs
        (setq buffer
              (yeah-service-open
               :name name :root root :rules nil
               :init-file init-file :data-home data-home))
        (unless (buffer-live-p buffer)
          (push "the service buffer did not open" failures))
        (when (buffer-live-p buffer)
          (unless (yeah-check--await
                   (lambda ()
                     (with-current-buffer buffer
                       (and (bound-and-true-p yeah-service-ui--session-id) t))))
            (push "the service named no session" failures))
          (with-current-buffer buffer
            (setq session-id yeah-service-ui--session-id)
            (yeah-service-ui--send-prompt "hello" nil))
          (unless (yeah-check--await
                   (lambda ()
                     (and (with-current-buffer buffer
                            (not yeah-service-ui--busy))
                          (string-match-p
                           "The service placement answered"
                           (with-current-buffer buffer (buffer-string))))))
            (push (format "the answer did not reach the service journal (busy=%S records=%S buf=%S)"
                          (with-current-buffer buffer yeah-service-ui--busy)
                          (mapcar (lambda (r) (plist-get r :type))
                                  (with-current-buffer buffer
                                    (last yeah-service-ui--records 4)))
                          (with-current-buffer buffer
                            (substring (buffer-string)
                                       (max 0 (- (length (buffer-string)) 160)))))
                  failures)))
        ;; 2. reload the same session through session/load and read the replay
        (when (buffer-live-p buffer)
          (kill-buffer buffer))
        (setq buffer
              (yeah-service-open
               :name name :root root :rules nil
               :init-file init-file :data-home data-home
               :session-id session-id))
        (when (buffer-live-p buffer)
          (unless (yeah-check--await
                   (lambda ()
                     (with-current-buffer buffer
                       (equal session-id
                              (bound-and-true-p yeah-service-ui--session-id)))))
            (push "session/load did not keep the session id" failures))
          (unless (yeah-check--await
                   (lambda ()
                     (string-match-p
                      "The service placement answered"
                      (with-current-buffer buffer (buffer-string)))))
            (push "session/load did not replay the first session's message" failures))))
    (ignore-errors (yeah-service-stop name))
    (when (buffer-live-p buffer) (kill-buffer buffer))
    (ignore-errors (delete-directory root t))
    (ignore-errors (delete-directory data-home t))
    (ignore-errors (delete-file init-file)))
  (dolist (failure failures)
    (message "service-open: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-service-open-drives-and-reloads.el ends here
