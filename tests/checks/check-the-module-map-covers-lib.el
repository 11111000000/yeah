;;; check-the-module-map-covers-lib.el --- the module map names every module -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; `docs/MODULES.md' is the map a newcomer -- a person or an agent -- reads
;; before the code.  A map that names a module that does not exist lies
;; about the project; a module that the map does not name is a part of the
;; kernel a reader does not know exists.
;;
;; The check reads the map and `lib/', and proves the two hold each other:
;; every file of `lib/yeah-*.el' is named in the map, and every `.el' name
;; the map carries is a file of `lib/'.  A map that is missing, or a lib
;; that is empty, is a failure and not a pass -- a check that read nothing
;; proved nothing.
;;
;; Exit codes: 0 -- the map and lib/ hold each other; 1 -- they do not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--map-names (file)
  "Return the `.el' file names FILE mentions, without duplicates."
  (let ((names nil))
    (with-temp-buffer
      (insert-file-contents file)
      (goto-char (point-min))
      (while (re-search-forward "\\([a-z][a-z-]*\\.el\\)" nil t)
        (cl-pushnew (match-string 1) names :test #'string=)))
    names))

(let ((map "docs/MODULES.md")
      (failures nil))
  (if (not (file-exists-p map))
      (push "docs/MODULES.md is missing: the map a reader starts from is not there"
            failures)
    (let ((lib (directory-files "lib" nil "^[a-z][a-z-]*\\.el\\'"))
          (named (yeah-check--map-names map)))
      (unless lib
        (push "lib/ holds no file: the check read nothing, so it proves nothing"
              failures))
      (dolist (file lib)
        (unless (member file named)
          (push (format "%s is a file of lib/ and the map does not name it" file)
                failures)))
      (dolist (name named)
        (unless (file-exists-p (expand-file-name name "lib"))
          (push (format "the map names %s, and lib/ holds no such file" name)
                failures)))))
  (dolist (failure failures)
    (message "module map: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-module-map-covers-lib.el ends here
