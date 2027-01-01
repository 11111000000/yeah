;;; check-bash-pipefail-makes-the-code-honest.el --- piped bash commands answer the failing code -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Wave i351: 551 of 850 bash calls of the measured sessions contain a
;; pipe, and 34 of them (3.9%) end with the pattern «cmd | tail; echo
;; EXIT=$?».  The $? read the code of the LAST pipe stage, so a failed
;; left side answered success: ./scripts/dev parens 2>&1 | tail -2;
;; echo "PARENS-EXIT=$?" printed PARENS-EXIT=0 about a run of parens
;; that had failed.
;;
;; The bash tool now probes the shell once for `set -o pipefail' --
;; the answer is cached in `yeah-process-pipefail-supported', a defvar
;; the tests bind -- and prefixes the wrapped command with the option
;; when the shell supports it.  The contract this check holds:
;;
;;   * false | true answers 1 -- the failing LEFT stage is the code;
;;   * true | false answers 1 -- the failing RIGHT stage is the code;
;;   * sh -c 'exit 3' | tail -1; echo "PARENS-EXIT=$?" prints
;;     PARENS-EXIT=3 -- the code after the pipeline names the failing
;;     command;
;;   * a plain command keeps its own exit code (exit 7 answers 7);
;;   * with the support flag nil the road is today's: false | true
;;     answers 0 and the argv of the process names no prefix.
;;
;; The inverted control that bites: a copy of lib/yeah-process.el in a
;; temp directory with the pipefail prefix cut by sed at the call site
;; -- every "yeah-shell-guard--wrap (yeah-process--pipefail-command
;; command)" becomes "yeah-shell-guard--wrap command", exactly the road
;; of yesterday -- must fail the same honesty assertions in a child
;; Emacs BY ASSERTION, while the same child passes against an uncut
;; copy.  A control that passes is no control.  The cut copy still
;; loads (the sed keeps the parens), so the child answers exit 2 on a
;; load failure and the check refuses a bite that came from anything
;; but the assertion.  The original file is never written; a byte
;; comparison proves the tree still holds the code it started with.
;;
;; Exit codes: 0 -- the honest-code contract holds and the control
;; bites; 1 -- it does not.
;;
;; Control -- the pipefail prefix cut at the call site; THIS check
;; answers exit 1 (the cut copy fails the honesty child with
;; PIPEFAIL-CONTROL: false | true answered 0, not the failing stage's
;; 1); the tree is restored byte-identical (cmp-verified):
;;   cp lib/yeah-process.el /tmp/yeah-process.el.i351-backup
;;   sed -i 's/yeah-shell-guard--wrap (yeah-process--pipefail-command command)/yeah-shell-guard--wrap command/' lib/yeah-process.el
;;   ./scripts/dev check tests/checks/check-bash-pipefail-makes-the-code-honest.el
;;   cp /tmp/yeah-process.el.i351-backup lib/yeah-process.el
;;   cmp lib/yeah-process.el /tmp/yeah-process.el.i351-backup

;;; Code:

