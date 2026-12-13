;;; test-yeah-turn-guidance.el --- the run hears its mode before it acts -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; A model that hears the rules of its mode only in a refusal hears
;; them after it has broken them.  The guidance of the run rides with
;; the first prompt: the rules, the tools of looking and the tool that
;; ends the run arrive before the first refusal, not after the last
;; one.  The live session of 2026-12-03 spent five refusals in plan
;; mode in a hundred and ten seconds because the rules arrived late.
;;
;; The transport below is a FAKE: it records the prompts it was asked
;; and answers with the call of `finish'.  No network is touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-turn-guidance-test--run (guidance)
  "Run one turn with GUIDANCE and return the prompts the transport saw."
  (let* ((root (make-temp-file "yeah-guidance" t))
         (session (yeah-session-open "guidance" root))
         (prompts nil)
         (transport
          (lambda (prompt callback)
            (push prompt prompts)
            (funcall callback
                     (list 'tool-call
                           (list (list :name "finish")
                                 (list "done")
                                 (lambda (_value)
                                   (funcall callback "the run is done"))))
                     (list :yeah-streamed-text
                           "Вот полный ответ человеку, длиннее порога обрывков."))))
         (turn (yeah-turn-run session "look at the project"
                              transport nil nil nil nil nil nil nil
                              nil nil nil nil guidance)))
    (cl-loop until (yeah-turn-done turn)
             do (sit-for 0.05))
    (nreverse prompts)))

(ert-deftest yeah-turn-guidance-rides-with-the-first-prompt ()
  "The first prompt carries the guidance; the prompt in the journal
stays the prompt of the person."
  (let* ((prompts (yeah-turn-guidance-test--run
                   "The mode of this run is plan.  Do not change the world."))
         (first (car prompts)))
    (should (= (length prompts) 1))
    (should (string-match-p "look at the project" first))
    (should (string-match-p "The mode of this run is plan" first))))

(ert-deftest yeah-turn-without-guidance-asks-the-prompt-as-it-is ()
  "A run without guidance changes nothing: the prompt travels as it is."
  (let* ((prompts (yeah-turn-guidance-test--run nil))
         (first (car prompts)))
    (should (equal first "look at the project"))))

(provide 'test-yeah-turn-guidance)
;;; test-yeah-turn-guidance.el ends here
