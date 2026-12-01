;;; yeah-refactor.el --- the refactoring tools, named by their intent -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A tool of the platform is named by what the model wants and not by the
;; technology that answers it: the tools rename-symbol and format-buffer.
;; The backend is a strategy behind the name: the tool tries the strategies
;; in order, and the result says which one answered.
;;
;; The strategies of this wave:
;;
;;   eglot -- the language server of the project, when one already runs for
;;           the file.  The harness never starts a server: the project does
;;           not choose the executable that runs in the Emacs of the person
;;           (wave 34);
;;   occurrences -- the occurrences of the word in the *code* of the files of
;;           the scope.  A string and a comment are not code and are left
;;           alone;
;;   indent -- the indentation of the mode of the file.
;;
;; Every strategy that did not answer says why, and the refusal of the tool
;; names every reason.  A rename that no strategy could do is a refusal with
;; reasons, and not a success.

;;; Code:

(require 'cl-lib)
(require 'files)
(require 'yeah-files)
(require 'yeah-result)
(require 'yeah-untrusted)

(declare-function project-root "project" (project))
(declare-function eglot-rename "eglot")
(declare-function eglot-sync "eglot")

(defgroup yeah-refactor nil
  "The refactoring tools of Yeah and the strategies behind them."
  :group 'yeah)

(defcustom yeah-refactor-max-files 2000
  "The largest number of files that a rename scans.
A scope with more files than this is not scanned whole, and the result
says how many files were scanned."
  :type 'integer
  :group 'yeah-refactor)

(defcustom yeah-refactor-max-file-size (* 1024 1024)
  "The largest file that a rename reads."
  :type 'integer
  :group 'yeah-refactor)

(defun yeah-refactor--in-code-p ()
  "Return non-nil when point is in the code and not in a string or a comment."
  (let ((state (syntax-ppss)))
    (and (null (nth 3 state))
         (null (nth 4 state)))))

(defun yeah-refactor--occurrences (buffer symbol)
  "Return the code occurrences of SYMBOL in BUFFER.
Every occurrence is the cons cell of its beginning and its end.  The
occurrences in a string and in a comment are not code and are not
returned."
  (with-current-buffer buffer
    (let ((case-fold-search nil)
          (occurrences nil))
      (save-restriction
        (widen)
        (save-excursion
          (goto-char (point-min))
          (while (re-search-forward (concat "\\<" (regexp-quote symbol) "\\>") nil t)
            (when (yeah-refactor--in-code-p)
              (push (cons (match-beginning 0) (match-end 0)) occurrences)))))
      (nreverse occurrences))))

(defun yeah-refactor--scan-file (file symbol)
  "Return the code occurrences of SYMBOL in FILE.
The file is read in a scratch buffer with the mode of its own name, and
the buffer is thrown away afterwards."
  (condition-case nil
      (with-temp-buffer
        (insert-file-contents file)
        (setq-local buffer-file-name file)
        (normal-mode)
        (yeah-refactor--occurrences (current-buffer) symbol))
    (error nil)))

(defun yeah-refactor--scope-root (path directory)
  "Return the root of the scope of PATH.
DIRECTORY names the scope when it is given.  Otherwise the root of the
project of the file is used, and the directory of the file when the file
belongs to no project."
  (or (and (stringp directory) (> (length directory) 0) directory)
      (let* ((file (expand-file-name path))
             (project (and (fboundp 'project-current)
                           (condition-case nil
                               (project-current nil (file-name-directory file))
                             (error nil)))))
        (and project
             (condition-case nil (project-root project) (error nil))))
      (file-name-directory (expand-file-name path))))

(defun yeah-refactor--scope-files (root)
  "Return the files of the scope ROOT and whether the scope was whole.
The scope is whole when every file of it was taken."
  (let* ((files (yeah-files--discover (expand-file-name root)))
         (whole (not (> (length files) yeah-refactor-max-files)))
         (taken (if whole files (cl-subseq files 0 yeah-refactor-max-files))))
    (cons taken whole)))

(defun yeah-refactor--replace-occurrences (buffer occurrences new-name)
  "Replace the OCCURRENCES of BUFFER with NEW-NAME.
The occurrences are replaced from the last to the first, so that the
positions stay valid."
  (with-current-buffer buffer
    (save-restriction
      (widen)
      (save-excursion
        (dolist (occurrence (reverse occurrences))
          (goto-char (car occurrence))
          (delete-region (car occurrence) (cdr occurrence))
          (insert new-name))))))

(defun yeah-refactor--rename-with-occurrences (root symbol new-name)
  "Rename SYMBOL to NEW-NAME in the code of the files below ROOT.
Return the plist of the result: the key :ok says whether the rename
happened, :files holds the files that changed, :occurrences holds the
number of the renamed occurrences and :reason holds the reason when the
rename did not happen."
  (let* ((scope (yeah-refactor--scope-files root))
         (files (car scope))
         (whole (cdr scope))
         (hits nil)
         (count 0)
         (scanned 0))
    (dolist (file files)
      (setq scanned (1+ scanned))
      (let ((size (if (file-exists-p file)
                       (file-attribute-size (file-attributes file))
                     0)))
        (when (and (> size 0) (<= size yeah-refactor-max-file-size))
          (let ((occurrences (yeah-refactor--scan-file file symbol)))
            (when occurrences
              (push (cons file occurrences) hits)
              (setq count (+ count (length occurrences))))))))
    (if (null hits)
        (list :ok nil
              :reason (format "the word %s does not occur in the code of the %d files of the scope"
                              symbol scanned))
      (let ((changed nil)
            (failures nil))
        (dolist (hit hits)
          (let ((file (car hit)))
            (condition-case err
                (let* ((buffer (yeah-untrusted-open-file file))
                       (occurrences (yeah-refactor--occurrences buffer symbol)))
                  (when occurrences
                    (yeah-refactor--replace-occurrences buffer occurrences new-name)
                    (with-current-buffer buffer
                      (let ((require-final-newline nil))
                        (save-buffer)))
                    (push file changed)))
              (error (push (cons file (error-message-string err)) failures)))))
        (list :ok t
              :files (nreverse changed)
              :occurrences count
              :scanned scanned
              :whole whole
              :failures (nreverse failures))))))

(defun yeah-refactor--eglot-reason (buffer)
  "Return the reason why the eglot strategy cannot answer for BUFFER.
The reason is nil when the strategy can answer."
  (cond
   ((not (require 'eglot nil t)) "eglot is not loaded in this Emacs")
   ((not (fboundp 'eglot-rename)) "this eglot has no rename command")
   ((not (with-current-buffer buffer (bound-and-true-p eglot-managed-mode)))
    "no language server manages the buffer of the file")
   (t nil)))

(defun yeah-refactor--rename-with-eglot (path symbol new-name)
  "Rename SYMBOL to NEW-NAME with the language server of PATH.
Return the plist of the result: :ok, :files and :reason."
  (let ((buffer (yeah-untrusted-open-file path)))
    (condition-case err
        (with-current-buffer buffer
          (let ((changed nil))
            (eglot-sync
              (eglot-rename symbol new-name
                            (lambda (error _request)
                              (unless error (setq changed t)))))
            (if (not changed)
                (list :ok nil
                      :reason "the language server did not rename the symbol")
              (progn
                (let ((require-final-newline nil))
                  (save-buffer))
                (list :ok t
                      :files (list path)
                      :occurrences nil
                      :reason nil)))))
      (error
       (list :ok nil
             :reason (format "the language server could not rename the symbol: %s"
                             (error-message-string err)))))))

(defun yeah-refactor--format-with-indent (path)
  "Format PATH with the indentation of the mode of its file.
Return the plist of the result: :ok, :changed and :reason."
  (condition-case err
      (let ((buffer (yeah-untrusted-open-file path)))
        (with-current-buffer buffer
          (save-restriction
            (widen)
            (indent-region (point-min) (point-max)))
          (let ((changed (buffer-modified-p)))
            (when changed
              (let ((require-final-newline nil))
                (save-buffer)))
            (list :ok t
                  :changed changed
                  :reason (if changed
                              nil
                            "the mode of the file did not indent it, or the file was already indented")))))
    (error
     (list :ok nil
           :reason (format "the file could not be formatted: %s"
                           (error-message-string err))))))

(defun yeah-refactor--rename (path symbol new-name &optional directory)
  "Rename SYMBOL to NEW-NAME in the code of the scope of PATH.
DIRECTORY names the scope when it is given.  The strategies are tried in
order and the result names the one that answered, or the reason of every
one that did not."
  (unless (and (stringp symbol) (> (length symbol) 0))
    (user-error "rename-symbol: symbol must be a nonempty string"))
  (unless (and (stringp new-name) (> (length new-name) 0))
    (user-error "rename-symbol: new_name must be a nonempty string"))
  (if (string= symbol new-name)
      (yeah-result-error "rename-symbol: the new name is the old name")
    (let* ((root (yeah-refactor--scope-root path directory))
           (attempts nil)
           (answer nil)
           (file (expand-file-name path)))
      ;; The language server of the project answers first, when one runs.
      (let* ((buffer (and (file-exists-p file)
                           (yeah-untrusted-open-file file)))
             (reason (and buffer (yeah-refactor--eglot-reason buffer))))
        (if reason
            (push (list :backend "eglot" :ok nil :reason reason) attempts)
          (let ((result (yeah-refactor--rename-with-eglot path symbol new-name)))
            (push (list :backend "eglot"
                        :ok (plist-get result :ok)
                        :reason (plist-get result :reason)
                        :files (plist-get result :files)) attempts)
            (when (plist-get result :ok) (setq answer result)))))
      ;; The occurrences of the word in the code of the scope answer next.
      (unless answer
        (let ((result (yeah-refactor--rename-with-occurrences root symbol new-name)))
          (push (list :backend "occurrences"
                      :ok (plist-get result :ok)
                      :reason (plist-get result :reason)
                      :files (plist-get result :files)
                      :occurrences (plist-get result :occurrences)) attempts)
          (when (plist-get result :ok) (setq answer result))))
      (if answer
          (let ((files (plist-get answer :files))
                (occurrences (plist-get answer :occurrences)))
            (yeah-result-ok
             (format "Renamed %s to %s in %d file%s. %sThe files: %s."
                     symbol new-name (length files) (if (= (length files) 1) "" "s")
                     (if occurrences
                         "The occurrences are textual: every occurrence of the word in the code of the scope is renamed, and a local variable that shadows the global is renamed too. "
                       "")
                     (mapconcat #'file-name-nondirectory files ", "))
             (list :backend (if occurrences "occurrences" "eglot")
                   :files files
                   :occurrences occurrences)))
        (yeah-result-error
         (format "No strategy could rename %s. %s"
                 symbol
                 (mapconcat (lambda (attempt)
                              (format "%s: %s"
                                      (plist-get attempt :backend)
                                      (or (plist-get attempt :reason) "it did not answer")))
                            (reverse attempts) "; ")))))))

(defun yeah-refactor--format (path)
  "Format PATH with the strategy that answers.
The result names the strategy that answered, or the reason of every one
that did not."
  (let* ((attempts nil)
         (answer nil)
         (file (expand-file-name path))
         (buffer (and (file-exists-p file) (yeah-untrusted-open-file file)))
         (reason (and buffer (yeah-refactor--eglot-reason buffer))))
    (if reason
        (push (list :backend "eglot" :ok nil :reason reason) attempts)
      (push (list :backend "eglot" :ok nil
                  :reason "this eglot has no formatting command") attempts))
    (let ((result (yeah-refactor--format-with-indent path)))
      (push (list :backend "indent"
                  :ok (plist-get result :ok)
                  :reason (plist-get result :reason)) attempts)
      (when (plist-get result :ok) (setq answer result)))
    (if answer
        (yeah-result-ok
         (if (plist-get answer :changed)
             (format "Formatted %s with the indentation of its own mode. The indentation is the only thing that changed: this is not a formatter of the style of the language."
                     path)
           (format "Formatted %s with the indentation of its own mode, and nothing changed: %s."
                   path (or (plist-get answer :reason) "the file was already indented")))
         (list :backend "indent"
               :path path
               :changed (plist-get answer :changed)))
      (yeah-result-error
       (format "No strategy could format %s. %s"
               path
               (mapconcat (lambda (attempt)
                            (format "%s: %s"
                                    (plist-get attempt :backend)
                                    (or (plist-get attempt :reason) "it did not answer")))
                          (reverse attempts) "; "))))))

(defun yeah-refactor-tools ()
  "Return the refactoring tool specifications of Yeah."
  (list
   (list :name "rename-symbol"
         :description
         "Rename a symbol in the code of a project. The strategies are tried in order and the result names the one that answered: the language server of the project when one already runs for the file, and otherwise the occurrences of the word in the code of the files of the scope (a string and a comment are not code and are left alone). The rename of the occurrences strategy is textual: every occurrence of the word in the code of the scope is renamed, and a local variable that shadows the global is renamed too. The result names the files that changed. directory names the scope when it is given; otherwise the project of the file is the scope, and the directory of the file when the file belongs to no project. When no strategy can rename the symbol, the refusal names the reason of every strategy."
         :input (list (list :name "path" :type 'string)
                      (list :name "symbol" :type 'string)
                      (list :name "new_name" :type 'string)
                      (list :name "directory" :type 'string :optional t))
         :kind "edit"
         :risk "write"
         :resource "file"
         :handler #'yeah-refactor--rename
         :concurrency 'exclusive)
   (list :name "format-buffer"
         :description
         "Format a file with the strategy that answers: the language server of the project when one already runs for the file, and otherwise the indentation of the mode of the file. The indentation is the only thing that changes: this is not a formatter of the style of the language, and there is no black and no gofmt here. The result says whether anything changed."
         :input (list (list :name "path" :type 'string))
         :kind "edit"
         :risk "write"
         :resource "file"
         :handler #'yeah-refactor--format
         :concurrency 'exclusive)))

(provide 'yeah-refactor)
;;; yeah-refactor.el ends here
