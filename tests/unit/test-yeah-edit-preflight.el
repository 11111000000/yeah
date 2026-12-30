;;; test-yeah-edit-preflight.el --- write and edit name the missing parent -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; A write into a directory that does not exist used to fail in the
;; write-region with a message about the file; the model then retried the
;; same path.  The preflight names the parent directory and the path
;; before anything is written.

;;; Code:

(require 'ert)
(require 'yeah-edit)

(ert-deftest yeah-edit-write-names-the-missing-parent ()
  "A write into a missing directory is refused with the parent named."
  (let ((result (yeah-edit--write "/nonexistent-yeah-dir/file.txt" "x")))
    (should-not (yeah-result-success-p result))
    (should (string-match-p "parent directory"
                            (yeah-result-model-text result)))))

(ert-deftest yeah-edit-edit-names-the-missing-parent ()
  "An edit of a file in a missing directory is refused with the parent."
  (let ((result (yeah-edit--edit "/nonexistent-yeah-dir/file.txt" "a" "b")))
    (should-not (yeah-result-success-p result))
    (should (string-match-p "parent directory"
                            (yeah-result-model-text result)))))

(provide 'test-yeah-edit-preflight)
;;; test-yeah-edit-preflight.el ends here
