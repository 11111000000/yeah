;;; test-yeah-disciplines-self.el --- the self-discipline names unknown and the instrument -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i287: the self-template told the model its body is stamped in
;; the journal but never said that a body fact absent from the stamp is
;; UNKNOWN rather than guessed, never named the instrument of the live
;; Emacs version, and never warned against measuring one's own journal
;; with a bare prefix the session's own commands contain.  These tests
;; hold the four rules in the text the session hears.
;;
;; Control: removing one rule from the template reddens the matching
;; assertion -- the check bites by the real assertion, not by a crash.

;;; Code:

(require 'ert)
(require 'yeah-disciplines)

(ert-deftest yeah-disciplines/self-text-names-unknown-not-guessing ()
  "A body fact the stamp does not carry is unknown, not invented."
  (let ((text (yeah-discipline-self-text)))
    (should (string-match-p "unknown" text))
    (should (string-match-p "invent a version, a commit, or a path" text))))

(ert-deftest yeah-disciplines/self-text-names-the-instrument ()
  "The live Emacs version answers debrief_text, not memory."
  (should (string-match-p "debrief_text" (yeah-discipline-self-text))))

(ert-deftest yeah-disciplines/self-text-measures-cheap-first ()
  "The decisive fact is measured first and cheaply."
  (should (string-match-p "Measure the decisive fact" (yeah-discipline-self-text))))

(ert-deftest yeah-disciplines/self-text-bars-self-contamination ()
  "Measuring one's own journal filters by the full turn_id, never a bare prefix."
  (should (string-match-p "turn_id" (yeah-discipline-self-text))))

(ert-deftest yeah-disciplines/self-text-formats-one-number-only ()
  "The block keeps exactly one %d: the live threshold appears, no format error."
  (let ((text (yeah-discipline-self-text)))
    (should (string-match-p (number-to-string yeah-turn-delivery-min-text-chars)
                            text))
    (should-not (string-match-p "%d" text))))

(provide 'test-yeah-disciplines-self)
;;; test-yeah-disciplines-self.el ends here
