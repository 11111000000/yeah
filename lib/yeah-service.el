;;; yeah-service.el --- a service Emacs running the Yeah harness -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The primary placement: a dedicated Emacs process runs the harness, so
;; the editing Emacs never shares a thread with a long turn.  This module
;; starts such a service, connects to it and stops it.  The service
;; serves ACP on a Unix-domain socket, or on a loopback TCP port when the
;; platform has no Unix socket; a cancel is handled while a prompt is still
;; running.
;;
;; The service runs the same Emacs as the person: the program is resolved
;; when the service starts, and the running binary is the fallback, so a
;; service starts on a machine where `emacs' is not on PATH.

;;; Code:

(require 'cl-lib)
(require 'yeah-client)
(require 'yeah-life)
(require 'yeah-proc)
(require 'yeah-child)
(require 'yeah-wire-socket)
(require 'yeah-session)
;; The value is owned by the defcustom in yeah-product.el; this bare
;; declaration only marks the variable special (see yeah-lease.el and
;; wave i316 -- a second defvar with a value shadowed the product
;; default by load order).
(defvar yeah-data-home)

(defgroup yeah-service nil
  "A service Emacs running the Yeah harness."
  :group 'yeah)

(defun yeah-service--hygiene-eval ()
  "Return the Elisp form a service child evaluates at start.
The child is a fresh Emacs: it loads the init of the person, and a
package such as openwith installs a file name handler that opens files
in external programs.  The service answers the tools of the kernel; it
strips such a handler and turns the mode off before it serves."
  "(when (fboundp 'openwith-file-handler)
    (setq file-name-handler-alist
          (cl-delete-if
           (lambda (entry)
             (eq (cdr entry) 'openwith-file-handler))
           file-name-handler-alist)))
  (when (and (fboundp 'openwith-mode)
             (boundp 'openwith-mode))
    (openwith-mode -1))")

(defcustom yeah-service-emacs
  (or (executable-find "emacs")
      (and (file-executable-p (expand-file-name "~/.nix-profile/bin/emacs"))
           (expand-file-name "~/.nix-profile/bin/emacs"))
      invocation-name)
  "The Emacs program that runs the service."
  :type 'string
  :group 'yeah-service)

(defvar yeah-service--processes (make-hash-table :test 'equal)
  "Map a service name to its process.")

(defcustom yeah-service-stop-timeout 15.0
  "Seconds a stop waits for the service Emacs to end by itself.
The stop closes the life of the owner first, and a service that watches
that life ends on its own; the stop only signals a service that ignored
the end of its life.  The grace is fifteen seconds, not two: the
`kill-emacs-hook' of the service writes the aborted turn-ends and the
service-exit records, and the live session of 2026-12-30 lost those
records to a SIGKILL that arrived before the hook finished."
  :type 'number
  :group 'yeah-service)

