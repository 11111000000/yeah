;;; words-test.el --- the test of words.el -*- lexical-binding: t; -*-

(require 'ert)
(require 'words)

(ert-deftest words-counts-words ()
  (should (= 0 (count-words-in-string "")))
  (should (= 1 (count-words-in-string "one")))
  (should (= 3 (count-words-in-string " one two three ")))
  (should (= 4 (count-words-in-string "a\tb\nc  d"))))

(provide 'words-test)
;;; words-test.el ends here
