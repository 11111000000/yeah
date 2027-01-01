;;; check-batch-edit-applies-or-refuses-whole.el --- batch edits apply whole or refuse whole -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; L7 of docs/AGENT-EFFICIENCY-PLAN.md: 31% of the file-changing calls
;; of the measured sessions were an immediate repeat edit of the same
;; file.  The `edit' tool now carries an optional plural form `edits'
;; -- an array of [old_str, new_str] pairs -- that applies whole or
;; refuses whole.
;;
;; The contract this check holds:
;;
;;   * the pairs apply in order against one read of the file, each
;;     pair matching against the text the pairs before it left; the
;;     success carries :version+:tick and a diff of the whole change
;;     in the text the model reads;
;;   * a pair that fails to match refuses the WHOLE batch: the file
;;     keeps its text, the refusal names the failing pair by index
;;     (batch pair N of M) and carries :version+:tick -- the same
;;     fields a stale refusal carries;
;;   * retry_version works exactly as today: one safe retry
;;     re-presenting the refused version applies the WHOLE batch
;;     against the file as it is now; a second stale failure is
;;     refused as before, and the retry is spent;
;;   * an empty edits array is refused by name, and a call that names
;;     edits and old_str together is refused by name.
;;
;; The inverted control that bites: a copy of lib/yeah-edit.el in a
;; temp directory with the atomicity cut by sed -- every
;; "(signal 'yeah-edit-batch-miss" becomes "(ignore", which turns a
;; pair that fails to match into a silently skipped pair -- must fail
;; the same atomicity assertion in a child Emacs BY ASSERTION, while
;; the same child passes against an uncut copy.  A control that
;; passes is no control.  The cut copy still loads (the sed keeps the
;; parens), so the child answers exit 2 on a load failure and the
;; check refuses a bite that came from anything but the assertion.
;; The original file is never written; a byte comparison proves the
;; tree still holds the code it started with.
;;
;; Exit codes: 0 -- the batch contract holds and the control bites;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-edit)
(require 'yeah-result)
(require 'yeah-tools)
(require 'yeah-version)

;; The registry the way the unit tests hold it: the edit and write
;; tools alone, nothing else of the catalog around them.
(yeah-tools-reset-for-test)
(yeah-tools-unregister "edit")
(yeah-tools-unregister "write")
(dolist (spec (yeah-edit-tools))
  (yeah-tools-register spec))

(defconst yeah-check--lib-directory
  (file-name-directory (or (locate-library "yeah-edit")
                           (error "yeah-edit not on the load path")))
  "The lib directory the check runs against.")

(defconst yeah-check--child-program
  "(progn
  (condition-case load-fail
      (require 'yeah-edit)
    (error
     (princ (format \"SHADOW-LOAD-FAILED: %s\\n\" (error-message-string load-fail)))
     (kill-emacs 2)))
  (let* ((path (make-temp-file \"yeah-batch-ctl-\" nil \".txt\"))
         (result nil)
         (failures nil))
    (with-temp-file path (insert \"alpha beta gamma\"))
    (setq result (yeah-edit--edit path nil nil nil nil nil nil
                                  (vector (vector \"alpha\" \"ALPHA\")
                                          (vector \"no-such-needle\" \"x\")
                                          (vector \"gamma\" \"GAMMA\"))))
    (when (yeah-result-success-p result)
      (push \"the batch applied although its second pair cannot match\" failures))
    (unless (and (stringp (plist-get result :error))
                 (string-match-p \"batch pair 2 of 3\" (plist-get result :error)))
      (push (format \"the refusal does not name pair 2 of 3: %S\"
                    (plist-get result :error))
            failures))
    (let ((meta (plist-get result :metadata)))
      (unless (= 2 (or (plist-get meta :pair) 0))
        (push \"the refusal does not carry :pair 2\" failures))
      (unless (and (stringp (plist-get meta :version))
                   (integerp (plist-get meta :tick)))
        (push \"the refusal does not carry :version+:tick\" failures)))
    (let ((disk (with-temp-buffer (insert-file-contents path) (buffer-string))))
      (unless (equal disk \"alpha beta gamma\")
        (push (format \"the refused batch changed the file: %S\" disk) failures)))
    (if failures
        (progn
          (dolist (failure failures)
            (princ (format \"BATCH-CONTROL: %s\\n\" failure)))
          (kill-emacs 1))
      (princ \"ATOMICITY-OK\\n\"))))
"
  "The atomicity assertion a child Emacs runs against the lib it is given.
The batch applies whole or refuses whole only when a pair that cannot
match refuses the batch with its index and leaves the file alone;
under the cut copy the pair is skipped and the batch answers success,
which fails this assertion.")

(defun yeah-check--file-contents (path)
  "Return PATH decoded as UTF-8."
  (with-temp-buffer
    (let ((coding-system-for-read 'utf-8))
      (insert-file-contents path))
    (buffer-string)))

(defun yeah-check--file-bytes (file)
  "Return the literal bytes of FILE."
  (with-temp-buffer
    (insert-file-contents-literally file)
    (buffer-string)))

(defun yeah-check--copy-into (source target-directory cut)
  "Copy SOURCE into TARGET-DIRECTORY and return the path of the copy.
With CUT, cut the atomicity of the copy: every \"(signal
'yeah-edit-batch-miss\" becomes \"(ignore\", which turns a pair that
fails to match into a silently skipped pair."
  (let ((target (expand-file-name (file-name-nondirectory source)
                                  target-directory)))
    (copy-file source target 'ok-if-exists)
    (when cut
      (unless (zerop
               (call-process
                "sed" nil t nil
                "-i"
                "s/(signal 'yeah-edit-batch-miss/(ignore/"
                target))
        (error "sed failed on %s" target))
      ;; the cut must have landed: the copy differs from the source now
      (when (equal (yeah-check--file-bytes target)
                   (yeah-check--file-bytes source))
        (error "the sed did not change the copy %s" target)))
    target))

(defun yeah-check--child-exit (first-directory)
  "Run the atomicity child with FIRST-DIRECTORY first on the load path.
The real lib directory follows, so the child sees the copy under test
and the rest of the lib behind it.  Return the exit code of the child."
  (let ((exit nil))
    (with-temp-buffer
      (setq exit
            (call-process
             (concat invocation-directory invocation-name)
             nil t nil
             "-Q" "--batch"
             "-L" first-directory
             "-L" yeah-check--lib-directory
             "--eval" yeah-check--child-program)))
    exit))

(let ((failures nil))
  ;; 1. the batch applies all pairs in order and the answer carries the
  ;;    version, the tick and the diff of the whole change.
  (let* ((path (make-temp-file "yeah-check-batch-ok-" nil ".txt"))
         (result nil))
    (with-temp-file path (insert "one two three\n"))
    (setq result
          (yeah-edit--edit path nil nil nil nil nil nil
                           (vector (vector "two" "TWO")
                                   (vector "TWO" "deux")
                                   (vector "deux" "2"))))
    (unless (yeah-result-success-p result)
      (push (format "the batch did not apply: %S" (plist-get result :error))
            failures))
    (unless (equal (yeah-check--file-contents path) "one 2 three\n")
      (push (format "the batch did not apply the pairs in order: %S"
                    (yeah-check--file-contents path))
            failures))
    (let ((meta (plist-get result :metadata))
          (text (plist-get result :content)))
      (unless (= 3 (or (plist-get meta :changed) 0))
        (push "the success does not count 3 changed occurrences" failures))
      (unless (plist-get meta :saved)
        (push "the success does not say it saved the file" failures))
      (unless (and (stringp (plist-get meta :version))
                   (integerp (plist-get meta :tick)))
        (push "the success does not carry :version+:tick" failures))
      (unless (and (stringp text)
                   (string-match-p "@@" text)
                   (string-match-p "-one two three" text)
                   (string-match-p "\\+one 2 three" text))
        (push (format "the success text does not carry the diff: %S" text)
              failures)))
    (delete-file path))
  (let* ((path (make-temp-file "yeah-check-batch-miss-" nil ".txt"))
         (edits (vector (vector "alpha" "ALPHA")
                        (vector "no-such-needle" "x")
                        (vector "gamma" "GAMMA")))
         (refused nil))
    (with-temp-file path (insert "alpha beta gamma"))
    (setq refused (yeah-edit--edit path nil nil nil nil nil nil edits))
    (unless (and (not (yeah-result-success-p refused))
                 (string-match-p
                  "batch pair 2 of 3" (or (plist-get refused :error) "")))
      (push (format "the miss did not refuse the whole batch by name: %S"
                    (plist-get refused :error))
            failures))
    (let ((meta (plist-get refused :metadata)))
      (unless (= 2 (or (plist-get meta :pair) 0))
        (push "the refusal does not carry :pair 2" failures))
      (unless (= 3 (or (plist-get meta :pairs) 0))
        (push "the refusal does not carry :pairs 3" failures))
      (unless (= 0 (or (plist-get meta :changed) -1))
        (push "the refusal does not say nothing was applied" failures))
      (unless (and (stringp (plist-get meta :version))
                   (integerp (plist-get meta :tick)))
        (push "the refusal does not carry :version+:tick" failures))
      (let* ((version (plist-get meta :version))
             ;; the retry re-presents the refused version with the
             ;; impossible pair fixed: the whole corrected batch
             ;; applies against the file as it is now, without a
             ;; fresh read
             (fixed (vector (vector "alpha" "ALPHA")
                            (vector "gamma" "GAMMA")))
             (retried (yeah-edit--edit path nil nil nil nil nil version
                                       fixed)))
        (unless (yeah-result-success-p retried)
          (push (format "the whole batch did not land on the retry: %S"
                        (plist-get retried :error))
                failures))
        (unless (equal (yeah-check--file-contents path)
                       "ALPHA beta GAMMA")
          (push (format "the retry did not apply the whole batch: %S"
                        (yeah-check--file-contents path))
                failures))
        (unless (plist-get (plist-get retried :metadata) :retry)
          (push "the landing retry does not say :retry" failures))
        (let ((second (yeah-edit--edit path nil nil nil nil nil version
                                       edits)))
          (unless (and (not (yeah-result-success-p second))
                       (string-match-p
                        "the retry is spent"
                        (or (plist-get second :error) "")))
            (push (format "the spent retry was not refused by name: %S"
                          (plist-get second :error))
                  failures))
          (unless (equal (yeah-check--file-contents path)
                         "ALPHA beta GAMMA")
            (push "the spent retry changed the file" failures)))))
    (delete-file path))
  (let* ((path (make-temp-file "yeah-check-batch-empty-" nil ".txt"))
         (refused nil))
    (with-temp-file path (insert "one two"))
    (setq refused (yeah-edit--edit path nil nil nil nil nil nil []))
    (unless (and (not (yeah-result-success-p refused))
                 (string-match-p
                  "nonempty array"
                  (or (plist-get refused :error) "")))
      (push (format "the empty edits array was not refused by name: %S"
                    (plist-get refused :error))
            failures))
    (unless (equal (yeah-check--file-contents path) "one two")
      (push "the empty batch changed the file" failures))
    (delete-file path))
  (let* ((path (make-temp-file "yeah-check-batch-both-" nil ".txt"))
         (refused nil))
    (with-temp-file path (insert "one two"))
    (setq refused (yeah-tools-call
                   "edit"
                   (list path "two" "deux" nil nil nil nil
                         (list (list "one" "1")))))
    (unless (and (not (yeah-result-success-p refused))
                 (string-match-p
                  "not both" (or (plist-get refused :error) "")))
      (push (format "a call naming both forms was not refused: %S"
                    (plist-get refused :error))
            failures))
    (unless (equal (yeah-check--file-contents path) "one two")
      (push "a refused call changed the file" failures))
    (delete-file path))
  (let* ((workdir (make-temp-file "yeah-check-batch-ctl" t))
         (shadow-directory (expand-file-name "shadow" workdir))
         (pristine-directory (expand-file-name "pristine" workdir))
         (original (expand-file-name "yeah-edit.el"
                                     yeah-check--lib-directory)))
    (make-directory shadow-directory t)
    (make-directory pristine-directory t)
    (yeah-check--copy-into original pristine-directory nil)
    (yeah-check--copy-into original shadow-directory t)
    (unless (zerop (yeah-check--child-exit pristine-directory))
      (push "the control harness failed against the uncut copy: the child itself is broken, its verdict means nothing"
            failures))
    (let ((exit (yeah-check--child-exit shadow-directory)))
      (unless (and (integerp exit) (= exit 1))
        (push (format "the control did not bite by assertion: the copy without its atomicity did not fail the atomicity child (exit %S)"
                      exit)
              failures)))
    (unless (equal (yeah-check--file-bytes original)
                   (yeah-check--file-bytes
                    (expand-file-name "yeah-edit.el" pristine-directory)))
      (push "the original lib/yeah-edit.el changed while the control ran"
            failures))
    (delete-directory workdir t))
  (dolist (failure failures)
    (message "batch-whole: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-batch-edit-applies-or-refuses-whole.el ends here
