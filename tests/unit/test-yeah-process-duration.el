;;; test-yeah-process-duration.el --- a settled job names its duration -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The duration of a job is a field of its metadata, not a number
;; someone reads out of the output by words.  The job remembers the
;; time it started, the settlement computes the milliseconds it ran,
;; and the state text names the seconds.  The test runs a real
;; `true' through the real job machinery.  No network is touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-process)
(require 'yeah-result)

(ert-deftest yeah-process-a-settled-job-names-its-duration ()
  "The metadata of a settled job carries the milliseconds it ran."
  (let* ((answer nil)
         (id (yeah-process-bash (list "true")
                                (lambda (result) (setq answer result)))))
    (cl-loop repeat 200 until answer do (sit-for 0.05))
    (should answer)
    (let* ((metadata (plist-get (yeah-result-details answer) :metadata))
           (ms (plist-get metadata :duration)))
      (should (integerp ms))
      (should (>= ms 0))
      (should (string-match "in [0-9.]+ s"
                            (yeah-process--state-text
                             (gethash id yeah-process--jobs))))
      (remhash id yeah-process--jobs))))

(ert-deftest yeah-process-an-unsettled-job-says-nothing-about-duration ()
  "A job that never settled has no duration to name."
  (let ((job (yeah-process--make-job :id "job-x" :started (float-time))))
    (should (null (yeah-process--job-duration-ms job)))
    (should (equal "" (yeah-process--duration-suffix job)))))

(provide 'test-yeah-process-duration)
;;; test-yeah-process-duration.el ends here
