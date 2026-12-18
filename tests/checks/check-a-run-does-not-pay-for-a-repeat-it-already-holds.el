;;; check-a-run-does-not-pay-for-a-repeat-it-already-holds.el --- the settled repeat is refused -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live run of 2026-12-11 (session-2-18cb68, turn 2) asked
;; fifty-three requests for a release that five had answered: `git
;; log v0.11.0..HEAD' five times, the format of the tag four times.
;; Every repeat paid a roundtrip of the provider for an answer the
;; context of the model already held.
;;
;; Since wave i80 a reading bash command that settled is remembered
;; with the mutating calls of its moment: an exact repeat with no
;; mutation in between is refused with the truth, and a repeat that
;; follows a mutating call of the run is a new question and passes.
;;
;; The model here is a FAKE with a synchronous bash of its own.  No
;; network is touched and no real command runs.
;;
;; Exit codes: 0 -- the guard holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--fake-bash-registry ()
  "Return a registry snapshot whose bash is a synchronous fake.
The fake answers every command with a text that names it; the tool
keeps the name, the kind and the argument shape of the real bash."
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
  "Return an answerer that allows every tool without a question."
  (lambda (_request)
    (list :effect :allow :reply :once :auto t
          :reason "the check allows the tool")))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--play (items cell callback)
  "Play the next item of ITEMS into CALLBACK.
CELL holds the place of the script.  Every item but the last carries a
continuation that plays the next one, so a batch that runs and a batch
that is refused both continue the run; the last item is the finish, and
it is one ask: the answer the provider streams before its tool call
rides the info as `:yeah-streamed-text' -- the shape `yeah-gptel' gives
the run that ends -- so the delivery guard reads the words where the
finish points at them."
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
  (let* ((root (make-temp-file "yeah-repeat" t))
         (session (yeah-session-open "repeat" root))
         (cell (vector 0))
         (turn nil))
    (setq turn
          (yeah-turn-run
           session "use the tools"
           (lambda (_prompt callback)
             (yeah-check--play (append commands '(finish)) cell callback))
           (yeah-check--answerer) 60000 3 nil nil nil nil
           (yeah-check--fake-bash-registry)))
    (yeah-check--wait turn)
    (let ((records (yeah-session-records session)))
      (ignore-errors (delete-directory root t))
      (list :state (yeah-turn-state turn)
            :steps (aref cell 0)
            :records records))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not
   (lambda (record)
     (equal type (plist-get record :type)))
   records))

(let ((failures nil))
  ;; An exact repeat with no mutation in between is refused.
  (let* ((result (yeah-check--run
                  '("git log v0.11.0..HEAD"
                    "git log v0.11.0..HEAD")))
         (state (plist-get result :state))
         (steps (plist-get result :steps))
         (records (plist-get result :records))
         (nudges (yeah-check--records-of-type records "nudge"))
         (ends (yeah-check--records-of-type records "tool-end"))
         ;; The journal writes the false of the wire as the keyword
         ;; `:false', and a keyword is truthy in Elisp: ok is t only
         ;; when it is t.
         (ran (cl-remove-if-not
               (lambda (record)
                 (and (equal "bash" (plist-get record :tool))
                      (eq t (plist-get record :ok))))
               ends))
         (refused (cl-remove-if-not
                   (lambda (record)
                     (and (equal "bash" (plist-get record :tool))
                          (not (eq t (plist-get record :ok)))))
                   ends)))
    (unless (eq state 'completed)
      (push (format "the run did not complete: %S" state) failures))
    (unless (= 3 steps)
      (push (format "the model issued %d batches, not three" steps)
            failures))
    (unless (= 1 (length ran))
      (push (format "the reading command ran %d times, not once" (length ran))
            failures))
    (unless (and refused nudges
                 (string-match-p "You already asked this exact command"
                                 (plist-get (car (last nudges)) :payload)))
      (push "the exact repeat was not refused with the truth" failures)))
  ;; A repeat that follows a mutating call is a new question.
  (let* ((result (yeah-check--run
                  '("git log v0.11.0..HEAD"
                    "git tag -a v9.9.9 -m nine"
                    "git log v0.11.0..HEAD")))
         (state (plist-get result :state))
         (records (plist-get result :records))
         (ends (yeah-check--records-of-type records "tool-end"))
         (ran (cl-remove-if-not
               (lambda (record)
                 (and (equal "bash" (plist-get record :tool))
                      (eq t (plist-get record :ok))))
               ends))
         (nudges (yeah-check--records-of-type records "nudge")))
    (unless (eq state 'completed)
      (push (format "the run after a mutation did not complete: %S" state)
            failures))
    (unless (= 3 (length ran))
      (push (format "after a mutation the reading ran %d times, not twice"
                    (length ran))
            failures))
    (when (cl-some
           (lambda (record)
             (string-match-p "repeat of a command" (plist-get record :payload)))
           nudges)
      (push "a repeat after a mutation was refused" failures)))
  (dolist (failure failures)
    (message "repeat-guard: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-does-not-pay-for-a-repeat-it-already-holds.el ends here.
