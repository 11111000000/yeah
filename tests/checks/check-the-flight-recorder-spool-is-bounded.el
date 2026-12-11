;;; check-the-flight-recorder-spool-is-bounded.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; A flight recorder that grows without bound is a second freeze of
;; its own: the kernel already owns bounded roads, and the recorder
;; must own them too.  The spool keeps the last twenty traces, one
;; trace is eight kilobytes, and an error that repeats with the same
;; frames counts instead of writing the same trace again.

;; Three things are checked here.
;;
;; 1. Forty-five distinct errors and one deep recursion leave twenty
;;    traces, and the traces the cap deleted are gone.
;; 2. The trace of a recursion two thousand frames deep is cut at the
;;    trace cap: no trace file is larger than the cap.
;; 3. An error that repeats with the same frames counts: five
;;    repetitions after the bounded crowd write one newest trace
;;    whose count is five -- the repeated trace survives the trim
;;    because it is the newest, not because the cap spares it.

;; Exit codes: 0 -- the spool is bounded; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-debug)

(defun yeah-check--deep (n)
  "Recursion N frames deep that signals at its end."
  (if (zerop n)
      (signal 'error (list "the-deep-error"))
    (yeah-check--deep (1- n))))

(let ((spool (make-temp-file "yeah-debug-bound" t))
      (failures nil))
  (let ((yeah-debug-directory spool))
    (yeah-debug-record-on)
    (dotimes (i 45)
      (condition-case nil
          (signal 'error (list (format "distinct-error-%d" i)))
        (error nil)))
    (let ((max-lisp-eval-depth 10000)
          (max-specpdl-size 20000))
      (condition-case nil
          (yeah-check--deep 2000)
        (error nil)))
    (dotimes (_ 5)
      (condition-case nil
          (signal 'error (list "the-repeated-error"))
        (error nil)))
    (yeah-debug-record-off)
    (let* ((files (yeah-debug--spool-files))
           (texts (mapcar #'yeah-debug--read-file files))
           (newest (car (last texts))))
      (when (/= (length files) yeah-debug--ring-cap)
        (push (format "the spool holds %d traces, not the cap of %d"
                      (length files) yeah-debug--ring-cap)
              failures))
      (when (string-match-p "distinct-error-0" (apply #'concat texts))
        (push "the trace the cap should have deleted is still there"
              failures))
      (unless (string-match-p "the-repeated-error" newest)
        (push "the newest trace is not the repeated error" failures))
      (unless (string-match-p "^count: 5$" newest)
        (push "the repeated error did not count to five" failures))
      (unless (string-match-p "the-deep-error" (apply #'concat texts))
        (push "the trace of the deep error did not survive the trim"
              failures))
      (dolist (file files)
        (let ((size (file-attribute-size (file-attributes file))))
          (when (> size yeah-debug--trace-cap)
            (push (format "the trace %s is %d characters, past the cap"
                          (file-name-nondirectory file) size)
                  failures))))))
  (dolist (failure failures)
    (message "flight-recorder-bound: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-flight-recorder-spool-is-bounded.el ends here
