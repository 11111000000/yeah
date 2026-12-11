;;; check-the-doctor-names-the-memory-of-the-cgroup.el --- the doctor names the memory of the room -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can use it under the terms of the
;; Apache License, Version 2.0.

;;; Commentary:
;;
;; The cgroup of the service is shared with the rest of the
;; orchestrator: the harness bounds its own reads, and the host still
;; has one memory room.  The audit of 2026-12-11 named the limit -- the
;; doctor could not see it.  The wave of the same day gives the doctor
;; the room: it reads the cgroup of this Emacs from /proc, the memory
;; of that cgroup from the cgroup filesystem, and the report names the
;; current use, the high bound and the max.
;;
;; Three things are checked here.
;;
;; 1. A readable cgroup is named with its numbers.
;; 2. A cgroup near its high bound is an action, not an OK.
;; 3. The report of the doctor carries the section.
;;
;; The cgroup files here are FAKES: a tree under a temporary directory
;; of the same shape as the filesystem of the host.  No file of the
;; host is read.
;;
;; The control of the claim is the section taken out of the report:
;; when the doctor no longer asks for the cgroup, the third leg must
;; fail by its own search for the name.
;;
;; Exit codes: 0 -- the doctor names the memory of the cgroup; 1 -- it
;; does not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(load (expand-file-name "lib/yeah-doctor-ui.el" (yeah-check--root)) nil t)

(defun yeah-check--make-cgroup (root current high max)
  "Make a fake cgroup tree under ROOT holding CURRENT, HIGH and MAX."
  (let ((directory (expand-file-name "system.slice/paseo.service" root)))
    (make-directory directory t)
    (with-temp-file (expand-file-name "memory.current" directory)
      (insert (format "%d" current)))
    (with-temp-file (expand-file-name "memory.high" directory)
      (insert (format "%d" high)))
    (with-temp-file (expand-file-name "memory.max" directory)
      (insert (format "%d" max)))
    (with-temp-file (expand-file-name "self-cgroup" root)
      (insert "0::/system.slice/paseo.service\n"))
    root))

(defun yeah-check--with-cgroup (root thunk)
  "Run THUNK with the doctor reading the fake cgroup at ROOT."
  (let ((real-root yeah-doctor-ui-cgroup-root)
        (real-self yeah-doctor-ui-self-cgroup))
    (unwind-protect
        (progn
          (setq yeah-doctor-ui-cgroup-root root
                yeah-doctor-ui-self-cgroup
                (expand-file-name "self-cgroup" root))
          (funcall thunk))
      (setq yeah-doctor-ui-cgroup-root real-root
            yeah-doctor-ui-self-cgroup real-self))))

(let ((failures nil))
  ;; 1. a readable cgroup is named with its numbers.
  (let* ((root (make-temp-file "yeah-cgroup-ok" t)))
    (yeah-check--make-cgroup root 3147483648 5910583808 6442450944)
    (yeah-check--with-cgroup
     root
     (lambda ()
       (let ((report (yeah-doctor-ui--cgroup-report)))
         (unless (eq (plist-get report :status) :ok)
           (push (format "a room at half its bound reports %S, not ok"
                         (plist-get report :status))
                 failures))
         (unless (and (stringp (plist-get report :detail))
                      (string-match-p "paseo.service" (plist-get report :detail))
                      (string-match-p "2.9 GiB" (plist-get report :detail))
                      (string-match-p "5.5 GiB" (plist-get report :detail)))
           (push (format "the detail of the room is %S"
                         (plist-get report :detail))
                 failures)))))
    (ignore-errors (delete-directory root t)))
  ;; 2. a room near its high bound is an action.
  (let* ((root (make-temp-file "yeah-cgroup-hot" t)))
    (yeah-check--make-cgroup root 5600000000 5910583808 6442450944)
    (yeah-check--with-cgroup
     root
     (lambda ()
       (let ((report (yeah-doctor-ui--cgroup-report)))
         (unless (eq (plist-get report :status) :action)
           (push (format "a room at ninety-five percent of its bound reports %S, not an action"
                         (plist-get report :status))
                 failures))
         (unless (string-match-p "near its high bound"
                                 (or (plist-get report :action) ""))
           (push "the action of a hot room does not name the bound"
                 failures)))))
    (ignore-errors (delete-directory root t)))
  ;; 3. the report of the doctor carries the section.
  (let* ((root (make-temp-file "yeah-cgroup-report" t)))
    (yeah-check--make-cgroup root 3147483648 5910583808 6442450944)
    (yeah-check--with-cgroup
     root
     (lambda ()
       (let ((names (mapcar (lambda (check) (plist-get check :name))
                            (yeah-doctor-ui--report))))
         (unless (member "Cgroup memory" names)
           (push (format "the report of the doctor holds %S, no cgroup section"
                         names)
                 failures)))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "cgroup-doctor: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "check: the doctor names the memory of the cgroup")
    (kill-emacs 0)))

;;; check-the-doctor-names-the-memory-of-the-cgroup.el ends here
