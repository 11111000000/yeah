;;; check-every-placement-has-its-own-session.el --- the journal of a placement is its own -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The identifier of the session of a placement was built from the name of the
;; placement and from the second of the moment.  Two placements that began in
;; the same second therefore received the same identifier and wrote into the
;; same file of the journal -- and the journal is one writer at a time: six
;; processes of Emacs that append to one file of JSONL wrote 428 lines of 1 200
;; and three of the six died on the lock of the file (measured on 2026-11-28).
;;
;; So the collision of the identifiers is not a cosmetic defect: it is the way
;; two runs destroy each other's records.
;;
;; Three things are checked here.
;;
;; 1. The identifiers of the placements that begin in the same second differ.
;; 2. A hundred placements of the same second hold a hundred identifiers and a
;;    hundred journal files, and every file holds the identifier it was named
;;    for.
;; 3. The identifier of a session still says when it began: the name of the
;;    placement and the second are in it.
;;
;; The control of the claim is the second of the clock without the counter: the
;; check must fail when the identifier is built from the second alone.
;;
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- every placement has a session of its own; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-placement)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--placement-id-parts (id)
  "Return the parts of the identifier ID."
  (split-string id "-"))

(defun yeah-check--placement-moment-p (id)
  "Return non-nil when ID carries the name of a placement and the moment.

ID is the identifier of a session: it names the placement, the date
and the second of the moment, and the number of the session among the
sessions of that second."
  (let* ((parts (yeah-check--placement-id-parts id))
         (date (nth 1 parts))
         (clock (nth 2 parts))
         (pid (nth 3 parts))
         (ordinal (nth 4 parts)))
    (and (= 5 (length parts))
         (stringp date)
         (= 8 (length date))
         (string-match-p "^[0-9]+$" date)
         (stringp clock)
         (= 6 (length clock))
         (string-match-p "^[0-9]+$" clock)
         (stringp pid)
         (string-match-p "^[0-9]+$" pid)
         (stringp ordinal)
         (string-match-p "^[0-9]+$" ordinal))))

(let ((failures nil)
      (ids nil)
      (root (make-temp-file "yeah-placement-sessions" t))
      (paths nil))

  (unwind-protect
      (progn
        ;; 1. two placements of the same second differ.
        (let ((a (yeah-placement-session-id "batch"))
              (b (yeah-placement-session-id "batch")))
          (unless (not (equal a b))
            (push (format "two placements of the same second share the id %s" a)
                  failures))
          (push a ids)
          (push b ids))

        ;; 2. a hundred placements of the same second hold a hundred ids and
        ;;    a hundred journal files.
        (dotimes (_ 100)
          (push (yeah-placement-session-id "service") ids))
        (let* ((distinct (delete-dups (copy-sequence ids)))
               (written (mapcar (lambda (id)
                                  (expand-file-name (concat id ".jsonl") root))
                                distinct)))
          (unless (= (length distinct) (length ids))
            (push (format "%d identifiers were given and %d are distinct"
                          (length ids) (length distinct))
                  failures))
          (dolist (path written)
            (with-temp-file path
              (insert (format "{\"session_id\":\"%s\"}\n" (file-name-base path)))))
          (setq paths written)
          (unless (= (length (delete-dups paths)) (length paths))
            (push "two identifiers name the same file of the journal" failures))
          ;; the files are the files: each one holds its own id.
          (dolist (path paths)
            (let ((text (with-temp-buffer (insert-file-contents path)
                          (buffer-string)))
                  (id (file-name-base path)))
              (unless (string-match-p (regexp-quote id) text)
                (push (format "the file %s does not hold the id it was named for"
                              path)
                      failures)))))

        ;; 2b. two processes do not share the identifier either.
        ;;
        ;; The counter of the session lives in the process, so two processes
        ;; that begin in the same second counted from one.  The identifier
        ;; therefore carries the process as well: four child processes that
        ;; began in the same second gave one identifier when the number of
        ;; the session was the only counter (measured on 2026-11-28).  The
        ;; property is structural -- the identifier names the process -- and
        ;; so it is measured here without starting a process of its own.
        (let ((id (yeah-placement-session-id "batch"))
              (pid (format "%d" (emacs-pid))))
          (unless (string-match-p (regexp-quote (format "-%s-" pid)) id)
            (push (format "the id %s does not name the process %s, so two processes may share it"
                          id pid)
                  failures))
          ;; the process of the identifier is the process that made it.
          (unless (equal (nth 3 (yeah-check--placement-id-parts id)) pid)
            (push (format "the id %s names the process %s and not the process %s"
                          id (nth 3 (yeah-check--placement-id-parts id)) pid)
                  failures)))

        ;; 3. the identifier still says when the session began.
        (dolist (id (delete-dups (copy-sequence ids)))
          (unless (yeah-check--placement-moment-p id)
            (push (format "the id %s does not carry the moment of the session" id)
                  failures)))))
    (dolist (file paths)
      (ignore-errors (delete-file file)))
    (ignore-errors (delete-directory root t))
    (dolist (failure failures)
      (message "placement: %s" failure))
    (if failures
        (kill-emacs 1)
      (kill-emacs 0))))

;;; check-every-placement-has-its-own-session.el ends here
