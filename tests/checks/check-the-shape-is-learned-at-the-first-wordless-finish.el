;;; check-the-shape-is-learned-at-the-first-wordless-finish.el --- the proof comes early -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Wave i116 earned the provider shape only at the bottom of the
;; ladder -- the memory was written when the delivery from thinking
;; already fired -- and the models that compose in thinking every run
;; paid the discovery again and again: the live session of 2026-12-19
;; (session-10-65c5a) ran six of its seven turns that way.  Wave i188
;; moves the proof to the first wordless finish: a run whose thinking
;; holds the composition teaches the session at the first refusal, the
;; same run delivers on its second wordless finish, and the next run
;; of the same model skips the ladder's asking.
;;
;; The check holds one session and two runs, then a boundary: a model
;; whose thinking holds no composition earns no memory, whatever it
;; finishes.  The first run is answered twice (the truth, then the
;; delivery); the second run is answered once; the boundary run is
;; refused to its budget and leaves the shape unknown.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(yeah-turn--remember-provider-shape turn)/(progn)/' lib/yeah-turn.el
;;
;; Exit codes: 0 -- the proof comes at the first wordless finish; 1 --
;; the run pays for the discovery the composition already made.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-builtins)
(require 'yeah-session)
(require 'yeah-turn)

(defvar yeah-check--asks 0
  "How many times the fake model answered, over the whole check.")

(defun yeah-check--composition (ask)
  "Return the composition the fake model writes on its ASK-th answer.
The second and later answers carry THE-FINAL-COMPOSITION, the marker
the check reads in the delivery."
  (concat (make-string 600 (+ ?a ask -1))
          (if (>= ask 2) " THE-FINAL-COMPOSITION " (format " draft %d " ask))
          (make-string 600 (+ ?b ask -1))))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not
   (lambda (record)
     (equal type (plist-get record :type)))
   records))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-shape-early" t))
         (session (yeah-session-open "shape-early" root))
         (transport
          (lambda (_prompt callback)
            (setq yeah-check--asks (1+ yeah-check--asks))
            (funcall callback
                     (cons 'reasoning
                           (yeah-check--composition yeah-check--asks)))
            (funcall callback
                     (list 'tool-call
                           (list (list :name "finish")
                                 (list "the answer was delivered as text")
                                 nil)))))
         (answerer (lambda (request)
                     (or (yeah-approval-no-question-decision request)
                         (yeah-approval-policy-decision request))))
         (turn1 nil)
         (turn2 nil)
         (asks-after-first 0))
    (setq turn1 (yeah-turn-run session "answer the person" transport answerer 60000 3))
    (yeah-check--wait turn1)
    (setq asks-after-first yeah-check--asks)
    (setq turn2 (yeah-turn-run session "answer again" transport answerer 60000 3))
    (yeah-check--wait turn2)
    (let* ((records (yeah-session-records session))
           (messages (yeah-check--records-of-type records "assistant-message"))
           (nudges (yeah-check--records-of-type records "nudge"))
           (run1 (yeah-turn-id turn1))
           (run2 (yeah-turn-id turn2))
           (run2-nudges (cl-remove-if-not
                         (lambda (r)
                           (equal run2 (plist-get r :run_id)))
                         nudges))
           (bottom1 (cl-find-if
                     (lambda (r) (plist-get r :from-thinking))
                     (cl-remove-if-not
                      (lambda (r) (equal run1 (plist-get r :run_id)))
                      messages)))
           (bottom2 (cl-find-if
                     (lambda (r) (plist-get r :from-thinking))
                     (cl-remove-if-not
                      (lambda (r) (equal run2 (plist-get r :run_id)))
                      messages))))
      (unless (eq (yeah-turn-state turn1) 'completed)
        (push (format "the first run did not complete: %S" (yeah-turn-state turn1))
              failures))
      (unless (eq (yeah-turn-state turn2) 'completed)
        (push (format "the second run did not complete: %S" (yeah-turn-state turn2))
              failures))
      ;; The first run is answered twice: the truth at the first
      ;; wordless finish, the delivery at the second -- the memory was
      ;; earned at the refusal, not at the bottom of the ladder.
      (unless (= 2 asks-after-first)
        (push (format "the first run was answered %d times, not two"
                      asks-after-first)
              failures))
      (unless (and bottom1
                   (string-match-p "THE-FINAL-COMPOSITION"
                                   (or (plist-get bottom1 :payload) "")))
        (push "the first run did not deliver its composition" failures))
      ;; The second run is one request long: the session remembered.
      (unless (= 3 yeah-check--asks)
        (push (format "the second run was answered %d times, not one"
                      (1- yeah-check--asks))
              failures))
      (unless (null run2-nudges)
        (push (format "the second run paid %d nudges the memory owed it"
                      (length run2-nudges))
              failures))
      (unless (and bottom2
                   (string-match-p "THE-FINAL-COMPOSITION"
                                   (or (plist-get bottom2 :payload) "")))
        (push "the second run did not deliver its composition" failures))
      ;; The boundary: a model whose thinking holds no composition
      ;; earns no memory, whatever it finishes.  The run is refused to
      ;; its budget, nothing is delivered, and the shape stays
      ;; unknown -- the shortcut must not be earned by a wordless
      ;; finish alone.
      (let* ((boundary-root (make-temp-file "yeah-shape-boundary" t))
             (boundary-session (yeah-session-open "shape-boundary" boundary-root))
             (silent-transport
              (lambda (_prompt callback)
                (setq yeah-check--asks (1+ yeah-check--asks))
                (funcall callback
                         (list 'tool-call
                               (list (list :name "finish")
                                     (list "work reported without a message")
                                     nil)))))
             (boundary nil))
        (unwind-protect
            (progn
              (setq boundary (yeah-turn-run boundary-session "do the work"
                                           silent-transport answerer 60000 2))
              (yeah-check--wait boundary)
              (unless (eq (yeah-turn-state boundary) 'failed)
                (push (format "the boundary run did not fail: %S"
                              (yeah-turn-state boundary))
                      failures))
              (when (yeah-turn--provider-shape-known-p boundary)
                (push "a run without a composition in its thinking earned the shape memory"
                      failures))
              (let ((delivered (cl-remove-if-not
                                (lambda (r)
                                  (and (equal "assistant-message" (plist-get r :type))
                                       (equal (yeah-turn-id boundary) (plist-get r :run_id))))
                                (yeah-session-records boundary-session))))
                (unless (null delivered)
                  (push "the boundary run delivered words it never wrote"
                        failures))))
          (ignore-errors (delete-directory boundary-root t)))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "shape-early: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-shape-is-learned-at-the-first-wordless-finish.el ends here
