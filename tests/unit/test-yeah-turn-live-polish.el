;;; test-yeah-turn-live-polish.el --- the polish of the live evidence -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The live runs of 2026-12-03 (the coding task, the fixed point and
;; the study task) left three small defects in the journal.  The
;; permission request of `finish' carried the whole summary of the run
;; as its resource -- three copies of one text in three records.  The
;; usage-summary of a run that never changed its model carried `nil'
;; where the model should be -- the child of the fixed point named no
;; model at all.  This file holds both to their new behavior.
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

(defun yeah-turn-polish-test--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-turn-polish-test--seen (cell)
  "Return an answerer that records the request of every call in CELL."
  (lambda (request)
    (push request (car cell))
    (list :effect :allow :reply :once)))

(ert-deftest yeah-turn-polish-finish-asks-for-the-run ()
  "The permission request of `finish' names the run as its resource,
not the summary of the run."
  (let* ((root (make-temp-file "yeah-polish" t))
         (session (yeah-session-open "polish-finish" root))
         (seen (list nil))
         (asks 0)
         (transport
          (lambda (_prompt callback)
            (setq asks (1+ asks))
            (if (= asks 1)
                (funcall callback
                         (list 'tool-call
                               (list (list :name "finish")
                                     (list "a long summary of the work")
                                     (lambda (_v)
                                       (funcall callback "done"))))
                         (list :yeah-streamed-text
                                           "Вот полный ответ человеку, длиннее порога обрывков."))
              (funcall callback "done"))))
         (answerer (yeah-turn-polish-test--seen seen))
         (turn (yeah-turn-run session "the task" transport answerer)))
    (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
    ;; the kernel allows `finish' without asking: the request record of
    ;; the journal is where the resource is claimed
    (let* ((records (yeah-turn-polish-test--records root "polish-finish"))
           (finish-request
            (cl-find-if
             (lambda (r)
               (and (equal (plist-get r :type) "permission-request")
                    (equal (plist-get r :action) "finish")))
             records)))
      (should finish-request)
      (should (equal (plist-get finish-request :resource) "the run")))))

(ert-deftest yeah-turn-polish-usage-summary-names-the-model ()
  "A run that never changed its model names the model of the transport."
  (let* ((root (make-temp-file "yeah-polish" t))
         (session (yeah-session-open "polish-model" root))
         (asks 0)
         (transport
          (lambda (_prompt callback)
            (setq asks (1+ asks))
            (if (= asks 1)
                (funcall callback
                         (list 'tool-call
                               (list (list :name "finish")
                                     (list "done")
                                     (lambda (_v)
                                       (funcall callback "the answer"))))
                         (list :yeah-streamed-text
                                           "Вот полный ответ человеку, длиннее порога обрывков."))
              (funcall callback "done"))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((gptel-model 'fake-live-model))
      (let ((turn (yeah-turn-run session "the task" transport answerer)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (let* ((records (yeah-turn-polish-test--records root "polish-model"))
               (summary (cl-find-if
                         (lambda (r)
                           (equal (plist-get r :type) "usage-summary"))
                         records)))
          (should summary)
          (should (equal (plist-get summary :model) "fake-live-model")))))))

(ert-deftest yeah-turn-polish-usage-summary-names-the-model-of-the-request ()
  "A run whose model travels a route names that model, not the default.
The sessions of 2026-12-05 ran on glm/glm-5.3 and their summaries said
glm-5.3-flash: the binding of the route was gone when the run ended."
  (let* ((root (make-temp-file "yeah-polish" t))
         (session (yeah-session-open "polish-route" root))
         (transport
          (lambda (_prompt callback)
            (funcall callback "the answer"
                     (list :yeah-model "glm/glm-5.3"))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((gptel-model 'glm-5.3-flash))
      (let ((turn (yeah-turn-run session "the task" transport answerer nil 0)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (let* ((records (yeah-turn-polish-test--records root "polish-route"))
               (summary (cl-find-if
                         (lambda (r)
                           (equal (plist-get r :type) "usage-summary"))
                         records)))
          (should summary)
          (should (equal (plist-get summary :model) "glm/glm-5.3")))))))

(ert-deftest yeah-turn-polish-request-started-is-written-before-the-answer ()
  "Every request of the model is an event the client can see.
The live turns of 2026-12-05 at 10:09 and 10:15 were silent from the
prompt to the cancel: nothing in the journal said the provider was being
asked, and silence was the only thing the wire said."
  (let* ((root (make-temp-file "yeah-polish" t))
         (session (yeah-session-open "polish-request" root))
         (transport (lambda (_prompt callback) (funcall callback "done")))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((turn (yeah-turn-run session "the task" transport answerer nil 0)))
      (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
      (let* ((records (yeah-turn-polish-test--records root "polish-request"))
             (types (mapcar (lambda (r) (plist-get r :type)) records))
             (request (cl-find-if
                       (lambda (r)
                         (equal (plist-get r :type) "request-started"))
                       records)))
        (should request)
        (should (string-match-p "-turn-1\\'" (plist-get request :turn_id)))
        (should (< (cl-position "request-started" types :test #'equal)
                   (cl-position "assistant-message" types :test #'equal)))))))

(ert-deftest yeah-turn-polish-falls-back-after-the-retry-budget-is-spent ()
  "A provider that never answered spends the budget of its backend; the run
asks the rest of its question on the model of another backend.
The owner decided on 2026-12-05 that a run the provider silenced is a
failure of the agent: the agent that switches backends does not fall."
  (let* ((root (make-temp-file "yeah-polish" t))
         (session (yeah-session-open "polish-fallback" root))
         (calls 0)
         (overrides nil)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (push yeah-model--override overrides)
            (if (<= calls 3)
                (funcall callback
                         (cons 'error
                               "the provider did not answer within 0.02 seconds")
                         (list :error "the provider did not answer"))
              (funcall callback
                       (list 'tool-call
                             (list (list :name "finish")
                                   (list "the answer")
                                   (lambda (_value) nil)))
                       (list :yeah-model "backup/model"
                             :yeah-streamed-text
                             "Вот полный ответ человеку, длиннее порога обрывков.")))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((yeah-model-backends
           (list (list :name "backup/model" :backend 'backup
                       :model 'backup)))
          (gptel-model 'glm-5.3-flash)
          (yeah-turn-retry-delays nil))
      (let ((turn (yeah-turn-run session "the task" transport answerer)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (should (eq 'completed (yeah-turn-state turn)))
        (let* ((records (yeah-turn-polish-test--records root "polish-fallback"))
               (fallback (cl-find-if
                          (lambda (r)
                            (equal (plist-get r :type) "model-fallback"))
                          records)))
          (should fallback)
          (should (equal "glm-5.3-flash" (plist-get fallback :from)))
          (should (equal "backup/model" (plist-get fallback :to)))
          (should (string-match-p "provider did not answer"
                                  (plist-get fallback :reason)))
          ;; Three attempts rode the model of the session; the answer came
          ;; from the fallback, and the fallback held for the run.
          (should (equal '(nil nil nil "backup/model")
                         (nreverse overrides)))
          (should (= 4 calls)))))))

(ert-deftest yeah-turn-polish-a-run-out-of-backends-fails ()
  "A run out of untried backends ends with its reason: the walk visits
every backend once, and a world with no untried account left has no
road to walk."
  (let* ((root (make-temp-file "yeah-polish" t))
         (session (yeah-session-open "polish-once" root))
         (calls 0)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (funcall callback
                     (cons 'error "the provider did not answer")
                     (list :error "the provider did not answer"))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((yeah-model-backends
           (list (list :name "backup/model" :backend 'backup
                       :model 'backup)))
          (gptel-model 'glm-5.3-flash)
          (yeah-turn-retry-delays nil))
      (let ((turn (yeah-turn-run session "the task" transport answerer)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (should (eq 'failed (yeah-turn-state turn)))
        ;; three attempts on the model of the session, one hop to the
        ;; only account, three attempts there -- and no untried
        ;; backend left, so the run ends with its reason
        (should (= 6 calls))))))

(ert-deftest yeah-turn-polish-the-fallback-walks-the-untried-backends ()
  "The walk visits every backend once: a backend that fails after the
first hop does not end the run while an untried account still holds
quota.  The live run of 2026-12-16 16:21 UTC fell from a spent account
to the backend of the service -- spent too -- and ended failed with two
more accounts configured; the owner decided on 2026-12-16 that the
walk does not stop after one hop.  The last account answers, so the
honest run completes; a run that forgot what it tried would cycle
between the failing accounts until its deadline and answer with more
calls than the walk made."
  (let* ((root (make-temp-file "yeah-polish-walk" t))
         (session (yeah-session-open "polish-walk" root))
         (calls 0)
         (models nil)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (push (or yeah-model--override "session/model") models)
            (if (equal yeah-model--override "fourth/model")
                (funcall callback
                         (list 'tool-call
                               (list (list :name "finish")
                                     (list "the answer")
                                     (lambda (_value) nil)))
                         (list :yeah-model "fourth/model"
                               :yeah-streamed-text
                               "Вот полный ответ человеку, длиннее порога обрывков."))
              (funcall callback
                       (cons 'error "the provider did not answer")
                       (list :error "the provider did not answer")))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((yeah-model-backends
           (list (list :name "backup/model" :backend 'backup
                       :model 'backup)
                 (list :name "third/model" :backend 'third
                       :model 'third)
                 (list :name "fourth/model" :backend 'fourth
                       :model 'fourth)))
          (gptel-model 'session/model)
          (yeah-turn-retry-delays nil))
      (let ((turn (yeah-turn-run session "the task" transport answerer
                                 nil nil nil nil 15)))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (should (eq 'completed (yeah-turn-state turn)))
        (let* ((records (yeah-turn-polish-test--records root "polish-walk"))
               (hops (cl-loop for r in records
                              when (equal (plist-get r :type)
                                          "model-fallback")
                              collect (cons (plist-get r :from)
                                            (plist-get r :to)))))
          ;; Three attempts on the model of the session, a hop to the
          ;; first account, three attempts there, a hop to the second
          ;; account, three attempts there, and a hop to the third
          ;; account -- where the answer finally came.
          (should (equal '(("session/model" . "backup/model")
                           ("backup/model" . "third/model")
                           ("third/model" . "fourth/model"))
                         hops))
          (should (equal '("session/model" "session/model" "session/model"
                           "backup/model" "backup/model" "backup/model"
                           "third/model" "third/model" "third/model"
                           "fourth/model")
                         (nreverse models)))
          (should (= 10 calls)))))))

(ert-deftest yeah-turn-polish-a-retry-waits-before-it-asks-again ()
  "A dropped request is not asked again at once: the wait of the retry
gives a silent provider the time to come back, and the run does not spin
while it waits."
  (let* ((root (make-temp-file "yeah-polish" t))
         (session (yeah-session-open "polish-wait" root))
         (calls 0)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (if (= calls 1)
                (funcall callback
                         (cons 'error "the provider dropped the request")
                         (list :error "the provider dropped the request"))
              (funcall callback
                       (list 'tool-call
                             (list (list :name "finish")
                                   (list "the answer")
                                   (lambda (_value) nil)))
                       (list :yeah-streamed-text
                             "Вот полный ответ человеку, длиннее порога обрывков.")))))
         (answerer (lambda (_request) (list :effect :allow :reply :once))))
    (let ((yeah-turn-retry-delays '(0.02)))
      (let ((turn (yeah-turn-run session "the task" transport answerer)))
        ;; The first call answered with the error, and the retry waits:
        ;; nothing was asked while the transport returned.
        (should (= 1 calls))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (should (eq 'completed (yeah-turn-state turn)))
        (should (= 2 calls))
        (let ((records (yeah-turn-polish-test--records root "polish-wait")))
          (should (cl-find-if
                   (lambda (r)
                     (and (equal "retry" (plist-get r :type))
                          (string-match-p "dropped"
                                          (plist-get r :payload))))
                   records)))))))

(ert-deftest yeah-turn-polish-nil-delays-ask-again-at-once ()
  "Nil delays keep the old behaviour: the retry fires in the same breath."
  (let* ((root (make-temp-file "yeah-polish" t))
         (session (yeah-session-open "polish-at-once" root))
         (calls 0)
         (transport
          (lambda (_prompt callback)
            (setq calls (1+ calls))
            (if (= calls 1)
                (funcall callback
                         (cons 'error "dropped")
                         (list :error "dropped"))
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
        ;; The retry was asked before the run returned.
        (should (= 2 calls))
        (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
        (should (eq 'completed (yeah-turn-state turn)))))))

(provide 'test-yeah-turn-live-polish)
;;; test-yeah-turn-live-polish.el ends here
