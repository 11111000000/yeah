;;; test-yeah-turn-raw-thought.el --- the run names its raw thought -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The kernel noticed an answer that lives in the thinking only at
;; the death of the run: the exit writer delivers the composed block
;; over the corpse, and the delivery ladder speaks at the finish.
;; Between the two, the journal of a run whose message channel stayed
;; empty over an answer-like road read as if the model had said
;; nothing.  The run says it itself now: at the finish it accepts, it
;; journals a `raw-thought' record with `:answer-in-thinking t' --
;; the raw thought is not the answer, but the fact that the road
;; carries one is on the record while the run is still alive
;; (wave i147).

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-raw-thought-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-raw-thought-test--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(ert-deftest yeah-turn-raw-thought-records-answer-in-thinking ()
  "A run whose message channel stayed empty while its reasoning grew
to an answer-like volume journals one `raw-thought' record at the
finish it accepts: the record carries `:answer-in-thinking t', the
envelope and the correlation of the run, and it lands before the
delivery it guards -- detection first, delivery second.  Control:
deleting the detection write from the finish branch reds this test."
  (let* ((root (make-temp-file "yeah-raw-thought-" t))
         (session (yeah-session-open "session-raw" root))
         (asks 0)
         (turn nil)
         (road (make-string (+ 64 yeah-turn-delivery-thinking-min-chars) ?a))
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   (cond
                    ((= asks 1)
                     ;; The live shape: substantial thinking first,
                     ;; then a lone wordless finish (wave i39: the
                     ;; reasoning and the calls of the model ride
                     ;; separate callbacks).
                     (funcall callback (cons 'reasoning road))
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "done")
                                          nil))))
                    ((= asks 2)
                     ;; The whole road again with the finish: the run
                     ;; keeps the road once, and refuses the wordless
                     ;; finish with the synthesis demand.
                     (funcall callback (cons 'reasoning road))
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "done")
                                          nil))))
                    (t
                     ;; The third wordless finish is the one the run
                     ;; accepts, and the detection rides it.
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "done")
                                          nil))))))
                 nil 60000 3))
          (yeah-raw-thought-test--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (let ((raw (yeah-raw-thought-test--records session "raw-thought"))
                (messages (yeah-raw-thought-test--records
                           session "assistant-message"))
                (records (plist-get session :records)))
            ;; One detection for the run, with the field of the wave.
            (should (= 1 (length raw)))
            (should (eq (plist-get (car raw) :answer-in-thinking) t))
            ;; The envelope and the correlation of the run ride it.
            (should (plist-get (car raw) :schema_version))
            (should (plist-get (car raw) :session_id))
            (should (equal (plist-get (car raw) :run_id)
                           (yeah-turn-id turn)))
            ;; The detection precedes the delivery it guards.
            (should (< (cl-position (car raw) records :test #'equal)
                       (cl-position (car messages) records
                                    :test #'equal)))
            (should (eq (plist-get (car messages) :from-thinking) t))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-raw-thought-stays-silent-over-delivered-words ()
  "A run that answered on the message channel carries no raw-thought
record: the detection names a run whose words ride the thinking road,
and a run that spoke as message text is not that run.  Control:
making the detection unconditional reds this test."
  (let* ((root (make-temp-file "yeah-raw-thought-quiet-" t))
         (session (yeah-session-open "session-raw-quiet" root))
         (asks 0)
         (turn nil)
         (answer (make-string 80 ?x))
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (lambda (_prompt callback)
                   (setq asks (1+ asks))
                   (cond
                    ((= asks 1)
                     ;; The healthy shape: the model thinks, and then
                     ;; writes its answer as message text.
                     (funcall callback
                              (cons 'reasoning
                                    (make-string
                                     (+ 64
                                        yeah-turn-delivery-thinking-min-chars)
                                     ?a)))
                     (funcall callback answer))
                    (t
                     (funcall callback
                              (list 'tool-call
                                    (list (list :name "finish")
                                          (list "done")
                                          nil))))))
                 nil 60000 3))
          (yeah-raw-thought-test--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (= 0 (length (yeah-raw-thought-test--records
                                session "raw-thought"))))
          (should (= 1 (length (yeah-raw-thought-test--records
                                session "assistant-message")))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-raw-thought-threshold-comes-from-the-delivery-guard ()
  "The detection reuses the threshold of the delivery guard: a road
below `yeah-turn-delivery-thinking-min-chars' is no answer-shaped
road, a road at or above it over an empty message channel is, and
words on the message channel silence the detection.  Control: moving
the threshold the helper reads, or the emptiness it demands, moves
these verdicts."
  (let* ((root (make-temp-file "yeah-raw-thought-thr-" t))
         (session (yeah-session-open "session-raw-thr" root))
         (turn (yeah-turn--make :session session :id "t-raw-thr")))
    (unwind-protect
        (progn
          ;; Below the threshold: a road, not an answer-shaped road.
          (yeah-turn--write-reasoning-seen turn (make-string 16 ?a))
          (should (null (yeah-turn--answer-in-thinking-p turn)))
          ;; At the threshold, over an empty message channel: the
          ;; detection speaks.
          (yeah-turn--write-reasoning-seen
           turn (make-string yeah-turn-delivery-thinking-min-chars ?a))
          (should (yeah-turn--answer-in-thinking-p turn))
          ;; Words on the message channel silence the detection.
          (yeah-turn--write turn "assistant-message"
                            (yeah-turn--context turn)
                            :payload (make-string 80 ?x))
          (should (null (yeah-turn--answer-in-thinking-p turn))))
      (delete-directory root t))))

;;; test-yeah-turn-raw-thought.el ends here.
