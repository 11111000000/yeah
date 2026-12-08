;;; test-yeah-gptel-reasoning-stream.el --- the road arrives while it is written -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The panel of Thinking of a live session showed "waiting for the
;; provider" for the whole wait: the provider writes the reasoning as
;; it goes (the raw stream of 2026-12-08 carried one hundred and
;; thirty-nine deltas over a second), but gptel hands the road to the
;; run only when the response ends.  The advice of yeah-gptel hands
;; every new piece to the run as it arrives; these tests hold the
;; dispatch to its word.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-gptel)

(ert-deftest yeah-gptel-reasoning-advice-dispatches-the-new-piece ()
  (let* ((sent nil)
         (callback (lambda (response _info)
                     (when (and (consp response) (eq (car response) 'reasoning))
                       (push (cdr response) sent))))
         (info (list :reasoning "the road begins here and goes far enough"
                     :callback callback
                     :reasoning-block nil)))
    (yeah-gptel--reasoning-delta-advice nil info)
    (should (equal (nreverse sent)
                   (list "the road begins here and goes far enough")))
    (should (= (plist-get info :yeah-reasoning-sent)
               (length "the road begins here and goes far enough")))
    ;; A round that brings no new reasoning dispatches nothing.
    (yeah-gptel--reasoning-delta-advice nil info)
    (should (= (length sent) 1))
    ;; The next piece travels as its own tail.
    (plist-put info :reasoning
               (concat (plist-get info :reasoning) " and continues far into the night"))
    (yeah-gptel--reasoning-delta-advice nil info)
    (should (equal (nreverse sent)
                   (list "the road begins here and goes far enough"
                         " and continues far into the night")))))

(ert-deftest yeah-gptel-reasoning-advice-waits-for-a-short-tail ()
  ;; A piece shorter than the carve waits for the next round: the wire
  ;; carries the road in sentences and not in syllables.
  (let* ((sent nil)
         (callback (lambda (response _info)
                     (when (and (consp response) (eq (car response) 'reasoning))
                       (push (cdr response) sent))))
         (info (list :reasoning "abcdef"
                     :callback callback
                     :yeah-reasoning-sent 3
                     :reasoning-block nil)))
    (yeah-gptel--reasoning-delta-advice nil info)
    (should (null sent))))

(ert-deftest yeah-gptel-reasoning-advice-flushes-at-the-end-of-the-block ()
  (let* ((sent nil)
         (callback (lambda (response _info)
                     (when (and (consp response) (eq (car response) 'reasoning))
                       (push (cdr response) sent))))
         (info (list :reasoning "abc" :callback callback
                     :yeah-reasoning-sent 3 :reasoning-block nil)))
    ;; A short tail waits for the end of the reasoning block.
    (plist-put info :reasoning "abcdef")
    (yeah-gptel--reasoning-delta-advice nil info)
    (should (null sent))
    ;; The end of the block flushes whatever its size.
    (plist-put info :reasoning-block t)
    (yeah-gptel--reasoning-delta-advice nil info)
    (should (equal (nreverse sent) (list "def")))))

(ert-deftest yeah-gptel-reasoning-advice-is-silent-for-foreign-requests ()
  ;; An info without a callback, or with a non-string reasoning, is
  ;; nobody the advice answers.
  (should-not (yeah-gptel--reasoning-delta-advice
               nil (list :reasoning "text")))
  (should-not (yeah-gptel--reasoning-delta-advice
               nil (list :reasoning 42 :callback (lambda (&rest _)))))
  (let ((yeah-gptel-stream-reasoning nil)
        (called nil))
    (yeah-gptel--reasoning-delta-advice
     nil (list :reasoning "text" :callback (lambda (&rest _) (setq called t))))
    (should-not called)))

(ert-deftest yeah-gptel-reasoning-advice-survives-a-shrunk-accumulator ()
  ;; The live run of 2026-12-08 17:21 died with "Args out of range": the
  ;; parser replaced the accumulated road with a shorter text (gptel
  ;; resets `:reasoning' after its own dispatch, and a done reasoning
  ;; item replaces the text), and the advice sliced the new text by the
  ;; offset of the old one.  A shrunken accumulator is a new road: the
  ;; advice starts over from zero instead of signaling.
  (let* ((sent nil)
         (callback (lambda (response _info)
                     (when (and (consp response) (eq (car response) 'reasoning))
                       (push (cdr response) sent))))
         (info (list :reasoning " and commands inside the session"
                     :callback callback
                     :yeah-reasoning-sent 48
                     :reasoning-block nil)))
    (yeah-gptel--reasoning-delta-advice nil info)
    (should (equal (nreverse sent)
                   (list " and commands inside the session")))
    (should (= (plist-get info :yeah-reasoning-sent)
               (length " and commands inside the session")))
    ;; A longer accumulator that follows still slices from where the
    ;; new road was sent: the tail is long enough to pass the carve.
    (plist-put info :reasoning
               (concat (plist-get info :reasoning)
                       " directory that reaches the carve bound"))
    (yeah-gptel--reasoning-delta-advice nil info)
    (should (equal (nreverse sent)
                   (list " and commands inside the session"
                         " directory that reaches the carve bound")))))

(provide 'test-yeah-gptel-reasoning-stream)
;;; test-yeah-gptel-reasoning-stream.el ends here
