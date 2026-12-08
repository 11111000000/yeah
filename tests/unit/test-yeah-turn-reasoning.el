;;; test-yeah-turn-reasoning.el --- ERT tests for the bound of the reasoning -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-turn)

(ert-deftest yeah-turn-reasoning-text-passes-through ()
  "A reasoning text within the bound keeps its head and its tail."
  (let ((text "the road is short"))
    (should (equal text (yeah-turn--reasoning-text text)))))

(ert-deftest yeah-turn-reasoning-text-cuts-at-its-own-bound ()
  "A reasoning text over the bound is cut there and names the rest."
  (let* ((yeah-turn-reasoning-limit 100)
         (text (concat "HEAD" (make-string 200 ?.) "TAIL"))
         (bounded (yeah-turn--reasoning-text text)))
    (should (> (length text) 100))
    (should (string-match-p
             (format "… \\[%d characters more\\]"
                     (- (length text) 100))
             bounded))
    (should (string-prefix-p "HEAD" bounded))
    (should-not (string-match-p "TAIL" bounded))))

(ert-deftest yeah-turn-reasoning-text-honors-the-bound-of-the-operator ()
  "The operator may widen or narrow the bound of the reasoning."
  (let ((yeah-turn-reasoning-limit 10)
        (text "0123456789TAIL"))
    (should (equal "0123456789… [4 characters more]"
                   (yeah-turn--reasoning-text text)))))

(ert-deftest yeah-turn-failure-reason-keeps-its-own-bound ()
  "The bound of the reasoning does not widen the bound of a failure reason."
  (let ((text (make-string 2500 ?.)))
    (should (> (length text) yeah-turn--reason-limit))
    (should (string-match-p "… \\[500 characters more\\]"
                            (yeah-turn--reason-text text)))))

(provide 'test-yeah-turn-reasoning)
;;; test-yeah-turn-reasoning.el ends here.
