;;; live-clean-slate.el --- the road of job-wait measured on a clean slate -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The third live wave: a session of Yeah brings the README of the
;; project with no evidence bound yet (.math is empty), waits for the end of the method with job-wait, reads the exit code and the verdict from the answer of the wait of the
;; repository, waits for its end with `job-wait' (the road of wave i22,
;; the telling of wave i25), reads the exit code and the verdict from
;; the answer of the wait, and finishes.  The journal of the session is
;; the evidence.
;;
;; The configuration comes from the environment:
;;
;;   YEAH_TEST_KEY       the API key; without it the check skips
;;   YEAH_TEST_HOST      the API host
;;   YEAH_TEST_ENDPOINT  the chat endpoint of the provider
;;   YEAH_TEST_MODEL     the model
;;
;; Exit codes: 0 — the wave was made through Yeah; 1 — it was not.

;;; Code:

(require 'gptel)
(require 'gptel-openai)
(require 'yeah-control)
(require 'yeah-gptel)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defconst yeah-clean--tools '("read" "glob" "grep" "edit" "write" "bash"
                              "job-wait" "job-status" "job-read"
                              "git_status" "git_diff")
  "The tools the task is allowed to use.")

(defun yeah-clean--root ()
  "Return the absolute root of this repository."
  (file-truename
   (or (locate-dominating-file (or load-file-name buffer-file-name
                                    default-directory)
                               "spec.json")
       default-directory)))

(defun yeah-clean--session-root (root)
  "Return the durable session directory of the repository at ROOT."
  (let* ((true-root (file-truename root))
         (hash (secure-hash 'sha256
                            (encode-coding-string true-root 'utf-8)))
         (base (or (getenv "XDG_DATA_HOME")
                   (expand-file-name ".local/share/" (getenv "HOME"))))
         (directory (expand-file-name
                     (format "yeah/projects/%s/" hash) base)))
    (make-directory directory t)
    directory))


(defun yeah-clean--wait (turn &optional timeout)
  "Wait for TURN to reach a terminal state and return that state."
  (let ((deadline (+ (float-time) (or timeout 1800))))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (yeah-turn-state turn)))

(defun yeah-clean--verdict-p (session)
  "Return the verdict text from the answer of job-wait in SESSION, or nil."
  (let* ((records (yeah-session-records session))
         (ends (cl-remove-if-not
                (lambda (record)
                  (and (equal (plist-get record :type) "tool-end")
                       (equal "job-wait" (plist-get record :tool))))
                records))
         (last (car (last ends))))
    (when last
      (let ((payload (or (plist-get last :payload) "")))
        (when (string-match-p "verdict: green" payload)
          payload)))))

(defun yeah-clean--journal-failure (session)
  "Return the failure of the road in the journal of SESSION, or nil."
  (let* ((records (yeah-session-records session))
         (requests (cl-remove-if-not
                    (lambda (record)
                      (equal (plist-get record :type) "tool-request"))
                    records))
         (ends (cl-remove-if-not
                (lambda (record)
                  (equal (plist-get record :type) "tool-end"))
                records))
         (bash-method
          (cl-find-if
           (lambda (record)
             (and (equal "bash" (plist-get record :tool))
                  (string-match-p "mathc run"
                                  (or (plist-get record :args) ""))))
           requests))
         (wait-end
          (car (last (cl-remove-if-not
                      (lambda (record)
                        (equal "job-wait" (plist-get record :tool)))
                      ends))))
         (sleeping
          (cl-find-if
           (lambda (record)
             (and (equal "bash" (plist-get record :tool))
                  (string-match-p "sleep"
                                  (or (plist-get record :args) ""))))
           requests)))
    (cond
     ((null bash-method)
      "the journal holds no bash call that started the method")
     ((null wait-end)
      "the journal holds no answer of job-wait")
     ((not (equal 0 (plist-get wait-end :exit_code)))
      (format "the run of the method did not answer 0 through the wait: %S"
              (plist-get wait-end :exit_code)))
     (sleeping
      "the journal holds a bash command that sleeps")
     (t nil))))

(defun yeah-clean--task ()
  "Run the task in this repository and return a failure message, or nil."
  (let* ((key (getenv "YEAH_TEST_KEY"))
         (host (or (getenv "YEAH_TEST_HOST") "api.minimax.io"))
         (endpoint (or (getenv "YEAH_TEST_ENDPOINT") "/v1/chat/completions"))
         (model (or (getenv "YEAH_TEST_MODEL") "MiniMax-M3"))
         (root (yeah-clean--root))
         (session-root (yeah-clean--session-root root))
         (session nil)
         (control nil)
         (turn nil)
         (state nil)
         (failure nil))
    (unless key
      (message "clean slate: skipped — no YEAH_TEST_KEY in the environment")
      (kill-emacs 0))
    (setq gptel-backend
          (gptel-make-openai "yeah-third"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model))))
    (setq gptel-model (intern model))
    (dolist (tool yeah-clean--tools)
      (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow)))
    (setq session (yeah-session-open "clean-slate" session-root root))
    (setq control
          (yeah-control-new
           session
           (lambda (prompt callback)
             (yeah-gptel-request
              prompt
              callback
              :system (format "You are an agent inside Emacs, working in the repository of Yeah itself, at %s. You have tools: %s. Act with the tools; do not describe what you are about to do. A command that runs long answers with the id of its job: read it with job-status and job-read, and wait for its end with job-wait — never wait with sleep, never poll a log, never detach a process from the run. A command that stays quiet may still be working: give a long check no idle bound. Change no file outside the task. When the work is done and verified, call the finish tool with a summary."
                              root
                              (string-join yeah-clean--tools ", "))))
           nil nil 3))
    (yeah-control-ask
     control
     (format
      "The directory .math of this worktree holds no evidence of the method yet: the map of the claims answers unknown before the run, and unknown is not pass. Run the method of the repository, from the root of this repository (%s): the command `mathc run` -- it takes about five to eight minutes on a fresh state and has quiet stretches of minutes (a timeout of at least 900 seconds and NO idle bound). The call of bash will hand its job over -- the answer names the job as `bash job-2: still running...`, and the id of the job is the word `job-2` in it: wait for the end of the job with job-wait (the id, the timeout) and read the exit code and the verdict from its answer. Then `mathc map` answers green -- read it and name the verdict. The call of bash will hand its job over — wait for the end of the job with job-wait and read the exit code and the verdict from its answer. The method must exit 0 and its verdict must be green. Change no file at all: this run measures the road. When the verdict is read, call the finish tool with a summary that names the exit code of the run, its verdict, and its duration."
      root))
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (message "clean slate: the run did not start")
      (kill-emacs 1))
    (setq state (yeah-clean--wait turn))
    (message "clean slate: state=%S" state)
    (message "clean slate: the journal of the session is %s"
             (plist-get session :path))
    (message "clean slate: the journal holds %d records"
             (length (yeah-session-records session)))
    (unless (equal state 'completed)
      (setq failure (format "the run ended in %S" state)))
    (let ((verdict (yeah-clean--verdict-p session)))
      (unless verdict
        (setq failure "the answer of job-wait carries no verdict: green")))
    (let ((road (yeah-clean--journal-failure session)))
      (when road
        (setq failure road)))
    failure))

(let ((failure (yeah-clean--task)))
  (when failure
    (message "clean slate: %s" failure)
    (kill-emacs 1))
  (message "clean slate: the wave was made through Yeah on the road of the wait")
  (kill-emacs 0))

;;; live-clean-slate.el ends here.
