;;; test-yeah-gptel-providers.el --- the gptel provider of the accounts -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The fake gptel in these tests implements the public contract the
;; provider uses: the constructors build plists, the request answers
;; through its callback.  No network and no installed gptel is
;; required.  The real kind table is held to its constructors by
;; content, so a control that swaps one constructor turns the file red.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-gptel-providers)

(defmacro yeah-gptel-providers-test--with-fake-transport (&rest body)
  "Run BODY with the constructors and request of the contract faked."
  (declare (indent 0))
  `(let ((yeah-gptel-providers-test--built nil)
         (yeah-gptel-providers-test--asked nil))
     (cl-letf (((symbol-function 'gptel-request)
                (lambda (&rest _args) 'fake-fsm))
               ((symbol-function 'yeah-test--make-openai)
                (lambda (name &rest slots)
                  (setq yeah-gptel-providers-test--built
                        (list 'openai name slots))
                  (list 'backend 'openai name)))
               ((symbol-function 'yeah-test--make-responses)
                (lambda (name &rest slots)
                  (setq yeah-gptel-providers-test--built
                        (list 'responses name slots))
                  (list 'backend 'responses name))))
       ,@body)))

(defmacro yeah-gptel-providers-test--with-gptel-present (&rest body)
  "Run BODY as if gptel were loaded: the require gate holds."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'yeah-gptel--require-gptel)
              (lambda (&rest _) t)))
     ,@body))

(defvar yeah-gptel-providers-test--fake-table
  '((openai . (cl-lib yeah-test--make-openai))
    (openai-responses . (cl-lib yeah-test--make-responses)))
  "The fake kind table: the features exist, the constructors are fakes.")

(ert-deftest yeah-gptel-providers-real-table-names-the-constructors-of-gptel ()
  "The kind table holds the constructors of the pinned gptel, by content."
  (should (equal '(gptel-openai gptel-make-openai)
                 (cdr (assq 'openai yeah-gptel-providers--kinds))))
  (should (equal '(gptel-openai-responses gptel-make-openai-responses)
                 (cdr (assq 'openai-responses yeah-gptel-providers--kinds)))))

(ert-deftest yeah-gptel-providers-build-builds-the-kind-it-names ()
  "The kind of the account names the constructor, and the spec travels."
  (yeah-gptel-providers-test--with-fake-transport
   (let ((yeah-gptel-providers--kinds yeah-gptel-providers-test--fake-table)
         (spec (list :id "zai_2" :kind 'openai-responses
                     :host "api.z.ai" :endpoint "/api/v1/responses"
                     :models (list "glm-5.3-flash" "glm-5.3")
                     :key-env "YEAH_ACP_ACCOUNT_ZAI_2_KEY")))
     (should (equal '(backend responses "yeah-zai_2")
                    (yeah-gptel-providers-build spec "kk")))
     (should (equal 'responses (car yeah-gptel-providers-test--built)))
     (should (equal "yeah-zai_2" (cadr yeah-gptel-providers-test--built)))
     (let ((slots (nth 2 yeah-gptel-providers-test--built)))
       (should (equal "api.z.ai" (plist-get slots :host)))
       (should (equal "/api/v1/responses" (plist-get slots :endpoint)))
       (should (equal "kk" (plist-get slots :key)))
       (should (equal '(glm-5.3-flash glm-5.3) (plist-get slots :models)))
       (should (plist-get slots :stream))))))

(ert-deftest yeah-gptel-providers-build-builds-the-openai-kind-too ()
  "The plain openai kind builds its own constructor, not the responses one."
  (yeah-gptel-providers-test--with-fake-transport
   (let ((yeah-gptel-providers--kinds yeah-gptel-providers-test--fake-table)
         (spec (list :id "glm3" :kind 'openai :host "api.z.ai"
                     :endpoint "/api/paas/v4/chat/completions"
                     :models (list "glm-5.3-flash")
                     :key-env "YEAH_ACP_ACCOUNT_GLM3_KEY")))
     (should (equal '(backend openai "yeah-glm3")
                    (yeah-gptel-providers-build spec "kk")))
     (should (eq 'openai (car yeah-gptel-providers-test--built))))))

(ert-deftest yeah-gptel-providers-build-carries-a-keyless-local-account ()
  "A local `:auth :none' account reaches the constructor with no key."
  (yeah-gptel-providers-test--with-fake-transport
   (let ((yeah-gptel-providers--kinds yeah-gptel-providers-test--fake-table)
         (spec (list :id "local" :auth :none :kind 'openai
                     :host "127.0.0.1" :endpoint "/v1/chat/completions"
                     :models (list "local-model"))))
     (should (equal '(backend openai "yeah-local")
                    (yeah-gptel-providers-build spec nil)))
     (let ((slots (nth 2 yeah-gptel-providers-test--built)))
       (should (equal "127.0.0.1" (plist-get slots :host)))
       (should (null (plist-get slots :key)))))))

