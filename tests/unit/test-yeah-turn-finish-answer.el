;;; test-yeah-turn-finish-answer.el --- finish may carry the answer beside its report -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The finish call carries a report for the journal and, when the model
;; has no message channel left, the answer the person reads.  A finish
;; with an answer is not wordless: the guard lets it through, the kernel
;; delivers the answer as the message of the run, and the finish record
;; names the answer it carried.  The summary stays a report.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-finish-answer--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-finish-answer--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(ert-deftest yeah-turn-finish-with-answer-delivers-the-answer ()
  "A finish that carries an answer delivers it as the message, once."
  (let* ((root (make-temp-file "yeah-finish-answer-" t))
         (session (yeah-session-open "finish-answer" root))
         (asks 0)
         (answer "Вот ответ человеку, длиннее тридцати двух знаков.")
         (turn (yeah-turn-run
                session "answer the person"
                (lambda (_prompt callback)
                  (setq asks (1+ asks))
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name "finish")
                                       (list "the report" answer)
                                       nil))))
                nil 60000 3)))
    (unwind-protect
        (progn
          (yeah-finish-answer--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (= asks 1))
          (let ((messages (yeah-finish-answer--records session
                                                       "assistant-message")))
            (should messages)
            (should (equal answer (plist-get (car messages) :payload)))
            (should (eq (plist-get (car messages) :from-finish) t)))
          (let ((finishes (yeah-finish-answer--records session "finish")))
            (should finishes)
            (should (equal answer (plist-get (car finishes) :answer)))
            (should (equal "the report" (plist-get (car finishes) :summary)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-finish-without-answer-stays-on-the-ladder ()
  "An empty answer is no answer: the wordless finish is refused."
  (let* ((root (make-temp-file "yeah-finish-empty-" t))
         (session (yeah-session-open "finish-empty" root))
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
                                         (list "the report" "")
                                         nil))))
                   (t
                    (funcall callback
                             "Вот полный ответ человеку, длиннее тридцати двух знаков."))))
                nil 60000 3)))
    (unwind-protect
        (progn
          (yeah-finish-answer--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (> asks 1))
          (should (cl-find-if
                   (lambda (r)
                     (and (equal "tool-end" (plist-get r :type))
                          (equal "finish" (plist-get r :tool))
                          (eq (plist-get r :ok) :false)))
                   (yeah-finish-answer--records session "tool-end"))))
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-turn-finish-answer)
;;; test-yeah-turn-finish-answer.el ends here
