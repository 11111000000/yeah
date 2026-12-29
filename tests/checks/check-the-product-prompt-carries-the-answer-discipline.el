;;; check-the-product-prompt-carries-the-answer-discipline.el --- the product prompt teaches the same answer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-10 answered a Russian question with an
;; English summary through the product road: the session heard what the
;; ACP road tells about the answer only by accident of a prompt that
;; never carried it.  The system prompt of the product path
;; (`yeah-product--system-prompt') now requires `yeah-disciplines' and
;; tells the same four discipline blocks the ACP path tells, before the
;; conventions of the project.  This check holds the product prompt to
;; that contract: the answer discipline, the journal discipline, the
;; question discipline and the self-knowledge of the runtime are in it,
;; and they stand before the conventions of the project.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(yeah-disciplines-text)/(progn)/' lib/yeah-product.el
;;
;; Exit codes: 0 -- the product prompt carries the disciplines; 1 --
;; the product session is sent without them.

;;; Code:

(require 'cl-lib)
(require 'yeah-product)

(let* ((root (make-temp-file "yeah-product-discipline" t))
       ;; The conventions of the project exist in every real workspace:
       ;; a minimal AGENTS.md makes the order of the prompt provable.
       (_ (with-temp-file (expand-file-name "AGENTS.md" root)
            (insert "The conventions of the project of this check.\n")))
       (prompt (condition-case err
                   (yeah-product--system-prompt root)
                 (error
                  (progn
                    (message "product-discipline: the prompt could not be built: %s"
                             (error-message-string err))
                    nil))))
       (failures nil))
  (unwind-protect
      (progn
        (unless (stringp prompt)
          (push "the system prompt of the product is not a string" failures))
        (when (stringp prompt)
          (unless (string-match-p "written in English" prompt)
            (push "the product prompt does not name the default answer language"
                  failures))
          (let ((yeah-language 'ru))
            (unless (string-match-p
                     "written in Russian"
                     (yeah-product--system-prompt root))
              (push "the product prompt does not follow the language setting"
                    failures)))
          (unless (string-match-p "short report of the run" prompt)
            (push "the product prompt does not bound the summary of finish"
                  failures))
          (unless (string-match-p "journal of that session" prompt)
            (push "the product prompt does not name the journal of the session"
                  failures))
          (unless (string-match-p "You run inside the Yeah harness" prompt)
            (push "the product prompt does not carry the self-discipline block"
                  failures))
          (unless (string-match-p "One question, one call" prompt)
            (push "the product prompt does not carry the discipline of one question"
                  failures))
          (let ((block (string-match-p "You run inside the Yeah harness"
                                       prompt))
                (conventions (string-match-p "The conventions of the project"
                                             prompt)))
            (unless (and block conventions (< block conventions))
              (push "the disciplines do not stand before the conventions of the project"
                    failures)))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "product-discipline: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-product-prompt-carries-the-answer-discipline.el ends here
