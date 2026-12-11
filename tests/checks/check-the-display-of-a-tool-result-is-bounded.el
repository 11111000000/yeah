;;; check-the-display-of-a-tool-result-is-bounded.el --- the screen is not a store -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report of 2026-12-11 (Igor Bykov): an interactive session froze
;; on the read of a half-megabyte diff.  The road of the model was
;; already bounded -- `yeah-result-output-limit' keeps an oversized
;; answer out of the context -- but the DISPLAY of the journal carried
;; every byte of every result of every refresh: the screen held what
;; the record already held, and the record is the store.
;;
;; Since this wave the journal block of a tool result past
;; `yeah-journal-tool-result-max-chars' shows the head and the tail of
;; the result with a note between them; the note names the record as
;; the place the whole result lives.
;;
;; Three things are checked here.
;;
;; 1. A result past the bound is displayed elided: the block is
;;    bounded, the head and the tail survive, the note names the
;;    record and `journal-query'.
;; 2. A result under the bound is displayed whole, as it was.
;; 3. A zero bound is not an accidental elision of everything: the
;;    bound of zero keeps the display raw.
;;
;; Exit codes: 0 -- the display is bounded; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(let ((failures nil))
  ;; A result past the bound: the elision.
  (let* ((result (concat (make-string 30000 ?a) "\n"
                         (make-string 30000 ?b)))
         (text (yeah-journal--render-tool
                (list :tool "read" :state "done" :result result))))
    (unless (< (length text) (length result))
      (push "the display of a huge result carries every byte" failures))
    (unless (string-match-p "characters elided" text)
      (push "the elision does not say what it elided" failures))
    (unless (string-match-p "journal-query" text)
      (push "the elision does not name the road to the whole result"
            failures))
    (unless (string-match-p (regexp-quote (substring result 0 50)) text)
      (push "the head of the result is lost" failures))
    (unless (string-match-p (regexp-quote (substring result -50)) text)
      (push "the tail of the result is lost" failures)))
  ;; A result under the bound: the whole display.
  (let* ((result (make-string 1000 ?c))
         (text (yeah-journal--render-tool
                (list :tool "read" :state "done" :result result))))
    (unless (string-match-p (regexp-quote result) text)
      (push "the display of a small result is not whole" failures))
    (when (string-match-p "characters elided" text)
      (push "the display of a small result claims an elision" failures)))
  ;; A bound of zero bounds nothing: the display stays raw.
  (let* ((yeah-journal-tool-result-max-chars 0)
         (result (make-string 5000 ?d))
         (text (yeah-journal--render-tool
                (list :tool "read" :state "done" :result result))))
    (unless (string-match-p (regexp-quote result) text)
      (push "the bound of zero did not keep the display raw" failures)))
  (dolist (failure failures)
    (message "tool-result-display: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-display-of-a-tool-result-is-bounded.el ends here
