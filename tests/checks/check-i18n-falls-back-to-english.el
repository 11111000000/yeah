;;; check-i18n-falls-back-to-english.el --- the catalog never answers an error -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Wave i298: the i18n mechanism answers the English source text for
;; every key the catalog of the person's language does not carry, in
;; every language, with or without format arguments.  A partial
;; catalog is a valid intermediate state of the migration; the
;; fallback is what makes it safe.  The English setting reads no
;; catalog at all, and a language without a data file answers English
;; without an error.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(t key)/(t "")/' lib/yeah-i18n.el
;;
;; Exit codes: 0 -- the fallback holds; 1 -- a missing key answers nil
;; or a wrong text.

;;; Code:

(require 'yeah-i18n)
(require 'yeah-i18n-ru)

(let ((failures nil))
  ;; The check runs in its own Emacs: a test catalog merged into ru
  ;; pollutes nothing a later run reads.
  (yeah-i18n-register 'ru
                      '(("Hello" . "Привет")
                        ("You have %d new messages" . "У вас %d новых сообщений")))
  ;; A subject that signals is a named failure, never a raw crash:
  ;; the verdict must read as an assertion, not as a backtrace.
  (condition-case err
      (let ((yeah-language 'ru))
        (unless (equal (yeah-tr "Hello") "Привет")
          (push "a registered ru key does not answer its translation" failures))
        (unless (equal (yeah-tr "No such key") "No such key")
          (push "a missing ru key does not fall back to the English text" failures))
        (unless (equal (yeah-tr "You have %d new messages" 5)
                       "У вас 5 новых сообщений")
          (push "the format arguments do not reach the translated text" failures))
        (unless (equal (yeah-tr "Missing %s" "x") "Missing x")
          (push "the format arguments do not reach the fallback text" failures)))
    (error (push (format "yeah-tr signaled: %s" (error-message-string err))
                 failures)))
  (let ((yeah-language 'en))
    (unless (equal (yeah-tr "Hello") "Hello")
      (push "the English setting reads a catalog instead of the key" failures)))
  (let ((yeah-language 'de))
    (unless (equal (yeah-tr "Hello") "Hello")
      (push "a language without a data file does not answer English" failures))
    (unless (null (yeah-i18n--catalog 'de))
      (push "a language without a data file invents a catalog" failures)))
  (unless (functionp (cdr (assq 'ru yeah-i18n--plural-rules)))
    (push "the ru data file did not register its plural rule" failures))
  (dolist (failure failures)
    (message "i18n-fallback: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-i18n-falls-back-to-english.el ends here
