;;; test-yeah-files-dir.el --- directory refusals of the file tools -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The live runs of 2026-12-15 (live-task-driver, live-task-4-spent)
;; lost calls to "not a readable directory: /home/az/.paseo/worktrees/
;; live-driver" on a path the agent was working in: both checks of
;; `yeah-files--canonical-directory' raised the same text, so the
;; message could not say which check fell or why, and a relative
;; directory was joined without `expand-file-name', producing a path
;; with the slash missing.  These tests pin the behaviour: an existing
;; directory passes in every spelling, and each refusal names which
;; check fell -- and both paths when the canonical one differs from
;; the one the caller passed.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-files)
(require 'yeah-result)

(ert-deftest yeah-files-dir-glob-accepts-an-existing-directory ()
  "An existing directory passes without a trailing slash."
  (let* ((root (make-temp-file "yeah-files-dir-" t))
         (path (expand-file-name "file.txt" root)))
    (unwind-protect
        (progn
          (write-region "needle\n" nil path nil 'silent)
          (let ((result (yeah-files--glob "txt" root 100)))
            (should (yeah-result-success-p result))
            (should (string-match-p "file\\.txt"
                                    (yeah-result-model-text result))))
          ;; The same through grep, the tool the live runs saw fail.
          (let ((result (yeah-files--grep-directory "needle" root 10)))
            (should (yeah-result-success-p result))
            (should (string-match-p "needle"
                                    (yeah-result-model-text result)))))
      (delete-directory root t))))

(ert-deftest yeah-files-dir-nonexistent-says-which-check-fell ()
  "A missing directory answers \"does not exist\", not the old ambiguous text."
  (let* ((root (make-temp-file "yeah-files-dir-" t))
         (missing (expand-file-name "nope" root)))
    (unwind-protect
        (let ((result (yeah-files--glob "txt" missing 100)))
          (should-not (yeah-result-success-p result))
          (let ((message (plist-get result :error)))
            (should (string-match-p "does not exist" message))
            (should (string-match-p (regexp-quote missing) message))
            (should-not (string-match-p "not a readable directory" message))))
      (delete-directory root t))))

(ert-deftest yeah-files-dir-unreadable-says-which-check-fell ()
  "An unreadable directory answers \"is not readable\", distinct from missing."
  (let* ((root (make-temp-file "yeah-files-dir-" t))
         (locked (expand-file-name "locked" root)))
    (unwind-protect
        (progn
          (make-directory locked t)
          (set-file-modes locked 0)
          (let ((result (yeah-files--grep-directory "needle" locked 10)))
            (should-not (yeah-result-success-p result))
            (let ((message (plist-get result :error)))
              (should (string-match-p "is not readable" message))
              (should-not (string-match-p "does not exist" message)))))
      (set-file-modes locked 448)
      (delete-directory root t))))

(ert-deftest yeah-files-dir-file-as-directory-says-which-check-fell ()
  "A file where a directory is asked answers \"not a directory\"."
  (let* ((root (make-temp-file "yeah-files-dir-" t))
         (path (expand-file-name "file.txt" root)))
    (unwind-protect
        (progn
          (write-region "x\n" nil path nil 'silent)
          (let ((result (yeah-files--glob "txt" path 100)))
            (should-not (yeah-result-success-p result))
            (let ((message (plist-get result :error)))
              (should (string-match-p "is not a directory" message))
              (should (string-match-p (regexp-quote path) message)))))
      (delete-directory root t))))

(ert-deftest yeah-files-dir-dangling-symlink-names-both-paths ()
  "A symlink whose target is gone answers \"does not exist\" with both paths."
  (let* ((root (make-temp-file "yeah-files-dir-" t))
         (target (expand-file-name "gone" root))
         (link (expand-file-name "link" root)))
    (unwind-protect
        (progn
          (make-symbolic-link target link)
          (let ((result (yeah-files--glob "txt" link 100)))
            (should-not (yeah-result-success-p result))
            (let ((message (plist-get result :error)))
              (should (string-match-p "does not exist" message))
              ;; The refusal names the target the symlink resolves to
              ;; and the link the caller typed.
              (should (string-match-p (regexp-quote target) message))
              (should (string-match-p (regexp-quote link) message)))))
      (ignore-errors (delete-file link))
      (delete-directory root t))))

(ert-deftest yeah-files-dir-relative-path-resolves-against-default-directory ()
  "A relative directory is joined against `default-directory', not mangled."
  (let* ((root (make-temp-file "yeah-files-dir-" t))
         (sub (progn (make-directory (expand-file-name "sub" root) t)
                     (expand-file-name "sub" root)))
         (path (expand-file-name "file.txt" sub)))
    (unwind-protect
        (let ((default-directory (file-name-as-directory root)))
          (write-region "needle\n" nil path nil 'silent)
          ;; Before the fix the bare name was canonicalized with the
          ;; slash missing ("ROOTsub"), and an existing directory was
          ;; refused as missing.
          (let ((result (yeah-files--glob "txt" "sub" 100)))
            (should (yeah-result-success-p result))
            (should (string-match-p "file\\.txt"
                                    (yeah-result-model-text result)))))
      (delete-directory root t))))

(ert-deftest yeah-files-dir-nil-takes-default-directory ()
  "A nil directory means `default-directory' and works there."
  (let* ((root (make-temp-file "yeah-files-dir-" t))
         (path (expand-file-name "file.txt" root)))
    (unwind-protect
        (let ((default-directory (file-name-as-directory root)))
          (write-region "needle\n" nil path nil 'silent)
          (let ((result (yeah-files--glob "txt" nil 100)))
            (should (yeah-result-success-p result))
            (should (string-match-p "file\\.txt"
                                    (yeah-result-model-text result)))))
      (delete-directory root t))))

(ert-deftest yeah-files-dir-refusal-names-the-path-the-caller-passed ()
  "When the canonical path differs from the passed one, both are named."
  (let ((default-directory "/tmp"))
    ;; A relative path that does not exist: the canonical name is the
    ;; absolute join, the passed name is the bare word, and the refusal
    ;; shows both so the model can see what it typed and where it landed.
    (let ((result (yeah-files--glob "txt" "yeah-files-dir-nope" 100)))
      (should-not (yeah-result-success-p result))
      (let ((message (plist-get result :error)))
        (should (string-match-p "does not exist" message))
        (should (string-match-p (regexp-quote
                                 (expand-file-name "yeah-files-dir-nope"
                                                   default-directory))
                                message))
        (should (string-match-p (regexp-quote "yeah-files-dir-nope") message))
        (should (string-match-p "the tool received" message))))))

(provide 'test-yeah-files-dir)
;;; test-yeah-files-dir.el ends here
