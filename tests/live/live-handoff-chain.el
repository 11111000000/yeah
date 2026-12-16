;;; live-handoff-chain.el --- a big task crosses the budget and hands off -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; This is the acceptance driver of criterion 10 of wave i120: a chain
;; of micro-runs on a real model.  The goal E of the project wants Yeah
;; to carry work too big for one run; the architecture of
;; `docs/AGENT-MICRO-RUNS-PLAN.md' splits such a task through explicit
;; `handoff' calls, and the person must not have to push the chain
;; along.  A fake model cannot prove that: the chain is the model's own
;; decision, and the checks of the suite that fake the transport never
;; reach for `handoff' by themselves.  This check asks a real model a
;; task deliberately bigger than one run's output budget -- a detailed
;; report of every file of `lib/' -- and reads the journal for the
;; evidence of the chain.
;;
;; The baseline run of 2026-12-15 walked it honestly: 4 micro-runs, 3 ×
;; handed-off and 1 × completed, 3 settled handoffs, 3 continuations
;; queued by the controller with frozen depths 1, 2, 3 -- and 52 failed
;; handoff attempts before the 3 that settled (the full account is in
;; `docs/LIVE-EVIDENCE.md', "The live chain of micro-runs").  The check
;; does not ask for that exact shape: a chain of at least two
;; micro-runs is the criterion, and the exact count belongs to the
;; model, not to the assertion.
;;
;; This check is not part of the suite, because it costs money and
;; needs a key.  It is here so that the claim about the chain can be
;; re-checked against the world, and not only against the one baseline
;; run.  Expect tens of minutes and hundreds of thousands of tokens on
;; a cheap model.
;;
;; The configuration comes from the environment, so that no key is ever
;; written into this repository:
;;
;;   YEAH_LIVE_KEY      the API key; without it the check skips
;;   YEAH_LIVE_BUDGET   the per-run output budget in tokens, default
;;                      `yeah-turn-default-max-output' (32768); pass a
;;                      smaller number, for example 12000, to make the
;;                      handoff certain for a task of this size
;;   YEAH_LIVE_NAME     the name of the durable session, default
;;                      live-handoff-chain
;;   YEAH_LIVE_DEADLINE the wall-clock bound of the chain in seconds,
;;                      default 2700
;;
;; The defaults are GLM on the Responses endpoint -- the account the
;; baseline ran on (`gptel-openai-responses' serves it; see
;; `tests/live/live-model-call.el' on why the Responses backend).
;; Override YEAH_LIVE_HOST / YEAH_LIVE_ENDPOINT / YEAH_LIVE_MODEL to
;; run the same acceptance against another provider.
;;
;; The task writes its report to
;; /tmp/yeah-live-lib-report-<session>.md, incrementally: the report
;; file is itself a criterion, because the point of the chain is that
;; the work survives the handoffs and lands on disk.
;;
;; Run it the way the baseline ran:
;;
;;   emacs -Q --batch -L lib -L ~/.emacs.d/elpa/gptel-20261104.2111 \
;;     -l tests/live/live-handoff-chain.el
;;
;; The load paths are yours: lib of this repository and a gptel version
;; Yeah supports (`yeah-gptel--supported-versions').
;;
;; Exit codes: 0 — the chain completed (see the criteria below), or
;; there was no key to run with (skip); 1 — a criterion failed, and
;; every failure prints its own "live-handoff-chain: FAIL <what>"
;; line.

;;; Code:

(require 'cl-lib)
(require 'gptel)
(require 'gptel-openai)
(require 'gptel-openai-responses nil t)
(require 'yeah-builtins)
(require 'yeah-control)
(require 'yeah-events)
(require 'yeah-gptel)
(require 'yeah-journal-query)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-live-handoff--root ()
  "Return the absolute root of this repository.
Truename'd like every live driver roots itself: a relative root would
send the tools of the session somewhere else."
  (file-truename
   (or (locate-dominating-file (or load-file-name default-directory)
                               "spec.json")
       default-directory)))

(defun yeah-live-handoff--session-root (root)
  "Return the durable session directory of the repository at ROOT.
The formula is the formula of `yeah-product-session-root': the data
home of Yeah, the project directory named by the hash of its root.
The journal of the chain lands there -- the evidence of the wave, not
part of the repository."
  (let* ((true-root (file-truename root))
         (hash (secure-hash 'sha256 (encode-coding-string true-root 'utf-8)))
         (base (or (getenv "XDG_DATA_HOME")
                   (expand-file-name ".local/share/" (getenv "HOME"))))
         (directory (expand-file-name
                     (format "yeah/projects/%s/" hash) base)))
    (make-directory directory t)
    directory))

(defun yeah-live-handoff--criteria (records report-file elapsed deadline-seconds)
  "Check RECORDS of the journal against the criteria of criterion 10.
REPORT-FILE is the report the task was told to write; ELAPSED is the
wall time the chain took and DEADLINE-SECONDS the bound it was given.
Return the list of the failures; the empty list is the pass."
  (let* ((handoffs (cl-remove-if-not
                    (lambda (r) (equal "handoff" (plist-get r :type)))
                    records))
         (turn-ends (cl-remove-if-not
                     (lambda (r) (equal "turn-end" (plist-get r :type)))
                     records))
         (states (mapcar (lambda (r) (plist-get r :state)) turn-ends))
         (queued-micro (cl-remove-if-not
                        (lambda (r)
                          (and (equal "input-queued" (plist-get r :type))
                               (plist-get (plist-get r :frozen)
                                          :micro-run-depth)))
                        records))
         (usage (cl-remove-if-not
                 (lambda (r) (equal "usage" (plist-get r :type)))
                 records))
         (out-total (cl-reduce #'+ (mapcar (lambda (r) (or (plist-get r :output) 0)) usage)
                               :initial-value 0))
         (in-total (cl-reduce #'+ (mapcar (lambda (r) (or (plist-get r :input) 0)) usage)
                               :initial-value 0))
         (report-size (or (and (file-exists-p report-file)
                               (nth 7 (file-attributes report-file)))
                          0))
         (failures nil))
    ;; Criterion 10: a real chain of at least two micro-runs.
    (unless (>= (length handoffs) 1)
      (push (format "the journal holds %d handoff events, expected >= 1"
                    (length handoffs))
            failures))
    (unless (>= (length turn-ends) 2)
      (push (format "the journal holds %d turn-end records, expected >= 2 (a chain)"
                    (length turn-ends))
            failures))
    (unless (member "handed-off" states)
      (push (format "no turn ended handed-off (states: %S)" states) failures))
    ;; Two honest endings exist.  A chain that fits the task ends
    ;; `completed'; a chain that reaches its limit ends `handed-off' --
    ;; every run handed the work on and the person continues it.  Both
    ;; are honest (the live run of 2026-12-15 stopped at the limit with
    ;; 83 of 84 report sections and an exact next step).  A `failed'
    ;; ending is not honest.
    (unless (cl-every (lambda (s) (member s '("completed" "handed-off")))
                      (remove nil states))
      (push (format "a dishonest ending in the chain (states: %S)" states)
            failures))
    (unless (or (= (length queued-micro) (length handoffs))
                (= (length queued-micro) (1- (length handoffs))))
      (push (format "%d continuations queued for %d handoffs: neither a "
                    "fully continued chain nor an honest stop at the limit"
                    (length queued-micro) (length handoffs))
            failures))
    (unless (> report-size 0)
      (push "the report file is missing or empty" failures))
    (let ((failed-attempts
           (cl-count-if
            (lambda (r)
              (and (equal "tool-end" (plist-get r :type))
                   (equal "handoff" (plist-get r :tool))
                   (eq :false (plist-get r :ok))))
            records)))
      (message "live-handoff-chain: failed handoff attempts: %d"
               failed-attempts))
    (when (>= elapsed deadline-seconds)
      (push (format "the deadline of %ds was reached before the chain settled"
                    deadline-seconds)
            failures))
    (message "live-handoff-chain: turns %d, states %S, handoffs %d, continuations %d, tokens in %d out %d, report %d bytes"
             (length turn-ends) states (length handoffs)
             (length queued-micro) in-total out-total report-size)
    failures))

(let* ((key (getenv "YEAH_LIVE_KEY"))
       (host (or (getenv "YEAH_LIVE_HOST") "api.z.ai"))
       (endpoint (or (getenv "YEAH_LIVE_ENDPOINT") "/api/v1/responses"))
       (model (or (getenv "YEAH_LIVE_MODEL") "glm-5.3-flash"))
       (budget (let ((raw (getenv "YEAH_LIVE_BUDGET")))
                 (if (and raw (string-match "\\`[0-9]+\\'" raw))
                     (string-to-number raw)
                   yeah-turn-default-max-output)))
       (name (or (getenv "YEAH_LIVE_NAME") "live-handoff-chain"))
       (deadline-seconds (let ((raw (getenv "YEAH_LIVE_DEADLINE")))
                           (if (and raw (string-match "\\`[0-9]+\\'" raw))
                               (string-to-number raw)
                             2700)))
       (root (yeah-live-handoff--root))
       (session-root (yeah-live-handoff--session-root root))
       (report-file (format "/tmp/yeah-live-lib-report-%s.md" name))
       (started (float-time))
       (session nil)
       (control nil)
       (failures nil))
  (unless key
    (message "live-handoff-chain: skipped — no YEAH_LIVE_KEY in the environment")
    (kill-emacs 0))

  ;; The backend follows the endpoint: a `/responses' endpoint serves
  ;; the Responses API (GLM), any other endpoint is the OpenAI-compatible
  ;; chat completions of the provider (MiniMax serves /v1/chat/completions
  ;; -- the owner named its account for live runs on 2026-12-16 while the
  ;; GLM accounts wait for their quota reset).
  (setq gptel-backend
        (if (and (string-suffix-p "/responses" endpoint)
                 (fboundp 'gptel-make-openai-responses))
            (gptel-make-openai-responses "yeah-live-handoff"
              :host host
              :endpoint endpoint
              :key key
              :models (list (intern model))
              :stream t)
          (gptel-make-openai "yeah-live-handoff"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model))
            :stream t)))
  (setq gptel-model (intern model))
  ;; The tools of the kernel, handoff included; the task is analysis in
  ;; this repository, and the rules of the run allow the tools it needs.
  (yeah-tools--ensure-built-ins)
  (setq yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow)))
  (setq session (yeah-session-open name session-root root))
  (setq control (yeah-control-new session nil nil 120000 3))
  ;; The per-run output budget of the chain: the defcustom is read when
  ;; each turn is built, so the binding has to cover the whole chain.
  (setq yeah-turn-default-max-output budget)
  (delete-file report-file nil)
  (delete-file (format "%s.lock" report-file) nil)
  (yeah-control-submit
   control
   (format
    "Составь подробный технический отчёт по каталогу %s/lib этого \
репозитория. Для каждого .el файла напиши раздел: назначение файла, \
ключевые функции и их роли, взаимодействие с другими файлами. Раздел по файлу -- компактный, 5-10 предложений. В конце \
добавь раздел об архитектурных слоях (tools, turn, control, events, \
acp). Записывай отчёт в файл %s постепенно, по мере изучения файлов -- \
дописывай разделы, а не переписывай файл заново. Работа большая: она \
не помещается в один заход, продолжай с того места, где остановился. \
Когда все файлы покрыты и отчёт дописан, вызови finish с коротким \
итогом."
    root report-file))
  ;; The chain runs by itself; the driver waits.  The deadline is
  ;; generous: the baseline walked 4 micro-runs in about 36 minutes.
  (let ((deadline (+ started deadline-seconds)))
    (while (and (< (float-time) deadline)
                (or (not (yeah-control-done-p control))
                    (/= 0 (length (yeah-control-pending control)))))
      (accept-process-output nil 0.5)))
  (let* ((elapsed (- (float-time) started))
         (records (yeah-session-records session)))
    (setq failures (yeah-live-handoff--criteria
                    records report-file elapsed deadline-seconds))
    (message "live-handoff-chain: elapsed %.0fs, deadline %ds, session %s, journal %s"
             elapsed deadline-seconds name (plist-get session :path))
    (dolist (failure failures)
      (message "live-handoff-chain: FAIL %s" failure))
    (if failures
        (kill-emacs 1)
      (kill-emacs 0))))

;;; live-handoff-chain.el ends here
