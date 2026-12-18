;;; test-yeah-turn-compact-buffer.el --- the line of the compaction -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The compaction answers the approach of the end, not the end itself
;; (wave i157): the line the run compacts at sits the buffer share below
;; the budget, and a fraction of zero restores the line at the budget.
;;
;; Control: binding `yeah-context-compact-buffer-fraction' to zero
;; removes the buffer -- the red is the line that never moved.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-context)
(require 'yeah-session)
(require 'yeah-turn)

(ert-deftest yeah-turn/compact-line-sits-the-buffer-below-the-budget ()
  "The line of a budget of sixty thousand sits at fifty-one thousand
under the default share, and a share of zero puts the line back at the
budget."
  (let ((turn (yeah-turn--make :budget 60000)))
    (should (= 51000 (yeah-turn--compact-line turn)))
    (let ((yeah-context-compact-buffer-fraction 0))
      (should (= 60000 (yeah-turn--compact-line turn))))
    (let ((yeah-context-compact-buffer-fraction 1))
      (should (= 0 (yeah-turn--compact-line turn))))))

(ert-deftest yeah-turn/maybe-compact-fires-at-the-line-not-at-the-budget ()
  "A context behind the line compacts; a context behind the budget
alone does not, when the buffer is removed."
  (let* ((root (make-temp-file "yeah-compact-line" t))
         (session (yeah-session-open "compact-line" root)))
    (unwind-protect
        (progn
          ;; A context whose size sits between the line (850) and the
          ;; budget (1000): the window estimate saturates one record at
          ;; about a hundred tokens, so the test grows the number of the
          ;; records until the projection crosses eight hundred and
          ;; eighty.
          (while (< (yeah-context-size (yeah-context-project session)) 880)
            (yeah-session-append session
                                 (list :type "user-message"
                                       :payload (make-string 5000 ?a))))
          (let ((size (yeah-context-size (yeah-context-project session))))
            (should (> size 850))
            (should (< size 1000)))
          (let ((turn (yeah-turn--make :session session :budget 1000))
                (compacted nil)
                (continued nil))
            (cl-letf (((symbol-function 'yeah-turn--tick) (lambda (&rest _)))
                      ((symbol-function 'yeah-turn--compact-now)
                       (lambda (&rest _) (setq compacted t)))
                      ((symbol-function 'yeah-turn--continue-batch)
                       (lambda (&rest _) (setq continued t))))
              ;; The default share of the kernel puts the line below the
              ;; size of this context: the compaction fires.
              (should (>= yeah-context-compact-buffer-fraction 0.15))
              (yeah-turn--maybe-compact turn nil)
              (should compacted)
              (should-not continued)
              ;; A share of zero puts the line at the budget: the same
              ;; context does not compact, and the run continues.
              (let ((yeah-context-compact-buffer-fraction 0))
                (setq compacted nil continued nil)
                (yeah-turn--maybe-compact turn nil)
                (should continued)
                (should-not compacted)))))
      (ignore-errors (yeah-session-close session))
      (ignore-errors (delete-directory root t t)))))

(provide 'test-yeah-turn-compact-buffer)

;;; test-yeah-turn-compact-buffer.el ends here
