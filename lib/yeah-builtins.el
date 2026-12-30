;;; yeah-builtins.el --- built-in tool specifications -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; One registration point for file, editing, process, Emacs-native, task
;; list and trash tools.  Modules provide specifications; `yeah-tools' owns
;; registration and dispatch.
;;
;; `finish' and `handoff' end a run: `finish' ends it with the answer,
;; `handoff' ends it with the state the next micro-run continues from.
;; The two tools share the exclusive concurrency and the read risk -- a
;; run ends once, whichever road it takes out.

;;; Code:

(require 'yeah-files)
(require 'yeah-digest)
(require 'yeah-edit)
(require 'yeah-process)
(require 'yeah-emacs)
(require 'yeah-eval)
(require 'yeah-eval-child)
(require 'yeah-platform)
(require 'yeah-refactor)
(require 'yeah-git)
(require 'yeah-todo)
(require 'yeah-trash)
(require 'yeah-run-status)
(require 'yeah-journal-query)
(require 'yeah-json-query)
(require 'yeah-xref)
(require 'yeah-fetch)
(require 'yeah-say)
(require 'yeah-debug)
(require 'yeah-debrief)

(defvar yeah-turn--handoff-fail-dyn 0
  "Handoff failures of the current run; bound by yeah-turn at dispatch.
Defined in `yeah-turn' and only read here: the escalation of a refusal
grows with the count (wave i121 notes).")

(defvar yeah-turn--handoff-last-args-dyn nil
  "The arguments of the last handoff call this run made and failed.
Bound by `yeah-turn' at dispatch from the turn, read here and never
set: a call that repeats a failed call byte for byte cannot settle,
and the refusal names the road instead of the same error again.")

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

(defun yeah-handoff--check (name value limit violations)
  "Add every break of the handoff contract of NAME to VIOLATIONS.
VALUE must be a nonempty string no longer than LIMIT: a handoff
that truncates itself silently hands the next run a lie.  Nothing is
signaled here: `yeah-handoff-tool' collects every field first and
signals one error that names them all, so a run does not open the
fields one by one."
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

;;; The wave i179 settlement lives in this function: at the spent
;;; budget the oversized next step is compacted into the file the
;;; kernel wrote, the files the fields name but the run never wrote
;;; are listed honestly in the state, and the handoff settles -- the
;;; chain survives (docs/PLAN.md \u00a718.5 covers the state; the owner
;;; ordered the settlement for the next step on 2026-12-19).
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
that lets a run learn the cuts before it spends its exit."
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
  ;; The owner decided on 2026-12-17 (docs/PLAN.md \u00a718.5) that an
  ;; oversized state is compacted by the kernel BEFORE the refusal: the
  ;; full state goes into a file the kernel wrote, and the field the
  ;; next micro-run reads becomes the pointer to it -- the handoff
  ;; settles instead of spending its nudges on a field no trimming
  ;; fits.  The pointer is the kernel's own writing; the model that
  ;; promised a file it never wrote was the gap the live run of
  ;; 2026-12-16 16:32 UTC paid for.
  (when (and (stringp state)
             (> (length state) yeah-handoff--state-limit))
    (setq state (car (yeah-handoff--compact-state state))))
  ;; Wave i179: at the spent budget the model cannot fix a violation
  ;; -- the settlement the owner chose for the state (docs/PLAN.md
  ;; \u00a718.5) covers the next step and the files the fields name: the
  ;; kernel compacts the next step, names the files that were never
  ;; written, and the handoff settles.  Without the spent budget
  ;; every refusal stands, and the model fixes it while it can.
  (let* ((spent (and (boundp 'yeah-turn--output-budget-spent-dyn)
                     (symbol-value 'yeah-turn--output-budget-spent-dyn)))
         (missing nil))
    (when spent
      (let ((pos 0))
        (dolist (text (list next_step state))
          (when (stringp text)
            (setq pos 0)
            (while (string-match "\\(?:\\`\\|[[:space:]\"'`«»():=;,]\\)\\(/\\(?:tmp\\|home\\)/[A-Za-z0-9._/-]+\\)" text pos)
              (let ((path (match-string 1 text)))
                (setq pos (match-end 0))
                (unless (member path missing)
                  (push path missing)))))))
      (when (and missing (stringp state))
        (setq state (concat state
                            (format "\nnamed files that do not exist: %s -- the next run decides whether to write them or to skip them"
                                    (mapconcat #'identity (nreverse missing) ", ")))))
      (when (and (stringp next_step)
                 (> (length next_step) yeah-handoff--next-step-limit))
        (setq next_step
              (format "%s\n%s"
                      (substring next_step
                                 0 (min (length next_step) 700))
                      (car (yeah-handoff--compact-next_step next_step)))))
      (when (and (stringp state)
                 (> (length state) yeah-handoff--state-limit))
        (setq state (car (yeah-handoff--compact-state state)))))
    (let ((violations nil))
      (dolist (spec `((summary ,summary ,yeah-handoff--summary-limit)
                      (next_step ,next_step ,yeah-handoff--next-step-limit)
                      (state ,state ,yeah-handoff--state-limit)
                      (remaining_risk ,remaining_risk ,yeah-handoff--risk-limit)))
        (setq violations
              (yeah-handoff--check (nth 0 spec) (nth 1 spec) (nth 2 spec)
                                   violations)))
      ;; The missing-file scan stands down at the spent budget: the
      ;; settlement has already named the files honestly in the state,
      ;; and a refusal here would lose the chain for a path (wave i179).
      (unless spent
        (dolist (pair (list (list "next_step" next_step)
                            (list "state" state)))
          (let ((field (car pair))
                (text (car (cdr pair)))
                (start 0))
            (when (stringp text)
              (while (string-match "\\(?:\\`\\|[[:space:]\"'`«»():=;,]\\)\\(/\\(?:tmp\\|home\\)/[A-Za-z0-9._/-]+\\)" text start)
                (let ((path (match-string 1 text)))
                  (setq start (match-end 0))
                  (unless (file-exists-p path)
                    (setq violations
                          (cons (format "%s names the file %s and it does not exist: write the file before the handoff, or remove the path from the %s"
                                        field path field)
                                violations)))))))))
      (when violations
        (let* ((base (mapconcat #'identity (nreverse violations) "; "))
               (fails (if (boundp 'yeah-turn--handoff-fail-dyn)
                          yeah-turn--handoff-fail-dyn
                        0))
               (pointer (yeah-handoff--state-pointer state)))
          (if (>= fails 2)
              (signal 'user-error
                      (list (format "yeah-handoff: %s -- this field failed %d times in this run: trimming word by word will not converge; restructure -- write the full content of the field into a file and pass the path with a two-line summary%s"
                                    base fails (or pointer ""))))
            (signal 'user-error
                    (list (format "yeah-handoff: %s%s" base (or pointer ""))))))))
    (if check_only
        "the handoff would settle: OK"
      "The run handed its task to the next micro-run.")))

(defun yeah-handoff--compact-next_step (next_step)
  "Compact an oversized handoff NEXT_STEP and return (POINTER . PATH).
The settlement of wave i179: at the spent budget the full next step
is written to the file the kernel owns, and the field carries the
pointer to it -- the same road the owner chose for an oversized
state on 2026-12-17."
  (let* ((path (yeah-handoff--dump-state next_step))
         (pointer (format "The full next step of this handoff (%d characters) was saved by the kernel to %s -- read it with the read tool and continue from it."
                          (length next_step)
                          path)))
    (cons pointer path)))

(defun yeah-handoff--compact-state (state)
  "Compact an oversized handoff STATE and return (POINTER . PATH).
The full state is written to a file the kernel owns, and the pointer
names that file with the one-line road to it: the field the next
micro-run reads carries a path the kernel wrote, never a path the
model promised."
  (let ((path (yeah-handoff--dump-state state))
        (pointer (format "The full state of this handoff (%d characters) was saved by the kernel to %s -- read it with the read tool and continue from it."
                         (length state)
                         (yeah-handoff--dump-path))))
    (cons pointer path)))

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

(defun yeah-builtins-specs ()
  "Return all built-in tool specifications in stable registration order."
  (append (yeah-files-tools)
          (yeah-digest-tools)
          (yeah-edit-tools)
          (yeah-process-tools)
          (yeah-emacs-tools)
          (yeah-eval-tools)
          (yeah-eval-child-tools)
          (yeah-platform-tools)
          (yeah-refactor-tools)
          (yeah-todo-tools)
          (yeah-git-tools)
          (yeah-trash-tools)
          (yeah-run-status-tools)
          (yeah-journal-query-tools)
          (yeah-json-query-tools)
          (yeah-xref-tools)
          (yeah-fetch-tools)
          (yeah-say-tools)
          (yeah-debug-tools)
          (yeah-debrief-tools)

          (list (list :name "finish"
                      :description
                      "End the run. Call this when the task is done and its work is verified: the run stops. SUMMARY is a report of the run for the journal; ANSWER, when you pass it, is the text the person reads. The person reads the text of your message first: write the answer as your message and call `finish' beside it with a short report. Pass ANSWER too when the finish call is the only channel left -- a run that ends without a message and without an answer is refused. A request that needs no work -- a greeting, a question you answer without tools -- ends on your message text: write the answer as your message and call `finish' beside it with a short report. A task that named work is not done until the work is verified."
                      :input (list (list :name "summary" :type 'string)
                                   (list :name "answer" :type 'string
                                         :optional t))
                      :kind "other"
                      :risk "read"
                      :handler (lambda (summary &optional answer)
                                 (yeah-result-ok
                                  summary
                                  (list :answer (and (stringp answer) answer)
                                        :summary summary)))
                      :concurrency 'exclusive)
                 (list :name "handoff"
                       :description
                       "End this run and pass the task to the next micro-run. Call it when the task will not fit the remaining output budget: the next run continues with a fresh budget. Give what this run did (summary), one minimal next step (next_step), the compact state the continuation needs (state), and what may go wrong (remaining_risk). Limits: summary <= 2048, next_step <= 1024, state <= 4096, remaining_risk <= 512 characters; all four are nonempty strings; to fit the state, restructure (dump the bulk to a file and pass the path), do not trim word by word. A handoff is a transition, not a failure. Pass check_only true to validate the fields without ending the run."
                       :input (list (list :name "summary" :type 'string)
                                    (list :name "next_step" :type 'string)
                                    (list :name "state" :type 'string)
                                    (list :name "remaining_risk" :type 'string)
                                    (list :name "check_only" :type 'boolean
                                          :optional t))
                       :kind "other"
                       :risk "read"
                       :handler (lambda (summary next_step state
                                          remaining_risk &optional check_only)
                                  (yeah-handoff-tool summary next_step state
                                                     remaining_risk
                                                     check_only))
                      :concurrency 'exclusive))))

(provide 'yeah-builtins)
;;; yeah-builtins.el ends here
