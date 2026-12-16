;;; test-yeah-turn-batch-finish.el --- a finish in a batch faces the guard -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-13 (session-2-885f36) sent
;; `todo_update' beside `finish' in one batch and the delivery guard,
;; which knew only the lone finish, let the batch through: the person
;; received a run report over an answer that lived in the reasoning.
;; Wave i105 makes the guard judge every batch that carries `finish',
;; and makes the first refusal fire without the threshold of the
;; thinking -- a run that ends without words is refused, thinking or
;; no thinking -- while the synthesis ladder keeps its threshold, so
;; the kernel never delivers planning words as the answer again.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-batch-finish-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-batch-finish-test--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-batch-finish-test--register-probe ()
  "Register a fake `probe' tool and return its name."
  (when (gethash "probe" yeah-tools--registry)
    (yeah-tools-unregister "probe"))
  (yeah-tools-register
   (list :name "probe" :description "A tool that runs." :input nil
         :handler (lambda () "the probe ran")))
  "probe")

(ert-deftest yeah-turn-batch-finish-refuses-without-message ()
  "A batch that carries `finish' and no message text is refused like
a lone finish; the answer written on the second ask completes the run."
  (let* ((root (make-temp-file "yeah-batch-finish-" t))
         (session (yeah-session-open "session-batch" root))
         (asks 0)
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (yeah-batch-finish-test--register-probe)
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   (cond
                    ;; The first ask: the tidy-up tool rides beside the
                    ;; finish, and no message text was ever written.
                    ((= asks 1)
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "probe")
                                          (list)
                                          nil)
                                    (list (list :name "finish")
                                          (list "the summary claims the answer")
                                          nil))))
                    ;; The second ask: the answer travels the message
                    ;; channel.
                    ((= asks 2)
                     (funcall callback "Вот полный ответ человеку, длиннее тридцати двух знаков."))
                    ;; The third ask: the finish follows the delivered
                    ;; words, and the run ends honestly.
                    (t
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "a short report of the run")
                                          nil))))))
                 nil 60000 3))
          (yeah-batch-finish-test--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (>= asks 3))
          ;; The refusal is on the record: the first finish of the
          ;; batch was refused, the batch did not slide through.
          (let ((ends (yeah-batch-finish-test--records session "tool-end")))
            (should (cl-find-if
                     (lambda (record)
                       (and (equal "finish" (plist-get record :tool))
                            (eq (plist-get record :ok) :false)
                            (string-match-p "The person has received no answer text"
                                            (or (plist-get record :payload) ""))))
                     ends)))
          ;; The message reached the person.
          (let ((messages (yeah-batch-finish-test--records session
                                                           "assistant-message")))
            (should messages)
            (should (>= (length (plist-get (car messages) :payload))
                        yeah-turn-delivery-min-text-chars))))
      (yeah-tools-unregister "probe")
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-batch-finish-refuses-without-thinking ()
  "A finish without words and without any thinking is refused: the
absence of a composition no longer silences the guard."
  (let* ((root (make-temp-file "yeah-batch-nothink-" t))
         (session (yeah-session-open "session-nothink" root))
         (asks 0)
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   (cond
                    ;; The first ask: a finish with a summary and no
                    ;; thinking at all.
                    ((= asks 1)
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "the summary claims the answer")
                                          nil))))
                    ;; The second ask: the answer as the message.
                    ((= asks 2)
                     (funcall callback "Вот полный ответ человеку, длиннее тридцати двух знаков."))
                    ;; The third ask: the finish follows the words.
                    (t
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "a short report of the run")
                                          nil))))))
                 nil 60000 3))
          (yeah-batch-finish-test--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (>= asks 3))
          (should (cl-find-if
                   (lambda (record)
                     (and (equal "finish" (plist-get record :tool))
                          (eq (plist-get record :ok) :false)))
                   (yeah-batch-finish-test--records session "tool-end")))
          (should (yeah-batch-finish-test--records session "assistant-message")))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-budget-texts-name-the-message-channel ()
  "Every budget nudge names the message channel: the kernel itself
stops teaching the model to put the answer into the summary."
  (let* ((root (make-temp-file "yeah-batch-texts-" t))
         (session (yeah-session-open "session-texts" root))
         (turn (yeah-turn--make :session session :id "t-texts")))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 30000)
          (setf (yeah-turn-max-output turn) 32768)
          (should (string-match-p "the text of your message"
                                  (yeah-turn--output-warning-text turn)))
          (should (string-match-p "the text of your message"
                                  (yeah-turn--report-text turn)))
          (should (string-match-p "the text of your message"
                                  (yeah-turn--output-report-text turn)))
          (should (string-match-p "the text of your message"
                                  (yeah-turn--tasks-text turn))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-output-report-text-names-both-exits ()
  "The spent-output demand names `handoff' beside `finish'.
The budget of the output tokens can be spent while the task is not
done, and the micro-run architecture gives such a run the handoff:
the demand that refuses the call must name both of the exits -- the
live run of 2026-12-15 read a demand that knew only `finish' and
retried a blind `handoff' against it."
  (let* ((root (make-temp-file "yeah-batch-exits-" t))
         (session (yeah-session-open "session-exits" root))
         (turn (yeah-turn--make :session session :id "t-exits")))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 30000)
          (setf (yeah-turn-max-output turn) 32768)
          (let ((text (yeah-turn--output-report-text turn)))
            (should (string-match-p "spent: 30000 of 32768 tokens" text))
            (should (string-match-p "Do not call more tools" text))
            (should (string-match-p "call `handoff'" text))
            (should (string-match-p "call `finish' now" text))
            (should (string-match-p "the text of your message" text))))
      (ignore-errors (delete-directory root t)))))

;;; test-yeah-turn-batch-finish.el ends here
