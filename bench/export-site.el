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
;;     [--model MODEL] [--set SET] [--cap N] [--root DIR]
;;
;; The export writes these under site/benchmark/data/:
;;
;;   index.json          the list of the published runs, newest first,
;;                       each carrying what the header of the run says
;;   RUN-ID.json         the records of the run, one per line, every
;;                       journal and transcript named
;;   RUN-ID/sessions/    the journals of the Yeah harness and the
;;                       transcripts of the external one
;;   tasks.json          the task set: the id, the title and the
;;                       category of every task, read from the manifest
;;
;; and it rewrites one region of site/benchmark/index.html, between the
;; marks <!-- bench-snapshot:begin --> and <!-- bench-snapshot:end -->:
;; the static picture a reader without JavaScript sees -- the latest full
;; run in four numbers, every task of it as a glyph, the table of the
;; runs.  The script of the page replaces it when it runs.
;;
;; The model and the set come from the header the runner writes
;; (bench/results/RUN-ID.meta.json, wave i250).  A run older than the
;; header takes them from --model and --set, and the version of Yeah is
;; read back out of git at the instant of the run; the entry of the
;; index says so (`header: false').
;;
;; The journals of the older runs are pruned beyond --cap (the newest
;; three by default): a summary lives forever, a journal is a recent
;; artifact.  The export is idempotent: the same inputs write the same
;; bytes, in a stable order, so the diffs in git stay readable.  The journal
;; an external harness prints loses the events that repeat others (the end
;; of an agent, the end of a turn, the updates of an execution); the
;; journal of Yeah is published as it is.  A null stays a null -- a value the runner did not measure is never written
;; as a string, a zero or a guess -- and a file that carries a value the
;; environment holds as a key is refused before it reaches the data.

;;; Code:

(require 'json)
(require 'cl-lib)

;; The manifest defines these when it is loaded; the task set is read at
;; the export, never baked into this file.
(defvar yeah-bench-manifest)
(defvar yeah-bench-set-id)
(defvar yeah-bench-categories)

(defconst yeah-bench-export--this-file
  (when (boundp 'load-file-name) load-file-name)
  "The file this library was loaded from.")

(defun yeah-bench-export--root (&optional named)
  "Return the root of the checkout: NAMED, or the directory that holds bench/."
  (file-name-as-directory
   (expand-file-name (if named
                         named
                       (if yeah-bench-export--this-file
                           (expand-file-name ".." (file-name-directory yeah-bench-export--this-file))
                         default-directory)))))

(defun yeah-bench-export--parse-args (args)
  "Parse the command line ARGS into a plist of the export request."
  (let ((out (list :run nil :model nil :set nil :cap 3 :root nil)))
    (while args
      (let ((argument (car args)))
        (setq args (cdr args))
        (pcase argument
          ("--" nil)
          ("--export" (setq out (plist-put out :run (car args))))
          ("--model" (setq out (plist-put out :model (car args))))
          ("--set" (setq out (plist-put out :set (car args))))
          ("--cap" (setq out (plist-put out :cap (string-to-number (car args)))))
          ("--root" (setq out (plist-put out :root (yeah-bench-export--root (car args)))))
          (other (error "export-site: unknown argument: %s" other)))
        (unless (member argument '("--" other))
          (setq args (cdr args)))))
    (unless (plist-get out :run)
      (error "export-site: --export needs the run id"))
    out))

(defun yeah-bench-export--parse (text &optional object-type)
  "Parse the JSON TEXT: a null is nil and a false is `json-false'.
An object is a plist unless OBJECT-TYPE names another shape."
  (json-parse-string text
                     :object-type (or object-type 'plist)
                     :array-type 'list
                     :null-object nil
                     :false-object json-false))

(defun yeah-bench-export--file-string (path)
  "Return the text of the file at PATH, or nil when it is not there."
  (when (file-readable-p path)
    (with-temp-buffer (insert-file-contents path) (buffer-string))))

(defun yeah-bench-export--run (directory command)
  "Run COMMAND (a list) in DIRECTORY; return the output, or nil when it fails."
  (let* ((buffer (generate-new-buffer " *yeah-bench-export*"))
         (deadline (+ (float-time) 20))
         (process (let ((default-directory directory))
                    (make-process :name "yeah-bench-export"
                                  :buffer buffer
                                  :command command
                                  :connection-type 'pipe
                                  :noquery t)))
         (output nil))
    (while (and (process-live-p process) (< (float-time) deadline))
      (accept-process-output process 0.1))
    (when (process-live-p process)
      (kill-process process)
      (accept-process-output process 0.1))
    (setq output (and (= 0 (process-exit-status process))
                      (with-current-buffer buffer (buffer-string))))
    (kill-buffer buffer)
    output))

(defun yeah-bench-export--git (root arguments)
  "Return the first line `git ARGUMENTS' prints in ROOT, or nil."
  (let ((output (yeah-bench-export--run root (cons "git" arguments))))
    (when (and output (not (string-empty-p (string-trim output))))
      (car (split-string (string-trim output) "\n")))))

(defun yeah-bench-export--when (run)
  "Return the ISO instant of the run id RUN, or the id itself."
  (if (and (= (length run) 16)
           (string-match
            "\\`\\([0-9]\\{4\\}\\)\\([0-9]\\{2\\}\\)\\([0-9]\\{2\\}\\)T\\([0-9]\\{2\\}\\)\\([0-9]\\{2\\}\\)\\([0-9]\\{2\\}\\)Z\\'"
            run))
      (concat (match-string 1 run) "-" (match-string 2 run) "-"
              (match-string 3 run) "T" (match-string 4 run) ":"
              (match-string 5 run) ":" (match-string 6 run) "Z")
    run))

(defun yeah-bench-export--header (run root model set)
  "Return the header of RUN under ROOT as a plist.
The header is the one the runner wrote (bench/results/RUN.meta.json).
A run that wrote none gets one recovered: the instant is the id, the
revision is the commit git names at that instant, the version is the
VERSION of that commit, and the model and the set are the arguments;
the plist then carries `:recovered' so that nobody reads it as the
runner's word."
  (let* ((path (expand-file-name (concat "bench/results/" run ".meta.json") root))
         (text (yeah-bench-export--file-string path)))
    (if text
        (yeah-bench-export--parse text)
      (let* ((instant (yeah-bench-export--when run))
             (commit (and (string-match-p "\\`[0-9]\\{4\\}-" instant)
                          (yeah-bench-export--git
                           root (list "log" (concat "--until=" instant)
                                      "-1" "--format=%H"))))
             ;; The version is the VERSION of that commit and nothing
             ;; else: without a git that answers, the version is not
             ;; known, and the VERSION of the checkout today is not it.
             (version (and commit
                           (yeah-bench-export--git
                            root (list "show" (concat commit ":VERSION"))))))
        (list :run run
              :started_at instant
              :finished_at nil
              :yeah_version (and (stringp version)
                                 (not (string-empty-p (string-trim version)))
                                 (string-trim version))
              :yeah_commit commit
              :yeah_dirty nil
              :emacs_version nil
              :set (or set "parity-set-v4")
              :harnesses (list (list :name "yeah" :model model))
              :note nil
              :recovered t)))))

