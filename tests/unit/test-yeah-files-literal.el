;;; test-yeah-files-literal.el --- grep may search for the plain string -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-30 wrote `a|b' for the shell and read an
;; empty answer as absence: in an Emacs regexp the pipe is a literal
;; character and the alternation is `\\|'.  The grep tool now has a
;; literal mode: the pattern is searched as the string it is.  The
;; invalid-regexp refusal names the road.

;;; Code:

(require 'ert)
(require 'yeah-files)

(ert-deftest yeah-files-grep-literal-finds-the-plain-string ()
  "A literal search finds the two characters the shell would read."
  (let* ((root (make-temp-file "yeah-grep-literal-" t))
         (file (expand-file-name "sample.txt" root)))
    (unwind-protect
        (progn
          (with-temp-buffer
            (insert "before a|b after\n")
            (write-region (point-min) (point-max) file nil 'no-message))
          (let ((result (yeah-files--grep "a|b" file nil t)))
            (should (yeah-result-success-p result))
            (should (string-match-p "a|b" (yeah-result-model-text result)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-files-grep-invalid-regexp-names-the-literal-road ()
  "An invalid regexp is refused, and the refusal names literal true."
  (let* ((root (make-temp-file "yeah-grep-invalid-" t))
         (file (expand-file-name "sample.txt" root)))
    (unwind-protect
        (progn
          (with-temp-buffer
            (insert "sample\n")
            (write-region (point-min) (point-max) file nil 'no-message))
          (let ((result (yeah-files--grep "[" file)))
            (should-not (yeah-result-success-p result))
            (should (string-match-p "literal true"
                                    (yeah-result-model-text result)))))
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-files-literal)
;;; test-yeah-files-literal.el ends here
