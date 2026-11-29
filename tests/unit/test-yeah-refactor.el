;;; test-yeah-refactor.el --- ERT tests for yeah-refactor -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; Tests for lib/yeah-refactor.el.  The strategies of the refactoring are
;; checked here on the text they change, and the canary of the wave checks
;; the tools on the result the model reads.

;;; Code:

(require 'ert)
(require 'yeah-refactor)
(require 'yeah-result)

(defun yeah-refactor-test--project ()
  "Return a directory with two files of Elisp and the name of the first."
  (let* ((directory (make-temp-file "yeah-refactor-test-" t))
         (first (expand-file-name "a.el" directory)))
    (with-temp-file first
      (insert "(defun old-name (x)\n"
              "  ;; old-name in a comment\n"
              "  (message \"old-name in a string\")\n"
              "  (old-name x))\n"))
    (with-temp-file (expand-file-name "b.el" directory)
      (insert "(defun other ()\n  (old-name 1))\n"))
    (cons directory first)))

(defun yeah-refactor-test--text (path)
  "Return the text of the file PATH."
  (with-temp-buffer
    (insert-file-contents path)
    (buffer-string)))

(ert-deftest yeah-refactor-occurrences-skip-strings-and-comments ()
  (let* ((project (yeah-refactor-test--project))
         (directory (car project))
         (first (cdr project)))
    (unwind-protect
        (let ((occurrences (yeah-refactor--scan-file first "old-name")))
          ;; The word occurs four times in the file: in the name of the
          ;; function, in a comment, in a string and in a call.  The
          ;; comment and the string are not code.
          (should (= 5 (length (split-string (yeah-refactor-test--text first)
                                             "old-name"))))
          (should (= 2 (length occurrences))))
      (delete-directory directory t))))

(ert-deftest yeah-refactor-rename-changes-the-code-occurrences ()
  (let* ((project (yeah-refactor-test--project))
         (directory (car project))
         (first (cdr project))
         (result (yeah-refactor--rename first "old-name" "new-name" directory))
         (content (yeah-refactor-test--text first)))
    (unwind-protect
        (progn
          (should (yeah-result-success-p result))
          (should (string-match-p "(new-name x)" content))
          (should (string-match-p ";; old-name in a comment" content))
          (should (string-match-p "\"old-name in a string\"" content)))
      (delete-directory directory t))))

(ert-deftest yeah-refactor-rename-of-an-absent-symbol-is-a-refusal ()
  (let* ((project (yeah-refactor-test--project))
         (directory (car project))
         (first (cdr project))
         (result (yeah-refactor--rename first "no-such-symbol" "other" directory)))
    (unwind-protect
        (progn
          (should-not (yeah-result-success-p result))
          (should (string-match-p "eglot" (yeah-result-model-text result)))
          (should (string-match-p "occurrences" (yeah-result-model-text result))))
      (delete-directory directory t))))

(ert-deftest yeah-refactor-format-indents-the-file ()
  (let* ((directory (make-temp-file "yeah-refactor-test-" t))
         (file (expand-file-name "messy.el" directory)))
    (unwind-protect
        (progn
          (with-temp-file file
            (insert "(defun messy (x)\n(let ((y 1))\ny))\n"))
          (let ((result (yeah-refactor--format file)))
            (should (yeah-result-success-p result))
            (should (string-match-p "  (let ((y 1))"
                                    (yeah-refactor-test--text file)))
            (should (string-match-p "indentation"
                                    (yeah-result-model-text result)))))
      (delete-directory directory t))))

(ert-deftest yeah-refactor-tools-are-registered-by-their-intent ()
  (let ((names (mapcar (lambda (spec) (plist-get spec :name))
                        (yeah-refactor-tools))))
    (should (member "rename-symbol" names))
    (should (member "format-buffer" names))))

;;; test-yeah-refactor.el ends here
