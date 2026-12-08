;;; live-evidence-register.el --- the third wave made through Yeah -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The third live wave: a session of Yeah brings the README of the
;; project up to date with the live checks of the waves: the drivers of the waves i20, i24 and i30 enter the register of the live evidence, then the session runs the method of the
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

(defconst yeah-evidence--tools '("read" "glob" "grep" "edit" "write" "bash"
                              "job-wait" "job-status" "job-read"
                              "git_status" "git_diff")
  "The tools the task is allowed to use.")

(defconst yeah-evidence--lesson
  "The method is quiet while it works: it has stretches of minutes in
which it prints nothing, and an idle bound stops a command that stays
quiet.  Give the bash call a timeout of at least 600 seconds and NO idle
bound, and wait for the end of the job with job-wait -- never with sleep,
never by polling a log, never by waiting on a process that is not the
job.  The verdict of the method is read after the run: `mathc map'
answers it (the run itself binds the evidence and the map names the
verdict).  The run must exit 0 and the map must answer green."
  "The lesson of the first run of this session: the idle bound bit the
fixed-point session, and the deadline of the driver bit this one -- wait
belongs to the job, and the driver waits longer than the task needs.")

(defun yeah-evidence--root ()
  "Return the absolute root of this repository."
  (file-truename
   (or (locate-dominating-file (or load-file-name buffer-file-name
                                    default-directory)
                               "spec.json")
       default-directory)))

(defun yeah-evidence--session-root (root)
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


(defun yeah-evidence--wait (turn &optional timeout)
  "Wait for TURN to reach a terminal state and return that state."
  (let ((deadline (+ (float-time) (or timeout 1800))))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (yeah-turn-state turn)))

(defun yeah-evidence--register-p (root)
  "Return whether the register at ROOT carries the three live drivers."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "docs/LIVE-EVIDENCE.md" root))
    (let ((text (buffer-string))
          (count 0)
          (pos 0))
      (dolist (driver '("live-first-through-yeah.el"
                        "live-fixed-point-road.el"
                        "live-third-wave.el"))
        (when (string-match-p (regexp-quote driver) text)
          (setq count (1+ count))))
      (while (string-match "2026-12-08" text pos)
        (setq count (1+ count)
              pos (match-end 0)))
      (>= count 6))))

(defun yeah-evidence--journal-failure (session)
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

(defun yeah-evidence--task ()
  "Run the task in this repository and return a failure message, or nil."
  (let* ((key (getenv "YEAH_TEST_KEY"))
         (host (or (getenv "YEAH_TEST_HOST") "api.minimax.io"))
         (endpoint (or (getenv "YEAH_TEST_ENDPOINT") "/v1/chat/completions"))
         (model (or (getenv "YEAH_TEST_MODEL") "MiniMax-M3"))
         (root (yeah-evidence--root))
         (session-root (yeah-evidence--session-root root))
         (session nil)
         (control nil)
         (turn nil)
         (state nil)
         (failure nil))
    (unless key
      (message "evidence-register: skipped — no YEAH_TEST_KEY in the environment")
      (kill-emacs 0))
    (setq gptel-backend
          (gptel-make-openai "yeah-third"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model))))
    (setq gptel-model (intern model))
    (dolist (tool yeah-evidence--tools)
      (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow)))
    (setq session (yeah-session-open "evidence-register" session-root root))
    (setq control
          (yeah-control-new
           session
           (lambda (prompt callback)
             (yeah-gptel-request
              prompt
              callback
              :system (format "You are an agent inside Emacs, working in the repository of Yeah itself, at %s. You have tools: %s. Act with the tools; do not describe what you are about to do. A command that runs long answers with the id of its job: read it with job-status and job-read, and wait for its end with job-wait — never wait with sleep, never poll a log, never detach a process from the run. A command that stays quiet may still be working: give a long check no idle bound. Change no file outside the task. When the work is done and verified, call the finish tool with a summary."
                              root
                              (string-join yeah-evidence--tools ", "))))
           nil nil 3))
    (let ((task
           (if (yeah-evidence--register-p root)
               (concat
                "The register docs/LIVE-EVIDENCE.md of this repository already carries the three rows of the live checks of 2026-12-08 -- the work of a previous run of this session. The task of THIS run is the standing verification. "
                (format "Run the method of the repository, from the root of this repository (%s): the command `mathc run' (about five minutes; quiet stretches of minutes are normal -- timeout of at least 600 seconds and NO idle bound). The call of bash will hand its job over -- wait for the end of the job with job-wait and read the exit code and the verdict from its answer. The method must exit 0 and the map must answer green." root)
                " "
                yeah-evidence--lesson)
             (concat
              "The file docs/LIVE-EVIDENCE.md of this repository carries a section 'The register' -- a table whose rows name the live checks of the directory tests/live/ and the date of their last recorded run. Three live checks of 2026-12-08 are missing from it: tests/live/live-first-through-yeah.el (the first wave made through Yeah), tests/live/live-fixed-point-road.el (the second), and tests/live/live-third-wave.el (the third). Add three rows to that table, in the style of the rows that are already there (the same five columns), one for each driver: read the driver file to learn what it proves, name the wave of the day it belongs to, and put 2026-12-08 as the date of the last recorded run. "
              (format "Then run the method of the repository, from the root of this repository (%s): the command `mathc run' (about five minutes; quiet stretches of minutes are normal -- timeout of at least 600 seconds and NO idle bound). The call of bash will hand its job over -- wait for the end of the job with job-wait and read the exit code and the verdict from its answer. The method must exit 0 and its verdict must be green. Change no file other than docs/LIVE-EVIDENCE.md. When the rows are written and the method has answered, call the finish tool with a summary that names the three rows and the exit code and the verdict of the method."
                      root)
              " "
              yeah-evidence--lesson))))
      (yeah-control-ask control task))
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (message "evidence-register: the run did not start")
      (kill-emacs 1))
    (setq state (yeah-evidence--wait turn))
    (message "evidence-register: state=%S" state)
    (message "evidence-register: the journal of the session is %s"
             (plist-get session :path))
    (message "evidence-register: the journal holds %d records"
             (length (yeah-session-records session)))
    (unless (equal state 'completed)
      (setq failure (format "the run ended in %S" state)))
    (unless (yeah-evidence--register-p root)
      (setq failure "the register does not carry the three live drivers after the run"))
    (let ((road (yeah-evidence--journal-failure session)))
      (when road
        (setq failure road)))
    failure))

(let ((failure (yeah-evidence--task)))
  (when failure
    (message "evidence-register: %s" failure)
    (kill-emacs 1))
  (message "evidence-register: the wave was made through Yeah on the road of the wait")
  (kill-emacs 0))

;;; live-evidence-register.el ends here.
