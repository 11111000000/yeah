;;; check-a-finish-in-a-batch-without-a-message-is-refused.el --- the batch faces the guard -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-13 (session-2-885f36) sent
;; `todo_update' beside `finish' in one batch, the delivery guard knew
;; only the lone finish, and the run ended over an answer that lived
;; in the reasoning -- the person read a report instead of the answer.
;; This check holds the repair of wave i105: a batch that carries
;; `finish' and no message text is refused, the refusal is on the
;; record, and the run completes only after the words travel the
;; message channel.
;;
;; The verdict is decided by construction: the control replaces the
;; batch predicate with the lone-finish one, and the check then fails
;; by its own assertion, because the batch slides through and no
;; refusal is recorded.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(yeah-turn--batch-carries-finish-p new)/nil/' lib/yeah-turn.el
;;
;; The finish arrives in both shapes the wire sends -- the positional
;; list the registry declares and the plist gptel delivers -- through
;; one helper, the two rows a line apart: the guard must refuse either
;; (wave i317).
;;
;; Exit codes: 0 -- the batch is refused until the words are written;
;; 1 -- a batch ended the run in silence.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--finish-args (summary form)
  "Return the arguments of a finish call carrying SUMMARY.
FORM \\='plist builds `(:summary SUMMARY)', the shape gptel hands
the kernel; FORM \\='positional builds `(list SUMMARY)', the shape
the registry declares."
  (if (eq form 'plist)
      (list :summary summary)
    (list summary)))

(defun yeah-check--batch-transport (form)
  "Return a transport that plays the live session's shape in FORM.
The first ask sends the tidy-up tool beside the finish -- its
summary carried in FORM -- and no words; the second ask writes the
answer as the message; the third ask ends the run with a finish
that follows the delivered words."
  (let ((asks 0))
    (lambda (_prompt callback)
      (setq asks (1+ asks))
      (cond
       ((= asks 1)
        (funcall callback
                 (list 'tool-call
                       (list (list :name "probe")
                             (list)
                             nil)
                       (list (list :name "finish")
                             (yeah-check--finish-args
                              "the summary claims the answer" form)
                             nil))))
       ((= asks 2)
        (funcall callback
                 "Вот полный ответ человеку, длиннее тридцати двух знаков."))
       (t
        (funcall callback
                 (list 'tool-call
                       (list (list :name "finish")
                             (list "a short report of the run")
                             nil))))))))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--some-record (records type)
  "Return the first record of TYPE in RECORDS, or nil."
  (cl-find-if (lambda (record) (equal type (plist-get record :type))) records))

(defun yeah-check--wait-for (predicate &optional timeout)
  "Wait until PREDICATE holds, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 20))))
    (while (and (not (funcall predicate)) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall predicate)))

(let* ((failures nil))
  ;; The registry and the permission rules are shared by both runs of
  ;; the dolist, so they are set up once, outside the loop.
  (yeah-tools-register
   (list :name "probe" :description "A tool that runs." :input nil
         :handler (lambda () "the probe ran")))
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (unwind-protect
      (progn
        (dolist (form '(positional plist))
          (let* ((name (format "batch-refusal-%S" form))
                 (root (make-temp-file "yeah-batch-refusal" t))
                 (turn nil))
            (unwind-protect
                (progn
                  (setq turn (yeah-turn-run (yeah-session-open name root)
                                            "answer the person"
                                            (yeah-check--batch-transport form)
                                            nil 60000 3))
                  (yeah-check--wait-for (lambda () (yeah-turn-done turn)))
                  (unless (eq 'completed (yeah-turn-state turn))
                    (push (format "%S: the run ended in %S: the ladder of the refusal must deliver the words"
                                  form (yeah-turn-state turn))
                          failures))
                  (let ((records (yeah-check--records root name)))
                    (let ((refusal (cl-find-if
                                    (lambda (record)
                                      (and (equal "finish" (plist-get record :tool))
                                           (eq (plist-get record :ok) :false)
                                           (string-match-p "The person has received no answer text"
                                                           (or (plist-get record :payload) ""))))
                                    records)))
                      (unless refusal
                        (push (format "%S: the refused finish of the batch is not in the log: the batch slid through the guard"
                                      form)
                              failures)))
                    (let ((message (cl-find-if
                                    (lambda (record)
                                      (and (equal "assistant-message" (plist-get record :type))
                                           (>= (length (or (plist-get record :payload) ""))
                                               yeah-turn-delivery-min-text-chars)))
                                    records)))
                      (unless message
                        (push (format "%S: the words of the answer never reached the message channel"
                                      form)
                              failures))))))
              (ignore-errors (delete-directory root t)))))
    (yeah-tools-unregister "probe"))
  (dolist (failure failures)
    (message "batch-refusal: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-finish-in-a-batch-without-a-message-is-refused.el ends here
