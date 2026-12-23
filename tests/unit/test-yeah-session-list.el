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

(ert-deftest yeah-session-list-a-title-is-a-line-not-a-prompt ()
  "The list shows the first line of a session, at most forty columns."
  (should (equal "Первая строка"
                 (yeah-session-list--short-title
                  "Первая строка\nвторая строка")))
  (let ((short (yeah-session-list--short-title (make-string 200 ?y))))
    (should (<= (string-width short) 40))
    (should (string-suffix-p "…" short))))

(ert-deftest yeah-session-list-a-status-gets-its-semantic-face ()
  (should (eq 'yeah-faces-running
              (yeah-session-list--status-face 'running)))
  (should (eq 'yeah-faces-success
              (yeah-session-list--status-face 'completed)))
  (should (eq 'yeah-faces-warning
              (yeah-session-list--status-face 'unfinished))))

(ert-deftest yeah-session-list-dead-columns-are-hidden ()
  "A column that holds nothing but dashes does not ride."
  (let ((format-without
         (yeah-session-list--format
          (list (list :id "a" :model "" :placement ""))))
        (format-with
         (yeah-session-list--format
          (list (list :id "a" :model "glm" :placement "attached")
                (list :id "b" :model "" :placement "")))))
    (should (equal 3 (length format-without)))
    (should (equal 5 (length format-with)))))

(ert-deftest yeah-session-list-a-tap-opens-the-row-at-the-pointer ()
  "A tap answers the pointer the way RET answers the key."
  (let ((opened nil))
    (cl-letf (((symbol-function 'mouse-set-point) (lambda (_event) nil)))
      (with-temp-buffer
        (yeah-session-list-mode)
        (setq tabulated-list-format [("Session" 30 t)]
              tabulated-list-entries
              (list (list "session-1" (vector "one"))
                    (list "session-2" (vector "two")))
              yeah-session-list--open (lambda (id) (push id opened)))
        (tabulated-list-init-header)
        (tabulated-list-print)
        (goto-char (point-min))
        (search-forward "two")
        (beginning-of-line)
        (yeah-session-list--tap 'stub)
        (should (equal '("session-2") opened))))
    ;; the keymap answers the finger and the stylus, not the key alone
    (should (eq #'yeah-session-list--tap
                (lookup-key yeah-session-list-mode-map [mouse-1])))
    (should (eq #'yeah-session-list--tap
                (lookup-key yeah-session-list-mode-map [down-mouse-1])))
    (should (eq #'yeah-session-list--tap
                (lookup-key yeah-session-list-mode-map [mouse-3])))))
