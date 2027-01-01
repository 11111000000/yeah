;;; check-the-session-index-tolerates-a-torn-file.el --- -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The verifier of the claim `the-session-index-tolerates-a-torn-file':
;; a session file whose last record was written half-way -- the phone
;; died mid-write -- cannot take the session or the whole index down.
;; The index lists the session with its readable records and skips the
;; torn line; the strict reader of yesterday crashed on it.
;;
;; Exit codes: 0 -- the torn file is tolerated; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-sessions)

(defvar check-torn--failures nil)

(let* ((root (make-temp-file "yeah-torn-" t))
       (sessions (expand-file-name "sessions" root))
       (good (expand-file-name "session-good.jsonl" sessions))
       (torn (expand-file-name "session-torn.jsonl" sessions))
       (coding-system-for-write 'utf-8-unix))
  (make-directory sessions t)
  (with-temp-file good
    (insert (json-serialize (list :type "header" :id 0 :session_id "session-good" :cwd "/tmp")) "\n")
    (insert (json-serialize (list :type "user-message" :id 1 :payload "привет")) "\n"))
  (with-temp-file torn
    (insert (json-serialize (list :type "header" :id 0 :session_id "session-torn" :cwd "/tmp")) "\n")
    (insert (json-serialize (list :type "user-message" :id 1 :payload "начало")) "\n")
    ;; a record the phone died in the middle of writing
    (insert "{\"type\":\"tool-call\", \"id\":2, \"arg"))
  (let ((records (condition-case nil
                     (yeah-sessions--records-of torn)
                   (error nil))))
    (unless (and (listp records) (= (length records) 2))
      (push (format "the torn file did not yield its readable records: %S"
                    records)
            check-torn--failures))
    (let ((entries (condition-case nil
                       (yeah-sessions-index root)
                     (error nil))))
      (unless (and (listp entries) (= (length entries) 2))
        (push (format "the index did not survive the torn file: %S" entries)
              check-torn--failures))
      (let ((torn-entry (cl-find "session-torn" entries
                                 :test 'equal :key (lambda (e) (plist-get e :id)))))
        (unless (and torn-entry (= (plist-get torn-entry :records) 2))
          (push "the torn session lost its readable records"
                check-torn--failures)))))
  (if check-torn--failures
      (progn
        (dolist (failure check-torn--failures)
          (message "torn-file FAIL: %s" failure))
        (kill-emacs 1))
    (message "torn-file: the index tolerates a torn session file")
    (kill-emacs 0)))

;;; check-the-session-index-tolerates-a-torn-file.el ends here
