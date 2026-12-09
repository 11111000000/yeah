;;; yeah-fetch.el --- a bounded fetch of one http or https URL -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The vocabulary of the tools named the kind `fetch' (lib/yeah-codes.el)
;; and the registry held no tool of it: a model that read a URL named it
;; to `read', `read' answered "File does not exist" for a mangled path,
;; and the live run of 2026-12-08 died before it reached any tool at all.
;; The fetch tool is the one road to a web page that the registry owns:
;; one http or https URL, one bounded transport, the body as text.
;;
;; The transport is the job machinery of `yeah-process' -- the same
;; make-process, the same bounds, the same cancellation -- and nothing
;; spins: the handler starts curl, waits inside the call, and a fetch
;; that outlives its bound answers an error that names the bound.  The
;; URL is the only freedom the tool grants: the scheme is http or https,
;; and curl is told to stay inside those schemes across the redirects.

;;; Code:

(require 'cl-lib)
(require 'yeah-result)
(require 'yeah-process)

(defconst yeah-fetch--default-timeout 60
  "Seconds one fetch waits for the transport by default.")

(defconst yeah-fetch--max-timeout 120
  "The longest wait one fetch accepts, in seconds.")

(defconst yeah-fetch--max-filesize 1048576
  "Largest body curl downloads, in bytes: a page is read, not mirrored.")

(defconst yeah-fetch--output-limit 32768
  "Most text one fetch hands to the model, in characters.")

(defun yeah-fetch--command (url timeout)
  "Return the curl command that fetches URL within TIMEOUT seconds.
The scheme stays http or https across the redirects, the body is capped
by `yeah-fetch--max-filesize', and the write-out line at the end names
the HTTP status and the downloaded size -- the metadata of a fetch that
the body alone does not carry."
  (concat
   "curl -sS --location --proto =http,https --max-redirs 5 --compressed"
   (format " --max-filesize %d --max-time %d" yeah-fetch--max-filesize timeout)
   " -w '\\n[yeah-fetch http=%{http_code} bytes=%{size_download}]'"
   " " (shell-quote-argument url)))

(defun yeah-fetch--split-marker (text)
  "Split the fetch output TEXT into its body and the transport marker.
Return (BODY HTTP BYTES); the marker is the last one, because stderr of
the transport travels beside the body and may follow it."
  (let ((found nil)
        (start 0))
    (while (string-match "\\[yeah-fetch http=\\([0-9]+\\) bytes=\\([0-9]+\\)]"
                         text start)
      (setq found (list (match-beginning 0)
                        (match-string 1 text)
                        (match-string 2 text))
            start (match-end 0)))
    (when found
      (let* ((body (let ((raw (substring text 0 (nth 0 found))))
                     (if (string-suffix-p "\n" raw)
                         (substring raw 0 (1- (length raw)))
                       raw))))
        (list body (nth 1 found) (nth 2 found))))))

(defun yeah-fetch--present (url result)
  "Return the fetch result for URL from the job RESULT.
A transport that failed names its failure; a transport that answered
carries the body with the HTTP status in its metadata -- a 404 with a
body is an answered fetch, and the model reads what the server sent."
  (let ((metadata (plist-get result :metadata))
        (status (plist-get result :ok)))
    (cond
     ((not status)
      (yeah-result-error (plist-get result :error)
                         (list :url url)))
     ((plist-get metadata :timeout)
      (yeah-result-error
       (format "yeah-fetch: the transport did not answer within %s seconds"
               (plist-get metadata :timeout-seconds))
       (list :url url)))
     ((not (equal (plist-get metadata :status) "exited"))
      (yeah-result-error
       (format "yeah-fetch: the transport ended in the state %S"
               (plist-get metadata :status))
       (list :url url)))
     ((not (equal (plist-get metadata :exit) 0))
      (yeah-result-error
       (format "yeah-fetch: curl ended with the code %s: %s"
               (plist-get metadata :exit)
               (string-trim (or (plist-get result :content) "")))
       (list :url url)))
     (t
      (let* ((split (yeah-fetch--split-marker
                     (or (plist-get result :content) "")))
             (body (if split (nth 0 split) (plist-get result :content)))
             (http (and split (string-to-number (nth 1 split))))
             (bytes (and split (string-to-number (nth 2 split)))))
        (if (and split (zerop (length body)) (zerop http))
            ;; A marker of zeros is a transport that never answered:
            ;; curl writes %{http_code} as 000 when no response arrived.
            (yeah-result-error
             "Yeah-fetch: no response arrived"
             (list :url url))
          (yeah-result-ok
           (or body "")
           (list :url url
                 :http http
                 :bytes bytes
                 :exit (plist-get metadata :exit)
                 :duration (plist-get metadata :duration))
           (plist-get result :truncated))))))))

(defun yeah-fetch--fetch (args done)
  "Fetch the URL in ARGS and eventually call DONE exactly once.
ARGS is (URL) or (URL TIMEOUT).  The transport is one bash job of curl:
the call waits inside the bound, and a fetch that reaches the bound is
an error that names the bound -- a fetch is a read, not a job to poll."
  (yeah-process--list-length args "fetch" 1 2)
  (let ((url (nth 0 args))
        (timeout (or (nth 1 args) yeah-fetch--default-timeout)))
    (unless (and (stringp url) (> (length url) 0))
      (signal 'user-error (list "yeah-fetch: url must be a nonempty string")))
    (unless (string-match-p "\\`https?://" url)
      (signal 'user-error
              (list (format "yeah-fetch: only http and https URLs are fetched, got %S"
                            url))))
    (unless (and (integerp timeout) (> timeout 0))
      (signal 'user-error
              (list "yeah-fetch: timeout must be a positive integer")))
    (when (> timeout yeah-fetch--max-timeout)
      (signal 'user-error
              (list (format "yeah-fetch: the timeout must not be longer than %d seconds"
                            yeah-fetch--max-timeout))))
    (unless (functionp done)
      (signal 'user-error (list "yeah-fetch: done must be a function")))
    (condition-case err
        (yeah-process-bash
         (list (yeah-fetch--command url timeout) timeout)
         (lambda (result)
           (funcall done (yeah-fetch--present url result))))
      (user-error
       (funcall done
                (yeah-result-error
                 (format "yeah-fetch: %s" (error-message-string err))
                 (list :url url)))))))

(defun yeah-fetch-tools ()
  "Return the fetch tool specification for Yeah's tool registry."
  (list
   (list :name "fetch"
         :description
         (format
          "Fetch one http or https URL and return its body as text; HTML stays HTML. The transport is bounded: the fetch waits at most %d seconds, downloads at most %d bytes, and follows at most 5 redirects without leaving http and https. A transport failure (DNS, TLS, timeout, size) is an error that names it; an HTTP status is data: the metadata carries it, and the model reads what the server sent. For a search over the web, call fetch on the search engine of the question."
          yeah-fetch--max-timeout yeah-fetch--max-filesize)
         :input (list (list :name "url" :type 'string)
                      (list :name "timeout" :type 'integer :duration t :optional t))
         :kind "fetch"
         :risk "read"
         :resource "network"
         :output-limit yeah-fetch--output-limit
         :timeout yeah-fetch--max-timeout
         :async t
         :handler #'yeah-fetch--fetch)))

(provide 'yeah-fetch)
;;; yeah-fetch.el ends here
