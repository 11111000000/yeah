;;; check-the-four-disciplines-have-distinct-openings.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The four discipline blocks a session hears before its conventions
;; are four texts with four openings: the journal discipline names the
;; session numbers, the answer discipline names the channel, the
;; self-knowledge names the runtime, and the discipline of one question
;; names the calls.  The extraction of wave i129 fused the self and the
;; question text once (the live turn died mid-run), and the fused text
;; made the control of the threshold claim unable to bite -- a control
;; that swaps one block for another must swap something that differs.
;; The openings stay distinct, and the check holds the difference.

;; Control: the sed that renames the question constant to the self
;; constant's name (fusing the two texts) turns this check red.
;;   sed -i 's/(defconst yeah-discipline-question/(defconst yeah-discipline-self-template/' lib/yeah-disciplines.el

;;; Code:

(require 'yeah-disciplines)

(let ((failures nil))
  (unless (string-prefix-p
           "A number or a claim"
           (substring yeah-discipline-journal 0
                      (min 20 (length yeah-discipline-journal))))
    (push "the journal discipline opens with the wrong words" failures))
  (unless (string-prefix-p
           "The answer of the person"
           (substring yeah-discipline-answer 0
                      (min 24 (length yeah-discipline-answer))))
    (push "the answer discipline opens with the wrong words" failures))
  (unless (string-prefix-p
           "One question, one call"
           (substring yeah-discipline-question 0
                      (min 22 (length yeah-discipline-question))))
    (push "the question discipline opens with the wrong words" failures))
  (unless (string-prefix-p
           "You run inside the Yeah harness"
           (substring yeah-discipline-self-template 0
                      (min 31 (length yeah-discipline-self-template))))
    (push "the self-knowledge opens with the wrong words" failures))
  (dolist (failure failures)
    (message "disciplines-openings: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-four-disciplines-have-distinct-openings.el ends here
