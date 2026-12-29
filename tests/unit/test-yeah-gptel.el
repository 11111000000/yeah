;;; test-yeah-gptel.el --- ERT tests for yeah-gptel -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The fake gptel in these tests implements the public request contract.  No
;; network or installed gptel is required.

;;; Code:

(require 'ert)
(require 'yeah-gptel)

(defmacro yeah-gptel-test--with-contract (&rest body)
  "Run BODY with a supported fake gptel version and dynamic settings."
  (declare (indent 0))
  `(let ((gptel-version "0.9.9.6")
         (gptel-backend 'global-backend)
         (gptel-model 'global-model)
         (gptel-tools '(global-tool))
         (gptel-use-tools t)
         (gptel-use-context 'system))
     (cl-letf (((symbol-function 'gptel-make-tool)
                (lambda (&rest slots) slots)))
       ,@body)))

(ert-deftest yeah-gptel-check-contract-accepts-supported-version ()
  (yeah-gptel-test--with-contract
    (cl-letf (((symbol-function 'gptel-request)
               (lambda (&rest _args) nil))
              ((symbol-function 'gptel-make-tool)
               (lambda (&rest slots) slots)))
      (should (eq t (yeah-gptel-check-contract))))))

(ert-deftest yeah-gptel-check-contract-rejects-unsupported-version ()
  (yeah-gptel-test--with-contract
    (setq gptel-version "0.0.0")
    (should-error (yeah-gptel-check-contract) :type 'user-error)))

(ert-deftest yeah-gptel-check-contract-rejects-missing-gptel ()
  (cl-letf (((symbol-function 'gptel-request) nil))
    (should-error (yeah-gptel-check-contract) :type 'user-error)))

(ert-deftest yeah-gptel-request-freezes-private-configuration ()
  (yeah-gptel-test--with-contract
    (let (captured returned)
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (prompt &rest keys)
                   (setq captured
                         (list :prompt prompt :keys keys
                               :backend gptel-backend :model gptel-model
                               :tools gptel-tools :use-tools gptel-use-tools
                               :use-context gptel-use-context))
                   (setq returned (list 'request-fsm)))))
        (yeah-gptel-request "question" #'ignore
                            :backend 'private-backend :model 'private-model
                            :tools nil :system "private system"
                            :stream t :context 'private-context :dry-run t))
      (should (equal "question" (plist-get captured :prompt)))
      (should (eq 'private-backend (plist-get captured :backend)))
      (should (eq 'private-model (plist-get captured :model)))
      (should-not (plist-get captured :tools))
      (should-not (plist-get captured :use-tools))
      (should-not (plist-get captured :use-context))
      (let ((keys (plist-get captured :keys)))
        (should (equal "private system" (plist-get keys :system)))
        (should (eq t (plist-get keys :stream)))
        (should (eq 'private-context (plist-get keys :context)))
        (should (eq t (plist-get keys :dry-run))))
      (should (equal '(request-fsm) returned))
      (should (eq 'global-backend gptel-backend))
      (should (eq 'global-model gptel-model))
      (should (equal '(global-tool) gptel-tools))
      (should (eq 'system gptel-use-context)))))

(ert-deftest yeah-gptel-request-uses-the-model-of-the-run-in-force ()
  "The model of the session reaches the model.
The model of a session is bound around the call of the transport, and the
transport of gptel takes that model when nobody named another one."
  (yeah-gptel-test--with-contract
    (let (captured)
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest _keys)
                   (setq captured gptel-model)
                   nil)))
        (let ((yeah-model--current "glm-5.3-flash"))
          (yeah-gptel-request "question" #'ignore :tools nil)))
      (should (eq 'glm-5.3-flash captured)))))

(ert-deftest yeah-gptel-request-routes-a-model-to-its-account ()
  "The route of a model names the account that runs it.
The request binds the backend of that account and the model name the
account knows, and the globals of the service stay what they were."
  (yeah-gptel-test--with-contract
    (let (captured)
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest _keys)
                   (setq captured (list :backend gptel-backend
                                        :model gptel-model))
                   nil)))
        (let ((yeah-model-backends
               (list (list :name "glm/glm-5.3-flash" :backend 'glm-backend
                           :model 'glm-5.3-flash)))
              (yeah-model--current "glm/glm-5.3-flash"))
          (yeah-gptel-request "question" #'ignore :tools nil)))
      (should (eq 'glm-backend (plist-get captured :backend)))
      (should (eq 'glm-5.3-flash (plist-get captured :model)))
      ;; The configuration was captured for this request only.
      (should (eq 'global-backend gptel-backend))
      (should (eq 'global-model gptel-model)))))

(ert-deftest yeah-gptel-request-keeps-a-name-without-a-route-on-the-service ()
  "A name that no route holds runs on the one backend of the service."
  (yeah-gptel-test--with-contract
    (let (captured)
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest _keys)
                   (setq captured (list :backend gptel-backend
                                        :model gptel-model))
                   nil)))
        (let ((yeah-model-backends
               (list (list :name "glm/glm-5.3-flash" :backend 'glm-backend
                           :model 'glm-5.3-flash)))
              (yeah-model--current "glm-5.3-flash"))
          (yeah-gptel-request "question" #'ignore :tools nil)))
      (should (eq 'global-backend (plist-get captured :backend)))
      (should (eq 'glm-5.3-flash (plist-get captured :model))))))

(ert-deftest yeah-gptel-request-explicit-backend-wins-over-the-route ()
  "A caller that named a backend named a backend: the route stays out."
  (yeah-gptel-test--with-contract
    (let (captured)
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest _keys)
                   (setq captured (list :backend gptel-backend
                                        :model gptel-model))
                   nil)))
        (let ((yeah-model-backends
               (list (list :name "glm/glm-5.3-flash" :backend 'glm-backend
                           :model 'glm-5.3-flash)))
              (yeah-model--current "glm/glm-5.3-flash"))
          (yeah-gptel-request "question" #'ignore :tools nil
                              :backend 'private-backend)))
      (should (eq 'private-backend (plist-get captured :backend)))
      ;; The route still names the model the account knows.
      (should (eq 'glm-5.3-flash (plist-get captured :model))))))

(ert-deftest yeah-gptel-request-a-symbol-model-bypasses-the-routes ()
  "A model that was passed as a symbol travels as it was given."
  (yeah-gptel-test--with-contract
    (let (captured)
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest _keys)
                   (setq captured (list :backend gptel-backend
                                        :model gptel-model))
                   nil)))
        (let ((yeah-model-backends
               (list (list :name "glm/glm-5.3-flash" :backend 'glm-backend
                           :model 'glm-5.3-flash)))
              (yeah-model--current "glm/glm-5.3-flash"))
          (yeah-gptel-request "question" #'ignore :tools nil
                              :model 'private-model)))
      (should (eq 'global-backend (plist-get captured :backend)))
      (should (eq 'private-model (plist-get captured :model))))))

(ert-deftest yeah-gptel-request-builds-registry-tools-by-default ()
  (yeah-gptel-test--with-contract
    (let (captured)
      (cl-letf (((symbol-function 'gptel-make-tool)
                 (lambda (&rest slots) slots))
                ((symbol-function 'gptel-request)
                 (lambda (_prompt &rest _keys)
                   (setq captured (list :tools gptel-tools
                                        :use-tools gptel-use-tools))
                   nil)))
        (yeah-gptel-request "question" #'ignore))
      (should (>= (length (plist-get captured :tools)) 1))
      (should (equal "read" (plist-get (car (plist-get captured :tools)) :name)))
      (should (eq t (plist-get captured :use-tools))))))

(ert-deftest yeah-gptel-request-does-not-install-global-hooks ()
  (yeah-gptel-test--with-contract
    (let (hook-called)
      (cl-letf (((symbol-function 'add-hook)
                 (lambda (&rest _args) (setq hook-called t)))
                ((symbol-function 'remove-hook)
                 (lambda (&rest _args) (setq hook-called t)))
                ((symbol-function 'gptel-request)
                 (lambda (&rest _args) nil)))
        (yeah-gptel-request "question" #'ignore :tools nil))
    (should-not hook-called))))

(ert-deftest yeah-gptel-prelude-routes-native-tools-before-shell ()
  "The default prompt names the Emacs-native and review tools, and
reserves the shell for work that no purpose-built tool covers."
  (let ((prompt yeah-gptel-prelude))
    (dolist (tool '("buffer-read" "introspect" "elisp-check" "diagnostics"
                    "git_status" "git_diff" "git_commit"))
      (should (string-match-p (regexp-quote tool) prompt)))
    (should (string-match-p "Prefer the purpose-built tool" prompt))
    (should (string-match-p "do not use it merely to" prompt))
    (should (string-match-p "repeat .git status" prompt))))

(ert-deftest yeah-gptel-request-rejects-invalid-callback ()
  (should-error (yeah-gptel-request "question" nil) :type 'user-error))

(ert-deftest yeah-gptel-tool-for-rejects-unknown-tool ()
  (cl-letf (((symbol-function 'gptel-make-tool)
             (lambda (&rest slots) slots)))
    (should-error (yeah-gptel-tool-for "does-not-exist") :type 'user-error)))

(ert-deftest yeah-gptel-callback-normalizes-errors-and-usage ()
  (let (answer received-info)
    (yeah-gptel--callback
     (lambda (response info)
       (setq answer response received-info info))
     nil
     (list :status "HTTP 429" :tokens '(:input 120 :output 7 :cache 3)))
    (should (equal '(error . "HTTP 429") answer))
    (should (equal '(:input 120 :output 7 :cache 3 :cached nil)
                   (plist-get received-info :yeah-usage)))))

(ert-deftest yeah-gptel-callback-classifies-provider-failures ()
  "The adapter classifies failures before the turn decides its road."
  (dolist (case
           (list
            (list (list :error
                        (list :code "rate_limit_exceeded"
                              :message "Weekly/Monthly Limit Exhausted"
                              :type "rate_limit_exceeded"))
                  :quota-exhausted)
            (list (list :http-status 429 :error "too many requests")
                  :rate-limited)
            (list (list :http-status 401 :error "invalid api key")
                  :auth-failed)
            (list (list :error "connection reset")
                  :transport-failed)
            (list (list :http-status 400 :error "unknown model")
                  :provider-refused)))
    (let (received-info)
      (yeah-gptel--callback
       (lambda (_response info) (setq received-info info))
       nil (car case))
      (should (eq (cadr case)
                  (plist-get received-info :yeah-failure))))))

(ert-deftest yeah-gptel-callback-carries-the-model-of-the-request ()
  "The info of an answer names the model the request ran on."
  (let (received-info)
    (yeah-gptel--callback (lambda (_response info) (setq received-info info))
                           "text" nil "glm/glm-5.3")
    (should (equal "glm/glm-5.3" (plist-get received-info :yeah-model)))))

(defun yeah-gptel-test--pump (predicate)
  "Wait until PREDICATE holds, serving the timers of the request."
  (let ((waited 0))
    (while (and (not (funcall predicate)) (< waited 1))
      (accept-process-output nil 0.02)
      (setq waited (+ waited 0.02)))
    (funcall predicate)))

(ert-deftest yeah-gptel-callback-preserves-public-response-shapes ()
  (dolist (response '("text" t (reasoning . "thinking") (tool-call)))
    (let (answer)
      (yeah-gptel--callback (lambda (value _info) (setq answer value))
                            response nil)
      (should (equal response answer)))))

(ert-deftest yeah-gptel-timeout-bound-covers-flash ()
  "The silence bound covers the model that stalls.
The live turns of 2026-12-08 14:58 and 15:55 were glm-5.3-flash turns
the default of 240 seconds aborted, and both retries answered: the
entry of the alist matches the routed name of flash as it matches the
name of its senior, and a model no entry names keeps the default."
  (should (equal 360 (yeah-gptel--timeout-bound "glm/glm-5.3")))
  (should (equal 360 (yeah-gptel--timeout-bound "glm/glm-5.3-flash")))
  (should (equal 240 (yeah-gptel--timeout-bound "gpt-x")))
  (should (equal 240 (yeah-gptel--timeout-bound nil))))

(ert-deftest yeah-gptel-request-ends-at-its-timeout ()
  "A request that sees no answer ends at its own bound.
The live turns of 2026-12-05 at 10:09 and 10:15 waited six minutes and
more, and only the cancel of the person stopped them."
  (yeah-gptel-test--with-contract
    (let ((answers nil)
          (returned nil))
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (&rest _args) (list 'fake-fsm))))
        (setq returned
              (let ((yeah-gptel-request-timeout 0.02))
                (yeah-gptel-request
                 "question"
                 (lambda (answer &optional info)
                   (push (list answer info) answers)))))
        (should (equal '(fake-fsm) returned))
        (should (yeah-gptel-test--pump (lambda () answers)))
        (should (equal 1 (length answers)))
        (should (equal '(error . "the provider did not answer within 0.02 seconds")
                       (car (car answers))))
        (should (equal "the provider did not answer within 0.02 seconds"
                       (plist-get (nth 1 (car answers)) :error)))
        ;; The first terminal answer wins: no second answer arrives.
        (accept-process-output nil 0.05)
        (should (equal 1 (length answers)))))))

(ert-deftest yeah-gptel-request-cancels-the-timer-when-the-provider-answers ()
  "A request that is answered does not answer again from its timer."
  (yeah-gptel-test--with-contract
    (let ((answers nil))
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest keys)
                   (funcall (plist-get keys :callback) "the answer" nil))))
        (let ((yeah-gptel-request-timeout 0.02))
          (yeah-gptel-request
           "question"
           (lambda (answer &optional _info)
             (push answer answers))))
        (should (equal '("the answer") answers))
        (accept-process-output nil 0.05)
        (should (equal '("the answer") answers))))))

(ert-deftest yeah-gptel-request-names-the-model-of-the-request ()
  "The model in force at the call reaches the info of the answer.
A session whose model travels a route does not inherit the name of the
service default: the sessions of 2026-12-05 ran on glm/glm-5.3 and their
summaries said MiniMax."
  (yeah-gptel-test--with-contract
    (let ((answers nil))
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest keys)
                   (funcall (plist-get keys :callback) "the answer" nil))))
        (let ((yeah-model--current "glm/glm-5.3"))
          (yeah-gptel-request
           "question"
           (lambda (_answer &optional info)
             (push info answers))))
        (should (equal "glm/glm-5.3"
                       (plist-get (car answers) :yeah-model)))))))

(ert-deftest yeah-gptel-request-answers-once-with-the-whole-stream ()
  "A streamed answer reaches the caller once, whole; the chunks reach the
caller that shows the answer as the model writes it.

No call of the model follows this stream, so the answer of the stream is
the answer: nothing waits for a call that does not come."
  (yeah-gptel-test--with-contract
    (let ((answers nil)
          (chunks nil))
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest keys)
                   (let ((callback (plist-get keys :callback)))
                     (funcall callback "Hello" nil)
                     (funcall callback " world" nil)
                     (funcall callback t nil)))))
        (let ((yeah-gptel-request-timeout 0.5))
          (yeah-gptel-request
           "question"
           (lambda (answer &optional _info)
             (push answer answers))
           :stream t
           :on-chunk (lambda (text) (push text chunks))))
        (let ((deadline (+ (float-time) 2)))
          (while (and (null answers) (< (float-time) deadline))
            (accept-process-output nil 0.02))))
      (should (equal '("Hello world") answers))
      (should (equal '("Hello" " world") (nreverse chunks))))))

(ert-deftest yeah-gptel-request-keeps-a-whole-answer-whole-without-a-stream ()
  "Without a stream a string is the answer, as it always was."
  (yeah-gptel-test--with-contract
    (let ((answers nil))
      (cl-letf (((symbol-function 'gptel-request)
                 (lambda (_prompt &rest keys)
                   (funcall (plist-get keys :callback) "the answer" nil))))
        (let ((yeah-gptel-request-timeout 0.5))
          (yeah-gptel-request
           "question"
           (lambda (answer &optional _info)
             (push answer answers)))))
      (should (equal '("the answer") answers)))))


(ert-deftest yeah-gptel-request-keeps-the-tool-call-that-follows-the-stream ()
  ;; gptel hands the end of a stream to the callback and moves its machine
  ;; to the tool state afterwards: the tool calls of the request arrive one
  ;; tick after the end of the stream.  A request that settles on the end of
  ;; the stream drops the call of the model -- the live run of 2026-12-09
  ;; answered "read https://example.com" with an empty answer four times
  ;; over and never ran the fetch the model had asked for.  The info of the
  ;; request carries the call of the model, as gptel's info does.
  (yeah-gptel-test--with-contract
    (let ((yeah-gptel-request-timeout 0))
      (let ((answers nil))
        (cl-letf (((symbol-function 'gptel-request)
                   (lambda (_prompt &rest keys)
                     (let ((cb (plist-get keys :callback)))
                       (funcall cb '(reasoning . "the model thinks") (list :status "ok"))
                       (funcall cb t (list :status "ok"
                                           :tool-use
                                           (list (list :id "call_1"
                                                       :name "fetch"
                                                       :args (list :url
                                                                   "https://example.com")))))
                       (funcall cb (cons 'tool-call
                                         (list (list 'tool nil #'ignore)))
                                (list :status "ok"))
                       nil))))
          (yeah-gptel-request "question"
                              (lambda (response _info) (push response answers))
                              :tools nil :stream t))
        (let ((deadline (+ (float-time) 2)))
          (while (and (not (assq 'tool-call answers)) (< (float-time) deadline))
            (accept-process-output nil 0.02)))
        (should (assq 'tool-call answers))
        ;; The empty answer of the end of the stream must not have reached
        ;; the run: the model asked for a tool, not for silence.
        (should-not (member "" answers))))))

(ert-deftest yeah-gptel-request-answers-a-stream-with-its-text ()
  ;; A stream that ends with text and without a tool call answers with that
  ;; text: no call of the model follows it, so the answer waits for nobody.
  (yeah-gptel-test--with-contract
    (let ((yeah-gptel-request-timeout 0))
      (let ((answers nil))
        (cl-letf (((symbol-function 'gptel-request)
                   (lambda (_prompt &rest keys)
                     (let ((cb (plist-get keys :callback)))
                       (funcall cb "theanswer" (list :status "ok"))
                       (funcall cb t (list :status "ok"))
                       nil))))
          (yeah-gptel-request "question"
                              (lambda (response _info) (push response answers))
                              :tools nil :stream t))
        (let ((deadline (+ (float-time) 2)))
          (while (and (not (member "theanswer" answers)) (< (float-time) deadline))
            (accept-process-output nil 0.02)))
        (should (member "theanswer" answers))))))

(ert-deftest yeah-gptel-request-keeps-the-tool-call-that-follows-the-answer ()
  ;; The same order without a stream: gptel hands the answer of the request
  ;; to the callback and moves the machine of the request to the tool state
  ;; afterwards, so the call of the model follows the answer by one tick.  A
  ;; request that settles on the answer drops the call, and the words the
  ;; model wrote before the call are lost with it.
  (yeah-gptel-test--with-contract
    (let ((yeah-gptel-request-timeout 0))
      (let ((answers nil)
            (infos nil))
        (cl-letf (((symbol-function 'gptel-request)
                   (lambda (_prompt &rest keys)
                     (let ((cb (plist-get keys :callback)))
                       (funcall cb "the words before the call"
                                (list :status "ok"
                                      :tool-use
                                      (list (list :id "call_1"
                                                  :name "fetch"
                                                  :args (list :url
                                                              "https://example.com")))))
                       (funcall cb (cons 'tool-call
                                         (list (list 'tool nil #'ignore)))
                                (list :status "ok"))
                       nil))))
          (yeah-gptel-request "question"
                              (lambda (response &optional info)
                                (push response answers)
                                (push info infos))
                              :tools nil))
        (let ((deadline (+ (float-time) 2)))
          (while (and (not (assq 'tool-call answers)) (< (float-time) deadline))
            (accept-process-output nil 0.02)))
        (should (assq 'tool-call answers))
        ;; The answer of the request must not have reached the run on its
        ;; own: the model asked for a tool, and the words it wrote travel
        ;; with the call.
        (should-not (member "the words before the call" answers))
        (should (equal "the words before the call"
                       (plist-get (car infos) :yeah-streamed-text)))))))

(provide 'test-yeah-gptel)
;;; test-yeah-gptel.el ends here
