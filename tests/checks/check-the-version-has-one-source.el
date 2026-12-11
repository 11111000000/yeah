;;; check-the-version-has-one-source.el --- the version has one source -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The version of the kernel lives in four files: the VERSION file,
;; the header of lib/yeah.el, the README and the site.  The tag
;; v0.11.0 bumped none of them, and the files and the tags disagree:
;; a model asked to release a tag spent nine minutes on the
;; archaeology of the contradiction (session-2-18cb68, 2026-12-11)
;; and never released it.
;;
;; Since wave i77 the VERSION file is the one source: scripts/dev
;; version prints it, the header of lib/yeah.el carries it, and the
;; newest version of the README and of the site is it.  Older
;; mentions in the README are history; nothing in any of the files
;; may be newer than the source.
;;
;; Exit codes: 0 -- every place agrees; 1 -- one of them does not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--text (path)
  "Return the text of PATH, or nil when it cannot be read."
  (when (file-readable-p path)
    (with-temp-buffer
      (insert-file-contents path)
      (buffer-string))))

(defun yeah-check--source ()
  "Return the version the VERSION file names, with spaces gone."
  (let ((text (yeah-check--text (expand-file-name "VERSION" (yeah-check--root)))))
    (and text (string-trim text))))

(defun yeah-check--versions-in (text)
  "Return the version-shaped strings of TEXT, in the order they appear."
  (when (stringp text)
    (save-match-data
      (let ((versions nil)
            (index 0))
        (while (string-match "[0-9]+\\.[0-9]+\\.[0-9]+" text index)
          (push (match-string 0 text) versions)
          (setq index (match-end 0)))
        (nreverse versions)))))

(defun yeah-check--newest (versions)
  "Return the newest of VERSIONS by the order of Emacs."
  (when versions
    (let ((newest (car versions)))
      (dolist (version (cdr versions))
        (when (version-list-< (version-to-list newest)
                              (version-to-list version))
          (setq newest version)))
      newest)))

(defun yeah-check--header-version ()
  "Return the version the header of lib/yeah.el names."
  (let ((text (yeah-check--text
               (expand-file-name "lib/yeah.el" (yeah-check--root)))))
    (and text
         (save-match-data
           (when (string-match "^;; Version:[ \t]*\\(.+\\)$" text)
             (string-trim (match-string 1 text)))))))

(defun yeah-check--script-version ()
  "Return the version scripts/dev prints, or nil when it fails."
  (with-temp-buffer
    (let ((status (call-process
                   "sh" nil t nil "-c"
                   (format "cd %s && ./scripts/dev version"
                           (shell-quote-argument (yeah-check--root))))))
      (if (zerop status)
          (string-trim (buffer-string))
        nil))))

(let ((failures nil))
  (let* ((source (yeah-check--source))
         (root (yeah-check--root))
         (readme (yeah-check--text (expand-file-name "README.md" root)))
         (site (yeah-check--text (expand-file-name "site/index.html" root)))
         (readme-versions (yeah-check--versions-in readme))
         (site-versions (yeah-check--versions-in site))
         (header (yeah-check--header-version))
         (script (yeah-check--script-version)))
    (unless (and source (string-match-p "^[0-9]+\\.[0-9]+\\.[0-9]+$" source))
      (push "the VERSION file names no version" failures))
    (unless (equal header source)
      (push (format "the header of lib/yeah.el says %S, the source says %S"
                    header source)
            failures))
    (unless (equal script source)
      (push (format "scripts/dev version prints %S, the source says %S"
                    script source)
            failures))
    (unless (and (member source readme-versions)
                 (equal source (yeah-check--newest readme-versions)))
      (push (format "the README does not carry the source %S as its newest version"
                    source)
            failures))
    (unless (and (member source site-versions)
                 (equal source (yeah-check--newest site-versions)))
      (push (format "the site does not carry the source %S as its newest version"
                    source)
            failures)))
  (dolist (failure failures)
    (message "version-source: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-version-has-one-source.el ends here.
