;;; check-grep-answers-its-context.el --- grep answers its context -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The measurement of 2027-01-01 (14 recent sessions, 2484 tool calls)
;; counted 170 read calls that came within three calls of a grep: the
;; model searches, then opens the file to see the surroundings.  The
;; `context' parameter of the grep tool answers the surroundings in
;; the same call, so the second call must not be needed.
;;
;; Two things are checked, the second an inverted control.
;;
;; 1. The claim: a grep with context 2 answers the neighbour lines of
;;    every match (path-line:text), the match line itself
;;    (path:line:text) and a `--' line between the groups of matches
;;    whose context windows do not touch, and context 0 still answers
;;    the flat grep of today.
;;
;; 2. The control: a copy of lib/yeah-files.el in a temp directory,
;;    with its context clamp cut by sed -- (min
;;    yeah-files--grep-max-context context) becomes (min 0 context),
;;    which clamps every context to 0 -- must fail the same assertion
;;    in a child Emacs BY ASSERTION, while the same child passes
;;    against an uncut copy.  A control that passes is no control.
;;    The original file is never written; a byte comparison proves the
;;    tree still holds the code it started with.
;;
;; Exit codes: 0 -- grep answers its context and the control bites;
;; 1 -- it does not.

;;; Code:

(require 'yeah-files)

(defconst yeah-check--lib-directory
  (file-name-directory (or (locate-library "yeah-files")
                           (error "yeah-files not on the load path")))
  "The lib directory the check runs against.")

(defconst yeah-check--child-program
  "(progn
  (require 'yeah-files)
  (let* ((root (make-temp-file \"yeah-ctx-check\" t))
         (path (expand-file-name \"a.txt\" root)))
    (with-temp-file path
      (insert \"one\\ntwo\\nneedle\\nfour\\nfive\\nsix\\nseven\\nneedle\\nnine\\n\"))
    (let ((text (plist-get (yeah-files--grep \"needle\" root nil nil 2)
                           :content)))
      (if (and (stringp text)
               (string-match-p \"a.txt-2:two\" text)
               (string-match-p \"a.txt:3:needle\" text)
               (string-match-p \"a.txt-5:five\" text)
               (string-match-p \"^--\" text)
               (string-match-p \"a.txt-9:nine\" text))
          (princ \"CONTEXT-OK\\n\")
        (princ (format \"CONTEXT-MISSING: %S\\n\" text))
        (kill-emacs 1)))))
"
  "The assertion a child Emacs runs against the lib it is given.
The flat answer of context 0 holds `a.txt:3:needle' but none of the
hyphen lines and no `--', so the assertion fails exactly when the
context leg is gone.")

(defun yeah-check--file-bytes (file)
  "Return the literal bytes of FILE."
  (with-temp-buffer
    (insert-file-contents-literally file)
    (buffer-string)))

(defun yeah-check--copy-into (source target-directory sed)
  "Copy SOURCE into TARGET-DIRECTORY and return the path of the copy.
With SED, cut the context clamp of the copy: (min 0 context) answers
0 for every context, which leaves the flat grep of today."
  (let ((target (expand-file-name (file-name-nondirectory source)
                                  target-directory)))
    (copy-file source target 'ok-if-exists)
    (when sed
      (unless (zerop
               (call-process
                "sed" nil t nil
                "-i"
                "s/(min yeah-files--grep-max-context context)/(min 0 context)/"
                target))
        (error "sed failed on %s" target))
      ;; the cut must have landed: the copy differs from the source now
      (when (equal (yeah-check--file-bytes target)
                   (yeah-check--file-bytes source))
        (error "the sed did not change the copy %s" target)))
    target))

(defun yeah-check--child-exit (first-directory)
  "Run the assertion child with FIRST-DIRECTORY first on the load path.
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

(defun yeah-check--claim-holds (root)
  "Assert the context answer of the grep over ROOT in this process.
Return the list of failures, empty when the claim holds."
  (let* ((path (expand-file-name "a.txt" root))
         (_ (with-temp-file path
              (insert "one\ntwo\nneedle\nfour\nfive\nsix\nseven\nneedle\nnine\n")))
         (text (plist-get (yeah-files--grep "needle" root nil nil 2)
                          :content))
         (failures nil))
    (unless (and (stringp text)
                 (string-match-p "a.txt-2:two\n" text)
                 (string-match-p "a.txt:3:needle\n" text)
                 (string-match-p "a.txt-5:five\n" text)
                 (string-match-p "^--\n" text)
                 (string-match-p "a.txt-9:nine\n" text))
      (push (format "the live grep did not answer its context: %S" text)
            failures))
    ;; context 0 must still answer the flat grep of today
    (let ((flat (plist-get (yeah-files--grep "needle" root nil nil 0)
                           :content)))
      (unless (equal flat "a.txt:3:needle\na.txt:8:needle\n")
        (push (format "context 0 stopped answering the flat grep: %S" flat)
              failures)))
    failures))

(let ((failures nil)
      (workdir (make-temp-file "yeah-check-grep-context" t))
      (root (make-temp-file "yeah-check-grep-fixture" t)))
  (unwind-protect
      (progn
        ;; 1. the claim, against the code of the tree
        (setq failures (yeah-check--claim-holds root))
        ;; 2. the control: the cut copy must fail by assertion
        (let* ((shadow-directory (expand-file-name "shadow" workdir))
               (pristine-directory (expand-file-name "pristine" workdir))
               (original (expand-file-name "yeah-files.el"
                                           yeah-check--lib-directory)))
          (make-directory shadow-directory t)
          (make-directory pristine-directory t)
          (yeah-check--copy-into original pristine-directory nil)
          (yeah-check--copy-into original shadow-directory t)
          ;; the same child passes against an uncut copy: the harness
          ;; of the control is not the thing that fails
          (unless (zerop (yeah-check--child-exit pristine-directory))
            (push "the control harness failed against the uncut copy: the child itself is broken, its verdict means nothing"
                  failures))
          ;; the cut copy must fail BY ASSERTION
          (let ((exit (yeah-check--child-exit shadow-directory)))
            (unless (and (integerp exit) (= exit 1))
              (push (format "the control did not bite: the copy without its context leg passed the context assertion (exit %S)"
                            exit)
                    failures)))
          ;; the tree was never touched
          (unless (equal (yeah-check--file-bytes original)
                         (yeah-check--file-bytes
                          (expand-file-name "yeah-files.el"
                                            pristine-directory)))
            (push "the original lib/yeah-files.el changed while the control ran"
                  failures))))
    (delete-directory workdir t)
    (delete-directory root t))
  (dolist (failure failures)
    (message "grep-context: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-grep-answers-its-context.el ends here
