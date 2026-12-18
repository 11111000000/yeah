;;; test-yeah-turn-calls-delivery.el --- the delivery line of the calls -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The budget of the calls keeps its last reserve for the delivery of
;; the answer (wave i155): a batch of work that runs behind the line is
;; refused, and a batch that carries the end of the run passes.
;;
;; Control: binding `yeah-turn-calls-delivery-reserve' to zero removes
;; the line -- the red is the predicate that never bites.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-calls-delivery-test--register-probe ()
  "Register the fake `probe' tool the tests call."
  (when (gethash "probe" yeah-tools--registry)
    (yeah-tools-unregister "probe"))
  (yeah-tools-register
   (list :name "probe" :description "A tool that runs." :input nil
         :handler (lambda () "the probe ran")))
  "probe")

(ert-deftest yeah-turn/calls-delivery-line-refuses-work-and-passes-the-end ()
  "At the delivery line the work batch is refused, the batch that
carries the end passes, and a reserve of zero removes the line."
  (let* ((probe-batch (list (list (list :name "probe") (list) nil)))
         (exit-batch (list (list (list :name "finish")
                                 (list "the report of the run")
                                 nil)))
         (turn (yeah-turn--make :max-calls 10)))
    (unwind-protect
        (progn
          (yeah-calls-delivery-test--register-probe)
          ;; Seven calls of the budget: the line sits two calls before
          ;; the end, and the run has not reached it.
          (setf (yeah-turn-calls turn) 7)
          (should-not (yeah-turn--calls-delivery-needed-p turn probe-batch))
          ;; Eight calls of a budget of ten: the line is reached.
          (setf (yeah-turn-calls turn) 8)
          (should (yeah-turn--calls-delivery-needed-p turn probe-batch))
          ;; A batch that carries the end passes the line.
          (should-not (yeah-turn--calls-delivery-needed-p turn exit-batch))
          ;; A reserve of zero removes the line: the work runs to the
          ;; full budget, the way the kernel owned before the wave.
          (let ((yeah-turn-calls-delivery-reserve 0))
            (should-not (yeah-turn--calls-delivery-needed-p turn probe-batch)))
          ;; The demand names the line and the numbers the model reads.
          (should (string-match-p
                   "the last 2 belong to the delivery"
                   (yeah-turn--calls-delivery-text turn))))
      (when (gethash "probe" yeah-tools--registry)
        (yeah-tools-unregister "probe")))))

(provide 'test-yeah-turn-calls-delivery)

;;; test-yeah-turn-calls-delivery.el ends here
