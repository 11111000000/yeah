;;; test-yeah-turn-guidance-artifacts.el --- the guidance carries the artifacts -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The guidance of a mode names the rules that the live run of
;; 2026-12-03 missed: the run edited its own report through bash and
;; reported its result in words instead of calling `finish'.  The
;; nudge that answers a report carries the files the run changed, and
;; a repeated nudge demands the exact call.  No network is touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-turn)

(ert-deftest yeah-acp-the-guidance-names-the-artifacts-and-the-finish ()
  "The guidance of a mode names the tools of the artifacts and the finish."
  (let ((text (yeah-acp--mode-guidance "plan")))
    (should (string-match "edit and write tools" text))
    (should (string-match "a report in words does not end it" text))
    (should (string-match "finish" text))))

(ert-deftest yeah-turn-the-result-nudge-carries-the-artifacts ()
  "The nudge that answers a report names the files the run changed."
  (let ((turn (yeah-turn--make)))
    (push (cons "edit"
                "Replaced 1 occurrence; tick 36; saved.\nThe file on disk: lib/yeah-turn.el")
          (yeah-turn-work-state turn))
    (let ((text (yeah-turn--nudge-result-text turn)))
      (should (string-match "The run changed these files: lib/yeah-turn\\.el" text))
      ;; The exact call rides with the first nudge: the session of
      ;; 2026-12-03 evening lost a roundtrip between the nudges.
      (should (string-match "Make this call now: `finish'" text)))))

(ert-deftest yeah-turn-a-repeated-result-nudge-demands-the-finish-call ()
  "A repeated nudge says the exact call: finish, with the summary."
  (let ((turn (yeah-turn--make)))
    (setf (yeah-turn-nudges turn) 2)
    (let ((text (yeah-turn--nudge-result-text turn)))
      (should (string-match "Make this call now: `finish', with the summary" text)))))

(ert-deftest yeah-acp-the-guidance-names-the-session-it-lives-in ()
  "The identity of the run rides with the guidance: id and journal path."
  (let ((session (list :id "session-x" :path "/tmp/yeah/x.jsonl")))
    (let ((text (yeah-acp--session-identity session)))
      (should (string-match "session-x" text))
      (should (string-match "/tmp/yeah/x\\.jsonl" text))
      (should (string-match "journal-query without a path reads it" text)))
    ;; A run without a session says nothing about one.
    (should (null (yeah-acp--session-identity nil)))))

(provide 'test-yeah-turn-guidance-artifacts)
;;; test-yeah-turn-guidance-artifacts.el ends here
