;;; check-the-body-of-a-skill-is-bounded.el --- the body of a skill is a window -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can use it under the terms of the
;; Apache License, Version 2.0.

;;; Commentary:
;;
;; The load of a skill read the whole SKILL.md into a string: the
;; instructions of a skill are the text the model reasons about, and a
;; body can be anything the person wrote.  The audit of 2026-12-11
;; named the read as one of the whole reads of the kernel; the wave of
;; the same day bounds it -- the load reads a window of
;; `yeah-skill-body-max-bytes' bytes after the frontmatter, keeps whole
;; lines, and says in the body itself when it cut one.
;;
;; Two things are checked here.
;;
;; 1. A skill past the bound loads as its window: the body is bounded,
;;    the header says it was cut, and the marker of the cut is in the
;;    body the model reads.
;; 2. A skill under the bound loads whole and is not named cut.
;;
;; The control of the claim is the truncation taken out: when the load
;; no longer names a cut, the first leg must fail by its own assertion
;; of the bound.
;;
;; Exit codes: 0 -- the body of a skill is bounded; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-skill)

(defun yeah-check--make-skill (root name lines)
  "Make a skill NAME under ROOT with LINES body lines and return its root."
  (let ((directory (expand-file-name name (expand-file-name ".agents/skills" root))))
    (make-directory directory t)
    (with-temp-file (expand-file-name "SKILL.md" directory)
      (insert (format "---\nname: %s\ndescription: the skill of the check\n---\n\n"
                      name))
      (dotimes (i lines)
        (insert (format "body line %d of the skill that goes past the bound\n" i))))
    root))

(let ((failures nil))
  ;; 1. a skill past the bound loads as its window.
  (let* ((root (make-temp-file "yeah-skill-big" t))
         (skill (progn
                  (yeah-check--make-skill root "big-skill" 4000)
                  (yeah-skill-load "big-skill" root)))
         (body (plist-get skill :body)))
    (unless (and (stringp body) (> (length body) 60000))
      (push (format "the body of a large skill holds %s characters, not a window"
                    (if (stringp body) (length body) body))
            failures))
    (unless (stringp body)
      (push "the body of a large skill is not a string" failures))
    (when (stringp body)
      (unless (< (length body) 70000)
        (push (format "the body of a large skill holds %d characters, past the window"
                      (length body))
              failures))
      (unless (string-match-p "was cut at" body)
        (push "the body of a large skill does not say it was cut" failures)))
    (unless (eq (plist-get skill :body-truncated) t)
      (push "the header of a large skill does not name the cut" failures))
    (ignore-errors (delete-directory root t)))
  ;; 2. a skill under the bound loads whole.
  (let* ((root (make-temp-file "yeah-skill-small" t))
         (skill (progn
                  (yeah-check--make-skill root "small-skill" 2)
                  (yeah-skill-load "small-skill" root)))
         (body (plist-get skill :body)))
    (unless (and (stringp body)
                 (string-match-p "body line 1" body))
      (push "the body of a small skill lost its lines" failures))
    (unless (null (plist-get skill :body-truncated))
      (push "the header of a small skill names a cut where nothing was cut"
            failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "skill-body: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "check: the body of a skill is bounded")
    (kill-emacs 0)))

;;; check-the-body-of-a-skill-is-bounded.el ends here
