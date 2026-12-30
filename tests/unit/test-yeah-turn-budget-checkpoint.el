;;; test-yeah-turn-budget-checkpoint.el --- the work budget writes its state -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-30 spent five of its fourteen turns
;; before the first edit and handed off from memory each time.  The
;; checkpoint writes the state of the run at 65% of its work budget: the
;; last message and the tail of the reasoning, in a file the kernel
;; owns, so a handoff can name a path instead of re-summarizing.  It
;; rides once per run and writes nothing below the share.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-budget-checkpoint--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(ert-deftest yeah-turn-budget-checkpoint-rides-once-at-the-share ()
  "The checkpoint is written once at the share, with a real file."
  (let* ((root (make-temp-file "yeah-checkpoint-" t))
         (session (yeah-session-open "checkpoint" root))
         (turn (yeah-turn--make :session session :id "t-checkpoint"
                                :max-output 100))
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0)
         (path nil))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 70)
          (setq path (yeah-turn--maybe-budget-checkpoint turn))
          (should path)
          (should (file-exists-p path))
          (with-temp-buffer
            (insert-file-contents path)
            (should (string-match-p "Run: t-checkpoint" (buffer-string)))
            (should (string-match-p "Output: 70 of 100" (buffer-string))))
          (let ((records (yeah-budget-checkpoint--records
                          session "budget-checkpoint")))
            (should (= 1 (length records)))
            (should (equal path (plist-get (car records) :path)))
            (should (equal 70 (plist-get (car records) :output)))
            (should (equal 100 (plist-get (car records) :budget))))
          ;; The checkpoint rides once: a second call writes nothing.
          (should-not (yeah-turn--maybe-budget-checkpoint turn))
          (should (= 1 (length (yeah-budget-checkpoint--records
                                session "budget-checkpoint")))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-budget-checkpoint-below-the-share-writes-nothing ()
  "Below the share the run writes no checkpoint."
  (let* ((root (make-temp-file "yeah-checkpoint-below-" t))
         (session (yeah-session-open "checkpoint-below" root))
         (turn (yeah-turn--make :session session :id "t-below"
                                :max-output 100))
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 60)
          (should-not (yeah-turn--maybe-budget-checkpoint turn))
          (should-not (yeah-budget-checkpoint--records
                       session "budget-checkpoint")))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-budget-checkpoint-zero-fraction-writes-nothing ()
  "A fraction of zero turns the checkpoint off."
  (let* ((root (make-temp-file "yeah-checkpoint-zero-" t))
         (session (yeah-session-open "checkpoint-zero" root))
         (turn (yeah-turn--make :session session :id "t-zero"
                                :max-output 100))
         (yeah-turn-budget-checkpoint-fraction 0)
         (yeah-turn-output-delivery-reserve-fraction 0)
         (yeah-turn-output-delivery-reserve-floor 0))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 90)
          (should-not (yeah-turn--maybe-budget-checkpoint turn)))
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-turn-budget-checkpoint)
;;; test-yeah-turn-budget-checkpoint.el ends here
