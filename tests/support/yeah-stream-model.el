;;; yeah-stream-model.el --- a model that answers with words and `finish' -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The check of the replay needs a provider whose answer is the shape the
;; live turn of 2026-12-08 14:19 carried: the words of the answer travel
;; the stream, and the call of `finish' settles the request.  The fake
;; transport carries the words in the info, the way the transport of
;; gptel carries the words the stream wrote before a tool call.

;;; Code:

(defun yeah-stream-model--transport (prompt callback)
  "Answer PROMPT with the words of the answer and the call of `finish'.
INFO carries the text the stream wrote: the words travel to the run the
way `:yeah-streamed-text' travels from the transport of gptel."
  (funcall callback
           (list 'tool-call
                 (list (list :name "finish")
                       (list "the verdict of the run")
                       (lambda (_answer) nil)))
           (list :yeah-streamed-text
                 "The answer the stream carried to the client.")))

(setq yeah-acp-default-transport #'yeah-stream-model--transport)

(provide 'yeah-stream-model)
;;; yeah-stream-model.el ends here
