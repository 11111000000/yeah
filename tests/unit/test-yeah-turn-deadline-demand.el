;;; test-yeah-turn-deadline-demand.el --- the deadline demands the handoff -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The owner decided on 2026-12-17 that the deadline of a run must not
;; silently eat the work of its last turn: the kernel demands the
;; handoff while there is still time (the grace window), and the
;; interrupt at the deadline is the last resort.  The chain of
;; session-8-34c2af lost its third turn to a silent deadline interrupt
;; on 2026-12-17.
;;
;; Control: binding the grace to zero removes the demand -- the red is
;; the missing deadline record.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-deadline-test--records (session type)
  (cl-remove-if-not
   (lambda (r) (equal type (plist-get r :type)))
   (yeah-session-records session)))

(ert-deftest yeah-turn-deadline-demands-the-handoff-before-the-interrupt ()
  "A run with a deadline hears the handoff demand in the grace window,
and the interrupt at the deadline is the last resort after it."
  (let* ((tmpdir (make-temp-file "yeah-deadline-demand" t))
         (session (yeah-session-open "deadline-demand" tmpdir))
         (yeah-turn-deadline-handoff-grace 1)
         (turn nil))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run session "the long task"
                               (lambda (_prompt callback)
                                 ;; The provider never answers: the
                                 ;; run lives until the deadline.
                                 nil)
                               nil 60000 0 nil nil nil 3))
          (let ((deadline (+ (float-time) 4)))
            (while (and (not (yeah-turn-done turn))
                        (< (float-time) deadline))
              (accept-process-output nil 0.1)))
          (should (yeah-turn-done turn))
          (let ((demands (yeah-deadline-test--records session "nudge")))
            (should (cl-find-if
                     (lambda (r)
                       (string-match-p "The deadline of this run"
                                       (or (plist-get r :payload) "")))
                     demands)))
          (should (cl-find-if
                   (lambda (r)
                     (and (equal "cancel" (plist-get r :type))
                          (string-match-p "deadline"
                                          (or (plist-get r :payload) ""))))
                   (yeah-session-records session))))
      (ignore-errors (delete-directory tmpdir t)))))

(ert-deftest yeah-turn-deadline-grace-zero-is-the-old-road ()
  "A grace of zero restores the interrupt-only road: no demand record."
  (let* ((tmpdir (make-temp-file "yeah-deadline-zero" t))
         (session (yeah-session-open "deadline-zero" tmpdir))
         (turn nil)
         (yeah-turn-deadline-handoff-grace 0))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run session "the long task"
                               (lambda (_prompt callback) nil)
                               nil 60000 0 nil nil nil 2))
          (let ((deadline (+ (float-time) 4)))
            (while (and (not (yeah-turn-done turn))
                        (< (float-time) deadline))
              (accept-process-output nil 0.1)))
          (should (yeah-turn-done turn))
          (should-not (cl-find-if
                       (lambda (r)
                         (string-match-p "The deadline of this run"
                                         (or (plist-get r :payload) "")))
                       (yeah-deadline-test--records session "nudge"))))
      (ignore-errors (delete-directory tmpdir t)))))

(provide 'test-yeah-turn-deadline-demand)
;;; test-yeah-turn-deadline-demand.el ends here
