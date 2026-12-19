;;; test-yeah-turn-spent-demand.el --- the spent demand names the handoff contract -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The live session of 2026-12-19 (session-2-4c26fe, micro-run 1)
;; died on the domino the spent demand left standing: the budget
;; nudge said "call `handoff' now" without naming the contract, the
;; model answered with a 1578-character `next_step' that referenced
;; /tmp/probe3.el -- a file the budget had refused to let it write --
;; and the handoff validator refused the call with no budget left to
;; correct it.  The run ended unfinished and the chain lost the wave
;; it carried.  The warning nudge (the threshold) already named the
;; limits; the spent demand names them too, at the moment the only
;; exit left is the handoff (wave i175).

;;; Code:

(require 'ert)
(require 'yeah-session)
(require 'yeah-turn)

(ert-deftest yeah-turn-spent-demand-names-the-handoff-contract ()
  "The spent-output demand names the limits of the handoff it demands.
A model that hears `handoff' as the only exit must hear the contract
of the call in the same breath: the `next_step' bound of 1024 and the
rule that a referenced file must exist.  The warning nudge named the
limits since wave i118; the spent demand kept them secret until the
live session of 2026-12-19 paid a whole wave for the silence."
  (let* ((root (make-temp-file "yeah-spent-demand-" t))
         (session (yeah-session-open "session-spent" root))
         (turn (yeah-turn--make :session session :id "t-spent")))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 30000)
          (setf (yeah-turn-max-output turn) 32768)
          (let ((text (yeah-turn--output-report-text turn)))
            (should (string-match-p "spent: 30000 of 32768 tokens" text))
            (should (string-match-p "call `handoff'" text))
            (should (string-match-p "at most 1024 characters" text))
            (should (string-match-p "names no file that does not exist" text))
            (should (string-match-p "the text of your message" text)))
          ;; The warning nudge keeps naming the limits it always named.
          (let ((warning (yeah-turn--output-warning-text turn)))
            (should (string-match-p "next_step', *1024 characters at most" warning))
            (should (string-match-p "1024 characters at most" warning))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-spent-demand-keeps-both-exits ()
  "The contract wording does not crowd the finish exit out of the demand.
The demand still names both exits of the micro-run architecture: a
task that is done ends in `finish' with the words on the message
channel -- the regression the live run of 2026-12-15 paid for."
  (let* ((root (make-temp-file "yeah-spent-exits-" t))
         (session (yeah-session-open "session-spent-exits" root))
         (turn (yeah-turn--make :session session :id "t-spent-exits")))
    (unwind-protect
        (progn
          (setf (yeah-turn-output-tokens turn) 30000)
          (setf (yeah-turn-max-output turn) 32768)
          (let ((text (yeah-turn--output-report-text turn)))
            (should (string-match-p "call `finish' now" text)))
          (let ((warning (yeah-turn--output-warning-text turn)))
            (should (string-match-p "the text of your message" warning))
            (should (string-match-p "call `finish'" warning))))
      (ignore-errors (delete-directory root t)))))

;;; test-yeah-turn-spent-demand.el ends here
