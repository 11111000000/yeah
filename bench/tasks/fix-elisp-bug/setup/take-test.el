;;; take-test.el --- the test of take.el -*- lexical-binding: t; -*-

(require 'ert)
(require 'take)

(ert-deftest take-keeps-the-bound ()
  (should (equal '(a b) (take 2 '(a b c))))
  (should (equal '(a) (take 1 '(a b c))))
  (should (equal nil (take 0 '(a b c))))
  (should (equal '(a b c) (take 5 '(a b c)))))

(provide 'take-test)
;;; take-test.el ends here
