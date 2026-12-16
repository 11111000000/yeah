;;; live-self-analyze.el --- Yeah measures itself by its own journals -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The other checks of this repository never touch the network: they put a
;; fake model under the transport.  This one does not.  It hands the
;; journals Yeah itself wrote to a real model through `yeah-gptel-request'
;; — the one place where Yeah calls the model — and asks the model for a
;; self-analyze report of the project: the statistics, the patterns, and
;; the top three improvements of the kernel, each with a fact from a
;; journal.  An honest measurement measures the subject by its own
;; records, and the records of Yeah are its session journals.
;;
;; It is not part of the suite, because it costs money and needs a key.
;;
;; Where the journals live.  Under the data home of Yeah, one directory
;; per project root:
;;
;;   <data-home>/projects/<sha256-of-root>/sessions/*.jsonl
;;
;; A worktree has a root of its own, so the journals of its runs land
;; under a hash that no analysis which searches one fixed project
;; directory ever finds — the known gap this driver closes.  It walks ALL
;; of projects/ and takes the freshest journals by their modification
;; time, whatever root they belong to.
;;
;; The configuration comes from the environment, so that no key is ever
;; written into this repository:
;;
;;   YEAH_LIVE_KEY              the API key; without it the check skips
;;   YEAH_LIVE_HOST             the API host, default api.z.ai
;;   YEAH_LIVE_ENDPOINT         the API endpoint path, default
;;                              /api/v1/responses (the Responses API)
;;   YEAH_LIVE_MODEL            the model, default glm-5.3-flash
;;   YEAH_ANALYZE_COUNT         how many freshest journals to read,
;;                              default 3
;;   YEAH_ANALYZE_MAX_AGE_HOURS the age a journal may carry to count as
;;                              fresh, default 48; when fewer fresh
;;                              journals exist, the freshest older ones
;;                              fill the count and the shortage is
;;                              announced
;;   YEAH_LIVE_NAME             the name of the run, default
;;                              live-self-analyze
;;
;; The gptel on the load path must be a version Yeah supports: see
;; `yeah-gptel--supported-versions'.  The OpenAI backend lives in
;; `gptel-openai' since gptel 0.9.8, and it is required here.  An endpoint
;; that ends with `/responses' is the Responses API of the provider, and
;; the backend of it is `gptel-openai-responses' -- the same backend the
;; service of the editor uses.
;;
;; What the driver does.  It digests every journal it picked -- the counts
;; of the record types, the sums of the usage, the states the turns ended
;; in, the tools that failed, the nudges and the errors -- and builds a
;; compact summary per journal.  The summaries travel to the model in one
;; request; the answer is written to /tmp/yeah-self-analyze-<timestamp>.md
;; and its path and the totals are printed.  A journal is read by Emacs
;; alone: `json-parse-string' over the lines, no Python, no shell.  A
;; malformed line is counted and skipped, so a journal whose final line a
;; crash has cut in half stays readable.
;;
;; Exit codes: 0 — the report was written, or there was no key to ask
;; with; 1 — no journal was found, or the model did not answer.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'subr-x)
(require 'gptel)
(require 'gptel-openai)
(require 'gptel-openai-responses nil t)
(require 'yeah-gptel)

(load (expand-file-name "../support/yeah-live-answer.el"
                        (file-name-directory (or load-file-name default-directory))))

(defun yeah-live-self-analyze--data-home ()
  "Return the data home of Yeah, honoring XDG_DATA_HOME."
  (let ((base (or (getenv "XDG_DATA_HOME")
                  (expand-file-name ".local/share" (getenv "HOME")))))
    (expand-file-name "yeah" base)))

(defun yeah-live-self-analyze--mtime (file)
  "Return the modification time of FILE as seconds."
  (float-time (file-attribute-modification-time (file-attributes file))))

(defun yeah-live-self-analyze--collect (projects-dir count max-age-hours)
  "Return up to COUNT freshest session journals under PROJECTS-DIR.
Every .jsonl file below PROJECTS-DIR is a candidate and the freshest
ones by modification time win.  A journal older than MAX-AGE-HOURS
counts as stale: when fewer than COUNT fresh journals exist, the
freshest stale ones fill the count and the shortage is announced."
  (let* ((files (and (file-directory-p projects-dir)
                     (directory-files-recursively projects-dir "\\.jsonl\\'")))
         (ranked (sort files
                       (lambda (a b)
                         (time-less-p (yeah-live-self-analyze--mtime b)
                                      (yeah-live-self-analyze--mtime a)))))
         (cutoff (- (float-time) (* 3600.0 max-age-hours)))
         (fresh (cl-remove-if
                 (lambda (file)
                   (< (yeah-live-self-analyze--mtime file) cutoff))
                 ranked)))
    (if (>= (length fresh) count)
        (cl-subseq fresh 0 count)
      (when (> (length ranked) 0)
        (message "live-self-analyze: WARN — only %d of the %d journals asked for are younger than %gh; the freshest older journals fill the count"
                 (length fresh) count max-age-hours))
      (cl-subseq ranked 0 (min count (length ranked))))))

(defun yeah-live-self-analyze--tally (items)
  "Return an alist of ITEM to count over the list ITEMS."
  (let ((tally nil))
    (dolist (item items)
      (cl-incf (alist-get item tally 0 nil #'equal)))
    tally))

(defun yeah-live-self-analyze--alist-string (alist)
  "Return the (KEY . COUNT) ALIST as a compact `key=count' string."
  (mapconcat (lambda (kv)
               (format "%s=%d" (or (car kv) "none") (cdr kv)))
             (sort (copy-alist alist) (lambda (a b) (> (cdr a) (cdr b))))
             " "))

(defun yeah-live-self-analyze--tally-string (items)
  "Return ITEMS tallied as a compact `item=count' string."
  (yeah-live-self-analyze--alist-string (yeah-live-self-analyze--tally items)))

(defun yeah-live-self-analyze--digest-file (file)
  "Read the session journal FILE and return a plist of its facts.
The journal is JSONL: one JSON object per line, parsed with
`json-parse-string' into plists.  The digest carries the identity of
the session, the counts of the record types, the sums of the usage,
the states the turns ended in, the tools that failed, the nudges, the
errors and the timestamp of the last record.  The record shapes are
the ones the kernel writes: a `header' names the session, a `usage'
record carries `:input' `:output' `:cached', a `usage-summary' names
the model, a `turn-end' carries its `:state', a `tool-end' carries its
`:tool' and `:ok' — JSON false arrives as the keyword `:false'."
  (let ((records 0)
        (malformed 0)
        (types nil)
        (in 0) (out 0) (cached 0)
        (model nil)
        (states nil)
        (failed-tools nil)
        (nudges 0)
        (errors 0)
        (last-error nil)
        (last-ts nil)
        (session-id nil))
    (with-temp-buffer
      (let ((coding-system-for-read 'utf-8))
        (insert-file-contents file))
      (dolist (line (split-string (buffer-string) "\n" t))
        (let ((rec (condition-case nil
                       (json-parse-string line :object-type 'plist
                                          :null-object nil
                                          :false-object :false)
                     (error nil))))
          (cond
           ((null rec) (setq malformed (1+ malformed)))
           (t
            (setq records (1+ records)
                  last-ts (plist-get rec :timestamp))
            (cl-incf (alist-get (plist-get rec :type) types 0 nil #'equal))
            (pcase (plist-get rec :type)
              ("header"
               (setq session-id (plist-get rec :session_id)))
              ("usage"
               (setq in (+ in (or (plist-get rec :input) 0))
                     out (+ out (or (plist-get rec :output) 0))
                     cached (+ cached (or (plist-get rec :cached) 0))))
              ("usage-summary"
               (when (plist-get rec :model)
                 (setq model (plist-get rec :model))))
              ("turn-end"
               (push (plist-get rec :state) states))
              ("tool-end"
               (when (eq :false (plist-get rec :ok))
                 (push (plist-get rec :tool) failed-tools)))
              ("nudge"
               (setq nudges (1+ nudges)))
              ("error"
               (setq errors (1+ errors)
                     last-error (plist-get rec :payload)))))))))
    (list :file file
          :session session-id
          :mtime (yeah-live-self-analyze--mtime file)
          :records records
          :malformed malformed
          :types types
          :in in :out out :cached cached
          :model model
          :states (nreverse states)
          :failed-tools failed-tools
          :nudges nudges
          :errors errors
          :last-error last-error
          :last-ts last-ts)))

(defun yeah-live-self-analyze--summary (digest)
  "Return the compact summary of the journal DIGEST for the prompt."
  (let ((age (/ (- (float-time) (plist-get digest :mtime)) 3600.0))
        (failed (yeah-live-self-analyze--tally-string
                 (plist-get digest :failed-tools)))
        (states (yeah-live-self-analyze--tally-string
                 (plist-get digest :states))))
    (format
     "Журнал: %s\nСессия: %s; свежесть: %.1f ч; последняя запись: %s\nЗаписей: %d (неразобранных строк: %d)\nТипы записей: %s\nТокены: вход %d, выход %d, кэш %d%s\nИтоги оборотов: %s\nУпавшие инструменты: %s\nНуджи: %d; ошибки: %d%s\n"
     (plist-get digest :file)
     (or (plist-get digest :session) "?")
     age
     (or (plist-get digest :last-ts) "?")
     (plist-get digest :records)
     (plist-get digest :malformed)
     (yeah-live-self-analyze--alist-string (plist-get digest :types))
     (plist-get digest :in)
     (plist-get digest :out)
     (plist-get digest :cached)
     (if (plist-get digest :model)
         (format " (модель %s)" (plist-get digest :model))
       "")
     (if (string-empty-p states) "нет" states)
     (if (string-empty-p failed) "нет" failed)
     (plist-get digest :nudges)
     (plist-get digest :errors)
     (if (plist-get digest :last-error)
         (format " (последняя: %s)" (plist-get digest :last-error))
       ""))))

;; The analysis prompt is heavy: the model composes a long report,
;; and the default per-request timeout of glm-5.3-flash (360 s) cut
;; the composition twice on 2026-12-16 (both runs answered
;; "the provider did not answer within 360 seconds").  The driver
;; binds its own budget: 900 s per request.

(setq yeah-gptel-request-timeout 900)
(setq yeah-gptel-request-timeout-alist
      (append '(("glm-5\\.3\\(-flash\\)?\\'" . 900))
              yeah-gptel-request-timeout-alist))
(setq yeah-gptel-request-total-timeout 1200)

;;; The run of the driver: collect, digest, ask, report.

(let* ((key (getenv "YEAH_LIVE_KEY"))
       (host (or (getenv "YEAH_LIVE_HOST") "api.z.ai"))
       (endpoint (or (getenv "YEAH_LIVE_ENDPOINT") "/api/v1/responses"))
       (model (or (getenv "YEAH_LIVE_MODEL") "glm-5.3-flash"))
       (count (let ((raw (getenv "YEAH_ANALYZE_COUNT")))
                (if (and raw (string-match "\\`[0-9]+\\'" raw))
                    (string-to-number raw)
                  3)))
       (max-age-hours (let ((raw (getenv "YEAH_ANALYZE_MAX_AGE_HOURS")))
                        (if (and raw (string-match "\\`[0-9.]+\\'" raw))
                            (string-to-number raw)
                          48)))
       (name (or (getenv "YEAH_LIVE_NAME") "live-self-analyze"))
       (projects-dir (expand-file-name
                      "projects" (yeah-live-self-analyze--data-home)))
       (started (float-time))
       (answer nil)
       (shape nil)
       (reason nil)
       (status nil)
       (last-response nil)
       (calls 0)
       (last-reasoning nil)
       (last 0.0)
       files digests summaries prompt report-file
       records in-total out-total cached-total)
  (unless key
    (message "live-self-analyze: skipped — no YEAH_LIVE_KEY in the environment")
    (kill-emacs 0))

  ;; The journals of every root, the freshest first: a worktree has a
  ;; root of its own, so the search walks all of projects/ and closes the
  ;; gap that lost the journals of the tasks run out of a worktree.
  (setq files (yeah-live-self-analyze--collect projects-dir count max-age-hours))
  (when (null files)
    (message "live-self-analyze: no session journals found under %s"
             projects-dir)
    (kill-emacs 1))

  (setq digests (mapcar #'yeah-live-self-analyze--digest-file files)
        records (apply #'+ (mapcar (lambda (d) (plist-get d :records)) digests))
        in-total (apply #'+ (mapcar (lambda (d) (plist-get d :in)) digests))
        out-total (apply #'+ (mapcar (lambda (d) (plist-get d :out)) digests))
        cached-total
        (apply #'+ (mapcar (lambda (d) (plist-get d :cached)) digests)))

  ;; The backend follows the endpoint: a `/responses' endpoint serves the
  ;; Responses API (GLM), any other endpoint is the OpenAI-compatible
  ;; chat completions of the provider.
  (setq gptel-backend
        (if (and (string-suffix-p "/responses" endpoint)
                 (fboundp 'gptel-make-openai-responses))
            (gptel-make-openai-responses "yeah-live-self-analyze"
              :host host
              :endpoint endpoint
              :key key
              :models (list (intern model)))
          (gptel-make-openai "yeah-live-self-analyze"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model)))))
  (setq gptel-model (intern model))

  ;; The summaries travel to the model in one request, without tools: the
  ;; model is asked to write a report, not to act.
  (setq summaries (mapconcat #'yeah-live-self-analyze--summary
                             digests "\n\n")
        prompt
        (format
         "Ниже — сводки %d самых свежих журналов сессий Yeah. Напиши отчёт \
самоанализа проекта на русском языке, в Markdown:

1. Статистика по журналам: записи, токены, итоги оборотов.
2. Паттерны — что повторяется: падающие инструменты, незавершённые \
обороты, перерасход бюджета, нуджи, ошибки.
3. Топ-3 улучшения ядра, каждое с фактом из конкретного журнала (имя \
журнала + число или запись).

Опирайся только на факты из сводок; не выдумывай имена файлов и числа.

%s"
         (length digests) summaries))

  ;; The request is asynchronous: the answer arrives on the event loop,
  ;; and the wait ends when the provider has been quiet for a moment
  ;; after the answer, or when the budget of the wait is spent.
  (yeah-gptel-request
   prompt
   (lambda (response &optional info)
     (setq calls (1+ calls)
           last (float-time))
     (when (plist-get info :status)
       (setq status (plist-get info :status)))
     ;; The shape of the answer decides the verdict.  The empty string
     ;; that a model that reasons sends between its thinking and its
     ;; answer is not an answer, and the wait stands for the answer that
     ;; follows it.
     (setq last-response response)
     (setq last-response response)
     (setq last-reasoning (or (plist-get response :reasoning)
                                   (plist-get response :reasoning_content)
                                   last-reasoning))
     (let ((kind (yeah-live-answer-shape response)))
       (cond
        ((eq kind 'text)
         (setq answer (yeah-live-answer-text response)
               shape 'text))
        ((eq kind 'tool-call)
         (setq shape 'tool-call))
        ((eq kind 'error)
         (setq shape 'error
               reason (yeah-live-answer-error response))))))
   :tools nil
   :stream t)

  (let ((waited 0)
        (quiet 0))
    (while (and (< waited 600)
                (or (null shape)
                    (< quiet 3)))
      (accept-process-output nil 1)
      (setq waited (1+ waited))
      (setq quiet (if (and shape (> (- (float-time) last) 2))
                      (1+ quiet)
                    0))))

  (message "live-self-analyze: status=%S shape=%S calls=%d reason=%S"
           status shape calls reason)
  (unless (and shape (not (eq shape 'error)))
    ;; The provider shape whose prose lives in the reasoning (glm-5.3
    ;; on a heavy prompt) spent its output thinking and returned an
    ;; empty content: the reasoning IS the analysis this time, and it
    ;; is delivered marked as coming from reasoning -- the same road
    ;; the kernel's own delivery ladder takes for runs (waves i75/i84).
    (when (and (stringp last-reasoning)
               (> (length last-reasoning) 512))
      (let ((report-file
             (format "/tmp/yeah-self-analyze-%s.md" name)))
        (with-temp-buffer
          (insert (format "# Самоанализ Yeah (из reasoning модели %s)\n\n\n" model)
                  last-reasoning)
          (write-region (point-min) (point-max) report-file nil 'silent))
        (message "live-self-analyze: the reasoning delivered as the report (%d chars) -- %s"
                 (length last-reasoning) report-file)
        (kill-emacs 0)))
    (when last-response
      (with-temp-buffer
        (insert (format "%S" last-response))
        (write-region (point-min) (point-max)
                      "/tmp/yeah-self-analyze-last-response.txt" nil 'silent))
      (message "live-self-analyze: the raw response saved to /tmp/yeah-self-analyze-last-response.txt"))
    (kill-emacs 1))
  ;; A tool call means the model reached for a tool the request never
  ;; offered (`:tools nil'): that is not the report the task asked for.
  (when (eq shape 'tool-call)
    (message "live-self-analyze: the model called a tool the request did not offer")
    (kill-emacs 1))

  (setq report-file
        (format "/tmp/yeah-self-analyze-%s.md"
                (format-time-string "%Y%m%d-%H%M%S" (current-time))))
  (with-temp-file report-file
    (insert answer))
  (message "live-self-analyze: report %s (%d bytes)"
           report-file (string-bytes answer))
  (message "live-self-analyze: run %s — journals %d, records %d, tokens in %d out %d (cached %d), elapsed %.0fs"
           name (length digests) records in-total out-total cached-total
           (- (float-time) started))
  (kill-emacs 0))

;;; The run of the driver: collect, digest, ask, report.

(let* ((key (getenv "YEAH_LIVE_KEY"))
       (host (or (getenv "YEAH_LIVE_HOST") "api.z.ai"))
       (endpoint (or (getenv "YEAH_LIVE_ENDPOINT") "/api/v1/responses"))
       (model (or (getenv "YEAH_LIVE_MODEL") "glm-5.3-flash"))
       (count (let ((raw (getenv "YEAH_ANALYZE_COUNT")))
                (if (and raw (string-match "\\`[0-9]+\\'" raw))
                    (string-to-number raw)
                  3)))
       (max-age-hours (let ((raw (getenv "YEAH_ANALYZE_MAX_AGE_HOURS")))
                        (if (and raw (string-match "\\`[0-9.]+\\'" raw))
                            (string-to-number raw)
                          48)))
       (name (or (getenv "YEAH_LIVE_NAME") "live-self-analyze"))
       (projects-dir (expand-file-name
                      "projects" (yeah-live-self-analyze--data-home)))
       (started (float-time))
       (answer nil)
       (shape nil)
       (reason nil)
       (status nil)
       (last-response nil)
       (calls 0)
       (last-reasoning nil)
       (last 0.0)
       files digests summaries prompt report-file
       records in-total out-total cached-total)
  (unless key
    (message "live-self-analyze: skipped — no YEAH_LIVE_KEY in the environment")
    (kill-emacs 0))

  ;; The journals of every root, the freshest first: a worktree has a
  ;; root of its own, so the search walks all of projects/ and closes the
  ;; gap that lost the journals of the tasks run out of a worktree.
  (setq files (yeah-live-self-analyze--collect projects-dir count max-age-hours))
  (when (null files)
    (message "live-self-analyze: no session journals found under %s"
             projects-dir)
    (kill-emacs 1))

  (setq digests (mapcar #'yeah-live-self-analyze--digest-file files)
        records (apply #'+ (mapcar (lambda (d) (plist-get d :records)) digests))
        in-total (apply #'+ (mapcar (lambda (d) (plist-get d :in)) digests))
        out-total (apply #'+ (mapcar (lambda (d) (plist-get d :out)) digests))
        cached-total
        (apply #'+ (mapcar (lambda (d) (plist-get d :cached)) digests)))

  ;; The backend follows the endpoint: a `/responses' endpoint serves the
  ;; Responses API (GLM), any other endpoint is the OpenAI-compatible
  ;; chat completions of the provider.
  (setq gptel-backend
        (if (and (string-suffix-p "/responses" endpoint)
                 (fboundp 'gptel-make-openai-responses))
            (gptel-make-openai-responses "yeah-live-self-analyze"
              :host host
              :endpoint endpoint
              :key key
              :models (list (intern model)))
          (gptel-make-openai "yeah-live-self-analyze"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model)))))
  (setq gptel-model (intern model))

  ;; The summaries travel to the model in one request, without tools: the
  ;; model is asked to write a report, not to act.
  (setq summaries (mapconcat #'yeah-live-self-analyze--summary
                             digests "\n\n")
        prompt
        (format
         "Ниже — сводки %d самых свежих журналов сессий Yeah. Напиши отчёт \
самоанализа проекта на русском языке, в Markdown:

1. Статистика по журналам: записи, токены, итоги оборотов.
2. Паттерны — что повторяется: падающие инструменты, незавершённые \
обороты, перерасход бюджета, нуджи, ошибки.
3. Топ-3 улучшения ядра, каждое с фактом из конкретного журнала (имя \
журнала + число или запись).

Опирайся только на факты из сводок; не выдумывай имена файлов и числа.

%s"
         (length digests) summaries))

  ;; The request is asynchronous: the answer arrives on the event loop,
  ;; and the wait ends when the provider has been quiet for a moment
  ;; after the answer, or when the budget of the wait is spent.
  (yeah-gptel-request
   prompt
   (lambda (response &optional info)
     (setq calls (1+ calls)
           last (float-time))
     (when (plist-get info :status)
       (setq status (plist-get info :status)))
     ;; The shape of the answer decides the verdict.  The empty string
     ;; that a model that reasons sends between its thinking and its
     ;; answer is not an answer, and the wait stands for the answer that
     ;; follows it.
     (setq last-response response)
     (setq last-response response)
     (setq last-reasoning (or (plist-get response :reasoning)
                                   (plist-get response :reasoning_content)
                                   last-reasoning))
     (let ((kind (yeah-live-answer-shape response)))
       (cond
        ((eq kind 'text)
         (setq answer (yeah-live-answer-text response)
               shape 'text))
        ((eq kind 'tool-call)
         (setq shape 'tool-call))
        ((eq kind 'error)
         (setq shape 'error
               reason (yeah-live-answer-error response))))))
   :tools nil
   :stream t)

  (let ((waited 0)
        (quiet 0))
    (while (and (< waited 600)
                (or (null shape)
                    (< quiet 3)))
      (accept-process-output nil 1)
      (setq waited (1+ waited))
      (setq quiet (if (and shape (> (- (float-time) last) 2))
                      (1+ quiet)
                    0))))

  (message "live-self-analyze: status=%S shape=%S calls=%d reason=%S"
           status shape calls reason)
  (unless (and shape (not (eq shape 'error)))
    ;; The provider shape whose prose lives in the reasoning (glm-5.3
    ;; on a heavy prompt) spent its output thinking and returned an
    ;; empty content: the reasoning IS the analysis this time, and it
    ;; is delivered marked as coming from reasoning -- the same road
    ;; the kernel's own delivery ladder takes for runs (waves i75/i84).
    (when (and (stringp last-reasoning)
               (> (length last-reasoning) 512))
      (let ((report-file
             (format "/tmp/yeah-self-analyze-%s.md" name)))
        (with-temp-buffer
          (insert (format "# Самоанализ Yeah (из reasoning модели %s)\n\n\n" model)
                  last-reasoning)
          (write-region (point-min) (point-max) report-file nil 'silent))
        (message "live-self-analyze: the reasoning delivered as the report (%d chars) -- %s"
                 (length last-reasoning) report-file)
        (kill-emacs 0)))
    (when last-response
      (with-temp-buffer
        (insert (format "%S" last-response))
        (write-region (point-min) (point-max)
                      "/tmp/yeah-self-analyze-last-response.txt" nil 'silent))
      (message "live-self-analyze: the raw response saved to /tmp/yeah-self-analyze-last-response.txt"))
    (kill-emacs 1))
  ;; A tool call means the model reached for a tool the request never
  ;; offered (`:tools nil'): that is not the report the task asked for.
  (when (eq shape 'tool-call)
    (message "live-self-analyze: the model called a tool the request did not offer")
    (kill-emacs 1))

  (setq report-file
        (format "/tmp/yeah-self-analyze-%s.md"
                (format-time-string "%Y%m%d-%H%M%S" (current-time))))
  (with-temp-file report-file
    (insert answer))
  (message "live-self-analyze: report %s (%d bytes)"
           report-file (string-bytes answer))
  (message "live-self-analyze: run %s — journals %d, records %d, tokens in %d out %d (cached %d), elapsed %.0fs"
           name (length digests) records in-total out-total cached-total
           (- (float-time) started))
  (kill-emacs 0))

;;; live-self-analyze.el ends here
