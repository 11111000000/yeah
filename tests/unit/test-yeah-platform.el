;;; test-yeah-platform.el --- tests for platform knowledge tools -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Code:

(require 'ert)
(require 'yeah-platform)

(ert-deftest yeah-platform-now-returns-utc-and-local ()
  (let* ((result (yeah-platform-now))
         (text (yeah-result-model-text result))
         (metadata (plist-get result :metadata)))
    (should (yeah-result-success-p result))
    (should (string-match-p
             "[0-9]\\{4\\}-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z"
             text))
    (should (string-match-p "local: " text))
    (should (stringp (plist-get metadata :utc)))
    (should (stringp (plist-get metadata :local)))))

(ert-deftest yeah-platform-calc-computes-exact-powers ()
  (let* ((result (yeah-platform-calc "2^100"))
         (text (yeah-result-model-text result)))
    (should (yeah-result-success-p result))
    (should (equal "1267650600228229401496703205376" text))
    (should (equal "2^100"
                   (plist-get (plist-get result :metadata) :expression)))))

(ert-deftest yeah-platform-calc-rejects-a-broken-expression ()
  (let* ((result (yeah-platform-calc "((("))
         (metadata (plist-get result :metadata)))
    (should-not (yeah-result-success-p result))
    (should (string-match-p "calc refused"
                             (plist-get result :error)))
    (should (equal "(((" (plist-get metadata :expression)))))

(ert-deftest yeah-platform-calc-rejects-too-long-input ()
  (let ((result (yeah-platform-calc (make-string 2001 ?x))))
    (should-not (yeah-result-success-p result))))

(ert-deftest yeah-platform-manual-reads-a-node ()
  (let* ((result (yeah-platform-manual "(elisp)Cons Cells"))
         (text (yeah-result-model-text result))
         (metadata (plist-get result :metadata)))
    (should (yeah-result-success-p result))
    (should (string-match-p "Cons Cells" text))
    (should (equal "elisp" (plist-get metadata :manual)))
    (should (equal "Cons Cells" (plist-get metadata :node)))))

(ert-deftest yeah-platform-manual-rejects-a-missing-node ()
  (let ((result (yeah-platform-manual "(elisp)No Such Node Exists")))
    (should-not (yeah-result-success-p result))
    (should (stringp (plist-get result :error)))))

(ert-deftest yeah-platform-manual-parses-a-bare-node-name ()
  (should (equal '("elisp" "Cons Cells")
                 (yeah-platform--parse-node "Cons Cells")))
  (should (equal '("emacs" "Buffers")
                 (yeah-platform--parse-node "(emacs)Buffers")))
  (should (equal '("elisp" "Top")
                 (yeah-platform--parse-node "(elisp)"))))

(ert-deftest yeah-platform-tools-have-expected-names ()
  (should (equal '("now" "calc" "manual")
                 (mapcar (lambda (spec) (plist-get spec :name))
                         (yeah-platform-tools)))))

(provide 'test-yeah-platform)
;;; test-yeah-platform.el ends here
