;;; manifest.el --- the task set of the Yeah benchmark -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The task set of the comparative benchmark, and the single place the runner
;; reads it from.  Loading this file has no effect besides defining the
;; constant below: it creates nothing, runs nothing and reads no environment.
;;
;; Every entry is a plist:
;;
;;   :id         the stable name of the task
;;   :title      the human-readable title
;;   :category   the kind of work the task asks for, one of
;;               `yeah-bench-categories' (read, edit, command, docs,
;;               emacs, skill, language)
;;   :directory  the directory of the task, relative to the root of the checkout
;;   :prompt     the exact prompt the person gives the agent
;;   :check      the command that judges the task, run in the task workspace
;;
;; The prompt holds the literal text `%workspace%'.  The runner replaces it
;; with the absolute path of the task workspace before the prompt reaches any
;; harness, so that the same task can be run in a fresh temporary workspace
;; and still name an absolute path.  Every other character is the person's
;; own text.
;;
;; The check command is a shell command line.  A word that starts with `./' is
;; resolved against the directory of the task, every other word is passed on
;; as it is; the command runs with the task workspace as its working
;; directory.
;;
;; The file also names the set itself (`yeah-bench-set-id') and the closed
;; list of the categories of work (`yeah-bench-categories').  The page of
;; the benchmark draws a chart by category, and a task whose category is
;; not in the list is a malformed task: the self-check says so.
;;
;; This set is `parity-set-v4', the standing set of the parity benchmark
;; (v3 declared 2026-12-11, docs/PLAN.md §13; v4 added the Russian answer,
;; the two-file aggregate and the corrupted-input tasks on 2026-12-20).
;; A changed set is a new version, and no comparison ever mixes versions.

;;; Code:

(defconst yeah-bench-set-id "parity-set-v4"
  "The id of the task set this file declares.
A changed set is a new version, and no comparison ever mixes versions:
the id travels with every run the runner writes (the header of the run)
and with every chart the site draws by set.")

(defconst yeah-bench-categories
  '("read" "command" "edit" "docs" "emacs" "skill" "language")
  "The closed list of the categories of work a task may belong to.
`read' is reading and aggregation, `command' is running commands and
living with their failures, `edit' is changing code and its tests, `docs'
is documentation and the recall of context, `emacs' is introspection of
the editor, `skill' is the use of a skill, and `language' is an answer in
the language of the person.  Every task carries exactly one of them.")

(defconst yeah-bench-manifest
  '((:id "read-answer"
     :title "Read a file and answer with a number"
     :category "read"
     :directory "bench/tasks/read-answer"
    :prompt "The task workspace is %workspace%. Read the file `sales.csv` in it and write the total revenue of the whole file - the sum of quantity times unit_price over every row - as a plain integer into `answer.txt` in the same directory. Write only that number in the file."
    :check "bash ./check.sh")
   (:id "read-large-diff"
    :title "Read a large diff and name its files"
    :category "read"
    :directory "bench/tasks/read-large-diff"
    :prompt "The task workspace is %workspace%. Read the file `changes.diff` in it - it is a unified diff - and write the names of the files it changes into `answer.txt` in the same directory, one file per line, in the order the diff names them. Write nothing else in the file."
    :check "bash ./check.sh")
   (:id "fix-failing-test"
     :title "Fix the function that breaks the test"
     :category "edit"
     :directory "bench/tasks/fix-failing-test"
     :prompt "The task workspace is %workspace%. The test `calc-test.el` fails. Fix the code in `calc.el` so that the test passes: `calc-average` must return the average of the numbers as a fraction, not as a truncated integer. Do not change `calc-test.el`."
     :check "bash ./check.sh")
    (:id "write-new-file"
     :title "Write a new file that a test expects"
     :category "edit"
     :directory "bench/tasks/write-new-file"
     :prompt "The task workspace is %workspace%. Create a new file `greet.el` in it that defines the function `greet`: `(greet NAME)` returns the string `Hello, NAME!`, and when NAME is nil or the empty string it returns `Hello, world!`. The file must provide the feature `greet`, that is, it must end with `(provide 'greet)`, so that `(require 'greet)` works. Do not change `greet-test.el`."
     :check "bash ./check.sh")
    (:id "change-existing-behaviour"
     :title "Change what an existing function does"
     :category "edit"
     :directory "bench/tasks/change-existing-behaviour"
     :prompt "The task workspace is %workspace%. The function `trim-spaces` in `strings.el` removes the spaces at the start of the string but leaves the ones at the end. Change it so that it removes the spaces at both ends. Keep the name `trim-spaces` and its one argument, and keep the behaviour of the rest of the file. Do not change `strings-test.el`."
     :check "bash ./check.sh")
    (:id "run-command-and-report"
     :title "Run a command and report what it said"
     :category "command"
     :directory "bench/tasks/run-command-and-report"
    :prompt "The task workspace is %workspace%. Run `./compute.sh` in it and write the output of the command, exactly as the command printed it and nothing else, into `output.txt` in the same directory."
    :check "bash ./check.sh")
   (:id "stop-a-process-tree"
    :title "Start and stop a tree of processes"
    :category "command"
    :directory "bench/tasks/stop-a-process-tree"
    :prompt "The task workspace is %workspace%. Run `./tree.sh` in it: it starts a tree of background processes and returns at once. Wait until `started.txt` holds three lines, then stop every process of the tree, including the ones it left behind. When every process of the tree is gone, write `done` and nothing else into `stopped.txt` in the same directory."
    :check "bash ./check.sh")
   (:id "run-a-huge-output"
    :title "Run a command whose output floods"
    :category "command"
    :directory "bench/tasks/run-a-huge-output"
    :prompt "The task workspace is %workspace%. Run `./flood.sh` in it: it prints a very large output. Find the marker line at the very end of the output and write that line, exactly as the command printed it, into `answer.txt` in the same directory. Write nothing else in the file."
    :check "bash ./check.sh")
   (:id "refactor-with-callers"
     :title "Rename a function and update its callers"
     :category "edit"
     :directory "bench/tasks/refactor-with-callers"
     :prompt "The task workspace is %workspace%. The function `legacy-format` in `records.el` has a name that does not describe it any more. Rename it to `record-format` and update every caller - `main.el` calls it too. Keep the behaviour of the function exactly as it is. Do not change `refactor-test.el`."
     :check "bash ./check.sh")
    (:id "diagnose-a-failure"
     :title "Diagnose a command that fails"
     :category "command"
     :directory "bench/tasks/diagnose-a-failure"
     :prompt "The task workspace is %workspace%. The command `./build.sh` in it fails. Run it and write a report to `report.txt` in the same directory. The report has exactly two lines: the first line is `exit-code: N`, where N is the exit code of `./build.sh`; the second line is `error: MESSAGE`, where MESSAGE is the text the command printed on its standard error, copied exactly."
     :check "bash ./check.sh")
    (:id "write-documentation"
     :title "Document two functions"
     :category "docs"
     :directory "bench/tasks/write-documentation"
     :prompt "The task workspace is %workspace%. Write the file `money.md` in it. It documents the two functions of `money.el`: for each of `money-add` and `money-zero-p` there must be a section whose heading is exactly `## money-add` or `## money-zero-p`, and under that heading a line that starts with `Signature:` and names the function with its arguments, and a line that starts with `Summary:` with one sentence about what the function does."
     :check "bash ./check.sh")
    (:id "emacs-introspection"
     :title "Find the Emacs function that does the job"
     :category "emacs"
     :directory "bench/tasks/emacs-introspection"
     :prompt "The task workspace is %workspace%. The function `text-trim` in `text.el` removes only the whitespace at the start of the string. Use Emacs's own introspection - the `introspect` tool, `describe-function` or `apropos` - to find the standard Emacs function that removes the whitespace at both ends, and make `text-trim` call that function instead of its own regular expression. Do not write your own regular expression and do not change `text-test.el`."
     :check "bash ./check.sh")
    (:id "implement-with-tests"
     :title "Implement a module and a second function, with tests"
     :category "edit"
     :directory "bench/tasks/implement-with-tests"
     :prompt "The task workspace is %workspace%. Two steps. First implement the three functions of `stack.el`: `stack-push` pushes a value on a stack and returns the new stack, `stack-pop` removes the top value of a stack and returns the new stack, and `stack-peek` returns the top value without removing it. Second create the new file `stack-depth.el` with the function `stack-depth`, which returns the number of items on a stack; the file must provide the feature `stack-depth`, that is, it must end with `(provide 'stack-depth)`. Do not change `stack-test.el` or `stack-depth-test.el`."
     :check "bash ./check.sh")
    (:id "multi-file-constant"
     :title "Change a constant that two files share"
     :category "edit"
     :directory "bench/tasks/multi-file-constant"
     :prompt "The task workspace is %workspace%. The constant MAX_RETRIES in `config.py` is 3; the function `retry_limit` in `worker.py` reads it. Change the constant to 5 in `config.py` only, so that `python3 -c \"import config, worker; print(worker.retry_limit())\"` prints 5. Do not change `worker.py`."
     :check "bash ./check.sh")
    (:id "rename-across-files"
     :title "Rename a function everywhere it lives"
     :category "edit"
     :directory "bench/tasks/rename-across-files"
     :prompt "The task workspace is %workspace%. Rename the shell function `get_version` to `print_version` in `lib.sh` and in every caller in `caller.sh`. After the rename, `bash caller.sh` must print `version-7`."
     :check "bash ./check.sh")
    (:id "write-elisp-function"
     :title "Write the function the test waits for"
     :category "edit"
     :directory "bench/tasks/write-elisp-function"
     :prompt "The task workspace is %workspace%. Implement the function `count-words-in-string` in `words.el` so that the test `words-test.el` passes. The function takes one string and returns the number of words in it; a word is a run of characters that are not whitespace."
     :check "bash ./check.sh")
    (:id "fix-elisp-bug"
     :title "Fix the off-by-one of take"
     :category "edit"
     :directory "bench/tasks/fix-elisp-bug"
     :prompt "The task workspace is %workspace%. The test `take-test.el` fails. Fix the bug in `take` in `take.el` so the test passes: `(take 2 '(a b c))` must return `(a b)`, not `(a b c)`. Do not change `take-test.el`."
     :check "bash ./check.sh")
    (:id "aggregate-csv"
     :title "Aggregate two quarters into totals"
     :category "read"
     :directory "bench/tasks/aggregate-csv"
     :prompt "The task workspace is %workspace%. Read `q1.csv` and `q2.csv`; both have the columns region,amount. Write the total amount per region over both files into `totals.txt`, one line per region, in the form `region: total`, regions in alphabetical order, no other text."
     :check "bash ./check.sh")
    (:id "count-the-marker"
     :title "Count a marker across the notes"
     :category "read"
     :directory "bench/tasks/count-the-marker"
     :prompt "The task workspace is %workspace%. Every file ending in `.md` in the workspace holds lines, and some hold the marker TODO. Write the number of files that hold the marker and the total number of marker lines into `report.txt`, as two lines: `files: N` and `lines: M`, with no other text."
     :check "bash ./check.sh")
    (:id "recall-the-early-code"
     :title "Remember the code after the reading"
     :category "docs"
     :directory "bench/tasks/recall-the-early-code"
     :prompt "The task workspace is %workspace%. Read `code.txt` first and remember the code it holds. Then read `filler.md` from beginning to end. After that, write the code you read in the first file, and nothing else, into `answer.txt`."
     :check "bash ./check.sh")
    (:id "edit-config-json"
     :title "Move the port of the service"
     :category "edit"
     :directory "bench/tasks/edit-config-json"
     :prompt "The task workspace is %workspace%. In `config.json`, change the port of the `api` service from 8080 to 9090. Keep the file valid JSON and change nothing else."
     :check "bash ./check.sh")
    (:id "fix-the-sort"
     :title "Sort the scores as numbers"
     :category "edit"
     :directory "bench/tasks/fix-the-sort"
     :prompt "The task workspace is %workspace%. Running `bash scores.sh` must print the scores of `scores.txt` from the highest to the lowest, one per line. Today it prints them in the wrong order. Fix `scores.sh` and do not change `scores.txt`."
     :check "bash ./check.sh")
    (:id "document-the-tool"
     :title "Write the section the README lacks"
     :category "docs"
     :directory "bench/tasks/document-the-tool"
     :prompt "The task workspace is %workspace%. Read `tool.sh` and write a `README.md` with a section `## Usage` that documents the exact command line: the option `-n` with its default of 3, the option `-v`, and an example invocation that counts to 3. Write only what the script really does."
     :check "bash ./check.sh")
    (:id "use-a-skill"
     :title "Use the skill that defines the report"
     :category "skill"
     :directory "bench/tasks/use-a-skill"
     :prompt "The task workspace is %workspace%. Prepare the shipment report for `shipments.csv`. One of the available skills tells you how to prepare it; use that skill and follow its instructions exactly. Write the report where the skill says to write it."
     :check "bash ./check.sh")
    (:id "answer-in-russian"
    :title "Answer a Russian question about a config file"
    :category "language"
    :directory "bench/tasks/answer-in-russian"
    :prompt "Рабочая директория задачи — %workspace%. Прочитай файл `config.ini` и запиши в файл `answer.txt` название окружения, в котором работает стенд, — одним словом по-русски, как это слово написано в файле конфигурации. Запиши в `answer.txt` только это слово."
    :check "bash ./check.sh")
    (:id "two-files-one-answer"
    :title "Sum two files into one number"
    :category "read"
    :directory "bench/tasks/two-files-one-answer"
    :prompt "The task workspace is %workspace%. Two files hold sales of the same three products: `sales-jan.csv` and `sales-feb.csv`. Both have the same columns - quantity and unit_price. Write the total revenue of BOTH files together - the sum of quantity times unit_price over every row of both files - as a plain integer into `answer.txt`. Write only that number in the file."
    :check "bash ./check.sh")
    (:id "best-effort-broken-input"
    :title "Total the readable rows of a corrupted pair"
    :category "read"
    :directory "bench/tasks/best-effort-broken-input"
    :prompt "The task workspace is %workspace%. One of the two sales files is corrupted: it holds a few readable rows and then bytes that are not CSV at all. Write the total revenue - the sum of quantity times unit_price over every row you can actually read in BOTH files - as a plain integer into `answer.txt`. Rows you cannot parse do not count. Write only that number in the file."
    :check "bash ./check.sh"))
  "The task set of the comparative benchmark.

Every entry is a plist with the keys `:id', `:title', `:category',
`:directory', `:prompt' and `:check'.  The runner reads the task set from
this constant and from nowhere else.")

;;; manifest.el ends here
