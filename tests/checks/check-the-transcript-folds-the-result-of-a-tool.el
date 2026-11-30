;;; check-the-transcript-folds-the-result-of-a-tool.el --- the transcript carries the fold of a result -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The transcript of a run is what the model is told between the requests of
;; the harness.  Every request of the harness starts a fresh conversation,
;; and the transcript is the only thing that carries the work of the run
;; into the next request.
;;
;; The transcript used to carry the beginning of the result of a tool and
;; nothing else: the result was cut at six hundred characters, and the end
;; of the result -- the conclusion of a command, the error of a test, the
;; notice that the output was truncated and the path of the artifact that
;; holds the whole of it -- was thrown away.  A model that was told such a
;; result decided on a picture of the work that was cut in half, and a model
;; that cannot see the end of a result asks again for it.
;;
;; The fold is the layer over the journal that the plan of the agent asked
;; for: the transcript now carries the beginning and the end of a long
;; result, and it says how much of the result the model does not see.  The
;; fold is computed from the whole of the result in the journal and not from
;; a result that was cut before.
;;
;; Four things are checked here.
;;
;; 1. A long result reaches the model with its beginning.
;; 2. A long result reaches the model with its end: the conclusion, the
;;    error, the notice of a truncation and the path of the artifact.
;; 3. The transcript says how much of the result the model does not see, so
;;    that a fold is not a cut with a better name.
;; 4. A result that fits is carried whole: the fold changes nothing for the
;;    short results.
;;
;; The control of the claim is the fold without its end: when the end of the
;; result is dropped, the model sees the beginning only, and the check must
;; fail.
;;
;; The model here is a FAKE: a transport that plays the shape of a run.
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- the transcript carries the fold of the result; 1 -- it
;; does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--head "the head of the result of the tool"
  "The text at the beginning of the result of the tool.")

(defconst yeah-check--tail "the end of the result of the tool"
  "The text at the end of the result of the tool.")

(defconst yeah-check--short "a result that fits into the transcript"
  "The text of a result that is shorter than the limit of the transcript.")

(defun yeah-check--brief (text)
  "Return the first two hundred characters of TEXT.
A request of the model carries the whole transcript of the run, and the
transcript carries the nudge of the harness: a failure that quotes the whole
of it drowns the failure it reports."
  (if (and (stringp text) (> (length text) 200))
      (concat (substring text 0 200) " [...]")
    text))

(defun yeah-check--probe (output)
  "Register the tool the fake model calls, and allow it.
OUTPUT is what the tool answers."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () output)))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow)))

(defun yeah-check--transport (record)
  "Return a transport that plays the shape of a run.
RECORD is called with the prompt of every request of the model.  The model
calls a tool, and answers with a plan when the result is back: the plan ends
the request, and the harness asks again, and that second request is the one
that must carry the work of the run."
  (let ((count 0))
    (lambda (prompt callback)
      (funcall record prompt)
      (setq count (1+ count))
      (if (= count 1)
          (funcall callback
                   (list 'tool-call
                         (list (list :name "probe") (list)
                               (lambda (_value)
                                 (funcall callback "I'll read the file next.")))))
        (funcall callback "the work is done")))))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--second-prompt (output)
  "Return the second request of the model in a run whose tool answers OUTPUT.
The second request is the one that follows the work of the run, and it is
the one that carries the transcript."
  (let* ((root (make-temp-file "yeah-fold" t))
         (session (yeah-session-open "fold" root))
         (prompts nil))
    (yeah-check--probe output)
    (let ((turn (yeah-turn-run session "start"
                               (yeah-check--transport
                                (lambda (prompt) (push prompt prompts)))
                               nil 60000 2)))
      (yeah-check--wait turn)
      (ignore-errors (delete-directory root t t))
      (nth 1 (nreverse prompts)))))

(defun yeah-check--long-output ()
  "Return a result that is longer than the limit of the transcript."
  (concat yeah-check--head "\n"
          (make-string 2000 ?x) "\n"
          yeah-check--tail))

(let ((failures nil))
  (let ((long (yeah-check--second-prompt (yeah-check--long-output)))
        (short (yeah-check--second-prompt yeah-check--short)))
    ;; 1. the beginning of a long result reaches the model.
    (unless (and long (string-match-p (regexp-quote yeah-check--head) long))
      (push (format "the transcript does not carry the beginning of the result: %S"
                    (yeah-check--brief long))
            failures))
    ;; 2. the end of a long result reaches the model.
    (unless (and long (string-match-p (regexp-quote yeah-check--tail) long))
      (push (format "the transcript does not carry the end of the result: %S"
                    (yeah-check--brief long))
            failures))
    ;; 3. the transcript says how much of the result is not shown.
    (unless (and long (string-match-p "are not shown here" long))
      (push (format "the transcript does not say how much of the result is not shown: %S"
                    (yeah-check--brief long))
            failures))
    ;; 4. a result that fits is carried whole.
    (unless (and short (string-match-p (regexp-quote yeah-check--short) short))
      (push (format "the transcript does not carry a short result whole: %S"
                    (yeah-check--brief short))
            failures)))

  (dolist (failure failures)
    (message "fold: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-transcript-folds-the-result-of-a-tool.el ends here
