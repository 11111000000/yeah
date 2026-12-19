;;; check-the-transcript-renders-chronologically-and-resumes.el --- the transcript reads in order and resumes -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live wire of the editor is driven on the same scenario road as the
;; placement checks: one safe probe is allowed by rule, the run finishes,
;; a second editor loads the same session and continues it.  The check
;; proves that the probe activity and the quiet permission reach the
;; rendered transcript before the verdict that follows them, that the
;; verdict appears once, and that replay plus a new prompt carries the
;; continuation.
;;
;; Exit codes: 0 -- the transcript reads in order and resumes; 1 -- it
;; does not.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'yeah-acp-vocabulary)
(require 'yeah-client)
(require 'yeah-journal)
(require 'yeah-placement)
(require 'yeah-service)
(require 'yeah-service-ui)

(load (expand-file-name "tests/support/yeah-acp-client.el") nil t)
(load (expand-file-name "tests/support/scenario.el") nil t)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--await (probe &optional timeout)
  "Wait until (funcall PROBE) is non-nil, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 20))))
    (while (and (not (funcall probe)) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall probe)))

(defun yeah-check--scenario-source (scenario)
  "Return the source of the scenario transport for this editor check.
The scenario of the placement checks asks for the probe and then ends
through `finish'.  The product guard of the wire rightly refuses a
finish without answer text, so this canary uses the same probe on the
same scenario road, then speaks the answer before it calls `finish'."
  (format
   "(progn (load %S nil t)
           (defvar yeah-check--round 0)
           (defun yeah-check--transport (_prompt callback)
             (setq yeah-check--round (1+ yeah-check--round))
             (cond
              ((= yeah-check--round 1)
               (funcall callback
                        (list 'tool-call
                              (list (list :name \"probe\")
                                    (list (yeah-scenario--path))
                                    (lambda (_value)
                                      (funcall callback
                                               \"the probe saw the target\"))))))
              ((= yeah-check--round 2)
               (funcall callback
                        \"The probe ran, and the transcript carried it.\"))
              ((= yeah-check--round 3)
               (funcall callback
                        (list 'tool-call
                              (list (list :name \"finish\")
                                    (list \"the probe is done\")
                                    (lambda (_value) nil)))))
              ((= yeah-check--round 4)
               (funcall callback \"The session continued successfully.\"))
              (t
               (funcall callback
                        (list 'tool-call
                              (list (list :name \"finish\")
                                    (list \"the session continued\")
                                    (lambda (_value) nil))))))))"
   (expand-file-name scenario)))

(defun yeah-check--editor (name)
  "Open an editor view for service NAME and return its BUFFER."
  (let* ((journal (yeah-journal-open nil nil (format "*Yeah check %s*" name)))
         (buffer (progn
                   (setf (yeah-journal-driver journal)
                         (yeah-service-ui--driver journal))
                   (yeah-journal-buffer journal))))
    (with-current-buffer buffer
      (yeah-service-ui-mode)
      (setq yeah-journal--current journal
            yeah-service-ui--session-id nil
            yeah-service-ui--busy nil
            yeah-service-ui--records nil
            yeah-service-ui--event-id 0))
    buffer))

;; `yeah-acp-client-connect' builds its own notification reader; for this
;; check the reader must render into the editor buffer, so the connection
;; above is replaced by one with the editor callbacks.
(defun yeah-check--connect-editor (name buffer)
  "Connect editor BUFFER to service NAME and return the client."
  (let ((client
         (yeah-client-connect
          (yeah-service-socket-path name)
          :on-notification
          (lambda (message)
            (when (equal (plist-get message :method) "session/update")
              (yeah-service-ui--render-update buffer message)))
          :on-request
          (lambda (method params respond)
            (yeah-service-ui--handle-request
             buffer method params respond)))))
    (with-current-buffer buffer
      (setq yeah-service-ui--client client))
    client))

(defun yeah-check--initialize (client)
  "Initialize CLIENT with the extended transcript vocabulary."
  (let ((done nil))
    (yeah-client-request
     client "initialize"
     (list :protocolVersion 1
           :clientCapabilities (yeah-acp-queue-events-capabilities))
     (lambda (_result _error) (setq done t)))
    (unless (yeah-check--await (lambda () done) 10)
      (push "the service did not answer initialize" yeah-check--failures))))

(defun yeah-check--open-session (client workspace)
  "Open a session on CLIENT in WORKSPACE and return its id."
  (let ((session-id nil))
    (yeah-client-request
     client "session/new"
     (list :cwd workspace :mcpServers nil)
     (lambda (result _error)
       (setq session-id (plist-get result :sessionId))))
    (unless (yeah-check--await (lambda () session-id) 10)
      (push "the service did not open the session" yeah-check--failures))
    session-id))

(defun yeah-check--set-auto (client session-id)
  "Put SESSION-ID on CLIENT into the auto permission profile."
  (let ((done nil))
    (yeah-client-request
     client "session/set_mode"
     (list :sessionId session-id :modeId "auto")
     (lambda (_result _error) (setq done t)))
    (unless (yeah-check--await (lambda () done) 10)
      (push "the session did not enter the auto profile"
            yeah-check--failures))))

(defun yeah-check--load-session (client workspace session-id)
  "Load SESSION-ID on CLIENT in WORKSPACE and return its id."
  (let ((loaded nil))
    (yeah-client-request
     client "session/load"
     (list :sessionId session-id :cwd workspace :mcpServers nil)
     (lambda (result _error)
       (setq loaded (plist-get result :sessionId))))
    (unless (yeah-check--await (lambda () loaded) 10)
      (push "the service did not load the session" yeah-check--failures))
    loaded))

(defun yeah-check--prompt (buffer prompt)
  "Send PROMPT from editor BUFFER and wait for its completion."
  (let ((answered nil))
    (with-current-buffer buffer
      (yeah-service-ui--send-prompt
       prompt (lambda (_result _error) (setq answered t))))
    (unless (yeah-check--await (lambda () answered) 20)
      (push (format "the prompt %S did not complete" prompt)
            yeah-check--failures))))

(defun yeah-check--records (buffer)
  "Return the canonical records of editor BUFFER."
  (with-current-buffer buffer yeah-service-ui--records))

(defun yeah-check--types (buffer)
  "Return the record types of editor BUFFER."
  (mapcar (lambda (record) (plist-get record :type))
          (yeah-check--records buffer)))

(defun yeah-check--assert-first-run (buffer)
  "Assert the chronology, quiet permission and verdict of BUFFER."
  (let* ((types (yeah-check--types buffer))
         (probe (cl-position-if
                 (lambda (record)
                   (and (equal "tool-request" (plist-get record :type))
                        (equal "probe" (plist-get record :tool))))
                 (yeah-check--records buffer)))
         (finish (cl-position-if
                  (lambda (record) (equal "finish" (plist-get record :type)))
                  (yeah-check--records buffer)))
         (permission
          (seq-find (lambda (record)
                      (and (equal "permission-auto" (plist-get record :type))
                           (equal "probe" (plist-get record :action))))
                    (yeah-check--records buffer)))
         (text (with-current-buffer buffer (buffer-string)))
         (probe-pos (string-match-p "probe" text))
         (finish-pos (string-match-p "end_turn" text)))
    (unless (member "tool-request" types)
      (push "the probe activity did not reach the editor" yeah-check--failures))
    (unless permission
      (push "the quiet permission for the probe did not reach the editor"
            yeah-check--failures))
    (unless (member "finish" types)
      (push "the finished run did not reach the editor" yeah-check--failures))
    (unless (= 1 (cl-count-if
                  (lambda (record)
                    (equal "finish" (plist-get record :type)))
                  (yeah-check--records buffer)))
      (push "the first verdict is not on the transcript exactly once"
            yeah-check--failures))
    (when (and finish probe (< finish probe))
      (push (format "the verdict preceded the probe: %S" types)
            yeah-check--failures))
    (when (and probe-pos finish-pos (< finish-pos probe-pos))
      (push (format "the rendered transcript reads out of order: probe at %S, end_turn at %S"
                    probe-pos finish-pos)
            yeah-check--failures))))

(let* ((project (make-temp-file "yeah-chronology" t))
       (data-home (make-temp-file "yeah-chronology-data" t))
       (target (expand-file-name "probe-target" project))
       (name (format "yeah-chronology-%d" (random 1000000)))
       (scenario (expand-file-name "tests/support/scenario.el"))
       (buffer-1 nil)
       (buffer-2 nil)
       (client-1 nil)
       (client-2 nil)
       (session-id nil))
  (unwind-protect
      (progn
        ;; The scenario lives inside the boundary of the run, and the
        ;; service inherits the path from this process.
        (setenv "YEAH_SCENARIO_PATH" target)
        (yeah-service-start
         name
         (yeah-check--scenario-source scenario)
         data-home
         "#'yeah-check--transport"
         t
         (yeah-placement-allow-rules '("probe")))
        ;; --- the first editor sees the run in order ---
        (let* ((editor (yeah-check--editor (format "%s-a" name))))
          (setq buffer-1 editor
                client-1 (yeah-check--connect-editor name buffer-1))
          (yeah-check--initialize client-1)
          (setq session-id (yeah-check--open-session client-1 data-home))
          (when session-id
            (with-current-buffer buffer-1
              (setq yeah-service-ui--session-id session-id))
            (yeah-check--set-auto client-1 session-id)
            (yeah-check--prompt buffer-1 "do the thing")
            (yeah-check--assert-first-run buffer-1)))
        ;; --- the second editor resumes the same session ---
        (let ((editor (yeah-check--editor (format "%s-b" name))))
          (setq buffer-2 editor
                client-2 (yeah-check--connect-editor name buffer-2))
          (yeah-check--initialize client-2)
          (setq session-id (yeah-check--load-session
                            client-2 data-home session-id))
          (when session-id
            (with-current-buffer buffer-2
              (setq yeah-service-ui--session-id session-id))
            (unless (yeah-check--await
                     (lambda ()
                       (and (member "user-message" (yeah-check--types buffer-2))
                            (member "tool-request" (yeah-check--types buffer-2))
                            (member "assistant-message"
                                    (yeah-check--types buffer-2))))
                     10)
              (push "the replay did not rebuild the conversation"
                    yeah-check--failures))
            (yeah-check--prompt buffer-2 "say the session continued")
            (let* ((text (with-current-buffer buffer-2 (buffer-string)))
                   (prompt-pos (string-match-p "say the session continued" text))
                   (finish-pos (string-match-p "end_turn" text)))
              (unless (member "finish" (yeah-check--types buffer-2))
                (push "the loaded session did not add the continuation verdict"
                      yeah-check--failures))
              (when (and prompt-pos finish-pos (< finish-pos prompt-pos))
                (push "the continuation prompt did not arrive before its verdict"
                      yeah-check--failures))))))
      ;; --- cleanup runs even when an assertion signals ---
      (when client-1 (ignore-errors (yeah-client-close client-1)))
      (when client-2 (ignore-errors (yeah-client-close client-2)))
      (ignore-errors (yeah-service-stop name))
      (dolist (buffer (list buffer-1 buffer-2))
        (when (buffer-live-p buffer)
          (kill-buffer buffer)))
      (ignore-errors (delete-directory project t))
      (ignore-errors (delete-directory data-home t)))
  (dolist (failure yeah-check--failures)
    (message "chronology-resume: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-transcript-renders-chronologically-and-resumes.el ends here
