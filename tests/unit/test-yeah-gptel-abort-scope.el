;;; test-yeah-gptel-abort-scope.el --- the abort stops only its own request -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; `gptel-abort' matches a request by its buffer, and the requests of
;; the service share one buffer: the cancel of one session answered
;; with the death of the first request in that buffer, and the live
;; service of 2026-12-16 16:06:47 UTC stopped the request of
;; session-6-f3babf when it cancelled session-2-61c28a.  The abort of
;; the kernel is scoped to the state machine of the request it names.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-gptel)

;; The alist is gptel's internals: the declaration keeps this file's
;; bindings dynamic, so the cl-letf below reaches the helper.
(defvar gptel--request-alist)

(ert-deftest yeah-gptel-abort-stops-only-the-request-it-names ()
  "Two requests of one buffer: the abort of one leaves the other alive."
  (let* ((buffer (generate-new-buffer " *yeah-abort-scope*"))
         (called-a nil)
         (called-b nil)
         (aborted-a nil)
         (aborted-b nil)
         (fsm-a (list :buffer buffer))
         (fsm-b (list :buffer buffer))
	 (info-a (list :buffer buffer
		       :callback (lambda (&rest _) (setq called-a t))))
	 (info-b (list :buffer buffer
		       :callback (lambda (&rest _) (setq called-b t))))
	 ;; The shape of the entry is gptel's own: (PROC FSM . ABORT-FN),
	 ;; an improper list -- `cddr' must answer the abort function
	 ;; itself, not a list that holds it.
	 (alist (list (cons 'proc-a (cons fsm-a
					  (lambda () (setq aborted-a t))))
		      (cons 'proc-b (cons fsm-b
					  (lambda () (setq aborted-b t)))))))
    (cl-letf (((symbol-function 'gptel-fsm-info)
               (lambda (fsm) (if (eq fsm fsm-a) info-a info-b)))
              ((symbol-function 'gptel--fsm-transition) #'ignore)
              ((symbol-function 'gptel-abort)
               (lambda (&rest _) (error "gptel-abort must not be reached")))
              (gptel--request-alist alist))
      (yeah-gptel--abort-request fsm-b buffer)
      (should called-b)
      (should aborted-b)
      (should-not called-a)
      (should-not aborted-a)
      ;; The entry of the aborted request is gone; the entry of the
      ;; other request stays in the alist.
      (should (equal alist (list (car alist))))
      (should (eq fsm-a (cadr (car gptel--request-alist)))))))

(ert-deftest yeah-gptel-abort-falls-back-to-the-buffer ()
  "A request the alist cannot see is aborted the old way, by buffer."
  (let* ((buffer (generate-new-buffer " *yeah-abort-fallback*"))
         (aborted nil))
    (cl-letf (((symbol-function 'gptel-fsm-info) #'ignore)
              ((symbol-function 'gptel-abort)
               (lambda (buf) (setq aborted buf)))
              (gptel--request-alist nil))
      (yeah-gptel--abort-request (list :unknown) buffer)
      (should (eq buffer aborted)))))

(provide 'test-yeah-gptel-abort-scope)
;;; test-yeah-gptel-abort-scope.el ends here
