;;; export-site.el --- publish a bench run to the site's data directory -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The results of a bench run live in bench/results/ and never reach
;; the site by themselves: the site is static pages, and the page of
;; the benchmark renders its numbers from the data this exporter
;; writes.  One command publishes one run:
;;
;;   emacs -Q --batch -l bench/export-site.el -- --export RUN-ID \
;;     [--model MODEL] [--set SET] [--cap N]
;;
;; The export writes three things under site/benchmark/data/:
;;
;;   index.json          the list of the published runs, newest first
;;   RUN-ID.json         the records of one run, journals named
;;   RUN-ID/sessions/    the full journals of the run
;;
;; The journals of the older runs are pruned beyond --cap (the
;; newest three by default): a summary lives forever, a journal is
;; a recent artifact.  The export is idempotent: the same inputs
;; write the same bytes, in a stable order, so the diffs in git
;; stay readable.

;;; Code:

(require 'json)
(require 'cl-lib)

(defconst yeah-bench-export--this-file
  (when (boundp 'load-file-name) load-file-name)
  "The file this library was loaded from.")

(defun yeah-bench-export--root ()
  "Return the root of the checkout that holds bench/ and site/."
  (if yeah-bench-export--this-file
      (file-name-as-directory
       (expand-file-name ".." (file-name-directory yeah-bench-export--this-file)))
    default-directory))

(defun yeah-bench-export--parse-args (args)
  "Parse the command line ARGS into a plist of the export request."
  (let ((out (list :run nil :model "unknown" :set "parity-set-v4" :cap 3)))
    (while args
      (pcase (car args)
        ("--" nil)
        ("--export" (setq args (cdr args) out (plist-put out :run (car args))))
        ("--model" (setq args (cdr args) out (plist-put out :model (car args))))
        ("--set" (setq args (cdr args) out (plist-put out :set (car args))))
        ("--cap" (setq args (cdr args)
                      out (plist-put out :cap (string-to-number (car args)))))
        (other (error "export-site: unknown argument: %s" other)))
      (setq args (cdr args)))
    (unless (plist-get out :run)
      (error "export-site: --export needs the run id"))
    out))

(defun yeah-bench-export--records (run root)
  "Return the parsed records of RUN from ROOT/bench/results."
  (let* ((path (expand-file-name
                (concat "bench/results/" run ".jsonl") root))
         (records nil))
    (unless (file-exists-p path)
      (error "export-site: no results file: %s" path))
    (with-temp-buffer
      (insert-file-contents path)
      (goto-char (point-min))
      (while (not (eobp))
        (let ((line (buffer-substring-no-properties
                     (line-beginning-position) (line-end-position))))
          (when (> (length line) 2)
            (push (json-parse-string line
                                     :object-type 'plist
                                     :array-type 'list)
                  records)))
        (forward-line 1)))
    ;; The stable order: harness, then task -- the same input, the
    ;; same bytes.
    (nreverse
     (cl-sort records
              (lambda (a b)
                (or (string-lessp (plist-get a :harness)
                                  (plist-get b :harness))
                    (and (string-equal (plist-get a :harness)
                                       (plist-get b :harness))
                         (string-lessp (plist-get a :task)
                                       (plist-get b :task)))))))))

(defun yeah-bench-export--median (numbers)
  "Return the median of the NUMBERS, or nil."
  (when numbers
    (let* ((sorted (sort (copy-sequence numbers) #'<))
           (n (length sorted))
           (mid (/ n 2)))
      (if (= (% n 2) 1)
          (nth mid sorted)
        (/ (+ (nth (1- mid) sorted) (nth mid sorted)) 2.0)))))

(defun yeah-bench-export--when (run)
  "Return the ISO instant of the run id RUN, or the id itself."
  (if (and (= (length run) 16) (string-match
                                "\\`\\([0-9]\\{4\\}\\)\\([0-9]\\{2\\}\\)\\([0-9]\\{2\\}\\)T\\([0-9]\\{2\\}\\)\\([0-9]\\{2\\}\\)\\([0-9]\\{2\\}\\)Z\\'"
                                run))
      (concat (match-string 1 run) "-" (match-string 2 run) "-"
              (match-string 3 run) "T" (match-string 4 run) ":"
              (match-string 5 run) ":" (match-string 6 run) "Z")
    run))

(defun yeah-bench-export--summary (records run model set)
  "Return the index entry of one run's RECORDS."
  (let ((n (length records))
        (passed 0) (failed 0) (blocked 0) (skipped 0) (other 0)
        (in 0) (out 0) (calls 0) (requests 0)
        (walls nil)
        (harnesses nil))
    (dolist (r records)
      (let ((status (or (plist-get r :status) "unknown")))
        (pcase status
          ("passed" (cl-incf passed))
          ("failed" (cl-incf failed))
          ("blocked" (cl-incf blocked))
          ("skipped" (cl-incf skipped))
          (_ (cl-incf other)))
        (cl-incf in (or (plist-get r :input_tokens) 0))
        (cl-incf out (or (plist-get r :output_tokens) 0))
        (cl-incf calls (or (plist-get r :tool_calls) 0))
        (cl-incf requests (or (plist-get r :model_requests) 0))
        (when (plist-get r :wall_clock_seconds)
          (push (plist-get r :wall_clock_seconds) walls)))
      (cl-pushnew (plist-get r :harness) harnesses :test #'string-equal))
    (list :run run
          :when (yeah-bench-export--when run)
          :set set
          :model model
          :harnesses (nreverse harnesses)
          :tasks n
          :passed passed
          :failed failed
          :blocked blocked
          :skipped skipped
          :other other
          :input_tokens in
          :output_tokens out
          :tool_calls calls
          :model_requests requests
          :wall_clock_median (yeah-bench-export--median walls))))

(defun yeah-bench-export--journal-for (task sessions-dir)
  "Return the journal file in SESSIONS-DIR that belongs to TASK, or nil.
The Yeah runner names its journals `bench-TASK.jsonl'; any name that
ends with the task id is accepted, so a foreign harness keeps its own
naming."
  (when (and sessions-dir (file-directory-p sessions-dir))
    (cl-find-if
     (lambda (file)
       (let ((stem (file-name-nondirectory file)))
         (and (string-suffix-p ".jsonl" stem)
              (or (string-equal stem (concat task ".jsonl"))
                  (string-equal stem (concat "bench-" task ".jsonl"))
                  (string-suffix-p (concat "-" task ".jsonl") stem)))))
     (directory-files sessions-dir t "\\.jsonl\\'"))))

(defun yeah-bench-export--write (path content)
  "Write CONTENT to PATH as utf-8, with the final newline."
  (let ((dir (file-name-directory path)))
    (when dir (make-directory dir t)))
  (with-temp-file path
    (set-buffer-file-coding-system 'utf-8)
    (insert content)
    (unless (string-suffix-p "\n" content)
      (insert "\n"))))

(defun yeah-bench-export--prune-journals (data-dir cap keep-run)
  "Delete the session journals of the runs beyond the newest CAP.
KEEP-RUN is always spared: the export that runs right now must not
prune what it just wrote."
  (let* ((dirs (cl-remove-if-not
                (lambda (d)
                  (and (file-directory-p (expand-file-name "sessions" d))
                       (not (string-equal (file-name-nondirectory
                                           (directory-file-name d))
                                          keep-run))))
                (directory-files data-dir t
                                 directory-files-no-dot-files-regexp))))
    ;; The ids sort chronologically: 20261220T032215Z, and so on.
    (setq dirs (sort dirs #'string-greaterp))
    (dolist (d (nthcdr cap dirs))
      (delete-directory (expand-file-name "sessions" d) t)
      (message "export-site: pruned the journals of %s"
               (file-name-nondirectory (directory-file-name d))))))

(defun yeah-bench-export (args)
  "Publish one bench run under site/benchmark/data/."
  (let* ((request (yeah-bench-export--parse-args args))
         (root (yeah-bench-export--root))
         (run (plist-get request :run))
         (model (plist-get request :model))
         (set (plist-get request :set))
         (cap (plist-get request :cap))
         (data-dir (expand-file-name "site/benchmark/data" root))
         (records (yeah-bench-export--records run root))
         (sessions-dir (expand-file-name
                        (concat "bench/results/" run "/sessions") root))
         (enriched nil))
    (make-directory (expand-file-name (concat run "/sessions") data-dir) t)
    (dolist (r records)
      (let* ((journal (yeah-bench-export--journal-for
                       (plist-get r :task) sessions-dir))
             (copy (and journal
                        (concat "sessions/"
                                (file-name-nondirectory journal)))))
        (when journal
          (copy-file journal
                     (expand-file-name copy (expand-file-name run data-dir))
                     t))
        (push (append r (when copy (list :journal copy))) enriched)))
    (setq enriched (nreverse enriched))
    ;; The records of the run.
    (yeah-bench-export--write
     (expand-file-name (concat run ".json") data-dir)
     (json-encode (apply #'vector enriched)))
    ;; The index: the newest run first.
    (let* ((index-path (expand-file-name "index.json" data-dir))
           (index (when (file-exists-p index-path)
                    (json-parse-string
                     (with-temp-buffer
                       (insert-file-contents index-path)
                       (buffer-string))
                     :object-type 'plist :array-type 'list)))
           (index (cl-remove-if
                   (lambda (entry)
                     (string-equal (plist-get entry :run) run))
                   index))
           (entry (yeah-bench-export--summary enriched run model set))
           ;; The newest run first, whatever order the runs were
           ;; exported in: the run id itself is a sortable instant.
           (index (cl-sort (cons entry index)
                           (lambda (a b)
                             (string-greaterp (plist-get a :run)
                                              (plist-get b :run))))))
      (yeah-bench-export--write
       index-path
       (json-encode (apply #'vector index)))
      (yeah-bench-export--prune-journals data-dir cap run)
      (message "export-site: %s published -- %d records, %d tasks, %d passed"
               run (length enriched) (plist-get entry :tasks)
               (plist-get entry :passed)))))

(provide 'yeah-bench-export)

(when (and noninteractive
           (member "--export" command-line-args-left))
  ;; The command line after `--': --export RUN [--model M] [--set S] [--cap N].
  (yeah-bench-export (append command-line-args-left nil)))

;;; export-site.el ends here
