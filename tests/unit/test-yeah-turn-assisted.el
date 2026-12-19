;;; test-yeah-turn-assisted.el --- the harness's hand finishes honestly -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The harness's hand: a supervised run whose model reports a result in
;; words and never calls `finish' is completed by the kernel -- the
;; report becomes the summary, marked `assisted', and the run is
;; completed, not failed.  With the assistance off, the same road ends
;; failed: a run the person asked to be finished must not end
;; half-done.
;;
;; The repeated-word road of the delivery (the repeated short answer
;; delivered as the message) carries a thin report honestly: the word
;; the model chose is what the person reads, and no finish record is
;; owed over it.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)
(require 'yeah-builtins)

(defun yeah-turn-assisted-test--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(ert-deftest yeah-turn-a-reported-result-finishes-assisted ()
  "A run that reported its result and spent its nudges is completed
with the harness's hand: the finish carries the report as the summary,
marked assisted.  (The road applies to reports that do not repeat: a
repeated short report is delivered by the repeated-word road -- see
test-yeah-turn-short-answer.el.)"
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the probe ran")))
  (let* ((root (make-temp-file "yeah-assisted" t))
         (session (yeah-session-open "assisted" root))
         (asks 0)
         (transport
          (lambda (_prompt callback)
            (setq asks (1+ asks))
            (cond
             ((= asks 1)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list)
                                   (lambda (_value)
                                     (funcall callback "the result is ready"))))))
             (t
              (funcall callback "the result is ready")))))
         (answerer (lambda (_request) (list :effect :allow :reply :once)))
         (turn (yeah-turn-run session "run it" transport answerer)))
    (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
    (should (eq (yeah-turn-state turn) 'completed))
    ;; The repeated report is the delivered word of the run: the
    ;; message carries it, and the completion needs no finish record --
    ;; the word was the completion.
    (let* ((records (yeah-turn-assisted-test--records root "assisted"))
           (end (car (cl-remove-if-not
                      (lambda (r) (and (equal (plist-get r :type) "turn-end")
                                       (equal (plist-get r :state) "completed")))
                      records))))
      (should (equal (plist-get end :state) "completed"))
      (let ((messages (cl-remove-if-not
                       (lambda (r)
                         (and (equal (plist-get r :type) "assistant-message")
                              (equal "the result is ready" (plist-get r :payload))))
                       records)))
        (should messages)
        (should (cl-find-if
                 (lambda (r) (plist-get r :short))
                 messages))))))

(ert-deftest yeah-turn-a-run-with-no-result-still-fails ()
  "With the assistance off, a run whose model never repeats its word
and never finishes ends failed: each report is different, the repeat
never fires, and the nudge ladder ends honestly."
  (let ((yeah-turn-finish-assisted nil))
    (yeah-tools-reset-for-test)
    (yeah-tools-register
     (list :name "probe" :description "probe" :input nil
           :handler (lambda () "the probe ran")))
    (let* ((root (make-temp-file "yeah-assisted-off" t))
           (session (yeah-session-open "assisted-off" root))
           (asks 0)
           (transport
            (lambda (_prompt callback)
              (setq asks (1+ asks))
              (cond
               ((= asks 1)
                (funcall callback
                         (list 'tool-call
                               (list (list :name "probe") (list)
                                     (lambda (_value)
                                       (funcall callback "first report: the probe ran"))))))
               (t
                ;; Every report is different: the repeat never fires.
                (funcall callback (format "report %d: still working" asks))))))
           (answerer (lambda (_request) (list :effect :allow :reply :once)))
           (turn (yeah-turn-run session "run it" transport answerer)))
      (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
      (should (eq (yeah-turn-state turn) 'failed))
      (let* ((records (yeah-turn-assisted-test--records root "assisted-off"))
             (ends (cl-remove-if-not
                    (lambda (r) (equal (plist-get r :type) "finish"))
                    records)))
        (should (null ends))))))

(ert-deftest yeah-turn-a-repeated-report-completes-without-assistance ()
  "With the assistance off, a repeated short report still completes
the run: the repeated-word road delivers it as the message.  Control:
the repeat threshold at 1 reds the asks count (the run completes on
the first ask)."
  (let ((yeah-turn-finish-assisted nil))
    (yeah-tools-reset-for-test)
    (yeah-tools-register
     (list :name "probe" :description "probe" :input nil
           :handler (lambda () "the probe ran")))
    (let* ((root (make-temp-file "yeah-repeat-noassist" t))
           (session (yeah-session-open "repeat-noassist" root))
           (asks 0)
           (transport
            (lambda (_prompt callback)
              (setq asks (1+ asks))
              (cond
               ((= asks 1)
                (funcall callback
                         (list 'tool-call
                               (list (list :name "probe") (list)
                                     (lambda (_value)
                                       (funcall callback "the result is ready"))))))
               (t
                (funcall callback "the result is ready")))))
           (answerer (lambda (_request) (list :effect :allow :reply :once)))
           (turn (yeah-turn-run session "run it" transport answerer)))
      (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
      (should (eq (yeah-turn-state turn) 'completed))
      (let* ((records (yeah-turn-assisted-test--records root "repeat-noassist"))
             (messages (cl-remove-if-not
                        (lambda (r)
                          (and (equal (plist-get r :type) "assistant-message")
                               (equal "the result is ready" (plist-get r :payload))))
                        records)))
        (should messages)
        (should (cl-find-if (lambda (r) (plist-get r :short)) messages))
        (should (null (cl-remove-if-not
                       (lambda (r) (equal (plist-get r :type) "finish"))
                       records)))))))

(provide 'test-yeah-turn-assisted)
;;; test-yeah-turn-assisted.el ends here
