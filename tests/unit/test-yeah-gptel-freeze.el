;;; test-yeah-gptel-freeze.el --- the bounds measure awake time -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The silence bound and the total bound of one request followed the
;; calendar: a timer armed for 360 seconds fired 360 seconds later,
;; whatever the main thread did in between.  On the phone the OS
;; suspends the process while the person is away -- the self-study of
;; 2026-12-27 holds a silence of 1 060 000 ms that ended the moment the
;; person returned -- and the timer fired on the thaw: the request died
;; as «the provider did not answer within 360 seconds».  Wave i271
;; taught the bounds to count the seconds the main thread ran.
;;
;; These tests drive the awake clock with a time of their own: no
;; sleeping, no timers.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-gptel)

(defvar yeah-gptel-freeze-test--now 0.0
  "The time the awake clock reads under these tests.")

(defun yeah-gptel-freeze-test--now ()
  "Answer the time the test set."
  yeah-gptel-freeze-test--now)

(defmacro yeah-gptel-freeze-test--with-clock (start &rest body)
  "Bind the clock of Yeah to the time of the test, starting at START.
The clock answers nil, or the awake clock itself, through CLOCK."
  (declare (indent 1))
  `(let ((yeah-gptel-freeze-test--now (float ,start)))
     (cl-letf (((symbol-function 'yeah-gptel--now)
                #'yeah-gptel-freeze-test--now))
       ,@body)))

(ert-deftest yeah-gptel-freeze-clock-is-off-when-asked ()
  (yeah-gptel-freeze-test--with-clock 100
    (let ((yeah-gptel-freeze-threshold 0))
      (should (null (yeah-gptel--awake-clock))))
    (let ((yeah-gptel-freeze-allowance 0))
      (should (null (yeah-gptel--awake-clock))))
    (should (yeah-gptel--awake-clock))))

(ert-deftest yeah-gptel-freeze-awake-clock-counts-what-ran ()
  (yeah-gptel-freeze-test--with-clock 100
    (let ((clock (yeah-gptel--awake-clock)))
      (setq yeah-gptel-freeze-test--now 101.0)
      (yeah-gptel--awake-tick clock)
      (setq yeah-gptel-freeze-test--now 102.5)
      (yeah-gptel--awake-tick clock)
      (should (= (yeah-gptel--awake-awake clock) 2.5))
      (should (= (yeah-gptel--awake-frozen clock) 0.0))
      ;; The freeze: 1 060 seconds of silence of the main thread.
      (setq yeah-gptel-freeze-test--now 1162.5)
      (yeah-gptel--awake-tick clock)
      (should (= (yeah-gptel--awake-awake clock) 2.5))
      (should (= (yeah-gptel--awake-frozen clock) 1060.0))
      ;; The thread runs again, and the clock counts again.
      (setq yeah-gptel-freeze-test--now 1163.5)
      (yeah-gptel--awake-tick clock)
      (should (= (yeah-gptel--awake-awake clock) 3.5))
      (should (= (yeah-gptel--awake-frozen clock) 1060.0)))))

(ert-deftest yeah-gptel-freeze-a-bound-without-a-clock-is-spent ()
  (should (null (yeah-gptel--bound-remaining nil 0.0 360)))
  (yeah-gptel-freeze-test--with-clock 100
    (let ((clock (yeah-gptel--awake-clock)))
      (should (null (yeah-gptel--bound-remaining clock nil 360)))
      (should (null (yeah-gptel--bound-remaining clock 0.0 nil)))
      ;; A bound armed in the future, or spent beyond its number.
      (should (null (yeah-gptel--bound-remaining clock 50.0 10))))))

(ert-deftest yeah-gptel-freeze-remaining-is-the-awake-time-unspent ()
  (yeah-gptel-freeze-test--with-clock 1000
    (let ((clock (yeah-gptel--awake-clock)))
      ;; The thread runs two seconds, freezes for 1 060, runs two more.
      (setq yeah-gptel-freeze-test--now 1002.0)
      (yeah-gptel--awake-tick clock)
      (setq yeah-gptel-freeze-test--now 2064.0)
      (yeah-gptel--awake-tick clock)
      (should (= (yeah-gptel--bound-remaining clock 0.0 6) 4.0))
      ;; On a thread that runs the calendar and the clock agree.
      (setq yeah-gptel-freeze-test--now 2066.0)
      (yeah-gptel--awake-tick clock)
      (should (null (yeah-gptel--bound-remaining clock 0.0 6)))
      ;; A remainder no longer than the threshold is the tick's own
      ;; granularity: two seconds are not a thaw.
      (setq yeah-gptel-freeze-test--now 2067.0)
      (yeah-gptel--awake-tick clock)
      (should (= (yeah-gptel--awake-awake clock) 5.0))
      (should (null (yeah-gptel--bound-remaining clock 0.0 7)))
      (should (= (yeah-gptel--bound-remaining clock 0.0 8) 3.0)))))

(ert-deftest yeah-gptel-freeze-thaw-needs-a-clock-an-allowance-and-progress ()
  (yeah-gptel-freeze-test--with-clock 0
    (let ((yeah-gptel-freeze-allowance 1000)
          (clock (yeah-gptel--awake-clock)))
      ;; No clock, no thaw: the bound is spent when its timer fires.
      (should-not (yeah-gptel--thaw-p nil 5 nil))
      ;; A bound that is spent is not a thaw either.
      (should-not (yeah-gptel--thaw-p clock nil nil))
      ;; A freeze beyond the allowance ends the request all the same.
      (setq yeah-gptel-freeze-test--now 2000.0)
      (yeah-gptel--awake-tick clock)
      (should-not (yeah-gptel--thaw-p clock 5 nil))
      (let ((yeah-gptel-freeze-allowance 3000))
        (should (yeah-gptel--thaw-p clock 5 nil))
        ;; The clock stood still since the previous re-arm: no progress,
        ;; no second thaw, and no timer that re-arms a request forever.
        (should-not (yeah-gptel--thaw-p clock 5 (yeah-gptel--awake-awake clock)))
        (setq yeah-gptel-freeze-test--now 2001.0)
        (yeah-gptel--awake-tick clock)
        (should (yeah-gptel--thaw-p clock 5 0.0))))))

(ert-deftest yeah-gptel-freeze-stall-names-the-frozen-seconds ()
  (yeah-gptel-freeze-test--with-clock 0
    (let ((clock (yeah-gptel--awake-clock))
          (info '(:error "why" :delivered-chars 0)))
      ;; A request that never froze answers the info it always answered.
      (should (equal (yeah-gptel--stall-with-freeze clock info) info))
      (setq yeah-gptel-freeze-test--now 1060.4)
      (yeah-gptel--awake-tick clock)
      (should (equal (yeah-gptel--stall-with-freeze clock info)
                     '(:error "why" :delivered-chars 0
                       :yeah-frozen-seconds 1060)))
      ;; The info of the caller is not changed under it.
      (should (equal info '(:error "why" :delivered-chars 0)))
      ;; Without a clock there is nothing to name.
      (should (equal (yeah-gptel--stall-with-freeze nil info) info)))))

(provide 'test-yeah-gptel-freeze)
;;; test-yeah-gptel-freeze.el ends here
