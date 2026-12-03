;;; test-yeah-risk-session.el --- the risk session and the plan profile -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The plan of a run is not the world.  The tools that hold the plan of
;; a run -- the todo list, the view of the run -- declare the risk
;; `session', and the profile `plan' denies the world, not the run: a
;; plan mode in which the run cannot write down its own plan is not a
;; plan mode.  The live session of 2026-12-03 spent three of its five
;; refusals on todo_add in plan mode, and the run died of them.
;;
;; The vocabulary keeps `read' and `session' as the risks that change
;; nothing outside the run; a tool that declares no risk still changes
;; the world, and the profile still denies every world-changing tool.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-risk)
(require 'yeah-perm)
(require 'yeah-tools)
(require 'yeah-approval)
(require 'yeah-builtins)

(ert-deftest yeah-risk-session-is-in-the-vocabulary ()
  "The risk `session' is a known risk of the kernel."
  (should (yeah-risk-known-p "session")))

(ert-deftest yeah-risk-session-and-read-change-nothing ()
  "The risks `read' and `session' are not mutating; nil and `write' are."
  (should-not (yeah-risk-mutating-p "read"))
  (should-not (yeah-risk-mutating-p "session"))
  (should (yeah-risk-mutating-p "write"))
  (should (yeah-risk-mutating-p nil)))

(ert-deftest yeah-risk-analysis-tools-hold-the-todo ()
  "The tools of looking hold the tools of the plan of the run."
  (let ((looking (yeah-risk-analysis-tools)))
    (should (member "todo_add" looking))
    (should (member "todo_update" looking))
    (should (member "todo_list" looking))
    (should (member "journal-query" looking))
    (should-not (member "edit" looking))
    (should-not (member "bash" looking))))

(ert-deftest yeah-perm-plan-profile-allows-the-todo ()
  "The plan profile allows todo_add and denies edit."
  (yeah-tools-reset-for-test)
  (let* ((rules (yeah-perm-profile "plan"))
         (todo (yeah-perm-effect "todo_add" "todo-list" rules))
         (edit (yeah-perm-effect "edit" "file" rules)))
    (should (eq todo 'allow))
    (should (eq edit 'deny))))

(ert-deftest yeah-perm-plan-profile-refusal-names-the-way-out ()
  "The refusal of the plan profile names the tools of looking and finish."
  (yeah-tools-reset-for-test)
  (let* ((decision (yeah-approval-profile-decision
                    "plan" (list :action "bash" :resource "*")))
         (reason (plist-get decision :reason)))
    (should (eq (plist-get decision :effect) :deny))
    (should (string-match-p "the plan profile does not allow bash" reason))
    (should (string-match-p "the tools of looking that remain" reason))
    (should (string-match-p "finish" reason))
    (should (string-match-p "todo_add" reason))))

(provide 'test-yeah-risk-session)
;;; test-yeah-risk-session.el ends here

(ert-deftest yeah-process-gone-job-names-its-cause ()
  "The error of a job that is gone says why the id does not answer."
  (condition-case err
      (yeah-process--lookup "46" "job-read")
    (user-error
     (let ((msg (cadr err)))
       (should (stringp msg))
       (should (string-match-p "is gone" msg))
       (should (string-match-p "the run that started it" msg))))))
