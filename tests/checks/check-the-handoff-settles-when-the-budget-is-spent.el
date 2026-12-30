;;; check-the-handoff-settles-when-the-budget-is-spent.el --- the chain survives -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live session of 2026-12-19 (session-2-4c26fe, turn 4) died the
;; death this check closes: the handoff came back from the validator
;; with "next_step 1578 > 1024 (cut 554); next_step names the file
;; /tmp/probe3.el and it does not exist", the model had no budget to
;; fix anything, and the run died unfinished -- the chain lost the
;; wave it carried (wave i175 named the gap, the owner ordered the
;; settlement).
;;
;; The settlement the owner chose for an oversized state on
;; 2026-12-17 (docs/PLAN.md \u00a718.5) covers the next step at the spent
;; budget: the kernel compacts the field into the file the kernel
;; wrote, names the files that were never written honestly in the
;; state, and the handoff settles.  Without the spent budget the
;; refusals stand -- the model fixes them while it can.
;;
;; Checked here on the tool itself, with the dispatcher's dynamic
;; bound by hand and the dump directory pointed at a temporary tree
;; the check owns:
;;
;; 1. at the spent budget a fat next step (1100 characters) that
;;    names a /tmp file that does not exist settles: no error, and
;;    the kernel's dump file holds the full next step -- the chain
;;    survives with every word of it;
;; 2. without the spent budget the same call is refused, by name --
;;    the refusal stands while the model can still fix it;
;; 3. at the spent budget an empty field is still refused: the
;;    settlement compacts, it does not invent.
;;
;; Control: the sed that blinds the tool's read of the flag
;;   sed -i "s/(symbol-value 'yeah-turn--output-budget-spent-dyn)/nil/" lib/yeah-builtins.el
;; makes the tool strict in every scenario, and scenario 1 turns red.
;;
;; Exit codes: 0 -- the chain survives; 1 -- it does not.

;;; Code:

(require 'yeah-builtins)
(require 'yeah-turn)

(defvar yeah-turn--output-budget-spent-dyn nil
  "The dynamic the dispatcher binds; the check binds it by hand.")

(defconst yeah-check-hs--fat-step
  (concat (make-string 1100 ?x)
          " continue at /tmp/yeah-i179-missing.md")
  "A next step that breaks two rules at once: the size and the
promise of a file that was never written.")

(defconst yeah-check-hs--big-state (make-string 3000 ?s)
  "A state under the limit: the failures of scenario 1 must come
from the next step alone.")

(defun yeah-check-hs--call (spent next-step state summary)
  "Call the handoff tool with SPENT bound and the fields given.
Return (RESULT . ERROR), exactly one of them non-nil."
  (let ((yeah-turn--output-budget-spent-dyn spent)
        (result nil)
        (error nil))
    (condition-case err
        (setq result (yeah-handoff-tool summary next-step state "risk"))
      (user-error (setq error (cdr err))))
    (cons result error)))

(defun yeah-check-hs--dump-files (directory)
  "Return the files of DIRECTORY the kernel dumped, oldest first."
  (let ((files (directory-files directory t "yeah-handoff" t)))
    (nreverse files)))

(let ((failures nil)
      (summary-1 "the run designed the wave and hands the task on")
      (summary-2 "the run hands the task on with the state compacted")
      (summary-3 "the run hands an empty step on")
      (dump (make-temp-file "yeah-hs-dump-" t)))
  ;; The dumps of the settlement land in the directory the check owns:
  ;; every file there was written by the road under test.
  (let ((yeah-handoff--dump-directory dump))
    ;; Scenario 1: at the spent budget the fat handoff settles.
    (let* ((call (yeah-check-hs--call
                  t yeah-check-hs--fat-step yeah-check-hs--big-state summary-1))
           (result (car call))
           (error (cdr call))
           (dumps (yeah-check-hs--dump-files dump)))
      (when error
        (push (format "the spent handoff was refused: %S" error) failures))
      (unless (and (yeah-result-p result)
                   (string-match-p "handed its task"
                                   (yeah-result-model-text result)))
        (push "the spent handoff did not settle" failures))
      (unless (= (length dumps) 1)
        (push (format "the settlement dumped %d file(s), not one"
                      (length dumps))
              failures))
      (let ((full (and (= (length dumps) 1)
                       (ignore-errors
                         (with-temp-buffer
                           (insert-file-contents (car dumps))
                           (buffer-string))))))
        (unless (and full (= (length full) (length yeah-check-hs--fat-step)))
          (push "the dump does not hold the full next step" failures))
        (unless (and full (string-match-p "yeah-i179-missing\\.md" full))
          (push "the dump lost the file the next step named" failures)))))
  ;; Scenario 2: without the spent budget the refusal stands.
  (let* ((call (yeah-check-hs--call
                nil yeah-check-hs--fat-step yeah-check-hs--big-state summary-2))
         (error (cdr call))
         (dumps (yeah-check-hs--dump-files dump)))
    (unless (and error (string-match-p "does not exist" (car error)))
      (push "the unspent fat handoff was not refused by the missing file"
            failures))
    (when (= (length dumps) 2)
      (push "the unspent refusal dumped a file anyway" failures)))
  ;; Scenario 3: at the spent budget an empty field is still refused.
  (let* ((call (yeah-check-hs--call t "" yeah-check-hs--big-state summary-3))
         (error (cdr call)))
    (unless (and error (string-match-p "nonempty string" (car error)))
      (push "the empty field was not refused at the spent budget"
            failures)))
  (delete-directory dump t)
  (dolist (failure failures)
    (message "handoff-settles: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-handoff-settles-when-the-budget-is-spent.el ends here
