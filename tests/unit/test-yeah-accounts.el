;;; test-yeah-accounts.el --- the neutral accounts layer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The accounts layer is neutral: it never requires gptel or any other
;; transport, a provider registers itself, and an account without a key
;; is skipped.  The transitions here are pure: the env-name rule, the
;; keys parser, the key resolution, the build with a fake provider, the
;; serializer and the writer, and the probe contract.

;;; Code:

(require 'ert)
(require 'yeah-accounts)

(defconst yeah-test--fake-provider
  (list :build (lambda (spec key) (list 'fake (plist-get spec :id) key))
        :probe (lambda (_backend _spec model) (list 'probed model)))
  "The fake provider: backends are plain lists, probes answer.")

(defmacro yeah-test--with-fake-provider (&rest body)
  "Run BODY with the fake provider registered, then unregister."
  `(unwind-protect
       (progn
         (yeah-accounts-register-provider
          (plist-get yeah-test--fake-provider :build)
          (plist-get yeah-test--fake-provider :probe))
         ,@body)
     (setq yeah-accounts--provider nil)))

(ert-deftest yeah-accounts-key-env-name-follows-the-launch-rule ()
  "The env name matches the rule the plugin launch already speaks."
  (should (equal "YEAH_ACP_ACCOUNT_ZAI_2_KEY"
                 (yeah-accounts-key-env-name "zai_2")))
  (should (equal "YEAH_ACP_ACCOUNT_ZAI_KEY"
                 (yeah-accounts-key-env-name "zai")))
  (should (equal "YEAH_ACP_ACCOUNT_MY_ID_2_KEY"
                 (yeah-accounts-key-env-name "my id.2"))))

(ert-deftest yeah-accounts-read-keys-parses-the-shapes-people-write ()
  "export, quotes, comments and blanks are the shapes a keys file carries."
  (let* ((dir (make-temp-file "yeah-accounts-keys" t))
         (file (expand-file-name "keys.env" dir)))
    (with-temp-buffer
      (insert "# a comment\n"
              "\n"
              "export YEAH_ACP_ACCOUNT_ZAI_2_KEY=quoted\n"
              "YEAH_A=plain\n"
              "export YEAH_B=\"in quotes\"\n"
              "YEAH_C='single'\n"
              "YEAH_EMPTY=\n")
      (write-region (point-min) (point-max) file nil 'silent))
    (let ((keys (yeah-accounts-read-keys file)))
      (should (equal "quoted" (alist-get "YEAH_ACP_ACCOUNT_ZAI_2_KEY" keys nil nil #'equal)))
      (should (equal "plain" (alist-get "YEAH_A" keys nil nil #'equal)))
      (should (equal "in quotes" (alist-get "YEAH_B" keys nil nil #'equal)))
      (should (equal "single" (alist-get "YEAH_C" keys nil nil #'equal)))
      (should (equal "" (alist-get "YEAH_EMPTY" keys nil nil #'equal))))
    (delete-directory dir t)))

(ert-deftest yeah-accounts-read-keys-answers-nil-for-a-gone-file ()
  "A keys file that does not exist holds no entries, and is not an error."
  (should (null (yeah-accounts-read-keys "/no/such/keys.env"))))

(ert-deftest yeah-accounts-key-of-prefers-the-process-environment ()
  "The env wins, the file follows, an empty value means no key."
  (let ((spec (list :key-env "YEAH_TEST_KEY_OF_PREFERS")))
    (should (equal "from-file"
                   (yeah-accounts-key-of
                    spec (list (cons "YEAH_TEST_KEY_OF_PREFERS" "from-file")))))
    (let ((process-environment
           (cons "YEAH_TEST_KEY_OF_PREFERS=from-env" process-environment)))
      (should (equal "from-env"
                     (yeah-accounts-key-of
                      spec (list (cons "YEAH_TEST_KEY_OF_PREFERS" "from-file"))))))
    (let ((process-environment
           (cons "YEAH_TEST_KEY_OF_PREFERS=" process-environment)))
      (should (equal "from-file"
                     (yeah-accounts-key-of
                      spec (list (cons "YEAH_TEST_KEY_OF_PREFERS" "from-file"))))))
    (let ((process-environment
           (cons "YEAH_TEST_KEY_OF_PREFERS=" process-environment)))
      (should (null (yeah-accounts-key-of spec nil))))))

(ert-deftest yeah-accounts-build-skips-an-account-without-a-key ()
  "A keyless account produces no routes; the keyed one produces them all."
  (yeah-test--with-fake-provider
   (let* ((keyed (list :id "zai_2" :kind 'openai-responses
                       :host "api.z.ai" :endpoint "/api/v1/responses"
                       :models (list "glm-5.3-flash" "glm-5.3")
                       :key-env "YEAH_TEST_KEY_OF_KEYED"))
          (keyless (list :id "hollow" :kind 'openai :host "h" :endpoint "/e"
                         :models (list "m") :key-env "YEAH_TEST_KEY_OF_HOLLOW"))
          (routes (yeah-accounts-build
                   (list keyed keyless)
                   (list (cons "YEAH_TEST_KEY_OF_KEYED" "kk")))))
     (should (= 2 (length routes)))
     (should (equal "zai_2/glm-5.3-flash"
                    (plist-get (car routes) :name)))
     (should (equal 'glm-5.3-flash (plist-get (car routes) :model)))
     (should (equal (list 'fake "zai_2" "kk")
                    (plist-get (car routes) :backend)))
     (should (null (cl-find-if
                    (lambda (route)
                      (string-prefix-p "hollow/" (plist-get route :name)))
                    routes))))))

(ert-deftest yeah-accounts-build-serves-explicit-local-without-a-key ()
  "`:auth :none' builds without a secret; another :auth refuses by name."
  (yeah-test--with-fake-provider
   (let* ((local (list :id "local" :auth :none :kind 'openai
                       :host "127.0.0.1" :endpoint "/v1/chat/completions"
                       :models (list "m-local")))
          (routes (yeah-accounts-build (list local) nil)))
     (should (= 1 (length routes)))
     (should (equal "local/m-local" (plist-get (car routes) :name)))
     (should (equal (list 'fake "local" nil)
                    (plist-get (car routes) :backend))))
   (should-error
    (yeah-accounts-build
     (list (list :id "bad" :auth :sometimes :kind 'openai
                 :host "h" :endpoint "/e" :models (list "m")))
     nil)
    :type 'user-error)))

(ert-deftest yeah-accounts-build-refuses-without-a-provider ()
  "No provider registered: the build refuses, it does not pretend."
  (should-error (yeah-accounts-build nil nil) :type 'user-error))

(ert-deftest yeah-accounts-file-text-carries-no-secret-and-no-gptel ()
  "The generated file names the keys file, never a key, never gptel."
  (let* ((specs (list (list :id "zai_2" :kind 'openai-responses
                            :host "api.z.ai" :endpoint "/api/v1/responses"
                            :models (list "glm-5.3-flash")
                            :key-env "YEAH_ACP_ACCOUNT_ZAI_2_KEY")))
         (text (yeah-accounts--file-text specs "/tmp/yeah-keys.env")))
    (should (string-prefix-p ";;; accounts.el" text))
    (should (string-match-p "yeah-accounts-install \"/tmp/yeah-keys.env\"" text))
    (should (string-match-p ":id \"zai_2\"" text))
    (should (string-match-p "YEAH_ACP_ACCOUNT_ZAI_2_KEY" text))
    (should-not (string-match-p "gptel" text))
    (should-not (string-match-p "the-secret" text))))

(ert-deftest yeah-accounts-write-lands-0600-keys-and-loadable-code ()
  "The writer creates the directory, the files, and the mode of the keys."
  (yeah-test--with-fake-provider
   (let* ((parent (make-temp-file "yeah-accounts-write" t))
          (dir (expand-file-name "sub" parent))
          (specs (list (list :id "a" :kind 'openai :host "h" :endpoint "/e"
                             :models (list "m") :key-env "YEAH_ACP_ACCOUNT_A_KEY")))
          (files (yeah-accounts-write
                  specs (list (cons "YEAH_ACP_ACCOUNT_A_KEY" "the-secret")) dir))
          (accounts (car files))
          (keys (cadr files)))
     (should (file-exists-p accounts))
     (should (file-exists-p keys))
     (should (= #o600 (file-modes keys)))
     (let ((text (with-temp-buffer
                   (insert-file-contents accounts)
                   (buffer-string))))
       (should-not (string-match-p "the-secret" text)))
     ;; The generated file loads and installs the routes.
     (let ((yeah-model-backends nil))
       (load accounts nil t)
       (should (= 1 (length yeah-model-backends)))
       (should (equal "a/m" (plist-get (car yeah-model-backends) :name))))
     (delete-directory parent t))))

(ert-deftest yeah-accounts-probe-needs-a-provider-and-answers-honestly ()
  "No provider: the probe refuses.  A provider: the probe answers."
  (let* ((spec (list :id "a" :kind 'openai)))
    (should-error (yeah-accounts-probe nil spec "m") :type 'user-error)
    (yeah-test--with-fake-provider
     (should (equal '(probed "m")
                    (yeah-accounts-probe (list 'fake) spec "m"))))))

(provide 'test-yeah-accounts)
;;; test-yeah-accounts.el ends here
