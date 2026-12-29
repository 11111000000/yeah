;;; test-yeah-turn-delivered-verdict.el --- a delivered answer is never failed -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The live run of 2026-12-29 (session-3-c0617c) of the spent output
;; budget: the model answered the refusal road with its full answer as
;; message text -- the person held the words -- and the run still ended
;; `failed', because the exit call never landed.  Two defects made the
;; false verdict: `yeah-turn--end-on-report' confused "no exit call"
;; with "no answer" and failed a run whose answer was delivered, and
;; the spent-output demand asked the model to "write the answer as the
;; text of your message" over an answer it had already written, which
;; is what produced the second and third copies.
;;
;; These tests bind the repair (wave i297): the verdict completes a
;; delivered run assisted with the delivered words as the summary; the
;; demand asks only for the exit call; the nudge for a report does the
;; same.  The control that bites: with the delivered-check of EDIT 1
;; forced false, the same scripted run ends failed.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-delivered-verdict-test--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-delivered-verdict-test--answer ()
  "Return a message long enough to count as a delivered answer.
The length passes `yeah-turn-delivery-min-text-chars' (32) by a wide
margin so the guard of wave i75 -- a stray token is not words -- never
mistakes it for one."
  (concat "The analysis is delivered: the harness ends the run on the "
          "report road and the verdict records the cause in the journal "
          "as the reader expects."))

(ert-deftest yeah-turn-delivered-verdict-end-on-report-completes-assisted ()
  "The verdict honours a delivered answer: `end-on-report' completes the
