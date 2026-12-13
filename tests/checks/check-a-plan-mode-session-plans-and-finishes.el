;;; check-a-plan-mode-session-plans-and-finishes.el --- the loop in plan mode -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The vertical slice of the self-development loop: a session in plan
;; mode plans with the todo tools, reads the live plan, queries its own
;; journal by the fields of its schema, and ends through the `finish'
;; tool.  Every piece of that path failed in the live session of
;; 2026-12-03: the todo tools were refused in plan mode (three of the
;; five refusals of the dead run), the plan did not fit one read, the
;; journal was counted by a python one-liner, and a turn that held its
;; results died without `finish'.
;;
;; The check drives a real run of the kernel under the profile `plan'
;; with a FAKE transport that walks exactly that path.  The tools are
;; the built-ins of the kernel; the journal the run writes is the
;; journal the run queries.  No network is touched.
;;
;; Exit codes: 0 -- the loop runs in plan mode; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)
(require 'yeah-builtins)
(require 'yeah-perm)

(defvar yeah-check--plan-loop-failures nil
  "What the plan-mode loop got wrong.")

(defvar yeah-check--plan-loop-deadline nil
  "The wall time the loop must end before.")

(defun yeah-check--plan-loop-fail (format-string &rest args)
  "Record one failure of the plan-mode loop, formatted by FORMAT-STRING."
  (push (apply #'format format-string args)
        yeah-check--plan-loop-failures))

(defvar yeah-check--plan-loop-step 0
  "The step of the walk the transport is on.")

(defun yeah-check--plan-loop-transport (state)
  "Return the transport of the plan-mode loop.
STATE is a cell that holds the number of the asks the transport saw.
The walk is sequential: plan, read, query, finish -- one call per ask,
the way a real model walks it."
  (lambda (prompt callback)
    (let ((seen (car state)))
      (setcar state (1+ seen))
      (when (= seen 1)
        ;; the first ask carries the guidance of the mode
        (unless (string-match-p "plan" prompt)
          (yeah-check--plan-loop-fail
           "the first prompt carries no mode guidance: %S"
           (substring prompt 0 (min 300 (length prompt))))))
      (setq yeah-check--plan-loop-step (1+ yeah-check--plan-loop-step))
      (cond
       ((= yeah-check--plan-loop-step 1)
        (funcall callback
                 (list 'tool-call
                       (list (list :name "todo_add")
                             (list "read the live plan whole")
                             (lambda (_v)
                               (funcall callback "next"))))))
       ((= yeah-check--plan-loop-step 2)
        (funcall callback
                 (list 'tool-call
                       (list (list :name "read")
                             (list "docs/PLAN.md")
                             (lambda (v)
                               (unless (stringp v)
                                 (yeah-check--plan-loop-fail
                                  "the read of the live plan returned %S" v))
                               (funcall callback "next"))))))
       ((= yeah-check--plan-loop-step 3)
        (funcall callback
                 (list 'tool-call
                       (list (list :name "journal-query")
                             (list yeah-check--plan-loop-journal)
                             (lambda (_v2)
                               (funcall callback "next"))))))
       (t
        (funcall callback
                 (list 'tool-call
                       (list (list :name "finish")
                             (list (concat
                                    "План прочитан и проверен живым "
                                    "запросом к журналу: шаги loop'а "
                                    "пройдены по порядку, режим plan "
                                    "отказывал меняющим инструментам, "
                                    "и план как ответ человеку готов "
                                    "целиком.  Проверено: todo добавлен, "
                                    "живой PLAN прочитан инструментом "
                                    "read, журнал запрошен journal-query "
                                    "и вернул записи этой сессии; отказы "
                                    "plan-режима сработали как задумано "
                                    "и не сломали ход.  Ответ человеку "
                                    "готов целиком и длиннее порога "
                                    "случайных обрывков, чтобы доставка "
                                    "состоялась с первого запроса, а "
                                    "журнал сессии сказал правду о том, "
                                    "что именно доехало до человека и "
                                    "когда это произошло."))
                             (lambda (_v3)
                               (funcall callback "done"))))))))))

(defvar yeah-check--plan-loop-journal nil
  "The journal the loop queries.")

(defun yeah-check--plan-loop-run ()
  "Run the plan-mode loop and return the turn."
  (let* ((root (make-temp-file "yeah-plan-loop" t))
         (session (yeah-session-open "plan-loop" root))
         (state (list 0))
         (transport (yeah-check--plan-loop-transport state))
         (answerer (lambda (request)
                     (yeah-approval-profile-decision "plan" request)))
         (guidance "The mode of this run is plan.  Tools that change the world are denied in this mode: look, plan, and answer.  The tools of looking: read, todo_add, journal-query, finish.  End the run through the finish tool."))
    ;; the journal the loop queries is the journal the loop writes
    (setq yeah-check--plan-loop-journal (plist-get session :path))
    (yeah-turn-run session "analyze the project"
                   transport answerer
                   nil nil nil nil nil nil nil nil nil nil
                   guidance)))

(setq yeah-check--plan-loop-deadline (+ (float-time) 30))
(let ((turn (yeah-check--plan-loop-run)))
  (yeah-tools-reset-for-test)
  (while (and (not (yeah-turn-done turn))
              (< (float-time) yeah-check--plan-loop-deadline))
    (sit-for 0.05))
  (unless (yeah-turn-done turn)
    (yeah-check--plan-loop-fail "the run did not end in 30 seconds"))
  (unless (eq 'completed (yeah-turn-state turn))
    (yeah-check--plan-loop-fail "the run ended in the state %S, not completed"
                                (yeah-turn-state turn)))
  (let* ((session (yeah-turn-session turn))
         (records (yeah-session-records session))
         (ends (cl-remove-if-not
                (lambda (r) (equal (plist-get r :type) "tool-end"))
                records)))
    (dolist (end ends)
      (unless (eq (plist-get end :ok) t)
        (yeah-check--plan-loop-fail
         "the call of %S did not run: %S"
         (plist-get end :tool)
         (substring (or (plist-get end :payload) "")
                    0 (min 200 (length (or (plist-get end :payload) "")))))))
    (unless (>= (length ends) 4)
      (yeah-check--plan-loop-fail
       "the loop made %d tool calls, not the 4 of the path" (length ends)))
    (unless (cl-find "todo_add" ends :key (lambda (r) (plist-get r :tool)) :test #'equal)
      (yeah-check--plan-loop-fail
       "the run never wrote down its plan: no call of todo_add ran"))
    (unless (cl-find "journal-query" ends :key (lambda (r) (plist-get r :tool)) :test #'equal)
      (yeah-check--plan-loop-fail "the run never queried its own journal"))
    (unless (cl-remove-if-not
             (lambda (r) (equal (plist-get r :type) "todo"))
             records)
      (yeah-check--plan-loop-fail "the journal holds no todo record"))
    (unless (cl-remove-if-not
             (lambda (r) (equal (plist-get r :type) "finish"))
             records)
      (yeah-check--plan-loop-fail "the run did not end through the finish tool")))
  (if yeah-check--plan-loop-failures
      (progn
        (dolist (f (nreverse yeah-check--plan-loop-failures))
          (princ (format "the plan-mode loop failed: %s\n" f)))
        (kill-emacs 1))
    (princ "the plan-mode loop plans, reads, queries and finishes\n")
    (kill-emacs 0)))

;;; check-a-plan-mode-session-plans-and-finishes.el ends here
