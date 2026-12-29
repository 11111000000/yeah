;;; check-a-stall-hint-names-the-debrief.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; A person whose interface froze does not remember command names:
;; the stall that the heartbeat already writes into the journal now
;; also leaves one line in the minibuffer, naming its duration and
;; the command that explains the evening.  Discovery must not
;; depend on memory.

;; Control: the sed that removes the hint
;;   sed -i 's/интерфейс молчал/интерфейс молчит/' lib/yeah-i18n-ru.el
;; turns this check red.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-product)

(let* ((failures nil)
       (project (make-temp-file "yeah-hint-check" t))
       (yeah-data-home (make-temp-file "yeah-hint-data" t))
       (yeah-product-refresh-interval 0.05)
       (yeah-product-stall-threshold 0.5)
       ;; The hint speaks the language of the person; this check
       ;; walks the Russian road (the catalog audit covers the English).
       (yeah-language 'ru)
       (buffer nil)
       (captured nil))
  (unwind-protect
      (progn
        (setq buffer
              (yeah-product-open
               project
               (lambda (_prompt callback)
                 (funcall callback "the answer"))
               #'yeah-approval-policy-decision))
        (with-current-buffer buffer
          ;; Warm the beat, then freeze the thread for real.
          (sit-for 0.2)
          (let ((deadline (+ (float-time) 1.0)))
            (while (< (float-time) deadline)
              (ignore)))
          ;; The fire that follows the thaw writes the record and
          ;; leaves the hint; capture what minibuffer carries.
          (cl-letf (((symbol-function 'message)
                     (lambda (format &rest args)
                       (push (apply #'format format args) captured))))
            (sit-for 0.3))
          (unless (cl-some
                   (lambda (line)
                     (and (string-match-p "M-x yeah-debrief" line)
                          (string-match-p "интерфейс молчал" line)
                          (string-match-p "[0-9]" line)))
                   captured)
            (push (format "the stall left no hint; captured: %S"
                          (nreverse captured))
                  failures))))
    (when (buffer-live-p buffer)
      (kill-buffer buffer))
    (ignore-errors (delete-directory project t))
    (ignore-errors (delete-directory yeah-data-home t)))
  (dolist (failure failures)
    (message "stall-hint: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-stall-hint-names-the-debrief.el ends here
