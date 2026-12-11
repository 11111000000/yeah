;;; check-the-refresh-of-an-unchanged-session-is-skipped.el --- the idle timer projects nothing -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The measure of 2026-12-11: one pass of `yeah-ui-view' over the
;; 26 425 records of a long session costs 0.7 s, and the refresh timer
;; of a session buffer fires every 0.5 s -- a session that gained no
;; record was projected again from scratch for nothing, whether the
;; person was reading or typing.  The cost of the projection grows
;; with the session; the idle refresh must not pay it.
;;
;; Since this wave the refresh projects only when the session moved:
;; a new session object, or a session whose record count changed.
;;
;; Three things are checked here.
;;
;; 1. The first refresh after the open projects (the cache is empty).
;; 2. A refresh whose session holds its records performs no
;;    projection.
;; 3. A refresh after the session gained a record projects again.
;;
;; Exit codes: 0 -- the idle refresh is free; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-product)
(require 'yeah-approval)
(require 'yeah-ui)

(let* ((failures nil)
       (project (make-temp-file "yeah-refresh-check" t))
       (yeah-data-home (make-temp-file "yeah-refresh-data" t))
       (yeah-product-refresh-interval 3600)
       (projections 0)
       (buffer nil))
  (unwind-protect
      (progn
        (setq buffer
              (yeah-product-open
               project
               (lambda (_prompt callback)
                 (funcall callback "the answer"))
               #'yeah-approval-policy-decision))
        (with-current-buffer buffer
          ;; The projection is counted, not guessed: the counter rides
          ;; the one function a view is built from.
          (cl-letf (((symbol-function 'yeah-ui-view)
                     (let ((original (symbol-function 'yeah-ui-view)))
                       (lambda (records)
                         (setq projections (1+ projections))
                         (funcall original records)))))
            (yeah-product--refresh)
            (let ((after-first projections))
              (unless (= after-first 1)
                (push (format "the first refresh projected %d times"
                              after-first)
                      failures))
              ;; The session gained nothing: the idle refresh is free.
              (yeah-product--refresh)
              (unless (= projections after-first)
                (push "the refresh of an unchanged session projected"
                      failures))
              ;; The session gained a record: the refresh projects.
              (with-current-buffer buffer
                (yeah-session-append
                 (yeah-control-session yeah-product--control)
                 (list :type "user-message" :id 999 :payload "again")))
              (yeah-product--refresh)
              (unless (= projections (1+ after-first))
                (push "the refresh after a record did not project"
                      failures)))))
        )
    (when (buffer-live-p buffer)
      (kill-buffer buffer))
    (ignore-errors (delete-directory project t))
    (ignore-errors (delete-directory yeah-data-home t)))
  (dolist (failure failures)
    (message "refresh-skip: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-refresh-of-an-unchanged-session-is-skipped.el ends here
