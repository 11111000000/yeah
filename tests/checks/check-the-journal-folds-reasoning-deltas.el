;;; check-the-journal-folds-reasoning-deltas.el --- one record per 512 -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The journal of the live session of 2026-12-09 held 25,618 reasoning
;; records of 19.3 characters on average -- 97% of one 10 MB journal,
;; one record per word of the road to the answer.  The fold writes the
;; road in records of `yeah-turn-reasoning-fold-limit' characters and
;; keeps the road whole.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(let* ((root (make-temp-file "yeah-fold-" t))
       (session (yeah-session-open "session-2-foldcheck" root))
       (turn (yeah-turn--make :session session :id "t1"))
       ;; The road is varied: a repeated character would feed the dedup,
       ;; not the fold.
       (pieces (cl-loop for i from 0 below 50
                        collect (format "%02d-%s" i (make-string 18 ?x))))
       (road (apply #'concat pieces))
       (failures nil))
  (unwind-protect
      (progn
        (cl-loop for piece in pieces do
                 (yeah-turn--write-reasoning-seen turn piece))
        (yeah-turn--write-reasoning-seen turn t)
        (let ((records
               (cl-loop for r in (plist-get session :records)
                        when (equal (plist-get r :type) "reasoning")
                        collect (plist-get r :payload)))
              (folded nil))
          (setq folded (apply #'concat records))
          (unless (and (>= (length records) 2) (<= (length records) 3))
            (push (format "the fold wrote %d records for 50 deltas, not two or three"
                          (length records))
                  failures))
          (unless (equal folded road)
            (push "the folded journal does not hold the whole road"
                  failures))))
    (delete-directory root t))
  (dolist (failure failures)
    (message "reasoning-fold: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-journal-folds-reasoning-deltas.el ends here
