;;; test-yeah-context-limits.el --- the context limits are customizable -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The limits of the fold are options, not constants: a user rebinds
;; yeah-context-result-limit and every place that folds a result folds it
;; the new way, because the limit is read at the call, not captured.

;;; Code:

(require 'yeah-context)

(ert-deftest yeah-context-limit-is-read-at-the-fold ()
  "Rebinding the result limit changes what the fold keeps."
  (let* ((text (make-string 300 ?x))
         (fold-default (yeah-context-fold text))
         (fold-small (progn
                       (let ((yeah-context-result-limit 100))
                         (yeah-context-fold text)))))
    (should (> (length fold-default) 100))
    (should (< (length fold-small) (length text)))
    (should (string-match-p "not shown here" fold-small))
    (should-not (equal fold-default fold-small))))

(provide 'test-yeah-context-limits)
;;; test-yeah-context-limits.el ends here
