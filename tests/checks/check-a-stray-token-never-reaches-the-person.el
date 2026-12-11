;;; check-a-stray-token-never-reaches-the-person.el --- no letter is an answer -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-11 (session-4-938e07, on the release
;; v0.12.0) answered a person twice with a single letter: the model
;; composed its whole prose in reasoning, and the degenerate provider
;; shape left `Ж' and `С' on the content channel.  The ACP layer of the
;; kernel carried every chunk to the client as it came, so the person
;; received letters where an answer should be, and the journal kept
;; them as assistant-messages -- the shape of an answer without the
;; substance of one.

;; Wave i83 builds the threshold into the road of the text:

;; 1. The wire of ACP holds the head of a stream back until it holds
;;    `yeah-turn-delivery-min-text-chars' characters, then flushes it
;;    whole; a stream that never crosses the threshold sends nothing.
;;
;; 2. The turn journals a text below the threshold as `stray-text', on
;;    the streamed road and on the answer road alike: the fact of the
;;    stray token stays in the journal, and no wire carries it.
;;
;; 3. The guard of wave i75 is untouched: a run whose only message is
;;    a stray token is still refused at the finish, and the second
;;    finish still delivers the composition from thinking.

;; The model and the provider here are FAKES with the live shape.  No
;; network is touched.

;; Exit codes: 0 -- a stray token reaches neither the wire nor the
;; transcript as an answer; 1 -- a letter reached the person.

;;; Code:

(require 'cl-lib)
(require 'yeah-gptel)
(require 'yeah-acp)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not
   (lambda (record)
     (equal type (plist-get record :type)))
   records))

(defconst yeah-check--composition
  "Полный ответ человека: он длиннее тридцати двух символов и несёт слова."
  "The substantive answer the fake model writes on the content channel.")

(defvar yeah-check--failures nil
  "The failures the scenarios of this check collected.")

;;; 1. The wire: chunks below the threshold are held, the flush is whole.

(let* ((sent nil)
      (state (list :id "stray-wire"
                   :model "glm/glm-5.3"
                   :session 'fake-session
                   :output (lambda (json) (push json sent)))))
  (cl-letf (((symbol-function 'yeah-gptel-request)
             (lambda (_prompt _callback &rest keys)
               (let ((on-chunk (plist-get keys :on-chunk)))
                 (funcall on-chunk "Ж")
                 (funcall on-chunk "С")
                 (funcall on-chunk yeah-check--composition))
               'fake-fsm)))
    (let ((yeah-acp--transport #'yeah-gptel-request))
      (funcall (yeah-acp--session-transport state) "answer me" #'ignore)))
  (let ((chunks (cl-remove-if-not
                 (lambda (json) (string-match-p "agent_message_chunk" json))
                 (nreverse sent))))
    ;; json-serialize hands the wire a string of raw UTF-8 bytes: the
    ;; assertion reads it the way a client does, after the decode.
    (setq chunks (mapcar (lambda (json) (decode-coding-string json 'utf-8))
                         chunks))
    (cond
     ((/= 1 (length chunks))
      (push (format "the wire carried %d message chunks, not one"
                    (length chunks))
            yeah-check--failures))
     ;; The flush carries the held-back head as part of the first
     ;; substantive text: a lone letter never travels, and every chunk
     ;; the wire carries holds at least the substance of an answer.
     ((< (length (car chunks))
         yeah-turn-delivery-min-text-chars)
      (push "the wire carried a chunk below the substance threshold"
            yeah-check--failures))
     ((not (string-match-p "Полный ответ" (car chunks)))
      (push "the flush did not carry the substantive text"
            yeah-check--failures)))))

;;; 2. The streamed road: a stray beside a tool call is `stray-text'.

(let ((root (make-temp-file "yeah-stray-stream" t))
      (asks 0)
      (turn nil))
  (let ((session (yeah-session-open "stray-stream" root)))
    (setq turn
          (yeah-turn-run
           session "answer the person"
           (lambda (_prompt callback)
             (setq asks (1+ asks))
             (funcall callback
                      (cons 'reasoning
                            (format "Composition %d: %s" asks
                                    (if (= asks 1)
                                        (make-string 600 ?a)
                                      (concat (make-string 600 ?b)
                                              " THE-FINAL-COMPOSITION ")))))
             (funcall callback
                      (list 'tool-call
                            (list (list :name "finish")
                                  (list "the answer was delivered as text")
                                  nil))
                      (when (= asks 1)
                        (list :yeah-streamed-text "Ж"))))
           nil 60000 3))
    (yeah-check--wait turn)
    (let* ((records (yeah-session-records session))
           (strays (yeah-check--records-of-type records "stray-text"))
           (messages (yeah-check--records-of-type records "assistant-message"))
           (finishes (yeah-check--records-of-type records "finish")))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format "the run did not complete: %S" (yeah-turn-state turn))
              yeah-check--failures))
      (unless (and (= 1 (length strays))
                   (equal "Ж" (plist-get (car strays) :payload)))
        (push "the streamed stray was not journaled as stray-text"
              yeah-check--failures))
      (unless (and (= 1 (length messages))
                   (plist-get (car messages) :from-thinking)
                   (string-match-p "THE-FINAL-COMPOSITION"
                                   (plist-get (car messages) :payload)))
        (push "the composition was not delivered from thinking"
              yeah-check--failures))
      (unless (plist-get (car finishes) :from-thinking)
        (push "the finish record does not name the delivery"
              yeah-check--failures))))
  (ignore-errors (delete-directory root t)))

;;; 3. The answer road: a text answer below the threshold is `stray-text'.

(let ((root (make-temp-file "yeah-stray-answer" t))
      (asks 0)
      (turn nil))
  (let ((session (yeah-session-open "stray-answer" root)))
    (setq turn
          (yeah-turn-run
           session "answer the person"
           (lambda (_prompt callback)
             (setq asks (1+ asks))
             (pcase asks
               (1 (funcall callback "Ж"))
               (2 (funcall callback yeah-check--composition))
               (_ (funcall callback
                           (list 'tool-call
                                 (list (list :name "finish")
                                       (list "done")
                                         nil))))))
           nil 60000 3))
    (yeah-check--wait turn)
    (let* ((records (yeah-session-records session))
           (strays (yeah-check--records-of-type records "stray-text"))
           (messages (yeah-check--records-of-type records "assistant-message")))
      (unless (eq (yeah-turn-state turn) 'completed)
        (push (format "the run did not complete: %S" (yeah-turn-state turn))
              yeah-check--failures))
      (unless (and (= 1 (length strays))
                   (equal "Ж" (plist-get (car strays) :payload)))
        (push "the stray text answer was not journaled as stray-text"
              yeah-check--failures))
      (unless (and (= 1 (length messages))
                   (equal yeah-check--composition
                          (plist-get (car messages) :payload)))
        (push "the substantive answer was not journaled as a message"
              yeah-check--failures))))
  (ignore-errors (delete-directory root t)))

(dolist (failure yeah-check--failures)
  (message "stray-token: %s" failure))
(kill-emacs (if yeah-check--failures 1 0))

;;; check-a-stray-token-never-reaches-the-person.el ends here.
