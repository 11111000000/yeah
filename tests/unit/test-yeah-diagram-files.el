;;; test-yeah-diagram-files.el --- ERT tests for the anchors of the diagrams -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Code:

(require 'ert)
(require 'cl-lib)
(load "tests/support/yeah-diagram-files.el")

(defun yeah-diagram-test--write (root path text)
  "Write TEXT to PATH under ROOT and return the full path."
  (let ((full (expand-file-name path root)))
    (make-directory (file-name-directory full) t)
    (with-temp-buffer
      (insert text)
      (write-region (point-min) (point-max) full nil 'silent))
    full))

(ert-deftest yeah-diagram-references-parse-lines-and-names ()
  "A reference holds a file and a line or a file and a name."
  (should (equal '(("lib/a.el" 12))
                 (yeah-diagram--references-in-line "see lib/a.el:12")))
  (should (equal '(("lib/a.el" "yeah-a-run"))
                 (yeah-diagram--references-in-line "see lib/a.el:yeah-a-run")))
  (should (equal '(("lib/a.el" "yeah-a--inner"))
                 (yeah-diagram--references-in-line "see lib/a.el:yeah-a--inner"))))

(ert-deftest yeah-diagram-name-anchor-finds-the-definition ()
  "A name anchor points at the line that defines the name."
  (let ((root (make-temp-file "yeah-diagram-test" t)))
    (unwind-protect
        (let ((file (yeah-diagram-test--write
                     root "lib/a.el"
                     ";;; a.el --- one\n\n(defvar a nil)\n\n(defun a-run ()\n  nil)\n"))
              (doc (yeah-diagram-test--write root "docs/a.md" "a document\n")))
          (should (null (yeah-diagram--reference-defect
                         root "lib/a.el" "a-run")))
          (should (null (yeah-diagram--reference-defect
                         root "lib/a.el" "a")))
          (should (string-match-p
                   "defines no a-nothing"
                   (yeah-diagram--reference-defect
                    root "lib/a.el" "a-nothing")))
          (should (string-match-p
                   "a name is a name of Elisp code"
                   (yeah-diagram--reference-defect
                    root "docs/a.md" "a-run"))))
      (delete-directory root t))))

(ert-deftest yeah-diagram-line-anchor-still-checks-the-line ()
  "A line anchor keeps its old contract."
  (let ((root (make-temp-file "yeah-diagram-test" t)))
    (unwind-protect
        (progn
          (yeah-diagram-test--write
           root "lib/a.el"
           ";;; a.el --- one\n\n(defun a-run ()\n  nil)\n")
          (should (null (yeah-diagram--reference-defect root "lib/a.el" 3)))
          (should (string-match-p
                   "carries no definition"
                   (yeah-diagram--reference-defect root "lib/a.el" 1))))
      (delete-directory root t))))

(provide 'test-yeah-diagram-files)
;;; test-yeah-diagram-files.el ends here.
