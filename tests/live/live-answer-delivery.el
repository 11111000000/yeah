;;; live-answer-delivery.el --- a real run ends with words for the person -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-11 (session-2-e8ed40) ended three runs as
;; completed with zero assistant-message records: the model composed its
;; answers in thinking and every finish summary claimed a delivery the
;; journal contradicts.  Since wave i75 the kernel refuses a finish that
;; carries no words and delivers the final composition of the thinking,
;; marked as coming from thinking.
;;
;; This check does not fake the model: it asks a real one a plain
;; question and holds the invariant against the world.  Whatever the
;; provider shape does -- write the answer as message text, put it into
;; the finish summary, or compose it in thinking -- the person must
;; receive words: an assistant-message (the model's own or the one the
;; kernel delivered from thinking) or a finish summary that holds them.
;;
;; The model is the cheap GLM of the tests (glm-5.3-flash, the decision
;; of the owner of 2026-12-08); MiniMax is not a provider of Yeah.
;; The configuration comes from the environment, so that no key is ever
;; written into this repository.
;;
;; Exit codes: 0 — the person received words; 1 — they did not.

;;; Code:

(require 'gptel)
(require 'gptel-openai)
(require 'gptel-openai-responses nil t)
(require 'yeah-control)
(require 'yeah-disciplines)
(require 'yeah-gptel)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-live--system-prompt (model)
  "Return the system prompt a real session of MODEL hears.
The driver measures the delivery of the answer of a real session, and a
real session hears the prelude, the name of its model (wave i160) and
the disciplines (wave i153): a metric that runs on the prelude alone
measures a session nobody runs."
  (concat yeah-gptel-prelude
          (let ((line (yeah-disciplines-model-line model)))
            (if line (format "\n%s\n" line) ""))
          (format "\n%s\n" (yeah-disciplines-text))))

(defun yeah-live--wait (turn &optional timeout)
  "Wait for TURN to reach a terminal state and return that state."
  (let ((deadline (+ (float-time) (or timeout 300))))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (yeah-turn-state turn)))

(defun yeah-live--records-of-type (records type)
  "Return the records of TYPE in RECORDS."
  (seq-filter
   (lambda (record)
     (equal type (plist-get record :type)))
   records))

(defun yeah-live--own-words (records)
  "Return the assistant-messages of RECORDS the model wrote itself."
  (seq-filter
   (lambda (record)
     (not (plist-get record :from-thinking)))
   (yeah-live--records-of-type records "assistant-message")))

(defun yeah-live--delivered-words (records)
  "Return the assistant-messages of RECORDS the kernel delivered from thinking."
  (seq-filter
   (lambda (record)
     (plist-get record :from-thinking))
   (yeah-live--records-of-type records "assistant-message")))

(defun yeah-live--run ()
  "Run one live question and return a failure message, or nil."
  (let* ((key (or (getenv "YEAH_TEST_KEY") (getenv "ZAI2_API_KEY")))
         (host (or (getenv "YEAH_TEST_HOST") "api.z.ai"))
         (endpoint (or (getenv "YEAH_TEST_ENDPOINT") "/api/v1/responses"))
         (model (or (getenv "YEAH_TEST_MODEL") "glm-5.3-flash"))
         (directory (make-temp-file "yeah-live-answer" t))
         (session (yeah-session-open "live-answer" directory))
         (control nil)
         (turn nil)
         (state nil))
    (unless key
      (message "live answer: skipped — no key in the environment")
      (kill-emacs 0))
    (setq gptel-backend
          (if (and (string-suffix-p "/responses" endpoint)
                   (fboundp 'gptel-make-openai-responses))
              (gptel-make-openai-responses "yeah-live-answer"
                :host host
                :endpoint endpoint
                :key key
                :models (list (intern model)))
            (gptel-make-openai "yeah-live-answer"
              :host host
              :endpoint endpoint
              :key key
              :models (list (intern model)))))
    (setq gptel-model (intern model))
    (setq control
          (yeah-control-new
           session
           (lambda (prompt callback)
             (yeah-gptel-request
              prompt
              (lambda (response &optional info)
                (funcall callback response info))
              :system (yeah-live--system-prompt model)))
           nil nil 3))
    (yeah-control-ask
     control
     "Скажи двумя предложениями по-русски, что такое рекурсия. Ответь
человеку: это его вопрос, и ответ он должен получить словами.")
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (message "live answer: the run did not start")
      (kill-emacs 1))
    (setq state (yeah-live--wait turn))
    (let* ((records (yeah-session-records session))
           (own (yeah-live--own-words records))
           (delivered (yeah-live--delivered-words records))
           (finishes (yeah-live--records-of-type records "finish"))
           (nudges (yeah-live--records-of-type records "nudge"))
           (requests (length (yeah-live--records-of-type records
                                                   "request-started")))
           (summary (and finishes
                         (plist-get (car (last finishes)) :summary)))
           (failure nil))
      (message "live answer: host=%s model=%s state=%S requests=%d own-words=%d delivered=%d finishes=%d nudges=%d"
               host model state requests (length own) (length delivered)
               (length finishes) (length nudges))
      (when delivered
        (message "live answer: the kernel delivered %d character(s) of the final thinking"
                 (length (plist-get (car (last delivered)) :payload))))
      (unless (equal state 'completed)
        (setq failure (format "the run ended in %S" state)))
      (unless (or own delivered (and (stringp summary) (not (string-empty-p summary))))
        (setq failure
              "the run ended without words for the person: no assistant-message and an empty finish summary"))
      ;; The journal is the evidence: a failed run keeps its directory,
      ;; and the reader of the failure reads the records before the
      ;; temp space is reclaimed (the lesson of 2026-12-13: a live
      ;; check that deletes its journal destroys the only witness -- the
      ;; instant failure of the day was the provider rate limit
      ;; ("Usage limit reached for 5 hour" -- proven by the kept records).
      (unless failure
        (ignore-errors (delete-directory directory t)))
      failure)))

(let ((failure (yeah-live--run)))
  (when failure
    (message "live answer: %s" failure)
    (kill-emacs 1))
  (kill-emacs 0))

;;; live-answer-delivery.el ends here.
