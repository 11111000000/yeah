;;; test-yeah-fetch.el --- the one road to a web page the registry owns -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The kind `fetch' was a word in the vocabulary and nothing else: a
;; model that read a URL named it to `read' and read the lie of a path.
;; These tests hold the fetch tool to its word: the scheme is http or
;; https, the transport is bounded and honest, an answered server is
;; data, and a transport failure is an error that names itself.  The
;; end-to-end test fetches from a server this Emacs serves on the
;; loopback -- no network of the world is asked.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-fetch)
(require 'yeah-tools)

(defun yeah-fetch-test--call (name args &optional done)
  "Call the async handler of the tool NAME with ARGS.
An async handler takes the argument list and the continuation: the
continuation here refuses by default, because every test that reaches
a settled answer passes its own and drives the event loop itself."
  (let ((spec (cl-find name (yeah-fetch-tools)
                       :key (lambda (candidate) (plist-get candidate :name))
                       :test #'string=)))
    (should spec)
    (funcall (plist-get spec :handler) args
             (or done
                 (lambda (_result)
                   (error "yeah-fetch-test: the continuation fired"))))))

(defmacro yeah-fetch-test--pump (predicate &optional seconds)
  "Run the event loop until PREDICATE is true or SECONDS pass."
  `(let ((deadline (+ (float-time) (or ,seconds 30))))
     (while (and (not ,predicate) (< (float-time) deadline))
       (accept-process-output nil 0.02))
     ,predicate))

(ert-deftest yeah-fetch-tools-register-with-registry ()
  "The fetch specification is accepted by the existing registry."
  (yeah-tools-reset-for-test)
  (unwind-protect
      (progn
        (yeah-tools-unregister "fetch")
        (dolist (spec (yeah-fetch-tools))
          (should (eq spec (yeah-tools-register spec)))))
    (yeah-tools-reset-for-test)))

(ert-deftest yeah-fetch-refuses-what-is-not-an-http-url ()
  "The scheme is http or https: nothing else is fetched."
  (dolist (args '(("ftp://example.com/pub")
                  ("file:///etc/passwd")
                  ("")
                  ("example.com")
                  (42)
                  ("https://example.com" 0)
                  ("https://example.com" 1 -3)
                  ("https://example.com" nil nil 999)))
    (should-error (yeah-fetch-test--call "fetch" args)
                  :type 'user-error))
  (should-error (yeah-fetch-test--call
                 "fetch" (list "https://example.com" nil nil 999))
                :type 'user-error))

(ert-deftest yeah-fetch-splits-the-transport-marker ()
  "The body is the body, the metadata is the metadata."
  (let ((result (yeah-fetch--present
                 "https://example.com/"
                 (yeah-result-ok
                  "hello body\n[yeah-fetch http=200 bytes=10]"
                  (list :status "exited" :exit 0 :duration 42)))))
    (should (plist-get result :ok))
    (should (equal (plist-get result :content) "hello body"))
    (should (equal (plist-get (plist-get result :metadata) :http) 200))
    (should (equal (plist-get (plist-get result :metadata) :bytes) 10))
    (should (equal (plist-get (plist-get result :metadata) :url)
                   "https://example.com/"))))

(ert-deftest yeah-fetch-names-a-transport-failure ()
  "A transport that did not answer is an error that says so."
  (let ((result (yeah-fetch--present
                 "https://no-such-host.invalid/"
                 (yeah-result-error "curl ended with the code 6: DNS"))))
    (should-not (plist-get result :ok))
    (should (string-prefix-p "curl ended" (plist-get result :error))))
  (let ((result (yeah-fetch--present
                 "https://example.com/"
                 (yeah-result-ok
                  "[yeah-fetch http=000 bytes=0]"
                  (list :status "exited" :exit 0 :duration 42)))))
    (should-not (plist-get result :ok))
    (should (string-prefix-p "Yeah-fetch: no response arrived"
                             (plist-get result :error))))
  (let ((result (yeah-fetch--present
                 "https://example.com/"
                 (yeah-result-ok "partial"
                                 (list :status "timeout" :exit nil
                                       :timeout t :timeout-seconds 60)))))
    (should-not (plist-get result :ok))
    (should (string-prefix-p "yeah-fetch: the transport did not answer"
                             (plist-get result :error)))))

(ert-deftest yeah-fetch-carries-an-http-status-as-data ()
  "A 404 with a body is an answered fetch, not a false success."
  (let ((result (yeah-fetch--present
                 "https://example.com/missing"
                 (yeah-result-ok
                  "<html>not found</html>\n[yeah-fetch http=404 bytes=22]"
                  (list :status "exited" :exit 0 :duration 9)))))
    (should (plist-get result :ok))
    (should (equal (plist-get (plist-get result :metadata) :http) 404))
    (should (equal (plist-get result :content) "<html>not found</html>"))))

(ert-deftest yeah-fetch-slices-the-body-by-offset-and-limit ()
  "OFFSET and LIMIT cut the body the way `read' cuts a file."
  (let ((result (yeah-fetch--present
                 "https://example.com/"
                 (yeah-result-ok
                  "hello body\n[yeah-fetch http=200 bytes=10]"
                  (list :status "exited" :exit 0 :duration 42))
                 (list 7 4))))
    (should (plist-get result :ok))
    (should (equal (plist-get result :content) "body"))
    (should (equal (plist-get (plist-get result :metadata) :offset) 7))
    (should (equal (plist-get (plist-get result :metadata) :limit) 4))
    (should (equal (plist-get (plist-get result :metadata) :body-chars) 10)))
  ;; An offset past the body is refused with the size of the body.
  (let ((result (yeah-fetch--present
                 "https://example.com/"
                 (yeah-result-ok
                  "short\n[yeah-fetch http=200 bytes=5]"
                  (list :status "exited" :exit 0 :duration 42))
                 (list 100 5))))
    (should-not (plist-get result :ok))
    (should (string-prefix-p "Yeah-fetch: offset 100 exceeds"
                             (plist-get result :error))))
  ;; The metadata carries the length of the whole body: the model that
  ;; wants the middle learns the size before it slices.
  (let ((result (yeah-fetch--present
                 "https://example.com/"
                 (yeah-result-ok
                  "hello body\n[yeah-fetch http=200 bytes=10]"
                  (list :status "exited" :exit 0 :duration 42)))))
    (should (plist-get result :ok))
    (should (equal (plist-get (plist-get result :metadata) :body-chars) 10))))

(ert-deftest yeah-fetch-answers-with-the-body-of-a-loopback-server ()
  "End to end: one local server, one curl, one bounded body."
  (skip-unless (executable-find "curl"))
  (let* ((server nil)
         (port 0)
         (result nil)
         (answer "<html>yeah fetch test</html>\n")
         (done nil))
    (unwind-protect
        (progn
          (setq server
                (make-network-process
                 :name "yeah-fetch-test-http"
                 :server t
                 :family 'ipv4
                 :service t
                 :noquery t
                 :filter
                 (lambda (connection _chunk)
                   (process-send-string
                    connection
                    (format "HTTP/1.0 200 OK\r\nContent-Type: text/html\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s"
                            (length answer) answer))
                   (delete-process connection))))
          (setq port (process-contact server :service))
          (yeah-fetch-test--call
           "fetch" (list (format "http://127.0.0.1:%d/page" port))
           (lambda (answer-result)
             (setq result answer-result done t)))
          (should (yeah-fetch-test--pump done 30))
          (should (plist-get result :ok))
          (should (string-prefix-p "<html>yeah fetch test</html>"
                                   (plist-get result :content)))
          (should (equal (plist-get (plist-get result :metadata) :http) 200)))
      (when (process-live-p server)
        (delete-process server)))))

(ert-deftest yeah-fetch-answers-with-a-slice-of-a-loopback-server ()
  "End to end with an offset: the middle of a body is one call away."
  (skip-unless (executable-find "curl"))
  (let* ((server nil)
         (port 0)
         (result nil)
         (answer "abcdefghij")
         (done nil))
    (unwind-protect
        (progn
          (setq server
                (make-network-process
                 :name "yeah-fetch-test-http"
                 :server t
                 :family 'ipv4
                 :service t
                 :noquery t
                 :filter
                 (lambda (connection _chunk)
                   (process-send-string
                    connection
                    (format "HTTP/1.0 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s"
                            (length answer) answer))
                   (delete-process connection))))
          (setq port (process-contact server :service))
          (yeah-fetch-test--call
           "fetch" (list (format "http://127.0.0.1:%d/page" port) 4 3)
           (lambda (answer-result)
             (setq result answer-result done t)))
          (should (yeah-fetch-test--pump done 30))
          (should (plist-get result :ok))
          (should (equal (plist-get result :content) "def"))
          (should (equal (plist-get (plist-get result :metadata) :body-chars) 10)))
      (when (process-live-p server)
        (delete-process server)))))

(ert-deftest yeah-fetch-names-the-bound-when-the-server-never-answers ()
  "A silent host is a bound, and the bound is honest: error, not pass."
  (skip-unless (executable-find "curl"))
  (let* ((result nil)
         (done nil))
    (yeah-fetch-test--call
     "fetch" (list "http://192.0.2.1/nothing" nil nil 2)
     (lambda (answer-result)
       (setq result answer-result done t)))
    (should (yeah-fetch-test--pump done 60))
    (should-not (plist-get result :ok))
    (should (string-prefix-p "yeah-fetch" (plist-get result :error)))))

(provide 'test-yeah-fetch)
;;; test-yeah-fetch.el ends here
