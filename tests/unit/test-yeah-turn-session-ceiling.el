;;; test-yeah-turn-session-ceiling.el --- the session ceiling of tokens -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The ceiling of the session counts every token the runs of the
;; session paid -- input and output of every settled request of every
;; run, read from the journal (wave i154).  A run whose session crossed
;; the ceiling refuses its next batch of work and asks for the report;
;; a batch that carries the end of the run passes the ceiling.
;;
;; Control: binding `yeah-turn-default-max-session-tokens' to a number
;; the session never reaches keeps the predicate quiet -- the red is
;; the missing refusal.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-session-ceiling-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-session-ceiling-test--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-session-ceiling-test--register-probe ()
  "Register the fake `probe' tool the transports of the test call."
  (when (gethash "probe" yeah-tools--registry)
    (yeah-tools-unregister "probe"))
  (yeah-tools-register
   (list :name "probe" :description "A tool that runs." :input nil
         :handler (lambda () "the probe ran")))
  "probe")

(defun yeah-session-ceiling-test--answer (counter callback)
  "Answer the next item of the scripted run.
COUNTER holds the number of the answers the model gave, CALLBACK
answers one request of the run.  The probe call carries the
continuation the loop continues through -- the model of this harness
continues its work from the result of its call, and a transport that
answers only when it is asked again never goes past its first batch.
The answer of the probe reports usage: one hundred input tokens and
seven output tokens, the way a real provider reports a settled
request."
  (setcdr counter (1+ (cdr counter)))
  (cond
   ((= (cdr counter) 1)
    (funcall callback
             (list 'tool-call
                   (list (list :name "probe") (list)
                         (lambda (_value)
                           (run-at-time 0 nil
                                        (lambda ()
                                          (yeah-session-ceiling-test--answer
                                           counter callback))))))
             (list :yeah-usage (list :input 100 :output 7))))
   ((= (cdr counter) 2)
    (funcall callback
             "Вот полный ответ человеку, длиннее тридцати двух знаков."))
   (t
    (funcall callback
             (list 'tool-call
                   (list (list :name "finish")
                         (list "a short report of the run")
                         nil))))))

(defun yeah-session-ceiling-test--transport ()
  "Return a transport whose model probes, answers, and finishes.
The usage of the probe travels with the answer of the probe, the way
the usage of a settled request travels with its answer."
  (let ((counter (cons 0 0)))
    (lambda (_prompt callback)
      (yeah-session-ceiling-test--answer counter callback))))

(ert-deftest yeah-turn/session-ceiling-sums-every-run-of-the-session ()
  "The sum travels over the usage records of every run of the session:
two runs that paid one hundred and seven tokens each leave a session
sum of two hundred and fourteen."
  (let* ((root (make-temp-file "yeah-session-ceiling-sum" t))
         (session (yeah-session-open "ceiling-sum" root))
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (unwind-protect
        (progn
          (yeah-session-ceiling-test--register-probe)
          (dolist (_run '(1 2))
            (let ((turn (yeah-turn-run session "the work of one run"
                                        (yeah-session-ceiling-test--transport)
                                        nil 60000 3)))
              (yeah-session-ceiling-test--wait turn)
              (should (eq (yeah-turn-state turn) 'completed))))
          (let ((usage (yeah-session-ceiling-test--records session "usage")))
            (should (= 2 (length usage))))
          (should (= 214 (yeah-turn--session-reported-tokens
                          (yeah-turn--make :session session)))))
      (ignore-errors (yeah-session-close session))
      (ignore-errors (delete-directory root t t)))))

(ert-deftest yeah-turn/session-ceiling-predicate-honours-the-sum-and-the-exit ()
  "A session under its ceiling does not refuse; a session that crossed
it refuses the work batch, and a batch that carries the end passes."
  (let* ((root (make-temp-file "yeah-session-ceiling-pred" t))
         (session (yeah-session-open "ceiling-pred" root))
         (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow)))
         (probe-batch (list (list (list :name "probe") (list) nil)))
         (exit-batch (list (list (list :name "finish")
                                 (list "the report of the run")
                                 nil))))
    (unwind-protect
        (progn
          (yeah-session-ceiling-test--register-probe)
          (let ((turn (yeah-turn--make :session session :max-session-tokens 50)))
            ;; The journal of a fresh session holds no usage: the
            ;; ceiling does not bite.
            (should-not (yeah-turn--session-ceiling-spent-p turn probe-batch))
            ;; Two runs pay one hundred and seven tokens each: the sum
            ;; crosses the ceiling of fifty.
            (dolist (_run '(1 2))
              (let ((run (yeah-turn-run session "the work of one run"
                                         (yeah-session-ceiling-test--transport)
                                         nil 60000 3)))
                (yeah-session-ceiling-test--wait run)
                (should (eq (yeah-turn-state run) 'completed))))
            (should (yeah-turn--session-ceiling-spent-p turn probe-batch))
            ;; A batch that carries the end of the run passes.
            (should-not (yeah-turn--session-ceiling-spent-p turn exit-batch))
            ;; A ceiling of zero bounds nothing, whatever the session
            ;; has paid.
            (setf (yeah-turn-max-session-tokens turn) 0)
            (should-not (yeah-turn--session-ceiling-spent-p turn probe-batch))
            ;; The run captures the ceiling of the kernel when it
            ;; starts: the default of the kernel is the ceiling of the
            ;; run, and the slot of the run says so.
            (let ((yeah-turn-default-max-session-tokens 100))
              (let ((capture (yeah-turn-run
                              session "the work of one run"
                              (lambda (_prompt callback)
                                (funcall callback
                                         "Вот полный ответ человеку, который длиннее тридцати двух знаков."))
                              nil 60000 3)))
                (should (= (yeah-turn-max-session-tokens capture) 100))
                (ignore-errors (yeah-turn-cancel capture "the test is over"))))))
      (ignore-errors (yeah-session-close session))
      (ignore-errors (delete-directory root t t)))))

(provide 'test-yeah-turn-session-ceiling)

;;; test-yeah-turn-session-ceiling.el ends here
