;;; yeah-say.el --- progress notes the model tells the person -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The other agents keep the person informed while they work: one short
;; sentence between the steps, in the language of the person's
;; question, and the full answer only when the work is done.  The live
;; sessions of 2026-12-11 had no road for that sentence -- every word
;; the model wrote on the message channel was taken for the answer, so
;; the model stayed silent for whole minutes of tool work and the
;; person watched the spinner.

;; The tool `say' is that road.  The note travels the journal as an
;; assistant-message marked `:progress', so the wire of ACP carries it
;; to the client as part of the transcript, and the delivery guard of
;; the finish counts it as exactly what it is: a note about the work,
;; never the answer of the work (the claim of this wave).  The tool is
;; read-only: it changes nothing but what the person sees.

;;; Code:

(require 'yeah-events)
(require 'yeah-i18n)
(require 'yeah-result)
(require 'yeah-todo)

(defun yeah-say-tool (text)
  "Tell the person TEXT: one short sentence about the run's progress.
The note is journaled as an assistant-message marked `:progress', the
wire carries it to the client, and the guard of the finish does not
count it as the delivered words of the run."
  (unless (and (stringp text) (not (string-blank-p text)))
    (signal 'user-error
            (list "say: the note must be a non-empty string")))
  (let* ((target (yeah-todo-current-journal))
         (session (car target))
         (run-id (cdr target)))
    (yeah-events-write-with-context
     session "assistant-message" (list :run_id run-id)
     :payload text
     :progress t)
    (yeah-result-ok
     "The note reached the person; the answer is still ahead of you."
     (list :progress t))))

(defun yeah-say-tools ()
  "Return the tool specifications of the progress notes."
  (list
   (list :name "say"
         :description
         (format "Tell the person one short sentence about the progress of this run, in %s. Use it between the steps of long work so the person sees what is happening. The note is part of the transcript and is never the answer of the run: the answer is written as the text of your message when the work is done."
                 (yeah-i18n-language-name))
         :input (list (list :name "text" :type 'string))
         :kind "other"
         :risk "read"
         :handler #'yeah-say-tool)))

(provide 'yeah-say)
;;; yeah-say.el ends here.