(ert-deftest yeah-gptel-providers-build-refuses-an-unknown-kind ()
  "A kind the table does not name refuses, and names the kind."
  (yeah-gptel-providers-test--with-fake-transport
   (let ((yeah-gptel-providers--kinds yeah-gptel-providers-test--fake-table))
     (should-error
      (yeah-gptel-providers-build
       (list :id "x" :kind 'anthropic :host "h" :endpoint "/e"
             :models (list "m") :key-env "YEAH_ACP_ACCOUNT_X_KEY")
       "kk")
      :type 'user-error))))

(ert-deftest yeah-gptel-providers-build-refuses-without-gptel ()
  "No gptel, no backend: the refusal names the road, never a fake backend."
  (let ((saved (and (fboundp 'gptel-request)
                    (symbol-function 'gptel-request))))
    (unwind-protect
        (progn
          (when saved (fset 'gptel-request nil))
          (should-error
           (yeah-gptel-providers-build
            (list :id "x" :kind 'openai :host "h" :endpoint "/e"
                  :models (list "m") :key-env "YEAH_ACP_ACCOUNT_X_KEY")
            "kk")
           :type 'user-error))
      (when saved (fset 'gptel-request saved)))))

(ert-deftest yeah-gptel-providers-probe-answers-the-text-it-got ()
  "A probe that met an answer answers the text, and nothing else."
  (yeah-gptel-providers-test--with-gptel-present
   (cl-letf (((symbol-function 'yeah-gptel-request)
              (lambda (_prompt callback &rest _args)
                (funcall callback "ready" nil)
                'fake-fsm)))
     (should (equal "ready"
                    (yeah-gptel-providers-probe
                     'backend
                     (list :id "x" :kind 'openai) "glm-5.3-flash"))))))

(ert-deftest yeah-gptel-providers-probe-surfaces-a-refusal-as-an-error ()
  "A failed probe is the error it is: never a success."
  (yeah-gptel-providers-test--with-gptel-present
   (cl-letf (((symbol-function 'yeah-gptel-request)
              (lambda (_prompt callback &rest _args)
                (funcall callback '(error . "the key the provider refused") nil)
                'fake-fsm)))
     (let ((err (should-error
                 (yeah-gptel-providers-probe
                  'backend
                  (list :id "x" :kind 'openai) "glm-5.3-flash")
                 :type 'user-error)))
       (should (string-match-p "the key the provider refused"
                               (error-message-string err)))))))

(ert-deftest yeah-gptel-providers-probe-limit-answers-unknown-never-pass ()
  "A probe that reached its limit is an error, and the limit is named."
  (yeah-gptel-providers-test--with-gptel-present
   (cl-letf (((symbol-function 'yeah-gptel-request)
              (lambda (&rest _args) 'fake-fsm))
             ((symbol-function 'yeah-gptel--abort-request)
              (lambda (&rest _args) t)))
     (let ((yeah-gptel-providers-probe-timeout 0.2))
       (let ((err (should-error
                   (yeah-gptel-providers-probe
                    'backend
                    (list :id "x" :kind 'openai) "glm-5.3-flash")
                   :type 'user-error)))
         (should (string-match-p "limit of 0.2 s"
                                 (error-message-string err))))))))

(ert-deftest yeah-gptel-providers-probe-async-reports-both-roads ()
  "The async probe reports the answer and the refusal through its callback."
  (yeah-gptel-providers-test--with-gptel-present
   (let ((answers nil))
     (cl-letf (((symbol-function 'yeah-gptel-request)
                (lambda (_prompt callback &rest _args)
                  (funcall callback "ready" '(:yeah-model "m"))
                  'fake-fsm)))
       (yeah-gptel-providers-probe-async
        'backend (list :id "x" :kind 'openai) "glm-5.3-flash"
        (lambda (result info)
          (setq answers (list result (plist-get info :yeah-model)))))
       (should (equal '("ready" "m") answers)))
     (cl-letf (((symbol-function 'yeah-gptel-request)
                (lambda (_prompt callback &rest _args)
                  (funcall callback '(error . "refused") nil)
                  'fake-fsm)))
       (yeah-gptel-providers-probe-async
        'backend (list :id "x" :kind 'openai) "glm-5.3-flash"
        (lambda (result _info)
          (setq answers result)))
       (should (equal '(error . "refused") answers))))))

(ert-deftest yeah-gptel-providers-install-registers-the-contract ()
  "Install registers the build and the probe of this provider."
  (unwind-protect
      (progn
        (yeah-gptel-providers-test--with-gptel-present
         (yeah-gptel-providers-install)
         (should (eq (plist-get yeah-accounts--provider :build)
                     #'yeah-gptel-providers-build))
         (should (eq (plist-get yeah-accounts--provider :probe)
                     #'yeah-gptel-providers-probe)))
        ;; The gate itself refuses a world without gptel.
        (should (fboundp 'yeah-gptel--require-gptel)))
    (setq yeah-accounts--provider nil)))

(provide 'test-yeah-gptel-providers)
;;; test-yeah-gptel-providers.el ends here
