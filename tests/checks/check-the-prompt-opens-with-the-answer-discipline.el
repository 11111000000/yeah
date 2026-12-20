;;; check-the-prompt-opens-with-the-answer-discipline.el --- the rule is first -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-19 (session-10-65c5a) paid six
;; answer-in-thinking records out of seven turns: the delivery rule
;; stood deep in the discipline blocks, and the model read it only
;; after the kernel refused its wordless finish.  Wave i187 puts the
;; rule where the model cannot miss it: the very first line of the
;; system prompt of every session, on both roads (the wire of
;; `yeah-acp' and the product of `yeah-product'), and the description
;; of the `finish' tool naming the summary a report -- the old text
;; taught the opposite («your answer is the summary»), which fed the
;; defect the ladder of waves i75-i186 pays for.
;;
;; Control (must answer exit 1):
;;   sed -i 's/The person reads only the text of your message/Do not worry about where the answer goes/' lib/yeah-disciplines.el
;;
;; Exit codes: 0 -- every prompt opens with the delivery rule; 1 --
;; a session is sent without the rule first.

;;; Code:

(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-builtins)
(require 'yeah-disciplines)
(require 'yeah-product)

(defconst check-delivery-opening--expected
  "The person reads only the text of your message: an answer you did not write as your message text is an answer the person never received.  The summary argument of `finish' is a report for the journal, and the person never sees it.
"
  "The rule this check holds, held literally.
The prompt is compared against these words and not against the
constant that carries them: a control that edits the constant must
turn this check red, and a check that reads the rule back from the
subject it judges would pass beside any mutation.")

(let* ((root (make-temp-file "yeah-delivery-opening" t))
       ;; The conventions of the project exist in every real workspace:
       ;; a minimal AGENTS.md makes the order of the prompt provable.
       (_ (with-temp-file (expand-file-name "AGENTS.md" root)
            (insert "The conventions of the project of this check.\n")))
       (acp-state (list :id "check-delivery-opening"
                        :session nil
                        :cwd root
                        :mode "build"
                        :model "model-a"))
       (acp-prompt (condition-case err
                     (yeah-acp--session-system-prompt acp-state)
                     (error
                      (progn
                        (message "delivery-opening: the acp prompt could not be built: %s"
                                 (error-message-string err))
                        nil))))
       (product-prompt (condition-case err
                         (yeah-product--system-prompt root)
                         (error
                          (progn
                            (message "delivery-opening: the product prompt could not be built: %s"
                                     (error-message-string err))
                            nil))))
       (opening check-delivery-opening--expected)
       (finish-spec (cl-find-if
                     (lambda (spec)
                       (equal "finish" (plist-get spec :name)))
                     (yeah-builtins-specs))
                    )
       (failures nil))
  (unwind-protect
      (progn
        (unless (stringp acp-prompt)
          (push "the system prompt of the wire is not a string" failures))
        (unless (stringp product-prompt)
          (push "the system prompt of the product is not a string" failures))
        (unless (listp finish-spec)
          (push "the finish tool spec is missing" failures))
        ;; Both roads open with the delivery rule, literally first.
        (when (stringp acp-prompt)
          (unless (string-prefix-p opening acp-prompt)
            (push "the wire prompt does not open with the delivery rule" failures))
          (let ((opening-at (string-match-p opening acp-prompt))
                (self-at (string-match-p "You run inside the Yeah harness"
                                         acp-prompt))
                (conventions-at (string-match-p "The conventions of the project"
                                                acp-prompt)))
            (unless (and opening-at self-at (< opening-at self-at))
              (push "the wire prompt does not carry the rule before the self-discipline"
                    failures))
            (unless (and opening-at conventions-at (< opening-at conventions-at))
              (push "the wire prompt does not carry the rule before the conventions"
                    failures))))
        (when (stringp product-prompt)
          (unless (string-prefix-p opening product-prompt)
            (push "the product prompt does not open with the delivery rule" failures))
          (let ((opening-at (string-match-p opening product-prompt))
                (conventions-at (string-match-p "The conventions of the project"
                                                product-prompt)))
            (unless (and opening-at conventions-at (< opening-at conventions-at))
              (push "the product prompt does not carry the rule before the conventions"
                    failures))))
        ;; The tool itself must not teach the old lie: the summary is
        ;; a report, and the old text said the opposite.
        (when (listp finish-spec)
          (let ((description (or (plist-get finish-spec :description) "")))
            (unless (string-match-p "never as the summary" description)
              (push "the finish description does not forbid the summary as the answer"
                    failures))
            (when (string-match-p "your answer is the summary" description)
              (push "the finish description still teaches the summary as the answer"
                    failures))))
        ;; The opening names both halves of the rule, so a control that
        ;; blurs either half turns this check red by its assertion.
        (unless (string-match-p "the person never" opening)
          (push "the opening does not name what the person never receives" failures))
        (unless (string-match-p "report for the journal" opening)
          (push "the opening does not name the summary a report of the journal"
                failures)))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "delivery-opening: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-prompt-opens-with-the-answer-discipline.el ends here
