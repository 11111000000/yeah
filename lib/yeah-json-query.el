;;; yeah-json-query.el --- JSON files answer questions by fields -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A session asks about a JSON file of the project -- the version of the
;; spec, the claims whose ids it names, the claims whose checks touch a
;; file -- and until this tool the answer was a python heredoc in bash.
;; The live session of 2026-12-17 (session-2-61c28a) spent thirty-one
;; python calls on exactly that: reading fields of spec.json that
;; `journal-query' could not reach, because that tool answers journals
;; and journals only.
;;
;; This tool answers any JSON file by its fields.  The query is a dot
;; path: `schema_version', `claims[].id', `claims[0].text'.  A filter
;; keeps the elements whose JSON mentions a substring; a select projects
;; a sub-path of every kept element.  No shell, no heredoc, one call.
;;
;; The tool does not write: it is a reader.  A file past the byte bound
;; is refused, not windowed -- a JSON file is not append-only, and a
;; windowed read would answer about half a file as if it were the file.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-result)

(defconst yeah-json-query--elements-limit 20
  "How many elements one query returns at most.")

(defconst yeah-json-query--element-chars 500
  "How many characters of one element the answer shows.")

(defcustom yeah-json-query-max-bytes (* 16 1024 1024)
  "Maximum bytes a JSON query reads.
A JSON file past this bound is refused: unlike a journal, a JSON file
is not append-only, and a window that cut the head would answer about
half a structure as if it were the structure.  A value of zero bounds
nothing."
  :type 'integer
  :group 'yeah-json-query)

(defun yeah-json-query--read (path)
  "Return the JSON structure of the file at PATH.
The read is bounded by `yeah-json-query-max-bytes'; a broken file and
a file that is not JSON are the caller's honest errors."
  (let* ((attributes (file-attributes path))
         (size (and attributes (or (file-attribute-size attributes) 0))))
    (cond
     ((not (file-regular-p path))
      (signal 'user-error
              (list (format "json-query: not a regular file: %s" path))))
     ((and (> size 0)
           (> size (max 1 yeah-json-query-max-bytes)))
      (signal 'user-error
              (list (format "json-query: the file is past the byte bound (%d > %d): %s"
                            size yeah-json-query-max-bytes path))))
     (t
      (with-temp-buffer
        (insert-file-contents path)
        (condition-case err
            (json-parse-string
             (buffer-substring-no-properties (point-min) (point-max))
             :object-type 'plist
             :array-type 'list
             :null-object nil
             :false-object :false)
          (error
           (signal 'user-error
                   (list (format "json-query: the file is not JSON: %s: %s"
                                 path (error-message-string err)))))))))))

