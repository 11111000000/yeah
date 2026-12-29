;;; test-yeah-turn-quota-exhausted.el --- a spent quota is not a retry -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The live run of 2026-12-15 met a provider account that answered
;; `rate_limit_exceeded' with "Weekly/Monthly Limit Exhausted.  Your
;; limit will reset at 2026-12-16" and no HTTP status.  The kernel
;; classified the answer as a dropped request, asked again twice, and
;; fell: a quota of an account is not restored by asking again, and the
;; reset the answer names is hours away.  This file holds the spent
;; quota to its new behavior -- the run ends failed in one request,
;; with the text of the provider as its reason.
;;
;; The transports here are FAKES.  No network is touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)

(defvar gptel-model nil
  "The model variable of the transport, bound by the test.")

(defun yeah-turn-quota-test--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(ert-deftest yeah-turn-quota-exhausted-fails-the-run-in-one-request ()
  "A limit-exhausted answer without an HTTP status is not a dropped request.
The quota of the account is spent, and no ask returns it: the run ends
failed after one request, and the journal holds the reason the provider
named, not a retry it could not answer.  The LIVE shape of the answer
is a plist of `:code', `:message' and `:type' under `(error . PLIST)' --
the transport puts no `:error' into the info, and the reason travels as
the plist itself; the first version of the fix fed the check a string
and proved nothing about this road (the live run of 2026-12-16 spent
two retries with the fix on board)."
  (let* ((root (make-temp-file "yeah-quota" t))
         (session (yeah-session-open "quota-no-status" root))
         (calls 0)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (funcall callback
                     (cons 'error
                           (list :code "rate_limit_exceeded"
                                 :message "Weekly/Monthly Limit Exhausted. Your limit will reset at 2026-12-16"
                                 :param :null
                                 :type "rate_limit_exceeded"))
                     (list :yeah-model "glm-5.3-flash"
                           :yeah-failure :quota-exhausted))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((yeah-turn-retry-delays nil))
      (let ((turn (yeah-turn-run session "the task" transport answerer)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (should (eq 'failed (yeah-turn-state turn)))
        (should (= 1 calls))
        (should (string-match-p "Limit Exhausted" (yeah-turn-error turn)))
        (let* ((records (yeah-turn-quota-test--records root "quota-no-status"))
               (types (mapcar (lambda (r) (plist-get r :type)) records)))
          (should (member "error" types))
          (should-not (member "retry" types))
          (let ((error (cl-find-if
                        (lambda (record)
                          (equal (plist-get record :type) "error"))
                        records)))
            (should (equal "quota-exhausted"
                           (plist-get error :failure)))))))))

(ert-deftest yeah-turn-quota-exhausted-under-a-busy-status-is-not-a-retry ()
  "A quota answer under a busy status names the account, not the road.
A 429 usually says the provider is busy and says so only for a moment;
a text of a spent quota under the same status says the account itself
is out, and the run ends failed in one request instead of waiting for
a reset that is hours away."
  (let* ((root (make-temp-file "yeah-quota" t))
         (session (yeah-session-open "quota-429" root))
         (calls 0)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (funcall callback
                     (cons 'error "quota exceeded for this account")
                     (list :error "quota exceeded for this account"
                           :http-status 429
                           :yeah-failure :quota-exhausted))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((yeah-turn-retry-delays nil))
      (let ((turn (yeah-turn-run session "the task" transport answerer)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (should (eq 'failed (yeah-turn-state turn)))
        (should (= 1 calls))
        (let* ((records (yeah-turn-quota-test--records root "quota-429"))
               (types (mapcar (lambda (r) (plist-get r :type)) records)))
          (should (member "error" types))
          (should-not (member "retry" types))
          (let ((error (cl-find-if
                        (lambda (record)
                          (equal (plist-get record :type) "error"))
                        records)))
            (should (equal "quota-exhausted"
                           (plist-get error :failure)))))))))

(ert-deftest yeah-turn-structured-rate-limit-is-retried ()
  "A structured transient rate limit is retried, not treated as quota."
  (let* ((root (make-temp-file "yeah-rate-limit" t))
         (session (yeah-session-open "rate-limit" root))
         (calls 0)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (if (= calls 1)
                (funcall callback
                         (cons 'error "the provider is busy")
                         (list :yeah-failure :rate-limited
                               :yeah-model "glm-5.3-flash"))
              (funcall callback
                       (list 'tool-call
                             (list (list :name "finish")
                                   (list "the answer")
                                   (lambda (_value) nil)))
                       (list :yeah-streamed-text
                             "Вот полный ответ человеку, длиннее порога обрывков.")))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((yeah-turn-retry-delays nil))
      (let ((turn (yeah-turn-run session "the task" transport answerer)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (should (eq 'completed (yeah-turn-state turn)))
        (should (= 2 calls))
        (let ((records (yeah-turn-quota-test--records root "rate-limit")))
          (should (cl-find-if
                   (lambda (record)
                     (equal "retry" (plist-get record :type)))
                   records)))))))

(provide 'test-yeah-turn-quota-exhausted)
;;; test-yeah-turn-quota-exhausted.el ends here
