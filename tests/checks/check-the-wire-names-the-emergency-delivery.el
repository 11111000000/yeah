;;; check-the-wire-names-the-emergency-delivery.el --- the road is named -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-19 (session-10-65c5a) delivered answers
;; the model never wrote as messages, and the person read them as
;; ordinary text -- the road the words travelled was invisible on the
;; wire, and the person had to ask again.  Wave i190 names the road:
;; an assistant-message the kernel delivered from thinking or from the
;; summary rides beside a `yeah/delivery' notification, and the
;; notification travels only to the client that asked for it in the
;; `_meta' of its capabilities -- a client that does not know the
;; method refuses the whole update.
;;
;; The check plays the wire: a client that asked sees one notification
;; per emergency delivery, with the road and the length of the words;
;; a client that announced nothing sees none; a plain message carries
;; no notification even for the client that asked.
;;
;; Control (must answer exit 1):
;;   sed -i 's/yeah\/delivery/yeah\/gone/' lib/yeah-acp-vocabulary.el
;;
;; Exit codes: 0 -- the wire names the road; 1 -- the words travel
;; unnamed.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-acp-vocabulary)
(require 'yeah-acp)

(defun yeah-check--observe (state session fields record-id)
  "Feed one assistant-message of FIELDS into STATE's wire."
  (yeah-acp--observe-event state session "assistant-message"
                           fields record-id))

(defun yeah-check--delivery-lines (lines)
  "Return the parsed yeah/delivery notifications of LINES."
  (let ((found nil))
    (dolist (line lines)
      (ignore-errors
        (let ((object (json-parse-string line :object-type 'plist)))
          (when (equal (plist-get object :method) "yeah/delivery")
            (push object found)))))
    (nreverse found)))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-delivery-wire" t))
         (session (yeah-session-open "delivery-wire" root))
         (asking-lines nil)
         (plain-lines nil)
         (asking (list :id "check-session" :session session
                       :connection :asking
                       :output (lambda (line)
                                 (setq asking-lines (cons line asking-lines)))))
         (plain (list :id "check-session" :session session
                      :connection :plain
                      :output (lambda (line)
                                (setq plain-lines (cons line plain-lines))))))
    ;; The client that asked announced the delivery vocabulary; the
    ;; plain client announced nothing.
    (puthash :asking (list :_meta (list yeah-acp-delivery-capability t))
             yeah-acp--client-capabilities)
    (puthash :plain nil yeah-acp--client-capabilities)
    ;; One emergency delivery from the thinking: both clients hear the
    ;; message chunk, only the asking one hears the road.
    (let ((fields (list :payload (make-string 600 ?x) :from-thinking t)))
      (yeah-check--observe asking session fields "rec-1")
      (yeah-check--observe plain session fields "rec-1"))
    (let* ((notices (yeah-check--delivery-lines asking-lines))
           (notice (car notices))
           (params (and notice (plist-get notice :params))))
      (unless (= 1 (length notices))
        (push (format "the asking client read %d delivery notices, not one"
                      (length notices))
              failures))
      (unless notice
        (push "the asking client read no delivery notice" failures))
      (when params
        (unless (equal (plist-get params :road) "from-thinking")
          (push (format "the notice named the road %S, not from-thinking"
                        (plist-get params :road))
                failures))
        (unless (= 600 (plist-get params :chars))
          (push (format "the notice named %S chars, not 600"
                        (plist-get params :chars))
                failures))))
    (when (yeah-check--delivery-lines plain-lines)
      (push "the plain client read a delivery notice it never asked for"
            failures))
    ;; A delivery from the summary names its own road.
    (setq asking-lines nil)
    (let ((fields (list :payload (make-string 700 ?y) :from-summary t)))
      (yeah-check--observe asking session fields "rec-2"))
    (let* ((notice (car (yeah-check--delivery-lines asking-lines)))
           (params (and notice (plist-get notice :params))))
      (unless (and params (equal (plist-get params :road) "from-summary"))
        (push "the summary delivery did not name from-summary" failures)))
    ;; A plain message carries no notification even for the asking
    ;; client: the road is named only when the words did not travel it.
    (setq asking-lines nil)
    (let ((fields (list :payload (make-string 600 ?z))))
      (yeah-check--observe asking session fields "rec-3"))
    (unless (null (yeah-check--delivery-lines asking-lines))
      (push "a plain message carried a delivery notification" failures))
    (ignore-errors (delete-directory root t)))
    (dolist (failure failures)
      (message "delivery-wire: %s" failure))
    (if failures
        (kill-emacs 1)
      (kill-emacs 0))))

;;; check-the-wire-names-the-emergency-delivery.el ends here
