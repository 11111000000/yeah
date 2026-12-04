;;; test-yeah-turn-assisted.el --- the harness's hand finishes honestly -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; A model that reported its result in words until the nudges were spent
;; did the work and told about it -- the live run of 2026-12-04 morning
;; of the third run made its analysis and never called `finish'.  The
;; harness ends such a run with the report as its summary, and the
;; journal says the call was the harness's: the finish record carries
;; `assisted'.  A run that never reported a result still fails.  The
;; test runs a real tool through the real kernel with a FAKE transport.
;; No network is touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)
(require 'yeah-builtins)

(defun yeah-turn-assisted-test--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(ert-deftest yeah-turn-a-reported-result-finishes-assisted ()
  "A run that reported its result and spent its nudges is completed, assisted."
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
    (let* ((records (yeah-turn-assisted-test--records root "assisted"))
           (finish (car (cl-remove-if-not
                         (lambda (r) (equal (plist-get r :type) "finish"))
                         records)))
           (end (car (cl-remove-if-not
                      (lambda (r) (equal (plist-get r :type) "turn-end"))
                      records))))
      (should (eq (plist-get finish :assisted) t))
      (should (equal (plist-get finish :summary) "the result is ready"))
      (should (equal (plist-get end :state) "completed")))))

(ert-deftest yeah-turn-a-run-with-no-result-still-fails ()
  "With the assistance off, a run that never finishes ends failed."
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
                                       (funcall callback "the result is ready"))))))
               (t
                (funcall callback "the result is ready")))))
           (answerer (lambda (_request) (list :effect :allow :reply :once)))
           (turn (yeah-turn-run session "run it" transport answerer)))
      (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
      (should (eq (yeah-turn-state turn) 'failed))
      (let* ((records (yeah-turn-assisted-test--records root "assisted-off"))
             (ends (cl-remove-if-not
                    (lambda (r) (equal (plist-get r :type) "finish"))
                    records)))
        (should (null ends))))))

(provide 'test-yeah-turn-assisted)
;;; test-yeah-turn-assisted.el ends here
