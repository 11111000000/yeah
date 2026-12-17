;;; yeah-exit-writer.el --- runs without a turn-end say their word -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The blind spot the self-knowledge cycle found: a run that a service
;; death left without a turn-end held no word in its journal -- 12
;; requests, no terminal record, no cost.  `yeah-exit-writer-close-runs'
;; closes such runs at the service exit: a usage summary of the run and
;; an `unfinished' that names the last event, abandoned when that event
;; was a permission answer the run never used.  A run with a turn-end is
;; not touched.  And the words the model composed in its thinking are
;; not left behind: when the final block of the thinking of the dead run
;; holds a composition (the threshold of the delivery guard), the kernel
;; delivers it as the message of the run before the service records --
;; the owner's wave of 2026-12-17: a death must not eat the answer the
;; model already wrote (the live session-9-5d3786 lost its final words
;; to the service death of 05:14:31).

;;; Code:

(require 'cl-lib)
(require 'yeah-events)
(require 'yeah-session)
(require 'yeah-turn nil t)

(defun yeah-exit-writer--composed-answer (records)
  "Return the composed answer in the final thinking of RECORDS, or nil.
RECORDS are the journal records of one run.  The road resets on every
tool-end (a refusal keeps the road, as the delivery guard reads it),
and the answer is the tail of the last continuous reasoning block when
it holds at least `yeah-turn-delivery-thinking-min-chars' characters."
  (let ((blocks nil)
        (min-chars (if (boundp 'yeah-turn-delivery-thinking-min-chars)
                       yeah-turn-delivery-thinking-min-chars
                     512))
        (max-chars (if (boundp 'yeah-turn-delivery-thinking-max-chars)
                       yeah-turn-delivery-thinking-max-chars
                     16384)))
    (dolist (r records)
      (let ((type (plist-get r :type)))
        (cond
         ((equal "tool-end" type)
          (unless (string-match-p "-refusal-" (or (plist-get r :tool_call_id) ""))
            (setq blocks nil)))
         ((equal "reasoning" type)
          (push (plist-get r :payload) blocks)))))
    (let ((block (and blocks (apply #'concat (nreverse blocks)))))
      (when (and block (>= (length block) min-chars))
        (if (> (length block) max-chars)
            (substring block (- (length block) max-chars))
          block)))))

(defun yeah-exit-writer-close-runs (session)
  "Close the runs of SESSION that a service death left unterminated.
For every run that holds records but no turn-end this writes a usage
summary of the run and an `unfinished' that names the last event; a run
whose last event was a permission answer it never used is marked
abandoned.  A run with a turn-end is not touched.  And the words the
model composed in its thinking are delivered as the message of the run
before the service records, when the final block holds a composition --
a death must not eat the answer the model already wrote."
  (let ((info (make-hash-table :test 'equal)))
    (dolist (r (yeah-session-records session))
      (let* ((run (plist-get r :run_id))
             (type (plist-get r :type))
             (entry (and run (gethash run info))))
        (when run
          (unless entry
            (setq entry (list :turn-end nil :in 0 :out 0 :last nil
                              :records nil))
            (puthash run entry info))
          (plist-put entry :records (append (plist-get entry :records)
                                            (list r)))
          (cond
           ((equal type "turn-end")
            (plist-put entry :turn-end t))
           ((equal type "permission-decision")
            (plist-put entry :last "permission-decision"))
           (type
            (plist-put entry :last type)))
          (when (equal type "usage")
            (plist-put entry :in (+ (or (plist-get entry :in) 0)
                                    (or (plist-get r :input) 0)))
            (plist-put entry :out (+ (or (plist-get entry :out) 0)
                                     (or (plist-get r :output) 0)))))))
    (dolist (run (hash-table-keys info))
      (let* ((entry (gethash run info))
             (records (plist-get entry :records)))
        (unless (plist-get entry :turn-end)
          ;; The words first: the composed answer of the dead run's
          ;; thinking, if the final block holds one -- the message
          ;; lands before the service records, so the chronology of
          ;; the journal is the chronology of the death.
          (let ((composed (yeah-exit-writer--composed-answer records)))
            (when composed
              (ignore-errors
                (yeah-events-write-with-context
                 session "assistant-message"
                 (list :run_id run)
                 :payload composed
                 :from-thinking t))))
          (let ((last (or (plist-get entry :last) "none"))
                (abandoned (if (equal (plist-get entry :last)
                                      "permission-decision")
                               "; abandoned"
                             "")))
            (ignore-errors
              (yeah-events-write-with-context
               session "usage-summary"
               (list :run_id run)
               :turn_id run
               :input (or (plist-get entry :in) 0)
               :output (or (plist-get entry :out) 0)))
            (ignore-errors
              (yeah-events-write-with-context
               session "unfinished"
               (list :run_id run)
               :payload (format "closed without terminal record; last event %s%s"
                                last abandoned)
               :reason "the service died mid-turn"))))))))

(provide 'yeah-exit-writer)
;;; yeah-exit-writer.el ends here
