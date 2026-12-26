;;; test-yeah-turn-settlement.el --- when the settlement applies -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The settlement of the handoff applies from the line where the
;; kernel warns the model to wrap up: both the warning and the refusal
;; of the work batches set `yeah-turn-output-warning-given', and both
;; are roads of the same line of the budget.

;;; Code:

(require 'ert)
(require 'yeah-turn)

(ert-deftest yeah-turn-settlement-follows-the-warning ()
  "A turn the kernel warned about settles, whatever the exact tokens."
  (let ((turn (yeah-turn--make :output-warning-given t
                               :max-output 40000
                               :output-tokens 26000)))
    (should (yeah-turn--settlement-spent-p turn))))

(ert-deftest yeah-turn-settlement-waits-for-the-line ()
  "A turn below the line does not settle: the work may go on."
  (let ((turn (yeah-turn--make :output-warning-given nil
                               :max-output 40000
                               :output-tokens 26000)))
    (should-not (yeah-turn--settlement-spent-p turn)))
  (let ((turn (yeah-turn--make :output-warning-given nil
                               :max-output 40000
                               :output-tokens 39000)))
    (should (yeah-turn--settlement-spent-p turn))))

(provide 'test-yeah-turn-settlement)
;;; test-yeah-turn-settlement.el ends here
