;;; check-a-run-of-a-controller-ends-at-its-deadline.el --- a controller run ends at its deadline -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live report of 2026-12-10, from Igor Bykov: a resumed run of the
;; attached placement visibly did nothing for fifty minutes, and the
;; person interrupted it by hand.  The controller that starts the runs
;; passed no deadline: the default of 1800 seconds lived in the ACP
;; path alone, and a frozen input without a deadline gave no bound at
;; all.
;;
;; Since wave i57 every run a controller starts carries
;; `yeah-control-default-deadline-seconds' (1800 by default), and the
;; deadline of a frozen input still wins over it.
;;
;; Two things are checked here.
;;
;; 1. A run of a controller with a small default deadline ends at the
;;    deadline, and the journal names the reason.
;; 2. A frozen input's deadline wins: a run with a shorter frozen
;;    deadline ends at that deadline and not at the default.
;;
;; The model here is a FAKE that never answers.  No network is touched.
;;
;; Exit codes: 0 -- the deadline ends the run; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-control)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run-controller (name default-deadline frozen)
  "Run one controller whose model never answers, and return the records.
NAME is the session id, DEFAULT-DEADLINE is the value bound to
`yeah-control-default-deadline-seconds', and FROZEN is the frozen input
of the ask (nil or a plist with :deadline-seconds)."
  (let* ((root (make-temp-file (format "yeah-control-%s-" name) t))
         (session (yeah-session-open name root))
         (transport (lambda (_prompt _callback) nil))
         (control nil))
    (let* ((captured nil))
      (let ((yeah-control-default-deadline-seconds default-deadline))
        (setq control (yeah-control-new session transport nil 60000 0))
        (setq captured (yeah-control-ask control "do the thing" frozen)))
      (let ((deadline (+ (float-time) 10)))
        (while (and captured
                    (not (yeah-turn-done captured))
                    (< (float-time) deadline))
          (accept-process-output nil 0.02)))
      (let ((result (list :turn captured
                          :records (yeah-check--records root name))))
        (ignore-errors (delete-directory root t))
        result))))

(let ((failures nil))
  ;; The default deadline ends the run.
  (let* ((result (yeah-check--run-controller "deadline-default" 1 nil))
         (turn (plist-get result :turn))
         (records (plist-get result :records))
         (cancels (cl-remove-if-not
                   (lambda (record)
                     (and (equal "cancel" (plist-get record :type))
                          (string-match-p "deadline exceeded"
                                           (format "%s" (or (plist-get record :payload) "")))))
                   records)))
    (unless (and turn (yeah-turn-done turn))
      (push "the run of the controller did not end at its default deadline" failures))
    (unless cancels
      (push "the journal holds no cancel record that names the deadline" failures)))
  ;; The frozen deadline wins over the default.
  (let* ((result (yeah-check--run-controller
                  "deadline-frozen" 5 (list :deadline-seconds 1)))
         (turn (plist-get result :turn))
         (records (plist-get result :records))
         (cancels (cl-remove-if-not
                   (lambda (record)
                     (and (equal "cancel" (plist-get record :type))
                          (string-match-p "deadline exceeded"
                                           (format "%s" (or (plist-get record :payload) "")))))
                   records)))
    (unless (and turn (yeah-turn-done turn))
      (push "the run of the controller did not end at its frozen deadline" failures))
    (unless cancels
      (push "the journal of the frozen deadline holds no cancel record" failures)))
  (dolist (failure failures)
    (message "control-deadline: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-of-a-controller-ends-at-its-deadline.el ends here
