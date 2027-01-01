;;; check-an-explicit-answer-outlives-midroad-words.el --- the answer outlives mid-road words -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2027  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The measured wire of 2027-01-01 never dropped an explicit answer:
;; in all eleven real finishes that carried `answer' the person had
;; already read a final text written after the last real tool.  But
;; twice the same day the premature-finish shape ran live
;; (remark-fix-1 and a study session): the model wrote a substantive
;; sentence mid-road, ran its tools, and called `finish' with the
;; answer -- and the old gate of the settle road, `answer' plus no
;; substantive word ANYWHERE in the run, counted the narration and
;; dropped the answer.  The person read the plan; the answer stayed in
;; the finish record of the journal.
;;
;; The gate of wave i353 is terminality: the answer is delivered as
;; the message of the run unless the run's final substantive message
;; stands after its last executed tool-end -- the word the person
;; already read.  A run whose last word precedes its last executed
;; tool call wrote words that are mid-road; the finish beside them
;; delivers the answer.  A run whose last word follows it holds its
;; terminal word; the finish beside it copies nothing (the once-only
;; invariant), and a silent run delivers as it always did.
;;
;; The check drives both shapes: a narration, an executed `now' call,
;; then a finish with the answer (the answer must arrive, marked
;; :from-finish, beside the tool-end that stands after the words);
;; and a terminal message followed by the finish (the message must
;; stay the only delivery of the run).
;;
;; The inverted control bites by assertion: a copy of lib/yeah-turn.el
;; in a temp directory with the terminality cut by sed -- «(setq
;; terminal t» becomes «(setq terminal nil», which counts no word ever
;; terminal -- must fail the once-only assertion in a child Emacs BY
;; ASSERTION, while the same child passes against an uncut copy.  The
;; sed swaps one balanced form for another and keeps the file
;; parseable, so a copy the sed broke answers exit 2 on the load and
;; the check refuses a bite that came from anything but the assertion.
;; The original file is never written; a byte comparison proves the
;; tree still holds the code it started with.
;;
;; Exit codes: 0 -- both shapes hold and the control bites; 1 -- one
;; of them does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-midroad--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-midroad--of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not
   (lambda (r) (equal type (plist-get r :type)))
   records))

