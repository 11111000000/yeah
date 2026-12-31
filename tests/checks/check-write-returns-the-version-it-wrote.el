;;; check-write-returns-the-version-it-wrote.el --- write answers with the version of the file it wrote -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-31 created a file with `write' and
;; overwrote it in the next call; the overwrite was refused as stale
;; because `write' had returned the path and the byte count of what it
;; wrote but no version -- the only token the model ever held came
;; from a refusal, which is the defect the efficiency reading records
;; under «the tools do not return what the next call needs».  Since
;; wave i320 the metadata of a write carries `:version', the
;; model-facing text names it, and the second overwrite by the same
;; author that presents the first write's version lands.
;;
;; Exit codes: 0 -- the first write answers with the version of the
;; file it wrote and names it in the text the model reads, and the
;; second overwrite that presents that version lands with a new
;; version.  1 -- the author of a write is left without the token of
;; the next one.
;;
;; Control -- the field removed; THIS check answers exit 1 (the first
;; write answers no version, so the author of the next call is left
;; without a token); the tree is restored byte-identical
;; (cmp-verified):
;;   cp lib/yeah-edit.el /tmp/check-write-version-yeah-edit.bak
;;   sed -i '/^                       :version (yeah-version-file expanded)$/d' lib/yeah-edit.el
;;   ./scripts/dev check tests/checks/check-write-returns-the-version-it-wrote.el
;;   cp /tmp/check-write-version-yeah-edit.bak lib/yeah-edit.el

;;; Code:

(require 'cl-lib)
(require 'yeah-edit)
(require 'yeah-result)
(require 'yeah-tools)
(require 'yeah-version)

(let ((failures nil))
  ;; The registry holds the guarded edit and write, as the unit tests
  ;; build it.
  (yeah-tools-reset-for-test)
  (yeah-tools-unregister "edit")
  (yeah-tools-unregister "write")
  (dolist (spec (yeah-edit-tools))
    (yeah-tools-register spec))
  (let* ((root (make-temp-file "yeah-write-version" t))
         (path (expand-file-name "notes.txt" root))
         (first nil)
         (version nil))
    ;; The first write creates the file and answers with its version.
    (condition-case err
        (setq first (yeah-tools-call "write" (list path "first\n")))
      (error
       (push (format "the first write crashed: %S" (cdr err)) failures)))
    (unless (and first (yeah-result-success-p first))
      (push "the first write was refused or failed" failures))
    (setq version (plist-get (plist-get first :metadata) :version))
    (unless (and (stringp version) (> (length version) 0))
      (push "the write answered no version: the author of the next call is left without a token" failures))
    (unless (and version (string-equal (yeah-version-file path) version))
      (push "the version the write answered is not the version of the file on disk" failures))
    ;; The model-facing text names the version itself: a token that
    ;; only a refusal carries never reaches the next call.
    (unless (and first (string-match-p "\\[version: "
                                       (yeah-result-model-text first)))
      (push "the model-facing text of the write hides the version" failures))
    ;; The second overwrite by the same author presents that version
    ;; and lands -- the row the live session paid a refusal for.
    (let ((second nil))
      (condition-case err
          (setq second (yeah-tools-call
                        "write" (list path "second\n" t version)))
        (error
         (push (format "the second overwrite crashed: %S" (cdr err))
               failures)))
      (unless (and second (yeah-result-success-p second))
        (push "the second overwrite that presents the first write's version was refused" failures))
      (unless (equal "second\n" (with-temp-buffer
                                 (insert-file-contents path)
                                 (buffer-string)))
        (push "the second overwrite did not write what it was given" failures))
      (let ((second-version
             (plist-get (plist-get second :metadata) :version)))
        (unless (and (stringp second-version) (> (length second-version) 0))
          (push "the second overwrite answered no version" failures))
        (unless (and second-version version
                     (not (string-equal second-version version)))
          (push "the second overwrite answered the version of the first write" failures))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "write-version-check: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-write-returns-the-version-it-wrote.el ends here
