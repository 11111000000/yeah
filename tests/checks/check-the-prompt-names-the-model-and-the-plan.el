;;; check-the-prompt-names-the-model-and-the-plan.el --- the prompt names the model and the plan -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The session prompt tells the model who it is and when a plan is a
;; tool (wave i156): the model line names the model, and the plan
;; discipline rides the text both prompt roads tell -- the easiest
;; quarter of the tasks deserve no plan, a plan of one step is a delay,
;; and a plan that exists is updated after each subtask.
;;
;; Both roads are checked: the prompt of the product and the prompt of
;; the wire name the model the session runs on.
;;
;; Controls: the seds over the text of the discipline --
;;   sed -i 's/The model that answers this session is %s/The model of this session: %s/' lib/yeah-disciplines.el
;;   sed -i 's/deserve no plan/deserve a plan/' lib/yeah-disciplines.el
;; -- and the check answers red with its own assertions.
;;
;; Exit codes: 0 -- both roads carry the line and the plan; 1 -- they do not.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'yeah-acp)
(require 'yeah-disciplines)
(require 'yeah-product)

(defun yeah-check--failures ()
  "Return the ways the prompt does not name the model or the plan."
  (let* ((root (make-temp-file "yeah-prompt-names" t))
         (product (cl-letf (((symbol-function 'yeah-model-default)
                             (lambda () "glm-5.3-flash")))
                    (yeah-product--system-prompt root)))
         (acp (yeah-acp--session-system-prompt
               (list :cwd root :mode "build" :model "glm-5.3-flash")))
         (text (yeah-disciplines-text))
         (failures nil))
    (unwind-protect
        (progn
          (unless (string-match-p "deserve no plan" text)
            (push "the plan discipline does not name the easiest quarter" failures))
          (unless (string-match-p "after each subtask is done" text)
            (push "the plan discipline does not name the update" failures))
          (unless (string-match-p "never make a single-step plan" text)
            (push "the plan discipline does not refuse the single-step plan" failures))
          (unless (and (stringp (yeah-disciplines-model-line "glm-5.3-flash"))
                       (string-match-p "glm-5.3-flash"
                                       (yeah-disciplines-model-line "glm-5.3-flash")))
            (push "the model line does not name the model it is given" failures))
          (should-not (yeah-disciplines-model-line nil))
          (unless (string-match-p "The model that answers this session is" product)
            (push "the prompt of the product does not name the model" failures))
          (unless (string-match-p
                   "The model that answers this session is glm-5.3-flash" acp)
            (push "the prompt of the wire does not name the model" failures)))
      (ignore-errors (delete-directory root t t)))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "prompt names: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-prompt-names-the-model-and-the-plan.el ends here
