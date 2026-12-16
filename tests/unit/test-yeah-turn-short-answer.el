;;; test-yeah-turn-short-answer.el --- a repeated short answer is an answer -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live run of 2026-12-19 answered `OK' on the message channel at
;; every ask, and the delivery guards threw the word away at every
;; ask: below the substance threshold it is a stray, and a run whose
;; only words are a stray ends refused, or ends with its thinking
;; delivered over the word the model chose.  But a short text seen
;; once is noise and a short text seen on two asks and more is the
;; answer the model kept choosing -- the repeat is the fact that
;; turns the stray honest.

;; Wave short-answer-delivery:

;; 1. The answer road counts the short texts it journals as strays.
;;
;; 2. `yeah-turn--repeated-short-answer-p' trusts the repeat; the
;;    guards of the delivery -- the refusal of a wordless finish, the
;;    bottom-of-thinking ladder -- hold their hands off a run that
;;    already spoke.
;;
;; 3. `yeah-turn--promote-repeated-short-answer' journals the word as
;;    an `assistant-message' marked `:short', once per run, before
;;    the finish record and before every guard that measures the run.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-short-answer-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-short-answer-test--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(ert-deftest yeah-turn-repeated-short-answer-is-delivered ()
  "A short answer repeated on three asks is the word of the model:
the finish beside it is not refused, the run completes, the word is
journaled as a message marked `:short', and nothing is delivered
from the thinking over it."
  (let* ((root (make-temp-file "yeah-short-repeat-" t))
         (session (yeah-session-open "session-short" root))
         (asks 0)
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   (if (<= asks 3)
                       ;; The live shape: the model answers `OK' on
                       ;; the message channel at every ask.
                       (funcall callback "OK")
                     ;; Then it finishes; the word it kept choosing
                     ;; is already on the record twice and more.
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "the answer was OK")
                                          nil)))))
                 nil 60000 3))
          (yeah-short-answer-test--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (= asks 4))
          ;; Every stray stayed a stray: the word travels no wire on
          ;; the road that counts it.
          (let ((strays (yeah-short-answer-test--records session "stray-text")))
            (should (= 3 (length strays))))
          ;; The repeated word is the message of the run: exactly one
          ;; `assistant-message', payload `OK', marked `:short', and
          ;; nothing delivered from the thinking over it.
          (let ((messages (yeah-short-answer-test--records
                           session "assistant-message")))
            (should (= 1 (length messages)))
            (should (equal "OK" (plist-get (car messages) :payload)))
            (should (eq (plist-get (car messages) :short) t))
            (should (null (plist-get (car messages) :from-thinking)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-lone-short-answer-stays-a-stray ()
  "A short text seen once is a stray, exactly as before the wave:
the wordless finish is refused, and the final block of the thinking
is delivered over the stray, marked `:from-thinking'."
  (let* ((root (make-temp-file "yeah-short-stray-" t))
         (session (yeah-session-open "session-stray" root))
         (asks 0)
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   (if (= asks 1)
                       ;; The first ask: a lone stray letter, no
                       ;; tools, no thinking.
                       (funcall callback "T")
                     ;; Every later ask: substantial thinking first,
                     ;; then a lone finish, no message text anywhere.
                     ;; The transport of a streamed answer calls the
                     ;; callback for the reasoning and for the calls
                     ;; of the model in turn (wave i39): one call with
                     ;; both shapes drops the call and hangs the run.
                     (progn
                       (funcall callback
                                (cons 'reasoning (make-string 600 ?a)))
                       (funcall callback
                                (list 'tool-call
                                      (list (list :name "finish")
                                            (list "done")
                                            nil))))))
                 nil 60000 3))
          (yeah-short-answer-test--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (>= asks 4))
          ;; The stray stays a stray, the composition from thinking
          ;; is the delivered message, and no short word is promoted.
          (let ((strays (yeah-short-answer-test--records session "stray-text"))
                (messages (yeah-short-answer-test--records
                           session "assistant-message")))
            (should (= 1 (length strays)))
            (should (equal "T" (plist-get (car strays) :payload)))
            (should (= 1 (length messages)))
            (should (>= (length (plist-get (car messages) :payload))
                        yeah-turn-delivery-thinking-min-chars))
            (should (eq (plist-get (car messages) :from-thinking) t))
            (should (null (plist-get (car messages) :short)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-lone-short-answer-is-never-promoted ()
  "One short answer and one substantive answer: the short word is
counted once and never promoted, the substantive answer is a plain
message, and the finish rides on the delivered words.  Control: making
the repeat threshold 1 reds the count assertions."
  (let* ((root (make-temp-file "yeah-short-count-" t))
         (session (yeah-session-open "session-count" root))
         (asks 0)
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   (cond
                    ((= asks 1)
                     (funcall callback "OK"))
                    ((= asks 2)
                     (funcall callback (make-string 80 ?x)))
                    (t
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "done")
                                          nil))))))
                 nil 60000 3))
          (let ((deadline (+ (float-time) 10)))
            (while (and (not (yeah-turn-done turn))
                        (< (float-time) deadline))
              (accept-process-output nil 0.02)))
          (should (eq (yeah-turn-state turn) 'completed))
          (should (= asks 3))
          (let ((messages (yeah-short-answer-test--records
                           session "assistant-message")))
            (should (= 1 (length messages)))
            (should (equal (make-string 80 ?x)
                           (plist-get (car messages) :payload)))
            (should (null (plist-get (car messages) :short))))
          (should (equal 1 (yeah-turn--repeat-count turn "OK")))
          (should (equal 0 (yeah-turn--repeat-count turn
                                                (make-string 80 ?x)))))
      (ignore-errors (delete-directory root t)))))


;;; test-yeah-turn-short-answer.el ends here.
