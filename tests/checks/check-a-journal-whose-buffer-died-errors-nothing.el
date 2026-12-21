;;; check-a-journal-whose-buffer-died-errors-nothing.el --- a dead display buffer takes no paint and no signal -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live report of 2026-12-22 04:41 (the phone): after a prompt the
;; echo area answered «error in process filter: Selecting deleted
;; buffer».  The journal of record is the file on the disk; the buffer
;; is one window on it, and a window the person closed must not answer
;; a signal when a filter or a timer brings the next view.

;; Since this wave every paint of the journal answers a dead buffer
;; with the journal, quietly: the apply of a view, the replace and the
;; append of a block, the sync and the full render of the display.

;; Control: the seds that drop the guards
;;   sed -i '/The journal of record is the file on the disk; a display/,+2d' lib/yeah-journal.el
;; plus the removal of every `(not (buffer-live-p ...))' early answer
;; in yeah-journal.el turns this check red by its own signal: one of
;; the calls below answers «Selecting deleted buffer».

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)

(let* ((journal (yeah-journal-open nil nil " *yeah-journal-dead-check*"))
       (buffer (yeah-journal-buffer journal))
       (failures nil))
  ;; The person closes the window on the run.
  (kill-buffer buffer)
  ;; Every paint the run and its timers know answers nothing.
  (dolist (paint
           (list (lambda () (yeah-journal-full-render journal))
                 (lambda () (yeah-journal--apply-view journal nil))
                 (lambda () (yeah-journal--replace-block journal "one" "text"))
                 (lambda () (yeah-journal--append-block journal "two" "text"))
                 (lambda () (yeah-journal--spinner-sync journal))))
    (condition-case err
        (funcall paint)
      (error
       (push (format "a dead buffer answered a signal: %S" (cdr err))
             failures))))
  (dolist (failure failures)
    (message "journal-dead-buffer: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-journal-whose-buffer-died-errors-nothing.el ends here
