;;; test-yeah-eval-child.el --- tests for the child evaluation -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The child Emacs is the standing road of the evaluation: a crash of
;; the code is a crash of the child (the tool answers with the output
;; and the exit status), a hang is bounded by the timeout (the refusal
;; names it), and the agent keeps living.  The child runs with the
;; account of the person -- not a security sandbox.

;;; Code:

(require 'ert)
(require 'yeah-eval-child)

(ert-deftest yeah-eval-child-evaluates-and-answers-with-the-output ()
  "The child evaluates the code and the answer carries its output."
  (let ((answer (yeah-eval-child "(princ (+ 1 2))")))
    (should (string-match-p "3" answer))
    (should (string-match-p "exit: 0" answer))))

(ert-deftest yeah-eval-child-an-error-is-the-childs-exit ()
  "An error of the code is the child's non-zero exit, named."
  (let ((answer (yeah-eval-child "(error \"boom\")")))
    (should (string-match-p "boom" answer))
    (should-not (string-match-p "exit: 0" answer))))

(ert-deftest yeah-eval-child-a-hang-is-bounded-by-the-timeout ()
  "A child that hangs is stopped and the refusal names the timeout:
unknown is never pass."
  (let ((answer nil)
        (err nil))
    (condition-case e
        (setq answer (yeah-eval-child "(while t (sit-for 1))" 1))
      (user-error (setq err e)))
    (should err)
    (should (string-match-p "did not answer within 1 seconds"
                            (error-message-string err)))
    (should (string-match-p "unknown is never pass"
                            (error-message-string err)))))

(provide 'test-yeah-eval-child)
;;; test-yeah-eval-child.el ends here
