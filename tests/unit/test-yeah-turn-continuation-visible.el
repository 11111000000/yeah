;;; test-yeah-turn-continuation-visible.el --- the continuation is visible -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The leg that carries the results of the tools back to the model was
;; invisible in the journal: no request-started record was written for
;; it, so a run the provider silenced on that leg was silent in the log
;; too.  The continuation of a run is a request of the model like the
;; first ask, and the journal says it started.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)

(defun yeah-turn-continuation-visible--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(ert-deftest yeah-turn-the-continuation-writes-request-started ()
  "The journal says the model is asked again after the tools answered.
The control of the claim is the code before the fix: the continuation
delivered the results through the closures and wrote no record, so the
journal held one request-started for a run that asked the model twice."
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the probe ran")))
  (let* ((root (make-temp-file "yeah-continuation" t))
         (session (yeah-session-open "continuation" root))
         (asks 0)
         (transport
          (lambda (_prompt callback)
            (setq asks (1+ asks))
            (if (= asks 1)
                (funcall callback
                         (list 'tool-call
                               (list (list :name "probe") (list)
                                     (lambda (_value)
                                       (funcall callback
                                                "the result is ready")))))
              (funcall callback "the result is ready"))))
         (answerer (lambda (_request) (list :effect :allow :reply :once)))
         ;; No nudges: the answer of the continuation ends the run, and
         ;; the count of the requests of the model is exactly two.
         (turn (yeah-turn-run session "run it" transport answerer nil 0)))
    (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
    (should (equal 1 asks))
    (let* ((records
            (yeah-turn-continuation-visible--records
             root "continuation"))
           (types (mapcar (lambda (r) (plist-get r :type)) records))
           (starts (cl-remove-if-not
                    (lambda (r)
                      (equal (plist-get r :type) "request-started"))
                    records))
           (ends (cl-remove-if-not
                  (lambda (r) (equal (plist-get r :type) "tool-end"))
                  records)))
      (should (equal 1 (length ends)))
      (should (equal 1 asks))
      (should (equal 2 (length starts)))
      ;; The continuation is asked after the tool answered and before the
      ;; model speaks again: the order of the records says so.
      (let ((first-start (cl-position "request-started" types :test #'equal))
            (tool-end (cl-position "tool-end" types :test #'equal))
            (second-start
             (cl-position
              "request-started"
              (nthcdr (1+ (cl-position "request-started" types :test #'equal))
                      types)
              :test #'equal)))
        (should (numberp first-start))
        (should (< first-start tool-end))
        (should (numberp second-start))
        (should (< tool-end (+ first-start 1 second-start)))))))

;;; test-yeah-turn-continuation-visible.el ends here
