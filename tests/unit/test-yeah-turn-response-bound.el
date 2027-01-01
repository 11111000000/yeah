;;; test-yeah-turn-response-bound.el --- the bound of one response gates the batch -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i335 (the first half of L9): a response the provider cut at the
;; bound of one response has its calls refused -- a cut in the middle
;; may have truncated a call's arguments.  The decision reads the
;; turn's own `yeah-turn-last-usage' (the numbers the usage write
;; already read from the info of the answer), and the bound is
;; `yeah-gptel-max-response-tokens'.  The knob nil leaves every
;; response unbounded, and the decision never fires.

;;; Code:

(require 'ert)
(require 'yeah-gptel)
(require 'yeah-session)
(require 'yeah-turn)

(ert-deftest yeah-turn-response-over-the-bound-is-detected ()
  "A response whose output reached the bound is over; a response
under it, and a response beside the knob nil, are not."
  (let* ((root (make-temp-file "yeah-response-bound-" t))
         (session (yeah-session-open "response-bound" root))
         (turn (yeah-turn--make :session session
                                :last-usage (list 500 20000 0 0))))
    (unwind-protect
        (progn
          (should (eq (yeah-turn--response-cut-p turn) 16384))
          (setf (yeah-turn-last-usage turn) (list 500 5000 0 0))
          (should-not (yeah-turn--response-cut-p turn))
          (let ((yeah-gptel-max-response-tokens nil))
            (setf (yeah-turn-last-usage turn) (list 500 20000 0 0))
            (should-not (yeah-turn--response-cut-p turn))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-response-cut-text-names-tokens-and-bound ()
  "The refusal names the tokens the cut response carried and the
bound it reached, and the road out."
  (let ((text (yeah-turn--response-cut-text 20000 16384)))
    (should (string-match-p "20000" text))
    (should (string-match-p "16384" text))
    (should (string-match-p "not executed" text))
    (should (string-match-p "fresh response" text))))

(ert-deftest yeah-turn-provider-word-names-the-cut ()
  "The finish reason the provider named decides: \"length\" is a cut
whatever the usage numbers say, and \"stop\" or \"tool_calls\" name a
whole response whose calls are not refused."
  (let* ((root (make-temp-file "yeah-response-bound-" t))
         (session (yeah-session-open "provider-word" root))
         (turn (yeah-turn--make :session session)))
    (unwind-protect
        (progn
          ;; The word of a cut response: the bound answers even when
          ;; the usage numbers never arrived.
          (setf (yeah-turn-last-stop-reason turn) "length")
          (should (eq (yeah-turn--response-cut-p turn) 16384))
          ;; The words of whole responses: no refusal, whatever the
          ;; usage carried.
          (setf (yeah-turn-last-stop-reason turn) "stop")
          (setf (yeah-turn-last-usage turn) (list 500 20000 0 0))
          (should-not (yeah-turn--response-cut-p turn))
          (setf (yeah-turn-last-stop-reason turn) "tool_calls")
          (should-not (yeah-turn--response-cut-p turn))
          ;; No word: the usage inference of wave i335 answers.
          (setf (yeah-turn-last-stop-reason turn) nil)
          (should (eq (yeah-turn--response-cut-p turn) 16384))
          (setf (yeah-turn-last-usage turn) (list 500 5000 0 0))
          (should-not (yeah-turn--response-cut-p turn)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-cut-text-names-the-provider-word ()
  "The refusal names the finish reason when the provider named one,
and stays silent about it when it did not."
  (let ((text (yeah-turn--response-cut-text 20000 16384 "length")))
    (should (string-match-p "20000" text))
    (should (string-match-p "16384" text))
    (should (string-match-p "finish_reason" text))
    (should (string-match-p "length" text))
    (should (string-match-p "not executed" text))
    (should (string-match-p "fresh response" text)))
  (let ((text (yeah-turn--response-cut-text 20000 16384)))
    (should (string-match-p "20000" text))
    (should-not (string-match-p "finish_reason" text)))
  ;; The word can arrive without usage numbers: no tokens is not a
  ;; crash, the refusal still names the bound.
  (let ((text (yeah-turn--response-cut-text nil 16384 "length")))
    (should (string-match-p "16384" text))
    (should (string-match-p "finish_reason" text))))

;;; test-yeah-turn-response-bound.el ends here
