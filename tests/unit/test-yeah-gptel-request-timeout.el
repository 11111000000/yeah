;;; test-yeah-gptel-request-timeout.el --- the bound follows the model -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The silence bound of one request was one number for every model.
;; The live turn of 2026-12-08 10:33 (session-2-1c88d) asked glm-5.3
;; for a plan, the provider answered nothing for 240 seconds, the bound
;; aborted the request, and the same prompt on the retry answered after
;; 131 seconds with 10 659 output tokens: the bound belonged to the
;; model, not to the harness.  These tests hold the lookup to the
;; measured shape.

;;; Code:

(require 'ert)
(require 'yeah-gptel)

(ert-deftest yeah-gptel-timeout-fallback-is-the-default ()
  ;; A stranger model keeps the default.  glm-5.3-flash stopped being a
  ;; stranger on 2026-12-09 (wave i42): the alist covers it at 360
  ;; seconds, and the test below pins that coverage.
  (should (equal (yeah-gptel--timeout-bound "gpt-4o") 240)))

(ert-deftest yeah-gptel-timeout-alist-answers-for-the-model-it-names ()
  ;; glm-5.3 (not the flash) ends with the anchored name.
  (should (equal (yeah-gptel--timeout-bound "glm/glm-5.3") 360))
  (should (equal (yeah-gptel--timeout-bound "glm-5.3") 360))
  ;; Since wave i42 the routed name of flash ends with the entry too.
  (should (equal (yeah-gptel--timeout-bound "glm/glm-5.3-flash") 360)))

(ert-deftest yeah-gptel-timeout-alist-is-overridable ()
  (let ((yeah-gptel-request-timeout-alist '(("deepseek-r1" . 500))))
    (should (equal (yeah-gptel--timeout-bound "x/deepseek-r1") 500))
    (should (equal (yeah-gptel--timeout-bound "glm/glm-5.3") 240))))

(ert-deftest yeah-gptel-timeout-zero-means-no-bound ()
  (let ((yeah-gptel-request-timeout 0))
    (should (null (yeah-gptel--timeout-bound "whatever")))))

(ert-deftest yeah-gptel-timeout-first-matching-entry-wins ()
  (let ((yeah-gptel-request-timeout-alist '(("glm" . 90)
                                            ("glm-5" . 700))))
    (should (equal (yeah-gptel--timeout-bound "glm/glm-5.3") 90))))

(provide 'test-yeah-gptel-request-timeout)
;;; test-yeah-gptel-request-timeout.el ends here
