;;; test-yeah-service-stop.el --- a stop ends the service Emacs -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; A stop that only forgets a process leaves a service Emacs behind:
;; the person then has no way to be rid of Yeah short of restarting
;; Emacs.  The stop ends the process of the service, whether this Emacs
;; remembers it or not, and a stop of a name nobody serves sweeps the
;; files the name left behind.

;;; Code:

(require 'ert)
(require 'yeah-service)

(ert-deftest yeah-service-pid-alive-p-knows-a-zombie-is-dead ()
  (should (yeah-service--pid-alive-p (emacs-pid)))
  (should-not (yeah-service--pid-alive-p nil))
  (should-not (yeah-service--pid-alive-p 0))
  ;; a pid nobody holds: no process on this machine owns it
  (should-not (yeah-service--pid-alive-p 4000000)))

(ert-deftest yeah-service-stop-ends-the-service-emacs-it-remembers ()
  (let* ((data-home (make-temp-file "yeah-stop-remembered" t))
         (name (format "unit-stop-%d" (emacs-pid)))
         (service (yeah-service-start
                   name nil data-home
                   "#'(lambda (prompt callback) (funcall callback \"ok\"))")))
    (unwind-protect
        (progn
          (should (process-live-p service))
          (should (yeah-service-connect name 6))
          (yeah-service-stop name)
          (should-not (process-live-p service))
          (should-not (yeah-service--pid-alive-p (process-id service)))
          (should-not (file-exists-p (yeah-service-socket-path name))))
      (when (process-live-p service)
        (delete-process service))
      (ignore-errors (delete-directory data-home t)))))

(ert-deftest yeah-service-stop-ends-a-service-this-emacs-does-not-remember ()
  (let* ((data-home (make-temp-file "yeah-stop-forgotten" t))
         (name (format "unit-forgot-%d" (emacs-pid)))
         (service (yeah-service-start
                   name nil data-home
                   "#'(lambda (prompt callback) (funcall callback \"ok\"))")))
    (unwind-protect
        (progn
          (should (process-live-p service))
          ;; the service of an earlier Emacs is one this process does
          ;; not remember: the stop finds it through its command line
          (clrhash yeah-service--processes)
          (yeah-service-stop name)
          (should-not (yeah-service--pid-alive-p (process-id service)))
          (should-not (file-exists-p (yeah-service-socket-path name))))
      (when (process-live-p service)
        (delete-process service))
      (ignore-errors (delete-directory data-home t)))))

(ert-deftest yeah-service-stop-sweeps-the-files-of-a-name-nobody-serves ()
  (let* ((dir (make-temp-file "yeah-stop-sweep" t))
         (socket (expand-file-name "yeah-service-swept.sock" dir))
         (port-file (concat socket ".port")))
    (unwind-protect
        (progn
          (with-temp-file socket (insert ""))
          (with-temp-file port-file (insert "0"))
          ;; the stop of a name whose socket sits in the directory of
          ;; the running services sweeps the socket and its port file
          (let* ((real-dir (yeah-service--socket-directory))
                 (socket-name (file-name-nondirectory socket)))
            (copy-file socket (expand-file-name socket-name real-dir) t)
            (copy-file port-file
                       (expand-file-name (concat socket-name ".port") real-dir)
                       t)
            (yeah-service-stop "swept")
            (should-not (file-exists-p
                         (expand-file-name socket-name real-dir)))
            (should-not (file-exists-p
                         (expand-file-name (concat socket-name ".port")
                                           real-dir)))))
      (ignore-errors (delete-directory dir t)))))

;;; test-yeah-service-stop.el ends here
