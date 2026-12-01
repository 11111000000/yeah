;;; check-the-refactor-module-names-the-root-of-the-project.el --- the root of the project -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The refactoring module asks the project for the root of it.  The function
;; that names the root of a project is `project-root'; `project-roots' is the
;; obsolete list of the roots of a project, and the byte-compiler of Emacs
;; warns about it.  That warning refutes the standing claim
;; `lib-byte-compiles-clean' whenever `project' happens to be loaded before
;; the module is compiled -- and the order of the files of lib/ is the order
;; of the locale of the shell that runs the gate (the live run of 2026-12-01
;; saw the warning, the same command in another locale saw none).
;;
;; The check says three things about the module:
;;
;;   1. the byte-compilation of the module reports no warning about an
;;      obsolete function, and the case that the order of the files decides
;;      is the case that is checked: `project' is loaded before the
;;      compilation, and the compilation happens on a copy of the module, so
;;      the tree of the person keeps no bytecode;
;;   2. the module asks the project for the root of it (`project-root') and
;;      does not call the obsolete `project-roots';
;;   3. the scope of the refactoring is the root that the project named.
;;
;; The control of the claim puts the obsolete call back:
;;
;;   sed -i 's|(project-root project)|(car (project-roots project))|' lib/yeah-refactor.el
;;
;; and the check then fails by its own assertion.
;;
;; Exit codes: 0 -- the module names the root of the project; 1 -- it does
;; not.

;;; Code:

(require 'cl-lib)
(require 'project)

(defun yeah-check--root ()
  "Return the root of the repository of the check.
The root is the directory that holds the entry point of the repository: the
check walks up from the file of itself until it finds it."
  (let ((dir (file-name-directory
              (expand-file-name (or load-file-name buffer-file-name)))))
    (while (and (not (file-exists-p (expand-file-name "AGENTS.md" dir)))
                (not (equal dir (directory-file-name dir))))
      (setq dir (file-name-directory (directory-file-name dir))))
    dir))

(defun yeah-check--module ()
  "Return the path of the refactoring module of the repository."
  (expand-file-name "lib/yeah-refactor.el" (yeah-check--root)))

(defun yeah-check--warnings-of-the-compilation ()
  "Return the warnings that the byte-compilation of the module reports.
The compilation happens on a copy of the module in a directory of its own:
the tree of the person keeps no bytecode, and the copy is compiled with
`project' loaded, which is the case that the order of the files of lib/
decides."
  (let ((warnings nil)
        (dir (make-temp-file "yeah-refactor-compile" t)))
    (copy-file (yeah-check--module)
               (expand-file-name "yeah-refactor.el" dir))
    (cl-letf (((symbol-function 'display-warning)
               (lambda (_type message &rest _args)
                 (push (format "%s" message) warnings))))
      (byte-compile-file (expand-file-name "yeah-refactor.el" dir)))
    warnings))

(defun yeah-check--scope-of-the-module ()
  "Return the root of the scope that the module names and the calls it made.
The project is a stub: the module must ask the project for the root of it
and use the answer, and it must not reach for the obsolete list of the
roots."
  (load-file (yeah-check--module))
  (let ((calls nil))
    (cl-letf (((symbol-function 'project-current)
               (lambda (&rest _args) 'the-project))
              ((symbol-function 'project-root)
               (lambda (project)
                 (push (list 'project-root project) calls)
                 "/the/root/of/the/project"))
              ((symbol-function 'project-roots)
               (lambda (project)
                 (push (list 'project-roots project) calls)
                 (list "/the/root/of/the/project"))))
      (cons (yeah-refactor--scope-root "/a/file.el" nil)
            (nreverse calls)))))

(let ((failures nil)
      (warnings (yeah-check--warnings-of-the-compilation))
      (scope (yeah-check--scope-of-the-module)))
  (dolist (warning warnings)
    (when (string-match-p "obsolete" warning)
      (push (format "the byte-compilation of the module reports a warning about an obsolete function: %s"
                    warning)
            failures)))
  (when (cl-find "project-roots" warnings :test #'string-match-p)
    (push "the byte-compilation of the module reports the function project-roots" failures))
  (let ((root (car scope))
        (calls (cdr scope)))
    (unless (equal root "/the/root/of/the/project")
      (push (format "the scope of the refactoring is %S and not the root that the project named"
                    root)
            failures))
    (unless (cl-find-if (lambda (call) (eq 'project-root (car call))) calls)
      (push "the module does not ask the project for the root of it" failures))
    (when (cl-find-if (lambda (call) (eq 'project-roots (car call))) calls)
      (push "the module calls the obsolete project-roots" failures)))
  (dolist (failure failures)
    (message "refactor: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-refactor-module-names-the-root-of-the-project.el ends here
