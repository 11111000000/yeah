;;; check-a-wire-update-never-kills-its-run.el --- a wire update never kills its run -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-10 (session-2-4ac805, turn 3) ended a
;; whole run on a `json-value-p': the read tool returned the raw bytes
;; of a screenshot, the journal wrote the result as a stand-in, and the
;; ACP update that carried the same bytes to the client was serialized
;; without the layer the journal already has.  The run must not die on
;; what the journal survived.
;;
;; Since wave i66 an update is made text before it is made JSON: every
;; string of the update that holds a raw byte becomes valid UTF-8, and
;; the client receives text.  A clean update carries its text as it was.
;;
;; Exit codes: 0 -- the wire writes what it can carry; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-acp)

(defun yeah-check--write-binary (path)
  "Write a small binary file at PATH and return PATH."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (insert "bytes before the raw byte")
    (insert (unibyte-string 255))
    (insert "bytes after the raw byte")
    (write-region (point-min) (point-max) path nil 'silent))
  path)

(let ((failures nil))
  ;; An update that holds raw bytes is sent as text, and nothing dies.
  (let* ((root (make-temp-file "yeah-wire-raw" t))
         (binary (yeah-check--write-binary
                  (expand-file-name "result.bin" root)))
         (raw (with-temp-buffer
                (let ((coding-system-for-read 'utf-8-unix))
                  (insert-file-contents binary))
                (buffer-string)))
         (update (yeah-acp--tool-call
                  "call-1" "read" "read" 'completed nil raw))
         (line nil))
    (condition-case err
        (setq line (yeah-acp--send-update "session-1" update
                                          (lambda (text) text)))
      (error
       (push (format "the update with raw bytes killed the send: %S"
                     (error-message-string err))
             failures)))
    (unless (and (stringp line) (> (length line) 0))
      (push "the update with raw bytes produced no line" failures))
    (when (stringp line)
      (condition-case err
          (json-parse-string line :object-type 'alist)
        (error
         (push (format "the line the wire wrote is not JSON: %S"
                       (error-message-string err))
               failures)))
      (unless (string-match-p "\uFFFD" (decode-coding-string line 'utf-8))
        (push "the raw bytes did not become text on the wire" failures)))
    (ignore-errors (delete-directory root t)))
  ;; A clean update carries its text as it was.
  (let* ((text "the answer of the model, unchanged")
         (update (yeah-acp--content-chunk "agent_message_chunk" text))
         (line nil))
    (condition-case err
        (setq line (yeah-acp--send-update "session-1" update
                                          (lambda (string) string)))
      (error
       (push (format "the clean update killed the send: %S"
                     (error-message-string err))
             failures)))
    (unless (and (stringp line) (string-match-p (regexp-quote text) line))
      (push "the clean update did not carry its text as it was" failures)))
  (dolist (failure failures)
    (message "wire-update: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-wire-update-never-kills-its-run.el ends here.
