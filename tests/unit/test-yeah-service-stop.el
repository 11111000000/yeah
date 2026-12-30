;;; test-yeah-service-stop.el --- the stop drains a live turn and gives the hook its grace -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-30 lost a finished turn to a stop that
;; killed the service while a client was connected: the SIGKILL arrived
;; two seconds after the SIGTERM, before the kill-emacs-hook could write
;; the aborted turn-end and the service-exit.  The stop now waits for a
;; live turn to settle, refuses to kill it when it does not, and gives
;; the hook fifteen seconds to write the records.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-service)

(defun yeah-service-stop-test--journal (root)
  "Return the journal path of a session with an unclosed turn under ROOT."
  (let* ((project (expand-file-name
                   "projects/0123456789abcdef/sessions"
                   (file-name-as-directory root)))
         (file (expand-file-name "session-stop.jsonl" project)))
    (make-directory project t)
    (with-temp-buffer
      (insert "{\"type\":\"turn-start\",\"turn_id\":\"turn-stop-1\"}\n")
      (write-region (point-min) (point-max) file nil 'no-message))
    file))

(ert-deftest yeah-service-live-turns-sees-an-unclosed-turn ()
  "A journal whose last turn has no turn-end is live; a closed one is not."
  (let* ((root (make-temp-file "yeah-stop-live-" t))
         (file (yeah-service-stop-test--journal root))
         (yeah-data-home root))
    (unwind-protect
        (progn
          (should (yeah-service--live-turns))
          (with-temp-buffer
            (insert "{\"type\":\"turn-end\",\"turn_id\":\"turn-stop-1\"}\n")
            (write-region (point-min) (point-max) file nil 'no-message))
          (should-not (yeah-service--live-turns)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-service-stop-refuses-a-live-turn-and-force-kills ()
  "A stop with a live turn refuses; force stops the service."
  (let* ((root (make-temp-file "yeah-stop-refuse-" t))
         (socket-dir (make-temp-file "yeah-stop-socket-" t))
         (yeah-data-home root)
         (yeah-service-stop-drain-timeout 0.2)
         (process (make-process
                   :name "yeah-service-stop-test"
                   :command '("sleep" "30")
                   :noquery t))
         (yeah-service--processes (make-hash-table :test 'equal)))
    (puthash "test-stop" process yeah-service--processes)
    (yeah-service-stop-test--journal root)
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-service--socket-directory)
                   (lambda () socket-dir)))
          (let ((data (should-error (yeah-service-stop "test-stop")
                                    :type 'user-error)))
            (should (string-match-p "live turn"
                                    (error-message-string data))))
          (should (process-live-p process))
          (let ((yeah-service-stop-force t))
            (should (yeah-service-stop "test-stop")))
          (should-not (process-live-p process)))
      (when (process-live-p process)
        (delete-process process))
      (ignore-errors (delete-directory root t))
      (ignore-errors (delete-directory socket-dir t)))))

(ert-deftest yeah-service-stop-gives-the-kill-emacs-hook-its-grace ()
  "The stop waits for the hook of the service before it returns.
A hook that sleeps two seconds and writes a file must finish before the
stop answers: the two-second SIGKILL of the old stop lost the records."
  (let* ((root (make-temp-file "yeah-stop-hook-" t))
         (socket-dir (make-temp-file "yeah-stop-hook-socket-" t))
         (hook-file (expand-file-name "hook-ran.txt" root))
         (emacs-bin (or (executable-find "emacs") "emacs"))
         (process (make-process
                   :name "yeah-service-stop-hook"
                   :command (list emacs-bin "-Q" "--batch" "--eval"
                                  (format "(progn (add-hook 'kill-emacs-hook (lambda () (sleep-for 2) (with-temp-buffer (insert \"hook\") (write-region (point-min) (point-max) %S)))) (sleep-for 60))"
                                          hook-file))
                   :noquery t))
         (yeah-service--processes (make-hash-table :test 'equal))
         (yeah-service-stop-force t)
         (yeah-service-stop-timeout 10))
    (puthash "test-hook" process yeah-service--processes)
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-service--socket-directory)
                   (lambda () socket-dir)))
          ;; Give the child a moment to reach its sleep, so the stop
          ;; sees a live process rather than a process that has not
          ;; started yet.
          (sit-for 0.3)
          (should (process-live-p process))
          (yeah-service-stop "test-hook")
          (should-not (process-live-p process))
          (should (file-exists-p hook-file))
          (with-temp-buffer
            (insert-file-contents hook-file)
            (should (equal "hook" (buffer-string)))))
      (when (process-live-p process)
        (delete-process process))
      (ignore-errors (delete-directory root t))
      (ignore-errors (delete-directory socket-dir t)))))

(provide 'test-yeah-service-stop)
;;; test-yeah-service-stop.el ends here
