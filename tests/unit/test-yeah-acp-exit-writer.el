;;; test-yeah-acp-exit-writer.el --- runs without a turn-end say their word -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The blind spot the self-knowledge cycle found: a run that a service
;; death left without a turn-end held no word in its journal -- 12
;; requests, no terminal record, no cost.  The exit writer closes such
;; runs at the service exit: a usage summary and an `unfinished' that
;; names the last event, abandoned when that event was a permission
;; answer the run never used.  A run with a turn-end is not touched.
;;
;; Controls: removing the exit-writer call from `yeah-acp--announce-exit'
;; reds every should here; removing the abandoned marker reds the
;; abandoned should.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-events)
(require 'yeah-session)

(defun yeah-exit-writer--records (session type)
  "Return the records of TYPE the journal of SESSION holds."
  (cl-remove-if-not (lambda (r) (equal type (plist-get r :type)))
                    (yeah-session-records session)))

(ert-deftest yeah-exit-writer-closes-the-unterminated-run ()
  "A run without a turn-end gets a usage summary and an `unfinished'
naming the last event, abandoned on a permission answer; a run with a
turn-end is not touched.  Control: removing the
`yeah-acp--exit-writer' call from `yeah-acp--announce-exit' reds every
should of this test."
  (let* ((root (make-temp-file "yeah-exit-writer-" t))
         (session (yeah-session-open "session-exit-writer" root)))
    (unwind-protect
        (let ((yeah-acp--sessions (make-hash-table :test 'equal))
              (yeah-acp--exit-announced nil))
          ;; Run A: three requests, a usage record, and a live
          ;; permission answer -- then the service died.
          (yeah-events-write-with-context
           session "request-started"
           (list :run_id "run-a" :turn_id "run-a-turn-1")
           :turn_id "run-a-turn-1")
          (yeah-events-write-with-context
           session "usage"
           (list :run_id "run-a" :turn_id "run-a-turn-1")
           :input 500 :output 120)
          (yeah-events-write-with-context
           session "permission-decision"
           (list :run_id "run-a" :turn_id "run-a-turn-1")
           :action "edit" :resource "lib/yeah-turn.el"
           :effect "allow" :reply ":once")
          ;; Run B: completed honestly -- the writer must not touch it.
          (yeah-events-write-with-context
           session "turn-end"
           (list :run_id "run-b" :turn_id "run-b-turn-1")
           :turn_id "run-b-turn-1"
           :state "completed")
          (puthash "conn-1" (list :session session) yeah-acp--sessions)
          (yeah-acp--announce-exit "the service stopped")
          (let ((summaries (yeah-exit-writer--records session "usage-summary"))
                (unfinished (yeah-exit-writer--records session "unfinished")))
            ;; The unterminated run is closed with its cost.
            (should (= 1 (length summaries)))
            (should (= 500 (plist-get (car summaries) :input)))
            (should (= 120 (plist-get (car summaries) :output)))
            (should (= 1 (length unfinished)))
            (let ((u (car unfinished)))
              (should (string-match-p
                       "closed without terminal record" (plist-get u :payload)))
              (should (string-match-p
                       "permission-decision" (plist-get u :payload)))
              (should (string-match-p "abandoned" (plist-get u :payload)))
              (should (equal "run-a" (plist-get u :run_id))))
            ;; Run B: no usage-summary of its own, its turn-end stands.
            (should (= 1 (length summaries)))
            (should (cl-find-if
                     (lambda (r)
                       (and (equal "run-b" (plist-get r :run_id))
                            (equal "completed" (plist-get r :state))))
                     (yeah-exit-writer--records session "turn-end")))))
      (ignore-errors (delete-directory root t)))))

;;; test-yeah-acp-exit-writer.el ends here
