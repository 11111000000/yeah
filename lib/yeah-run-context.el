;;; yeah-run-context.el --- the facts of the run that is working now -*- lexical-binding: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The facts of the run that is working now: how many calls it has made, how
;; many requests it has sent, what the provider has reported for them, and
;; how much of the budget of the calls is left.
;;
;; The facts live in a variable that the run binds while it dispatches the
;; calls of its tools, so that a tool of the run can ask what the run has
;; cost.  The module is a leaf of the tree of the code on purpose: the tool
;; that reads the facts and the run that writes them meet here and nowhere
;; else, and neither of them requires the other.

;;; Code:

(defvar yeah-run-context--facts nil
  "The facts of the run that is dispatching the calls of its tools now.
The variable is bound while the calls of a run are dispatched, and it is nil
outside a run.")

(defun yeah-run-context-facts ()
  "Return the facts of the run that is working now, or nil.
The facts are a plist; the keys are the ones the run publishes."
  yeah-run-context--facts)

(provide 'yeah-run-context)
;;; yeah-run-context.el ends here
