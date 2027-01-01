;;; test-yeah-gptel-stop-reason.el --- the provider cut names its reason -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The remainder of L9 (the bound of one response): the provider's own
;; finish_reason, where it is exposed, names whether the response was
;; cut.  The non-streamed openai parser of gptel records it in the
;; request info as `:stop-reason' (gptel-openai.el:190); the streamed
;; parser of gptel drops it, so yeah-gptel captures it off the stream
;; and records it as `:yeah-stop-reason'.  The callback info carries
;; the normalized reason either way, and the turn prefers it over the
;; usage inference of wave i335.

;;; Code:

(require 'ert)
(require 'yeah-gptel)

(ert-deftest yeah-gptel-stop-reason-normalizes ()
  "The stop reason is the string the provider named; JSON null, an
empty string and an absent key are no reason."
  (should (equal (yeah-gptel--stop-reason (list :stop-reason "length"))
                 "length"))
  (should (equal (yeah-gptel--stop-reason (list :stop-reason "stop"))
                 "stop"))
  (should-not (yeah-gptel--stop-reason (list :stop-reason :null)))
  (should-not (yeah-gptel--stop-reason (list :stop-reason "")))
  (should-not (yeah-gptel--stop-reason (list :stop-reason nil)))
  (should-not (yeah-gptel--stop-reason nil)))

(ert-deftest yeah-gptel-callback-carries-stop-reason ()
  "The callback info of an answer carries the finish reason the
provider named, under the Yeah key."
  (let* ((seen nil)
         (callback (lambda (_response info) (setq seen info))))
    (yeah-gptel--callback callback "text"
                          (list :stop-reason "length"
                                :tokens (list :input 10 :output 5)))
    (should (equal (plist-get seen :yeah-stop-reason) "length")))
  (let* ((seen nil)
         (callback (lambda (_response info) (setq seen info))))
    (yeah-gptel--callback callback "text"
                          (list :stop-reason :null))
    (should-not (plist-get seen :yeah-stop-reason))))

(ert-deftest yeah-gptel-callback-prefers-captured-stream-reason ()
  "A reason the stream capture recorded outranks the parser's own
key: the streamed answer names the reason the stream carried."
  (let* ((seen nil)
         (callback (lambda (_response info) (setq seen info))))
    (yeah-gptel--callback callback "text"
                          (list :stop-reason "stop"
                                :yeah-stop-reason "length"))
    (should (equal (plist-get seen :yeah-stop-reason) "length"))))

(ert-deftest yeah-gptel-stream-stop-reason-is-read ()
  "The stream capture reads the last finish_reason the data lines of
the stream carried and records it in the request info."
  (with-temp-buffer
    (insert "data: {\"choices\":[{\"delta\":{\"content\":\"hi\"}}]}\n\n"
            "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"length\"}]}\n\n"
            "data: {\"choices\":[],\"usage\":{\"total_tokens\":5}}\n\n"
            "data: [DONE]\n\n")
    (let ((info (list :callback #'ignore)))
      (yeah-gptel--note-stop-reason 'fake-backend info)
      (should (equal (plist-get info :yeah-stop-reason) "length")))))

(ert-deftest yeah-gptel-stream-stop-reason-absent-is-nil ()
  "A stream that never named a finish_reason leaves the info without
one, and the turn falls back to the usage inference."
  (with-temp-buffer
    (insert "data: {\"choices\":[{\"delta\":{\"content\":\"hi\"}}]}\n\n"
            "data: [DONE]\n\n")
    (let ((info (list :callback #'ignore)))
      (yeah-gptel--note-stop-reason 'fake-backend info)
      (should-not (plist-member info :yeah-stop-reason)))))

;;; test-yeah-gptel-stop-reason.el ends here
