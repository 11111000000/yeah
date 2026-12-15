;;; test-yeah-service-log.el --- the death a service says alone -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The service log is the word a death says when no session holds it:
;; one JSONL line in the data home, with the count of the open
;; sessions -- zero names the death the journals could not.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-events)
(require 'yeah-acp)
(require 'yeah-service-log)

(defun yeah-service-log-test--records (path)
  "Parse every JSONL line of the log at PATH into a plist."
  (let ((records nil))
    (with-temp-buffer
      (insert-file-contents path)
      (dolist (line (split-string (buffer-string) "\n" t))
        (push (json-parse-string line :object-type 'plist
                                 :null-object nil :false-object nil)
              records)))
    (nreverse records)))

(ert-deftest yeah-service-log-death-with-session ()
  ;; (a) a death with an open session: the journal keeps its
  ;; service-exit as today, and the log keeps the same word.
  (let* ((root (make-temp-file "yeah-slog-a-" t))
         (session (yeah-session-open "session-2-sloga" root)))
    (unwind-protect
        (let ((yeah-data-home root))
          (puthash "conn-1" (list :session session) yeah-acp--sessions)
          (yeah-acp--announce-exit yeah-acp--clean-reason)
          (let* ((records (yeah-service-log-test--records
                           (yeah-service-log-path root)))
                 (record (car records)))
            (should (= (length records) 1))
            (should (= (plist-get record :sessions-open) 1))
            (should (equal (plist-get record :type) "service-exit"))
            (should (integerp (plist-get record :pid)))
            (should (plist-get record :timestamp))
            (should (equal (plist-get record :reason)
                           yeah-acp--clean-reason))))
      (yeah-acp--reset-for-test)
      (delete-directory root t))))

(ert-deftest yeah-service-log-death-without-session ()
  ;; (b) a death with no open session: the journal of nobody holds it,
  ;; the log does -- sessions-open 0 is the word.
  (let ((root (make-temp-file "yeah-slog-b-" t)))
    (unwind-protect
        (let ((yeah-data-home root))
          (yeah-acp--announce-exit yeah-acp--killed-reason)
          (let* ((path (yeah-service-log-path root))
                 (records (yeah-service-log-test--records path))
                 (record (car records)))
            (should (file-exists-p path))
            (should (= (length records) 1))
            (should (= (plist-get record :sessions-open) 0))
            (should (equal (plist-get record :type) "service-exit"))
            (should (string-prefix-p "killed:" (plist-get record :reason)))
            (should (integerp (plist-get record :pid)))))
      (yeah-acp--reset-for-test)
      (delete-directory root t))))

(ert-deftest yeah-service-log-empty-data-home ()
  ;; (c) a data home that does not exist yet: the directories are
  ;; made, the record lands; a nil home writes nothing and errors not.
  (let* ((root (make-temp-file "yeah-slog-c-" t))
         (deep (expand-file-name "a/b/c" root)))
    (unwind-protect
        (let ((yeah-data-home deep))
          (should (yeah-service-log-exit "clean: the service ended by itself"
                                         (list :sessions-open 0)))
          (should (= (length (yeah-service-log-test--records
                              (yeah-service-log-path deep)))
                     1))
          (let ((yeah-data-home nil))
            (should (null (yeah-service-log-path)))
            (should (null (yeah-service-log-exit "any")))))
      (delete-directory root t))))

(provide 'test-yeah-service-log)
;;; test-yeah-service-log.el ends here