run assisted with the delivered words as the summary, not failed.
Without the delivered-check the same road ends failed -- the false
success in reverse: the person held the answer and the journal says the
run did not finish (the live run of 2026-12-29, wave i297)."
  (let* ((root (make-temp-file "yeah-delivered-verdict-" t))
         (session (yeah-session-open "session-delivered" root))
         (turn (yeah-turn--make :session session :id "t-delivered")))
    (yeah-turn--tick turn 'user-prompt)
    (unwind-protect
        (progn
          ;; The answer the person holds: a substantive delivered
          ;; assistant-message of this run, no progress note.
          (yeah-turn--write turn "assistant-message"
                            (yeah-turn--context turn)
                            :payload (yeah-delivered-verdict-test--answer))
          (should (yeah-turn--delivered-text-p turn))
          ;; The run answered: the state machine stands at post-decide,
          ;; where the no-tool-calls of the assisted finish lands on
          ;; completed (idle -> deciding -> post-decide -> completed).
          (yeah-turn--tick turn 'stream-end)
          (yeah-turn--end-on-report turn "the model did not report")
          (should (eq (yeah-turn-state turn) 'completed))
          (let* ((records (yeah-delivered-verdict-test--records root "session-delivered"))
                 (finish (car (cl-remove-if-not
                               (lambda (r) (equal (plist-get r :type) "finish"))
                               records))))
            (should finish)
            (should (eq (plist-get finish :assisted) t))
            ;; The summary carries the delivered words, not a placeholder.
            (should (string-match-p "analysis is delivered"
                                    (plist-get finish :summary)))
            (should (null (cl-find-if
                           (lambda (r) (equal (plist-get r :type) "turn-failed"))
                           records))))
          ;; The control that bites: with the delivered fact forced away,
          ;; the strict verdict stands and the run ends failed.
          (let* ((session2 (yeah-session-open "session-control" root))
                 (turn2 (yeah-turn--make :session session2 :id "t-control")))
            (yeah-turn--write turn2 "assistant-message"
                              (yeah-turn--context turn2)
                              :payload (yeah-delivered-verdict-test--answer))
            (yeah-turn--tick turn2 'stream-end)
            (cl-letf (((symbol-function 'yeah-turn--delivered-text-p)
                       (lambda (_) nil)))
              (yeah-turn--end-on-report turn2 "the model did not report"))
            (should (eq (yeah-turn-state turn2) 'failed))
            (let ((records2 (yeah-delivered-verdict-test--records root "session-control")))
              (should (cl-find-if
                       (lambda (r) (equal (plist-get r :type) "unfinished"))
                       records2))
              (should (null (cl-find-if
                             (lambda (r) (equal (plist-get r :type) "finish"))
                             records2))))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-delivered-verdict-assistance-off-stays-strict ()
  "With the assistance switch off the strict verdict stands: a run
asked to report and never making the exit call ends failed even when
the words were delivered -- the switch governs this road too (wave
i297)."
  (let ((yeah-turn-finish-assisted nil))
    (let* ((root (make-temp-file "yeah-delivered-off-" t))
           (session (yeah-session-open "session-off" root))
           (turn (yeah-turn--make :session session :id "t-off")))
      (yeah-turn--tick turn 'user-prompt)
      (unwind-protect
          (progn
            (yeah-turn--write turn "assistant-message"
                              (yeah-turn--context turn)
                              :payload (yeah-delivered-verdict-test--answer))
            (should (yeah-turn--delivered-text-p turn))
            (yeah-turn--tick turn 'stream-end)
            (yeah-turn--end-on-report turn "the model did not report")
            (should (eq (yeah-turn-state turn) 'failed))
            (let ((records (yeah-delivered-verdict-test--records root "session-off")))
              (should (null (cl-find-if
                             (lambda (r) (equal (plist-get r :type) "finish"))
                             records)))
              ;; The bottom of the ladder is untouched: no thinking to
              ;; deliver, so the unfinished record names the cause.
              (should (cl-find-if
                       (lambda (r) (equal (plist-get r :type) "unfinished"))
                       records))))
        (ignore-errors (delete-directory root t))))))

(ert-deftest yeah-turn-delivered-verdict-demand-does-not-redemand-answer ()
  "The spent-output demand over a delivered answer asks for the exit
call only: it must not ask to write the answer again (the duplicate
answers of the live run of 2026-12-29) and it keeps naming the tokens
spent."
  (let* ((root (make-temp-file "yeah-delivered-demand-" t))
         (session (yeah-session-open "session-demand" root))
         (turn (yeah-turn--make :session session :id "t-demand")))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 30000)
          (setf (yeah-turn-max-output turn) 32768)
          ;; Undelivered: the old demand stands, answer-road included.
          (let ((text (yeah-turn--output-report-text turn)))
            (should (string-match-p "spent: 30000 of 32768 tokens" text))
            (should (string-match-p "the text of your message" text))
            (should (string-match-p "call `handoff'" text)))
          ;; Delivered: no re-demand of the answer, only the exit call.
          (yeah-turn--write turn "assistant-message"
                            (yeah-turn--context turn)
                            :payload (yeah-delivered-verdict-test--answer))
          (should (yeah-turn--delivered-text-p turn))
          (let ((text (yeah-turn--output-report-text turn)))
            (should (string-match-p "spent: 30000 of 32768 tokens" text))
            (should-not (string-match-p "write the answer as the text" text))
            (should-not (string-match-p "the text of your message" text))
            (should (string-match-p "already delivered" text))
            (should (string-match-p "call `finish' now" text))
            (should (string-match-p "one-line summary" text))
            (should (string-match-p "`handoff' if the work is not done" text))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-delivered-verdict-nudge-asks-only-the-exit ()
  "The nudge for a report that is not a completion, over a delivered
answer, asks for the exit call alone -- not another writing of the
answer (wave i297)."
  (let* ((root (make-temp-file "yeah-delivered-nudge-" t))
         (session (yeah-session-open "session-nudge" root))
         (turn (yeah-turn--make :session session :id "t-nudge")))
    (unwind-protect
        (progn
          ;; Undelivered: the nudge keeps the work state and the report
          ;; demand it always carried.
          (let ((text (yeah-turn--nudge-result-text turn)))
            (should (string-match-p "not a completion" text))
            (should (string-match-p "continue with the tools" text)))
          ;; Delivered: the exit call, nothing else.
          (yeah-turn--write turn "assistant-message"
                            (yeah-turn--context turn)
                            :payload (yeah-delivered-verdict-test--answer))
          (should (yeah-turn--delivered-text-p turn))
          (let ((text (yeah-turn--nudge-result-text turn)))
            (should (string-match-p "already holds your answer" text))
            (should (string-match-p "do not write it again" text))
            (should (string-match-p "call of `finish'" text))
            (should (string-match-p "`handoff' if the work is not done" text))
            (should-not (string-match-p "write the answer as the text" text))))
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-turn-delivered-verdict)
;;; test-yeah-turn-delivered-verdict.el ends here
