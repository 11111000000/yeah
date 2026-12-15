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
(require 'yeah-platform)
(require 'yeah-refactor)
(require 'yeah-git)
(require 'yeah-todo)
(require 'yeah-trash)
(require 'yeah-run-status)
(require 'yeah-journal-query)
(require 'yeah-xref)
(require 'yeah-fetch)
(require 'yeah-say)
(require 'yeah-debug)
(require 'yeah-debrief)

(defconst yeah-handoff--summary-limit 2048
  "Maximum characters of the summary of a handoff.")

(defconst yeah-handoff--next-step-limit 1024
  "Maximum characters of the next step of a handoff.")

(defconst yeah-handoff--state-limit 4096
  "Maximum characters of the state a handoff carries.")

(defconst yeah-handoff--risk-limit 512
  "Maximum characters of the remaining risk a handoff names.")

(defun yeah-handoff--check (name value limit)
  "Signal a user-error when VALUE breaks the handoff contract of NAME.
The value must be a nonempty string no longer than LIMIT: a handoff
that truncates itself silently hands the next run a lie."
  (unless (stringp value)
    (signal 'user-error
            (list (format "yeah-handoff: %s must be a string" name))))
  (when (string-empty-p value)
    (signal 'user-error
            (list (format "yeah-handoff: %s must not be empty" name))))
  (when (> (length value) limit)
    (signal 'user-error
            (list (format "yeah-handoff: %s exceeds %d characters (now %d): keep only the exact %s"
                          name limit (length value)
                          (pcase name
                            (`next_step "next step")
                            (`summary "summary")
                            (`state "state")
                            (`remaining_risk "remaining risk")
                            (_ "value")))))))

(defun yeah-handoff-tool (summary next_step state remaining_risk)
  "End this run and pass the task to the next micro-run.
SUMMARY says what this run did, NEXT_STEP names one minimal next step,
STATE carries what the continuation needs, and REMAINING_RISK names
what may go wrong.  This is a transition, not a failure: the run ends
because its budget cannot hold the rest of the work."
  (dolist (spec `((summary ,summary ,yeah-handoff--summary-limit)
                  (next_step ,next_step ,yeah-handoff--next-step-limit)
                  (state ,state ,yeah-handoff--state-limit)
                  (remaining_risk ,remaining_risk ,yeah-handoff--risk-limit)))
    (yeah-handoff--check (nth 0 spec) (nth 1 spec) (nth 2 spec)))
  "The run handed its task to the next micro-run.")

(defun yeah-builtins-specs ()
  "Return all built-in tool specifications in stable registration order."
  (append (yeah-files-tools)
          (yeah-digest-tools)
          (yeah-edit-tools)
          (yeah-process-tools)
          (yeah-emacs-tools)
          (yeah-platform-tools)
          (yeah-refactor-tools)
          (yeah-todo-tools)
          (yeah-git-tools)
          (yeah-trash-tools)
          (yeah-run-status-tools)
          (yeah-journal-query-tools)
          (yeah-xref-tools)
          (yeah-fetch-tools)
          (yeah-say-tools)
          (yeah-debug-tools)
          (yeah-debrief-tools)

          (list (list :name "finish"
                      :description
                      "End the run. Call this only when the task is done and its work is verified: the run stops with your summary. A run that has not touched anything yet has nothing to finish."
                      :input (list (list :name "summary" :type 'string))
                      :kind "other"
                      :risk "read"
                      :handler (lambda (summary) summary)
                      :concurrency 'exclusive)
                 (list :name "handoff"
                       :description
                       "End this run and pass the task to the next micro-run. Call it when the task will not fit the remaining output budget: the next run continues with a fresh budget. Give what this run did (summary), one minimal next step (next_step), the compact state the continuation needs (state), and what may go wrong (remaining_risk). A handoff is a transition, not a failure."
                       :input (list (list :name "summary" :type 'string)
                                    (list :name "next_step" :type 'string)
                                    (list :name "state" :type 'string)
                                    (list :name "remaining_risk" :type 'string))
                       :kind "other"
                       :risk "read"
                       :handler #'yeah-handoff-tool
                      :concurrency 'exclusive))))

(provide 'yeah-builtins)
;;; yeah-builtins.el ends here
