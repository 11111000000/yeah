;;; test-yeah-approval-ui.el --- ERT tests for yeah-approval-ui -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'yeah-approval-ui)

(ert-deftest yeah-approval-ui-renders-risk-arguments-and-choices ()
  "The question names the declared risk, its arguments and its choices."
  (let ((render (yeah-approval--render
                 (list :action "edit" :resource "/tmp/example"
                       :arguments '(:path "/tmp/example"
                                    :content "hello\nworld")))))
    (should (string-match-p "risk:" render))
    (should (string-match-p "path: /tmp/example" render))
    ;; a multi-line value shows one line and keeps its full text
    (should (string-match-p "hello" render))
    ;; every kernel answer with a command is offered as a button too;
    ;; the plain offer line is named first, the button comes last
    (let ((pos nil) (cursor 0))
      (while (string-match "Allow once" render cursor)
        (setq pos (match-beginning 0)
              cursor (1+ pos)))
      (should pos)
      (should (get-text-property pos 'button render)))))

(ert-deftest yeah-approval-ui-an-undeclared-risk-is-never-a-pass ()
  "A tool that declares no risk reads as unknown, not as safe."
  (cl-letf (((symbol-function 'yeah-risk-of) (lambda (_name) nil)))
    (let ((render (yeah-approval--render
                   (list :action "mystery-tool" :resource "/tmp/x"))))
      (should (string-match-p "unknown" render)))))

(ert-deftest yeah-approval-ui-arguments-stay-readable-without-a-plist ()
  "String and uninterpreted arguments keep a readable line."
  (should (equal (yeah-approval--argument-lines "raw arguments")
                 '("raw arguments")))
  (should (equal (yeah-approval--argument-lines nil) nil)))

(ert-deftest yeah-approval-ui-open-discards-the-input-of-the-past ()
  "A keystroke that predates the question cannot answer it."
  (let ((answered nil)
        (events (list ?s)))
    (setq unread-command-events events)
    (unwind-protect
        (progn
          (yeah-approval-open
           (list :action "bash" :resource "ls"
                 :arguments '(:command "ls"))
           (lambda (_decision) (setq answered t)))
          (should-not unread-command-events)
          (should-not answered))
      (setq unread-command-events nil))))

(provide 'test-yeah-approval-ui)
;;; test-yeah-approval-ui.el ends here
