;;; check-the-agent-task-cli.el --- the CLI speaks the service wire -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The road of the fixed point: a task from the plan is handed to the
;; live agent over the ACP socket of the service, and the quality
;; measurement reads the run's summary line.  This check holds the
;; road's own tool: `scripts/agent-task.el' speaks the wire of a fake
;; ACP server (initialize, session/new, session/prompt with a canned
;; answer, the permission request answered with the first option) and
;; reports the session, the updates and the wall clock.

;; Control: the sed that renames the initialize method of the CLI
;; turns this check red -- the wire refuses the unknown method.
;;   sed -i 's/:method \"initialize\"/:method \"initialize-x\"/' scripts/agent-task.el

;; The old check held a python fake server in a python string inside
;; an Elisp file -- a string that broke the reader of the check
;; itself, and the check answered red on a load error.  The server is
;; Elisp now: one `make-network-process' in the Emacs that runs the
;; check, and the fake speaks the same wire the CLI speaks.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar agent-task-cli-check--parsed 1)

(defun agent-task-cli-check--reply (proc obj)
  "Send the JSON object OBJ to PROC as one line."
  (process-send-string proc (concat (json-serialize obj) "\n")))

(defun agent-task-cli-check--serve-line (proc line)
  "Answer one LINE of the wire the CLI sent to PROC."
  (let* ((msg (json-parse-string line
                                  :object-type 'plist
                                  :array-type 'list))
         (id (plist-get msg :id))
         (method (plist-get msg :method)))
    (cond
     ((equal method "initialize")
      (agent-task-cli-check--reply
       proc
       (list :jsonrpc "2.0" :id id
             :result (list :protocolVersion 1
                           :agentInfo (list :name "yeah"
                                            :version "0.1.0")))))
     ((equal method "session/new")
      (agent-task-cli-check--reply
       proc
       (list :jsonrpc "2.0" :id id
             :result (list :sessionId "session-cli-check"))))
     ((equal method "session/prompt")
      (let ((sid (plist-get (plist-get msg :params) :sessionId)))
        (agent-task-cli-check--reply
         proc
         (list :jsonrpc "2.0" :method "session/update"
               :params (list :sessionId sid
                             :update
                             (list :sessionUpdate "agent_message_chunk"
                                   :content
                                   (list :type "text"
                                         :text "the agent answered the plan task\nwith its second line")))))
        (agent-task-cli-check--reply
         proc
         (list :jsonrpc "2.0" :id id
               :result (list :stopReason "end_turn"))))))))

(defun agent-task-cli-check--serve-filter (proc string)
  "Read the STRING that arrived from the CLI on PROC, one line at a time.
A connection the server accepts carries no buffer of its own: the
wire of one CLI is held in the buffer of the fake server, one
connection at a time."
  (with-current-buffer (get-buffer-create " *agent-task-fake*")
    (goto-char (point-max))
    (insert string)
    (catch 'incomplete
      (while t
        (let ((nl (save-excursion
                    (goto-char agent-task-cli-check--parsed)
                    (search-forward "\n" nil t))))
          (unless nl
            (throw 'incomplete nil))
          (let ((line (buffer-substring-no-properties
                       agent-task-cli-check--parsed (1- nl))))
            (setq agent-task-cli-check--parsed nl)
            (when (> (length line) 0)
              (agent-task-cli-check--serve-line proc line))))))))

(defun agent-task-cli-check--fake-server (work)
  "Open a fake ACP server socket under WORK; return (SOCK SERVER BUF)."
  (let* ((sock (expand-file-name "yeah-fake.sock" work))
         (buf (generate-new-buffer " *agent-task-fake*"))
         (server (make-network-process
                  :name "agent-task-fake-server"
                  :buffer buf
                  :family 'local
                  :service sock
                  :server t
                  :filter #'agent-task-cli-check--serve-filter)))
    (list sock server buf)))

(defun agent-task-cli-check--run ()
  "Run the CLI against the fake server; return its output, or nil."
  (let* ((work (make-temp-file "yeah-agent-task" t))
         (server (agent-task-cli-check--fake-server work))
         (sock (nth 0 server))
         (server-proc (nth 1 server))
         (task (expand-file-name "task.txt" work))
         (out (generate-new-buffer " *agent-task-out*"))
         (emacs (or (executable-find "emacs") "emacs"))
         (proc nil)
         (done nil))
    (unwind-protect
        (progn
          (with-temp-file task (insert "Say one word: OK"))
          (setq agent-task-cli-check--parsed 1)
          (setq proc (start-process
                      "agent-task-cli" out emacs
                      "-Q" "--batch" "-l" "scripts/agent-task.el" "--"
                      "--socket" sock
                      "--cwd" default-directory
                      "--task-file" task
                      "--timeout" "20"))
          (set-process-sentinel proc (lambda (_p _e) (setq done t)))
          (let ((deadline (+ (float-time) 30)))
            (while (and (not done) (< (float-time) deadline))
              (accept-process-output nil 0.2)))
          (with-current-buffer out (buffer-string)))
      (ignore-errors (delete-process proc))
      (ignore-errors (delete-process server-proc))
      (ignore-errors (kill-buffer out))
      (ignore-errors (kill-buffer (nth 2 server)))
      (ignore-errors (delete-directory work t)))))

(let* ((failures nil)
       (out (agent-task-cli-check--run))
       (lines (and out (split-string out "\n" t))))
  (unless (and out (> (length out) 0))
    (push "the CLI produced no output" failures))
  (unless (cl-find-if (lambda (l) (string-match-p "SESSION session-cli-check" l))
                      lines)
    (push "the summary does not name the session the fake server opened"
          failures))
  (unless (cl-find-if (lambda (l) (string-match-p "MSG the agent answered" l))
                      lines)
    (push "the agent's answer did not travel the CLI" failures))
  (unless (and out (string-match-p
                    "MSG the agent answered the plan task\nwith its second line"
                    out))
    (push "the line breaks of the agent's answer were flattened" failures))
  (when (and out (string-match-p " | " out))
    (push "the driver mixed its own separator into the answer" failures))
  (unless (cl-find-if (lambda (l)
                        (string-match-p
                         "SUMMARY session=session-cli-check updates=" l))
                      lines)
    (push "the summary does not carry the metrics of the run" failures))
  (dolist (failure failures)
    (message "agent-task-cli: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "agent-task-cli: the CLI speaks the wire of the fake server")
    (kill-emacs 0)))

;;; check-the-agent-task-cli.el ends here
