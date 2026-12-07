;;; check-the-plan-names-what-is-open.el --- section 18 tells the truth -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The live plan carried the letters S1a-S4 as open work while every
;; letter was implemented and its claims archived - the plan of
;; 2026-12-03 survived five days past its own closure.  This check holds
;; the invariant the wave i11 wrote down: section 18 of `docs/PLAN.md'
;; names no archived claim of `spec.json' as open work, and it holds at
;; least one open item.  A wave that closes its letter moves the
;; narrative to `docs/archive/plan-history.md' and the section stays
;; honest.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar yeah-check--failures nil
  "What the plan of open waves got wrong.")

(let* ((root (expand-file-name default-directory))
       (plan-file (expand-file-name "docs/PLAN.md" root))
       (spec-file (expand-file-name "spec.json" root)))
  (unless (file-readable-p plan-file)
    (push "the tree is not where we think: docs/PLAN.md cannot be read"
          yeah-check--failures))
  (unless (file-readable-p spec-file)
    (push "the tree is not where we think: spec.json cannot be read"
          yeah-check--failures))
  (when (null yeah-check--failures)
    (let* ((plan (with-temp-buffer
                  (insert-file-contents plan-file)
                  (buffer-string)))
           (section (if (string-match "^## 18\\. The plan of the open waves" plan)
                        (substring plan (match-beginning 0))
                      (progn
                        (push "the plan holds no section 18 of the open waves"
                              yeah-check--failures)
                        "")))
           (spec (condition-case nil
                     (json-parse-string
                      (with-temp-buffer
                        (insert-file-contents spec-file)
                        (buffer-string))
                      :object-type 'plist :array-type 'list)
                   (error nil)))
           (claims (and spec (plist-get spec :claims))))
      (unless claims
        (push "spec.json holds no claims the check could read"
              yeah-check--failures))
      (when claims
        (dolist (claim claims)
          (let* ((id (plist-get claim :id))
               ;; The reader of JSON gives the false of the wire as
               ;; `:json-false', and `:json-false' is truthy in Elisp:
               ;; an archived flag is archived only when it is the
               ;; symbol t, and every other value is an active claim.
               (archived (eq (plist-get claim :archived) t))
               (mentioned (and id archived
                               (string-match-p (regexp-quote id) section))))
          (when mentioned
            (push (format "the plan of open waves names the archived claim %s as open work"
                          id)
                  yeah-check--failures))))
        ;; A section that only says what closed carries no open work:
        ;; the section must hold at least one open item.
        (when (string-empty-p (string-trim section))
          (push "the section of the open waves is empty" yeah-check--failures))
        (unless (string-match-p "^\\*\\*T[0-9]" section)
          (push "the section of the open waves holds no open item (a **T** paragraph)"
                yeah-check--failures))))
    (dolist (failure yeah-check--failures)
      (message "plan-of-open-waves: %s" failure))
    (if yeah-check--failures
        (kill-emacs 1)
      (kill-emacs 0))))

;;; check-the-plan-names-what-is-open.el ends here
