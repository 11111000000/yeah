;;; check-grep-names-what-it-skipped.el --- a grep names what it did not search -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The rehearsal of wave i321 (the delivery-health reread) hit the
;; defect this check holds: a directory grep over one huge log and
;; one small file answered a bare «No matches» -- the file the search
;; never saw was named nowhere, and the session read a bounded answer
;; as the absence of the needle.
;;
;; Since this wave the per-file skip reasons are counted over the
;; walk, the counts ride the metadata
;; (:skipped-files/:skipped-size/:skipped-binary/:skipped-unreadable)
;; and the note built by `yeah-files--grep-skip-note' rides the text
;; the model reads -- but only when the coverage was not whole: a
;; search that saw every file answers exactly as before.
;;
;; The inverted control that bites: load a shadow copy of
;; lib/yeah-files.el ahead of lib/ with the note inverted out -- the
;; three edits: delete the line that reads "(or skip-note", flatten
;; the "(concat (mapconcat ...))" wrapper back to "(mapconcat ...)",
;; delete the "skip-note" line of the no-match branch; check-parens
;; clean) -- and run this check against it.  Every assertion of the
;; first scenario fails and the check answers exit 1.  On the tree it
;; answers exit 0.
;;
;; Exit codes: 0 -- the note rides every bounded answer and whole
;; coverage stays silent; 1 -- it does not.

;;; Code:

(require 'yeah-files)

(defconst yeah-check--needle "needle-i321"
  "The needle the scenarios search for.")

(defun yeah-check--write (path content)
  "Write CONTENT to PATH, silently."
  (with-temp-buffer
    (insert content)
    (write-region (point-min) (point-max) path nil 'silent)))

(let ((failures nil))
  ;; A directory search past a file names the skips in the text and
  ;; the metadata.
  (let* ((root (make-temp-file "yeah-check-skip" t))
         (small (expand-file-name "small.txt" root))
         (big (expand-file-name "big.log" root))
         (bin (expand-file-name "blob.bin" root))
         (result nil)
         (metadata nil))
    (yeah-check--write small (format "first line\nhas %s inside\n" yeah-check--needle))
    (yeah-check--write big (make-string 200 ?x))
    (yeah-check--write bin (concat "no needle here \0 binary\n"))
    (let ((yeah-files--grep-max-file-size 64))
      (condition-case err
          (setq result (yeah-files--grep yeah-check--needle root)
                metadata (plist-get result :metadata))
        (error
         (push (format "the skip grep crashed: %S" (cdr err))
               failures))))
    (unless (and result (eq t (plist-get result :ok)))
      (push "the skip grep did not answer ok" failures))
    (unless (and metadata
                 (= 2 (or (plist-get metadata :skipped-files) 0)))
      (push "the metadata does not count 2 skipped files" failures))
    (unless (and metadata
                 (= 1 (or (plist-get metadata :skipped-size) 0)))
      (push "the metadata does not count 1 size skip" failures))
    (unless (and metadata
                 (= 1 (or (plist-get metadata :skipped-binary) 0)))
      (push "the metadata does not count 1 binary skip" failures))
    (unless (and metadata
                 (= 0 (or (plist-get metadata :skipped-unreadable) 0)))
      (push "the metadata counts an unreadable skip there is none of" failures))
    (unless (and (stringp (plist-get result :content))
                 (string-match-p
                  "(2 files skipped and not searched: 1 past the size bound of 64 bytes (yeah-files--grep-max-file-size), 1 binary, 0 unreadable)"
                  (plist-get result :content)))
      (push "the answer does not name both skipped files with their reasons" failures))
    (unless (and (stringp (plist-get result :content))
                 (string-match-p yeah-check--needle
                                 (plist-get result :content)))
      (push "the answer lost the hit it did search" failures))
    (ignore-errors (delete-directory root t)))
  ;; A search with whole coverage stays silent.
  (let* ((root (make-temp-file "yeah-check-whole" t))
         (small (expand-file-name "only.txt" root))
         (result nil)
         (metadata nil))
    (yeah-check--write small (format "holds %s alone\n" yeah-check--needle))
    (let ((yeah-files--grep-max-file-size 64))
      (condition-case err
          (setq result (yeah-files--grep yeah-check--needle root)
                metadata (plist-get result :metadata))
        (error
         (push (format "the whole-coverage grep crashed: %S" (cdr err))
               failures))))
    (unless (and metadata (not (plist-get metadata :skipped-files)))
      (push "the metadata counts skips on a whole coverage" failures))
    (unless (and (stringp (plist-get result :content))
                 (not (string-match-p "skipped" (plist-get result :content))))
      (push "the answer names a skip on a whole coverage" failures))
    (ignore-errors (delete-directory root t)))
  ;; The single-file scope names its skip, with its reason.
  (let* ((root (make-temp-file "yeah-check-one" t))
         (big (expand-file-name "huge.log" root))
         (result nil)
         (metadata nil))
    (yeah-check--write big (make-string 200 ?x))
    (let ((yeah-files--grep-max-file-size 64))
      (condition-case err
          (setq result (yeah-files--grep yeah-check--needle big)
                metadata (plist-get result :metadata))
        (error
         (push (format "the file-scope grep crashed: %S" (cdr err))
               failures))))
    (unless (and metadata
                 (= 1 (or (plist-get metadata :skipped-files) 0))
                 (eq 'size (plist-get metadata :skipped-reason)))
      (push "the file scope does not name its size skip" failures))
    (unless (and (stringp (plist-get result :content))
                 (string-match-p
                  "The file was not searched: the file is 200 bytes, past the grep file bound of 64 bytes"
                  (plist-get result :content)))
      (push "the file-scope answer does not name the bound and the size" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "grep-skips: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-grep-names-what-it-skipped.el ends here
