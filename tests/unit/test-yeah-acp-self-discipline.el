;;; test-yeah-acp-self-discipline.el --- the prompt names the runtime -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-13 (session-2-885f36) paid for the
;; rules of its own runtime with lost answers and dead services.  The
;; system prompt owes the model that knowledge before the first word:
;; the block is present, names the live stray threshold, and stays
;; inside a byte budget -- every block of the prompt is paid for on
;; every request.

;;; Code:

(require 'ert)
(require 'yeah-acp)

(ert-deftest yeah-acp-self-discipline-names-the-live-threshold ()
  "The self-discipline block names the delivery threshold of the turn."
  (let ((text (yeah-acp--self-discipline-text)))
    (should (string-match-p "You run inside the Yeah harness" text))
    (should (string-match-p
             (number-to-string yeah-turn-delivery-min-text-chars)
             text))
    (should (string-match-p
             "When the person reports that thinking leaked" text))
    (should (string-match-p
             "corrected answer as message text immediately" text))
    ;; The block grew with the self-knowledge rules of wave i287 (the
    ;; stamp, the unknown, the instrument, the decisive-first measure,
    ;; the own-run exclusion): 1630 characters on 2026-12-29.  The budget
    ;; rises to fit the legitimate rules with headroom; it still guards
    ;; against unbounded growth of a block every request pays for.
    (should (<= (length text) 1800))))

(ert-deftest yeah-acp-session-prompt-carries-the-self-discipline ()
  "The system prompt of a session contains the block before the
conventions of the project."
  (let* ((root (make-temp-file "yeah-self-prompt" t))
         (state (list :id "check-self" :session nil :cwd root
                      :mode "build" :model "model-a"))
         (prompt (yeah-acp--session-system-prompt state)))
    (unwind-protect
        (progn
          (should (string-match-p "You run inside the Yeah harness" prompt))
          (should (< (string-match-p "You run inside the Yeah harness" prompt)
                     (or (string-match-p "The conventions of the project" prompt)
                         most-positive-fixnum))))
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-acp-self-discipline)
;;; test-yeah-acp-self-discipline.el ends here