(defcustom yeah-service-stop-drain-timeout 30.0
  "Seconds a stop waits for a live turn to reach a terminal record.
A stop that finds a live turn in the journals of the data home waits
this long for it to settle; a turn that does not settle is named and
the stop refuses to kill it.  `yeah-service-stop-force' overrides the
refusal for the one who knows the turn is lost."
  :type 'number
  :group 'yeah-service)

(defcustom yeah-service-stop-force nil
  "When non-nil, a stop kills the service even if a live turn would die.
The default is nil: a live turn is the work of a person, and the stop
refuses to kill it.  Bind this only when the turn is known to be lost."
  :type 'boolean
  :group 'yeah-service)

(defun yeah-service--emacs-program ()
  "Return the program of the service Emacs.

The service runs the SAME Emacs as the person: the binary that is
running now, when the platform can name it.  A program name that the
PATH does not carry would make the service impossible to start on a
machine where Emacs lives in a profile, so the running binary is the
fallback, and `EMACS' comes before it."
  (let ((configured (or yeah-service-emacs "emacs")))
    (cond
     ((or (file-name-absolute-p configured)
          (file-directory-p configured))
      configured)
     ((executable-find configured) (executable-find configured))
     ((and (getenv "EMACS") (file-executable-p (getenv "EMACS")))
      (getenv "EMACS"))
     ;; The port of Android starts a child through the launcher the
     ;; package ships beside its kernel (`yeah-child-program'), not
     ;; through /proc/self/exe: the port's libemacs is not a process
     ;; the OS can exec alone, and the service child died before it
     ;; bound its socket (the phone's "no service on socket",
     ;; 2026-12-29).  On a station the child program names the running
     ;; binary, so it comes before /proc/self/exe everywhere.
     ((and (fboundp 'yeah-child-program)
           (file-executable-p (yeah-child-program)))
      (yeah-child-program))
     ((file-executable-p "/proc/self/exe") "/proc/self/exe")
     ((file-executable-p (expand-file-name "~/.nix-profile/bin/emacs"))
      (expand-file-name "~/.nix-profile/bin/emacs"))
     (t configured))))

(defun yeah-service--socket-directory ()
  "Return the user-private directory the service sockets live in.
Anyone who can connect to the socket drives the agent with the person's
permissions, so the socket never sits in a world-writable /tmp: it goes
under XDG_RUNTIME_DIR when there is one, else under a directory of this
user with mode 0700.  On the port of Android it sits under the app's
files directory (`yeah-life-directory'), never under the cache."
  (yeah-life-directory))

;;;###autoload
(defun yeah-service-socket-path (name)
  "Return the socket path of the service NAME."
  (expand-file-name (format "yeah-service-%s.sock" name)
                    (yeah-service--socket-directory)))

(defun yeah-service--socket-path (name)
  "Return the socket path of the service NAME."
  (yeah-service-socket-path name))

(defun yeah-service--reserve-loopback-port ()
  "Return an unused loopback TCP port.
The probe binds the port briefly so the service child can bind the same
port without choosing a fixed, commonly occupied number."
  (let ((probe
         (make-network-process
          :name (format "yeah-service-port-%d" (random 1000000000))
          :server t
          :family 'ipv4
          :service 0
          :noquery t)))
    (unwind-protect
        (let ((port (process-contact probe :service)))
          (unless (and (integerp port) (> port 0) (<= port 65535))
            (signal 'user-error
                    (list "yeah-service-start: could not reserve a TCP port")))
          port)
      (when (process-live-p probe)
        (delete-process probe)))))

(defun yeah-service--write-port-file (socket port)
  "Publish PORT for SOCKET in the port file next to its socket path.
The file contains the port number only; it is not a credential."
  (let ((file (yeah-client-port-file socket)))
    (with-temp-file file
      (insert (number-to-string port)))
    (set-file-modes file #o600)
    file))

(defun yeah-service--lib-directory ()
  "Return the directory holding Yeah's Elisp modules."
  (file-name-directory (or (locate-library "yeah-acp") "yeah-acp.el")))

(defun yeah-service--rules-eval (rules)
  "Return the Elisp for the installation of RULES in the service.
RULES is a list of permission rule plists, as `yeah-perm-rule-make'
builds them; the service adds each of them to its own ruleset."
  (if (null rules)
      ""
    (format "(dolist (rule '%S) (yeah-perm-rules-add rule))" rules)))

(defun yeah-service--known-names ()
  "Return the names of the services this process remembers alive."
  (let ((names nil))
    (maphash (lambda (name process)
               (when (or (process-live-p process)
                         (yeah-proc-alive-p (yeah-proc-state
                                             (process-id process))))
                 (push name names)))
             yeah-service--processes)
    (nreverse names)))

(defun yeah-service--socket-names ()
  "Return the names of the service sockets that sit on disk.
A socket whose service is gone is a leftover, and the stop of such a
name sweeps it; a socket of a living service names a service this
process may not remember, one an earlier Emacs started."
  (let ((names nil))
    (dolist (file (ignore-errors
                    (file-expand-wildcards
                     (expand-file-name "yeah-service-*.sock"
                                       (yeah-service--socket-directory)))))
      (let ((name (substring (file-name-nondirectory file)
                             (length "yeah-service-")
                             (- (length (file-name-nondirectory file))
                                (length ".sock")))))
        (push name names)))
    (nreverse names)))

(defun yeah-service--pid-of-socket (socket)
  "Return the pid of the process that serves SOCKET, or nil.
A service this process does not remember -- one an earlier Emacs or the
orchestrator started -- carries the path of its socket in its command
line, and that is how its process is found."
  (when (and socket (file-directory-p "/proc"))
    (let ((path (expand-file-name socket))
          (found nil))
      (dolist (candidate (directory-files "/proc" t "\\`[0-9]+\\'"))
        (when (null found)
          (let* ((pid (string-to-number (file-name-nondirectory candidate)))
                 (command (ignore-errors
                            (with-temp-buffer
                              (insert-file-contents-literally
                               (expand-file-name "cmdline" candidate))
                              (buffer-string)))))
            (when (and (/= pid (emacs-pid))
                       (stringp command)
                       (string-search path command))
              (setq found pid)))))
      found)))

(defun yeah-service--socket-listens-p (socket)
  "Answer t when someone listens behind the socket file SOCKET.
A connection that opens names a live listener, and it is closed at
once; a refused connection names a file of a socket nobody serves,
and a file that is gone names a socket that is not there."
  (when-let* ((connection (yeah-client--open-connection socket)))
    (delete-process connection)
    t))

(defun yeah-service--sweep-stale-socket (socket)
  "Remove the socket file SOCKET when nobody listens behind it.
A service that died hard leaves its file on disk, and a server cannot
bind a path that is still there: without the sweep the next start dies
of an address already in use, and the person removes the file by hand.
A file that is not a socket is never removed, and a socket someone
listens on is not swept: the caller connects to the service that is
already there instead of raising a second server on the same name."
  (when (and (file-exists-p socket)
             (not (file-regular-p socket))
             (not (file-directory-p socket))
             (not (yeah-service--socket-listens-p socket)))
    (ignore-errors (delete-file socket))))

;;;###autoload
(cl-defun yeah-service-start (name &optional extra-eval data-home transport clean rules)
  "Start a service Emacs named NAME and return its process.
The service serves ACP on a Unix-domain socket, or on a loopback TCP port
when `yeah-client-network-family' selects `ipv4'.  In the TCP case the port
number is published in a `.port' file next to the socket path.  EXTRA-EVAL
is evaluated in the service before the server starts (to configure the
model backend); DATA-HOME is the service's data directory; TRANSPORT is a
form evaluating to the model transport of the service (nil uses the
default).  A service with the same name is not started twice.
CLEAN (the default) starts the service with `-Q': no site file, no init.
nil starts it without `-Q', and the person's init is still not loaded:
a batch Emacs never reads it.  The model of a service therefore comes
from EXTRA-EVAL, from the init file that EXTRA-EVAL loads, or from the
environment of the owner that raised it -- never from inheritance.
RULES is a list of permission rule plists: the standing permissions the
person grants the service, which is how a headless service may edit at
all.
When the socket of NAME is already served -- by an earlier Emacs or by
the orchestrator -- nothing is started and nil is returned: the caller
connects to the service that is there.

The service watches a life socket of this process: when this process
ends, the service ends with it.  A service that outlived its owner would
hold its socket and wait for a client that never comes."
  (let ((existing (gethash name yeah-service--processes)))
    (when (and existing (process-live-p existing))
      (signal 'user-error
              (list (format "yeah-service-start: %S is already running" name)))))
  (let* ((socket (yeah-service--socket-path name))
         (family (yeah-client-effective-network-family))
         (served (and (eq family 'local)
                      (yeah-service--socket-listens-p socket))))
    ;; A service of this name may already be served by an Emacs this
    ;; process does not remember: it is the service of the name, and a
    ;; second server cannot bind its path.
    (when served
      (cl-return-from yeah-service-start nil))
    ;; A service that died hard left its file on disk: the stale file
    ;; is swept before the start, or the server below dies of an
    ;; address already in use and the name stays unreachable.
    (when (eq family 'local)
      (yeah-service--sweep-stale-socket socket)))
  (let* ((socket (yeah-service--socket-path name))
         (life-tag (format "service-%s" name))
         (life (yeah-life-socket-path (yeah-service--socket-directory) life-tag))
         (family (yeah-client-effective-network-family))
         (port (when (eq family 'ipv4)
                 (yeah-service--reserve-loopback-port)))
         (server-form
          (if (eq family 'local)
              (format "(yeah-acp-serve-socket %S %s nil 'local %S)"
                      socket
                      (or transport "yeah-acp-default-transport")
                      life)
            (format "(yeah-acp-serve-socket %d %s nil 'ipv4 %S)"
                    port
                    (or transport "yeah-acp-default-transport")
                    life)))
         (buffer (generate-new-buffer (format " *yeah service %s*" name)))
         (process nil))
    ;; The service watches a life socket of this process: when this
    ;; process ends, the service ends with it.  A service that outlived
    ;; its owner would hold its socket and wait for a client that never
    ;; comes.
    (yeah-life-socket-sweep (yeah-service--socket-directory))
    (yeah-life-socket-create life)
    (setq process
          (yeah-child-with-environment
           (lambda ()
             (make-process
              :name (format "yeah-service-%s" name)
              :buffer buffer
              :command
              (append (list (yeah-service--emacs-program))
                      (if clean (list "-Q" "--batch") (list "--batch"))
                      (list "-L" (yeah-service--lib-directory)
                            "-l" "yeah-acp"
                            "--eval"
                            (format "(progn %s %s %s %s %s)"
                                    (yeah-service--hygiene-eval)
                                    (or extra-eval "")
                                    (if data-home
                                        (format "(setq yeah-data-home %S)" data-home)
                                      "")
                                    ;; RULES may be a function: the person is asked only when a start is real -- a call that lands on a socket another process serves returned above without asking, and a question whose answer would be thrown away is a question the person pays for nothing (the entry pack of 2026-12-18)
                                    (yeah-service--rules-eval (if (functionp rules) (funcall rules) rules))
                                    server-form)))
              :connection-type 'pipe
              :noquery t))))
    (when (eq family 'ipv4)
      (condition-case error
          (yeah-service--write-port-file socket port)
        (error
         (delete-process process)
         (signal (car error) (cdr error)))))
    (puthash name process yeah-service--processes)
    process))

;;;###autoload
(defun yeah-service-connect (name &optional timeout)
  "Connect to the service NAME and return the connection process.
Waits up to TIMEOUT seconds (default 10) for the socket to appear."
  (let ((socket (yeah-service-socket-path-internal name))
        (deadline (+ (float-time) (or timeout 10)))
        (connection nil))
    (while (and (null connection) (< (float-time) deadline))
      (setq connection (yeah-client--open-connection socket))
      (unless connection
        (accept-process-output nil 0.05)))
    connection))

(defun yeah-service-socket-path-internal (name)
  "Return the socket path of the service NAME."
  (yeah-service--socket-path name))

(defun yeah-service--data-home ()
  "Return the data home whose journals the stop reads for live turns.
The service child is started with the data home in its environment; the
stopper of the same Emacs knows the variable, and a stopper that does not
uses the default of the product."
  (or (and (boundp 'yeah-data-home) yeah-data-home
           (file-name-as-directory yeah-data-home))
      (expand-file-name
       "yeah/"
       (or (getenv "XDG_DATA_HOME")
           (expand-file-name ".local/share/" (getenv "HOME"))))))

(defun yeah-service--live-turns ()
  "Return the live turns of the data home, as \"session:turn\" strings.
A live turn is the last unclosed turn of a journal that changed in the
last two minutes -- the same reading `scripts/service-stop' performs.
The stop waits for these turns to settle before it signals the service."
  (let* ((root (yeah-service--data-home))
         (files (ignore-errors
                 (file-expand-wildcards
                  (expand-file-name "projects/*/sessions/*.jsonl" root))))
         (live nil))
    (dolist (file files)
      (condition-case nil
          (let* ((mtime (file-attribute-modification-time
                         (file-attributes file)))
                 (age (- (float-time) (float-time mtime))))
            (when (and mtime (< age 120))
              (let ((turn (with-temp-buffer
                            (insert-file-contents file)
                            (yeah-session--last-unclosed-turn
                             (split-string (buffer-string) "\n" t)))))
                (when (and turn (not (string-empty-p turn)))
                  (push (format "%s:%s" (file-name-nondirectory file)
                                turn)
                        live)))))
        (error nil)))
    (nreverse live)))

(defun yeah-service--wait-for-idle (timeout)
  "Wait up to TIMEOUT seconds for the live turns of the data home to settle.
Return the live turns that remain; nil means the service is idle."
  (let ((deadline (+ (float-time) (or timeout 0))))
    (while (and (< (float-time) deadline)
                (yeah-service--live-turns))
      (accept-process-output nil 0.2))
    (yeah-service--live-turns)))

;;;###autoload
(defun yeah-service-stop (name)
  "Stop the service NAME and remove its socket, and answer t.
The life of the owner ends first, so a service that watches it ends by
itself; a service that ignored the end of its life is signalled, and a
signal that stayed unheard is escalated.  A NAME this process does not
remember is stopped through the process that serves its socket, which a
started service carries in its command line."
  (interactive
   (let ((names (delete-dups
                 (append (yeah-service--known-names)
                         (yeah-service--socket-names)))))
     (unless names
       (user-error "No Yeah service is running"))
     (list (completing-read "Stop Yeah service: " names nil t))))
  (let* ((process (gethash name yeah-service--processes))
         (socket (yeah-service--socket-path name))
         (tracked (and process (process-id process)))
         (pid (cond
               ;; A process this Emacs started is alive while Emacs
               ;; holds it, whatever the proc filesystem of the phone
               ;; lets the stopper read (Android hides /proc of other
               ;; processes from the app).
               ((and tracked (process-live-p process)) tracked)
               ((and tracked
                     (yeah-proc-alive-p (yeah-proc-state tracked)))
                tracked)
               (t (yeah-service--pid-of-socket socket)))))
    (when pid
      ;; A live turn is the work of a person: the stop waits for it to
      ;; reach a terminal record before it signals the service, and a
      ;; turn that does not settle is named instead of killed.  The
      ;; live session of 2026-12-30 lost a finished turn to a stop that
      ;; killed the service while a client was connected.
      (unless yeah-service-stop-force
        (let ((live (yeah-service--wait-for-idle
                     yeah-service-stop-drain-timeout)))
          (when live
            (signal 'user-error
                    (list (format "yeah-service-stop: a live turn would die with the service: %s; settle it first or bind yeah-service-stop-force"
                                  (mapconcat #'identity live "; ")))))))
      (yeah-life-socket-close
       (yeah-life-socket-path (yeah-service--socket-directory)
                              (format "service-%s" name)))
      (ignore-errors (signal-process pid 15))
      (let ((deadline (+ (float-time) yeah-service-stop-timeout)))
        (while (and (if (and process (process-live-p process))
                        t
                      (yeah-proc-alive-p (yeah-proc-state pid)))
                    (< (float-time) deadline))
          (accept-process-output nil 0.05))
        (when (if (and process (process-live-p process))
                  t
                (yeah-proc-alive-p (yeah-proc-state pid)))
          (ignore-errors (signal-process pid 9)))))
    (when process
      (when (process-live-p process)
        (delete-process process))
      (remhash name yeah-service--processes)))
  (let ((socket (yeah-service--socket-path name)))
    (when (file-exists-p socket)
      (ignore-errors (delete-file socket)))
    (let ((port-file (yeah-client-port-file socket)))
      (when (file-exists-p port-file)
        (ignore-errors (delete-file port-file)))))
  (yeah-life-socket-close
   (yeah-life-socket-path (yeah-service--socket-directory)
                          (format "service-%s" name)))
  t)

(provide 'yeah-service)
;;; yeah-service.el ends here
