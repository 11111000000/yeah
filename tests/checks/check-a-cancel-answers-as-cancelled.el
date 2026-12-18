;;; check-a-cancel-answers-as-cancelled.el --- a cancel is a state, not a wish -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The person presses `c'; the editor must not declare the run dead
;; before the service confirms.  The walk of 2026-12-18 pressed cancel
;; on a live run, the status line answered idle at once, and the run
;; kept working to its end -- the UI lied about a cancel that never
;; landed.  This check drives the editor's own prompt and cancel path
;; over the real wire against a service whose fake model answers only
;; after thirty seconds, and proves: right after the cancel the status
;; is `cancelling' and the person's wish is on the record; the service
;; confirms with the stop reason `cancelled'; the completion leaves the
;; status idle and the journal of the service carries the cancel event.

;;; Code:

(require 'cl-lib)
(require 'yeah-service)
(require 'yeah-client)
(require 'yeah-journal)
(require 'yeah-service-ui)
(load (expand-file-name "tests/support/yeah-journal-files.el") nil t)

(defun yeah-check--slow-transport-source ()
  "Return the source of the fake transport: it answers in thirty seconds."
  "(defun yeah-check--slow (prompt callback)
      (run-at-time 30.0 nil (lambda () (funcall callback \"done\"))))")

(defun yeah-check--await (probe &optional timeout)
  "Wait until (funcall PROBE) is non-nil, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 10))))
    (while (and (not (funcall probe)) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall probe)))

(let* ((failures nil)
       (data-home (make-temp-file "yeah-cancel" t))
       (name (format "cancel-%d" (random 1000000)))
       (buffer nil)
       (journal nil)
       (client nil)
       (initialized nil)
       (session-id nil)
       (stop-reason nil))
  (unwind-protect
      (progn
        (yeah-service-start
         name
         (yeah-check--slow-transport-source)
         data-home "#'yeah-check--slow" t nil)
        (setq client
              (yeah-client-connect
               (yeah-service-socket-path name)
               :on-request
               (lambda (method params respond)
                 (yeah-service-ui--handle-request buffer method params
                                                  respond))))
        (yeah-client-request client "initialize"
                             (list :protocolVersion 1)
                             (lambda (_result error)
                               (unless error (setq initialized t))))
        (unless (yeah-check--await (lambda () initialized))
          (push "the service did not answer initialize" failures))
        (when initialized
          (yeah-client-request client "session/new"
                               (list :cwd data-home :mcpServers nil)
                               (lambda (result _error)
                                 (setq session-id
                                       (plist-get result :sessionId))))
          (unless (yeah-check--await (lambda () session-id))
            (push "the service did not open the session" failures)))
        (when session-id
          (setq journal (yeah-journal-open nil nil "*Yeah service: cancel*"))
          (setf (yeah-journal-driver journal)
                (yeah-service-ui--driver journal))
          (setq buffer (yeah-journal-buffer journal))
          (with-current-buffer buffer
            (yeah-service-ui-mode)
            (setq yeah-journal--current journal
                  yeah-service-ui--client client
                  yeah-service-ui--session-id session-id
                  yeah-service-ui--busy nil
                  yeah-service-ui--records nil
                  yeah-service-ui--event-id 0))
          (with-current-buffer buffer
            (yeah-service-ui--send-prompt
             "work slowly"
             (lambda (result _error)
               (setq stop-reason (plist-get result :stopReason)))))
          ;; the run is live
          (unless (yeah-check--await
                   (lambda ()
                     (with-current-buffer buffer
                       (and yeah-service-ui--busy
                            (not (eq yeah-service-ui--busy :cancelling)))))
                   8)
            (push "the run did not start" failures))
          ;; the person cancels
          (with-current-buffer buffer
            (yeah-service-ui--cancel))
          ;; the status stays cancelling right after the wish: idle here
          ;; would lie about a run that may still be working
          (unless (with-current-buffer buffer
                    (eq yeah-service-ui--busy :cancelling))
            (push "the status left cancelling before the service confirmed"
                  failures))
          (unless (with-current-buffer buffer
                    (seq-find (lambda (record)
                                (equal (plist-get record :type)
                                       "cancel-requested"))
                              yeah-service-ui--records))
            (push "the cancel wish is not on the record" failures))
          ;; the service confirms: the completion arrives first, the
          ;; idle status is read only after it
          (unless (yeah-check--await (lambda () stop-reason) 10)
            (push "the service never confirmed the cancel" failures))
          (unless (equal stop-reason "cancelled")
            (push (format "the prompt did not end cancelled: %S" stop-reason)
                  failures))
          (unless (with-current-buffer buffer
                    (null yeah-service-ui--busy))
            (push "the status did not return to idle after the confirmation"
                  failures))
          (unless (with-current-buffer buffer
                    (seq-find (lambda (record)
                                (equal (plist-get record :type) "cancel"))
                              yeah-service-ui--records))
            (push "the completion carries no cancel record" failures))
          ;; the journal of the service carries the cancel event
          (let ((journal-text
                 (mapconcat
                  #'yeah-journal-files--read
                  (yeah-journal-files--files data-home)
                  "\n")))
            (unless (string-match-p "\"type\":\"cancel\"" journal-text)
              (push "the journal of the service holds no cancel event"
                    failures)))))
    (when client (ignore-errors (yeah-client-close client)))
    (ignore-errors (yeah-service-stop name))
    (when (buffer-live-p buffer) (kill-buffer buffer))
    (let ((approval (get-buffer "*Yeah Approval*")))
      (when (buffer-live-p approval) (kill-buffer approval)))
    (ignore-errors (delete-directory data-home t)))
  (when failures
    (princ (format "check-a-cancel-answers-as-cancelled: %s\n"
                   (string-join (nreverse failures) "; ")))
    (kill-emacs 1))
  (kill-emacs 0))

;;; check-a-cancel-answers-as-cancelled.el ends here
