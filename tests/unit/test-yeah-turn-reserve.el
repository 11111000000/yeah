;;; test-yeah-turn-reserve.el --- the reserve keeps the delivery funded -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The owner decided on 2026-12-17 (§18.5) that the answer must fit the
;; budget the work left behind: the work of the run -- every tool batch
;; that is not `finish' or `handoff' -- stands on the work line (the
;; budget minus the delivery reserve), and the tokens behind the line
;; belong to the delivery.  The floor keeps a small budget honest.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-turn)

(ert-deftest yeah-turn-reserve-line-is-the-budget-minus-the-share ()
  "The work line sits under the budget by the reserve the owner set."
  (let ((turn (yeah-turn--make :max-output 32768)))
    (should (= (yeah-turn--work-budget turn) 26214))
    (should (= (yeah-turn--delivery-reserve turn) 6554))))

(ert-deftest yeah-turn-reserve-floor-holds-a-small-budget ()
  "A small budget keeps the floor: the reserve is never under it."
  (let ((turn (yeah-turn--make :max-output 8192)))
    (should (= (yeah-turn--delivery-reserve turn) 4096))
    (should (= (yeah-turn--work-budget turn) 4096))))

(ert-deftest yeah-turn-reserve-refuses-work-at-the-line ()
  "A work batch past the work line is refused; a `finish' batch passes it."
  (let ((turn (yeah-turn--make :max-output 100)))
    ;; 20% of 100 = 20; the floor lifts the reserve to 4096 -- use a
    ;; budget where the share wins over the floor.
    (setf (yeah-turn-max-output turn) 32768)
    (setf (yeah-turn-output-tokens turn) 26213)
    (should-not (yeah-turn--output-budget-spent-p
                 turn (list (list (list :name "read") nil))))
    (setf (yeah-turn-output-tokens turn) 26215)
    (should (yeah-turn--output-budget-spent-p
             turn (list (list (list :name "read") nil))))
    ;; The exit is not bound by this budget at all (wave i296).
    (should-not (yeah-turn--output-budget-spent-p
                 turn (list (list (list :name "finish") nil))))))

(ert-deftest yeah-turn-reserve-exit-never-refused-over-the-full-budget ()
  "The output budget never refuses the exit, even over the full budget.
The live trap of 2026-12-29: the exit batch was measured against the
full `max-output', so once the delivery itself pushed the settled
tokens past the cap -- 36671 of 32768 -- the exit was refused by the
very budget that owes the end its road.  Wave i296 exempts a batch
carrying `finish' or `handoff' unconditionally, exactly as the budgets
of the calls and of the session ceiling do; a work batch at the same
tokens stands on the work line and is spent, and nil calls -- the
settlement scan -- still measure the work line."
  (let ((turn (yeah-turn--make :max-output 32768)))
    (setf (yeah-turn-output-tokens turn) 36671)
    (should-not (yeah-turn--output-budget-spent-p
                 turn (list (list (list :name "finish") nil))))
    (should-not (yeah-turn--output-budget-spent-p
                 turn (list (list (list :name "handoff") nil))))
    (should (yeah-turn--output-budget-spent-p
             turn (list (list (list :name "read") nil))))
    (should (yeah-turn--output-budget-spent-p turn nil))))

(ert-deftest yeah-turn-reserve-zero-is-the-old-road ()
  "A reserve of zero restores the road the kernel owned before."
  (let ((turn (yeah-turn--make :max-output 32768))
        (yeah-turn-output-delivery-reserve-fraction 0))
    (should (= (yeah-turn--work-budget turn) 32768))
    (setf (yeah-turn-output-tokens turn) 32768)
    (should (yeah-turn--output-budget-spent-p
             turn (list (list (list :name "read") nil))))))

(provide 'test-yeah-turn-reserve)
;;; test-yeah-turn-reserve.el ends here
