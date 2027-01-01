;;; yeah-handoff.el --- the one owner of the handoff contract -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; A handoff ends a micro-run and passes its task to the next one.  The
;; contract of its four fields is one contract, and this file is its one
;; owner: the limits, the compaction of an oversized field, the
;; validation that collects every break into one error, and the
;; normalized fields the journal writes.  Before this file the tool
;; compacted a field and then the journal revalidated the raw arguments
;; of the call -- the live session of 2026-12-30 (session-2-f9a4a8)
;; succeeded at the tool and died at the write with "yeah-events: handoff
;; :next_step exceeds 1024 characters".  The tool now returns the fields
;; it normalized, and the writer writes those fields.

;;; Code:

(require 'cl-lib)
(require 'yeah-result)

(defconst yeah-handoff--dump-directory
  (file-name-as-directory temporary-file-directory)
  "Where the kernel saves an oversized handoff field for the model.
The dump is the kernel's own action: the model passes the path with a
two-line summary instead of the content, and the next micro-run reads
the file the kernel is known to have written.  The directory is
the variable `temporary-file-directory', not a hard /tmp: the phone
has no /tmp of its own (the live report of 2026-12-22 04:41), and a
dump that cannot be written is a handoff that loses its field.")

(defconst yeah-handoff--pointer-limit 300
  "The characters the kernel's state pointer may carry.
The pointer names the file the kernel wrote and the one-line road to
it; the next micro-run reads the file with the tools it has.")

(defconst yeah-handoff--summary-limit 2048
  "Maximum characters of the summary of a handoff.")

(defconst yeah-handoff--next-step-limit 1024
  "Maximum characters of the next step of a handoff.")

(defconst yeah-handoff--state-limit 4096
  "Maximum characters of the state a handoff carries.")

(defconst yeah-handoff--risk-limit 512
  "Maximum characters of the remaining risk a handoff names.")

(defconst yeah-handoff--limits
  '((:summary . 2048)
    (:next_step . 1024)
    (:state . 4096)
    (:remaining_risk . 512))
  "The length limits of the handoff fields, field by field.
The journal derives its own validator from this one table: a second copy
of the numbers is a second contract, and the live session of 2026-12-30
died between two copies that disagreed about the normalized field.")

(defun yeah-handoff--check (name value limit violations)
  "Add every break of the handoff contract of NAME to VIOLATIONS.
VALUE must be a nonempty string no longer than LIMIT: a handoff
that truncates itself silently hands the next run a lie.  Nothing is
signaled here: the caller collects every field first and signals one
error that names them all, so a run does not open the fields one by one."
  (cond
   ((not (stringp value))
    (push (format "%s: must be a nonempty string" name) violations))
   ((string-empty-p value)
    (push (format "%s: must be a nonempty string" name) violations))
   ((> (length value) limit)
    (push (format "%s %d > %d (cut %d)"
                  name (length value) limit (- (length value) limit))
          violations)))
  violations)

(defun yeah-handoff--dump-path ()
  "Return the path the dump of an oversized state travels to."
  (format "%s/yeah-handoff-state-%d-%d.txt"
          yeah-handoff--dump-directory
          (emacs-pid)
          (floor (float-time))))

(defun yeah-handoff--dump-state (state)
  "Save an oversized handoff STATE to a file and return the path.
The file is the kernel's work, not the model's promise: a path the
error names is a path the kernel wrote."
  (let ((path (yeah-handoff--dump-path)))
    (with-temp-buffer
      (insert state)
      (write-region (point-min) (point-max) path nil 'no-message))
    path))

(defun yeah-handoff--state-pointer (state)
  "Return the pointer sentence for an oversized handoff STATE, or nil.
An oversized state is saved to a file the kernel wrote, and the error
the model reads names that file with the two-line road to it."
  (and (stringp state)
       (> (length state) yeah-handoff--state-limit)
       (format "; the kernel saved the state you tried to hand off at %s: pass the path with a two-line summary instead of the content"
               (yeah-handoff--dump-state state))))

(defun yeah-handoff--compact-state (state)
  "Compact an oversized handoff STATE and return (POINTER . PATH).
The full state is written to a file the kernel owns, and the pointer
names that file with the one-line road to it: the field the next
micro-run reads carries a path the kernel wrote, never a path the
model promised."
  (let ((path (yeah-handoff--dump-state state)))
    (cons (format "The full state of this handoff (%d characters) was saved by the kernel to %s -- read it with the read tool and continue from it."
                  (length state) path)
          path)))

(defun yeah-handoff--compact-next-step (next_step)
  "Compact an oversized handoff NEXT_STEP and return (POINTER . PATH).
The settlement of wave i179: at the spent budget the full next step
is written to the file the kernel owns, and the field carries the
pointer to it -- the same road the owner chose for an oversized
state on 2026-12-17."
  (let ((path (yeah-handoff--dump-state next_step)))
    (cons (format "The full next step of this handoff (%d characters) was saved by the kernel to %s -- read it with the read tool and continue from it."
                  (length next_step) path)
          path)))

(defun yeah-handoff--named-files (text)
  "Return the /tmp and /home paths TEXT names, in order, without duplicates.
The name is what the scan knows: whether a named path exists is the
caller's question (wave i341 -- the spent-budget settlement labeled an
existing checkpoint file as missing because this scan never asked)."
  (let ((paths nil)
        (start 0))
    (when (stringp text)
      (while (string-match "\\(?:\\`\\|[[:space:]\"'`«»():=;,]\\)\\(/\\(?:tmp\\|home\\)/[A-Za-z0-9._/-]+\\)" text start)
        (let ((path (match-string 1 text)))
          (setq start (match-end 0))
          (unless (member path paths)
            (push path paths)))))
    (nreverse paths)))

