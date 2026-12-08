;;; live-fixed-point-road.el --- the second wave through Yeah: the loop waits for its run -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The fixed point of the project is the goal E of docs/GOALS-2026-11.md:
;; a session of Yeah develops Yeah.  Wave i20 was the first step (a live
;; session edited a live check and verified it); the share of the waves
;; made through the kernel stood at 1 of 12 (scripts/fixed-point-share,
;; 2026-12-08).  This check is the second step, and its shape is the one
;; the session of 2026-12-08 could not walk: the live session edits the
;; README of Yeah itself, then runs the method of the repository
;; (`mathc run', about four minutes), and the road is the point -- the
;; call of bash hands the job over, the session waits for its end with
;; `job-wait', and the verdict of the run (exit code, state and output)
;; reaches the model through the tool.  The journal of the session is
;; the evidence: it must hold the bash call that started the method, the
;; job-wait call that waited for it, the exit code of the run in the
;; tool-end of the wait, and no command of the model that sleeps.
;;
;; The task is real: the README of v0.10.2 carries a list of what the
;; recent waves did, and the waves i21-i23 are missing from it.  The
;; session writes the three bullets, in the style of the bullets that
;; are already there.
;;
;; The configuration comes from the environment, so that no key is ever
;; written into this repository:
;;
;;   YEAH_TEST_KEY       the API key; without it the check skips
;;   YEAH_TEST_HOST      the API host, for example api.z.ai
;;   YEAH_TEST_ENDPOINT  the chat endpoint of the provider
;;   YEAH_TEST_MODEL     the model
;;
;; Exit codes: 0 — the wave was made through Yeah on the road of the
;; wait; 1 — it was not.

;;; Code:

(require 'gptel)
(require 'gptel-openai)
(require 'yeah-control)
(require 'yeah-gptel)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(defconst yeah-fixed--tools '("read" "glob" "grep" "edit" "write" "bash"
                              "job-wait" "job-status" "job-read"
                              "git_status" "git_diff")
  "The tools the task is allowed to use.
The tools of the job are the road this check measures: the git review
tools are read-only, and the wave i20 driver learned the hard way that
they belong to the tools of the task.")

(defconst yeah-fixed--lesson
  "The method is quiet while it works: it has stretches of minutes in
which it prints nothing, and an idle bound stops a command that stays
quiet.  Give the bash call a timeout of at least 600 seconds and NO idle
bound, and wait for the end of the job with job-wait -- never with sleep,
never by polling a log, never by waiting on a process that is not the
job.  The verdict of the method is read after the run: `mathc map'
answers it (the run itself binds the evidence and the map names the
verdict).  The run must exit 0 and the map must answer green."
  "The lesson of the first run: the idle bound bit it, and the wait
belongs to the job and to nothing else.")

(defun yeah-fixed--root ()
  "Return the absolute root of this repository."
  (file-truename
   (or (locate-dominating-file (or load-file-name buffer-file-name
                                    default-directory)
                               "spec.json")
       default-directory)))

(defun yeah-fixed--session-root (root)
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

(defun yeah-fixed--wait (turn &optional timeout)
  "Wait for TURN to reach a terminal state and return that state."
  (let ((deadline (+ (float-time) (or timeout 1200))))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (yeah-turn-state turn)))

(defun yeah-fixed--readme-road-p (root)
  "Return whether the README at ROOT carries the three waves."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "README.md" root))
    (let ((text (buffer-string)))
      (and (string-match-p "job-wait" text)
           (string-match-p "i21" text)
           (string-match-p "reasoning" text)))))

(defun yeah-fixed--journal-failure (session)
  "Return the failure of the road in the journal of SESSION, or nil.
The road is the point of this check: the bash call that started the
method, the job-wait call that waited for its end, the exit code of the
run in the tool-end of the wait, and no command of the model that
sleeps."
  (let* ((records (yeah-session-records session))
         (requests (cl-remove-if-not
                    (lambda (record)
                      (equal (plist-get record :type) "tool-request"))
                    records))
         (ends (cl-remove-if-not
                (lambda (record)
                  (equal (plist-get record :type) "tool-end"))
                    records))
         (bash-started-method
          (cl-find-if
           (lambda (record)
             (and (equal "bash" (plist-get record :tool))
                  (string-match-p "mathc run"
                                  (or (plist-get record :args) ""))))
           requests))
         (wait-call
          (cl-find-if
           (lambda (record)
             (equal "job-wait" (plist-get record :tool)))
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
     ((null bash-started-method)
      "the journal holds no bash call that started the method")
     ((null wait-call)
      "the journal holds no call of job-wait: the session did not wait for its run")
     ((null wait-end)
      "the journal holds no answer of job-wait")
     ((not (equal 0 (plist-get wait-end :exit_code)))
      (format "the run of the method did not answer 0 through the wait: %S"
              (plist-get wait-end :exit_code)))
     (sleeping
      "the journal holds a bash command that sleeps: the model polled instead of waiting")
     (t nil))))

(defun yeah-fixed--task ()
  "Run the task in this repository and return a failure message, or nil."
  (let* ((key (getenv "YEAH_TEST_KEY"))
         (host (or (getenv "YEAH_TEST_HOST") "api.minimax.io"))
         (endpoint (or (getenv "YEAH_TEST_ENDPOINT") "/v1/chat/completions"))
         (model (or (getenv "YEAH_TEST_MODEL") "MiniMax-M3"))
         (root (yeah-fixed--root))
         (session-root (yeah-fixed--session-root root))
         (session nil)
         (control nil)
         (turn nil)
         (state nil)
         (failure nil))
    (unless key
      (message "fixed-point-road: skipped — no YEAH_TEST_KEY in the environment")
      (kill-emacs 0))
    (when (yeah-fixed--readme-road-p root)
      (message "fixed-point-road: the README already carries the three waves; the task of this run is the standing verification"))
    (setq gptel-backend
          (gptel-make-openai "yeah-fixed"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model))))
    (setq gptel-model (intern model))
    (dolist (tool yeah-fixed--tools)
      (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow)))
    (setq session (yeah-session-open "fixed-point-road" session-root root))
    (setq control
          (yeah-control-new
           session
           (lambda (prompt callback)
             (yeah-gptel-request
              prompt
              callback
              :system (format "You are an agent inside Emacs, working in the repository of Yeah itself, at %s. You have tools: %s. Act with the tools; do not describe what you are about to do. A command that runs long answers with the id of its job: read it with job-status and job-read, and wait for its end with job-wait — never wait with sleep, never poll a log, never detach a process from the run. Change no file outside the task. When the work is done and verified, call the finish tool with a summary."
                              root
                              (string-join yeah-fixed--tools ", "))))
           nil nil 3))
    (let ((task
           (if (yeah-fixed--readme-road-p root)
               (concat
                "The README.md of this repository already carries the three bullets of the waves i21-i23 in the section 'What v0.10.2 carries' -- the work of a previous run of this session. The task of THIS run is the standing verification. "
                (format "Run the method of the repository, from the root of this repository (%s): the command `mathc run'." root)
                " "
                yeah-fixed--lesson)
             (concat
              "The README.md of this repository has a section 'What v0.10.2 carries' -- a list of bullets, each naming what one recent wave did. The last three waves are missing from it. Add three bullets to that list, in the style of the bullets that are already there: one for wave i21 (the review of the live session of 2026-12-08 and the three traps of the loop it recorded in ELISP_BEST_PRACTICES.md), one for wave i22 (the tool job-wait: a session that starts a long command learns its verdict -- the exit code, the state and the output of the run reach the model through the tool), and one for wave i23 (the reasoning of the model travels whole: the bound of a reasoning record is its own, separate from the bound of a failure reason). "
              (format "Then run the method of the repository, from the root of this repository (%s): the command `mathc run' (it takes about four minutes; the method checks every claim and shows that every control bites). " root)
              yeah-fixed--lesson
              " Change no file other than README.md."))))
      (yeah-control-ask control task))
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (message "fixed-point-road: the run did not start")
      (kill-emacs 1))
    (setq state (yeah-fixed--wait turn))
    (message "fixed-point-road: state=%S" state)
    (message "fixed-point-road: the journal of the session is %s"
             (plist-get session :path))
    (message "fixed-point-road: the journal holds %d records"
             (length (yeah-session-records session)))
    (unless (equal state 'completed)
      (setq failure (format "the run ended in %S" state)))
    (unless (yeah-fixed--readme-road-p root)
      (setq failure "the README does not carry the three waves after the run"))
    (let ((road (yeah-fixed--journal-failure session)))
      (when road
        (setq failure road)))
    failure))

(let ((failure (yeah-fixed--task)))
  (when failure
    (message "fixed-point-road: %s" failure)
    (kill-emacs 1))
  (message "fixed-point-road: the wave was made through Yeah on the road of the wait")
  (kill-emacs 0))

;;; live-fixed-point-road.el ends here.
