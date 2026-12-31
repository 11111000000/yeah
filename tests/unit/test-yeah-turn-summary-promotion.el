;;; test-yeah-turn-summary-promotion.el --- the substantial summary is the delivery -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-13 (session-2-885f36) wrote summaries
;; of hundreds of characters beside its finish -- the person read
;; them in the client while the journal swore the person had received
;; no words, and the ladder of refusals cost two rounds to teach what
;; the model had already said.  Wave i110 delivers a substantial
;; summary as the message of the run, once, marked as a promotion; a
;; thin summary stays on the ladder.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-summary-test--register-probe ()
  "Register a fake `probe' tool and return its name."
  (when (gethash "probe" yeah-tools--registry)
    (yeah-tools-unregister "probe"))
  (yeah-tools-register
   (list :name "probe" :description "A tool that runs." :input nil
         :handler (lambda () "the probe ran")))
  "probe")

(defun yeah-summary-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-summary-test--finish-args (summary form)
  "Return the arguments of a finish call carrying SUMMARY.
FORM \\='plist builds `(:summary SUMMARY)', the shape gptel hands
the kernel; FORM \\='positional builds `(list SUMMARY)', the shape
the registry declares.  The entry of the batch reads both (wave
i317), so the guard acts on either."
  (if (eq form 'plist)
      (list :summary summary)
    (list summary)))

(defun yeah-summary-test--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-summary-test--transport (legs asks)
  "Return a transport that answers ask N with the Nth of LEGS.
ASKS is a cons cell the transport increments at every ask, so the
test counts the asks of the run.  The last leg answers every later
ask.  A leg of tool calls carries the continuation the wire carries:
gptel hands every call of a batch a function the loop calls with the
result of the tool, and the function re-enters the provider -- the
run sits in `deciding' forever without one (the stall of 2026-12-31
paid for this fixture)."
  (let ((transport nil))
    (setq transport
          (lambda (_prompt callback)
            (setcar asks (1+ (car asks)))
            (let ((leg (if (> (car asks) (length legs))
                           (car (last legs))
                         (nth (1- (car asks)) legs))))
              (if (and (consp leg) (eq (car leg) 'tool-call))
                  (funcall callback
                           (cons 'tool-call
                                 (mapcar
                                  (lambda (entry)
                                    (list (nth 0 entry) (nth 1 entry)
                                          (lambda (_result)
                                            (funcall transport nil callback))))
                                  (cdr leg))))
                (funcall callback leg)))))
    transport))

(ert-deftest yeah-turn-a-substantial-summary-is-delivered-as-the-message ()
  "A finish whose summary holds at least the threshold of the
summary delivers the summary as the message of the run: one ask, no
refusal, the journal tells the truth.  The finish arrives in both
shapes the wire sends -- the positional list and the plist of
gptel (wave i317)."
  (dolist (form '(positional plist))
    (let* ((root (make-temp-file "yeah-summary-" t))
           (session (yeah-session-open "session-summary" root))
           (asks 0)
           (summary (make-string 600 ?з))
           (turn (yeah-turn-run
                  session "answer the person"
                  (lambda (_prompt callback)
                    (setq asks (1+ asks))
                    (funcall callback
                             (list 'tool-call
                                   (list (list :name "finish")
                                         (yeah-summary-test--finish-args summary form)
                                         nil))))
                  nil 60000 3)))
      (unwind-protect
          (progn
            (yeah-summary-test--wait turn)
            (should (eq (yeah-turn-state turn) 'completed))
            (should (= asks 1))
            (let ((messages (yeah-summary-test--records session
                                                        "assistant-message")))
              (should messages)
              (should (equal (plist-get (car messages) :payload) summary))
              (should (eq (plist-get (car messages) :from-summary) t)))
            (let ((finishes (yeah-summary-test--records session "finish")))
              (should finishes)
              (should (eq (plist-get (car finishes) :from-summary) t)))
            (should-not (cl-find-if
                         (lambda (r)
                           (and (equal "tool-end" (plist-get r :type))
                                (eq (plist-get r :ok) :false)))
                         (yeah-summary-test--records session "tool-end"))))
        (ignore-errors (delete-directory root t))))))

(ert-deftest yeah-turn-a-thin-summary-stays-on-the-ladder ()
  "A summary below the threshold is not an answer: the finish is
refused, and the words of the message complete the run.  Both
shapes of the arguments ride the ladder (wave i317)."
  (dolist (form '(positional plist))
    (let* ((root (make-temp-file "yeah-summary-thin-" t))
           (session (yeah-session-open "session-thin" root))
           (asks 0)
           (turn (yeah-turn-run
                  session "answer the person"
                  (lambda (_prompt callback)
                    (setq asks (1+ asks))
                    (cond
                     ((= asks 1)
                      (funcall callback
                               (list 'tool-call
                                     (list (list :name "finish")
                                           (yeah-summary-test--finish-args "done" form)
                                           nil))))
                     ((= asks 2)
                      (funcall callback
                               "Вот полный ответ человеку, длиннее тридцати двух знаков."))
                     (t
                      (funcall callback
                               (list 'tool-call
                                     (list (list :name "finish")
                                           (yeah-summary-test--finish-args "done" form)
                                           nil))))))
                  nil 60000 3)))
      (unwind-protect
          (progn
            (yeah-summary-test--wait turn)
            (should (eq (yeah-turn-state turn) 'completed))
            (should (= asks 2))
            (should (cl-find-if
                     (lambda (r)
                       (and (equal "tool-end" (plist-get r :type))
                            (equal "finish" (plist-get r :tool))
                            (eq (plist-get r :ok) :false)))
                     (yeah-summary-test--records session "tool-end")))
            (should (yeah-summary-test--records session "assistant-message")))
        (ignore-errors (delete-directory root t))))))

(ert-deftest yeah-turn-a-summary-longer-than-the-delivered-remarks-is-the-answer ()
  "The turn 1 of the live session session-2-63b4a3 wrote two remarks
on the road -- 82 and 109 characters -- and ended on a finish whose
summary held 261: the remarks are the road, the summary is the answer
the person read beside them, and the promotion delivers it as the
message of the run (wave i319).  A run that delivered no message of
the substance threshold keeps the rule of wave i110; a run that
delivered words promotes the summary when it is longer than the
longest payload the run delivered.  The record marks the promotion on
both the assistant-message and the finish."
  (let* ((root (make-temp-file "yeah-summary-remarks-" t))
         (session (yeah-session-open "session-remarks" root))
         (asks (list 0))
         (remark-1 (make-string 82 ?д))
         (remark-2 (make-string 109 ?е))
         (summary (make-string 261 ?с))
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (yeah-summary-test--register-probe)
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (yeah-summary-test--transport
                  (list (list 'tool-call
                              (list (list :name "probe")
                                    (list)
                                    nil))
                        remark-1
                        remark-2
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list summary)
                                    nil)))
                  asks)
                 nil 60000 3))
          (yeah-summary-test--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (= (car asks) 4))
          (let ((messages (yeah-summary-test--records session
                                                      "assistant-message")))
            (should (= (length messages) 3))
            (should (equal (plist-get (car (last messages)) :payload)
                           summary))
            (should (eq (plist-get (car (last messages)) :from-summary) t)))
          (let ((finish (car (yeah-summary-test--records session "finish"))))
            (should finish)
            (should (eq (plist-get finish :from-summary) t))))
      (yeah-tools-unregister "probe")
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-turn-a-summary-shorter-than-the-delivered-message-is-no-second-answer ()
  "A run that delivered its answer as a message -- 1500 characters --
and ended on a finish whose summary held 200 owes no second answer:
the promotion keeps quiet, the run completes on the words it
delivered, and the journal holds one message -- the answer, not the
report (wave i319)."
  (let* ((root (make-temp-file "yeah-summary-long-" t))
         (session (yeah-session-open "session-long" root))
         (asks (list 0))
         (message (make-string 1500 ?м))
         (summary (make-string 200 ?с))
         (turn nil)
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (yeah-summary-test--register-probe)
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (yeah-summary-test--transport
                  (list (list 'tool-call
                              (list (list :name "probe")
                                    (list)
                                    nil))
                        message
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list summary)
                                    nil)))
                  asks)
                 nil 60000 3))
          (yeah-summary-test--wait turn)
          (should (eq (yeah-turn-state turn) 'completed))
          (should (= (car asks) 3))
          (let ((messages (yeah-summary-test--records session
                                                      "assistant-message")))
            (should (= (length messages) 1))
            (should (equal (plist-get (car messages) :payload) message))
            (should (null (plist-get (car messages) :from-summary))))
          (let ((finish (car (yeah-summary-test--records session "finish"))))
            (should finish)
            (should (null (plist-get finish :from-summary)))))
      (yeah-tools-unregister "probe")
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-turn-summary-promotion)
;;; test-yeah-turn-summary-promotion.el ends here
