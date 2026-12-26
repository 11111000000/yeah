;;; yeah-child.el --- one launcher of the child Emacsen -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Every road that starts a child Emacs of this kernel -- the
;; evaluation in a child, the service, the child of a placement --
;; asks this module for the program and the environment of the child.
;; A second copy of that answer is a second behaviour of the start:
;; the run of 2026-12-26 14:43 on the phone sent the child to the
;; launcher without the class path of the installed package and the
;; launcher died on «getPackageInfo returned NULL» before Emacs
;; started.
;;
;; On the port of Android the program is the launcher the package
;; ships (libandroid-emacs.so), and the launcher refuses to start
;; without the class path of the installed package: the environment
;; this module answers names it.  The package sits beside the
;; directory of the launcher's lib -- base.apk two levels above the
;; program -- so the class path is derived from where this kernel
;; runs, not configured.
;;
;; Elsewhere the child inherits the environment of this Emacs and the
;; environment answer is nil: the launcher is the binary that runs
;; this Emacs, and the roads keep their desktop behaviour.

;;; Code:

(defun yeah-child-program ()
  "Return the program that runs a child Emacs of this kernel.
The program is the one that carries this kernel: on the port of
Android that is the launcher the package ships, elsewhere the binary
that runs this Emacs."
  (expand-file-name invocation-name invocation-directory))

(defun yeah-child-environment ()
  "Return the environment strings the child of this kernel needs, or nil.
On the port of Android the launcher refuses to start without the
class path of the installed package (`EMACS_CLASS_PATH'), and the
package sits beside the directory of the launcher's lib: base.apk two
levels above the program.  Elsewhere the child inherits the
environment of this Emacs and the answer is nil."
  (when invocation-directory
    (let ((apk (expand-file-name "../../base.apk" invocation-directory)))
      (when (file-exists-p apk)
      (list (concat "EMACS_CLASS_PATH=" apk))))))

(defun yeah-child-with-environment (thunk)
  "Call THUNK with the launcher's environment bound.
The child a THUNK starts inherits `process-environment' as it is in
the call: the environment of the launcher rides only on the roads
that start a child."
  (let ((process-environment (append (yeah-child-environment)
                                     process-environment)))
    (funcall thunk)))

(provide 'yeah-child)
;;; yeah-child.el ends here
