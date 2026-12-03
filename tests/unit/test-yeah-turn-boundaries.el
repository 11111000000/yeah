;;; test-yeah-turn-boundaries.el --- the journal carries turn boundaries -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The journal of a run names its boundaries: a reader of the log sees
;; turn-start, turn-end with the final state, and one usage-summary with
;; the tokens the run spent, without summing records by hand.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-turn-boundaries-test--records-of-type (session type)
  "Return the records of SESSION whose type is TYPE."
  (cl-remove-if-not
   (lambda (r) (equal (plist-get r :type) type))
   (yeah-session-records session)))

(ert-deftest yeah-turn-boundaries-start-end-and-summary-are-in-the-journal ()
  "A finished run carries turn-start, turn-end with the final state and
one usage-summary whose numbers match the usage records of the run."
  (let* ((root (make-temp-file "yeah-boundaries" t))
         (session (yeah-session-open "boundaries" root))
         turn)
    (unwind-protect
        (progn
          ;; Supervision is off (max-nudges 0): the text answer of the
          ;; bare transport completes the run, and the boundaries are
          ;; what the test is about.
          (setq turn (yeah-turn-run
                      session "probe the boundaries"
                      (lambda (_prompt callback)
                        (funcall callback "the answer of the probe"))
                      nil nil 0))
          (should (eq 'completed (yeah-turn-state turn)))
          (let ((starts (yeah-turn-boundaries-test--records-of-type
                         session "turn-start"))
                (ends (yeah-turn-boundaries-test--records-of-type
                       session "turn-end"))
                (summaries (yeah-turn-boundaries-test--records-of-type
                            session "usage-summary"))
                (usages (yeah-turn-boundaries-test--records-of-type
                         session "usage")))
            (should (= (length starts) 1))
            (should (= (length ends) 1))
            (should (= (length summaries) 1))
            (let ((turn-id (format "%s-turn-1" (yeah-turn-id turn))))
              (should (equal (plist-get (car starts) :turn_id) turn-id))
              (should (equal (plist-get (car ends) :turn_id) turn-id))
              (should (equal (plist-get (car ends) :state) 'completed))
              (should (equal (plist-get (car summaries) :turn_id) turn-id)))
            (let ((sum-in (cl-reduce #'+ (mapcar (lambda (u) (or (plist-get u :input) 0)) usages)))
                  (sum-out (cl-reduce #'+ (mapcar (lambda (u) (or (plist-get u :output) 0)) usages))))
              (should (= (plist-get (car summaries) :input) sum-in))
              (should (= (plist-get (car summaries) :output) sum-out))))
          (let* ((records (yeah-session-records session))
                 (start-pos (cl-position "turn-start" records
                                         :key (lambda (r) (plist-get r :type))
                                         :test #'equal))
                 (end-pos (cl-position "turn-end" records
                                       :key (lambda (r) (plist-get r :type))
                                       :test #'equal)))
            (should (and start-pos end-pos))
            ;; the boundaries frame the run: turn-start opens it, and the
            ;; pair turn-end + usage-summary closes the journal
            (should (< start-pos end-pos))
            (should (= end-pos (- (length records) 2)))))
      (ignore-errors (delete-directory root t t)))))

(provide 'test-yeah-turn-boundaries)
;;; test-yeah-turn-boundaries.el ends here
