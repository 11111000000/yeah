;;; check-the-refusal-names-the-progress-note.el --- the refusal tells the truth about say -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live session of 2026-12-12 (session-2-de7533, the run of
;; 06:02 UTC) left the model blind at the first refusal: the model had
;; sent the person a progress note with `say`, believed the note was
;; the answer, and the refusal said only "this run holds no message of
;; yours" -- the model could not learn why the note did not count and
;; repeated the same path.  Wave i97 makes the refusal name the note:
;; a note sent with `say` is a note about the work, the person saw it,
;; and it is not the answer.
;;
;; The model here is a FAKE with the live shape: it says the note,
;; composes the answer in its thinking, and finishes with a claim.
;; The refusal the model reads must tell the truth about the note.
;; The run ends with the model writing the answer as message text
;; beside the finish, the way the ladder taught it.
;;
;; Exit codes: 0 -- the refusal names the note and the run completes;
;; 1 -- the refusal stays blind about the note.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-builtins)
(require 'yeah-session)
(require 'yeah-say)
(require 'yeah-turn)

(defvar yeah-check--asks 0
  "How many times the fake model answered.")

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not
   (lambda (record)
     (equal type (plist-get record :type)))
   records))

(defun yeah-check--continue-after-say (callback)
  "The continuation of the `say' call on CALLBACK: the composition
lands in the thinking and the finish claims a delivery."
  (funcall callback
           (cons 'reasoning
                 (concat (make-string 600 ?b)
                         " THE-FINAL-COMPOSITION ")))
  (funcall callback
           (list 'tool-call
                 (list (list :name "finish")
                       (list "the answer was delivered as text")
                       nil))))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-note-refusal" t))
         (session (yeah-session-open "note-refusal" root))
         (turn nil))
    (setq turn
          (yeah-turn-run
           session "answer the person"
           (lambda (_prompt callback)
             (setq yeah-check--asks (1+ yeah-check--asks))
             (if (= yeah-check--asks 1)
                 (progn
                   ;; The live shape: the note goes out, the answer is
                   ;; composed in the thinking, and the finish claims a
                   ;; delivery the journal contradicts.
                   (funcall callback
                            (cons 'reasoning
                                  (concat (make-string 600 ?a)
                                          " THE-FINAL-COMPOSITION ")))
                   (funcall callback
                            (list 'tool-call
                                  (list (list :name "say")
                                        (list "Сейчас я собираю числа из журнала прогона.")
                                        (lambda (_result)
                                          (yeah-check--continue-after-say callback))))))
               ;; The refusal told the truth; the model writes the
               ;; answer as message text beside the finish, the way the
               ;; ladder taught it.
               (funcall callback
                        "Готово: отчёт по числам готов, числа лежат в журнале прогона.")
               (funcall callback
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list "the answer was delivered as text")
                                    nil)))))
           (lambda (request)
             (or (yeah-approval-no-question-decision request)
                 (yeah-approval-policy-decision request)))
           60000 3))
    (yeah-check--wait turn)
    (let* ((records (yeah-session-records session))
           (nudges (yeah-check--records-of-type records "nudge"))
           (messages (yeah-check--records-of-type records "assistant-message"))
           (progress (cl-remove-if-not
                      (lambda (r) (plist-get r :progress))
                      messages))
           (first-refusal (car (cl-remove-if-not
                                (lambda (r)
                                  (string-match-p "no answer text"
                                                  (or (plist-get r :payload) "")))
                                nudges))))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format "the run did not complete: %S" (yeah-turn-state turn))
              failures))
      (unless (= 1 (length progress))
        (push (format "the journal holds %d progress notes, not one" (length progress))
              failures))
      (unless first-refusal
        (push "the finish without words was not refused with the truth" failures))
      ;; Wave i97: the refusal names the note the model sent, so the
      ;; model learns why the note did not count instead of repeating
      ;; the path.
      (unless (and first-refusal
                   (string-match-p "note you sent with `say`"
                                   (or (plist-get first-refusal :payload) "")))
        (push "the refusal does not name the progress note the model sent" failures))
      (unless (and first-refusal
                   (string-match-p "it is not the answer"
                                   (or (plist-get first-refusal :payload) "")))
        (push "the refusal does not say the note is not the answer" failures))
      (unless (>= (length (yeah-check--records-of-type records "finish")) 1)
        (push "the journal holds no finish record" failures)))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "note-refusal: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-refusal-names-the-progress-note.el ends here.
