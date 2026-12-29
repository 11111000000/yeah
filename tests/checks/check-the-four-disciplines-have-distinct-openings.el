;;; check-the-four-disciplines-have-distinct-openings.el --- the blocks are disjoint -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The four discipline blocks a session hears before its conventions
;; are four texts with four openings and no shared sentences: the
;; journal discipline names the session numbers, the answer discipline
;; names the channel, the self-knowledge names the runtime, and the
;; discipline of one question names the calls.  No sentence of one
;; block appears in another -- the blocks are disjoint in content as
;; well as in openings, so a control that swaps one block for another
;; must swap something that differs in every sentence.

;; Control: the sed that renames the question constant to the self
;; constant's name (fusing the two texts) turns this check red.
;;   sed -i 's/(defconst yeah-discipline-question/(defconst yeah-discipline-self-template/' lib/yeah-disciplines.el

;;; Code:

(require 'cl-lib)
(require 'yeah-disciplines)

(let ((blocks (list (list "journal" yeah-discipline-journal)
                    (list "answer" (yeah-discipline-answer))
                    (list "question" yeah-discipline-question)
                    (list "self" (format yeah-discipline-self-template 32))))
      (failures nil))
  ;; The openings are distinct.
  (unless (string-prefix-p
           "A number or a claim"
           (substring yeah-discipline-journal 0
                      (min 20 (length yeah-discipline-journal))))
    (push "the journal discipline opens with the wrong words" failures))
  (unless (string-prefix-p
           "The answer of the person"
           (substring (yeah-discipline-answer) 0
                      (min 24 (length (yeah-discipline-answer)))))
    (push "the answer discipline opens with the wrong words" failures))
  (unless (string-prefix-p
           "One question, one call"
           (substring yeah-discipline-question 0
                      (min 22 (length yeah-discipline-question))))
    (push "the question discipline opens with the wrong words" failures))
  (unless (string-prefix-p
           "You run inside the Yeah harness"
           (substring (format yeah-discipline-self-template 32) 0
                      (min 31 (length (format yeah-discipline-self-template 32)))))
    (push "the self-knowledge opens with the wrong words" failures))
  ;; No sentence of one block appears in another: the sentences are
  ;; split on the period-space boundary and compared between pairs.
  (let ((n (length blocks)))
    (dotimes (i n)
      (dotimes (j n)
        (when (< i j)
          (let* ((name-a (nth 1 (nth i blocks)))
                 (text-a (nth 1 (nth i blocks)))
                 (name-b (nth 1 (nth j blocks)))
                 (text-b (nth 1 (nth j blocks)))
                 (sent-a (split-string text-a "\\. " t "[ \\n]+"))
                 (sent-b (split-string text-b "\\. " t "[ \\n]+")))
            (dolist (sa sent-a)
              (when (and (> (length sa) 20)
                         (member sa sent-b))
                (push (format "sentence from %s appears in %s: %S"
                              name-a name-b
                              (substring sa 0 (min 60 (length sa))))
                      failures))))))))
  (dolist (failure failures)
    (message "disciplines-openings: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-four-disciplines-have-distinct-openings.el ends here