(require 'cl-lib)
(require 'yeah-process)
(require 'yeah-shell-guard)

(defconst yeah-check--lib-directory
  (file-name-directory (or (locate-library "yeah-process")
                           (error "yeah-process not on the load path")))
  "The lib directory the check runs against.")

(defconst yeah-check--child-program
  "(progn
  (condition-case load-fail
      (require 'yeah-process)
    (error
     (princ (format \"SHADOW-LOAD-FAILED: %s\\n\" (error-message-string load-fail)))
     (kill-emacs 2)))
  (let ((failures nil)
        (run (lambda (command)
               (let ((result nil))
                 (yeah-process-bash (list command 10)
                                    (lambda (value) (setq result value)))
                 (let ((deadline (+ (float-time) 20)))
                   (while (and (not result) (< (float-time) deadline))
                     (accept-process-output nil 0.02))
                   result)))))
    ;; the failing left stage of a pipeline is the exit code of the job
    (let* ((exit (plist-get (plist-get (funcall run \"false | true\")
                                       :metadata)
                            :exit)))
      (unless (= 1 (or exit -1))
        (push (format \"false | true answered %S, not the failing stage's 1\" exit)
              failures)))
    ;; the failing right stage too
    (let* ((exit (plist-get (plist-get (funcall run \"true | false\")
                                       :metadata)
                            :exit)))
      (unless (= 1 (or exit -1))
        (push (format \"true | false answered %S, not 1\" exit)
              failures)))
    ;; the PARENS pattern names the failing command, not the tail
    (let* ((content (plist-get
                     (funcall run
                              \"sh -c 'exit 3' | tail -1; echo \\\"PARENS-EXIT=$?\\\"\")
                     :content)))
      (unless (string-match-p \"PARENS-EXIT=3\" content)
        (push (format \"the PARENS pattern still lies: %S\" content)
              failures)))
    ;; a plain command keeps its own exit code
    (let* ((exit (plist-get (plist-get (funcall run \"exit 7\") :metadata)
                            :exit)))
      (unless (= 7 (or exit -1))
        (push (format \"a plain command answered %S, not 7\" exit)
              failures)))
    ;; the road of the override: support nil keeps today's behaviour
    (let* ((yeah-process-pipefail-supported nil)
           (exit (plist-get (plist-get (funcall run \"false | true\")
                                       :metadata)
                            :exit)))
      (unless (= 0 (or exit -1))
        (push (format \"with the support flag nil false | true answered %S, not today's 0\" exit)
              failures)))
    (if failures
        (progn
          (dolist (failure failures)
            (princ (format \"PIPEFAIL-CONTROL: %s\\n\" failure)))
          (kill-emacs 1))
      (princ \"PIPEFAIL-HONEST\\n\"))))
"
  "The honesty assertion a child Emacs runs against the lib it is given.
A pipeline answers the exit code of its failing stage and the code
after the pipeline names the failing command only when the bash tool
sets pipefail; under the cut copy a failing left side answers the
tail's 0, which fails this assertion.")

(defun yeah-check--file-bytes (file)
  "Return the literal bytes of FILE."
  (with-temp-buffer
    (insert-file-contents-literally file)
    (buffer-string)))

(defun yeah-check--copy-into (source target-directory cut)
  "Copy SOURCE into TARGET-DIRECTORY and return the path of the copy.
With CUT, cut the pipefail road of the copy: the call site of the wrap
keeps the guard and loses the prefix, exactly the road of yesterday."
  (let ((target (expand-file-name (file-name-nondirectory source)
                                  target-directory)))
    (copy-file source target 'ok-if-exists)
    (when cut
      (unless (zerop
               (call-process
                "sed" nil t nil
                "-i"
                "s/yeah-shell-guard--wrap (yeah-process--pipefail-command command)/yeah-shell-guard--wrap command/"
                target))
        (error "sed failed on %s" target))
      ;; the cut must have landed: the copy differs from the source now
      (when (equal (yeah-check--file-bytes target)
                   (yeah-check--file-bytes source))
        (error "the sed did not change the copy %s" target)))
    target))

(defun yeah-check--child-exit (first-directory)
  "Run the honesty child with FIRST-DIRECTORY first on the load path.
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

(let ((failures nil)
      ;; the same honesty scenario the child runs, run in this Emacs
      ;; against the real lib -- the verdict of the tree itself
      (run (lambda (command)
             (let ((result nil))
               (yeah-process-bash (list command 10)
                                  (lambda (value) (setq result value)))
               (let ((deadline (+ (float-time) 20)))
                 (while (and (not result) (< (float-time) deadline))
                   (accept-process-output nil 0.02))
                 result)))))
  ;; the failing left stage of a pipeline is the exit code of the job
  (let ((exit (plist-get (plist-get (funcall run "false | true") :metadata)
                         :exit)))
    (unless (= 1 (or exit -1))
      (push (format "false | true answered %S, not the failing stage's 1" exit)
            failures)))
  ;; the failing right stage too
  (let ((exit (plist-get (plist-get (funcall run "true | false") :metadata)
                         :exit)))
    (unless (= 1 (or exit -1))
      (push (format "true | false answered %S, not 1" exit) failures)))
  ;; the PARENS pattern names the failing command, not the tail
  (let ((content (plist-get
                  (funcall run
                           "sh -c 'exit 3' | tail -1; echo \"PARENS-EXIT=$?\"")
                  :content)))
    (unless (string-match-p "PARENS-EXIT=3" content)
      (push (format "the PARENS pattern still lies: %S" content) failures)))
  ;; a plain command keeps its own exit code
  (let ((exit (plist-get (plist-get (funcall run "exit 7") :metadata)
                         :exit)))
    (unless (= 7 (or exit -1))
      (push (format "a plain command answered %S, not 7" exit) failures)))
  ;; the road of the override: support nil keeps today's behaviour
  (let* ((yeah-process-pipefail-supported nil)
         (exit (plist-get (plist-get (funcall run "false | true") :metadata)
                          :exit)))
    (unless (= 0 (or exit -1))
      (push (format "with the support flag nil false | true answered %S, not today's 0" exit)
            failures)))
  ;; the control: the uncut copy passes the child, the cut copy fails
  ;; it by assertion, and the original file never moved.
  (let* ((workdir (make-temp-file "yeah-check-pipefail-ctl" t))
         (shadow-directory (expand-file-name "shadow" workdir))
         (pristine-directory (expand-file-name "pristine" workdir))
         (original (expand-file-name "yeah-process.el"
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
        (push (format "the control did not bite by assertion: the copy without its pipefail road did not fail the honesty child (exit %S)"
                      exit)
              failures)))
    (unless (equal (yeah-check--file-bytes original)
                   (yeah-check--file-bytes
                    (expand-file-name "yeah-process.el" pristine-directory)))
      (push "the original lib/yeah-process.el changed while the control ran"
            failures))
    (delete-directory workdir t))
  (dolist (failure failures)
    (message "pipefail-honest: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-bash-pipefail-makes-the-code-honest.el ends here
