;;; check-the-recorder-arms-where-it-was-asked.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The history must exist before the first error, and the privacy
;; must survive it.  The run arms the recorder for its own length --
;; a real run, a real turn, the arm observed from inside the
;; transport -- and disarms it when the turn is over.  The
;; environment's standing arm is the operator's opt-in: the runs
;; that come and go around it do not eat it.

;; Controls:
;;   sed -i 's/(yeah-debug--arm-for-run)/(ignore)/' lib/yeah-run.el
;; turns the run part red; the sed that removes the getenv of
;; YEAH_DEBUG_RECORD turns the environment part red.

;;; Code:

(require 'cl-lib)
(require 'yeah-debug)
(require 'yeah-perm)
(require 'yeah-run)
(require 'yeah-session)

(let* ((home (make-temp-file "yeah-debrief-arm" t))
       (default-directory (file-name-as-directory home))
       (yeah-data-home home)
       (yeah-debug-directory (expand-file-name "debug" home))
       (session (yeah-session-open "arm" home))
       (during-run nil)
       (after-run nil)
       (failures nil))
  (setenv "YEAH_DEBUG_RECORD" nil)
  (let ((context
         (yeah-run-context-create
          :placement 'batch
          :session session
          :transport
          (lambda (_prompt callback)
            (push (format "armed=%S origin=%S"
                          yeah-debug--armed yeah-debug--armed-origin)
                  during-run)
            (funcall callback "the answer"))
          :max-nudges 0
          :rules (list (yeah-perm-rule-make "read" "*" 'allow)))))
    (yeah-run-context-start context "the task"))
  (setq after-run (format "armed=%S origin=%S depth=%d"
                          yeah-debug--armed yeah-debug--armed-origin
                          yeah-debug--run-depth))
  (unless (string= "armed=t origin=run" (car (last during-run)))
    (push (format "inside the run the recorder was %s, not armed by the run"
                  (car (last during-run)))
          failures))
  (unless (string-match-p "armed=nil" after-run)
    (push (format "after the run the recorder was %s" after-run)
          failures))
  ;; The standing arm of the environment survives the runs.
  (setenv "YEAH_DEBUG_RECORD" "1")
  (unwind-protect
      (progn
        (unless (yeah-debug-maybe-arm-from-environment)
          (push "the environment did not arm the recorder" failures))
        (unless (eq yeah-debug--armed-origin 'env)
          (push (format "the origin is %S, not env"
                        yeah-debug--armed-origin)
                failures))
        (let ((context
               (yeah-run-context-create
                :placement 'batch
                :session session
                :transport
                (lambda (_prompt callback)
                  (funcall callback "the second answer"))
                :max-nudges 0
                :rules (list (yeah-perm-rule-make "read" "*" 'allow)))))
          (yeah-run-context-start context "the second task"))
        (unless (and yeah-debug--armed
                     (eq yeah-debug--armed-origin 'env))
          (push (format
                 "the run ate the standing arm: armed=%S origin=%S"
                 yeah-debug--armed yeah-debug--armed-origin)
                failures)))
    (setenv "YEAH_DEBUG_RECORD" nil)
    (ignore-errors (yeah-debug-record-off))
    (setq yeah-debug--run-depth 0))
  (dolist (failure failures)
    (message "debrief-arm: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-recorder-arms-where-it-was-asked.el ends here