(defun yeah-handoff--normalize-args (summary next_step state remaining_risk
                                          &optional spent fails)
  "Normalize and validate the four handoff fields.
An oversized STATE is compacted to a kernel-written pointer before the
refusal, whatever the budget: the owner decided on 2026-12-17 that the
kernel writes the file and the model passes its path.  At the spent
budget an oversized NEXT_STEP is compacted the same way, and the
missing-file scan stands down: the settlement has named the files
honestly in the state, and a refusal here would lose the chain for a
path (wave i179).  Every break of every field is collected into one
error; FAILS is the number of handoff calls this run already refused,
and after two the error names the road instead of the same cut.  Return
a plist with the four normalized fields."
  (when (and (stringp state)
             (> (length state) yeah-handoff--state-limit))
    (setq state (car (yeah-handoff--compact-state state))))
  (when spent
    (let ((missing
           (cl-remove-if #'file-exists-p
                         (delete-dups
                          (append (yeah-handoff--named-files next_step)
                                  (yeah-handoff--named-files state))))))
      (when (and missing (stringp state))
        (setq state (concat state
                            (format "\nnamed files that do not exist: %s -- the next run decides whether to write them or to skip them"
                                    (mapconcat #'identity (delete-dups missing) ", ")))))
      (when (and (stringp next_step)
                 (> (length next_step) yeah-handoff--next-step-limit))
        (setq next_step
              (format "%s\n%s"
                      (substring next_step
                                 0 (min (length next_step) 700))
                      (car (yeah-handoff--compact-next-step next_step)))))
      (when (and (stringp state)
                 (> (length state) yeah-handoff--state-limit))
        (setq state (car (yeah-handoff--compact-state state))))))
  (let ((violations nil))
    (dolist (spec `((summary ,summary ,yeah-handoff--summary-limit)
                    (next_step ,next_step ,yeah-handoff--next-step-limit)
                    (state ,state ,yeah-handoff--state-limit)
                    (remaining_risk ,remaining_risk ,yeah-handoff--risk-limit)))
      (setq violations
            (yeah-handoff--check (nth 0 spec) (nth 1 spec) (nth 2 spec)
                                 violations)))
    (unless spent
      (dolist (pair (list (list "next_step" next_step)
                          (list "state" state)))
        (let ((field (car pair))
              (text (cadr pair)))
          (dolist (path (yeah-handoff--named-files text))
            (unless (file-exists-p path)
              (setq violations
                    (cons (format "%s names the file %s and it does not exist: write the file before the handoff, or remove the path from the %s"
                                  field path field)
                          violations)))))))
    (when violations
      (let* ((base (mapconcat #'identity (nreverse violations) "; "))
             (pointer (yeah-handoff--state-pointer state)))
        (if (>= (or fails 0) 2)
            (signal 'user-error
                    (list (format "yeah-handoff: %s -- this field failed %d times in this run: trimming word by word will not converge; restructure -- write the full content of the field into a file and pass the path with a two-line summary%s"
                                  base (or fails 0) (or pointer ""))))
          (signal 'user-error
                  (list (format "yeah-handoff: %s%s" base (or pointer ""))))))))
  (list :summary summary :next_step next_step :state state
        :remaining_risk remaining_risk))

(defun yeah-handoff-tool (summary next_step state remaining_risk
                                   &optional check_only)
  "End this run and pass the task to the next micro-run.
SUMMARY says what this run did, NEXT_STEP names one minimal next step,
STATE carries what the continuation needs, and REMAINING_RISK names
what may go wrong.  This is a transition, not a failure: the run ends
because its budget cannot hold the rest of the work.  Every break of
the contract of every field is collected into one error, each in the
form \"field N > LIMIT (cut M)\", so a run fixes all the fields in one
retry instead of opening them one by one.
With CHECK_ONLY non-nil nothing ends: the fields are validated by the
same limits and the answer is \"the handoff would settle: OK\" when
they pass, or the same validation error when they do not -- a dry run
that lets a run learn the cuts before it spends its exit.
The successful call returns the normalized fields in the metadata of
the result: the journal writes those fields, never the raw arguments
of the call (the live session of 2026-12-30 died at the write because
the writer revalidated the raw arguments)."
  ;; A call that repeats the previous failed call byte for byte is
  ;; refused before the fields are read: the live run of 2026-12-15
  ;; spent twelve identical attempts on one field (state=5023 three
  ;; times, 4235 three times, 4150 three times) -- the same arguments
  ;; cannot settle twice, and the refusal must name the road, not the
  ;; same error again.
  (when (and (boundp 'yeah-turn--handoff-last-args-dyn)
             yeah-turn--handoff-last-args-dyn
             (equal (list summary next_step state remaining_risk)
                    yeah-turn--handoff-last-args-dyn))
    (signal 'user-error
            (list (format "yeah-handoff: this call repeats the previous handoff of this run byte for byte -- the same arguments cannot settle twice; change the content%s"
                          (or (yeah-handoff--state-pointer state) "")))))
  (let* ((spent (and (boundp 'yeah-turn--output-budget-spent-dyn)
                     (symbol-value 'yeah-turn--output-budget-spent-dyn)))
         (fails (if (boundp 'yeah-turn--handoff-fail-dyn)
                    yeah-turn--handoff-fail-dyn
                  0))
         (fields (yeah-handoff--normalize-args summary next_step state
                                               remaining_risk spent fails)))
    (if check_only
        "the handoff would settle: OK"
      (yeah-result-ok "The run handed its task to the next micro-run."
                      (list :handoff fields)))))

(provide 'yeah-handoff)
;;; yeah-handoff.el ends here