(defun yeah-json-query--parse-query (query)
  "Return the parse of the dot-path QUERY, as a list.
A step is (ref KEY) for a field, (all) for every element of an array,
or (index N) for one element.  `claims[].id' is (ref \"claims\")
\(all) (ref \"id\"); `claims[2].text' is (ref \"claims\") (index 2)
\(ref \"text\")."
  (unless (and (stringp query) (> (length query) 0))
    (signal 'user-error
            (list "json-query: the query is empty")))
  (let ((steps nil))
    (dolist (segment (split-string query "\\."))
      (cond
       ((string-empty-p segment)
        (signal 'user-error
                (list (format "json-query: an empty step in the query: %s" query))))
       ((equal segment "[]")
        (push '(all) steps))
       ((string-match "\\`\\([^[]+\\)\\[\\]\\'" segment)
        (push (list 'ref (match-string 1 segment)) steps)
        (push '(all) steps))
       ((string-match "\\`\\([^[]+\\)\\[\\([0-9]+\\)\\]\\'" segment)
        (push (list 'ref (match-string 1 segment)) steps)
        (push (list 'index (string-to-number (match-string 2 segment))) steps))
       ((string-match "\\[" segment)
        (signal 'user-error
                (list (format "json-query: a step I cannot read: %s" segment))))
       (t
        (push (list 'ref segment) steps))))
    (nreverse steps)))

(defun yeah-json-query--ref (value key)
  "Return the field KEY of the JSON VALUE, or nil when it is absent.
A VALUE that is not an object has no fields; a missing field of one
element of a walk does not end the walk over the other elements."
  (when (and (listp value)
             (plist-get value (intern (concat ":" key))))
    (plist-get value (intern (concat ":" key)))))

(defun yeah-json-query--walk (value steps)
  "Walk VALUE through its path and return the list of what it reaches.
STEPS is the path.  One (all) step fans the walk out over an array,
while (ref) and (index) narrow it.  A field absent from one element
of a fan is skipped, not an error: a query over
`claims[].requirements[0].spec' answers for every claim that has the
field, and the claims that lack it say nothing by their absence."
  (let ((values (list value)))
    (dolist (step steps)
      (pcase step
        (`(ref ,key)
         (setq values (delq nil (mapcar
                                 (lambda (v) (yeah-json-query--ref v key))
                                 values))))
        (`(index ,n)
         (setq values
               (mapcar
                (lambda (v)
                  (unless (listp v)
                    (signal 'user-error
                            (list (format "json-query: not an array at the index step: %S" v))))
                  (unless (and (>= n 0) (< n (length v)))
                    (signal 'user-error
                            (list (format "json-query: the index %d is out of range" n))))
                  (nth n v))
                values)))
        (`(all)
         (setq values
               (apply #'append
                      (mapcar
                       (lambda (v)
                         (unless (listp v)
                           (signal 'user-error
                                   (list (format "json-query: not an array at the [] step: %S" v))))
                         v)
                       values))))
        (_
         (signal 'user-error
                 (list (format "json-query: a step I cannot walk: %S" step))))))
    values))

(defun yeah-json-query--element-json (value)
  "Return the UTF-8 text of VALUE as one line of JSON."
  (decode-coding-string
   (condition-case nil
       (json-serialize (yeah-result-json-safe value))
     (error (format "%S" value)))
   'utf-8))

(defun yeah-json-query-tool (path query &optional filter select limit)
  "Answer the QUERY about the JSON file at PATH by its fields.
FILTER keeps only the elements whose JSON mentions it; SELECT projects
a sub-path of every kept element; LIMIT bounds how many elements the
answer carries.  The tool reads and never writes."
  (unless (and (stringp path) (> (length path) 0))
    (signal 'user-error
            (list "json-query: no path was given")))
  (unless (file-exists-p path)
    (signal 'user-error
            (list (format "json-query: the file does not exist: %s" path))))
  (let* ((root (yeah-json-query--read path))
         (steps (yeah-json-query--parse-query query))
         (values (yeah-json-query--walk root steps))
         (select-steps (when (and select (stringp select) (> (length select) 0))
                         (yeah-json-query--parse-query select)))
         (kept (if (and (stringp filter) (> (length filter) 0))
                   (cl-remove-if-not
                    (lambda (v)
                      (string-match-p filter
                                      (yeah-json-query--element-json v)))
                    values)
                 values))
         (projected (if select-steps
                        (apply #'append
                               (mapcar (lambda (v)
                                         (yeah-json-query--walk v select-steps))
                                       kept))
                      kept))
         (bounded (if (and (numberp limit) (> limit 0))
                      (min limit yeah-json-query--elements-limit)
                    yeah-json-query--elements-limit))
         (picked (seq-take projected bounded))
         (text (if picked
                   (mapconcat
                    (lambda (v)
                      (let ((line (yeah-json-query--element-json v)))
                        (substring line 0 (min (length line)
                                               yeah-json-query--element-chars))))
                    picked "\n")
                 "nothing matched the query"))
         (header (if (> (length projected) (length picked))
                     (format "%d of %d elements (the first ones) of %s:\n%s"
                             (length picked) (length projected) query text)
                   (format "%d elements of %s:\n%s"
                           (length picked) query text))))
    (yeah-result-ok
     header
     (list :count (length picked)
           :total (length projected)
           :path path
           :query query))))

(defun yeah-json-query-tools ()
  "Return the tool specification of the JSON query."
  (list
   (list :name "json-query"
         :description
         "Ask a question about any JSON file of the project -- spec.json, waves/*.json -- and answer by its fields, not by reading the whole file and not by writing a python heredoc. The query is a dot path: schema_version, claims[].id, claims[0].text; [] walks every element of an array. filter keeps only the elements whose JSON mentions a substring (claims[] with filter lib/yeah-turn.el names the claims that touch that file). select projects a sub-path of every kept element (id, or requirements[0].spec). The answer is bounded: at most limit elements, each shown truncated. No shell, no jq, no python: the fields come out in one call."
         :input (list (list :name "path" :type 'string)
                      (list :name "query" :type 'string)
                      (list :name "filter" :type 'string :optional t)
                      (list :name "select" :type 'string :optional t)
                      (list :name "limit" :type 'number :optional t))
         :kind "read"
         :risk "read"
         :handler #'yeah-json-query-tool)))

(provide 'yeah-json-query)
;;; yeah-json-query.el ends here
