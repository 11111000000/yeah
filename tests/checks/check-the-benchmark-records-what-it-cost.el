;;; check-the-benchmark-records-what-it-cost.el --- the ledger of the benchmark says what a run cost -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The benchmark of the project answered one question -- did the task pass --
;; and the answer was a verdict without a price.  The journal of a run already
;; holds the price: every request of the run wrote a record of the usage with
;; the tokens of the request, and every call of a tool wrote a record of the
;; end of the call.  The runner of the benchmark read none of it, so a run that
;; solved the task in three calls and a run that solved it in a hundred looked
;; the same in the ledger of the measurements.
;;
;; The comparison with another harness therefore could not be a comparison of
;; what the tasks cost: it was a comparison of the counts of the tasks.
;;
;; Three things are checked here.
;;
;; 1. The reader of the cost says what the journal of a run holds: the input
;;    tokens, the output tokens, the number of the calls of the tools and the
;;    number of the requests to the model.
;; 2. The record of a measurement carries the cost, and the file of the results
;;    writes it -- the tokens, the calls, the requests and the wall-clock of
;;    the run.
;; 3. A journal that is not there, and a journal that a run left half written,
;;    are read without dying and without a price.
;; 4. The reader says what share of the results of the tools reached the
;;    model.  Until wave i250 the ratio was computed inside the loop and
;;    thrown away: the reader answered nil for every journal, every
;;    published record said null, and the byte-compiler had been saying
;;    "value from call to / is unused" the whole time -- nobody compiled
;;    the bench.
;; 5. The record says when the task ran and how long its check took.
;; 6. The header of a run names the version of Yeah, its revision, the task
;;    set and what each harness ran on, survives its file, and never
;;    carries a key of a command template.
;; 7. A task of a category outside the closed list is a malformed task.
;;
;; The control of the claim is the reader that counts nothing: when it is
;; replaced by a reader that answers zeros, the check must fail.
;;
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- the benchmark records what a run cost; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'seq)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(load (expand-file-name "bench/run-bench.el" (yeah-check--root)) nil t)

(defun yeah-check--write-journal (path records)
  "Write RECORDS into the journal at PATH, one record per line."
  (with-temp-file path
    (dolist (record records)
      (insert (json-encode record))
      (insert "\n"))))

(defun yeah-check--file-holds (file needle)
  "Return non-nil when FILE holds NEEDLE."
  (with-temp-buffer
    (insert-file-contents file)
    (goto-char (point-min))
    (and (re-search-forward (regexp-quote needle) nil t) t)))

(defun yeah-check--field (header name)
  "Return the field NAME of the alist HEADER, keyed by the JSON names."
  (cdr (assoc name header)))

