;;; check-journal-query-reads-runs-and-skips.el --- runs, window, exits -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live session of 2026-12-09 could not read its own journal with
;; its own tool: twenty-one python heredocs answered what
;; `journal-query' could not -- the boundaries of the runs, a window of
;; records, the reasons of the exits.  Each python call re-parsed the
;; whole 10 MB journal.  The tool now answers runs (one line per turn:
;; boundaries, requests, tokens, terminal), windows (skip and limit of
;; the filtered stream, streamed line by line), and exits (the reasons
;; of the deaths); and the rake of the same session -- last="", refused
;; by name -- takes the default instead of the refusal.
;;
;; Checked here, on a journal with a known shape:
;;
;; 1. runs: two turns, one finished and one the service ended, with
;;    their requests and tokens;
;; 2. the window: skip 1 limit 1 of the usage records answers the
;;    second one only, and a skip past the end answers none;
;; 3. exits: the killed service names its reason;
;; 4. last="" takes the default instead of the refusal;
;; 5. a turn with no turn-end and no exit is named running, and the
;;    old wrong label "no terminal record" is gone.
;;
;; Exit codes: 0 -- the journal reads itself; 1 -- it does not; 2 -- the
;; tree is not where we think.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal-query)
(require 'yeah-tools)

(defconst yeah-check-jq--lines
  '("{\"type\":\"header\",\"id\":0,\"session_id\":\"s\"}"
    "{\"type\":\"turn-start\",\"id\":1,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-09T10:00:00+0000\",\"prompt\":\"first\"}"
    "{\"type\":\"request-started\",\"id\":2,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-09T10:00:01+0000\"}"
    "{\"type\":\"usage\",\"id\":3,\"turn_id\":\"t1\",\"input\":100,\"output\":20,\"cached\":0,\"timestamp\":\"2026-12-09T10:00:02+0000\"}"
    "{\"type\":\"turn-end\",\"id\":4,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-09T10:00:03+0000\",\"state\":\"completed\"}"
    "{\"type\":\"turn-start\",\"id\":5,\"turn_id\":\"t2\",\"timestamp\":\"2026-12-09T11:00:00+0000\",\"prompt\":\"second\"}"
    "{\"type\":\"request-started\",\"id\":6,\"turn_id\":\"t2\",\"timestamp\":\"2026-12-09T11:00:01+0000\"}"
    "{\"type\":\"usage\",\"id\":7,\"turn_id\":\"t2\",\"input\":50,\"output\":7,\"cached\":0,\"timestamp\":\"2026-12-09T11:00:02+0000\"}"
    "{\"type\":\"service-exit\",\"id\":8,\"timestamp\":\"2026-12-09T11:00:03+0000\",\"reason\":\"killed: a signal stopped the service while a client was connected\"}")
  "A journal with two turns: one finished, one the service ended.")

(let* ((root (make-temp-file "yeah-jq-" t))
       (path (expand-file-name "journal.jsonl" root))
       (spec (car (yeah-journal-query-tools)))
       (failures nil))
  (with-temp-buffer
    (dolist (line yeah-check-jq--lines)
      (insert line "\n"))
    (write-region (point-min) (point-max) path))
  ;; The runs: one line per turn, with the terminal each earned.
  (let* ((runs (yeah-tools--validate-and-apply
                "journal-query" spec (list path nil "runs")))
         (entries (plist-get (plist-get runs :metadata) :entries)))
    (unless (= (length entries) 2)
      (push (format "runs answered %d turns, not two" (length entries)) failures))
    (unless (and (equal (plist-get (nth 0 entries) :terminal) "completed")
                 (= (plist-get (nth 0 entries) :input) 100))
      (push "the finished turn lost its terminal or its tokens" failures))
    (unless (equal (plist-get (nth 1 entries) :terminal) "the service ended")
      (push "the turn the service killed holds no terminal" failures)))
  ;; The window: skip and limit of the filtered stream.
  (let ((window (yeah-tools--validate-and-apply
                 "journal-query" spec (list path "usage" "records" nil 1 1))))
    (unless (string-match-p "\"input\":50" (plist-get window :content))
      (push "the window did not answer the second usage record" failures)))
  (let ((past (yeah-tools--validate-and-apply
               "journal-query" spec (list path "usage" "records" nil 9 3))))
    (unless (string-match-p "0 of 2 records" (plist-get past :content))
      (push "a skip past the end did not answer zero records" failures)))
  ;; The exits: the killed service names its reason.
  (let ((exits (yeah-tools--validate-and-apply
                "journal-query" spec (list path nil "exits"))))
    (unless (string-match-p "killed: a signal stopped the service"
                            (plist-get exits :content))
      (push "the exits do not name the reason of the death" failures)))
  ;; The rake of the session: last="" takes the default, not the refusal.
  (let ((empty (condition-case err
                   (yeah-tools--validate-and-apply
                    "journal-query" spec (list path "usage" "records" ""))
                 (user-error (list :content (format "%S" (cdr err)))))))
    (unless (and (plist-get empty :ok)
                 (string-match-p "records" (plist-get empty :content)))
      (push (format "last=\"\" is still refused: %S" empty) failures)))
  ;; The live turn: a turn without a turn-end and without the exit is
  ;; still open, not a missing record.
  (let* ((live-root (make-temp-file "yeah-jq-live-" t))
         (live-path (expand-file-name "journal.jsonl" live-root)))
    (with-temp-buffer
      (insert "{\"type\":\"header\",\"id\":0,\"session_id\":\"s2\"}\n"
              "{\"type\":\"turn-start\",\"id\":1,\"turn_id\":\"t9\",\"timestamp\":\"2026-12-19T10:00:00+0000\",\"prompt\":\"live\"}\n"
              "{\"type\":\"request-started\",\"id\":2,\"turn_id\":\"t9\",\"timestamp\":\"2026-12-19T10:00:01+0000\"}")
      (write-region (point-min) (point-max) live-path))
    (let* ((live (yeah-tools--validate-and-apply
                  "journal-query" spec (list live-path nil "runs")))
           (live-text (plist-get live :content)))
      (unless (string-match-p
               "running (the turn is still open)" live-text)
        (push (format "the live turn was not named running: %S" live-text)
              failures))
      (when (string-match-p "no terminal record" live-text)
        (push "the old wrong label still answers" failures)))
    (delete-directory live-root t))
  (delete-directory root t)
  (dolist (failure failures)
    (message "journal-runs-skips: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-journal-query-reads-runs-and-skips.el ends here
