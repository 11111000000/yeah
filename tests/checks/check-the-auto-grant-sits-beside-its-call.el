;;; check-the-auto-grant-sits-beside-its-call.el --- an auto grant stays beside its call -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software; you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The phone walk of 2026-12-30 saw the quiet lines of auto-allowed
;; permissions gathered after the whole Activity, while the calls they
;; answered stood above.  The journal records each permission-auto right
;; after the tool-request it answers; the projection grouped every call
;; into one Activity block and left the quiet lines as top-level blocks
;; after it, so the order in the record was lost on the screen.  Wave
;; i310 fixed that against the renderer of its day (af6e51e); the rebase
;; onto today's heading -- fold-group, the call and failed counts, the
;; running chip -- conflicted, and wave i355 re-implements the same
;; contract against today's code.
;;
;; Checked here through the turn's own record road:
;;
;; 1. Two auto-allowed calls write request/auto pairs in order.
;; 2. The projection ends the activity after each grant and continues it
;;    with the next call, without a second Activity heading.
;; 3. In the rendered chat view each grant follows its own call and
;;    precedes the next call; the folded tool bodies leave the grants
;;    visible.
;;
;; The control removes the close of the activity after permission-auto:
;; the second call joins the first activity and both grants collect after
;; it, and the check fails by its order assertion.
;;
;; Exit codes: 0 -- an auto grant sits beside its call; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-journal)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)
(require 'yeah-ui)

(defun yeah-check--grant-stream-types (session)
  "Return the request/auto record types the journal of SESSION holds."
  (cl-remove-if-not
   (lambda (type)
     (member type '("tool-request" "permission-auto")))
   (mapcar (lambda (record) (plist-get record :type))
           (plist-get session :records))))

(let ((failures nil))
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :risk "execute" :input nil
         :handler (lambda () "ok")))
  (let* ((root (make-temp-file "yeah-auto-grant-" t))
         (session (yeah-session-open "auto-grants" root root))
         (turn (yeah-turn--make :session session :id "t1"))
         (answerer
          (yeah-approval-profile-answerer
           "auto"
           (lambda (_request)
             (list :effect :allow :reply :once :auto t)))))
    (yeah-turn--prepare turn answerer 0 (list (list :name "probe")))
    (yeah-turn--prepare turn answerer 1 (list (list :name "probe")))
    (let* ((records (plist-get session :records))
           (types (mapcar (lambda (record) (plist-get record :type))
                          records))
           (stream (yeah-check--grant-stream-types session))
           (view (yeah-ui-view records))
           (journal (yeah-journal-open nil view "*Yeah auto grants*")))
      (unless (equal stream '("tool-request" "permission-auto"
                              "tool-request" "permission-auto"))
        (push (format "the auto calls were not recorded in order: %S"
                      types)
              failures))
      (unwind-protect
          (with-current-buffer (yeah-journal-buffer journal)
            (let* ((text (buffer-string))
                   (first-call (string-match "\\*\\* probe" text))
                   (first-grant (string-match
                                 "· allowed without a question" text))
                   (second-call (and first-grant
                                     (string-match "\\*\\* probe" text
                                                   (1+ first-grant))))
                   (second-grant (and second-call
                                      (string-match
                                       "· allowed without a question"
                                       text (1+ second-call)))))
              (unless (equal 1 (how-many "^\\* Activity"
                                         (point-min) (point-max)))
                (push (format "the activity kept %d headings, not one"
                              (how-many "^\\* Activity"
                                        (point-min) (point-max)))
                      failures))
              (unless (= 2 (how-many "allowed without a question"
                                     (point-min) (point-max)))
                (push "the two auto grants did not reach the journal"
                      failures))
              (unless (and first-call first-grant second-call second-grant
                           (< first-call first-grant
                              second-call second-grant))
                (push (format "the auto grants did not stay beside their calls: %S"
                              (list first-call first-grant
                                    second-call second-grant))
                      failures))
              (goto-char (point-min))
              (search-forward "· allowed without a question")
              (when (get-char-property (1- (point)) 'invisible)
                (push "the first auto grant was hidden inside a folded call"
                      failures))))
        (yeah-journal-close journal)))
    (delete-directory root t))
  (dolist (failure failures)
    (message "auto-grant-beside-call: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-auto-grant-sits-beside-its-call.el ends here
