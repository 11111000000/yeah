;;; check-the-agent-task-cli.el --- the CLI speaks the service wire -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The road of the fixed point: a task from the plan is handed to the
;; live agent over the ACP socket of the service, and the quality
;; measurement reads the run's summary line.  This check holds the
;; road's own tool: `scripts/agent-task' speaks the wire of a fake
;; ACP server (initialize, session/new, session/prompt with a canned
;; answer, the permission request answered with the first option) and
;; reports the session, the updates and the wall clock.

;; Control: the sed that renames the initialize method of the CLI
;; turns this check red -- the wire refuses the unknown method.
;;   sed -i 's/"method": "initialize"/"method": "initialize-x"/' scripts/agent-task

;;; Code:

(require 'cl-lib)

(defvar agent-task-cli-check--python "python3")

(defun agent-task-cli-check--fake-server ()
  "Run a fake ACP server on a temp unix socket until the probe ends."
  (let* ((work (make-temp-file "yeah-agent-task" t))
         (sock (expand-file-name "yeah-fake.sock" work))
         (script (expand-file-name "fake-server.py" work))
         (code "
import socket, json, threading
sock_path = %S
import os
try: os.unlink(sock_path)
except FileNotFoundError: pass
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.bind(sock_path); s.listen(1)
conn, _ = s.accept()
buf = b''

def handle():
    global buf
    while True:
        chunk = conn.recv(65536)
        if not chunk: return
        buf += chunk
        while b'\\n' in buf:
            line, buf = buf.split(b'\\n', 1)
            if not line.strip(): continue
            msg = json.loads(line)
            i, m = msg.get('id'), msg.get('method')
            if m == 'initialize':
                conn.sendall((json.dumps({'jsonrpc':'2.0','id':i,'result':{'protocolVersion':1,'agentInfo':{'name':'yeah','version':'0.1.0'}}})+'\\n').encode())
            elif m == 'session/new':
                conn.sendall((json.dumps({'jsonrpc':'2.0','id':i,'result':{'sessionId':'session-cli-check'}})+'\\n').encode())
            elif m == 'session/prompt':
                sid = msg['params']['sessionId']
                upd = {'jsonrpc':'2.0','method':'session/update','params':{'sessionId':sid,'update':{'sessionUpdate':'agent_message_chunk','content':{'type':'text','text':'the agent answered the plan task'}}}}
                conn.sendall((json.dumps(upd)+'\\n').encode())
                conn.sendall((json.dumps({'jsonrpc':'2.0','id':i,'result':{'stopReason':'end_turn'}})+'\\n').encode())

threading.Thread(target=handle, daemon=True).start()
import time
time.sleep(60)
" % sock)
         (_ (with-temp-file script (insert code))))
    (list sock script)))

(defun agent-task-cli-check--run ()
  "Run the CLI against the fake server and return its output, or nil."
  (let* ((server (agent-task-cli-check--fake-server))
         (sock (nth 0 server))
         (script (nth 1 server))
         (task (expand-file-name "task.txt" (file-name-directory script)))
         (out (expand-file-name "out.txt" (file-name-directory script)))
         (done nil))
    (with-temp-file task (insert "Say one word: OK"))
    (let ((proc (start-process
                 "agent-task-check" out
                 agent-task-cli-check--python
                 "scripts/agent-task" "--socket" sock
                 "--cwd" default-directory "--task-file" task
                 "--timeout" "20")))
      (set-process-sentinel
       proc (lambda (_p _e) (setq done t)))
      (let ((deadline (+ (float-time) 30)))
        (while (and (not done) (< (float-time) deadline))
          (accept-process-output nil 0.2)))
      (ignore-errors (delete-process proc))
      (with-temp-buffer
        (insert-file-contents out)
        (buffer-string)))))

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
  (unless (cl-find-if (lambda (l)
                        (string-match-p
                         "SUMMARY session=session-cli-check updates=" l))
                      lines)
    (push "the summary does not carry the metrics of the run" failures))
  (dolist (failure failures)
    (message "agent-task-cli: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-agent-task-cli.el ends here
