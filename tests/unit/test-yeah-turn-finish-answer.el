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

(ert-deftest yeah-turn-finish-answer-is-not-copied-over-a-terminal-word ()
  "A terminal message is the word of the run: the answer is not copied again."
  (let* ((root (make-temp-file "yeah-finish-terminal-" t))
         (session (yeah-session-open "finish-terminal" root))
         (asks 0)
         (words "Вот полный ответ человеку, длиннее тридцати двух знаков.")
         (answer "А это другой ответ -- его человек уже прочёл в словах выше.")
         (turn (yeah-turn-run
                session "answer the person"
                (lambda (_prompt callback)
                  (setq asks (1+ asks))
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name "finish")
                                       (list "the report" answer)
                                       nil))
                           (list :yeah-streamed-text words)))
                nil 60000 3)))
    (unwind-protect
        (progn
          (yeah-finish-answer--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          ;; The word the person read is the delivery, and it is one:
          ;; the answer rides the finish record, not the message.
          (let ((messages (yeah-finish-answer--records session
                                                       "assistant-message")))
            (should (= (length messages) 1))
            (should (equal words (plist-get (car messages) :payload)))
            (should-not (plist-get (car messages) :from-finish)))
          (let ((finishes (yeah-finish-answer--records session "finish")))
            (should finishes)
            (should (equal answer (plist-get (car finishes) :answer)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-finish-answer-outlives-midroad-words ()
  "Words the run wrote mid-road do not silence the answer of the finish."
  (let* ((root (make-temp-file "yeah-finish-midroad-" t))
         (session (yeah-session-open "finish-midroad" root))
         (asks 0)
         (narration "План такой: сначала спросим время, потом ответим человеку целиком.")
         (answer "Вот сам ответ человеку: время спросили, и ответ доставлен целиком.")
         (turn (yeah-turn-run
                session "answer the person"
                (lambda (_prompt callback)
                  (setq asks (1+ asks))
                  ;; The wire: the words of the leg stream beside the
                  ;; call, and the next leg rides the continuation of
                  ;; the call -- the transport runs the tool, answers
                  ;; the continuation with its result, and the answers
                  ;; of the next leg arrive at the same callback.
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name "now")
                                       nil
                                       (lambda (_value)
                                         (funcall callback
                                                  (list 'tool-call
                                                        (list (list :name "finish")
                                                              (list "the report" answer)
                                                              nil))))))
                           (list :yeah-streamed-text narration)))
                (lambda (_request)
                  (list :effect :allow :reply :once :auto t
                        :reason "the rules allow the read of the clock"))
                60000 3)))
    (unwind-protect
        (progn
          (yeah-finish-answer--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          ;; The narration stands mid-road: a tool executed after it...
          (should (cl-find-if
                   (lambda (r)
                     (and (equal "tool-end" (plist-get r :type))
                          (equal "now" (plist-get r :tool))
                          (eq (plist-get r :ok) t)))
                   (yeah-finish-answer--records session "tool-end")))
          ;; ...and the answer still reached the person, once.
          (let ((delivered (cl-find-if
                            (lambda (r) (plist-get r :from-finish))
                            (yeah-finish-answer--records session
                                                        "assistant-message"))))
            (should delivered)
            (should (equal answer (plist-get delivered :payload))))
          (let ((finishes (yeah-finish-answer--records session "finish")))
            (should finishes)
            (should (equal answer (plist-get (car finishes) :answer)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-finish-without-answer-and-midroad-words-stays-accepted ()
  "Mid-road words are words: a wordless finish beside them is not refused."
  (let* ((root (make-temp-file "yeah-finish-midroad-noanswer-" t))
         (session (yeah-session-open "finish-midroad-noanswer" root))
         (asks 0)
         (narration "План такой: сначала спросим время, потом ответим человеку целиком.")
         (turn (yeah-turn-run
                session "answer the person"
                (lambda (_prompt callback)
                  (setq asks (1+ asks))
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name "finish")
                                       (list "the report" "")
                                       nil))
                           (list :yeah-streamed-text narration)))
                nil 60000 3)))
    (unwind-protect
        (progn
          (yeah-finish-answer--wait turn)
          ;; The run that already delivered words ends on its wordless
          ;; finish as it always did -- no ladder, no delivery.
          (should (eq (yeah-turn-state turn) 'completed))
          (should (= asks 1))
          (should-not (cl-find-if
                       (lambda (r)
                         (and (equal "tool-end" (plist-get r :type))
                              (equal "finish" (plist-get r :tool))
                              (eq (plist-get r :ok) :false)))
                       (yeah-finish-answer--records session "tool-end")))
          (let ((messages (yeah-finish-answer--records session
                                                       "assistant-message")))
            (should (= (length messages) 1))
            (should (equal narration (plist-get (car messages) :payload)))
            (should-not (plist-get (car messages) :from-finish))
            (should-not (plist-get (car messages) :from-summary))))
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-turn-finish-answer)
;;; test-yeah-turn-finish-answer.el ends here