(defun yeah-check--usage (input output)
  "Return a record of the usage of a request."
  (list (cons 'type "usage")
        (cons 'input input)
        (cons 'output output)))

(defun yeah-check--tool-end (name)
  "Return a record of the end of the call of the tool NAME."
  (list (cons 'type "tool-end") (cons 'tool name)))

(let* ((failures nil)
       (root (make-temp-file "yeah-bench-cost" t))
       (journal (expand-file-name "run.jsonl" root))
       (result nil))

  (unwind-protect
      (progn
        ;; 1. the reader says what the journal holds.
        (yeah-check--write-journal
         journal
         (list (yeah-check--usage 100 20)
               (yeah-check--usage 50 5)
               (yeah-check--tool-end "read")
               (yeah-check--tool-end "edit")
               (list (cons 'type "assistant-message"))))
        (let ((cost (yeah-bench--journal-cost journal)))
          (unless (equal (alist-get :input-tokens cost) 150)
            (push (format "the reader says %S input tokens and the journal holds 150"
                          (alist-get :input-tokens cost))
                  failures))
          (unless (equal (alist-get :output-tokens cost) 25)
            (push (format "the reader says %S output tokens and the journal holds 25"
                          (alist-get :output-tokens cost))
                  failures))
          (unless (equal (alist-get :tool-calls cost) 2)
            (push (format "the reader says %S calls of tools and the journal holds 2"
                          (alist-get :tool-calls cost))
                  failures))
          (unless (equal (alist-get :model-requests cost) 2)
            (push (format "the reader says %S requests to the model and the journal holds 2"
                          (alist-get :model-requests cost))
                  failures)))

        ;; 1b. the journal an external harness prints as JSON lines is read
        ;;     the same way: the end of a message of the assistant is a
        ;;     request, the end of a turn is not, and the end of an
        ;;     execution of a tool is a call.
        (yeah-check--write-journal
         journal
         (list (list (cons 'type "message_end")
                     (cons 'message (list (cons 'role "assistant")
                                          (cons 'usage (list (cons 'input 100)
                                                             (cons 'output 20))))))
               (list (cons 'type "tool_execution_end"))
               (list (cons 'type "message_end")
                     (cons 'message (list (cons 'role "assistant")
                                          (cons 'usage (list (cons 'input 300)
                                                             (cons 'output 5))))))
               (list (cons 'type "turn_end")
                     (cons 'message (list (cons 'role "assistant")
                                          (cons 'usage (list (cons 'input 400)
                                                             (cons 'output 25))))))))
        (let ((cost (yeah-bench--journal-cost journal)))
          (unless (and (equal (alist-get :input-tokens cost) 400)
                       (equal (alist-get :output-tokens cost) 25)
                       (equal (alist-get :model-requests cost) 2)
                       (equal (alist-get :tool-calls cost) 1))
            (push (format "the reader of a journal an external harness prints says %S; the journal holds 400 in, 25 out, 2 requests and 1 call" cost)
                  failures)))
        (unless (yeah-bench--json-lines-p "{\"type\":\"a\"}\n{\"type\":\"b\"}\n")
          (push "two JSON lines with a type are not read as a journal" failures))
        (when (yeah-bench--json-lines-p "hello\n{\"type\":\"b\"}\n")
          (push "a transcript that starts with prose is read as a journal" failures))
        ;; The journal of Yeah goes back for the record of the measurement.
        (yeah-check--write-journal
         journal
         (list (yeah-check--usage 100 20)
               (yeah-check--usage 50 5)
               (yeah-check--tool-end "read")
               (yeah-check--tool-end "edit")))

        ;; 2. the record of a measurement carries the cost.
        (let* ((measurement (list :task "a-task"
                                   :harness "yeah"
                                   :status "passed"
                                   :check-exit 0
                                   :reason "the check exited 0"
                                   :cost (cons (cons :wall-clock-seconds 1.5)
                                               (yeah-bench--journal-cost journal))))
               (file (expand-file-name "result.jsonl" root)))
          (yeah-bench--write-result file measurement)
          (setq result file)
          (let* ((text (with-temp-buffer (insert-file-contents file)
                         (buffer-string)))
                 (record (json-parse-string text :object-type 'alist)))
            (unless (equal (alist-get 'input_tokens record) 150)
              (push (format "the record of the measurement says %S input tokens and the journal holds 150"
                            (alist-get 'input_tokens record))
                    failures))
            (unless (equal (alist-get 'tool_calls record) 2)
              (push (format "the record of the measurement says %S calls of tools and the journal holds 2"
                            (alist-get 'tool_calls record))
                    failures))
            (unless (equal (alist-get 'wall_clock_seconds record) 1.5)
              (push (format "the record of the measurement says %S seconds and the run took 1.5"
                            (alist-get 'wall_clock_seconds record))
                    failures))
            ;; the old shape of a result still reads: the old fields are there.
            (unless (equal (alist-get 'status record) "passed")
              (push "the record of the measurement lost the status it always had"
                    failures))))

        ;; 2c. the wall-clock is measured by the runner and not read from the
        ;;     journal: a journal holds no record of the time.
        (unless (yeah-check--file-holds (expand-file-name "bench/run-bench.el"
                                                           (yeah-check--root))
                                         ":wall-clock-seconds")
          (push "the runner does not measure the wall-clock of the run" failures))
        (unless (yeah-check--file-holds (expand-file-name "bench/run-bench.el"
                                                           (yeah-check--root))
                                         "float-time")
          (push "the runner does not hold the clock of the run" failures))

        ;; 3. a journal that is not there and a journal that is half written.
        (let ((cost (yeah-bench--journal-cost (expand-file-name "no-such.jsonl" root))))
          (unless (and (equal (alist-get :input-tokens cost) 0)
                       (equal (alist-get :tool-calls cost) 0))
            (push "a journal that is not there is read with a price" failures)))
        (yeah-check--write-journal journal (list (yeah-check--usage 7 3)))
        (with-temp-file journal (insert "{\"type\":\"usage\",\"input\":7"))
        (let ((cost (yeah-bench--journal-cost journal)))
          (unless (and (integerp (alist-get :input-tokens cost))
                       (integerp (alist-get :tool-calls cost)))
            (push "a journal that a run left half written is not read" failures)))

        ;; 4. the reader says what share of the results reached the model.
        (let* ((big (make-string 5000 ?x))
               (share
                (progn
                  (yeah-check--write-journal
                   journal
                   (list (list (cons 'type "tool-end") (cons 'tool "read")
                               (cons 'payload "0123456789"))
                         (list (cons 'type "tool-end") (cons 'tool "bash")
                               (cons 'payload big))
                         (yeah-check--usage 300 30)))
                  (yeah-bench--journal-result-share journal))))
          (unless (numberp share)
            (push (format "the reader says the share of the results is %S for a journal that holds two results"
                          share)
                  failures))
          (when (numberp share)
            (unless (and (> share 0.11) (< share 0.13))
              (push (format "the reader says the share is %S; a result of 10 characters read whole and a result of 5000 folded to %d give about 0.12"
                            share (length (yeah-context-fold big)))
                    failures))))
        (yeah-check--write-journal journal (list (yeah-check--usage 7 3)))
        (let ((share (yeah-bench--journal-result-share journal)))
          (unless (null share)
            (push (format "the reader says the share of no result is %S; nothing was measured"
                          share)
                  failures)))

        ;; 5. the record says when the task ran and how long its check took.
        (let ((file (expand-file-name "result-time.jsonl" root)))
          (yeah-bench--write-result
           file
           (list :task "a-task" :harness "yeah" :status "passed" :check-exit 0
                 :reason "the check exited 0"
                 :started-at "2026-12-25T13:40:05Z" :check-seconds 0.75
                 :cost (list (cons :wall-clock-seconds 1.5))))
          (let ((record (json-parse-string
                         (with-temp-buffer (insert-file-contents file)
                           (buffer-string))
                         :object-type 'alist)))
            (unless (equal (alist-get 'started_at record) "2026-12-25T13:40:05Z")
              (push (format "the record says the task ran at %S and the measurement said 2026-12-25T13:40:05Z"
                            (alist-get 'started_at record))
                    failures))
            (unless (equal (alist-get 'check_seconds record) 0.75)
              (push (format "the record says the check took %S and the measurement said 0.75"
                            (alist-get 'check_seconds record))
                    failures))))

        ;; 6. the header of a run: what a reader needs before comparing.
        (let ((saved-model (getenv "YEAH_TEST_MODEL"))
              (saved-named (getenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER"))
              (saved-template (getenv "YEAH_BENCH_EXTERNAL_COMMAND"))
              (saved-name (getenv "YEAH_BENCH_EXTERNAL_NAME"))
              (saved-note (getenv "YEAH_BENCH_NOTE")))
          (unwind-protect
              (let* ((tasks (yeah-bench--manifest))
                     (version (yeah-bench--version))
                     header file text read)
                (setenv "YEAH_TEST_MODEL" nil)
                (setenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER" nil)
                ;; A template may carry a key: the header must not.
                (setenv "YEAH_BENCH_EXTERNAL_COMMAND"
                        "opencode run --api-key sk-SECRETSECRETSECRETSECRET1234 %workspace% %prompt%")
                (setenv "YEAH_BENCH_EXTERNAL_NAME" "opencode")
                (setenv "YEAH_BENCH_NOTE" "  the first comparison on the standing set  ")
                (setq header (yeah-bench--run-header
                              "20261225T134005Z" "2026-12-25T13:40:05Z"
                              tasks (yeah-bench--harnesses)))
                (unless (and (stringp version) (> (length version) 0)
                             (equal (yeah-check--field header "yeah_version") version))
                  (push (format "the header names the version %S and the checkout carries %S"
                                (yeah-check--field header "yeah_version") version)
                        failures))
                (unless (string-match-p "\\`[0-9a-f]\\{40\\}\\'"
                                        (or (yeah-check--field header "yeah_commit") ""))
                  (push (format "the header names the revision %S"
                                (yeah-check--field header "yeah_commit"))
                        failures))
                (unless (memq (yeah-check--field header "yeah_dirty") (list t json-false))
                  (push (format "the header says the tree is dirty: %S"
                                (yeah-check--field header "yeah_dirty"))
                        failures))
                (unless (equal (yeah-check--field header "set") yeah-bench-set-id)
                  (push (format "the header names the set %S and the manifest declares %S"
                                (yeah-check--field header "set") yeah-bench-set-id)
                        failures))
                (unless (equal (yeah-check--field header "tasks") (length tasks))
                  (push (format "the header says %S tasks and the set holds %d"
                                (yeah-check--field header "tasks") (length tasks))
                        failures))
                (let ((yeah (nth 0 (yeah-check--field header "harnesses")))
                      (other (nth 1 (yeah-check--field header "harnesses"))))
                  (unless (and (equal (yeah-check--field yeah "name") "yeah")
                               (equal (yeah-check--field yeah "model") "glm-5.3-flash")
                               (stringp (yeah-check--field yeah "host")))
                    (push (format "the header says the Yeah harness ran on %S" yeah)
                          failures))
                  (unless (and (equal (yeah-check--field other "name") "opencode")
                               (null (yeah-check--field other "model"))
                               (equal (yeah-check--field other "command") "opencode"))
                    (push (format "the header says the external harness ran on %S; the model is not the runner's to know and the command is its first word"
                                  other)
                          failures)))
                (unless (equal (yeah-check--field header "note")
                               "the first comparison on the standing set")
                  (push (format "the header carries the note %S"
                                (yeah-check--field header "note"))
                        failures))
                (setq file (yeah-bench--write-header "20991231T235959Z" header root)
                      text (with-temp-buffer (insert-file-contents file)
                                            (buffer-string))
                      read (json-parse-string text :object-type 'alist))
                (when (string-match-p "sk-SECRET" text)
                  (push "a key of the command template reached the header of the run"
                        failures))
                (unless (equal (alist-get 'yeah_commit read)
                               (yeah-check--field header "yeah_commit"))
                  (push "the revision does not survive the file of the header" failures))
                (unless (memq (alist-get 'finished_at read) '(nil :null))
                  (push "the header of a run that did not end says it ended" failures))
                (unless (equal (alist-get 'started_at read) "2026-12-25T13:40:05Z")
                  (push "the start of the run does not survive the file of the header"
                        failures))
                ;; A clean tree is a fact of the tree, so git is asked
                ;; nothing here: the dirty flag of a clean tree is false,
                ;; whatever the state of the checkout the check runs in.
                (let ((clean (cl-letf (((symbol-function 'yeah-bench--git)
                                        (lambda (_argument) nil)))
                            (yeah-bench--run-header "20261225T134005Z"
                                                    "2026-12-25T13:40:05Z"
                                                    tasks nil))))
                  (unless (eq (yeah-check--field clean "yeah_dirty") json-false)
                    (push (format "the header of a clean tree says dirty %S"
                                  (yeah-check--field clean "yeah_dirty"))
                          failures)))
                (let ((finished (yeah-bench--finish-header header "2100-01-01T00:00:07Z")))
                  (unless (and (= (cl-count-if (lambda (pair)
                                                 (equal (car pair) "finished_at"))
                                               finished)
                                  1)
                               (equal (yeah-check--field finished "finished_at")
                                      "2100-01-01T00:00:07Z"))
                    (push "the finished header does not carry one instant of its end"
                          failures))))
        ;; 6b. the output of a command is the output of the command, and a
        ;;     transcript goes under the sessions of the run.
        (let ((result (yeah-bench--run root (list "sh" "-c" "echo hello") 10)))
          (unless (equal (cdr result) "hello\n")
            (push (format "the output of a command carries %S" (cdr result)) failures)))
        ;; The standard output can be kept apart from the error output: a
        ;; journal with a warning in it is a transcript.
        (let* ((errors (generate-new-buffer " *yeah-check-stderr*"))
               (result (yeah-bench--run root (list "sh" "-c"
                                                   "echo out; echo err 1>&2")
                                        10 errors))
               (said (with-current-buffer errors (buffer-string))))
          (kill-buffer errors)
          (unless (and (equal (cdr result) "out\n") (equal said "err\n"))
            (push (format "the output %S and the error %S are not kept apart"
                          (cdr result) said)
                  failures)))
        (let* ((sessions (expand-file-name "transcript" root))
               (name (yeah-bench--write-transcript sessions "pi" "a-task" "pi says hello" nil)))
          (unless (and (equal name "pi--a-task.log")
                       (file-exists-p (expand-file-name "sessions/pi--a-task.log" sessions)))
            (push (format "the transcript %S is not under the sessions of the run" name)
                  failures))
          (unless (null (yeah-bench--write-transcript sessions "pi" "quiet" "" nil))
            (push "a harness that printed nothing has a transcript" failures))
        ;; A journal is kept without the deltas, in whole lines, and a
        ;; journal too long for the limit says so in a line of its own.
        (let* ((journal (concat "{\"type\":\"message_update\",\"delta\":\"a\"}\n"
                                "{\"type\":\"message_end\",\"message\":{\"role\":\"assistant\"}}\n"))
               (name (yeah-bench--write-transcript sessions "pi" "j-task" journal t))
               (kept (with-temp-buffer
                       (insert-file-contents
                        (expand-file-name name (expand-file-name "sessions" sessions)))
                       (buffer-string))))
          (unless (and (equal name "pi--j-task.jsonl")
                       (equal kept "{\"type\":\"message_end\",\"message\":{\"role\":\"assistant\"}}\n"))
            (push (format "the journal %S is kept as %S" name kept) failures))))
            (if saved-model (setenv "YEAH_TEST_MODEL" saved-model)
              (setenv "YEAH_TEST_MODEL" nil))
            (if saved-named
                (setenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER" saved-named)
              (setenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER" nil))
            (if saved-template
                (setenv "YEAH_BENCH_EXTERNAL_COMMAND" saved-template)
              (setenv "YEAH_BENCH_EXTERNAL_COMMAND" nil))
            (if saved-name (setenv "YEAH_BENCH_EXTERNAL_NAME" saved-name)
              (setenv "YEAH_BENCH_EXTERNAL_NAME" nil))
            (if saved-note (setenv "YEAH_BENCH_NOTE" saved-note)
              (setenv "YEAH_BENCH_NOTE" nil))))

        ;; 7. a task of a category outside the closed list is malformed.
        (let ((task (copy-sequence (car (yeah-bench--manifest)))))
          (plist-put task :category "vibes")
          (unless (seq-find (lambda (problem)
                              (string-match-p "category" problem))
                            (yeah-bench--problems task))
            (push "a task of a category outside the closed list is not a problem for the runner"
                  failures))))
    (dolist (file (list journal result))
      (ignore-errors (delete-file file)))
    (ignore-errors (delete-directory root t)))

  (dolist (failure failures)
    (message "bench-cost: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-benchmark-records-what-it-cost.el ends here
