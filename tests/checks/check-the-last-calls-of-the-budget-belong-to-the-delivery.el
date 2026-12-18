;;; check-the-last-calls-of-the-budget-belong-to-the-delivery.el --- the delivery line of the calls -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The work of a run must not eat the budget its answer travels on.
;; The budget of the calls keeps its last reserve (the default is two)
;; for the delivery (wave i155): the batch of work that runs behind the
;; line is refused with a demand that names the line, and a compliant
;; model answers and finishes -- the run ends completed, with the
;; answer the person reads.
;;
;; Five things are checked here.
;;
;; 1. The calls under the line run: eight calls of a budget of ten.
;; 2. The batch behind the line is refused: the probe does not run
;;    again, and the refusal names the delivery.
;; 3. The demand rides the journal as a nudge that names the delivery.
;; 4. The compliant model finishes, and the finish runs.
;; 5. The run ends completed, not failed: the line is a road to the
;;    answer, not a verdict.
;;
;; The model here is a FAKE: a transport whose model probes, reads the
;; refusal, answers, and finishes.  No network is touched.
;;
;; Control: the reserve is removed from the kernel --
;;   sed -i 's/(defcustom yeah-turn-calls-delivery-reserve 2/(defcustom yeah-turn-calls-delivery-reserve 0/' lib/yeah-turn.el
;; -- and the check answers red: the probe runs behind the line, and
;; the demand never names the delivery.
;;
;; Exit codes: 0 -- the line held; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--call-limit 8
  "How many probes the compliant model makes before the line.")

(defun yeah-check--probe ()
  "Register the tool the fake model calls, and allow it."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step) (format "the output of the probe %s" step))))
  (yeah-perm-rules-add (yeah-perm-rule-make "probe" "*" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "finish" "*" 'allow)))

(defun yeah-check--answer (counter callback value)
  "Answer the next item of the scripted run.
COUNTER holds the asks and the answered flag, CALLBACK answers one
request, and VALUE is the result the model just read: a refusal of the
delivery line turns the compliant model to the answer and the finish.
Until the line refuses the work, the model keeps probing -- that is
the road the line exists to stop."
  (plist-put counter :asks (1+ (plist-get counter :asks)))
  (cond
   ((and (stringp value) (string-match-p "The call was refused" value))
    ;; The line refused the work: the compliant model writes the answer
    ;; the person reads.
    (plist-put counter :answered t)
    (funcall callback
             "Вот полный ответ человеку, длиннее тридцати двух знаков."))
   ((plist-get counter :answered)
    ;; The answer is delivered: the finish reports the run.
    (funcall callback
             (list 'tool-call
                   (list (list :name "finish")
                         (list "the report of the run")
                         nil))))
   ((< (plist-get counter :asks) 40)
    (funcall callback
             (list 'tool-call
                   (list (list :name "probe")
                         (list (format "step-%d" (plist-get counter :asks)))
                         (lambda (result)
                           (run-at-time 0 nil
                                        (lambda ()
                                          (yeah-check--answer counter callback result))))))))
   (t
    ;; The safety net of the check: a run that never met the line
    ;; answers and finishes anyway, so the check never hangs.
    (plist-put counter :answered t)
    (funcall callback
             "Вот полный ответ человеку, длиннее тридцати двух знаков."))))

(defun yeah-check--transport (counter)
  "Return the transport of the compliant model of the check."
  (lambda (_prompt callback)
    (yeah-check--answer counter callback nil)))


(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--run ()
  "Run a turn whose budget keeps its reserve, and return what happened."
  (let* ((root (make-temp-file "yeah-delivery" t))
         (session (yeah-session-open "delivery" root))
         (counter (list :asks 0 :answered nil))
         (turn nil))
    (yeah-check--probe)
    (setq turn (yeah-turn-run session "do the thing"
                               (yeah-check--transport counter)
                               nil 60000 3 nil nil nil nil nil nil nil 10
                               nil nil))
    (let ((deadline (+ (float-time) 20)))
      (while (and (not (yeah-turn-done turn))
                  (< (float-time) deadline))
        (accept-process-output nil 0.02)))
    (let ((result (list :state (yeah-turn-state turn)
                        :done (yeah-turn-done turn)
                        :error (yeah-turn-error turn)
                        :records (yeah-check--records root "delivery"))))
      (unless (yeah-turn-done turn)
        (ignore-errors (yeah-turn-cancel turn "the check is over")))
      (ignore-errors (delete-directory root t t))
      result)))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (equal type (plist-get record :type)))
                    records))

(defun yeah-check--tool-ends (records)
  "Return the records of the calls of the tools that ran in RECORDS."
  (cl-remove-if-not (lambda (record)
                      (not (eq (plist-get record :ok) :false)))
                    (yeah-check--records-of-type records "tool-end")))

(defun yeah-check--failures (result)
  "Return the ways in which the delivery line did not hold."
  (let* ((records (plist-get result :records))
         (probe-ends (cl-remove-if-not
                      (lambda (record)
                        (equal "probe" (plist-get record :tool)))
                      (yeah-check--tool-ends records)))
         (finish-ends (cl-remove-if-not
                       (lambda (record)
                         (equal "finish" (plist-get record :tool)))
                       (yeah-check--tool-ends records)))
         (delivery-demands (cl-remove-if-not
                            (lambda (record)
                              (and (equal "nudge" (plist-get record :type))
                                   (string-match-p
                                    "belong to the delivery"
                                    (format "%s" (or (plist-get record :payload) "")))))
                            (yeah-check--records-of-type records "nudge")))
         (failures nil))
    (unless (plist-get result :done)
      (push "the run did not end" failures))
    (unless (eq 'completed (plist-get result :state))
      (push (format "the run ended in %S, not completed: the delivery line is a road to the answer, not a verdict"
                    (plist-get result :state))
            failures))
    (unless (= yeah-check--call-limit (length probe-ends))
      (push (format "the probe ran %d times: the calls under the line must run, and the batch behind the line must be refused"
                    (length probe-ends))
            failures))
    (unless delivery-demands
      (push "the journal holds no demand that names the delivery" failures))
    (unless finish-ends
      (push "the finish of the compliant model never ran" failures))
    failures))

(let ((failures (yeah-check--failures (yeah-check--run))))
  (dolist (failure failures)
    (message "calls delivery: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-last-calls-of-the-budget-belong-to-the-delivery.el ends here
