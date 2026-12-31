;;; test-yeah-turn-summary-promotion.el --- the substantial summary is the delivery -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-13 (session-2-885f36) wrote summaries
;; of hundreds of characters beside its finish -- the person read
;; them in the client while the journal swore the person had received
;; no words, and the ladder of refusals cost two rounds to teach what
;; the model had already said.  Wave i110 delivers a substantial
;; summary as the message of the run, once, marked as a promotion; a
;; thin summary stays on the ladder.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-summary-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-summary-test--finish-args (summary form)
  "Return the arguments of a finish call carrying SUMMARY.
FORM \\='plist builds `(:summary SUMMARY)', the shape gptel hands
the kernel; FORM \\='positional builds `(list SUMMARY)', the shape
the registry declares.  The entry of the batch reads both (wave
i317), so the guard acts on either."
  (if (eq form 'plist)
      (list :summary summary)
    (list summary)))

(defun yeah-summary-test--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(ert-deftest yeah-turn-a-substantial-summary-is-delivered-as-the-message ()
  "A finish whose summary holds at least the threshold of the
summary delivers the summary as the message of the run: one ask, no
refusal, the journal tells the truth.  The finish arrives in both
shapes the wire sends -- the positional list and the plist of
gptel (wave i317)."
  (dolist (form '(positional plist))
    (let* ((root (make-temp-file "yeah-summary-" t))
           (session (yeah-session-open "session-summary" root))
           (asks 0)
           (summary (make-string 600 ?з))
           (turn (yeah-turn-run
                  session "answer the person"
                  (lambda (_prompt callback)
                    (setq asks (1+ asks))
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "finish")
                                         (yeah-summary-test--finish-args summary form)
                                         nil))))
                  nil 60000 3)))
      (unwind-protect
          (progn
            (yeah-summary-test--wait turn)
            (should (eq (yeah-turn-state turn) 'completed))
            (should (= asks 1))
            (let ((messages (yeah-summary-test--records session
                                                        "assistant-message")))
              (should messages)
              (should (equal (plist-get (car messages) :payload) summary))
              (should (eq (plist-get (car messages) :from-summary) t)))
            (let ((finishes (yeah-summary-test--records session "finish")))
              (should finishes)
              (should (eq (plist-get (car finishes) :from-summary) t)))
            (should-not (cl-find-if
                         (lambda (r)
                           (and (equal "tool-end" (plist-get r :type))
                                (eq (plist-get r :ok) :false)))
                         (yeah-summary-test--records session "tool-end"))))
        (ignore-errors (delete-directory root t))))))

(ert-deftest yeah-turn-a-thin-summary-stays-on-the-ladder ()
  "A summary below the threshold is not an answer: the finish is
refused, and the words of the message complete the run.  Both
shapes of the arguments ride the ladder (wave i317)."
  (dolist (form '(positional plist))
    (let* ((root (make-temp-file "yeah-summary-thin-" t))
           (session (yeah-session-open "session-thin" root))
           (asks 0)
           (turn (yeah-turn-run
                  session "answer the person"
                  (lambda (_prompt callback)
                    (setq asks (1+ asks))
                    (cond
                     ((= asks 1)
                      (funcall callback
                               (list 'tool-call
                                     (list (list :name "finish")
                                           (yeah-summary-test--finish-args "done" form)
                                           nil))))
                     ((= asks 2)
                      (funcall callback
                               "Вот полный ответ человеку, длиннее тридцати двух знаков."))
                     (t
                      (funcall callback
                               (list 'tool-call
                                     (list (list :name "finish")
                                           (yeah-summary-test--finish-args "done" form)
                                           nil))))))
                  nil 60000 3)))
      (unwind-protect
          (progn
            (yeah-summary-test--wait turn)
            (should (eq (yeah-turn-state turn) 'completed))
            (should (= asks 2))
            (should (cl-find-if
                     (lambda (r)
                       (and (equal "tool-end" (plist-get r :type))
                            (equal "finish" (plist-get r :tool))
                            (eq (plist-get r :ok) :false)))
                     (yeah-summary-test--records session "tool-end")))
            (should (yeah-summary-test--records session "assistant-message")))
        (ignore-errors (delete-directory root t))))))

(provide 'test-yeah-turn-summary-promotion)
;;; test-yeah-turn-summary-promotion.el ends here
