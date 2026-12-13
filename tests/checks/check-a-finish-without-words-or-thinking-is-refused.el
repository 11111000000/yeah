;;; check-a-finish-without-words-or-thinking-is-refused.el --- silence cannot end a run -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-13 (session-2-885f36) ended a run whose
;; finish carried no message and whose final block of the thinking was
;; empty: the old guard demanded at least
;; `yeah-turn-delivery-thinking-min-chars' characters of thinking
;; before it spoke, and the silence slid through it.  Wave i105 makes
;; the first refusal fire whenever the run ends without words --
;; thinking or no thinking -- while the synthesis ladder keeps the
;; threshold, so the kernel never delivers planning words as the
;; answer.
;;
;; The verdict is decided by construction: the control restores the
;; thinking threshold on the guard's entry, and the check then fails
;; by its own assertion, because the silent finish is accepted.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(not (yeah-turn--delivered-text-p turn))/(and (not (yeah-turn--delivered-text-p turn)) (>= (length (yeah-turn--final-thinking turn)) 512))/' lib/yeah-turn.el
;;
;; Exit codes: 0 -- a finish without words or thinking is refused;
;; 1 -- silence ended the run.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--silent-transport ()
  "Return a transport that ends the run without words.
The first ask calls `finish' with a summary and no thinking and no
message; the second ask writes the answer as the message; the third
ask ends the run with a finish that follows the delivered words."
  (let ((asks 0))
    (lambda (_prompt callback)
      (setq asks (1+ asks))
      (cond
       ((= asks 1)
        (funcall callback
                 (list 'tool-call
                       (list (list :name "finish")
                             (list "the summary claims the answer")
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

(defun yeah-check--wait-for (predicate &optional timeout)
  "Wait until PREDICATE holds, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 20))))
    (while (and (not (funcall predicate)) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall predicate)))

(let* ((root (make-temp-file "yeah-silent-finish" t))
       (failures nil)
       (turn nil))
  (yeah-perm-rules-reset-for-test)
  (unwind-protect
      (progn
        (setq turn (yeah-turn-run (yeah-session-open "silent-finish" root)
                                  "answer the person"
                                  (yeah-check--silent-transport)
                                  nil 60000 3))
        (yeah-check--wait-for (lambda () (yeah-turn-done turn)))
        (unless (eq 'completed (yeah-turn-state turn))
          (push (format "the run ended in %S: the ladder must deliver the words"
                        (yeah-turn-state turn))
                failures))
        (let ((records (yeah-check--records root "silent-finish")))
          (let ((refusal (cl-find-if
                          (lambda (record)
                            (and (equal "finish" (plist-get record :tool))
                                 (eq (plist-get record :ok) :false)
                                 (string-match-p "The person has received no answer text"
                                                 (or (plist-get record :payload) ""))))
                          records)))
            (unless refusal
              (push "the silent finish was accepted: the guard let the run end without words"
                    failures)))
          (let ((message (cl-find-if
                          (lambda (record)
                            (and (equal "assistant-message" (plist-get record :type))
                                 (>= (length (or (plist-get record :payload) ""))
                                     yeah-turn-delivery-min-text-chars)))
                          records)))
            (unless message
              (push "the words of the answer never reached the message channel" failures)))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "silent-finish: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-finish-without-words-or-thinking-is-refused.el ends here
