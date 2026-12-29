;;; test-yeah-turn-fast-path.el --- a correct first answer ends in one round-trip -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The fast path is the contract the kernel owes a model that does
;; everything right on the first ask: a substantive answer on the
;; message channel and `finish' in the same batch complete the run in
;; ONE round-trip with ZERO nudges.  The live probes of 2026-12-16
;; showed the model rarely takes the road; this test pins the road
;; itself, so no future guard can tax the correct answer.  Control:
;; making the completion nudge fire on delivered answers reds the
;; nudge count; removing the delivery promotion reds the finish
;; acceptance.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-fast-path--records (session type)
  "Return the records of TYPE the journal of SESSION holds."
  (cl-remove-if-not (lambda (r) (equal type (plist-get r :type)))
                    (plist-get session :records)))

(ert-deftest yeah-turn-fast-path-one-ask-zero-nudges ()
  "A substantive streamed answer beside `finish' completes the run in
one transport call with no nudge record: the correct first answer is
never taxed.  Control: any guard that fires on a delivered answer
adds a nudge record and reds this test."
  (let* ((root (make-temp-file "yeah-fast-path-" t))
         (session (yeah-session-open "session-fast-path" root))
         (asks 0)
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run
                 session "Answer briefly: is 2+2 equal to 4?"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   ;; The model does everything right at once: a
                   ;; complete answer on the message channel and the
                   ;; finish call in the same batch.
                   (funcall callback
                            (list 'tool-call
                                  (list (list :name "finish")
                                        (list "answered")
                                        nil))
                            (list :yeah-streamed-text
                                  "Yes, 2+2 equals 4; the arithmetic is verified and complete.")))
                 nil 60000 3))
          (let ((deadline (+ (float-time) 10)))
            (while (and (not (yeah-turn-done turn))
                        (< (float-time) deadline))
              (accept-process-output nil 0.02)))
          (should (eq (yeah-turn-state turn) 'completed))
          (should (= 1 asks))
          (should (null (yeah-fast-path--records session "nudge")))
          ;; The answer reached the person as a message, and the
          ;; finish was not refused.
          (should (yeah-fast-path--records session "assistant-message"))
          (let ((ends (yeah-fast-path--records session "tool-end")))
            (should (cl-find-if
                     (lambda (r)
                       (and (equal "finish" (plist-get r :tool))
                            (not (eq :false (plist-get r :ok)))))
                     ends))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-acp-answer-discipline-names-the-fast-path ()
  "The answer discipline teaches the model the shape of the fast path:
one turn, the same composition emitted as the message, a sentence for
a bare word.  Control: dropping any of the three lines reds the
matching should."
  (require 'yeah-acp)
  (let ((text (yeah-acp--answer-discipline)))
    (should (string-match-p "in the same turn" text))
    (should (string-match-p "same composition" text))
    (should (string-match-p "sentence that" text))
    (should (string-match-p "carries it" text))))

;;; test-yeah-turn-fast-path.el ends here
