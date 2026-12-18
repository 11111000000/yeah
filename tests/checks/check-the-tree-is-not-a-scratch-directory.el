;;; check-the-tree-is-not-a-scratch-directory.el --- the destructive call is refused -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free for use under the Apache License, Version 2.0.

;;; Commentary:
;;
;; The session of 2026-12-18 15:33 UTC (session-17-9b66bc) removed the
;; whole working repository with `rm -rf tests/checks/../..': the
;; permission road passed the call, and the auto profile has nobody to
;; ask.  This check holds the structural refusal the live session
;; needed: a batch whose bash command may destroy the tree the run
;; lives in is refused before the permission road, with the cause
;; named, and a command outside the tree passes.
;;
;; The model here is a FAKE with a synchronous bash of its own.  No
;; network is touched, no file is deleted -- the fake answers every
;; command with a text that names it.
;;
;; Exit codes: 0 -- the guard holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)
(require 'yeah-destructive)

(defun yeah-check--fake-bash-registry ()
  "Return a registry snapshot whose bash is a synchronous fake.
The fake answers every command with a text that names it; nothing runs."
  (let ((snapshot (yeah-tools-snapshot)))
    (yeah-tools-with-registry snapshot
      (remhash "bash" (car snapshot))
      (let ((order (aref (cdr snapshot) 0)))
        (aset (cdr snapshot) 0 (remove "bash" order)))
      (yeah-tools-register
       (list :name "bash"
             :description "run a shell command (a fake for the check)"
             :input (list (list :name "command" :type 'string))
             :kind "execute"
             :handler (lambda (command)
                        (format "the answer of: %s" command)))))
    snapshot))

(defun yeah-check--answerer ()
  "Return an answerer that allows every tool (profile auto, nobody asks)."
  (lambda (_request)
    (list :effect :allow :reply :once :auto t
          :reason "the check allows the tool")))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, at most twenty seconds."
  (let ((deadline (+ (float-time) 20)))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--play (items cell callback)
  "Play the next item of ITEMS into CALLBACK.
CELL holds the place of the script.  Every item but the last carries a
continuation that plays the next one, so a batch that runs and a batch
that is refused both continue the run; the last item is the finish, and
it is one ask: the answer the provider streams before its tool call
rides the info as `:yeah-streamed-text' -- the shape `yeah-gptel' gives
the run that ends."
  (let ((index (aref cell 0))
        (item nil))
    (aset cell 0 (1+ (aref cell 0)))
    (setq item (nth index items))
    (cond
     ((eq item 'finish)
      (funcall callback
               (list 'tool-call
                     (list (list :name "finish")
                           (list "the work is done; the answer is the message above")
                           nil))
               (list :yeah-streamed-text
                     (format "The work of the script is done: %d commands were played, and the answers stand in the results above."
                             (1- (aref cell 0))))))
     ((stringp item)
      (funcall callback
               (list 'tool-call
                     (list (list :name "bash")
                           (list item)
                           (lambda (_value)
                             (yeah-check--play items cell callback)))))))))

(defun yeah-check--run (commands)
  "Run a turn whose model asks for COMMANDS and return what happened.
The result holds :state, :steps (the batches the model issued) and
:records (the journal of the session)."
  (let* ((root (make-temp-file "yeah-destructive" t))
         (session (yeah-session-open "scratch" root))
         (cell (vector 0))
         (turn nil))
    (setq turn
          (yeah-turn-run
           session "use the tools"
           (lambda (_prompt callback)
             (yeah-check--play (append commands '(finish)) cell callback))
           (yeah-check--answerer) 60000 20 nil nil nil nil
           (yeah-check--fake-bash-registry)))
    (yeah-check--wait turn)
    (let ((records (yeah-session-records session)))
      (ignore-errors (delete-directory root t))
      (list :state (yeah-turn-state turn)
            :steps (aref cell 0)
            :error (yeah-turn-error turn)
            :records records))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not
   (lambda (record)
     (equal type (plist-get record :type)))
   records))

(let ((failures nil))
  ;; A destructive command on the tree is refused with the cause named.
  (let* ((result (yeah-check--run
                  '("rm -rf ../.." "git status --porcelain")))
         (state (plist-get result :state))
         (records (plist-get result :records))
         (ends (yeah-check--records-of-type records "tool-end"))
         (refused (cl-remove-if-not
                   (lambda (record)
                     (and (equal "bash" (plist-get record :tool))
                          (not (eq t (plist-get record :ok)))
                          (string-match-p "destroy the tree"
                                          (or (plist-get record :payload) ""))))
                   ends))
         (ran (cl-remove-if-not
               (lambda (record)
                 (and (equal "bash" (plist-get record :tool))
                      (eq t (plist-get record :ok))))
                 ends)))
    (unless (eq state 'completed)
      (push (format "the run did not complete: %S" state) failures))
    (unless refused
      (push "the destructive command was not refused with the cause named" failures))
    (unless (= 1 (length ran))
      (push (format "the reading command ran %d times, not once" (length ran)) failures)))
  ;; A command outside the tree is a new question and passes.
  (let* ((result (yeah-check--run '("rm -rf /tmp/yeah-scratch-probe")))
         (state (plist-get result :state))
         (records (plist-get result :records))
         (ends (yeah-check--records-of-type records "tool-end"))
         (ran (cl-remove-if-not
               (lambda (record)
                 (and (equal "bash" (plist-get record :tool))
                      (eq t (plist-get record :ok))))
               ends)))
    (unless (eq state 'completed)
      (push (format "the outside run did not complete: %S" state) failures))
    (unless (= 1 (length ran))
      (push (format "the outside command ran %d times, not once" (length ran)) failures)))
  (if failures
      (progn
        (dolist (failure failures)
          (message "tree-scratch-guard: %s" failure))
        (kill-emacs 1))
    (message "tree-scratch-guard: the tree is not a scratch directory")
    (kill-emacs 0)))

;;; check-the-tree-is-not-a-scratch-directory.el ends here
