;;; check-the-debrief-warns-of-stale-byte-code.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The install of 2026-12-07 answered a defect the merge had already
;; fixed: the source was fresh, the .elc was stale, and Emacs loaded
;; the byte code.  The debrief names that road before the person
;; loses an evening to it: a source newer than its compiled file is
;; a warning in the report.

;; The case decides its verdict by construction: the two files carry
;; explicit mtimes, a full minute apart (or the same minute for the
;; fresh case), so no sub-second clock resolution or scheduler delay
;; can move the case across the boundary of the comparison.

;; Control: the sed that blinds the staleness check
;;   sed -i 's/(> (float-time/(>= (float-time/' lib/yeah-debrief.el
;; turns this check red (the equal timestamps answer stale).

;;; Code:

(require 'cl-lib)
(require 'yeah-debrief)

(let ((dir (make-temp-file "yeah-debrief-stale" t))
      (failures nil)
      (same-time (seconds-to-time 1000000000))
      (later-time (seconds-to-time 1000000060)))
  (let* ((source (expand-file-name "probe.el" dir))
         (compiled (expand-file-name "probe.elc" dir)))
    (with-temp-file source (insert "(provide 'probe)\n"))
    (with-temp-file compiled (insert "1"))
    (set-file-times source same-time)
    (set-file-times compiled same-time)
    (unless (not (yeah-debrief--stale-bytecode-p source compiled))
      (push "equal timestamps answered stale" failures))
    (with-temp-file source (insert "(provide 'probe-two)\n"))
    (set-file-times source later-time)
    (unless (yeah-debrief--stale-bytecode-p source compiled)
      (push "a source one minute newer than its .elc answered fresh"
            failures))
    (unless (not (yeah-debrief--stale-bytecode-p
                  (expand-file-name "no.el" dir) compiled))
      (push "a missing source answered stale" failures)))
  (dolist (failure failures)
    (message "debrief-stale: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-debrief-warns-of-stale-byte-code.el ends here
