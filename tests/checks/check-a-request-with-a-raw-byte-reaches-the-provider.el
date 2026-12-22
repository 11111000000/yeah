;;; check-a-request-with-a-raw-byte-reaches-the-provider.el --- the request road answers the wall of the wire -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live user day of 2026-12-22 (the stand of the phone): one
;; question to glm-5.3-flash, the turn answered the model, and the
;; continuation request died on `json-value-p' -- a raw byte rode the
;; prompt into `json-serialize' of gptel and the whole run ended on a
;; signal.  The journal and the wire already sanitize this class with
;; `yeah-text-valid' (the live session of 2026-12-10 taught both); the
;; request road now walks the same wall: the prompt and the system the
;; kernel hands gptel are valid UTF-8, whatever the stream put into
;; the transcript.

;; The provider here is a FAKE: `gptel-request' is letf'd to capture
;; its arguments, the raw byte is planted by the check itself, and the
;; wall is proven by `json-serialize' -- the same predicate that ended
;; the live run.  No network is touched.

;; Control: the seds that take the wall out
;;   sed -i 's|(gptel-request (yeah-text-valid prompt)|\1(gptel-request prompt|' lib/yeah-gptel.el
;;   sed -i 's|(yeah-text-valid system)|system|' lib/yeah-gptel.el
;; turn this check red by its own assertion: the captured prompt still
;; holds the raw byte and `json-serialize' answers the signal of the
;; live run.

;; Exit codes: 0 -- the request road carries valid UTF-8; 1 -- it does
;; not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-gptel)

(let* ((seen-prompt nil)
       (seen-system nil)
       (failures nil)
       (raw-prompt "Ответь: ")
       (raw-prompt (concat raw-prompt (unibyte-string 128 194)))
       (raw-system "The person reads the text")
       (raw-system (concat raw-system (unibyte-string 128)))
       (clean-prompt "Ответь одним словом.")
       (fsm-sentinel 'fake-fsm))
  (cl-letf (((symbol-function 'gptel-request)
             (lambda (prompt &rest keys)
               (setq seen-prompt prompt)
               (setq seen-system (plist-get keys :system))
               fsm-sentinel))
            ((symbol-function 'yeah-gptel-check-contract)
             (lambda () t))
            ((symbol-function 'yeah-gptel--install-reasoning-advice)
             (lambda () nil))
            ((symbol-function 'yeah-gptel--install-dead-buffer-advice)
             (lambda () nil)))
    ;; 1. A prompt and a system with raw bytes reach the provider as
    ;;    text `json-serialize' accepts -- the predicate that ended
    ;;    the live run.
    (yeah-gptel-request raw-prompt (lambda (&rest _) nil)
                        :system raw-system :tools nil)
    (condition-case err
        (progn (json-serialize seen-prompt)
               (json-serialize (or seen-system "")))
      (error
       (push (format "the request road carried a raw byte to json-serialize: %S"
                     (cdr err))
             failures)))
    (when (string-search (unibyte-string 128) seen-prompt)
      (push "the captured prompt still holds a raw byte" failures))
    (when (and seen-system (string-search (unibyte-string 128) seen-system))
      (push "the captured system still holds a raw byte" failures))
    ;; 2. A clean prompt passes whole: the wall changes nothing an
    ;;    honest road carries.
    (yeah-gptel-request clean-prompt (lambda (&rest _) nil)
                        :system nil :tools nil)
    (unless (string= seen-prompt clean-prompt)
      (push "the wall rewrote a clean prompt" failures)))
  (dolist (failure failures)
    (message "raw-byte-request: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-request-with-a-raw-byte-reaches-the-provider.el ends here
