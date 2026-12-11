;;; check-a-session-names-the-kernel-that-served-it.el --- the journal names its kernel -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The reading of 2026-12-11 (session-2-e8ed40) could not prove which
;; kernel served the session: neither the header nor any record names
;; the code, and the review had to reconstruct the service timeline
;; from service-exit records and merge times.  A journal that names its
;; kernel turns that archaeology into a fact.
;;
;; Since wave i74 every session the service registers is stamped with
;; the digest of the `lib/' code the process serves, computed once per
;; process; a re-registration by the same kernel writes no second
;; stamp.
;;
;; Exit codes: 0 -- the journal names its kernel; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-acp)
(require 'yeah-product)
(require 'yeah-session)

(defun yeah-check--kernel-digest ()
  "Return the digest of the kernel, computed independently of the kernel.
The algorithm is the one the claim names: every `yeah-*.el' file of the
directory `yeah-acp' was loaded from, in sorted order, one sha256."
  (let* ((directory (file-name-directory (locate-library "yeah-acp")))
         (files (sort (file-expand-wildcards
                       (expand-file-name "yeah-*.el" directory))
                      #'string<)))
    (with-temp-buffer
      (dolist (file files)
        (insert-file-contents file)
        (goto-char (point-max)))
      (secure-hash 'sha256 (buffer-string)))))

(defun yeah-check--kernel-records (session)
  "Return the kernel records of SESSION."
  (cl-remove-if-not
   (lambda (record)
     (equal "kernel" (plist-get record :type)))
   (yeah-session-records session)))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-kernel-stamp" t))
         (expected (yeah-check--kernel-digest))
         (answer nil)
         (session-id nil)
         (state nil)
         (session nil))
    ;; A fresh process stamp and a fresh session table: the check owns
    ;; its registry the way every check owns its configuration.
    (setq yeah-acp--kernel-stamp nil)
    (clrhash yeah-acp--sessions)
    (let ((yeah-data-home root))
      (condition-case err
          (setq answer (yeah-acp-session-new (list :cwd root)))
        (error
         (push (format "a session could not be opened: %S"
                       (error-message-string err))
               failures)))
      (setq session-id (plist-get answer :sessionId)
            state (gethash session-id yeah-acp--sessions)
            session (plist-get state :session))
      (let ((records (and session (yeah-check--kernel-records session))))
        (unless (= 1 (length records))
          (push (format "the journal holds %d kernel records, not one"
                        (length records))
                failures))
        (let ((record (car records)))
          (unless (and record (equal expected (plist-get record :digest)))
            (push "the kernel record does not hold the digest of the lib"
                  failures))
          (unless (and record
                       (stringp (plist-get record :source))
                       (file-directory-p (plist-get record :source)))
            (push "the kernel record does not name a directory it came from"
                  failures)))
        ;; A load of the same session by the same kernel writes no second
        ;; stamp: the reader reads the registration that changed it.
        (when session
          (condition-case err
              (yeah-acp-session-load
               (list :cwd root :sessionId session-id))
            (error
             (push (format "the session could not be loaded: %S"
                           (error-message-string err))
                   failures)))
          (let ((after (yeah-check--kernel-records session)))
            (unless (= 1 (length after))
              (push (format "the same kernel stamped the session %d times"
                            (length after))
                    failures))))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "kernel-stamp: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-session-names-the-kernel-that-served-it.el ends here.
