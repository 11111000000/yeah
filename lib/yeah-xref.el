;;; yeah-xref.el --- the definitions of the kernel, walked like code -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A session that develops Yeah walks the code of Yeah: it asks where a
;; symbol is defined and reads the definition.  Until this tool the
;; answer was a grep for the defun -- a search of the text, blind to
;; what a definition is.  Emacs has the index of its own code: the
;; backend of `xref' knows the file of a loaded symbol from the history
;; of the loads.  This tool asks the backend for the files and reads
;; each file for the line that carries the definition -- an answer of
;; file:line, exact, in both themes of the truth: the loaded symbol and
;; the symbol that only lives in the source (the fallback reads the
;; lib/ of the project).
;;
;; The tool reads and never writes.

;;; Code:

(require 'cl-lib)
(require 'xref)
(require 'yeah-result)

(defun yeah-xref--definition-line (file name)
  "Return the 1-based line of the definition of NAME in FILE, or nil.
A definition is a `defun', `defmacro', `defvar', `defconst',
`defcustom', `defgroup', `cl-defun' or `cl-defstruct' of NAME."
  (with-temp-buffer
    (let ((coding-system-for-read 'utf-8-unix))
      (insert-file-contents file))
    (goto-char (point-min))
    (let ((case-fold-search nil))
      (when (re-search-forward
             (format "^(\\(?:defun\\|defmacro\\|defvar\\|defconst\\|defcustom\\|defgroup\\|cl-defun\\|cl-defstruct\\)[ \t\n]+%s\\_>"
                     (regexp-quote name))
             nil t)
        (line-number-at-pos (match-beginning 0))))))

(defun yeah-xref--files-of-symbol (name)
  "Return the files the xref backend names for the symbol NAME."
  (let ((files nil))
    (dolist (item (ignore-errors
                    (xref-backend-definitions 'elisp (intern name))))
      (let* ((loc (xref-item-location item))
             (file (ignore-errors (xref-location-group loc))))
        (when (and (stringp file) (file-exists-p file))
          (push file files))))
    (nreverse (delete-dups files))))

(defun yeah-xref--source-files ()
  "Return the Elisp files of the lib/ of the project, if there is one."
  (let ((dir (locate-dominating-file default-directory "lib/")))
    (when dir
      (directory-files (expand-file-name "lib" dir) t "\\.el\\'"))))

(defun yeah-xref-definitions-tool (&optional name)
  "Return where the symbol NAME is defined, as file:line.
The files come from the index of the loaded code (`xref'); a symbol
that is not loaded is looked for in the lib/ of the project.  A name
that is defined nowhere is a failed result and not a success."
  (unless (and (stringp name) (> (length name) 0))
    (signal 'user-error
            (list "xref-definitions: name must be a nonempty string")))
  (let* ((files (yeah-xref--files-of-symbol name))
         (files (or files (yeah-xref--source-files)))
         (definitions nil))
    (dolist (file files)
      (let ((line (yeah-xref--definition-line file name)))
        (when line
          (push (list :file file :line line) definitions))))
    (setq definitions (nreverse definitions))
    (if definitions
        (let ((text (mapconcat
                     (lambda (d)
                       (format "%s:%d" (plist-get d :file) (plist-get d :line)))
                     definitions "\n")))
          (yeah-result-ok
           (format "%s is defined at:\n%s" name text)
           (list :definitions definitions)))
      (yeah-result-error
       (format "xref-definitions: no definitions found for %S" name)))))

(defun yeah-xref-tools ()
  "Return the tool specifications of the definitions lookup."
  (list
   (list :name "xref-definitions"
         :description
         "Find where a symbol of the kernel is defined: a function, variable or face by its name, answered as file:line. The index of the loaded code answers first; a symbol that is not loaded is looked for in the lib/ of the project. Walk the code like a developer instead of grepping for defuns."
         :input (list (list :name "name" :type 'string))
         :kind "search"
         :risk "read"
         :handler #'yeah-xref-definitions-tool)))

(provide 'yeah-xref)
;;; yeah-xref.el ends here
