;;; test-yeah-doctor-ui.el --- the doctor names the service road once -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The doctor of the walk of 2026-12-18 advised "configure gptel-backend
;; in your init file" -- advice the default service placement cannot
;; follow, since a batch service never reads the person's init -- and
;; repeated "No API keys or secrets are printed." after every one of its
;; eleven checks.  The tests pin the repair: the report carries a
;; service-init check whose road is M-x yeah-configure-model, and the
;; disclaimer appears exactly once.

;;; Code:

(require 'ert)
(require 'yeah-doctor-ui)

(ert-deftest yeah-doctor-report-carries-a-service-init-check ()
  "The report checks the service init file: without one, the action is
M-x yeah-configure-model; with one set, the check is OK."
  (let ((yeah-service-init-file nil))
    (let* ((checks (yeah-doctor-ui--report))
           (service (seq-find (lambda (check)
                                (equal (plist-get check :name)
                                       "Service model init"))
                              checks)))
      (should service)
      (should (eq (plist-get service :status) :action))
      (should (string-match-p "yeah-configure-model"
                              (plist-get service :action)))))
  (let* ((file (make-temp-file "yeah-service-init" nil ".el"))
         (yeah-service-init-file file)
         (checks (yeah-doctor-ui--report))
         (service (seq-find (lambda (check)
                              (equal (plist-get check :name)
                                     "Service model init"))
                            checks)))
    (should (eq (plist-get service :status) :ok))
    (should (string-match-p (regexp-quote file)
                            (plist-get service :detail)))
    (delete-file file)))

(ert-deftest yeah-doctor-render-names-the-disclaimer-once ()
  "The disclaimer is part of the header, not a tail of every check:
the rendered report contains it exactly once."
  (with-temp-buffer
    (insert (yeah-doctor-ui--render (yeah-doctor-ui--report)))
    (let ((count 0))
      (goto-char (point-min))
      (while (search-forward "No API keys or secrets are printed." nil t)
        (setq count (1+ count)))
      (should (= count 1)))))


(ert-deftest yeah-doctor-model-advice-names-the-service-road ()
  "When this Emacs holds no gptel backend, the advice does not send the
person to an init the service will never read: it names the service
init file road."
  (let* ((checks (let ((gptel-backend nil)
                       (gptel-model nil))
                   (yeah-doctor-ui--report)))
         (backend (seq-find (lambda (check)
                              (equal (plist-get check :name) "Model backend"))
                            checks)))
    (when (eq (plist-get backend :status) :action)
      (should (string-match-p "yeah-service-init-file"
                              (plist-get backend :action))))))

(provide 'test-yeah-doctor-ui)
;;; test-yeah-doctor-ui.el ends here
