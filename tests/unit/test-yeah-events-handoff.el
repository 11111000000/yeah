;;; test-yeah-events-handoff.el --- the handoff event writes only the truth -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i119: the handoff event carries the state the next micro-run
;; continues from.  A field over its limit or of a wrong type breaks
;; the write -- a handoff that truncates itself silently hands the
;; next run a lie.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-events)
(require 'yeah-session)

(defun yeah-events-handoff--valid-fields ()
  "Return a valid handoff payload."
  (list :summary "the survey of the module is done"
        :next_step "write the report of the module"
        :state "the module map: lib/yeah-turn.el owns the loop"
        :remaining_risk "the report may name a file that moves"
        :depth 2
        :parent_input_id "input-parent"))

(ert-deftest yeah-events-handoff-write-and-read-back ()
  "A valid handoff event writes and reads back with every field.
Control: removing the handoff type from the vocabulary reds this test
with an unknown-event error."
  (let* ((root (make-temp-file "yeah-events-handoff-" t))
         (session (yeah-session-open "session-handoff-ev" root))
         (fields (yeah-events-handoff--valid-fields)))
    (unwind-protect
        (progn
          (apply #'yeah-events-write session "handoff" fields)
          (let ((record (car (cl-remove-if-not
                              (lambda (r)
                                (equal "handoff" (plist-get r :type)))
                              (plist-get session :records)))))
            (should record)
            (should (equal (plist-get fields :summary)
                           (plist-get record :summary)))
            (should (equal (plist-get fields :next_step)
                           (plist-get record :next_step)))
            (should (equal 2 (plist-get record :depth)))
            (should (equal "input-parent" (plist-get record :parent_input_id)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-events-handoff-over-limit-field-breaks-the-write ()
  "A field over its limit breaks the write and no record lands.
Control: remove a limit from `yeah-events--handoff-limits' and the
matching form reds."
  (let* ((root (make-temp-file "yeah-events-handoff-limit-" t))
         (session (yeah-session-open "session-handoff-limit" root)))
    (unwind-protect
        (progn
          (dolist (case '((:summary 2049)
                          (:next_step 1025)
                          (:state 4097)
                          (:remaining_risk 513)))
            (let ((fields (yeah-events-handoff--valid-fields)))
              (plist-put fields (car case)
                         (make-string (cadr case) ?x))
              (should (condition-case err
                          (progn
                            (apply #'yeah-events-write session "handoff" fields)
                            nil)
                        (user-error t)))))
          ;; No record of the failed writes landed in the journal.
          (should (null (cl-remove-if-not
                         (lambda (r)
                           (equal "handoff" (plist-get r :type)))
                         (plist-get session :records)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-events-handoff-wrong-shape-breaks-the-write ()
  "A text field that is not a string, a depth that is not an integer
and a parent that is not a string break the write."
  (let* ((root (make-temp-file "yeah-events-handoff-shape-" t))
         (session (yeah-session-open "session-handoff-shape" root)))
    (unwind-protect
        (progn
          (let ((fields (yeah-events-handoff--valid-fields)))
            (plist-put fields :depth "2")
            (should (condition-case err
                        (progn (apply #'yeah-events-write session "handoff" fields) nil)
                      (user-error t))))
          (let ((fields (yeah-events-handoff--valid-fields)))
            (plist-put fields :parent_input_id 42)
            (should (condition-case err
                        (progn (apply #'yeah-events-write session "handoff" fields) nil)
                      (user-error t))))
          (let ((fields (yeah-events-handoff--valid-fields)))
            (plist-put fields :summary 'symbol)
            (should (condition-case err
                        (progn (apply #'yeah-events-write session "handoff" fields) nil)
                      (user-error t)))))
      (ignore-errors (delete-directory root t)))))

;;; test-yeah-events-handoff.el ends here
