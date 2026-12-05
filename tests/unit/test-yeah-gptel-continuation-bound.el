;;; test-yeah-gptel-continuation-bound.el --- the continuation leg is bounded -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The bound of one request disarmed itself exactly when the model asked
;; for a tool: the answer was treated as terminal, the timer was
;; cancelled, and the leg that carries the tool result back to the model
;; ran without a bound, without a retry and without a record.  The live
;; runs of 2026-12-05 stalled on that leg eight times, and only the limit
;; of an external runner stopped them.
;;
;; These tests use a fake gptel that answers with a tool call and then
;; never answers the continuation.  No network, no provider, no installed
;; gptel.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-gptel)

(defun yeah-gptel-continuation-bound--fake-gptel (callback)
  "Answer CALLBACK once with a tool call whose continuation never answers."
  (funcall callback
           (list 'tool-call
                 (list (list :name "probe")
                       nil
                       (lambda (_value)
                         ;; The provider never answers the leg that
                         ;; carries the result back.
                         nil)))
           nil))

(defun yeah-gptel-continuation-bound--fake-gptel-twice (callback)
  "Answer CALLBACK with a tool call whose continuation answers with another.
The second tool call carries a continuation of its own, so the wrapper
that bounds the leg must wrap it again."
  (let* ((inner-continuation (lambda (_value) "unused"))
         (second-call (list (list :name "probe") nil inner-continuation))
         (second-response (list 'tool-call second-call))
         (outer-continuation
          (lambda (_value)
            (funcall callback second-response nil)))
         (first-call (list (list :name "probe") nil outer-continuation))
         (first-response (list 'tool-call first-call)))
    (funcall callback first-response nil)))

(ert-deftest yeah-gptel-the-continuation-leg-of-a-tool-call-is-bounded ()
  "A tool result the provider never answers ends at the request bound.
The control of the claim is the code before the fix: the tool-call answer
settled the request, the continuation ran with no timer, and the second
answer never came."
  (let ((gptel-version "0.9.9.6")
        (gptel-backend 'global-backend)
        (gptel-model 'global-model)
        (gptel-tools '(global-tool))
        (gptel-use-tools t)
        (gptel-use-context 'system))
    (cl-letf (((symbol-function 'gptel-make-tool)
               (lambda (&rest slots) slots))
              ((symbol-function 'gptel-request)
               (lambda (_prompt &rest keys)
                 (yeah-gptel-continuation-bound--fake-gptel
                  (plist-get keys :callback))
                 'fake-fsm)))
      (let* ((yeah-gptel-request-timeout 0.2)
             (answers nil))
        (yeah-gptel-request
         "run it"
         (lambda (answer &optional _info)
           (setq answers (append answers (list answer)))))
        ;; The first answer arrived: the model asked for the tool.
        (should (equal 1 (length answers)))
        (should (eq (car (car answers)) 'tool-call))
        ;; The kernel ran the tool and delivers the result: the provider
        ;; is being asked again, and that leg is bounded like the first.
        (let ((call (car (cdr (car answers)))))
          (should (functionp (nth 2 call)))
          (funcall (nth 2 call) "the probe ran"))
        (let ((deadline (+ (float-time) 2.0)))
          (while (and (< (length answers) 2)
                      (< (float-time) deadline))
            (accept-process-output nil 0.05)))
        (should (equal 2 (length answers)))
        (should (eq (car (cadr answers)) 'error))
        (should (string-match-p "did not answer within"
                                (cdr (cadr answers))))))))

(ert-deftest yeah-gptel-a-tool-call-answer-settles-nothing ()
  "The tool-call answer leaves the request open for its continuation.
A model that asks for a tool has not answered: the run continues through
the closures the answer carries, and a second tool call on the same
conversation reaches the callback as a new answer."
  (let ((gptel-version "0.9.9.6")
        (gptel-backend 'global-backend)
        (gptel-model 'global-model)
        (gptel-tools '(global-tool))
        (gptel-use-tools t)
        (gptel-use-context 'system))
    (cl-letf (((symbol-function 'gptel-make-tool)
               (lambda (&rest slots) slots))
              ((symbol-function 'gptel-request)
               (lambda (_prompt &rest keys)
                 (yeah-gptel-continuation-bound--fake-gptel-twice
                  (plist-get keys :callback))
                 'fake-fsm)))
      (let* ((yeah-gptel-request-timeout 0.2)
             (answers nil))
        (yeah-gptel-request
         "run it"
         (lambda (answer &optional _info)
           (setq answers (append answers (list answer)))))
        (should (equal 1 (length answers)))
        (let ((call (car (cdr (car answers)))))
          (funcall (nth 2 call) "the probe ran"))
        (should (equal 2 (length answers)))
        (should (eq (car (cadr answers)) 'tool-call))
        ;; The second tool call carries a continuation of its own.
        (should (functionp
                 (nth 2 (car (cdr (cadr answers))))))))))

;;; test-yeah-gptel-continuation-bound.el ends here
