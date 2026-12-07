;;; test-yeah-mcp-http-answer-shapes.el --- every answer is delivered -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The HTTP transport of MCP announces `Accept: application/json,
;; text/event-stream', so the server may answer in either shape, and a
;; server that fails answers with a status the reader must report.  The
;; live session of 2026-12-07 waited 25 minutes for an answer that had
;; arrived in a shape the reader dropped.  These tests feed the reader
;; directly and hold every shape to the same promise: the callback is
;; called, whatever the server said.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-mcp-http)

(defvar yeah-mcp-http-test--received nil
  "The messages the test callback received.")

(defun yeah-mcp-http-test--collect (object)
  "Record OBJECT as a message the test received."
  (push object yeah-mcp-http-test--received))

(defun yeah-mcp-http-test--server ()
  "Open a listening socket on a port the kernel chose."
  (make-network-process :name "yeah-mcp-http-test-server"
                        :server t :family 'ipv4
                        :host "127.0.0.1" :service 0
                        :coding 'binary))

(defun yeah-mcp-http-test--client (server)
  "Return a transport client aimed at the local SERVER."
  (let ((port (process-contact server :service)))
    (yeah-mcp-http-connect (format "http://127.0.0.1:%d/mcp" port) nil)))

(defun yeah-mcp-http-test--post (client body)
  "Post BODY through CLIENT and record what comes back."
  (setq yeah-mcp-http-test--received nil)
  (yeah-mcp-http-post client
                      body
                      nil
                      #'yeah-mcp-http-test--collect
                      "req-1"))

(defun yeah-mcp-http-test--wait ()
  "Pump the event loop until one message arrived or two seconds pass."
  (let ((deadline (+ (float-time) 2)))
    (while (and (null yeah-mcp-http-test--received) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    yeah-mcp-http-test--received))

(ert-deftest yeah-mcp-http-plain-json-answer-is-delivered ()
  "An answer of `application/json' is one JSON-RPC message: it reaches
the callback, whole."
  (let* ((server (yeah-mcp-http-test--server))
         (client (yeah-mcp-http-test--client server))
        (json "{\"jsonrpc\":\"2.0\",\"id\":\"req-1\",\"result\":{\"ok\":true}}"))
    (unwind-protect
        (progn
          (yeah-mcp-http-test--post client json)
          (yeah-mcp-http--filter
           client
           (format "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n%s"
                   (string-bytes json) json))
          (let ((message (car (yeah-mcp-http-test--wait))))
            (should message)
            (should (equal "req-1" (plist-get message :id)))
            (should (eq t (plist-get (plist-get message :result) :ok)))))
      (yeah-mcp-http-close client))))

(ert-deftest yeah-mcp-http-bad-status-is-an-error-not-silence ()
  "A status that is not a success ends the request with the error of
the status."
  (let* ((server (yeah-mcp-http-test--server))
         (client (yeah-mcp-http-test--client server)))
    (unwind-protect
        (progn
          (yeah-mcp-http-test--post client "{}")
          (yeah-mcp-http--filter
           client
           "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\n\r\n")
          (let ((message (car (yeah-mcp-http-test--wait))))
            (should message)
            (should (plist-get message :error))
            (should (string-match-p "500"
                                    (plist-get (plist-get message :error)
                                               :message)))))
      (yeah-mcp-http-close client))))

(ert-deftest yeah-mcp-http-socket-death-before-the-head-is-an-error ()
  "A socket that dies before the server said anything ends the request
with an error instead of waiting forever."
  (let* ((server (yeah-mcp-http-test--server))
         (client (yeah-mcp-http-test--client server)))
    (unwind-protect
        (progn
          (yeah-mcp-http-test--post client "{}")
          (yeah-mcp-http--eof client "connection closed")
          (let ((message (car (yeah-mcp-http-test--wait))))
            (should message)
            (should (equal "req-1" (plist-get message :id)))
            (should (plist-get message :error))))
      (yeah-mcp-http-close client))))

(ert-deftest yeah-mcp-http-silence-ends-at-the-timeout ()
  "A server that never answers holds the request only for
`yeah-mcp-http-timeout' seconds, and the end is an error that names
the bound."
  (let* ((server (yeah-mcp-http-test--server))
         (client (yeah-mcp-http-test--client server))
        (yeah-mcp-http-timeout 0.2))
    (unwind-protect
        (progn
          (yeah-mcp-http-test--post client "{}")
          (let ((message (car (yeah-mcp-http-test--wait))))
            (should message)
            (should (plist-get message :error))
            (should (string-match-p "did not answer"
                                    (plist-get (plist-get message :error)
                                               :message)))))
      (yeah-mcp-http-close client))))

(provide 'test-yeah-mcp-http-answer-shapes)
;;; test-yeah-mcp-http-answer-shapes.el ends here
