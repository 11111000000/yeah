;;; check-the-service-names-its-death.el --- the exit names the death -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; Every service-exit record of 2026-12-09 carried one reason, "the
;; process of the service is ending": the merge that killed a live
;; turn at 17:08 and the transports that closed cleanly read the same,
;; and nobody could tell a redeploy from a quiet end.  The serve loops
;; announce their own end before the process exits, so a kill hook
;; that still has the word to say is a kill.
;;
;; Checked here:
;;
;; 1. The kill hook writes "killed: a signal stopped the service while
;;    a client was connected".
;; 2. The clean announce writes "clean: the service ended by itself".
;; 3. The two words differ: a reader tells the deaths apart.
;;
;; Exit codes: 0 -- the deaths are distinguishable; 1 -- they are not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-acp)

(defun yeah-check--journal-exits (session)
  "Return the service-exit records of SESSION's journal."
  (with-temp-buffer
    (insert-file-contents (plist-get session :path))
    (let ((lines (split-string (buffer-string) "\n" t))
          (exits nil))
      (dolist (line lines)
        (let ((record (yeah-session--parse-line line)))
          (when (and record (equal (plist-get record :type) "service-exit"))
            (push record exits))))
      (nreverse exits))))

(let ((failures nil))
  ;; The kill path names the kill.
  (let* ((root (make-temp-file "yeah-death-" t))
         (session (yeah-session-open "session-2-namethedeath" root)))
    (unwind-protect
        (let ((yeah-data-home root))
          (puthash "conn-1" (list :session session) yeah-acp--sessions)
          (yeah-acp--announce-killed-exit)
          (let ((exits (yeah-check--journal-exits session)))
            (unless (= (length exits) 1)
              (push (format "the kill wrote %d exits, not one" (length exits))
                    failures))
            (unless (equal (plist-get (car exits) :reason)
                           yeah-acp--killed-reason)
              (push (format "the kill wrote %S, not the killed word"
                            (plist-get (car exits) :reason))
                    failures))
            (unless (string-prefix-p "killed:" (or (plist-get (car exits) :reason) ""))
              (push "the reason of a kill does not begin with killed:"
                    failures))))
      (yeah-acp--reset-for-test)
      (delete-directory root t)))
  ;; The clean path names the clean end.
  (let* ((root (make-temp-file "yeah-clean-" t))
         (session (yeah-session-open "session-2-cleanend" root)))
    (unwind-protect
        (let ((yeah-data-home root))
          (puthash "conn-2" (list :session session) yeah-acp--sessions)
          (yeah-acp--announce-exit yeah-acp--clean-reason)
          (let ((exits (yeah-check--journal-exits session)))
            (unless (= (length exits) 1)
              (push (format "the clean end wrote %d exits, not one" (length exits))
                    failures))
            (unless (equal (plist-get (car exits) :reason)
                           yeah-acp--clean-reason)
              (push (format "the clean end wrote %S, not the clean word"
                            (plist-get (car exits) :reason))
                    failures))))
      (yeah-acp--reset-for-test)
      (delete-directory root t)))
  ;; The two words differ.
  (when (equal yeah-acp--killed-reason yeah-acp--clean-reason)
    (push "the killed word and the clean word are the same word"
          failures))
  (dolist (failure failures)
    (message "service-death-names: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-service-names-its-death.el ends here
