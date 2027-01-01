;;; check-an-activity-group-collapses-by-default.el --- activity fold -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2027  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it under the terms of
;; the Apache License, Version 2.0.

;;; Commentary:
;;
;; The chat view showed every call of a long run as a full row and
;; pushed the words of the model off the phone screen.  This check
;; holds the group: settled calls in one contiguous activity fold to
;; one heading with its count, `TAB' opens the rows, a second `TAB'
;; opens one call's body, the journal view keeps the audit unfolded,
;; and a permission the person still owes stays visible.
;;
;; Exit codes: 0 -- the chat view folds a call group; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--driver ()
  "Return a journal driver that answers nothing."
  (list :ask (lambda (&rest _) nil)
        :steer (lambda (&rest _) nil)
        :cancel (lambda (&rest _) nil)
        :close (lambda (&rest _) nil)))

(defun yeah-check--point (text)
  "Return the start of the first match of TEXT in the journal."
  (save-excursion
    (goto-char (point-min))
    (and (search-forward text nil t)
         (match-beginning 0))))

(defun yeah-check--expect (hidden text why)
  "Expect TEXT to be HIDDEN at its first point, else record WHY."
  (let ((point (yeah-check--point text)))
    (if (eq (and point (get-char-property point 'invisible) t) hidden)
        nil
      (push why yeah-check--failures))))

(unwind-protect
    (let* ((view
            (yeah-ui-view
             (list (list :type "tool-request" :id 1 :tool "read"
                         :args '(:path "/tmp/one") :tool_call_id "call-1")
                   (list :type "tool-end" :id 2 :tool "read" :ok t
                         :payload "ONE-BODY" :tool_call_id "call-1")
                   (list :type "tool-request" :id 3 :tool "edit"
                         :args '(:path "/tmp/two") :tool_call_id "call-2")
                   (list :type "tool-end" :id 4 :tool "edit" :ok nil
                         :payload "TWO-BODY" :tool_call_id "call-2")
                   (list :type "permission-request" :id 5 :action "edit"
                         :resource "/tmp/three" :tool_call_id "call-3"))))
           (journal (yeah-journal-open (yeah-check--driver) view
                                       "*Yeah activity group check*")))
      (with-current-buffer (yeah-journal-buffer journal)
        (unless (string-match-p "\\* Activity" (buffer-string))
          (push "the activity heading was missing" yeah-check--failures))
        (unless (string-match-p "2 calls" (buffer-string))
          (push "the activity heading did not count settled calls"
                yeah-check--failures))
        (unless (string-match-p "1 failed" (buffer-string))
          (push "the activity heading did not count a failed call"
                yeah-check--failures))
        (goto-char (point-min))
        (search-forward "* Activity")
        (beginning-of-line)
        (unless (get-text-property (point) 'yeah-journal-fold-group)
          (push "the settled activity was not tagged as a foldable group"
                yeah-check--failures))
        (yeah-check--expect t "** read"
                            "the call row was visible inside a folded group")
        (yeah-check--expect t "ONE-BODY"
                            "the call body was visible inside a folded group")
        (yeah-check--expect nil "** Approval"
                            "the owed approval was hidden")
        ;; TAB opens the whole group; the call bodies keep their own fold.
        (goto-char (point-min))
        (search-forward "* Activity")
        (beginning-of-line)
        (yeah-journal-toggle-fold)
        (yeah-check--expect nil "** read"
                            "TAB did not open the call group")
        (yeah-check--expect t "ONE-BODY"
                            "group TAB unfolded a single call body")
        ;; A second TAB opens that call.
        (goto-char (point-min))
        (search-forward "** read")
        (beginning-of-line)
        (yeah-journal-toggle-fold)
        (yeah-check--expect nil "ONE-BODY"
                            "the second TAB did not open the call body")
        ;; The journal view remains the audit.
        (yeah-journal-toggle-view)
        (yeah-check--expect nil "** read"
                            "the journal view folded the call row"))
      (yeah-journal-close journal))
  (ignore-errors (kill-buffer "*Yeah activity group check*")))

(dolist (failure yeah-check--failures)
  (message "activity-fold: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-an-activity-group-collapses-by-default.el ends here
