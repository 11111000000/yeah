;;; test-yeah-control-supersede.el --- a newer handoff supersedes -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; A newer handoff supersedes the queued continuation of an older
;; handoff: the FIFO would start the stale state first (the phone run
;; of 2026-12-26 14:49 started from the handoff of 14:41 and re-did
;; the work the 14:48 run had already done).  A continuation names the
;; task, not the nudge: the last substantive ask of the session is the
;; task a «?» continuation carries.

;;; Code:

(require 'ert)
(require 'yeah-session)
(require 'yeah-control)

(ert-deftest yeah-control-supersede-withdraws-stale-continuations ()
  "The supersede withdraws every queued continuation but the one it
keeps, and an ordinary ask is not a continuation and survives."
  (let* ((root (make-temp-file "yeah-supersede-" t))
         (session (yeah-session-open (format "supersede-%s" (format-time-string "%s%N"))
                                     root))
         (control (yeah-control-new session)))
    (unwind-protect
        (progn
          (yeah-control-submit control "the stale continuation"
                               (list :micro-run-depth 1) nil 'no-auto-start)
          (let ((fresh (yeah-control-submit control "the fresh continuation"
                                            (list :micro-run-depth 1)
                                            nil 'no-auto-start)))
            (should (= (length (yeah-control-pending control)) 2))
            (yeah-control--supersede-continuations control fresh)
            (should (= (length (yeah-control-pending control)) 1))
            (should (equal (plist-get (car (yeah-control-pending control)) :id)
                           fresh)))
          (yeah-control-submit control "an ordinary ask" nil nil 'no-auto-start)
          (yeah-control--supersede-continuations control)
          ;; the supersede took the continuation and left the ask
          (should (= (length (yeah-control-pending control)) 1))
          (should (equal (plist-get (car (yeah-control-pending control))
                                    :prompt)
                         "an ordinary ask"))))
      (yeah-control-cancel control)))

(ert-deftest yeah-control-remembers-the-task-of-the-session ()
  "A top-level ask of substance is remembered as the task."
  (let* ((root (make-temp-file "yeah-supersede-task-" t))
         (session (yeah-session-open (format "supersede-task-%s" (format-time-string "%s%N"))
                                     root))
         (control (yeah-control-new session)))
    (unwind-protect
        (progn
          (yeah-control-submit control
                               "a real task ask with enough letters"
                               nil nil 'no-auto-start)
          (should (equal (yeah-control-task-prompt control)
                         "a real task ask with enough letters"))
          (should (equal (yeah-control--task-for-continuation control "?")
                         "a real task ask with enough letters"))
          (should (equal (yeah-control--task-for-continuation
                          control "a long enough task name here")
                         "a long enough task name here")))
      (yeah-control-cancel control))))

(provide 'test-yeah-control-supersede)
;;; test-yeah-control-supersede.el ends here
