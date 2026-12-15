;;; test-yeah-session-orphan.el --- the word the next start says -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The service of 2026-12-08 10:59 died with three tool calls pending,
;; and the journal of its last turn ended with no terminal record: a
;; reader had to guess whether the run was alive.  The sweep marks the
;; journals the service left behind, and the service writes its exit.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-events)
(require 'yeah-acp)

(defun yeah-session-orphan-test--write (path content)
  "Write CONTENT to PATH and make it look five minutes old."
  (let ((coding-system-for-write 'utf-8))
    (with-temp-file path (insert content)))
  (set-file-times path (- (float-time) (+ yeah-session-orphan-age 60))))

(ert-deftest yeah-session-sweep-marks-a-dead-turn ()
  (let* ((root (make-temp-file "yeah-sweep-" t))
         (id "session-2-deadbeef")
         (file (expand-file-name (concat id ".jsonl") (expand-file-name "sessions" root)))
         (now (format-time-string "%Y-%m-%dT%H:%M:%S%z")))
    (make-directory (file-name-directory file) t)
    (yeah-session-orphan-test--write
     file
     (concat "{\"type\":\"header\",\"schema_version\":1,\"id\":0,\"timestamp\":\"" now "\",\"session_id\":\"" id "\",\"journal_path\":\"" file "\",\"cwd\":\"/tmp\"}\n"
             "{\"type\":\"turn-end\",\"schema_version\":1,\"id\":1,\"timestamp\":\"" now "\",\"turn_id\":\"t1\",\"state\":\"completed\"}\n"))
    ;; A completed turn needs no word: the sweep must leave it alone.
    (should (null (yeah-session-sweep-orphaned root)))
    (yeah-session-orphan-test--write
     file
     (concat "{\"type\":\"header\",\"schema_version\":1,\"id\":0,\"timestamp\":\"" now "\",\"session_id\":\"" id "\",\"journal_path\":\"" file "\",\"cwd\":\"/tmp\"}\n"
             "{\"type\":\"tool-request\",\"schema_version\":1,\"id\":1,\"timestamp\":\"" now "\",\"tool\":\"bash\",\"args\":\"(\\\"./scripts/dev gate-fast\\\" 900)\"}\n"
             "{\"type\":\"permission-decision\",\"schema_version\":1,\"id\":2,\"timestamp\":\"" now "\",\"action\":\"bash\",\"resource\":\"./scripts/dev gate-fast\",\"effect\":\"allow\"}\n"))
    (let ((marked (yeah-session-sweep-orphaned root)))
      (should (equal marked (list file)))
      (with-temp-buffer
        (insert-file-contents file)
        (goto-char (point-max))
        (forward-line -1)
        (let ((record (json-parse-string
                       (buffer-substring-no-properties (line-beginning-position) (line-end-position))
                       :object-type 'plist)))
          (should (equal (plist-get record :type) "session-orphaned"))
          (should (equal (plist-get record :last-type) "permission-decision"))
          (should (equal (plist-get record :id) 3)))))))

(ert-deftest yeah-session-sweep-leaves-a-fresh-journal-alone ()
  (let* ((root (make-temp-file "yeah-sweep-fresh-" t))
         (id "session-2-freshface")
         (file (expand-file-name (concat id ".jsonl") (expand-file-name "sessions" root)))
         (now (format-time-string "%Y-%m-%dT%H:%M:%S%z")))
    (make-directory (file-name-directory file) t)
    (yeah-session-orphan-test--write
     file
     (concat "{\"type\":\"header\",\"schema_version\":1,\"id\":0,\"timestamp\":\"" now
             "\",\"session_id\":\"" id "\"}\n"))
    ;; The same journal, but written right now: a live service owns it.
    (let ((coding-system-for-write 'utf-8))
      (with-temp-file file
        (insert "{\"type\":\"header\",\"schema_version\":1,\"id\":0,\"timestamp\":\"" now "\",\"session_id\":\"" id "\"}\n")))
    (should (null (yeah-session-sweep-orphaned root)))))

(ert-deftest yeah-session-service-exit-is-in-the-vocabulary ()
  (should (yeah-events-spec "service-exit"))
  (should (yeah-events-spec "session-orphaned"))
  (should (yeah-events-spec "turn-orphaned")))

(ert-deftest yeah-acp-announce-exit-writes-once ()
  (let* ((root (make-temp-file "yeah-exit-" t))
         (session (yeah-session-open "session-2-exitdemo" root)))
    (unwind-protect
        (let ((yeah-data-home root))
          (puthash "conn-1" (list :session session) yeah-acp--sessions)
          (yeah-acp--announce-exit "the service stopped")
          (yeah-acp--announce-exit "the service stopped again")
          (let* ((lines (split-string
                         (with-temp-buffer (insert-file-contents (plist-get session :path))
                                           (buffer-string))
                         "\n" t))
                 (records (mapcar #'yeah-session--parse-line lines))
                 (exits (cl-remove-if-not
                         (lambda (r) (equal (plist-get r :type) "service-exit"))
                         records)))
            (should (= (length exits) 1))
            (should (equal (plist-get (car exits) :reason) "the service stopped")))
          ;; A reset service may write its exit again.
          (yeah-acp--reset-for-test)
          (puthash "conn-2" (list :session session) yeah-acp--sessions)
          (yeah-acp--announce-exit "again")
          (let* ((lines (split-string
                         (with-temp-buffer (insert-file-contents (plist-get session :path))
                                           (buffer-string))
                         "\n" t))
                 (records (mapcar #'yeah-session--parse-line lines))
                 (exits (cl-remove-if-not
                         (lambda (r) (equal (plist-get r :type) "service-exit"))
                         records)))
            (should (= (length exits) 2))))
      (yeah-acp--reset-for-test)
      (delete-directory root t))))

(provide 'test-yeah-session-orphan)
;;; test-yeah-session-orphan.el ends here
