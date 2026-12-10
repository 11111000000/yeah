;;; check-the-dispatch-uses-coerced-args.el --- dispatch converts -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-10 lost 60 of 80 tool calls to
;; journal-query because yeah-tools-dispatch called check-args but
;; passed the ORIGINAL string arguments to the handler: the model
;; sent skip as "72" and the handler received the string.  The
;; dispatch uses the coerced arguments, and the check makes the
;; coercion visible: a probe tool with a number argument records what
;; its handler receives, and the dispatch of the string "5" must hand
;; the handler the number 5, not the string.

;;; Code:

(require 'cl-lib)
(require 'yeah-tools)
(require 'yeah-journal-query)

(defun yeah-check--probe-handler (cell)
  "Return a handler that records its argument into CELL."
  (lambda (value) (setcdr cell value) "ok"))

(let ((failures nil)
      (seen (cons 0 nil)))
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "value" :type 'number))
         :handler (yeah-check--probe-handler seen)))
  ;; The model speaks in strings; the tool declares a number.
  (condition-case err
      (yeah-tools-dispatch "probe" (list "5"))
    (error
     (push (format "the dispatch crashed on a string that names a number: %S"
                   (cdr err))
           failures)))
  (unless (eq 5 (cdr seen))
    (push (format "the handler received %S, not the number 5: the dispatch passed the original string"
                  (cdr seen))
          failures))
  ;; The shape of the live defect: journal-query with no path refuses
  ;; by name, coerced or not -- the refusal is the gate, and the check
  ;; keeps it so the dispatch of a real tool stays covered.
  (condition-case err
      (progn
        (yeah-tools-dispatch "journal-query" (list "" "" "count" "5" nil nil))
        (push "the dispatch did not signal the expected no-path error" failures))
    (user-error
     (unless (string-match-p "no path" (format "%S" (cdr err)))
       (push (format "the dispatch signalled an unexpected error: %S" (cdr err))
             failures)))
    (error
     (push (format "the dispatch crashed: %S" (cdr err)) failures)))
  (dolist (failure failures)
    (message "dispatch-coerce: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-dispatch-uses-coerced-args.el ends here
