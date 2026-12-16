;;; test-yeah-turn-write-drought.el --- the write-drought demand -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The class «death on reads»: the live run of 2026-12-15 made 98
;; reading calls, wrote nothing, and the whole run was lost.  The
;; kernel now counts the reads since the last write, and when the count
;; crosses `yeah-turn-write-drought-requests' the next result carries
;; one line of demand -- make a minimal write or hand off -- once per
;; drought.  A write resets the count and reopens the demand.
;;
;; Controls: removing the threshold check reds the drought test;
;; removing the reset on a write reds the reset test; removing the flag
;; reds the once-per-drought test.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-drought--read-slot ()
  "Return a prepared slot that counts as a reading call."
  (list :index 0 :name "probe" :kind "read" :args nil))

(defun yeah-drought--write-slot ()
  "Return a prepared slot that counts as a mutating call."
  (list :index 0 :name "write" :kind "edit" :args nil))

(ert-deftest yeah-turn-write-drought-fires-at-the-limit ()
  "The drought demand rides once when the reads cross the limit, and
the second call of the line answers nil while the drought lasts.
Control: removing the threshold check from
`yeah-turn--write-drought-line' reds the nil-after test."
  (let* ((root (make-temp-file "yeah-drought-" t))
         (session (yeah-session-open "session-drought" root))
         (turn (yeah-turn--make :session session :id "t-drought"))
         (read-slot (yeah-drought--read-slot)))
    (unwind-protect
        (progn
          (dotimes (_ 19)
            (yeah-turn--note-write-drought turn read-slot))
          (should (= 19 (yeah-turn-read-since-write turn)))
          (should (null (yeah-turn--write-drought-line turn)))
          (yeah-turn--note-write-drought turn read-slot)
          (let ((line (yeah-turn--write-drought-line turn)))
            (should line)
            (should (string-match-p "20 reading calls" line))
            (should (string-match-p
                     "reading calls since your last write" line)))
          ;; One demand per drought: the line answers nil now.
          (should (null (yeah-turn--write-drought-line turn))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-write-drought-write-resets-and-reopens ()
  "A mutating call resets the count and reopens the demand: after a
write and a new drought the line speaks again.  Control: removing the
reset from `yeah-turn--note-write-drought' reds this test -- the count
stays and the line answers nil."
  (let* ((root (make-temp-file "yeah-drought-reset-" t))
         (session (yeah-session-open "session-drought-reset" root))
         (turn (yeah-turn--make :session session :id "t-reset"))
         (read-slot (yeah-drought--read-slot))
         (write-slot (yeah-drought--write-slot)))
    (unwind-protect
        (progn
          ;; A drought fires at 20 reads...
          (dotimes (_ 20)
            (yeah-turn--note-write-drought turn read-slot))
          (should (= 20 (yeah-turn-read-since-write turn)))
          (should (yeah-turn--write-drought-line turn))
          ;; ...then a write happens: the count resets, the flag clears.
          (yeah-turn--note-write-drought turn write-slot)
          (should (= 0 (yeah-turn-read-since-write turn)))
          (should-not (yeah-turn-write-drought-flagged turn))
          ;; A new drought speaks again.
          (dotimes (_ 20)
            (yeah-turn--note-write-drought turn read-slot))
          (should (= 20 (yeah-turn-read-since-write turn)))
          (should (yeah-turn--write-drought-line turn)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-write-drought-mutating-call-resets-mid-run ()
  "One mutating call in the middle of a reading streak resets the
count: the drought measures reads since the last write, not the whole
run.  Control: making every call feed the count regardless of its kind
reds this test."
  (let* ((root (make-temp-file "yeah-drought-mid-" t))
         (session (yeah-session-open "session-drought-mid" root))
         (turn (yeah-turn--make :session session :id "t-mid")))
    (unwind-protect
        (progn
          (dotimes (_ 15)
            (yeah-turn--note-write-drought turn (yeah-drought--read-slot)))
          (yeah-turn--note-write-drought
           turn (yeah-drought--write-slot))
          (should (= 0 (yeah-turn-read-since-write turn)))
          (dotimes (_ 19)
            (yeah-turn--note-write-drought turn (yeah-drought--read-slot)))
          (should (null (yeah-turn--write-drought-line turn)))
          (yeah-turn--note-write-drought turn (yeah-drought--read-slot))
          (should (yeah-turn--write-drought-line turn)))
      (ignore-errors (delete-directory root t)))))

;;; test-yeah-turn-write-drought.el ends here
