;;; check-the-exporter-prints-what-the-runner-wrote.el --- the export is the record, not a reading of it -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The page of the benchmark draws what `bench/export-site.el' writes
;; under `site/benchmark/data/', and nothing checks what the exporter
;; writes.  Until wave i248 it turned every JSON null into the string
;; "null" (`json-parse-string' answers the keyword `:null' and
;; `json-encode' writes a keyword as its name), and all 29 published
;; records said `"result_share":"null"`: the runner had said that it
;; measured nothing, and the site said that the share was a word.
;;
;; This check builds a small checkout in a temporary directory -- a
;; manifest of two tasks, three runs with their records, one with the
;; header the runner writes, one a transcript -- exports the runs into
;; it, and holds the exporter to eleven things:
;;
;;   1. a record of the site is the record of the runner: the same
;;      fields, a number a number, and a null a null; the journal an
;;      external harness prints is published without the events that
;;      repeat others, and the journal of Yeah as it is;
;;   2. no file of the data carries the string "null";
;;   3. the entry of the index says what the header says (the set, the
;;      model, the version, the revision, the end of the run, the note),
;;      what each harness did under `sides', and whether the run is a
;;      comparison; a run without a header says `header: false' and
;;      takes the set and the model from the arguments;
;;   4. tasks.json is the manifest: the set, its categories, and every
;;      task with its title and its category;
;;   5. the journals and the transcripts of the run are published under
;;      the run, and a record names them relative to it;
;;   6. the export is idempotent: the same run exported again writes the
;;      same bytes, whatever order the runs are exported in;
;;   7. a transcript that carries a value the environment holds under the
;;      name of a key is refused, and the refusal names the variable and
;;      never the value;
;;   8. beyond the cap the journals of the older runs are pruned and the
;;      index says so;
;;   9. the static picture of the runs is written into the page between
;;      its two marks: the latest full run of each harness in numbers, a
;;      glyph per task and harness, the table of the runs -- and a page
;;      without the marks is left alone;
;;  10. a newer run of Yeah alone does not hide the competitor: the
;;      picture pairs Yeah's newest run with the latest run of pi on the
;;      same set and says the two were measured in different runs;
;;  11. a run of Yeah alone on a set where no competitor ever ran is
;;      paired with nothing: the picture says so, and never with a run of
;;      another task set.
;;
;; The control of the claim has two halves.  The first reads the null
;; back as a keyword again (`:null-object :null'): every null becomes the
;; string "null", and the first two promises fail by their own
;; assertion.  The second drops the competitors from the match of the
;; static picture (`(remove "yeah" names)' becomes `(list)'): the tenth
;; promise fails -- a newer run of Yeah alone hides the competitor.  A
;; reader may also drop the set from the match of the picture (the
;; `string-equal' on the set becomes `t'): the eleventh promise fails --
;; Yeah is paired with a run of another task set.
;;
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- the exporter prints what the runner wrote; 1 -- it
;; does not.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar yeah-check--root
  (file-name-as-directory
   (expand-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory))))
  "Unused beyond the next line: the directory of this check.")

(setq yeah-check--root (file-name-as-directory (expand-file-name "../.." yeah-check--root)))

(load (expand-file-name "bench/export-site.el" yeah-check--root) nil t)

(defun yeah-check--read (path)
  "Return the text of the file at PATH."
  (with-temp-buffer (insert-file-contents path) (buffer-string)))