(defun yeah-midroad--wait (turn)
  "Wait until TURN is done, or twenty seconds pass."
  (let ((deadline (+ (float-time) 20)))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defconst yeah-midroad--lib-directory
  (file-name-directory (or (locate-library "yeah-turn")
                           (error "yeah-turn not on the load path")))
  "The lib directory the check runs against.")

(defconst yeah-midroad--child-program
  "(progn
  (condition-case load-fail
      (progn (require 'cl-lib) (require 'yeah-session) (require 'yeah-turn))
    (error
     (princ (format \"SHADOW-LOAD-FAILED: %s\\n\" (error-message-string load-fail)))
     (kill-emacs 2)))
  (let* ((root (make-temp-file \"yeah-midroad-ctl-\" t))
         (session (yeah-session-open \"midroad-control\" root))
         (words \"Вот полный ответ человеку, длиннее тридцати двух знаков.\")
         (answer \"А это другой ответ -- его человек уже прочёл в словах выше.\")
         (turn (yeah-turn-run
                session \"answer the person\"
                (lambda (_prompt callback)
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name \"finish\")
                                       (list \"the report\" answer)
                                       nil))
                           (list :yeah-streamed-text words)))
                nil 60000 3))
         (deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.02))
    (let ((failures nil)
          (messages (cl-remove-if-not
                     (lambda (r)
                       (equal \"assistant-message\" (plist-get r :type)))
                     (plist-get session :records))))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format \"the run ended %S\" (yeah-turn-state turn)) failures))
      (unless (= 1 (length messages))
        (push (format \"the run delivered %d messages, expected the one word\"
                      (length messages))
              failures))
      (when (cl-find-if (lambda (r) (plist-get r :from-finish)) messages)
        (push \"the answer was copied over the terminal word\" failures))
      (if failures
          (progn
            (dolist (failure failures)
              (princ (format \"MIDROAD-CONTROL: %s\\n\" failure)))
            (kill-emacs 1))
        (princ \"TERMINAL-OK\\n\")
        (kill-emacs 0)))))
"
  "The once-only assertion a child Emacs runs against the lib it is given.
A run whose final substantive word stands before any executed tool-end
holds its terminal word: the finish beside it copies nothing, and the
message the person reads is the word alone.  Under the cut copy no
word ever counts terminal, so the gate delivers the answer beside it
and the child fails this assertion.")

(defun yeah-midroad--file-bytes (file)
  "Return the literal bytes of FILE."
  (with-temp-buffer
    (insert-file-contents-literally file)
    (buffer-string)))

(defun yeah-midroad--copy-into (source target-directory cut)
  "Copy SOURCE into TARGET-DIRECTORY and return the path of the copy.
With CUT, cut the terminality of the copy: «(setq terminal t» becomes
«(setq terminal nil», which counts no word ever terminal."
  (let ((target (expand-file-name (file-name-nondirectory source)
                                  target-directory)))
    (copy-file source target 'ok-if-exists)
    (when cut
      (unless (zerop
               (call-process
                "sed" nil t nil
                "-i"
                "s/(setq terminal t)/(setq terminal nil)/"
                target))
        (error "sed failed on %s" target))
      ;; The cut must have landed: the copy differs from the source now.
      (when (equal (yeah-midroad--file-bytes target)
                   (yeah-midroad--file-bytes source))
        (error "the sed did not change the copy %s" target)))
    target))

(defun yeah-midroad--child-exit (first-directory)
  "Run the terminality child with FIRST-DIRECTORY first on the load path.
The real lib directory follows, so the child sees the copy under test
and the rest of the lib behind it.  Return the exit code of the child."
  (let ((exit nil))
    (with-temp-buffer
      (setq exit
            (call-process
             (concat invocation-directory invocation-name)
             nil t nil
             "-Q" "--batch"
             "-L" first-directory
             "-L" yeah-midroad--lib-directory
             "--eval" yeah-midroad--child-program)))
    exit))

(let ((failures nil))
  ;; Shape one: the premature finish -- words mid-road, a tool after
  ;; them, and the finish that carries the answer.
  (let* ((root (make-temp-file "yeah-midroad-" t))
         (session (yeah-session-open "midroad-answer" root))
         (asks 0)
         (narration "План такой: сначала спросим время, потом ответим человеку целиком.")
         (answer "Вот сам ответ человеку: время спросили, и ответ доставлен целиком.")
         (turn (yeah-turn-run
                session "answer the person"
                (lambda (_prompt callback)
                  (setq asks (1+ asks))
                  ;; The wire: the next leg rides the continuation of
                  ;; the call -- the transport answers it with the
                  ;; result of the tool, and the next leg's answers
                  ;; arrive at the same callback.
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name "now")
                                       nil
                                       (lambda (_value)
                                         (funcall callback
                                                  (list 'tool-call
                                                        (list (list :name "finish")
                                                              (list "the report" answer)
                                                              nil))))))
                           (list :yeah-streamed-text narration)))
                (lambda (_request)
                  (list :effect :allow :reply :once :auto t
                        :reason "the rules allow the read of the clock"))
                60000 3)))
    (unwind-protect
        (progn
          (yeah-midroad--wait turn)
          (unless (eq 'completed (yeah-turn-state turn))
            (push (format "the midroad run ended %S, expected completed"
                          (yeah-turn-state turn))
                  failures))
          (let* ((records (yeah-midroad--records root "midroad-answer"))
                 (ends (cl-find-if
                        (lambda (r)
                          (and (equal "now" (plist-get r :tool))
                               (eq t (plist-get r :ok))))
                        (yeah-midroad--of-type records "tool-end")))
                 (delivered (cl-find-if
                             (lambda (r) (plist-get r :from-finish))
                             (yeah-midroad--of-type records
                                                    "assistant-message"))))
            (unless ends
              (push "no `now' tool-end with ok true stands in the journal"
                    failures))
            (unless delivered
              (push (concat "the midroad answer did not reach the person: "
                            "no assistant-message is marked :from-finish")
                    failures))
            (when (and delivered
                       (not (equal answer (plist-get delivered :payload))))
              (push "the delivered answer does not hold the words the finish carried"
                    failures))
            (unless (cl-find-if
                     (lambda (r)
                       (and (equal "finish" (plist-get r :type))
                            (equal answer (plist-get r :answer))))
                     records)
              (push "the finish record does not name the answer it carried"
                    failures))))
      (ignore-errors (delete-directory root t))))
  ;; Shape two: the terminal word -- the person already read the final
  ;; text, and the finish beside it must copy nothing.
  (let* ((root (make-temp-file "yeah-terminal-" t))
         (session (yeah-session-open "terminal-answer" root))
         (asks 0)
         (words "Вот полный ответ человеку, длиннее тридцати двух знаков.")
         (answer "А это другой ответ -- его человек уже прочёл в словах выше.")
         (turn (yeah-turn-run
                session "answer the person"
                (lambda (_prompt callback)
                  (setq asks (1+ asks))
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name "finish")
                                       (list "the report" answer)
                                       nil))
                           (list :yeah-streamed-text words)))
                nil 60000 3)))
    (unwind-protect
        (progn
          (yeah-midroad--wait turn)
          (unless (eq 'completed (yeah-turn-state turn))
            (push (format "the terminal run ended %S, expected completed"
                          (yeah-turn-state turn))
                  failures))
          (let* ((records (yeah-midroad--records root "terminal-answer"))
                 (messages (yeah-midroad--of-type records
                                                  "assistant-message")))
            (unless (= 1 (length messages))
              (push (format "the run delivered %d messages, expected the one word"
                            (length messages))
                    failures))
            (when (cl-find-if (lambda (r) (plist-get r :from-finish)) messages)
              (push (concat "the answer was copied over the terminal word: "
                            "a second delivery stands beside the word the "
                            "person already read")
                    failures))
            (unless (and (= 1 (length messages))
                         (equal words (plist-get (car messages) :payload)))
              (push "the delivered message is not the terminal word the model wrote"
                    failures))))
      (ignore-errors (delete-directory root t))))
  ;; The control: the same child passes against an uncut copy, and
  ;; against the sed-cut copy fails BY ASSERTION -- the answer was
  ;; copied over the word the person already read.  The original
  ;; lib/yeah-turn.el is never written; the byte comparison proves the
  ;; tree still holds the code it started with.
  (let* ((workdir (make-temp-file "yeah-midroad-ctl-" t))
         (shadow-directory (expand-file-name "shadow" workdir))
         (pristine-directory (expand-file-name "pristine" workdir))
         (original (expand-file-name "yeah-turn.el"
                                     yeah-midroad--lib-directory)))
    (make-directory shadow-directory t)
    (make-directory pristine-directory t)
    (yeah-midroad--copy-into original pristine-directory nil)
    (yeah-midroad--copy-into original shadow-directory t)
    (unless (zerop (yeah-midroad--child-exit pristine-directory))
      (push "the control harness failed against the uncut copy: the child itself is broken, its verdict means nothing"
            failures))
    (let ((exit (yeah-midroad--child-exit shadow-directory)))
      (unless (and (integerp exit) (= exit 1))
        (push (format "the control did not bite by assertion: the copy without its terminality did not fail the once-only child (exit %S)"
                      exit)
              failures)))
    (unless (equal (yeah-midroad--file-bytes original)
                   (yeah-midroad--file-bytes
                    (expand-file-name "yeah-turn.el" pristine-directory)))
      (push "the original lib/yeah-turn.el changed while the control ran"
            failures))
    (delete-directory workdir t))
  (dolist (failure failures)
    (message "midroad-answer: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-an-explicit-answer-outlives-midroad-words.el ends here
