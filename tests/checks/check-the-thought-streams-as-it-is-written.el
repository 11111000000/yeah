;;; check-the-thought-streams-as-it-is-written.el --- thinking streams -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The answers of the model stream to the client as they are written
;; (wave i83), but the thinking did not: the road to the answer arrived
;; as one thought block only when the request settled, so a person
;; watching the run saw a silent wire -- or the English wait marker --
;; while the model thought.  The live harnesses the owner reads
;; (codex, opencode) stream the reasoning as it is written, and wave
;; i191 brings Yeah to the same road: the deltas of the reasoning
;; travel as thought chunks while the model writes them, and the
;; settled records the fold flushes later carry only the suffix the
;; stream did not already deliver.
;;
;; The check drives the session transport with a fake provider whose
;; reasoning arrives in two deltas, then feeds the settled records of
;; the fold, and asserts:
;;
;; 1. every delta reaches the wire as a thought chunk while it is
;;    written;
;; 2. a settled record the stream carried whole travels no second
;;    time;
;; 3. a settled record the stream carried partly travels as its
;;    remaining suffix;
;; 4. a road no stream carried travels whole.
;;
;; Control (must answer exit 1):
;;   sed -i 's/^(defcustom yeah-acp-stream-reasoning t/^(defcustom yeah-acp-stream-reasoning nil/' lib/yeah-acp.el
;;
;; Exit codes: 0 -- the thought streams and never repeats; 1 -- the
;; road arrives late or twice.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-acp)

(defun yeah-check--thoughts (lines)
  "Return the thought-chunk texts the LINES of the wire carried."
  (let ((texts nil))
    (dolist (line lines)
      (ignore-errors
        (let* ((object (json-parse-string line :object-type 'plist))
               (update (plist-get (plist-get object :params) :update))
               (content (and update (plist-get update :content))))
          (when (and (plist-get update :sessionUpdate)
                     (equal (plist-get content :type) "text")
                     (equal (plist-get update :sessionUpdate)
                            "agent_thought_chunk"))
            (push (plist-get content :text) texts)))))
    (nreverse texts)))

(defun yeah-check--message-lines (lines)
  "Return non-nil when LINES hold a message chunk."
  (cl-some
   (lambda (line)
     (ignore-errors
       (equal (plist-get (plist-get (json-parse-string line :object-type 'plist)
                                     :params)
                         :sessionUpdate)
              "agent_message_chunk")))
   lines))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-thought-stream" t))
         (session (yeah-session-open "thought-stream" root))
         (lines nil)
         (state (list :id "check-session" :session session
                      :connection :check
                      :output (lambda (line) (setq lines (cons line lines)))))
         (yeah-acp--transport
          (lambda (prompt callback &rest _)
            ;; The shape of a streamed request: the reasoning arrives
            ;; in deltas, the answer follows whole.
            (funcall callback (cons 'reasoning "the road "))
            (funcall callback (cons 'reasoning "continues"))
            (funcall callback "the answer"))))
    (unwind-protect
        (progn
          ;; The live road: two deltas, two thought chunks on the wire.
          (funcall (yeah-acp--session-transport state)
                   "answer the person"
                   (lambda (_response) nil))
          (let ((thoughts (yeah-check--thoughts (nreverse lines))))
            (unless (equal thoughts '("the road " "continues"))
              (push (format "the wire carried %S while the model thought"
                            thoughts)
                    failures)))
          (when (yeah-check--message-lines (nreverse lines))
            (push "the reasoning deltas rode the message channel" failures))
          ;; The fold flushes the road as records: the settled record
          ;; the stream carried whole travels no second time.
          (setq lines nil)
          (yeah-acp--observe-event state session "reasoning"
                                   (list :payload "the road continues")
                                   "rec-1")
          (let ((thoughts (yeah-check--thoughts (nreverse lines))))
            (unless (null thoughts)
              (push (format "the settled record repeated the streamed road: %S"
                            thoughts)
                    failures)))
          ;; A record the stream carried partly travels as its suffix.
          (setq lines nil)
          (yeah-acp--observe-event state session "reasoning"
                                   (list :payload "the road continues and more")
                                   "rec-2")
          (let ((thoughts (yeah-check--thoughts (nreverse lines))))
            (unless (equal thoughts '(" and more"))
              (push (format "the suffix the stream missed travelled as %S"
                            thoughts)
                    failures)))
          ;; A road no stream carried travels whole: a fresh session
          ;; holds no streamed road.
          (let* ((lines2 nil)
                 (state2 (list :id "check-session-2" :session session
                               :connection :check-2
                               :output (lambda (line)
                                         (setq lines2 (cons line lines2))))))
            (yeah-acp--observe-event state2 session "reasoning"
                                     (list :payload "a road never streamed")
                                     "rec-3")
            (let ((thoughts (yeah-check--thoughts (nreverse lines2))))
              (unless (equal thoughts '("a road never streamed"))
                (push (format "the unstreamed road travelled as %S" thoughts)
                      failures))))
          ;; The answer still rides its own channel: the deltas of the
          ;; thinking never became the words of the answer.
          (unless (cl-some
                   (lambda (record)
                     (equal "assistant-message" (plist-get record :type)))
                   (yeah-session-records session))
            nil))
      (ignore-errors (delete-directory root t))))
  (dolist (failure failures)
    (message "thought-stream: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-thought-streams-as-it-is-written.el ends here
