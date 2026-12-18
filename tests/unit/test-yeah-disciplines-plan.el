;;; test-yeah-disciplines-plan.el --- the plan discipline and the model line -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The session prompt tells the model when a plan is a tool and when a
;; plan is a ceremony (wave i156): the easiest quarter of the tasks
;; deserve no plan, a plan of one step is a delay, and a plan that
;; exists is updated after each subtask.  The prompt names the model
;; too: pi measured that some models reason far less on agent turns
;; when the prompt does not name them.
;;
;; Control: the sed over the text of the discipline breaks the phrase
;; the assertions read.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-disciplines)
(require 'yeah-product)

(ert-deftest yeah-disciplines/plan-block-rides-the-text ()
  "The plan discipline is part of the text every session hears."
  (let ((text (yeah-disciplines-text)))
    (should (string-match-p "deserve no plan" text))
    (should (string-match-p "after each subtask is done" text))
    (should (string-match-p "never make a single-step plan" text))))

(ert-deftest yeah-disciplines/model-line-names-the-model-or-stays-away ()
  "A named model is named; nothing to name stays away."
  (should (string-match-p "glm-5.3-flash"
                          (yeah-disciplines-model-line "glm-5.3-flash")))
  (should (string-match-p "The model that answers this session is"
                          (yeah-disciplines-model-line "glm-5.3-flash")))
  (should-not (yeah-disciplines-model-line nil))
  (should-not (yeah-disciplines-model-line "")))

(ert-deftest yeah-disciplines/product-prompt-names-the-model ()
  "The prompt of the product road names the model of the session."
  (let* ((root (make-temp-file "yeah-plan-prompt" t))
         (prompt (cl-letf (((symbol-function 'yeah-model-default)
                            (lambda () "glm-5.3-flash")))
                   (yeah-product--system-prompt root))))
    (unwind-protect
        (should (string-match-p
                 "The model that answers this session is"
                 prompt))
      (ignore-errors (delete-directory root t t)))))

(ert-deftest yeah-disciplines/acp-prompt-names-the-model ()
  "The prompt of the wire road names the model of the session."
  (let* ((root (make-temp-file "yeah-plan-acp" t))
         (state (list :cwd root :mode "build" :model "glm-5.3-flash"))
         (prompt (yeah-acp--session-system-prompt state)))
    (unwind-protect
        (should (string-match-p
                 "The model that answers this session is glm-5.3-flash"
                 prompt))
      (ignore-errors (delete-directory root t t)))))

(provide 'test-yeah-disciplines-plan)

;;; test-yeah-disciplines-plan.el ends here