(defun yeah-bench-export--records (run root)
  "Return the records of RUN under ROOT/bench/results, each with its number.
A record is (NUMBER . PLIST); the number is the line the runner wrote it
on, which is the order the tasks ran in."
  (let* ((path (expand-file-name (concat "bench/results/" run ".jsonl") root))
         (records nil)
         (number 0))
    (unless (file-exists-p path)
      (error "export-site: no results file: %s" path))
    (with-temp-buffer
      (insert-file-contents path)
      (goto-char (point-min))
      (while (not (eobp))
        (let ((line (string-trim (buffer-substring-no-properties
                                  (line-beginning-position)
                                  (line-end-position)))))
          (unless (string-empty-p line)
            (setq number (1+ number))
            (push (cons number (yeah-bench-export--parse line)) records)))
        (forward-line 1)))
    (nreverse records)))

(defun yeah-bench-export--median (numbers)
  "Return the median of the NUMBERS, or nil."
  (when numbers
    (let* ((sorted (sort (copy-sequence numbers) #'<))
           (n (length sorted))
           (mid (/ n 2)))
      (if (= (% n 2) 1)
          (nth mid sorted)
        (/ (+ (nth (1- mid) sorted) (nth mid sorted)) 2.0)))))

(defun yeah-bench-export--tasks (root)
  "Return the task set under ROOT as an alist of (ID . TASK)."
  (load (expand-file-name "bench/manifest.el" root) nil t)
  (mapcar (lambda (task) (cons (plist-get task :id) task))
          (and (boundp 'yeah-bench-manifest) yeah-bench-manifest)))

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

(defun yeah-bench-export--secrets ()
  "Return the entries of the environment that hold a key, as NAME=VALUE.
The values are never said aloud: an error of this file names the
variable and not what it holds."
  (cl-remove-if-not
   (lambda (entry)
     (and (stringp entry)
          (string-match-p "\\`[A-Z0-9_]*\\(KEY\\|TOKEN\\|SECRET\\|PASSWORD\\)=" entry)))
   process-environment))

(defun yeah-bench-export--secret-in (text)
  "Return the NAME of the key whose value TEXT carries, or nil.
Only the name travels: a value the environment holds under the name of
a key is never said, not by an error and not by a backtrace."
  (let ((entry (cl-find-if
                 (lambda (candidate)
                   (let ((cut (string-match "=" candidate)))
                     (and cut
                          (> (- (length candidate) cut 1) 7)
                          (string-match-p (regexp-quote
                                           (substring candidate (1+ cut)))
                                          text))))
                 (yeah-bench-export--secrets))))
    (and entry (substring entry 0 (string-match "=" entry)))))

(defun yeah-bench-export--carries-secret (text)
  "Return the name of the key whose value TEXT carries, or nil.
A scan that fails is an error that names no value: the environment it
reads holds keys, and the message of an error must not repeat them."
  (condition-case err
      (yeah-bench-export--secret-in text)
    (error (error "export-site: the scan for secrets failed (%s)" (car err)))))

(defconst yeah-bench-export--redundant
  '("agent_end" "turn_end" "tool_execution_update")
  "The events of a journal an external harness prints that repeat others.
The end of an agent carries every message again, the end of a turn
carries the message that just ended, and an update of an execution of
a tool is a preview of its end.  The page reads none of them, and they
were more than a third of what the smoke test of the comparison
printed.")

(defun yeah-bench-export--journal-for-site (text)
  "Return the journal TEXT as the site publishes it.
The journal of Yeah is published as it is.  A journal an external
harness prints as JSON lines (the first event names a session) loses
the events that repeat others: the site is a recent artifact, not an
archive.  Anything else -- prose, a half written line -- is published
as it is."
  (let ((lines (split-string text "\n" t)))
    (when (and lines
               (string-match-p "\\`{\"type\":\"session\"" (car lines)))
      (setq lines
            (cl-remove-if-not
             (lambda (line)
               (let ((object (ignore-errors
                               (json-parse-string line :object-type 'plist))))
                 (and (consp object)
                      (not (member (plist-get object :type)
                                   yeah-bench-export--redundant))
                      (not (and (equal (plist-get object :type) "message_start")
                                (not (equal
                                      (plist-get (plist-get object :message) :role)
                                      "assistant")))))))
             lines)))
    (if lines (concat (string-join lines "\n") "\n") "")))

(defun yeah-bench-export--publish-file (source target)
  "Publish SOURCE as TARGET unless it carries a key of the environment.
A journal is compacted first (see `yeah-bench-export--journal-for-site')."
  (let ((text (yeah-bench-export--file-string source)))
    (when text
      (let ((secret (yeah-bench-export--carries-secret text)))
        (when secret
          (error "export-site: %s carries the value of %s; the site must never show it"
                 (file-name-nondirectory source) secret)))
      (make-directory (file-name-directory target) t)
      (let ((coding-system-for-write 'utf-8))
        (with-temp-file target
          (insert (if (string-suffix-p ".jsonl" source)
                      (yeah-bench-export--journal-for-site text)
                    text)))))))

(defun yeah-bench-export--enrich (run records tasks root data-dir)
  "Copy the journals and transcripts of RUN; return the site's records.
RECORDS are the records of the runner, TASKS the task set, ROOT the
checkout and DATA-DIR the directory of the site.  A record of the site
carries the category and the title of its task, the journal of the Yeah
harness and the transcript of an external one, named relative to the
directory of the run."
  (let* ((sessions (expand-file-name (concat "bench/results/" run "/sessions") root))
         (target (expand-file-name (concat run "/sessions") data-dir))
         (out nil))
    (dolist (entry records)
      (let* ((record (cdr entry))
             (task (plist-get record :task))
             (known (cdr (assoc task tasks)))
             ;; The runner names the journal of a record since wave
             ;; i250; a record of an older run is matched by the name
             ;; of its task.
             (journal (let ((named (plist-get record :journal)))
                        (if (stringp named)
                            (and (string-suffix-p ".jsonl" named)
                                 (file-exists-p (expand-file-name named sessions))
                                 named)
                          (yeah-bench-export--journal-for task sessions))))
             (transcript (plist-get record :transcript))
             (transcript (and (stringp transcript)
                              (file-exists-p (expand-file-name transcript sessions))
                              (file-name-nondirectory transcript))))
        (when journal
          (yeah-bench-export--publish-file
           (expand-file-name journal sessions)
           (expand-file-name (file-name-nondirectory journal) target)))
        (when transcript
          (yeah-bench-export--publish-file (expand-file-name transcript sessions)
                                           (expand-file-name transcript target)))
        (push (list :seq (car entry)
                    :task task
                    :title (plist-get known :title)
                    :category (plist-get known :category)
                    :harness (plist-get record :harness)
                    :status (plist-get record :status)
                    :check_exit (plist-get record :check_exit)
                    :reason (plist-get record :reason)
                    :input_tokens (plist-get record :input_tokens)
                    :output_tokens (plist-get record :output_tokens)
                    :tool_calls (plist-get record :tool_calls)
                    :model_requests (plist-get record :model_requests)
                    :result_share (plist-get record :result_share)
                    :wall_clock_seconds (plist-get record :wall_clock_seconds)
                    :started_at (plist-get record :started_at)
                    :check_seconds (plist-get record :check_seconds)
                    :journal (and journal (concat "sessions/" (file-name-nondirectory journal)))
                    :transcript (and transcript (concat "sessions/" transcript)))
              out)))
    (nreverse out)))

(defun yeah-bench-export--side (name records model)
  "Return what the harness NAME did in RECORDS, as an alist for the index.
Only what the records hold is said: a median of nothing is null, the
tokens are known only when a request of the model was counted, and the
journal is read only when a record names one."
  (let* ((mine (cl-remove-if-not
                (lambda (record) (equal (plist-get record :harness) name))
                records))
         (value (lambda (key)
                  (mapcar (lambda (record) (or (plist-get record key) 0)) mine)))
         (count (lambda (status)
                  (cl-count-if (lambda (record)
                                 (equal (plist-get record :status) status))
                               mine)))
         (passed (cl-remove-if-not
                  (lambda (record) (equal (plist-get record :status) "passed"))
                  mine))
         (wall (funcall value :wall_clock_seconds))
         (shares (cl-remove-if-not
                  #'numberp
                  (mapcar (lambda (record) (plist-get record :result_share)) passed))))
    (list (cons 'harness name)
          (cons 'model model)
          (cons 'journal
                (if (cl-some (lambda (record) (plist-get record :journal)) mine)
                    "read" "not read"))
          (cons 'transcripts
                (cl-count-if (lambda (record) (plist-get record :transcript)) mine))
          (cons 'tasks (length mine))
          (cons 'passed (funcall count "passed"))
          (cons 'failed (funcall count "failed"))
          (cons 'blocked (funcall count "blocked"))
          (cons 'skipped (funcall count "skipped"))
          (cons 'not_available (funcall count "not-available"))
          (cons 'input_tokens (apply #'+ (funcall value :input_tokens)))
          (cons 'output_tokens (apply #'+ (funcall value :output_tokens)))
          (cons 'tokens_known
                (if (> (apply #'+ (funcall value :model_requests)) 0) t json-false))
          (cons 'tool_calls (apply #'+ (funcall value :tool_calls)))
          (cons 'model_requests (apply #'+ (funcall value :model_requests)))
          (cons 'wall_clock_median (yeah-bench-export--median wall))
          (cons 'wall_clock_median_passed
                (yeah-bench-export--median
                 (mapcar (lambda (record)
                           (plist-get record :wall_clock_seconds))
                         passed)))
          (cons 'wall_total (apply #'+ wall))
          (cons 'result_share_median (yeah-bench-export--median shares)))))

(defun yeah-bench-export--entry (run header records)
  "Return the entry of the index for RUN.
The entry carries what the header of the run says and, under `sides',
what each harness did.  The fields the page read before the sides
existed are kept and speak for the side of Yeah, or for the first side
when Yeah did not run."
  (let* ((names (delete-dups
                 (mapcar (lambda (record) (plist-get record :harness)) records)))
         (declared (plist-get header :harnesses))
         (model-of (lambda (name)
                     (plist-get (seq-find (lambda (harness)
                                           (equal (plist-get harness :name) name))
                                         declared)
                                :model)))
         (sides (mapcar (lambda (name)
                          (yeah-bench-export--side name records
                                                   (funcall model-of name)))
                        names))
         (yeah (seq-find (lambda (side) (equal (cdr (assq 'harness side)) "yeah"))
                         sides))
         (lead (or yeah (car sides)))
         (field (lambda (key) (cdr (assq key lead))))
         (ran (cl-count-if (lambda (side)
                             (> (+ (cdr (assq 'passed side))
                                   (cdr (assq 'failed side)))
                                0))
                           sides))
         (journals (if (or (cl-some (lambda (record) (plist-get record :journal)) records)
                           (cl-some (lambda (record) (plist-get record :transcript)) records))
                       "present" "none")))
    (list (cons 'run run)
          (cons 'when (plist-get header :started_at))
          (cons 'started_at (plist-get header :started_at))
          (cons 'finished_at (plist-get header :finished_at))
          (cons 'set (plist-get header :set))
          (cons 'model (cdr (assq 'model lead)))
          (cons 'yeah_version (plist-get header :yeah_version))
          (cons 'yeah_commit (plist-get header :yeah_commit))
          (cons 'yeah_dirty (plist-get header :yeah_dirty))
          (cons 'emacs_version (plist-get header :emacs_version))
          (cons 'header (if (plist-get header :recovered) json-false t))
          (cons 'note (plist-get header :note))
          (cons 'compare (if (> ran 1) t json-false))
          (cons 'harnesses names)
          (cons 'journals journals)
          (cons 'tasks (funcall field 'tasks))
          (cons 'passed (funcall field 'passed))
          (cons 'failed (funcall field 'failed))
          (cons 'blocked (funcall field 'blocked))
          (cons 'skipped (funcall field 'skipped))
          (cons 'other (funcall field 'not_available))
          (cons 'input_tokens (funcall field 'input_tokens))
          (cons 'output_tokens (funcall field 'output_tokens))
          (cons 'tool_calls (funcall field 'tool_calls))
          (cons 'model_requests (funcall field 'model_requests))
          (cons 'wall_clock_median (funcall field 'wall_clock_median))
          (cons 'sides sides))))

(defun yeah-bench-export--write (path text)
  "Write TEXT to PATH as utf-8, with the final newline."
  (let ((dir (file-name-directory path)))
    (when dir (make-directory dir t)))
  (with-temp-file path
    (let ((coding-system-for-write 'utf-8))
      (insert text)
      (unless (string-suffix-p "\n" text)
        (insert "\n")))))

(defun yeah-bench-export--write-array (path items)
  "Write ITEMS, a list, to PATH as a JSON array with one item per line."
  (yeah-bench-export--write
   path
   (if items
       (concat "[\n" (string-join (mapcar #'json-encode items) ",\n") "\n]\n")
     "[]\n")))

(defun yeah-bench-export--write-tasks (path root)
  "Write the task set under ROOT to PATH: one task per line."
  (load (expand-file-name "bench/manifest.el" root) nil t)
  (let ((tasks (mapcar
                (lambda (task)
                  (json-encode (list (cons "id" (plist-get task :id))
                                     (cons "title" (plist-get task :title))
                                     (cons "category" (plist-get task :category)))))
                yeah-bench-manifest)))
    (yeah-bench-export--write
     path
     (concat "{\n"
             "  \"set\": " (json-encode yeah-bench-set-id) ",\n"
             "  \"categories\": " (json-encode yeah-bench-categories) ",\n"
             "  \"tasks\": [\n" (string-join tasks ",\n") "\n  ]\n"
             "}\n"))))

(defun yeah-bench-export--index (data-dir)
  "Return the entries of the index under DATA-DIR, as alists."
  (let ((text (yeah-bench-export--file-string
               (expand-file-name "index.json" data-dir))))
    (if (and text (not (string-empty-p (string-trim text))))
        (yeah-bench-export--parse text 'alist)
      nil)))

(defun yeah-bench-export--prune-journals (data-dir cap keep-run)
  "Delete the journals of the runs beyond the newest CAP.
KEEP-RUN is always spared: the export that runs right now must not
prune what it just wrote, even when it is an older run exported again."
  (let ((dirs (sort (cl-remove-if-not
                    (lambda (d)
                      (file-directory-p (expand-file-name "sessions" d)))
                    (directory-files data-dir t
                                     directory-files-no-dot-files-regexp))
                   #'string-greaterp)))
    ;; The ids sort chronologically: 20261220T032215Z, and so on.
    (dolist (d (nthcdr cap dirs))
      (unless (string-equal (file-name-nondirectory (directory-file-name d))
                            keep-run)
        (delete-directory (expand-file-name "sessions" d) t)
        (message "export-site: pruned the journals of %s"
                 (file-name-nondirectory (directory-file-name d)))))))

(defun yeah-bench-export--escape (text)
  "Return TEXT with the four characters of HTML said as themselves."
  (replace-regexp-in-string
   "&" "&amp;"
   (replace-regexp-in-string
    "<" "&lt;"
    (replace-regexp-in-string
     ">" "&gt;"
     (replace-regexp-in-string
      "\"" "&quot;" (format "%s" (or text "")))))))

(defun yeah-bench-export--glyph (status)
  "Return the glyph of STATUS: a status is a glyph before it is a colour."
  (pcase status
    ("passed" "✓")
    ("failed" "✗")
    ("blocked" "▣")
    ("skipped" "○")
    (_ "–")))

(defconst yeah-bench-export--snapshot-begin "<!-- bench-snapshot:begin -->"
  "The mark that opens the static picture of the runs in the page.")

(defconst yeah-bench-export--snapshot-end "<!-- bench-snapshot:end -->"
  "The mark that closes it.")

(defun yeah-bench-export--side-of (entry harness)
  "Return the side of HARNESS in the index ENTRY, or nil."
  (cl-find-if (lambda (side)
                (string-equal (or (cdr (assq 'harness side)) "") harness))
              (cdr (assq 'sides entry))))

(defun yeah-bench-export--widest (entry)
  "Return the number of tasks of the widest side of the index ENTRY."
  (apply #'max 0 (mapcar (lambda (side) (or (cdr (assq 'tasks side)) 0))
                         (cdr (assq 'sides entry)))))

(defun yeah-bench-export--snapshot-match (index)
  "Return the match-up of INDEX for the static picture.
The first element is the newest full run of Yeah, as (\"yeah\" . ENTRY);
the rest pair each other harness that ran the whole of the same set on
the same model with its own newest full run.  When Yeah ran alone in its
newest run, the competitor keeps the run it already ran on that set: a
reader without a script sees the side of pi that was measured, and the
picture says that the two were measured in different runs; where no
competitor has run on the set, the picture says that too.  A spot run of
one task is a record too, and it is not what a reader opens on."
  (let* ((fullest (apply #'max 0 (mapcar #'yeah-bench-export--widest index)))
         (full (cl-remove-if-not
                (lambda (entry) (>= (yeah-bench-export--widest entry) fullest))
                index))
         (yeah (seq-find (lambda (entry) (yeah-bench-export--side-of entry "yeah"))
                         full))
         (model (and yeah (or (cdr (assq 'model yeah)) "")))
         (set (and yeah (or (cdr (assq 'set yeah)) "")))
         ;; the competitor is read on the set and the model of the run of
         ;; Yeah: a comparison never mixes task sets or models
         (on-model (cl-remove-if-not
                    (lambda (entry)
                      (and (string-equal (or (cdr (assq 'model entry)) "") model)
                           (string-equal (or (cdr (assq 'set entry)) "") set)))
                    full))
         (names (delete-dups
                 (apply #'append
                        (mapcar (lambda (entry)
                                  (mapcar (lambda (side) (cdr (assq 'harness side)))
                                          (cdr (assq 'sides entry))))
                                on-model))))
         (pair (lambda (harness)
                 (cons harness
                       (seq-find (lambda (entry)
                                   (yeah-bench-export--side-of entry harness))
                                 on-model)))))
    (cons (funcall pair "yeah")
          (mapcar (lambda (name) (funcall pair name))
                  (remove "yeah" names)))))

(defun yeah-bench-export--snapshot-html (data-dir)
  "Return the static picture of the published runs, as HTML.
A reader without JavaScript, and a crawler, sees what the script would
draw first: the match-up of the latest full run of each harness in four
numbers, every task of each side as a glyph, and the table of the runs.
The script replaces it when it runs."
  (let* ((index (yeah-bench-export--index data-dir))
         (match (and index (yeah-bench-export--snapshot-match index)))
         (entry (and match (cdr (car match))))
         (others (cdr match))
         (out "<div class=\"bench-snapshot\">")
         (records-of
          (lambda (an-entry)
            (let ((file (and an-entry
                             (yeah-bench-export--file-string
                              (expand-file-name
                               (concat (cdr (assq 'run an-entry)) ".json")
                               data-dir)))))
              (and file (yeah-bench-export--parse file 'alist)))))
         (version (lambda (an-entry)
                    (if (cdr (assq 'yeah_version an-entry))
                        (concat "v" (cdr (assq 'yeah_version an-entry)))
                      nil)))
         (moment (lambda (an-entry)
                   (yeah-bench-export--moment
                    (yeah-bench-export--when (cdr (assq 'run an-entry)))))))
    (when entry
      (setq out (concat out "<dl class=\"bench-snap\">"))
      (dolist (pair match)
        (let ((side (yeah-bench-export--side-of (cdr pair) (car pair))))
          (setq out (concat out
                            "<div><dt>"
                            (yeah-bench-export--escape (car pair))
                            " passed</dt><dd>"
                            (number-to-string (cdr (assq 'passed side)))
                            "<small> of " (number-to-string (cdr (assq 'tasks side)))
                            "</small><span class=\"bench-snap__when\">"
                            (yeah-bench-export--escape (funcall moment (cdr pair)))
                            "</span></dd></div>"))))
      (setq out (concat out
                        "<div><dt>model</dt><dd class=\"bench-snap--text\">"
                        (yeah-bench-export--escape (or (cdr (assq 'model entry)) "not named"))
                        "</dd></div><div><dt>Yeah</dt><dd class=\"bench-snap--text\">"
                        (yeah-bench-export--escape (or (funcall version entry) "version not kept"))
                        "</dd></div></dl>"
                        "<p class=\"bench-snap__verdict\">"
                        (cond
                         ((not others)
                          (concat "No competitor has run on "
                                  (yeah-bench-export--escape (or (cdr (assq 'set entry)) "this set"))
                                  " yet: the picture compares nothing here."))
                         ((cl-every (lambda (pair)
                                      (string-equal (cdr (assq 'run (cdr pair)))
                                                    (cdr (assq 'run entry))))
                                    others)
                          (concat "Both harnesses ran in the same run, "
                                  (yeah-bench-export--escape (funcall moment entry))
                                  ", on "
                                  (yeah-bench-export--escape (or (cdr (assq 'set entry)) "a set not named"))
                                  "."))
                         (t
                          (concat "Measured in different runs on "
                                  (yeah-bench-export--escape (or (cdr (assq 'set entry)) "a set not named"))
                                  ": Yeah on "
                                  (yeah-bench-export--escape (funcall moment entry))
                                  (when (cdr (assq 'yeah_version entry))
                                    (concat " on v"
                                            (yeah-bench-export--escape (cdr (assq 'yeah_version entry)))))
                                  ", "
                                  (string-join
                                   (mapcar (lambda (pair)
                                             (concat (car pair) " on "
                                                     (yeah-bench-export--escape (funcall moment (cdr pair)))))
                                           others)
                                   ", ")
                                  " -- its latest run on this set.")))
                        " No verdict is drawn: the floors of parity were declared for parity-set-v3 and were not renewed for this set.</p>"))
      (setq out (concat out "<div class=\"bench-snap__tasks\">"))
      (dolist (pair match)
        (let* ((name (car pair))
               (records (funcall records-of (cdr pair))))
          (setq out (concat out "<span class=\"bench-snap__lane"
                            (if (string-equal name "yeah") " is-yeah" " is-other")
                            "\">" (yeah-bench-export--escape name)
                            "</span><ol class=\"bench-snap-strip\" aria-label=\""
                            (yeah-bench-export--escape name)
                            " on every task of the run, in the order of the records\">"))
          (dolist (record (and records
                               (seq-filter (lambda (record)
                                             (equal (cdr (assq 'harness record)) name))
                                           records)))
            (let ((status (or (cdr (assq 'status record)) "")))
              (setq out (concat out
                                "<li class=\"bench-snap-task bench-status--"
                                (replace-regexp-in-string "[^a-z-]" "" status)
                                "\" title=\""
                                (yeah-bench-export--escape
                                 (concat (or (cdr (assq 'title record)) (cdr (assq 'task record)))
                                         ": " status))
                                "\">" (yeah-bench-export--glyph status) "</li>"))))
          (setq out (concat out "</ol>"))))
      (setq out (concat out "</div>")))
    (setq out (concat out
                      "<div class=\"ref-table-wrap\"><table class=\"ref-table bench-table\">"
                      "<caption class=\"visually-hidden\">The published runs</caption>"
                      "<thead><tr><th scope=\"col\">Run</th><th scope=\"col\">Set</th>"
                      "<th scope=\"col\">Model</th><th scope=\"col\">Yeah</th>"
                      "<th scope=\"col\">Passed, by harness</th></tr></thead><tbody>"))
    (dolist (other index)
      (setq out (concat out "<tr><th scope=\"row\">"
                        (yeah-bench-export--escape (funcall moment other))
                        "</th><td>"
                        (yeah-bench-export--escape (or (cdr (assq 'set other)) "—"))
                        "</td><td>"
                        (yeah-bench-export--escape (or (cdr (assq 'model other)) "—"))
                        "</td><td>"
                        (yeah-bench-export--escape (or (funcall version other) "—"))
                        "</td><td>"
                        (string-join
                         (mapcar (lambda (side)
                                   (yeah-bench-export--escape
                                    (format "%s %d of %d"
                                            (cdr (assq 'harness side))
                                            (cdr (assq 'passed side))
                                            (cdr (assq 'tasks side)))))
                                 (cdr (assq 'sides other)))
                         "; ")
                        "</td></tr>")))
    (setq out (concat out "</tbody></table></div>"))
    (setq out (concat out
                      "<p class=\"bench-snap__note\">The numbers are plain JSON under "
                      "<code>data/</code>; a reader with JavaScript sees the charts.</p></div>"))
    out))

(defun yeah-bench-export--moment (instant)
  "Return the INSTANT as a reader reads it: 2026-12-25 15:11.
An instant that is not one is returned as it is."
  (if (and (stringp instant)
           (string-match-p "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}T[0-9]\\{2\\}:[0-9]\\{2\\}" instant))
      (concat (substring instant 0 10) " " (substring instant 11 16))
    (format "%s" (or instant ""))))

(defun yeah-bench-export--write-snapshot (page html)
  "Write HTML into PAGE between the marks of the snapshot; return non-nil.
A page without the two marks, or with them in the wrong order, is left
as it is: the picture belongs to the page that asks for it."
  (let* ((text (yeah-bench-export--file-string page))
         (begin (and text (string-match (regexp-quote yeah-bench-export--snapshot-begin) text)))
         (a (and begin (match-end 0)))
         (end (and a (string-match (regexp-quote yeah-bench-export--snapshot-end) text a)))
         (b (and end (match-beginning 0))))
    (when b
      (yeah-bench-export--write page (concat (substring text 0 a) "\n" html "\n          " (substring text b)))
      t)))

(defun yeah-bench-export (args)
  "Publish one run under site/benchmark/data/ and return the directory."
  (let* ((request (yeah-bench-export--parse-args args))
         (root (yeah-bench-export--root (plist-get request :root)))
         (run (plist-get request :run))
         (cap (plist-get request :cap))
         (data-dir (expand-file-name "site/benchmark/data" root))
         (header (yeah-bench-export--header
                  run root (plist-get request :model) (plist-get request :set)))
         (records (yeah-bench-export--enrich
                   run (yeah-bench-export--records run root)
                   (yeah-bench-export--tasks root) root data-dir))
         (entry (yeah-bench-export--entry run header records))
         (index (cl-remove-if (lambda (other) (equal (cdr (assq 'run other)) run))
                              (yeah-bench-export--index data-dir))))
    ;; The records of the run, one per line, in the order the runner
    ;; wrote them (the number of each record keeps that order).
    (yeah-bench-export--write-array
     (expand-file-name (concat run ".json") data-dir)
     (sort (copy-sequence records)
           (lambda (a b) (< (plist-get a :seq) (plist-get b :seq)))))
    ;; The task set, read from the manifest.
    (yeah-bench-export--write-tasks (expand-file-name "tasks.json" data-dir) root)
    ;; The journals of the runs beyond the cap go first: the index then
    ;; says of every run whether its journals are still there.
    (yeah-bench-export--prune-journals data-dir cap run)
    (yeah-bench-export--write-array
     (expand-file-name "index.json" data-dir)
     (sort (mapcar
            (lambda (an-entry)
              (let ((copy (copy-sequence an-entry)))
                (when (and (equal (cdr (assq 'journals copy)) "present")
                           (not (file-directory-p
                                 (expand-file-name
                                  (concat (cdr (assq 'run copy)) "/sessions")
                                  data-dir))))
                  (setcdr (assq 'journals copy) "pruned"))
                copy))
            (cons entry index))
           (lambda (a b) (string-greaterp (cdr (assq 'run a)) (cdr (assq 'run b))))))
    (message "export-site: %s published -- %d records; %s"
             run (length records)
             (mapconcat (lambda (side)
                          (format "%s %d of %d passed"
                                  (cdr (assq 'harness side))
                                  (cdr (assq 'passed side))
                                  (cdr (assq 'tasks side))))
                        (cdr (assq 'sides entry))
                        "; "))
    ;; The static picture of the runs follows the data, so that a reader
    ;; without a script sees the same latest run the script draws first.
    (yeah-bench-export--write-snapshot
     (expand-file-name "site/benchmark/index.html" root)
     (yeah-bench-export--snapshot-html data-dir))
    data-dir))

(provide 'yeah-bench-export)

(when (and noninteractive
           (member "--export" command-line-args-left))
  ;; The command line after `--': --export RUN [--model M] [--set S] [--cap N].
  (yeah-bench-export (append command-line-args-left nil)))

;;; export-site.el ends here
