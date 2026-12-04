;;; test-yeah-tools-string-number.el --- strings meet types at the gate -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The model speaks strings: the live run of 2026-12-03 lost four of
;; twelve calls to `last' given as "10" where the schema of the sensor
;; declared a number -- and the schema's word `number' was not a type
;; the registry knew at all.  A string that names a number enters the
;; tool as the number it names; a string that names no number is
;; refused by name; a field that declared a string keeps its string.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-tools)
(require 'yeah-journal-query)

(ert-deftest yeah-tools-a-string-that-names-a-number-enters-as-a-number ()
  "A declared number receives the number the model's string named."
  (yeah-tools-reset-for-test)
  (let ((seen nil))
    (yeah-tools-register
     (list :name "probe" :description "probe"
           :input (list (list :name "limit" :type 'number :optional t))
           :handler (lambda (&optional limit) (setq seen limit) "ran")))
    (should (equal "ran" (yeah-tools-call "probe" (list "10"))))
    (should (integerp seen))
    (should (= seen 10))))

(ert-deftest yeah-tools-a-decimal-string-enters-as-a-number ()
  "A string that names a decimal enters as that decimal."
  (yeah-tools-reset-for-test)
  (let ((seen nil))
    (yeah-tools-register
     (list :name "probe" :description "probe"
           :input (list (list :name "limit" :type 'number :optional t))
           :handler (lambda (&optional limit) (setq seen limit) "ran")))
    (yeah-tools-call "probe" (list "1.5"))
    (should (equal 1.5 seen))))

(ert-deftest yeah-tools-a-string-that-names-no-number-is-refused ()
  "A string that is not a number is refused, by name."
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "limit" :type 'number :optional t))
         :handler (lambda (&optional _limit) "ran")))
  (should-error (yeah-tools-call "probe" (list "abc"))))

(ert-deftest yeah-tools-a-declared-string-keeps-its-string ()
  "A field that declared a string keeps the string the model sent."
  (yeah-tools-reset-for-test)
  (let ((seen nil))
    (yeah-tools-register
     (list :name "probe" :description "probe"
           :input (list (list :name "name" :type 'string))
           :handler (lambda (name) (setq seen name) "ran")))
    (yeah-tools-call "probe" (list "10"))
    (should (equal "10" seen))))

(ert-deftest yeah-tools-a-declared-integer-refuses-a-decimal ()
  "An integer field refuses the decimal the string names."
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "limit" :type 'integer :optional t))
         :handler (lambda (&optional _limit) "ran")))
  (should-error (yeah-tools-call "probe" (list "7.5"))))

(ert-deftest yeah-journal-query-takes-its-last-as-a-string ()
  "The sensor of the loop accepts last as the string the model speaks."
  (yeah-tools-reset-for-test)
  (let* ((root (make-temp-file "yeah-query-last" t))
         (path (expand-file-name "sessions/q.jsonl" root)))
    (make-directory (file-name-directory path) t)
    (with-temp-buffer
      (insert "{\"type\":\"header\",\"id\":0}\n")
      (insert "{\"type\":\"user-message\",\"id\":1,\"payload\":\"one\"}\n")
      (insert "{\"type\":\"todo\",\"id\":2,\"items\":[]}\n")
      (write-region (point-min) (point-max) path nil 'silent))
    ;; The sensor of the loop is a built-in: after the reset it is
    ;; already in the registry, as the model sees it.
    (let ((result (yeah-tools-call
                   "journal-query"
                   (list path "user-message" "count" "5"))))
      (should (equal (plist-get (plist-get result :metadata) :count) 1)))))

(ert-deftest yeah-journal-query-an-empty-path-falls-back-to-the-session ()
  "The empty path of the model means the journal of the running session."
  (yeah-tools-reset-for-test)
  (let* ((root (make-temp-file "yeah-query-empty" t))
         (path (expand-file-name "sessions/e.jsonl" root))
         (session (yeah-session-open "e" root)))
    (make-directory (file-name-directory path) t)
    (with-temp-buffer
      (insert "{\"type\":\"header\",\"id\":0}\n")
      (insert "{\"type\":\"user-message\",\"id\":1,\"payload\":\"one\"}\n")
      (write-region (point-min) (point-max) path nil 'silent))
    ;; The dispatch of a run binds the session: the tool reads the
    ;; journal of the session it lives in, exactly as the model meant.
    (yeah-session-with session
      (let ((result (yeah-tools-call
                     "journal-query" (list "" "user-message" "count" "5"))))
        (should (equal (plist-get (plist-get result :metadata) :count) 1))))))

(provide 'test-yeah-tools-string-number)
;;; test-yeah-tools-string-number.el ends here
