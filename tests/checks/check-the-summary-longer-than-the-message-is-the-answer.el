;;; check-the-summary-longer-than-the-message-is-the-answer.el --- the summary the person reads beside the remarks is the answer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The first turn of the live session session-2-63b4a3 wrote two
;; remarks on the road -- 82 and 109 characters -- and ended on a
;; finish whose summary held 261.  The rule of wave i110 measured the
;; delivery against the substance threshold: the run had "delivered"
;; the remarks, so the summary -- the text the person read whole
;; beside them -- stayed off the journal, and the replay swore the
;; person had received no answer.  Wave i319 gives the delivery one
;; definition: a run that delivered no message of the substance
;; threshold keeps the rule of i110; a run that delivered words
;; promotes the summary when it is longer than the longest payload
;; the run delivered.  This check runs the turn-1 fixture: a call of
;; the probe opens the work of the road (the run rides the road the
;; live turn rode), then two remarks and a finish whose summary is
;; longer than both.
;;
;; Exit codes: 0 -- the summary is the delivery, marked from-summary
;; on the assistant-message and on the finish; 1 -- the person leaves
;; with the remarks and no answer.
;;
;; Two controls decide the verdict, and both must be run:
;;
;; Control 1 -- the new arm of the promotion removed; THIS check
;; answers exit 1 (the run completes, but no assistant-message
;; carries the summary):
;;   sed -i 's/(> (yeah-turn--longest-delivered-length turn) 0)/nil/' lib/yeah-turn.el
;;   ./scripts/dev check tests/checks/check-the-summary-longer-than-the-message-is-the-answer.el
;;
;; Control 2 -- the wire's run filter reverted to the session-wide
;; scan; the wire test of the run filter answers red (the second
;; finish's summary hidden behind the first run's words):
;;   sed -i 's/(equal run-id (plist-get record :run_id))/t/' lib/yeah-turn.el
;;   ./scripts/dev ert tests/unit/test-yeah-acp.el
;;   git checkout -- lib/yeah-turn.el

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-summary-answer-check--register-probe ()
  "Register the probe tool the first ask of the fixture calls."
  (yeah-tools-register
   (list :name "probe" :description "A tool that runs." :input nil
         :handler (lambda () "the probe ran"))))

(defun yeah-summary-answer-check--transport (legs asks)
  "Return a transport that answers ask N with the Nth of LEGS.
ASKS is a cons cell the transport increments at every ask, so the
check counts the asks of the run.  The last leg answers every later
ask.  A leg of tool calls carries the continuation the wire carries:
gptel hands every call of a batch a function the loop calls with the
result of the tool, and the function re-enters the provider -- the
run sits in `deciding' forever without one."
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

(let* ((remark-1 (make-string 82 ?д))
       (remark-2 (make-string 109 ?е))
       (summary (make-string 261 ?с))
       (failures nil)
       (root (make-temp-file "yeah-summary-answer-check" t))
       (session (yeah-session-open "session-summary-answer" root))
       (asks (list 0))
       (turn nil))
  (unwind-protect
      (progn
        (yeah-summary-answer-check--register-probe)
        (let ((yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
          (setq turn
                (yeah-turn-run
                 session "answer the person"
                 (yeah-summary-answer-check--transport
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
                 nil 60000 3)))
        (let ((deadline (+ (float-time) 10)))
          (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
            (accept-process-output nil 0.02)))
        (unless (eq 'completed (yeah-turn-state turn))
          (push (format "the run ended in %S: the finish beside the remarks is not completed"
                        (yeah-turn-state turn))
                failures))
        (unless (= (car asks) 4)
          (push (format "the run asked %s times: the probe, the two remarks and the finish make four"
                        (car asks))
                failures))
        (let ((records (yeah-session-records session))
              (remarks 0)
              (answer nil)
              (finish nil))
          (dolist (r records)
            (cond
             ((and (equal "assistant-message" (plist-get r :type))
                   (member (plist-get r :payload) (list remark-1 remark-2)))
              (setq remarks (1+ remarks)))
             ((and (equal "assistant-message" (plist-get r :type))
                   (equal (plist-get r :payload) summary))
              (setq answer r))
             ((equal "finish" (plist-get r :type))
              (setq finish r))))
          (unless (= remarks 2)
            (push (format "the journal holds %s of the two remarks as assistant-messages"
                          remarks)
                  failures))
          (unless answer
            (push "the summary never reached the message channel: a summary longer than the delivered remarks is hidden behind them"
                  failures))
          (when (and answer (not (eq (plist-get answer :from-summary) t)))
            (push "the delivered summary does not say it was promoted"
                  failures))
          (when (and finish (not (eq (plist-get finish :from-summary) t)))
            (push "the finish record does not name the promotion"
                  failures))))
    (yeah-tools-unregister "probe")
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "summary-answer-check: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-summary-longer-than-the-message-is-the-answer.el ends here
