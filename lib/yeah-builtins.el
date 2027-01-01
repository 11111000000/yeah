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
(require 'yeah-handoff)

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
                      "End the run. Call this when the task is done and its work is verified: the run stops. SUMMARY is a report of the run for the journal and is never the answer: the person reads the text of your message, never as the summary. A summary longer than the message of the run is delivered as the message, marked from-summary: the person reads the longest text the run ended on. ANSWER, when you pass it, is the text the person reads. The person reads the text of your message first: write the answer as your message and call `finish' beside it with a short report. Pass ANSWER too when the finish call is the only channel left -- the words the run wrote mid-road are not the answer, and ANSWER is delivered as the message of the run unless its final substantive message already stands at the end of the road, after the last tool the run executed -- a run that ends without a message and without an answer is refused. A request that needs no work -- a greeting, a question you answer without tools -- ends on your message text: write the answer as your message and call `finish' beside it with a short report. A task that named work is not done until the work is verified."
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