(defun yeah-check--write (path text)
  "Write TEXT to PATH, making the directory."
  (make-directory (file-name-directory path) t)
  (let ((coding-system-for-write 'utf-8))
    (with-temp-file path (insert text))))

(defun yeah-check--json (path &optional object-type)
  "Return the JSON at PATH: null is nil, false is `json-false'."
  (json-parse-string (with-temp-buffer (insert-file-contents path) (buffer-string))
                     :object-type (or object-type 'alist)
                     :array-type 'list
                     :null-object nil
                     :false-object json-false))

(defun yeah-check--export (&rest arguments)
  "Export with ARGUMENTS; return nil, or the message of the error."
  (condition-case err
      (progn (yeah-bench-export arguments) nil)
    (error (format "%s" (error-message-string err)))))

(defun yeah-check--digest (directory page)
  "Return the sha256 of every file under DIRECTORY and of PAGE, by name."
  (mapcar (lambda (file)
            (secure-hash 'sha256 (with-temp-buffer (insert-file-contents file)
                                    (buffer-string))))
          (sort (cons page (directory-files-recursively directory "" nil nil t))
                #'string<)))

(let* ((root (make-temp-file "yeah-bench-export" t))
       (data (expand-file-name "site/benchmark/data" root))
       (page (expand-file-name "site/benchmark/index.html" root))
       (plain (expand-file-name "site/benchmark/plain.html" root))
       (new "20991231T235959Z")
       (old "20991230T235959Z")
       (leaky "20991229T235959Z")
       (bare "20991228T235959Z")
       (failures nil))
  (unwind-protect
      (progn
        (yeah-check--write (expand-file-name "VERSION" root) "9.9.9\n")
        ;; The page that asks for the static picture, and one that does not.
        (yeah-check--write page (concat "<div id=\"bench-strip\"><!-- bench-snapshot:begin -->"
                                        "<!-- bench-snapshot:end --></div>\n"))
        (yeah-check--write plain "<div><!-- bench-snapshot:end --><!-- bench-snapshot:begin --></div>\n")
        ;; The manifest of the fixture: two tasks, one set.
        (yeah-check--write
         (expand-file-name "bench/manifest.el" root)
         (concat
          "(defconst yeah-bench-set-id \"fixture-set-v1\" \"The set.\")\n"
          "(defconst yeah-bench-categories '(\"read\" \"edit\") \"The categories.\")\n"
          "(defconst yeah-bench-manifest\n"
          "  '((:id \"a\" :title \"Task A\" :category \"read\" :directory \"a\" :prompt \"p\" :check \"c\")\n"
          "    (:id \"b\" :title \"Task B\" :category \"edit\" :directory \"b\" :prompt \"p\" :check \"c\")))\n"))
        ;; A run with the header the runner writes: Yeah passed a, skipped b;
        ;; pi failed b and printed a transcript.
        (yeah-check--write
         (expand-file-name (concat "bench/results/" new ".jsonl") root)
         (concat
          "{\"task\":\"a\",\"harness\":\"yeah\",\"status\":\"passed\",\"check_exit\":0,\"reason\":\"the check exited 0\",\"input_tokens\":100,\"output_tokens\":10,\"tool_calls\":2,\"model_requests\":2,\"result_share\":0.5,\"wall_clock_seconds\":2.5,\"started_at\":\"2099-12-31T23:59:59Z\",\"check_seconds\":0.25}\n"
          "{\"task\":\"b\",\"harness\":\"yeah\",\"status\":\"skipped\",\"check_exit\":null,\"reason\":\"no provider\",\"input_tokens\":0,\"output_tokens\":0,\"tool_calls\":0,\"model_requests\":0,\"result_share\":null,\"wall_clock_seconds\":0.0,\"started_at\":\"2100-01-01T00:00:02Z\",\"check_seconds\":null}\n"
          "{\"task\":\"b\",\"harness\":\"pi\",\"status\":\"failed\",\"check_exit\":1,\"reason\":\"the check exited 1: wrong\",\"input_tokens\":0,\"output_tokens\":0,\"tool_calls\":0,\"model_requests\":0,\"result_share\":null,\"wall_clock_seconds\":4.0,\"started_at\":\"2100-01-01T00:00:02Z\",\"check_seconds\":0.5,\"transcript\":\"pi--b.log\"}\n"
          "{\"task\":\"a\",\"harness\":\"pi\",\"status\":\"passed\",\"check_exit\":0,\"reason\":\"the check exited 0\",\"input_tokens\":100,\"output_tokens\":20,\"tool_calls\":1,\"model_requests\":1,\"result_share\":null,\"wall_clock_seconds\":3.0,\"started_at\":\"2100-01-01T00:00:06Z\",\"check_seconds\":0.1,\"journal\":\"pi--a.jsonl\"}\n"))
        (yeah-check--write
         (expand-file-name (concat "bench/results/" new ".meta.json") root)
         (concat
          "{\"run\":\"" new "\",\"started_at\":\"2099-12-31T23:59:59Z\",\"finished_at\":\"2100-01-01T00:00:07Z\","
          "\"yeah_version\":\"9.9.9\",\"yeah_commit\":\"0123456789abcdef0123456789abcdef01234567\",\"yeah_dirty\":false,"
          "\"emacs_version\":\"30.2\",\"set\":\"parity-set-v7\",\"tasks\":2,"
          "\"harnesses\":[{\"name\":\"yeah\",\"model\":\"m-yeah\",\"host\":\"h.example\",\"endpoint\":\"/v1/chat/completions\",\"dialect\":\"openai-chat\",\"journal\":\"read\"},"
          "{\"name\":\"pi\",\"model\":null,\"command\":\"pi\",\"dialect\":\"the harness decides\",\"journal\":\"not read\"}],"
          "\"note\":\"a fixture\"}\n"))
        (yeah-check--write
         (expand-file-name (concat "bench/results/" new "/sessions/bench-a.jsonl") root)
         "{\"type\":\"usage\",\"input\":100,\"output\":10}\n")
        (yeah-check--write
         (expand-file-name (concat "bench/results/" new "/sessions/pi--b.log") root)
         "pi says hello\n")
        ;; the journal pi prints: ten events, four of which repeat others
        (yeah-check--write
         (expand-file-name (concat "bench/results/" new "/sessions/pi--a.jsonl") root)
         (concat
          "{\"type\":\"session\",\"id\":\"s1\"}\n"
          "{\"type\":\"turn_start\"}\n"
          "{\"type\":\"message_start\",\"message\":{\"role\":\"system\"}}\n"
          "{\"type\":\"message_start\",\"message\":{\"role\":\"assistant\",\"timestamp\":1}}\n"
          "{\"type\":\"message_end\",\"message\":{\"role\":\"assistant\",\"usage\":{\"input\":100,\"output\":20}}}\n"
          "{\"type\":\"tool_execution_start\",\"toolCallId\":\"c1\",\"toolName\":\"read\"}\n"
          "{\"type\":\"tool_execution_update\",\"toolCallId\":\"c1\",\"partialResult\":{}}\n"
          "{\"type\":\"tool_execution_end\",\"toolCallId\":\"c1\",\"toolName\":\"read\",\"result\":\"x\"}\n"
          "{\"type\":\"turn_end\",\"message\":{\"role\":\"assistant\"}}\n"
          "{\"type\":\"agent_end\",\"messages\":[]}\n"))
        ;; A run older than the header: no meta file, a null in the record.
        (yeah-check--write
         (expand-file-name (concat "bench/results/" old ".jsonl") root)
         "{\"task\":\"a\",\"harness\":\"yeah\",\"status\":\"passed\",\"check_exit\":0,\"reason\":\"the check exited 0\",\"input_tokens\":7,\"output_tokens\":3,\"tool_calls\":1,\"model_requests\":1,\"result_share\":null,\"wall_clock_seconds\":1.0}\n")
        (yeah-check--write
         (expand-file-name (concat "bench/results/" old "/sessions/bench-a.jsonl") root)
         "{\"type\":\"usage\",\"input\":7,\"output\":3}\n")
        ;; A run whose transcript carries a key of the environment.
        (setenv "YEAH_FIXTURE_API_KEY" "fixture-secret-value-12345")
        (yeah-check--write
         (expand-file-name (concat "bench/results/" leaky ".jsonl") root)
         "{\"task\":\"a\",\"harness\":\"pi\",\"status\":\"passed\",\"check_exit\":0,\"reason\":\"the check exited 0\",\"input_tokens\":0,\"output_tokens\":0,\"tool_calls\":0,\"model_requests\":0,\"result_share\":null,\"wall_clock_seconds\":3.0,\"transcript\":\"pi--a.log\"}\n")
        (yeah-check--write
         (expand-file-name (concat "bench/results/" leaky "/sessions/pi--a.log") root)
         "the key is fixture-secret-value-12345 and this must never be published\n")
        ;; A run with no journal and no transcript.
        (yeah-check--write
         (expand-file-name (concat "bench/results/" bare ".jsonl") root)
         "{\"task\":\"a\",\"harness\":\"yeah\",\"status\":\"skipped\",\"check_exit\":null,\"reason\":\"no provider\",\"input_tokens\":0,\"output_tokens\":0,\"tool_calls\":0,\"model_requests\":0,\"result_share\":null,\"wall_clock_seconds\":0.0}\n")

        ;; 7. the secret is refused before it reaches the data.
        (let ((answer (yeah-check--export "--export" leaky "--root" root "--model" "m")))
          (unless (and answer
                       (string-match-p "carries the value of YEAH_FIXTURE_API_KEY" answer)
                       (not (string-match-p "fixture-secret-value" answer)))
            (push (format "the export of a transcript that carries a key answered %S" answer)
                  failures))
          (when (file-exists-p (expand-file-name (concat leaky ".json") data))
            (push "the run of the leaking transcript reached the data" failures)))

        ;; The old run: no header, the set and the model from the arguments.
        (let ((answer (yeah-check--export "--export" old "--root" root
                                          "--model" "old-model" "--set" "parity-set-v9")))
          (when answer
            (push (format "the export of the old run failed: %s" answer) failures)))
        ;; The new run: the header is the source; the cap prunes the older journals.
        (let ((answer (yeah-check--export "--export" new "--root" root "--cap" "1")))
          (when answer
            (push (format "the export of the new run failed: %s" answer) failures)))
        ;; A bare run, exported last: the order of the exports is not the order of the index.
        (let ((answer (yeah-check--export "--export" bare "--root" root)))
          (when answer
            (push (format "the export of the bare run failed: %s" answer) failures)))

        ;; 1. a record of the site is the record of the runner.
        (let* ((records (yeah-check--json (expand-file-name (concat new ".json") data)))
               (first (nth 0 records))
               (second (nth 1 records))
               (third (nth 2 records)))
          (unless (= (length records) 4)
            (push (format "the run of four records is published as %d" (length records)) failures))
          (unless (equal (mapcar (lambda (record) (alist-get 'seq record)) records) '(1 2 3 4))
            (push "the records are not in the order the runner wrote them" failures))
          (unless (equal (alist-get 'result_share first) 0.5)
            (push (format "the share 0.5 is published as %S" (alist-get 'result_share first)) failures))
          (unless (and (null (alist-get 'check_exit second))
                       (null (alist-get 'result_share second))
                       (null (alist-get 'check_seconds second))
                       (null (alist-get 'journal second)))
            (push (format "a null of the runner is published as %S" second) failures))
          (unless (and (equal (alist-get 'title first) "Task A")
                       (equal (alist-get 'category first) "read")
                       (equal (alist-get 'category third) "edit"))
            (push "a record does not carry the title and the category of its task" failures))
          (unless (and (equal (alist-get 'check_seconds first) 0.25)
                       (equal (alist-get 'started_at first) "2099-12-31T23:59:59Z"))
            (push "the instant and the time of the check do not survive" failures))
          (unless (equal (alist-get 'transcript third) "sessions/pi--b.log")
            (push (format "the transcript is named %S" (alist-get 'transcript third)) failures))
          (unless (equal (alist-get 'journal (nth 3 records)) "sessions/pi--a.jsonl")
            (push (format "the journal of pi is named %S" (alist-get 'journal (nth 3 records))) failures)))
        ;; 1c. the journal an external harness prints is published without
        ;;     the events that repeat others, and with every event the
        ;;     page reads; the journal of Yeah is published as it is.
        (let* ((published (expand-file-name (concat new "/sessions/pi--a.jsonl") data))
               (lines (split-string (yeah-check--read published) "\n" t)))
          (unless (and (= (length lines) 6)
                       (not (string-match-p "agent_end\|turn_end\|tool_execution_update\|\"role\":\"system\""
                                            (yeah-check--read published)))
                       (string-match-p "message_end" (yeah-check--read published)))
            (push (format "the journal of pi is published as %d lines; six were expected, without the events that repeat others"
                          (length lines))
                  failures)))
        (unless (equal (yeah-check--read (expand-file-name (concat new "/sessions/bench-a.jsonl") data))
                       "{\"type\":\"usage\",\"input\":100,\"output\":10}\n")
          (push "the journal of Yeah is not published as it is" failures))
        ;; 2. no file says null as a word.
        (dolist (file (directory-files-recursively data "" nil nil t))
          (when (string-match-p "\"null\"" (with-temp-buffer (insert-file-contents file)
                                             (buffer-string)))
            (push (format "%s carries the string null" (file-name-nondirectory file)) failures)))
        ;; 3. the index.
        (let* ((index (yeah-check--json (expand-file-name "index.json" data)))
               (entry (nth 0 index))
               (older (nth 1 index))
               (sides (alist-get 'sides entry))
               (yeah (nth 0 sides))
               (pi (nth 1 sides)))
          (unless (equal (mapcar (lambda (e) (alist-get 'run e)) index)
                         (list new old bare))
            (push (format "the index lists %S" (mapcar (lambda (e) (alist-get 'run e)) index)) failures))
          (unless (and (equal (alist-get 'set entry) "parity-set-v7")
                       (equal (alist-get 'model entry) "m-yeah")
                       (equal (alist-get 'yeah_version entry) "9.9.9")
                       (equal (alist-get 'yeah_commit entry)
                              "0123456789abcdef0123456789abcdef01234567")
                       (eq (alist-get 'yeah_dirty entry) json-false)
                       (eq (alist-get 'header entry) t)
                       (eq (alist-get 'compare entry) t)
                       (equal (alist-get 'finished_at entry) "2100-01-01T00:00:07Z")
                       (equal (alist-get 'note entry) "a fixture")
                       (equal (alist-get 'journals entry) "present"))
            (push (format "the entry does not say what the header says: %S" entry) failures))
          (unless (and (= (alist-get 'tasks yeah) 2)
                       (= (alist-get 'passed yeah) 1)
                       (= (alist-get 'skipped yeah) 1)
                       (eq (alist-get 'tokens_known yeah) t)
                       (equal (alist-get 'wall_clock_median yeah) 1.25)
                       (= (alist-get 'tasks pi) 2)
                       (= (alist-get 'failed pi) 1)
                       (= (alist-get 'passed pi) 1)
                       (= (alist-get 'transcripts pi) 1)
                       (equal (alist-get 'journal pi) "read")
                       (eq (alist-get 'tokens_known pi) t)
                       (null (alist-get 'model pi)))
            (push (format "the sides do not say what each harness did: %S" sides) failures))
          (unless (and (equal (alist-get 'set older) "parity-set-v9")
                       (equal (alist-get 'model older) "old-model")
                       (eq (alist-get 'header older) json-false)
                       (eq (alist-get 'compare older) json-false)
                       (null (alist-get 'yeah_commit older))
                       ;; no git answers in the fixture, so no version is known:
                       ;; the VERSION of the checkout today is not the version of that day
                       (null (alist-get 'yeah_version older)))
            (push (format "the old run does not say that its header is a recovery: %S" older) failures)))
        ;; 9. the static picture is written between the marks of the page.
        (let ((text (yeah-check--read page)))
          (unless (and (= (length (split-string text "<!-- bench-snapshot:begin -->")) 2)
                       (= (length (split-string text "<!-- bench-snapshot:end -->")) 2)
                       (string-match-p "Both harnesses ran in the same run, 2099-12-31 23:59, on parity-set-v7" text)
                       (= (length (split-string text "class=\"bench-snap-task ")) 5)
                       (string-match-p "yeah passed</dt><dd>1<small> of 2</small><span class=\"bench-snap__when\">2099-12-31 23:59" text)
                       (string-match-p "pi passed</dt><dd>1<small> of 2</small><span class=\"bench-snap__when\">2099-12-31 23:59" text)
                       (string-match-p "No verdict is drawn" text)
                       (string-match-p ">2099-12-30 23:59</th><td>parity-set-v9</td><td>old-model</td><td>—</td><td>yeah 1 of 1</td>" text))
            (push (format "the static picture between the marks of the page is not what the runs say: %s"
                          (truncate-string-to-width (string-trim text) 400))
                  failures)))
        (unless (equal (yeah-check--read plain)
                       "<div><!-- bench-snapshot:end --><!-- bench-snapshot:begin --></div>\n")
          (push "a page whose marks are in the wrong order was written" failures))
        ;; 4. tasks.json is the manifest.
        (let ((tasks (yeah-check--json (expand-file-name "tasks.json" data))))
          (unless (and (equal (alist-get 'set tasks) "fixture-set-v1")
                       (equal (alist-get 'categories tasks) '("read" "edit"))
                       (equal (mapcar (lambda (task) (list (alist-get 'id task)
                                                           (alist-get 'title task)
                                                           (alist-get 'category task)))
                                      (alist-get 'tasks tasks))
                              '(("a" "Task A" "read") ("b" "Task B" "edit"))))
            (push (format "tasks.json is not the manifest: %S" tasks) failures)))
        ;; 5. the journals and the transcripts are under the run.
        (dolist (name (list (concat new "/sessions/bench-a.jsonl")
                            (concat new "/sessions/pi--b.log")))
          (unless (file-exists-p (expand-file-name name data))
            (push (format "%s is not published" name) failures)))
        ;; 8. the cap pruned the journals of the older run and the index says so.
        (when (file-exists-p (expand-file-name (concat old "/sessions") data))
          (push "the journals of the run beyond the cap are still there" failures))
        (let ((index (yeah-check--json (expand-file-name "index.json" data))))
          (unless (equal (mapcar (lambda (e) (alist-get 'journals e)) index)
                         '("present" "pruned" "none"))
            (push (format "the index does not say which journals are gone: %S"
                          (mapcar (lambda (e) (alist-get 'journals e)) index))
                  failures)))
        ;; 6. the export is idempotent.
        (let ((before (yeah-check--digest data page)))
          (yeah-check--export "--export" old "--root" root "--model" "old-model"
                              "--set" "parity-set-v9")
          (yeah-check--export "--export" new "--root" root "--cap" "1")
          (unless (equal before (yeah-check--digest data page))
            (push "a second export of the same runs wrote other bytes" failures))))
        ;; 10. a newer run of Yeah alone does not hide the competitor: the
        ;;     picture pairs Yeah's newest run with the latest run of pi
        ;;     on the same set, and says the two were measured apart.
        (yeah-check--write
         (expand-file-name "bench/results/21000101T000000Z.jsonl" root)
         (concat
          "{\"task\":\"a\",\"harness\":\"yeah\",\"status\":\"passed\",\"check_exit\":0,\"reason\":\"the check exited 0\",\"input_tokens\":5,\"output_tokens\":1,\"tool_calls\":1,\"model_requests\":1,\"result_share\":1,\"wall_clock_seconds\":2.0}\n"
          "{\"task\":\"b\",\"harness\":\"yeah\",\"status\":\"passed\",\"check_exit\":0,\"reason\":\"the check exited 0\",\"input_tokens\":5,\"output_tokens\":1,\"tool_calls\":1,\"model_requests\":1,\"result_share\":1,\"wall_clock_seconds\":2.0}\n"))
        (yeah-check--export "--export" "21000101T000000Z" "--root" root "--model" "m-yeah" "--set" "parity-set-v7")
        (let ((text (yeah-check--read page)))
          (unless (and (string-match-p "Measured in different runs on parity-set-v7: Yeah on 2100-01-01 00:00, pi on 2099-12-31 23:59 -- its latest run on this set" text)
                       (string-match-p "yeah passed</dt><dd>2<small> of 2</small><span class=\"bench-snap__when\">2100-01-01 00:00" text)
                       (string-match-p "pi passed</dt><dd>1<small> of 2</small><span class=\"bench-snap__when\">2099-12-31 23:59" text)
                       ;; the strips: Yeah's two tasks of its own run, pi's two of its
                       (= (length (split-string text "class=\"bench-snap-task ")) 5)
                       (string-match-p "class=\"bench-snap-task bench-status--failed\" title=\"Task b: failed\">✗" text))
            (push (format "a newer run of Yeah alone hid the competitor in the static picture: %s"
                          (truncate-string-to-width (string-trim text) 400))
                  failures)))
        ;; 11. a run of Yeah alone on a set where no competitor ever ran:
        ;;     the picture says so; it neither pairs Yeah with a run of
        ;;     another set nor says that both harnesses ran together.
        (yeah-check--write
         (expand-file-name "bench/results/21000102T000000Z.jsonl" root)
         (concat
          "{\"task\":\"a\",\"harness\":\"yeah\",\"status\":\"passed\",\"check_exit\":0,\"reason\":\"the check exited 0\",\"input_tokens\":5,\"output_tokens\":1,\"tool_calls\":1,\"model_requests\":1,\"result_share\":1,\"wall_clock_seconds\":2.0}\n"
          "{\"task\":\"b\",\"harness\":\"yeah\",\"status\":\"passed\",\"check_exit\":0,\"reason\":\"the check exited 0\",\"input_tokens\":5,\"output_tokens\":1,\"tool_calls\":1,\"model_requests\":1,\"result_share\":1,\"wall_clock_seconds\":2.0}\n"))
        (yeah-check--export "--export" "21000102T000000Z" "--root" root "--model" "m-yeah"
                            "--set" "parity-set-v8")
        (let ((text (yeah-check--read page)))
          (unless (string-match-p "No competitor has run on parity-set-v8 yet: the picture compares nothing here" text)
            (push (format "a run of Yeah alone on a set no competitor ran on does not say so in the static picture: %s"
                          (truncate-string-to-width (string-trim text) 400))
                  failures))
          (when (string-match-p "Both harnesses ran in the same run, 2100-01-02 00:00" text)
            (push "the picture says that both harnesses ran together where no competitor ever ran" failures))
          (when (string-match-p "Measured in different runs on parity-set-v8" text)
            (push "the picture paired Yeah with a run of another task set" failures)))
    (unwind-protect
        (progn (setenv "YEAH_FIXTURE_API_KEY" nil)
               (ignore-errors (delete-directory root t)))))
  (dolist (failure failures)
    (message "bench-export: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-exporter-prints-what-the-runner-wrote.el ends here
