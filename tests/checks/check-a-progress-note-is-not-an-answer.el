;;; check-a-progress-note-is-not-an-answer.el --- say is not the answer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The other agents keep the person informed while they work: one
;; short sentence between the steps.  The live sessions of Yeah had no
;; road for that sentence: every word on the message channel was taken
;; for the answer, so a model that wanted to say what it was doing
;; either stayed silent for minutes or ended its run on a note.

;; Wave i86 gives the model the tool `say': the note travels the
;; journal as an assistant-message marked `:progress', the wire of ACP
;; carries it as part of the transcript, and the delivery guard of the
;; finish counts it as exactly what it is -- a note about the work,
;; never the answer of the work.  The claim of this wave is the last
;; part: a finish that arrives after a progress note, with no other
;; words for the person, is refused with the truth exactly as if the
;; run had said nothing.
;;
;; Wave i301: the ladder's length is the kernel's documented contract,
;; not the check's memory of it.  Since wave i188 a run whose thinking
;; already holds the composition delivers on its SECOND wordless
;; finish (the provider-shape shortcut); the check was written at i86
;; and still demanded three asks.  The failure pre-dates wave i297
;; (measured at 6ec3477, 2026-12-29).  The contract under test is
;; unchanged: the note never buys the verdict, the first finish is
;; refused, and the delivered answer is the composition from thinking.

;; The model here is a FAKE with the live shape.  No network is
;; touched.

;; Exit codes: 0 -- the note is on the transcript and the guard is not
;; fooled by it; 1 -- a progress note bought the finish.

;;; Code:

(require 'cl-lib)
(require 'yeah-builtins)
(require 'yeah-approval)
(require 'yeah-session)
(require 'yeah-say)
(require 'yeah-turn)

(defconst yeah-check--note
  "Сейчас я собираю числа из журнала прогона и готовлю отчёт."
  "The progress note the fake model says: longer than the substance
threshold, so only the mark of the progress could let it count.")

(defvar yeah-check--asks 0
  "How many times the fake model answered.")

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

(defun yeah-check--continue-after-say (callback)
  "The continuation of the `say' call on CALLBACK: the composition
lands in the thinking and the finish claims a delivery."
  (funcall callback
           (cons 'reasoning
                 (concat (make-string 600 ?b)
                         " THE-FINAL-COMPOSITION ")))
  (funcall callback
           (list 'tool-call
                 (list (list :name "finish")
                       (list "the answer was delivered as text")
                       nil))))

(defun yeah-check--respond (asks callback)
  "The fake model answers ASKS the same way every time: it says the
progress note as a tool call whose continuation composes the answer in
thinking and finishes with a claim."
  (funcall callback
           (cons 'reasoning
                 (format "Composition %d: %s" asks
                         (concat (make-string 600 (+ ?a asks -1))
                                 " THE-FINAL-COMPOSITION "))))
  (funcall callback
           (list 'tool-call
                 (if (= asks 1)
                     (list (list :name "say")
                           (list yeah-check--note)
                           (lambda (_result)
                             (yeah-check--continue-after-say callback)))
                   (list (list :name "finish")
                         (list "the answer was delivered as text")
                         nil)))))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-progress" t))
         (session (yeah-session-open "progress-note" root))
         (turn nil))
    (setq turn
          (yeah-turn-run
           session "answer the person"
           (lambda (_prompt callback)
             (setq yeah-check--asks (1+ yeah-check--asks))
             (yeah-check--respond yeah-check--asks callback))
           (lambda (request)
             (or (yeah-approval-no-question-decision request)
                 (yeah-approval-policy-decision request)))
           60000 3))
    (yeah-check--wait turn)
    (let* ((records (yeah-session-records session))
           (messages (yeah-check--records-of-type records "assistant-message"))
           (progress (cl-remove-if-not
                      (lambda (r) (plist-get r :progress))
                      messages))
           (answers (cl-remove-if-not
                     (lambda (r) (not (plist-get r :progress)))
                     messages))
           (nudges (yeah-check--records-of-type records "nudge"))
           (finishes (yeah-check--records-of-type records "finish")))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format "the run did not complete: %S"
                      (yeah-turn-state turn))
              failures))
      (unless (>= (length progress) 1)
        (push "the progress note is not on the transcript as :progress"
              failures))
      (dolist (p progress)
        (unless (and (plist-get p :progress)
                     (equal yeah-check--note (plist-get p :payload)))
          (push "the progress note is wrong"
                failures)))
      (unless (and nudges
                   (string-match-p "no answer text"
                                   (plist-get (car nudges) :payload)))
        (push "the finish after the progress note was not refused: the note bought the verdict"
              failures))
      (unless (and (= 1 (length finishes))
                   (plist-get (car finishes) :from-thinking)
                   (string-match-p "THE-FINAL-COMPOSITION"
                                   (plist-get (car answers) :payload)))
        (push "the final finish does not carry the delivered composition"
              failures))
      (unless (and (= 1 (length answers))
                   (plist-get (car answers) :from-thinking))
        (push "the delivered composition is not the single non-progress answer"
              failures))
      ;; The i188 shortcut: the composition in the thinking at the
      ;; first finish remembers the shape, and the second wordless
      ;; finish delivers it.  Two asks are the ladder now.
      (unless (>= yeah-check--asks 2)
        (push (format "the run ended on ask %d" yeah-check--asks)
              failures)))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "progress-note: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-a-progress-note-is-not-an-answer.el ends here.
