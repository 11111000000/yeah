;;; check-an-editor-approval-does-not-block-the-editor.el --- the approval view opens while the run waits -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The default prompter of the service placement must never block the
;; editor: the approval view opens while the run waits, the person answers
;; in it, and the answer travels over the wire so the tool runs.  The
;; blocking predecessor of this path (the busy wait of
;; `yeah-approval-answer' inside the timer body) froze the editor for the
;; whole deadline and hid the view; the walk of 2026-12-18 spent ten
;; minutes in that freeze twice.  This check drives the real wire -- a
;; service whose fake model asks for one write -- through the editor's
;; own request handler with the default prompter, and fails if the view
;; is not open and answerable while the prompt is still running.

;;; Code:

(require 'cl-lib)
(require 'yeah-service)
(require 'yeah-client)
(require 'yeah-journal)
(require 'yeah-service-ui)

(defun yeah-check--transport-source (target)
  "Return the source of the fake transport: it asks for one write to TARGET."
  (format "(defun yeah-check--transport (prompt callback)
      (funcall callback
               (list 'tool-call
                     (list (list :name \"write\")
                           (list %S \"content\")
                           (lambda (value) (funcall callback \"done\"))))))"
          target))

(defun yeah-check--await (probe &optional timeout)
  "Wait until (funcall PROBE) is non-nil, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 8))))
    (while (and (not (funcall probe)) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall probe)))

(let* ((failures nil)
       (data-home (make-temp-file "yeah-ui-live" t))
       (name (format "ui-live-%d" (random 1000000)))
       (buffer nil)
       (journal nil)
       (client nil)
       (initialized nil)
       (session-id nil)
       (answered nil)
       (view-open nil)
       (asked-at nil))
  (unwind-protect
      (progn
        (yeah-service-start
         name
         (yeah-check--transport-source
          (expand-file-name "written.txt" data-home))
         data-home "#'yeah-check--transport" t nil)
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
          (setq journal (yeah-journal-open nil nil "*Yeah service: ui-live*"))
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
          (setq asked-at (float-time))
          (yeah-client-request
           client "session/prompt"
           (list :sessionId session-id
                 :prompt (vector (list :type "text" :text "write it")))
           (lambda (result error)
             (setq answered (or error (plist-get result :stopReason)))))
          ;; THE assertion: the view is open while the prompt still runs.
          ;; A prompter that blocks the editor never reaches this probe:
          ;; the check dies on the limit instead, and unknown is not pass.
          ;; THE assertion, and it is strict about time: the view must
          ;; be open and undecided within five seconds of the prompt.  A
          ;; prompter that blocks the asking path delays the view past
          ;; this line, and the check answers red -- the freeze of the
          ;; walk of 2026-12-18 hid the view for the whole deadline.
          (setq view-open
                (yeah-check--await
                 (lambda ()
                   (and (get-buffer "*Yeah Approval*")
                        (< (- (float-time) asked-at) 5.0)
                        (with-current-buffer "*Yeah Approval*"
                          (null yeah-approval--decided))))
                 5))
          (unless view-open
            (push "the approval view did not open while the prompt was running"
                  failures)))
        (when view-open
          ;; the person answers in the view; the stateless fake model
          ;; asks again every round, so the person keeps answering while
          ;; the run is live -- the way a person works with a real one
          (let ((rounds 0))
            (while (and (< rounds 5)
                        (yeah-check--await
                         (lambda ()
                           (and (get-buffer "*Yeah Approval*")
                                (with-current-buffer "*Yeah Approval*"
                                  (null yeah-approval--decided))))
                         2))
              (with-current-buffer "*Yeah Approval*"
                (yeah-approval-allow-once))
              (setq rounds (1+ rounds))))
          (unless (and (file-exists-p
                        (expand-file-name "written.txt" data-home))
                       (with-current-buffer buffer
                         (seq-find (lambda (record)
                                     (equal (plist-get record :type)
                                            "permission-decision"))
                                   yeah-service-ui--records)))
            (push "the answer did not reach the wire as a decision" failures))))
    (when client (ignore-errors (yeah-client-close client)))
    (ignore-errors (yeah-service-stop name))
    (when (buffer-live-p buffer) (kill-buffer buffer))
    (let ((approval (get-buffer "*Yeah Approval*")))
      (when (buffer-live-p approval) (kill-buffer approval)))
    (ignore-errors (delete-directory data-home t)))
  (when failures
    (princ (format "check-an-editor-approval-does-not-block-the-editor: %s\n"
                   (string-join (nreverse failures) "; ")))
    (kill-emacs 1))
  (kill-emacs 0))

;;; check-an-editor-approval-does-not-block-the-editor.el ends here
