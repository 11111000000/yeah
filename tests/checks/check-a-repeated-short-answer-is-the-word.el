;;; check-a-repeated-short-answer-is-the-word.el --- short repeats are the answer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live probes of 2026-12-16 answered `Answer with the single
;; word: OK' with `OK' on the message channel of every ask -- and the
;; kernel classified the word as a stray fragment (the substance
;; threshold of wave i75), refused to hear it, spent its nudges, and
;; delivered the model's THINKING as the answer (from-thinking).  The
;; person read the reasoning, not the word.
;;
;; The discriminator is mechanical: a stray token rides one ask (the
;; degenerate shape of wave i83); a short answer the model repeats on
;; two asks and more is its deliberate word.  The check drives the
;; fake model that answers `OK' twice and then finishes: the run must
;; deliver `OK' as an assistant-message marked `:short', end
;; completed, and no delivery may come from the thinking.
;;
;; Control: the threshold of the repeat at 1 (accept any short text
;; immediately) reds the stray half of the unit suite; removing the
;; promotion reds this check with a missing assistant-message.
;;
;; Exit codes: 0 -- the repeated word was delivered; 1 -- it was not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record) (equal type (plist-get record :type)))
                    records))

(let* ((failures nil)
       (root (make-temp-file "yeah-short-word" t))
       (session (yeah-session-open "short-word" root))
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
                  ((< asks 3)
                   ;; The model answers with the same short word on
                   ;; every ask -- its deliberate answer.
                   (funcall callback "OK"))
                  (t
                   (funcall callback
                            (list 'tool-call
                                  (list (list :name "finish")
                                        (list "done")
                                        nil))))))
               nil 60000 3))
        (let ((deadline (+ (float-time) 20)))
          (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
            (accept-process-output nil 0.02)))
        (let* ((records (yeah-check--records root "short-word"))
               (messages (yeah-check--of-type records "assistant-message"))
               (ends (yeah-check--of-type records "turn-end")))
          (unless (eq 'completed (yeah-turn-state turn))
            (push (format "the run ended %S, expected completed"
                          (yeah-turn-state turn))
                  failures))
          ;; The repeat is what earned the trust: one sighting of a
          ;; short word is a stray, two askings of it are the answer.
          ;; The control of the claim sets the threshold to 1; the
          ;; run then completes on the first ask and this assertion
          ;; fails -- the canary, not only the unit suite, holds the
          ;; negative half.
          (unless (>= asks 2)
            (push (format "the run completed after %d ask(s): a lone "
                          "short word was promoted as the answer"
                          asks)
                  failures))
          (unless (cl-find-if
                   (lambda (r)
                     (and (equal "OK" (plist-get r :payload))
                          (eq t (plist-get r :short))))
                   messages)
            (push "no assistant-message carries the repeated word OK as :short"
                  failures))
          (when (cl-find-if
                 (lambda (r) (plist-get r :from-thinking))
                 messages)
            (push "a message was delivered from the thinking over the word"
                  failures))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "short-word: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-repeated-short-answer-is-the-word.el ends here
