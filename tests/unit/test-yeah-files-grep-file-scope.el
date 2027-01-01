;;; test-yeah-files-grep-file-scope.el --- grep takes a file -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The grep tool refused a file path with "not a readable directory" --
;; a readable file named unreadable, and the model spent two calls on
;; the refusal (the live session of 2026-12-03, the first turn).  The
;; tool now takes a file scope, and the answer reads like the answer
;; of a directory scope.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-files)
(require 'yeah-result)

(ert-deftest yeah-files-grep-finds-matches-in-one-file ()
  "A file scope returns path:line:text matches from that file."
  (let* ((path (make-temp-file "yeah-grep" nil ".txt"))
         (_ (with-temp-buffer
              (insert "alpha\nbeta needle\n gamma\nneedle again\n")
              (write-region (point-min) (point-max) path)))
         (result (yeah-files--grep "needle" path 10))
         (text (yeah-result-model-text result)))
    (should (yeah-result-success-p result))
    (should (string-match-p "needle" text))
    (should (= (cl-count ?\n text) 1))))

(ert-deftest yeah-files-grep-says-when-a-file-has-no-matches ()
  "A file without matches answers no matches, not an error."
  (let* ((path (make-temp-file "yeah-grep" nil ".txt")))
    (with-temp-buffer
      (insert "nothing to see\n")
      (write-region (point-min) (point-max) path))
    (let ((result (yeah-files--grep "needle" path 10)))
      (should (yeah-result-success-p result))
      (should (string-match-p "No matches" (yeah-result-model-text result))))))

(ert-deftest yeah-files-grep-names-the-literal-pipe-of-a-file-with-no-matches ()
  "A file scope names a plain pipe in its empty answer too."
  (let* ((path (make-temp-file "yeah-grep" nil ".txt")))
    (with-temp-buffer
      (insert "alpha\nbeta\n")
      (write-region (point-min) (point-max) path))
    (unwind-protect
        (progn
          (let ((result (yeah-files--grep "alpha|beta" path 10)))
            (should (yeah-result-success-p result))
            (should (string-match-p "No matches"
                                    (yeah-result-model-text result)))
            (should (string-match-p "alternation is written"
                                    (yeah-result-model-text result))))
          (let ((result (yeah-files--grep "alpha\\|beta" path 10)))
            (should (string-match-p "alpha"
                                    (yeah-result-model-text result)))
            (should-not (string-match-p "plain | is a literal"
                                        (yeah-result-model-text result)))))
      (ignore-errors (delete-file path)))))

(ert-deftest yeah-files-grep-file-scope-honors-the-limit ()
  "The limit of a file scope bounds the matches and says it did."
  (let* ((path (make-temp-file "yeah-grep" nil ".txt")))
    (with-temp-buffer
      (insert "needle\nneedle\nneedle\nneedle\n")
      (write-region (point-min) (point-max) path))
    (let ((result (yeah-files--grep "needle" path 2)))
      (should (yeah-result-success-p result))
      (should (plist-get result :truncated)))))

(ert-deftest yeah-files-grep-file-scope-wraps-matches-with-their-context ()
  "A file scope answers its context too, `--' between the groups."
  (let* ((path (make-temp-file "yeah-grep" nil ".txt")))
    (with-temp-buffer
      (insert "one\ntwo\nneedle\nfour\nfive\nsix\nseven\nneedle\nnine\n")
      (write-region (point-min) (point-max) path))
    (unwind-protect
        (let* ((name (file-name-nondirectory path))
               (result (yeah-files--grep "needle" path 10 nil 1)))
          (should (yeah-result-success-p result))
          (should (equal (plist-get result :content)
                         (concat name "-2:two\n"
                                 name ":3:needle\n"
                                 name "-4:four\n"
                                 "--\n"
                                 name "-7:seven\n"
                                 name ":8:needle\n"
                                 name "-9:nine")))
          ;; the context does not lift the limit: a limited file scope
          ;; still says it stopped
          (let ((limited (yeah-files--grep "needle" path 1 nil 1)))
            (should (plist-get limited :truncated))))
      (ignore-errors (delete-file path)))))

(provide 'test-yeah-files-grep-file-scope)
;;; test-yeah-files-grep-file-scope.el ends here
