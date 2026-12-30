;;; test-yeah-turn-quota-circuit.el --- a spent account is a circuit, not a retry -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live run of 2026-12-30 (session-4-6072d6) fell nine times in a
;; row: the walk of the fallback compared a candidate with the one model
;; that had just failed, so two names of one account looked like two
;; backends and the run asked the same spent account three times.  A
;; spent account is a circuit breaker: the walk visits each backend once,
;; and a backend whose quota the provider named is not asked again under
;; another name.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)

(defvar gptel-model nil
  "The model variable of the transport, bound by the test.")

(defconst yeah-quota-circuit--routes
  (list (list :name "a/model" :backend 'a :model "m")
        (list :name "b/model" :backend 'b :model "m"))
  "Two accounts, two backends.")

(defun yeah-quota-circuit--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-quota-circuit--run (transport)
  "Run a turn on TRANSPORT with the two-account catalog.
Return a plist with :turn and :root."
  (let* ((root (make-temp-file "yeah-quota-circuit" t))
         (session (yeah-session-open "circuit" root))
         (turn
          (let ((yeah-model-backends yeah-quota-circuit--routes)
                (yeah-model-catalog '("a/model" "b/model"))
                (gptel-model "a/model")
                (yeah-turn-retry-delays nil))
            (yeah-turn-run session "the task" transport
                           (lambda (_request)
                             (list :effect :allow :reply :once))))))
    (list :turn turn :root root)))

(defun yeah-quota-circuit--model-of-call (calls)
  "Return the model name for the next call, given the CALLS already made."
  (if (null calls) "a/model" "b/model"))

(ert-deftest yeah-turn-quota-circuit-falls-back-once-and-never-returns ()
  "A spent account is left behind: the fallback asks the other backend once."
  (let* ((calls nil)
         (transport
          (lambda (_prompt callback)
            (let ((model (yeah-quota-circuit--model-of-call calls)))
              (push model calls)
              (if (equal model "a/model")
                  (funcall callback
                           (cons 'error
                                 (list :code "insufficient_quota"
                                       :message "Insufficient balance"
                                       :type "insufficient_quota"))
                           (list :yeah-model model
                                 :yeah-failure :quota-exhausted))
                (funcall callback
                         (list 'tool-call
                               (list (list :name "finish")
                                     (list "the answer")
                                     (lambda (_value) nil)))
                         (list :yeah-model model
                               :yeah-streamed-text
                               "Вот ответ человеку, длиннее порога обрывков."))))))
         (result (yeah-quota-circuit--run transport))
         (turn (plist-get result :turn))
         (root (plist-get result :root)))
    (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
    (should (eq 'completed (yeah-turn-state turn)))
    (should (equal '("b/model" "a/model") calls))
    (should (member '(account a) (yeah-turn-backends-exhausted turn)))
    (let* ((records (yeah-quota-circuit--records root "circuit"))
           (fallbacks
            (cl-remove-if-not
             (lambda (record)
               (equal "model-fallback" (plist-get record :type)))
             records)))
      (should (= 1 (length fallbacks)))
      (should (equal "a/model" (plist-get (car fallbacks) :from)))
      (should (equal "b/model" (plist-get (car fallbacks) :to))))))

(ert-deftest yeah-turn-quota-circuit-each-backend-once-then-fails ()
  "Two spent backends are asked once each, and the run stops with the quota."
  (let* ((calls nil)
         (transport
          (lambda (_prompt callback)
            (let ((model (yeah-quota-circuit--model-of-call calls)))
              (push model calls)
              (funcall callback
                       (cons 'error
                             (list :code "insufficient_quota"
                                   :message "Insufficient balance"
                                   :type "insufficient_quota"))
                       (list :yeah-model model
                             :yeah-failure :quota-exhausted)))))
         (result (yeah-quota-circuit--run transport))
         (turn (plist-get result :turn)))
    (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
    (should (eq 'failed (yeah-turn-state turn)))
    (should (= 2 (length calls)))
    (should (equal '("b/model" "a/model") calls))
    (should (member '(account a) (yeah-turn-backends-exhausted turn)))
    (should (member '(account b) (yeah-turn-backends-exhausted turn)))))

(ert-deftest yeah-turn-quota-circuit-fallback-model-skips-tried-backend ()
  "A second name of a tried backend is not a fallback."
  (let* ((turn (yeah-turn--make))
         (yeah-model-backends yeah-quota-circuit--routes)
         (yeah-model-catalog '("a/model" "b/model" "a/other")))
    (setf (yeah-turn-models-tried turn) '("a/model")
          (yeah-turn-backends-tried turn) '((account a)))
    (should-not (member "a/other"
                        (list (yeah-turn--fallback-model turn))))
    (should (equal "b/model" (yeah-turn--fallback-model turn)))))

(provide 'test-yeah-turn-quota-circuit)
;;; test-yeah-turn-quota-circuit.el ends here
