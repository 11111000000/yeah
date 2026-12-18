;;; check-the-compaction-fires-before-the-window-is-cut.el --- the line of the compaction -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The fold of the context happens while there is still room: the line
;; the run compacts at sits the buffer share below the budget (wave
;; i157, the default share is fifteen percent), and a share of zero
;; restores the line at the budget itself, where the compaction answers
;; an overflow that already happened.
;;
;; Two things are checked here.
;;
;; 1. The line of a budget of sixty thousand sits at fifty-one thousand
;;    under the default share.
;; 2. A context that sits between the line and the budget compacts, and
;;    the same context does not compact when the share is zero.
;;
;; The compaction of this check is intercepted: the subject of the
;; check is the line, not the summary the model writes -- the summary
;; has its own checks.
;;
;; Control: the share is removed from the kernel --
;;   sed -i 's/(defcustom yeah-context-compact-buffer-fraction 0.15/(defcustom yeah-context-compact-buffer-fraction 0/' lib/yeah-context.el
;; -- and the check answers red: the line never moved, and the context
;; between the line and the budget does not compact.
;;
;; Exit codes: 0 -- the line held; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'yeah-context)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--grow-context (session)
  "Grow SESSION until its projection crosses eight hundred and eighty
tokens of the estimate: the window estimate saturates one record at
about a hundred tokens, so the test grows the number of the records."
  (while (< (yeah-context-size (yeah-context-project session)) 880)
    (yeah-session-append session
                         (list :type "user-message"
                               :payload (make-string 5000 ?a)))))

(defun yeah-check--failures ()
  "Return the ways the line of the compaction did not hold."
  (let* ((root (make-temp-file "yeah-compact-line-check" t))
         (session (yeah-session-open "compact-line" root))
         (failures nil)
         (compacted nil)
         (continued nil)
         (turn (yeah-turn--make :session session :budget 1000)))
    (unwind-protect
        (progn
          (unless (= 51000 (yeah-turn--compact-line
                            (yeah-turn--make :budget 60000)))
            (push "the line of sixty thousand is not fifty-one thousand" failures))
          (yeah-check--grow-context session)
          (let ((size (yeah-context-size (yeah-context-project session))))
            (unless (> size 850)
              (push (format "the context of the check sits at %S, not behind the line" size) failures))
            (unless (< size 1000)
              (push (format "the context of the check sits at %S, behind the budget" size) failures)))
          (cl-letf (((symbol-function 'yeah-turn--tick) (lambda (&rest _)))
                    ((symbol-function 'yeah-turn--compact-now)
                     (lambda (&rest _) (setq compacted t)))
                    ((symbol-function 'yeah-turn--continue-batch)
                     (lambda (&rest _) (setq continued t))))
            (yeah-turn--maybe-compact turn nil)
            (unless compacted
              (push "the compaction never fired behind the line" failures))
            (when continued
              (push "the run continued behind the line" failures))
            (let ((yeah-context-compact-buffer-fraction 0))
              (setq compacted nil continued nil)
              (yeah-turn--maybe-compact turn nil)
              (unless continued
                (push "a share of zero removed the road of the run" failures))
              (when compacted
                (push "a share of zero still compacted a context behind the budget" failures)))))
      (ignore-errors (yeah-session-close session))
      (ignore-errors (delete-directory root t t)))
    failures))

(let ((failures (yeah-check--failures)))
  (dolist (failure failures)
    (message "compact line: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-compaction-fires-before-the-window-is-cut.el ends here
