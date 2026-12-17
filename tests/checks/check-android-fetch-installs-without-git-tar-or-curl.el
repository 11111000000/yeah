;;; check-android-fetch-installs-without-git-tar-or-curl.el --- the android fetch installs bare -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The claim android-fetch-installs-without-git-tar-or-curl: a bare
;; Emacs whose PATH carries no git, tar or curl fetches every pinned
;; file of install/yeah-android-fetch.el, and the installed tree
;; requires gptel, compat, transient and yeah.
;;
;; The check is hermetic on purpose: the bases are file:// fixtures
;; built in a temporary directory -- the real lib/*.el for the yeah
;; package, one feature stub per pinned file for gptel and compat, and
;; a stub of transient that carries the one macro the kernel needs at
;; load time (`transient-define-prefix', lib/yeah-journal.el:24).  The
;; stub is a stand for the real pinned package; when the kernel starts
;; to need another transient form at load time, the load step fails and
;; names the new dependency.  The TLS of the built-in HTTP is NOT this
;; claim: it is a probe of the device
;; (docs/ANDROID-ATTACHED-RUN.md §6).
;;
;; Four children, one purpose each:
;; 1. the pinned list of yeah is the lib/ of this tree -- a stale list
;;    is a pin of files that no longer exist;
;; 2. the fetch runs twice into one root (the overwrite is the
;;    idempotence) and the tree holds one file per pin, with the init
;;    snippet beside it;
;; 3. the load requires gptel, compat, transient and yeah clean;
;; 4. the negative tail removes a pinned file from the fixtures and
;;    demands failure -- an installer that swallows a missing file
;;    passes nothing.
;;
;; Exit codes: 0 -- pass; 1 -- fail; 2 -- blocked (the PATH scrub of
;; the child failed, so the premise of the claim does not hold).

;;; Code:

(require 'cl-lib)

(defvar android-fetch-check--failures nil
  "The failures this check found.")

(defvar android-fetch-check--child-output nil
  "The output of the last child this check ran.")

(defconst android-fetch-check--repo-root
  (file-name-as-directory
   (or (locate-dominating-file default-directory "spec.json")
       default-directory))
  "The root of the repository this check runs against.")

(defconst android-fetch-check--installer
  (expand-file-name "install/yeah-android-fetch.el"
                    android-fetch-check--repo-root)
  "The subject of the claim.")

(load android-fetch-check--installer nil t)

(defun android-fetch-check--fail (format-string &rest args)
  (push (apply #'format format-string args) android-fetch-check--failures))

(defun android-fetch-check--package (id)
  "Return the pinned package whose id is ID."
  (cl-find id yeah-android-fetch--packages
           :key (lambda (pkg) (cdr (assq 'id pkg)))
           :test #'equal))

(defun android-fetch-check--child (bin args)
  "Run a child Emacs whose PATH carries only BIN, with ARGS.
Return the exit code; the output lands in
`android-fetch-check--child-output'."
  (let ((process-environment (cons (format "PATH=%s" bin)
                                   (copy-sequence process-environment)))
        (buffer (generate-new-buffer " *android-fetch-child*"))
        rc)
    (unwind-protect
        (progn
          (setq rc (apply #'call-process
                          (concat invocation-directory invocation-name)
                          nil buffer nil "-Q" "--batch" args))
          (setq android-fetch-check--child-output
                (with-current-buffer buffer (buffer-string)))
          rc)
      (kill-buffer buffer))))

(defun android-fetch-check--fetch-eval (fix target)
  "Return the eval string that fetches the fixtures FIX into TARGET."
  (format
   "(progn
      (setq yeah-android-fetch--base-alist
            '((\"yeah\" . \"file://%s/yeah\")
              (\"gptel\" . \"file://%s/gptel\")
              (\"compat\" . \"file://%s/compat\")
              (\"transient\" . \"file://%s/transient/lisp\")))
      (setq yeah-android-fetch-root %S)
      (when (or (executable-find \"git\")
                (executable-find \"tar\")
                (executable-find \"curl\"))
        (kill-emacs 2))
      (yeah-android-fetch-install %S))"
   fix fix fix fix target target))

;; 1. The pinned list of the yeah package is the lib/ of this tree.
(let* ((pinned (mapcar #'file-name-nondirectory
                       (cdr (assq 'files
                                  (android-fetch-check--package "yeah")))))
       (actual (directory-files
                (expand-file-name "lib" android-fetch-check--repo-root)
                nil "\\.el\\'"))
       (missing (cl-set-difference actual pinned :test #'equal))
       (extra (cl-set-difference pinned actual :test #'equal)))
  (when missing
    (android-fetch-check--fail "lib files absent from the pinned list: %S" missing))
  (when extra
    (android-fetch-check--fail "pinned files absent from lib/: %S" extra)))

(let* ((fix (file-name-as-directory
             (make-temp-file "yeah-android-fetch-fix-" t)))
       (bin (file-name-as-directory
             (make-temp-file "yeah-android-fetch-bin-" t)))
       (target (file-name-as-directory
                (make-temp-file "yeah-android-fetch-target-" t)))
       (target-2 (file-name-as-directory
                  (make-temp-file "yeah-android-fetch-neg-" t)))
       (fetch (android-fetch-check--fetch-eval fix target))
       (fetch-2 (android-fetch-check--fetch-eval fix target-2))
       (load-args
        (append
         (cl-loop for dir in '("yeah" "gptel" "compat" "transient")
                  append (list "-L" (expand-file-name dir target)))
         (list "--eval"
               "(progn (require 'gptel) (require 'compat) \
(require 'transient) (require 'yeah) \
(message \"android-fetch-load-ok\"))"))))
  (unwind-protect
      (progn
        ;; The fixtures.  The yeah package is the real lib of this tree;
        ;; gptel and compat get a feature stub per pinned file; the
        ;; transient stub carries the one macro of it the kernel needs
        ;; at load time.
        (make-directory (expand-file-name "yeah/lib" fix) t)
        (dolist (file (directory-files
                       (expand-file-name "lib" android-fetch-check--repo-root)
                       t "\\.el\\'"))
          (copy-file file (expand-file-name
                           (file-name-nondirectory file)
                           (expand-file-name "yeah/lib" fix))))
        (make-directory (expand-file-name "gptel" fix) t)
        (dolist (file (cdr (assq 'files (android-fetch-check--package "gptel"))))
          (write-region "(provide 'gptel)\n" nil
                        (expand-file-name file (expand-file-name "gptel" fix))))
        (make-directory (expand-file-name "compat" fix) t)
        (dolist (file (cdr (assq 'files (android-fetch-check--package "compat"))))
          (write-region "(provide 'compat)\n" nil
                        (expand-file-name file (expand-file-name "compat" fix))))
        (make-directory (expand-file-name "transient/lisp" fix) t)
        (write-region "(defmacro transient-define-prefix (&rest _args) nil)\n(provide 'transient)\n"
                      nil (expand-file-name "transient/lisp/transient.el" fix))
        ;; The child PATH carries only Emacs: git, tar and curl are gone.
        (make-symbolic-link (concat invocation-directory invocation-name)
                            (expand-file-name "emacs" bin))
        ;; 2. The fetch, twice into one root: the overwrite is the
        ;; idempotence of the installer.
        (dotimes (pass 2)
          (let ((rc (android-fetch-check--child
                     bin (list "-l" android-fetch-check--installer
                               "--eval" fetch))))
            (cond
             ((= rc 2)
              (android-fetch-check--fail
               "the PATH scrub failed: the child still sees git, tar or curl"))
             ((/= rc 0)
              (android-fetch-check--fail
               "the fetch failed (pass %d): %s" pass
               android-fetch-check--child-output)))))
        (let* ((files (delete (expand-file-name "init-android.el" target)
                              (directory-files-recursively target "\\.el\\'")))
               (want (cl-loop for pkg in yeah-android-fetch--packages
                              sum (length (cdr (assq 'files pkg))))))
          (unless (= (length files) want)
            (android-fetch-check--fail
             "the installed tree holds %d file(s), the pin names %d"
             (length files) want))
          (unless (file-exists-p
                   (expand-file-name "init-android.el" target))
            (android-fetch-check--fail
             "the fetch wrote no init-android.el beside the tree"))
          (let ((generated (with-temp-buffer
                             (insert-file-contents
                              (expand-file-name "init-android.el" target))
                             (buffer-string))))
            (unless (and (string-match-p "loaddefs-generate" generated)
                         (string-match-p "gptel-autoloads" generated))
              (android-fetch-check--fail
               "the generated init-android.el does not wire the gptel autoloads: gptel-make-openai and gptel-request stay void in a raw layout"))))
        ;; 3. The installed tree loads.
        (let ((rc (android-fetch-check--child bin load-args)))
          (when (/= rc 0)
            (android-fetch-check--fail
             "the installed tree does not load: %s"
             android-fetch-check--child-output))
          (unless (string-match-p "android-fetch-load-ok"
                                  android-fetch-check--child-output)
            (android-fetch-check--fail
             "the load child gave no load-ok line: %s"
             android-fetch-check--child-output)))
        ;; 4. The negative tail: a pinned file gone, and the installer
        ;; must answer failure instead of a false success.
        (delete-file (expand-file-name "yeah/lib/yeah.el" fix))
        (let ((rc (android-fetch-check--child
                   bin (list "-l" android-fetch-check--installer
                             "--eval" fetch-2))))
          (when (zerop rc)
            (android-fetch-check--fail
             "the installer answered success with a pinned file gone"))))
    (dolist (dir (list fix bin target target-2))
      (ignore-errors (delete-directory dir t)))))

(dolist (failure (nreverse android-fetch-check--failures))
  (message "android-fetch: %s" failure))
(if android-fetch-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-android-fetch-installs-without-git-tar-or-curl.el ends here
