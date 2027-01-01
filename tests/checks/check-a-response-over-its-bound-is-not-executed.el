;;; check-a-response-over-its-bound-is-not-executed.el --- the calls of a cut response are not executed -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i335, the first half of L9: a response the provider cut at the
;; bound of one response has its calls refused -- a cut in the middle
;; may have truncated a call's arguments, and a call whose arguments
;; are half a line is exactly the call the readers must not see.
;;
;; The scripted road hands the kernel a probe call beside the usage of
;; a cut response (20 000 output tokens of the 16 384 bound): the probe
;; is refused with the bound named, the re-ask delivers the answer, and
;; the run ends completed.
;;
;; Inverted control (must answer exit 1): with the decision bound to
;; nil the same road executes the probe, the expected refusal never
;; lands, and the check fails by its own assertion.
;;
;; Exit codes: 0 -- the cut response is refused and the honest
;; re-ask completes; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-gptel)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--probe ()
  "Register the tool the fake road calls, on a registry of its own."
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the output of the probe"))))

(let* ((failures nil)
       (root (make-temp-file "yeah-response-bound-" t))
       (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow)))
       (asks 0)
       ;; The scripted road: the cut response carries a probe call
       ;; beside the usage of a response the provider cut at the bound;
       ;; the honest re-ask delivers the answer; the finish ends the run.
       (transport
        (lambda (_prompt callback)
          (setq asks (1+ asks))
          (cond
           ((= asks 1)
            (funcall callback
                     (list 'tool-call
                           (list (list :name "probe") (list)
                                 (lambda (_value)
                                   (funcall callback
                                            "Вот полный ответ человеку, длиннее тридцати двух знаков."))))
                     (list :yeah-usage
                           (list :input 500 :output 20000
                                 :cache 0 :cached 0))))
           ((= asks 2)
            (funcall callback "Вот полный ответ человеку, длиннее тридцати двух знаков."))
           (t
            (funcall callback
                     (list 'tool-call
                           (list (list :name "finish")
                                 (list "a short report of the run") nil))))))))
  (unwind-protect
      (progn
        (yeah-check--probe)
        ;; The contract: the cut response's call is refused with the
        ;; bound named, and the honest re-ask completes the run.
        (let* ((session (yeah-session-open "response-bound-canary" root))
               (run (yeah-turn-run
                     session "answer the person" transport nil 60000 3)))
          (yeah-check--wait run)
          (let ((ends (yeah-check--records session "tool-end"))
                (nudges (yeah-check--records session "nudge")))
            (unless (cl-find-if
                     (lambda (record)
                       (and (equal "probe" (plist-get record :tool))
                            (eq :false (plist-get record :ok))
                            (string-match-p "the response was cut by the output bound"
                                            (or (plist-get record :payload) ""))))
                     ends)
              (push "the cut response's call was not refused with the bound named"
                    failures))
            (unless (cl-find-if
                     (lambda (record)
                       (and (equal "nudge" (plist-get record :type))
                            (string-match-p "16384"
                                            (or (plist-get record :payload) ""))))
                     nudges)
              (push "the demand does not name the bound" failures)))
          (unless (eq (yeah-turn-state run) 'completed)
            (push (format "the run ended %S, expected completed"
                          (yeah-turn-state run))
                  failures))
          (let ((messages (yeah-check--records session "assistant-message")))
            (unless (cl-find-if
                     (lambda (record)
                       (string-match-p "полный ответ человеку"
                                       (or (plist-get record :payload) "")))
                     messages)
              (push "the person never read the answer" failures))))
        ;; The control: the decision bound to nil -- the same road must
        ;; execute the probe, and the expected refusal never lands.  A
        ;; subject whose guard fires beside the knob nil fails here.
        (setq asks 0)
        ;; The knob nil is bound around the control run: the decision
        ;; reads no bound, and the probe of the same road executes.
        (let ((yeah-gptel-max-response-tokens nil))
          (let* ((session (yeah-session-open "response-bound-control" root))
                 (run (yeah-turn-run
                       session "answer the person" transport nil 60000 3)))
            (yeah-check--wait run)
            (let ((ends (yeah-check--records session "tool-end")))
              (unless (cl-find-if
                       (lambda (record)
                         (and (equal "probe" (plist-get record :tool))
                              (eq (plist-get record :ok) t)))
                       ends)
                (push "the control pass did not execute the probe beside the knob nil"
                      failures))
              (when (cl-find-if
                     (lambda (record)
                       (and (equal "probe" (plist-get record :tool))
                            (eq :false (plist-get record :ok))
                            (string-match-p "the response was cut by the output bound"
                                            (or (plist-get record :payload) ""))))
                     ends)
                (push "the control pass refused the probe with the cut text" failures)))))
          (dolist (failure (nreverse failures))
            (message "FINDING %s" failure))
          (kill-emacs (if failures 1 0)))
    (ignore-errors (delete-directory root t))))

;;; check-a-response-over-its-bound-is-not-executed.el ends here
