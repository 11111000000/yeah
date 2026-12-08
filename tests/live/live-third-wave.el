;;; live-third-wave.el --- the third wave made through Yeah -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The third live wave: a session of Yeah brings the README of the
;; project up to date with the waves i24-i29, runs the method of the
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

(defconst yeah-third--tools '("read" "glob" "grep" "edit" "write" "bash"
                              "job-wait" "job-status" "job-read"
                              "git_status" "git_diff")
  "The tools the task is allowed to use.")

(defun yeah-third--root ()
  "Return the absolute root of this repository."
  (file-truename
   (or (locate-dominating-file (or load-file-name buffer-file-name
                                    default-directory)
                               "spec.json")
       default-directory)))

(defun yeah-third--session-root (root)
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


(defun yeah-third--wait (turn &optional timeout)
  "Wait for TURN to reach a terminal state and return that state."
  (let ((deadline (+ (float-time) (or timeout 1200))))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (yeah-turn-state turn)))

(defun yeah-third--readme-p (root)
  "Return whether the README at ROOT carries the waves i24-i29."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "README.md" root))
    (let ((text (buffer-string)))
      (and (string-match-p "job-wait" text)
           (string-match-p "i2[456789]" text)))))

(defun yeah-third--journal-failure (session)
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

(defun yeah-third--task ()
  "Run the task in this repository and return a failure message, or nil."
  (let* ((key (getenv "YEAH_TEST_KEY"))
         (host (or (getenv "YEAH_TEST_HOST") "api.minimax.io"))
         (endpoint (or (getenv "YEAH_TEST_ENDPOINT") "/v1/chat/completions"))
         (model (or (getenv "YEAH_TEST_MODEL") "MiniMax-M3"))
         (root (yeah-third--root))
         (session-root (yeah-third--session-root root))
         (session nil)
         (control nil)
         (turn nil)
         (state nil)
         (failure nil))
    (unless key
      (message "third wave: skipped — no YEAH_TEST_KEY in the environment")
      (kill-emacs 0))
    (setq gptel-backend
          (gptel-make-openai "yeah-third"
            :host host
            :endpoint endpoint
            :key key
            :models (list (intern model))))
    (setq gptel-model (intern model))
    (dolist (tool yeah-third--tools)
      (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow)))
    (setq session (yeah-session-open "third-wave" session-root root))
    (setq control
          (yeah-control-new
           session
           (lambda (prompt callback)
             (yeah-gptel-request
              prompt
              callback
              :system (format "You are an agent inside Emacs, working in the repository of Yeah itself, at %s. You have tools: %s. Act with the tools; do not describe what you are about to do. A command that runs long answers with the id of its job: read it with job-status and job-read, and wait for its end with job-wait — never wait with sleep, never poll a log, never detach a process from the run. A command that stays quiet may still be working: give a long check no idle bound. Change no file outside the task. When the work is done and verified, call the finish tool with a summary."
                              root
                              (string-join yeah-third--tools ", "))))
           nil nil 3))
    (yeah-control-ask
     control
     (format
      "The README.md of this repository has a section 'What v0.10.2 carries' whose bullets end at wave i23. Add one bullet to that list, in the style of the bullets that are already there, naming what the waves i24-i29 carried: the second wave made through Yeah (a live session that ran the method and waited for its verdict with job-wait), the anchors of the diagrams that name the definitions instead of the lines, the standing check that requires every control of the specification to reach its subject, and the correction of how the reasoning of the model is delivered. Then run the method of the repository, from the root of this repository (%s): the command `mathc run' (about four minutes; the method checks every claim and shows that every control bites). The call of bash will hand its job over — wait for the end of the job with job-wait and read the exit code and the verdict from its answer. The method must exit 0 and its verdict must be green. Change no file other than README.md. When the bullet is written and the method has answered, call the finish tool with a summary that names the exit code of the run and its verdict."
      root))
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (message "third wave: the run did not start")
      (kill-emacs 1))
    (setq state (yeah-third--wait turn))
    (message "third wave: state=%S" state)
    (message "third wave: the journal of the session is %s"
             (plist-get session :path))
    (message "third wave: the journal holds %d records"
             (length (yeah-session-records session)))
    (unless (equal state 'completed)
      (setq failure (format "the run ended in %S" state)))
    (unless (yeah-third--readme-p root)
      (setq failure "the README does not carry the waves i24-i29 after the run"))
    (let ((road (yeah-third--journal-failure session)))
      (when road
        (setq failure road)))
    failure))

(let ((failure (yeah-third--task)))
  (when failure
    (message "third wave: %s" failure)
    (kill-emacs 1))
  (message "third wave: the wave was made through Yeah on the road of the wait")
  (kill-emacs 0))

;;; live-third-wave.el ends here.
