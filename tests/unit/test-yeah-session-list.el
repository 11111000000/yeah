;;; test-yeah-session-list.el --- the session list tests -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Code:

(require 'ert)
(require 'yeah-session-list)

(ert-deftest yeah-session-list-time-renders-the-time-value-of-a-journal ()
  (should (equal "2026-12-05 10:28"
                 (yeah-session-list--time (seconds-to-time 1796466506))))
  (should (equal "2026-12-05 10:28"
                 (yeah-session-list--time (time-convert 1796466506
                                                        1000000000))))
  (should (equal "2026-12-05 10:28"
                 (yeah-session-list--time 1796466506))))

(ert-deftest yeah-session-list-time-is-empty-without-a-time ()
  (should (equal "" (yeah-session-list--time nil))))

(provide 'test-yeah-session-list)
;;; test-yeah-session-list.el ends here
