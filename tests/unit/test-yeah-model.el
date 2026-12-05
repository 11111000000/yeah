;;; test-yeah-model.el --- ERT tests for yeah-model -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The routes of the accounts: a model that an account route names belongs
;; to that account, and a name that no route holds belongs to nobody.

;;; Code:

(require 'ert)
(require 'yeah-model)

(defconst yeah-model-test--routes
  (list (list :name "glm/glm-5.3-flash" :backend 'glm-backend
              :model 'glm-5.3-flash)
        (list :name "glm/glm-5.3" :backend 'glm-backend
              :model 'glm-5.3))
  "The two routes the tests of this file run on.")

(ert-deftest yeah-model-route-finds-the-account-of-a-name ()
  (let ((yeah-model-backends yeah-model-test--routes))
    (should (eq 'glm-backend
                (plist-get (yeah-model-route "glm/glm-5.3-flash") :backend)))
    (should (eq 'glm-5.3 (plist-get (yeah-model-route "glm/glm-5.3") :model)))))

(ert-deftest yeah-model-route-refuses-what-no-route-names ()
  (let ((yeah-model-backends yeah-model-test--routes))
    (should-not (yeah-model-route "MiniMax-M3.1-Flash"))
    (should-not (yeah-model-route "nosuch/model")))
  (should-not (yeah-model-route "glm/glm-5.3-flash")))

(ert-deftest yeah-model-route-refuses-what-is-not-a-name ()
  (should-not (yeah-model-route nil))
  (should-not (yeah-model-route "")))

(ert-deftest yeah-model-names-lists-the-routes-first ()
  (let ((yeah-model-backends yeah-model-test--routes)
        (yeah-model-catalog '("MiniMax-M3.1-Flash")))
    (should (equal '("glm/glm-5.3-flash" "glm/glm-5.3" "MiniMax-M3.1-Flash")
                   (yeah-model-names)))))

(ert-deftest yeah-model-names-is-known-by-its-routes ()
  (let ((yeah-model-backends yeah-model-test--routes)
        (yeah-model-catalog nil))
    (should (yeah-model-known-p "glm/glm-5.3"))
    (should-not (yeah-model-known-p "glm-5.3"))))

(ert-deftest yeah-model-fallback-names-the-other-backend ()
  "A name of one backend falls back to a model of the other backend.
The owner decided on 2026-12-05 that a run the provider silenced is a
failure of the agent: the fallback is the road that serves it."
  (let ((yeah-model-backends yeah-model-test--routes)
        (yeah-model-catalog '("MiniMax-M3.1-Flash")))
    (should (equal "MiniMax-M3.1-Flash"
                   (yeah-model-fallback-for "glm/glm-5.3")))
    (should (equal "glm/glm-5.3-flash"
                   (yeah-model-fallback-for "MiniMax-M3.1-Flash")))))

(ert-deftest yeah-model-fallback-refuses-the-world-of-one-account ()
  "With no second backend there is no fallback, and nil says so."
  (let ((yeah-model-backends nil)
        (yeah-model-catalog '("only-model")))
    (should-not (yeah-model-fallback-for "only-model"))))

(provide 'test-yeah-model)
;;; test-yeah-model.el ends here
