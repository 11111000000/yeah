;;; check-a-todo-tool-of-an-allowed-run-reaches-its-journal.el --- a todo tool of an allowed run reaches its journal -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-10 (session-2-4ac805, turn 3) planned
;; three tasks with `todo_add'; the calls were allowed automatically
;; (records `permission-auto', effect allow), and every one of them was
;; refused with «this call has no journal: the run did not bind one».
;; The docstring of `yeah-todo' promises the binding of the journal
;; around the dispatch of a run's tools, and the dispatcher never set
;; it; the observer of the permission decision is the road of the call
;; that waits for an answer, not of the call that a rule allowed
;; before it was asked.
;;
;; Since wave i67 the dispatcher binds the journal and the run around
;; the batch, so a todo call of every permission path reaches its
;; journal.
;;
;; The model here is a FAKE that calls `todo_add' and then `finish'.
;; No network is touched.
;;
;; Exit codes: 0 -- the task reaches its journal; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-todo)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-todo-binding" t))
         (session (yeah-session-open "todo-binding" root))
         (asks 0)
         (turn nil))
    ;; The todo tools are the real tools, and the rule allows them the
    ;; way the live session did: before they were asked.
    (yeah-tools-reset-for-test)
    (yeah-perm-rules-reset-for-test)
    (setq turn
          (yeah-turn-run
           session "plan the work"
           (lambda (_prompt callback)
             (setq asks (1+ asks))
             (funcall callback
                      (list 'tool-call
                            (list (list :name "todo_add")
                                  (list "the task of the run")
                                  (lambda (_value)
                                    (funcall callback
                                             (list 'tool-call
                                                   (list (list :name "finish")
                                                         (list "the work is done")
                                                         (lambda (_answer) nil)))))))))
           (lambda (_request)
             ;; The live shape of the session: the rules allowed the call
             ;; before it was asked, so the journal holds one
             ;; permission-auto record and no pair to listen to.
             (list :effect :allow :reply :once :auto t
                   :reason "the rules allow the todo tool without a question"))
           60000 3))
    (yeah-check--wait turn)
    (let* ((records (yeah-session-records session))
           (todos (cl-remove-if-not
                   (lambda (record)
                     (equal "todo" (plist-get record :type)))
                   records))
           (refusals (cl-remove-if-not
                      (lambda (record)
                        (and (equal "tool-end" (plist-get record :type))
                             (string-match-p
                              "no journal"
                              (format "%s" (or (plist-get record :payload)
                                               "")))))
                      records)))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format "the run did not complete: %S" (yeah-turn-state turn))
              failures))
      (unless todos
        (push "the journal holds no todo record of the allowed call" failures))
      (unless (and todos
                   (let ((items (plist-get (car todos) :items)))
                     (and (vectorp items) (= 1 (length items))
                          (string-match-p
                           "the task of the run"
                           (plist-get (aref items 0) :text)))))
        (push "the todo record does not hold the task of the run" failures))
      (when refusals
        (push (format "the journal holds %d refusal(s) with no journal"
                      (length refusals))
              failures))
      (ignore-errors (delete-directory root t))))
  (dolist (failure failures)
    (message "todo-binding: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-todo-tool-of-an-allowed-run-reaches-its-journal.el ends here.
