;;; test-yeah-sidebar.el --- the session sidebar tests -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-sidebar)

(defmacro yeah-sidebar-test--with-root (root &rest body)
  "Bind ROOT to a fresh project root and delete it after BODY."
  (declare (indent 1))
  `(let ((,root (make-temp-file "yeah-sidebar" t)))
     (unwind-protect
         (progn ,@body)
       (delete-directory ,root :recursive))))

(defun yeah-sidebar-test--journal (file title)
  "Write a small journal to FILE with TITLE."
  (let ((records
         (list (list :type "header" :session_id (file-name-base file))
               (list :type "user-message" :payload title)
               (list :type "assistant-message" :payload "done"))))
    (with-temp-file file
      (dolist (record records)
        (insert (json-encode
                 (cl-loop for (key value) on record by #'cddr
                          with out = '()
                          do (setq out (cons (cons (substring (symbol-name key) 1)
                                                   (if (eq key :session_id)
                                                       value
                                                     value))
                                             out))
                          finally return (nreverse out)))
                "\n")))))

(ert-deftest yeah-sidebar-lists-the-sessions-of-the-project ()
  "The sidebar renders the journals of the project, newest first."
  (yeah-sidebar-test--with-root root
    (let ((dir (expand-file-name "sessions" root)))
      (make-directory dir)
      (yeah-sidebar-test--journal (expand-file-name "one.jsonl" dir)
                                  "первый вопрос\nвторой вопрос")
      (yeah-sidebar-test--journal (expand-file-name "two.jsonl" dir)
                                  (make-string 90 ?t))
      (let* ((buffer (yeah-sidebar--buffer root))
             (count (yeah-sidebar--render buffer))
             (text (with-current-buffer buffer
                     (buffer-substring (point-min) (point-max)))))
        (unwind-protect
            (progn
              (should (equal 2 count))
              (should (string-match-p "первый вопрос" text))
              (should (string-match-p "t+…  " text)))
          (kill-buffer buffer))))))

(ert-deftest yeah-sidebar-marks-the-current-session ()
  "The line of the session the journal reads carries the marker."
  (yeah-sidebar-test--with-root root
    (let ((dir (expand-file-name "sessions" root)))
      (make-directory dir)
      (yeah-sidebar-test--journal (expand-file-name "one.jsonl" dir)
                                  "первый")
      (let* ((buffer (yeah-sidebar--buffer root)))
        (with-current-buffer buffer
          (setq yeah-sidebar--current "one"))
        (unwind-protect
            (progn
              (yeah-sidebar--render buffer)
              (with-current-buffer buffer
                (goto-char (point-min))
                (should (search-forward "» "))
                (should (equal "one"
                               (get-text-property (1- (point))
                                                  'yeah-sidebar--id)))))
          (kill-buffer buffer))))))

(ert-deftest yeah-sidebar-opens-a-session-through-its-opener ()
  "RET hands the session under point to the opener."
  (yeah-sidebar-test--with-root root
    (let ((dir (expand-file-name "sessions" root)))
      (make-directory dir)
      (yeah-sidebar-test--journal (expand-file-name "one.jsonl" dir) "вопрос")
      (let* ((opened nil)
             (buffer (yeah-sidebar--buffer root)))
        (with-current-buffer buffer
          (setq yeah-sidebar--open (lambda (id) (push id opened))))
        (unwind-protect
            (progn
              (yeah-sidebar--render buffer)
              (with-current-buffer buffer
                (goto-char (point-min))
                (search-forward "вопрос")
                (call-interactively #'yeah-sidebar-open-session))
              (should (equal '("one") opened)))
          (kill-buffer buffer))))))

(provide 'test-yeah-sidebar)
;;; test-yeah-sidebar.el ends here
