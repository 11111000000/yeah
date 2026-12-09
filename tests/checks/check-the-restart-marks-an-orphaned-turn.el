;;; check-the-restart-marks-an-orphaned-turn.el --- the sweep names the dead turn -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The restart of 2026-12-09 17:24 adopted session-59 sixteen minutes
;; after the merge had killed its service, and the journal reader saw
;; a session whose last record was a service-exit -- the kill left no
;; mark on the turn it interrupted, and nothing told the next reader
;; that turn 2 died mid-flight.  The sweep of the next start names the
;; dead turn.
;;
;; Checked here:
;;
;; 1. A journal that ends with a service-exit over an unclosed
;;    turn-start is marked: the last record is a turn-orphaned that
;;    names the turn_id.
;; 2. A journal whose turn ended properly before the exit is left
;;    alone.
;; 3. A stub of header and exit holds no turn, and stays unmarked.
;;
;; Exit codes: 0 -- the sweep names the dead turn and only it; 1 --
;; it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)

(defun yeah-check--orphan-write (path content)
  "Write CONTENT to PATH and make it look older than the sweep age."
  (let ((coding-system-for-write 'utf-8))
    (with-temp-file path (insert content)))
  (set-file-times path (- (float-time) (+ yeah-session-orphan-age 60))))

(defun yeah-check--orphan-last-record (file)
  "Return the last parsed record of FILE."
  (with-temp-buffer
    (insert-file-contents file)
    (goto-char (point-max))
    (forward-line -1)
    (json-parse-string
     (buffer-substring-no-properties (line-beginning-position) (line-end-position))
     :object-type 'plist)))

(defun yeah-check--orphan-journal (root id body)
  "Write a journal of ID with BODY lines into ROOT's sessions dir."
  (let* ((file (expand-file-name (concat id ".jsonl")
                                 (expand-file-name "sessions" root)))
         (now (format-time-string "%Y-%m-%dT%H:%M:%S%z")))
    (make-directory (file-name-directory file) t)
    (yeah-check--orphan-write
     file
     (concat "{\"type\":\"header\",\"schema_version\":1,\"id\":0,\"timestamp\":\"" now
             "\",\"session_id\":\"" id "\",\"journal_path\":\"" file "\",\"cwd\":\"/tmp\"}\n"
             body))
    file))

(let* ((root (make-temp-file "yeah-orphan-turn-" t))
       (now (format-time-string "%Y-%m-%dT%H:%M:%S%z"))
       (dead (yeah-check--orphan-journal
              root "session-2-deadturn"
              (concat "{\"type\":\"turn-start\",\"schema_version\":1,\"id\":1,\"timestamp\":\"" now "\",\"turn_id\":\"s1-turn-2\",\"prompt\":\"the killed analysis\"}\n"
                      "{\"type\":\"usage\",\"schema_version\":1,\"id\":2,\"timestamp\":\"" now "\",\"input\":11381,\"output\":6873}\n"
                      "{\"type\":\"service-exit\",\"schema_version\":1,\"id\":3,\"timestamp\":\"" now "\",\"reason\":\"killed: a signal stopped the service while a client was connected\"}\n")))
       (closed (yeah-check--orphan-journal
                root "session-2-closedturn"
                (concat "{\"type\":\"turn-start\",\"schema_version\":1,\"id\":1,\"timestamp\":\"" now "\",\"turn_id\":\"s2-turn-1\",\"prompt\":\"the finished work\"}\n"
                        "{\"type\":\"turn-end\",\"schema_version\":1,\"id\":2,\"timestamp\":\"" now "\",\"turn_id\":\"s2-turn-1\",\"state\":\"completed\"}\n"
                        "{\"type\":\"service-exit\",\"schema_version\":1,\"id\":3,\"timestamp\":\"" now "\",\"reason\":\"clean: the service ended by itself\"}\n")))
       (stub (yeah-check--orphan-journal
              root "session-2-stub"
              "{\"type\":\"service-exit\",\"schema_version\":1,\"id\":1,\"timestamp\":\"1\",\"reason\":\"clean: the service ended by itself\"}\n"))
       (marked (yeah-session-sweep-orphaned root))
       (failures nil))
  (unless (member dead marked)
    (push "the sweep did not mark the journal of the dead turn" failures))
  (when (member closed marked)
    (push "the sweep marked a journal whose turn ended properly" failures))
  (when (member stub marked)
    (push "the sweep marked a stub that holds no turn" failures))
  (let ((last (yeah-check--orphan-last-record dead)))
    (unless (equal (plist-get last :type) "turn-orphaned")
      (push (format "the last record of the dead journal is %S, not turn-orphaned"
                    (plist-get last :type))
            failures))
    (unless (equal (plist-get last :turn_id) "s1-turn-2")
      (push (format "the turn-orphaned names %S, not the killed turn"
                    (plist-get last :turn_id))
            failures))
    (unless (equal (plist-get last :last-type) "service-exit")
      (push (format "the turn-orphaned names last-type %S, not service-exit"
                    (plist-get last :last-type))
            failures)))
  (dolist (failure failures)
    (message "orphan-turn-sweep: %s" failure))
  (delete-directory root t)
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-restart-marks-an-orphaned-turn.el ends here
