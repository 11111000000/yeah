;;; yeah-process.el --- asynchronous shell processes and jobs -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The Bash tool starts a managed shell process and returns its job ID.  Its
;; continuation receives one bounded result when the process exits, times out,
;; or is cancelled.  Job tools expose the same output without waiting for the
;; process.  Cancellation deletes only the managed process; it does not claim
;; to terminate descendants or roll back their effects.
;;
;; The answer of the tool names the job it started.  A promise the model
;; cannot use is worse than no promise: the live run of 2026-12-01 called
;; `job-status' with the id "none" and read the answer "unknown job: none",
;; and then read the log of a gate it had started by hand thirty times.
;; Every answer of the tool carries the id of the job and the state of the
;; job, so the model holds a handle it can read.
;;
;; The call of a command waits for its job, and a job that outlives the wait
;; does not hold the run: the call is answered with the handle of the job,
;; the job lives on, and the run that started it cancels the job when the run
;; ends.
;;
;; A job that was handed over still has to tell the run how it ended: the
;; tool `job-wait' waits for the settlement of the job, and the settlement
;; itself answers the wait.  The wait is an event and not a poll -- no
;; command sleeps, no output is watched -- so a long check that is quiet on
;; its pipe can still deliver its verdict to the model that started it.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'yeah-result)
(require 'yeah-shell-guard)

(defconst yeah-process--default-timeout 120
  "Default life of a job, in seconds, when the model does not ask for one.")

(defvar yeah-process--call-wait 120
  "How many seconds the call of a command waits for its job.
A job that is still running when the wait is over is handed over with its
handle: the answer of the call names the job, and the job lives on.  The
knob is a variable and not a constant because the check of the wave plays
the shape of the handover with a wait of one second.")

(defconst yeah-process--job-timeout-limit 900
  "The longest life a job may be asked for, in seconds.
A job that outlives the call does not hold the run: the answer of the call
names the job, the run reads it with `job-status' and `job-read', and the
run cancels the job when the run ends.")

(defconst yeah-process--wait-default 300
  "Default bound of one `job-wait', in seconds, when nobody names one.
The bound of the wait is not the life of the job: a wait that ends before
the job answers with its handle, and the wait may be asked for again.")

(defconst yeah-process--output-limit 32768
  "Maximum number of characters one job read may hand to the model.
The bound belongs to the tool: the model asks for a slice of the output
of a job, and the registry says how large a slice it may get.")

(defvar yeah-process--jobs (make-hash-table :test 'equal)
  "Map job IDs to their managed process records.")

(defvar yeah-process--next-id 0
  "Last numeric suffix allocated to a process job.")

(defvar yeah-process--current-run-id nil
  "Run identifier captured when a job is started, or nil for an independent job.")

(cl-defstruct (yeah-process--job
               (:constructor yeah-process--make-job)
               (:conc-name yeah-process--job-))
  "Mutable state for one managed process.
OUTPUT is the final output after settlement.  Before then, output is read
from BUFFER.  SETTLED is the once-only guard shared by the sentinel, timer,
and cancellation path.  ANSWERED is the once-only guard of the answer of the
call: the call is answered once, by the settlement of the job or by the
handover of its handle."
  id
  run-id
  process
  stderr-process
  buffer
  ;; The run of consecutive job-read calls without a job-wait between
  ;; them: a job is waited for, not watched (the road of job-wait), and
  ;; the streak names the polling before the budget pays for it.
  read-streak
  timer
  handover-timer
  done
  ;; COMMAND is the text the journal of the job names -- the command of
  ;; the shell, or the code of a child Emacs -- and TOOL is the tool the
  ;; note of the answer names: the model reads which tool started the job.
  command
  (tool "bash")
  directory
  timeout
  idle
  idle-timer
  started
  (status "running")
  exit
  (timed-out nil)
  (duration-ms nil)
  (output "")
  (output-bytes 0)
  result
  (settled nil)
  (answered nil)
  (waiters nil))

(defun yeah-process--new-id ()
  "Allocate an ID that is not present in the job registry."
  (let (id)
    (while (or (null id) (gethash id yeah-process--jobs))
      (setq yeah-process--next-id (1+ yeah-process--next-id)
            id (format "job-%d" yeah-process--next-id)))
    id))

(defun yeah-process--list-length (args name minimum maximum)
  "Validate ARGS as a list for NAME with MINIMUM..MAXIMUM items."
  (unless (listp args)
    (signal 'user-error (list (format "yeah-process-%s: args must be a list"
                                      name))))
  (let ((count (condition-case nil (length args) (error -1))))
    (unless (and (>= count minimum) (<= count maximum))
      (signal 'user-error
              (list (format "yeah-process-%s: expected %d..%d args, got %S"
                            name minimum maximum args))))
    count))

(defun yeah-process--directory (directory)
  "Return DIRECTORY as an absolute, existing directory name."
  (let ((expanded (file-name-as-directory
                   (expand-file-name (or directory default-directory)))))
    (unless (file-directory-p expanded)
      (signal 'user-error
              (list (format "yeah-process: not a directory: %s"
                            expanded))))
    expanded))

(defconst yeah-process--output-tail 262144
  "Characters of the tail of a job's output the tools keep in a string.
The output of a command can be anything: a command that prints a
gigabyte holds the one thread the interface has the moment its whole
buffer becomes a string.  The tail is what the tools keep -- the end
of a log and the end of a diff are the parts that answer -- and the
metadata of the job names the whole size and the cut.

The buffer is the tail while the job runs and not only when it ends:
the filter that ingests the output of the two pipes trims the buffer
to this bound as it inserts, so a command that floods the pipe spends
the memory of the tail and not the memory of the flood.  The trim is
amortized -- it runs when the buffer passes twice the bound and frees
one bound of it -- so a stream of small chunks pays nothing per chunk.")

(defun yeah-process--ingest (job buffer chunk)
  "Append CHUNK to BUFFER, JOB's output buffer, and keep the tail.
The whole size of the output is counted into the job even when the
buffer is cut, so the answer of a flood names what was thrown away.
The insert is at the end of the buffer and the trim keeps the last
`yeah-process--output-tail' characters: the tools that read a live job
read the same tail they would read after the settlement."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (goto-char (point-max))
      (insert chunk)
      (when (> (buffer-size) (* 2 yeah-process--output-tail))
        (delete-region
         (point-min)
         (- (point-max) yeah-process--output-tail)))
      (setf (yeah-process--job-output-bytes job)
            (+ (yeah-process--job-output-bytes job) (length chunk)))))
  (yeah-process--arm-idle-timer job))

(defun yeah-process--output (job)
  "Return the tail of JOB's combined standard output and error.
A buffer bigger than `yeah-process--output-tail' characters is cut to
its tail: the whole buffer as one string is the freeze of the one
thread the interface has, and the end of the output is the part that
answers."
  (let ((buffer (yeah-process--job-buffer job)))
    (if (buffer-live-p buffer)
        (with-current-buffer buffer
          (let ((size (- (point-max) (point-min))))
            (if (> size yeah-process--output-tail)
                (buffer-substring-no-properties
                 (- (point-max) yeah-process--output-tail) (point-max))
              (buffer-substring-no-properties (point-min) (point-max)))))
      (yeah-process--job-output job))))

(defun yeah-process--metadata (job)
  "Return serializable status metadata for JOB."
  (list :id (yeah-process--job-id job)
        :run-id (yeah-process--job-run-id job)
        :status (yeah-process--job-status job)
        :exit (yeah-process--job-exit job)
        :duration (yeah-process--job-duration-ms job)
        :timeout (yeah-process--job-timed-out job)
        :command (yeah-process--job-command job)
        :directory (yeah-process--job-directory job)
        :tool (yeah-process--job-tool job)
        :timeout-seconds (yeah-process--job-timeout job)
        :idle-seconds (yeah-process--job-idle job)
        :output-bytes (yeah-process--job-output-bytes job)
        :output-cut (and (> (yeah-process--job-output-bytes job)
                            yeah-process--output-tail)
                         t)))

(defun yeah-process--state-text (job)
  "Return the text that describes the state of JOB for the model.
The state is a word the model can act on: a command that is still running
is read with the tools of the job, and a command that was stopped is not
read again."
  (let ((status (yeah-process--job-status job)))
    (cond
     ((equal status "exited")
      (format "exited with the code %s%s"
              (if (yeah-process--job-exit job)
                  (number-to-string (yeah-process--job-exit job))
                "none")
              (yeah-process--duration-suffix job)))
     ((equal status "signaled")
      (format "stopped by a signal%s"
              (yeah-process--duration-suffix job)))
     ((equal status "timeout")
      (format "stopped after %d seconds; the command did not finish"
              (yeah-process--job-timeout job)))
     ((equal status "idle-timeout")
      (format "stopped after %d seconds without output"
              (or (yeah-process--job-idle job) 0)))
     ((equal status "cancelled")
      "cancelled; the process was stopped")
     ((equal status "running")
      "still running")
     (t status))))

(defun yeah-process--duration-suffix (job)
  "Return the text that names how long JOB ran, or the empty text.
A duration that the job does not know says nothing: a state that was
never settled has no length to name."
  (let ((ms (yeah-process--job-duration-ms job)))
    (if (integerp ms)
        (format " in %.1f s" (/ ms 1000.0))
      "")))

(defun yeah-process--note (job &optional state)
  "Return the note that names JOB and its STATE for the model.
The note is what the model reads of the answer: the id of the job is the
only handle the model has, and a handle that is not named is a handle the
model does not use."
  (format "%s %s: %s"
          (yeah-process--job-tool job)
          (yeah-process--job-id job)
          (or state (yeah-process--state-text job))))

(defun yeah-process--answer (job output &optional state)
  "Return the result of JOB with its OUTPUT and final STATE in the note.
The note is a field of its own, so the bound of the output does not cut it
and the output of a job stays the output of the job."
  (let ((result (yeah-result-from-output output nil (yeah-process--metadata job))))
    (plist-put result :note (yeah-process--note job state))
    result))

(defun yeah-process--handover (job)
  "Answer the call of JOB with the handle of the job that is still running.
The job lives on: the run that started it reads the job with `job-status'
and `job-read', waits for its end with `job-wait', and cancels it when the
run ends.  The answer of the call is the handle and not the output of a
command that has not finished."
  (unless (yeah-process--job-settled job)
    (unless (yeah-process--job-answered job)
      (setf (yeah-process--job-answered job) t)
      (funcall (yeah-process--job-done job)
               (yeah-process--answer job (yeah-process--output job)
                                     "still running; read it with job-status and job-read, and wait for its end with job-wait")))))

(defun yeah-process--settle (job status exit timed-out &optional kill)
  "Settle JOB with STATUS, EXIT, and TIMED-OUT unless it already settled.
When KILL is non-nil, delete the managed process after winning settlement.
The stored continuation is called only by the winning path, and only when
the call has not been answered yet: a call that was answered with the
handle of the job keeps that answer.  Return the job's result."
  (if (yeah-process--job-settled job)
      (yeah-process--job-result job)
    (let ((output (yeah-process--output job))
          (process (yeah-process--job-process job))
          (stderr-process (yeah-process--job-stderr-process job))
          (timer (yeah-process--job-timer job))
          (handover-timer (yeah-process--job-handover-timer job))
          (idle-timer (yeah-process--job-idle-timer job))
          (buffer (yeah-process--job-buffer job)))
      (setf (yeah-process--job-settled job) t
            (yeah-process--job-status job) status
            (yeah-process--job-exit job) exit
            (yeah-process--job-timed-out job) timed-out
            (yeah-process--job-duration-ms job)
            (when (yeah-process--job-started job)
              (round (* 1000 (- (float-time)
                                (yeah-process--job-started job)))))
            (yeah-process--job-output job) output)
      (when timer
        (cancel-timer timer)
        (setf (yeah-process--job-timer job) nil))
      (when handover-timer
        (cancel-timer handover-timer)
        (setf (yeah-process--job-handover-timer job) nil))
      (when idle-timer
        (cancel-timer idle-timer)
        (setf (yeah-process--job-idle-timer job) nil))
      (when kill
        (when (processp process)
          (set-process-sentinel process nil)
          (when (process-live-p process)
            (delete-process process)))
        (when (processp stderr-process)
          (set-process-sentinel stderr-process nil)
          (when (process-live-p stderr-process)
            (delete-process stderr-process))))
      (when (buffer-live-p buffer)
        (kill-buffer buffer))
      (setf (yeah-process--job-result job)
            (yeah-process--answer job output))
      (unless (yeah-process--job-answered job)
        (setf (yeah-process--job-answered job) t)
        (funcall (yeah-process--job-done job) (yeah-process--job-result job)))
      ;; The waits are told by the settlement itself: a wait that is still
      ;; standing when the job ends answers with the result of the job, so
      ;; the verdict of a handed-over job reaches the model that asked for
      ;; it.  Each waiter is removed before it answers, and a waiter whose
      ;; own bound expired first is no longer here.
      (let ((waiters (yeah-process--job-waiters job)))
        (setf (yeah-process--job-waiters job) nil)
        (dolist (waiter waiters)
          (let ((timer (cdr waiter)))
            (when timer
              (cancel-timer timer)))
          (funcall (car waiter) (yeah-process--job-result job))))
      (yeah-process--job-result job))))

(defun yeah-process--arm-idle-timer (job)
  "Restart JOB's idle timer after process activity, when configured."
  (when-let* ((seconds (yeah-process--job-idle job)))
    (when-let* ((timer (yeah-process--job-idle-timer job)))
      (cancel-timer timer))
    (setf (yeah-process--job-idle-timer job)
          (run-at-time seconds nil
                       (lambda ()
                         (yeah-process--settle job "idle-timeout" nil t t))))))

(defun yeah-process--sentinel (job process)
  "Settle JOB after PROCESS reaches a terminal state."
  (when (memq (process-status process) '(exit signal closed failed))
    (yeah-process--settle
     job
     (if (eq (process-status process) 'exit) "exited" "signaled")
     (process-exit-status process)
     nil)))

(defvar yeah-process--kept-settled 32
  "How many settled jobs stay in the registry, the newest ones.
A job that settled kept its tail and its record for the life of the
Emacs, and the registry only grew: every command of the shell left up
to the tail of its output behind, and the Emacs of a phone lives for
days.  The oldest settled jobs leave when the bound is passed; a job
that still runs never leaves, and a job that left is refused by name
when it is read -- its output is in the journal of its run.  The
variable is a variable and not a constant because the check of the
bound plays it with a small number.")

(defun yeah-process--forget-old-jobs ()
  "Forget the settled jobs past the bound, the oldest first.
The room is made for the job about to be added: after it settles, the
registry holds at most `yeah-process--kept-settled' settled jobs."
  (let ((settled
         (sort (seq-filter #'yeah-process--job-settled
                           (hash-table-values yeah-process--jobs))
               (lambda (a b)
                 (< (yeah-process--job-started a)
                    (yeah-process--job-started b))))))
    (while (> (length settled) (1- yeah-process--kept-settled))
      (remhash (yeah-process--job-id (pop settled)) yeah-process--jobs))))

(cl-defun yeah-process--run (done argv &key tool command directory timeout idle)
  "Start the job for ARGV, and eventually call DONE exactly once.
This is the one start of a managed process: the Bash tool starts `sh
-c' through it, and the evaluation in a child Emacs starts the child
-- a second copy of the timers, the tail and the sentinel would be a
second behaviour of the job.  COMMAND is the text the journal of the
job names, TOOL the tool the note of the answer names (`bash' when
nobody says), DIRECTORY the working directory of the process, TIMEOUT
the seconds the job may live and IDLE the seconds it may stay quiet.

The output is the tail of the two pipes (`yeah-process--output-tail'),
cut while it streams: a flood spends the memory of the tail and not the
memory of the flood.  The job settles once -- by its sentinel, by the
timer of its life, by the timer of its silence or by a cancellation --
and the road that wins is the one that calls DONE.  The call of the
job waits for it for `yeah-process--call-wait' seconds and no longer:
a job that outlives the wait is handed over with its handle, and the
run that started it cancels it when the run ends.  Return the job ID
at once."
  (unless (functionp done)
    (signal 'user-error (list "yeah-process--run: done must be a function")))
  (unless (and (listp argv) argv (cl-every #'stringp argv))
    (signal 'user-error
            (list "yeah-process--run: argv must be a non-empty list of strings")))
  (unless (and (integerp timeout) (> timeout 0))
    (signal 'user-error
            (list "yeah-process--run: timeout must be a positive integer")))
  ;; The life of a job is the time the model asks for, and it has a
  ;; ceiling: a job that outlives the run is cancelled by the run, and
  ;; a job that may live forever is a job nobody can bound.
  (when (> timeout yeah-process--job-timeout-limit)
    (signal 'user-error
            (list (format "yeah-process--run: the timeout must not be longer than %d seconds"
                          yeah-process--job-timeout-limit))))
  (unless (stringp directory)
    (signal 'user-error
            (list "yeah-process--run: directory must be a string")))
  (unless (or (null idle) (and (integerp idle) (> idle 0)))
    (signal 'user-error
            (list "yeah-process--run: idle must be a positive integer")))
  (let* ((id (yeah-process--new-id))
         (buffer (generate-new-buffer (format " *yeah-process-%s*" id)))
         (job (yeah-process--make-job
               :id id
               :run-id yeah-process--current-run-id
               :buffer buffer
               :done done
               :command command
               :tool (or tool "bash")
               :directory directory
               :timeout timeout
               :idle idle
               :started (float-time))))
    (condition-case err
        (progn
          (let* ((default-directory directory)
                 (stderr-process
                  (make-pipe-process
                   :name (format "yeah-stderr-%s" id)
                   :buffer buffer
                   :coding '(utf-8 . utf-8)
                   :noquery t
                   :filter (lambda (_process chunk)
                             (yeah-process--ingest job buffer chunk))
                   :sentinel (lambda (_process _event) nil))))
            (setf (yeah-process--job-stderr-process job) stderr-process)
            (setf (yeah-process--job-process job)
                  (make-process
                   :name (format "yeah-process-%s" id)
                   :buffer buffer
                   :command argv
                   :coding '(utf-8 . utf-8)
                   :connection-type 'pipe
                   :noquery t
                   :stderr stderr-process
                   :filter (lambda (_process chunk)
                             (yeah-process--ingest job buffer chunk))
                   :sentinel (lambda (process _event)
                               (yeah-process--sentinel job process)))))
          (yeah-process--forget-old-jobs)
          (puthash id job yeah-process--jobs)
          (setf (yeah-process--job-timer job)
                (run-at-time
                 timeout nil
                 (lambda ()
                   (yeah-process--settle job "timeout" nil t t))))
          (when (> timeout yeah-process--call-wait)
            (setf (yeah-process--job-handover-timer job)
                  (run-at-time yeah-process--call-wait nil
                               (lambda ()
                                 (yeah-process--handover job)))))
          (yeah-process--arm-idle-timer job)
          id)
        (error
         (let ((process (yeah-process--job-process job))
               (stderr-process (yeah-process--job-stderr-process job)))
           (when (processp process)
             (set-process-sentinel process nil)
             (when (process-live-p process)
               (delete-process process)))
           (when (processp stderr-process)
             (set-process-sentinel stderr-process nil)
             (when (process-live-p stderr-process)
               (delete-process stderr-process))))
         (when (buffer-live-p buffer)
           (kill-buffer buffer))
         (remhash id yeah-process--jobs)
         (signal (car err) (cdr err))))))

(defvar yeah-process-pipefail-supported 'unknown
  "Whether the shell of the bash tool supports `set -o pipefail'.
The value is the symbol `unknown' until the first bash command probes
the shell, t after the probe found the support and nil after it did
not.  A binding of the variable answers from the binding and never
probes: the tests play both roads by binding t and nil.  A variable
and not a constant because the answer is a property of the host shell,
and a host whose shell has no pipefail keeps today's road -- the
command runs as it ran before, and no error is raised.")

(defun yeah-process--pipefail-probe ()
  "Return t when the shell of the bash tool knows `set -o pipefail'.
The probe asks the same shell the bash tool asks -- `sh', resolved the
same way `make-process' resolves it -- to set the option and run a
command that always succeeds, so only the support of the option decides
the exit: a shell that does not know it refuses the `set' and answers
with a failure.  A host without a shell at all answers no, and the
bash tool keeps today's road."
  (condition-case nil
      (equal 0 (call-process "sh" nil nil nil "-c" "set -o pipefail; :"))
    (error nil)))

(defun yeah-process--pipefail-supported-p ()
  "Answer whether the shell of the bash tool supports pipefail.
The probe runs once and its answer is cached in
`yeah-process-pipefail-supported': one question to the host, not one to
every command.  A binding of that variable answers from the binding and
never probes."
  (if (eq yeah-process-pipefail-supported 'unknown)
      (setq yeah-process-pipefail-supported (yeah-process--pipefail-probe))
    yeah-process-pipefail-supported))

(defun yeah-process--pipefail-command (command)
  "Return COMMAND with the pipefail option set in front, when supported.
With `set -o pipefail' the exit code of a pipeline is the exit code of
its failing stage, so the code after the pipeline is the code of the
command that failed and not the code of the `tail' that happened to
print its end.  Without the support of the shell the command is
returned as it is.  A command without a pipeline runs the same either
way: the option only speaks about pipelines."
  (if (yeah-process--pipefail-supported-p)
      (concat "set -o pipefail; " command)
    command))

(defun yeah-process-bash (args done)
  "Run a Bash ARGS specification and eventually call DONE exactly once.
ARGS contains COMMAND, optional TIMEOUT seconds, optional DIRECTORY and
optional IDLE seconds without output.  Return the job ID immediately."
  (yeah-process--list-length args "bash" 1 4)
  (let ((command (nth 0 args))
        (timeout (or (nth 1 args) yeah-process--default-timeout))
        (directory (nth 2 args))
        (idle (nth 3 args)))
    (unless (stringp command)
      (signal 'user-error (list "yeah-process-bash: command must be a string")))
    ;; The guard of the shell decides before the process starts: a command
    ;; that destroys in place is refused by name, and the reason of the
    ;; refusal is the message of the failure.
    (yeah-shell-guard-check command)
    (yeah-process--run
     done
     (list "sh" "-c"
           ;; The pipefail prefix is set before the wrap of the guard:
           ;; the exit code of a pipeline is the failing stage's code.
           (yeah-shell-guard--wrap (yeah-process--pipefail-command command)))
     :command command
     :directory (yeah-process--directory directory)
     :timeout timeout
     :idle idle)))

(defun yeah-process--lookup (id operation)
  "Return job ID's record, or signal a user error for OPERATION."
  (unless (stringp id)
    (signal 'user-error
            (list (format "yeah-process-%s: id must be a string" operation))))
  (or (gethash id yeah-process--jobs)
      ;; The answers of the tools name ids like job-15, and a reader
      ;; that calls with the bare number is not wrong about the job:
      ;; accept it before the job is declared gone (the run of
      ;; 2026-12-26 14:44 read «15» four times and four times read
      ;; «the job is gone» about a job that was there).
      (and (string-match-p "\\`[0-9]+\\'" id)
           (gethash (concat "job-" id) yeah-process--jobs))
      (signal 'user-error
              (list (format "yeah-process-%s: the job %s is gone -- a job id is only good in the run that started it, and the oldest settled jobs are forgotten (%d stay); the output of a job is in the journal of its run, and the ids of the jobs of this run are in the answers of the tools that started them"
                          operation id yeah-process--kept-settled)))))

(defun yeah-process-job-status (id)
  "Return ID's status, exit metadata, and a bounded output excerpt."
  (let ((job (yeah-process--lookup id "job-status")))
    (yeah-process--answer job (yeah-process--output job))))

(defcustom yeah-process-job-read-streak-limit 4
  "How many job-read calls of one job may pass without a job-wait.
A job is waited for, not watched: the reads of a still-running job in a
row are polls, and the polls of the morning (session-3-b37be2 read one
job forty-three times in a row) paid roundtrips for an answer the wait
delivers.  The read after the limit is refused with the road named."
  :type 'natnum
  :group 'yeah)

(defun yeah-process-job-read (id &optional offset limit)
  "Return ID's output beginning at zero-based character OFFSET.
Read at most LIMIT characters, defaulting to `yeah-result-output-limit'.
`:next-offset' identifies the next unread character.  `:complete' is true
only when the job has settled and this read reaches the end of its output."
  (let* ((job (yeah-process--lookup id "job-read"))
         (offset (or offset 0))
         (limit (or limit yeah-result-output-limit)))
    (unless (and (integerp offset) (>= offset 0))
      (signal 'user-error
              (list "yeah-process-job-read: offset must be a nonnegative integer")))
    (unless (and (integerp limit) (> limit 0))
      (signal 'user-error
              (list "yeah-process-job-read: limit must be a positive integer")))
    (unless (yeah-process--job-settled job)
      (let ((streak (or (yeah-process--job-read-streak job) 0)))
        (when (>= streak yeah-process-job-read-streak-limit)
          (signal 'user-error
                  (list (format "yeah-process-job-read: this job was read %d times without a wait -- a job is waited for, not watched: wait for its verdict with job-wait (the reads of a running job are polls, and the polls pay the run's budget)"
                                streak))))
        (setf (yeah-process--job-read-streak job) (1+ streak))))
    (let* ((output (yeah-process--output job))
           (length (length output))
           (start (min offset length))
           (end (min length (+ start limit)))
           (complete (and (yeah-process--job-settled job)
                          (= end length)))
           (result
            (yeah-result-ok
             (substring output start end)
             (append
              (yeah-process--metadata job)
              (list :offset start
                    :limit limit
                    :next-offset end
                    :complete complete
                    :output-length length)))))
      (plist-put
       result :note
       (format "bash %s: characters %d-%d of %d%s; %s; %s"
               id start end length
               (if (plist-get (yeah-process--metadata job) :output-cut)
                   (format " (the tail of %d characters)"
                           (yeah-process--job-output-bytes job))
                 "")
               (if complete
                   "the output is complete"
                 "read the rest with job-read")
               (yeah-process--state-text job)))
      result)))

(defun yeah-process--wait-expire (job waiter)
  "Answer WAITER of JOB with the handle of the still-running job.
The wait is over, and the job is not: the waiter is removed from the job
before it answers, so a settlement that follows does not answer it twice."
  (setf (yeah-process--job-waiters job)
        (remove waiter (yeah-process--job-waiters job)))
  (let ((timer (cdr waiter)))
    (when timer
      (cancel-timer timer)))
  (funcall (car waiter)
           (yeah-process--answer job (yeah-process--output job)
                                 "still running; call job-wait again")))

(defun yeah-process-job-wait (args done)
  "Wait for a Bash ARGS job and eventually call DONE exactly once.
ARGS contains the job ID and an optional TIMEOUT in seconds.  A job that
has settled answers immediately with its result -- its state, its exit
code and its output.  A job that is still running answers when it settles,
or with its handle when the wait is over; the wait may then be asked for
again.  The wait is told by the job and not by a poll: no command sleeps
and no output is watched."
  (yeah-process--list-length args "job-wait" 1 2)
  (let ((id (nth 0 args))
        (timeout (or (nth 1 args) yeah-process--wait-default)))
    (unless (stringp id)
      (signal 'user-error (list "yeah-process-job-wait: id must be a string")))
    (unless (functionp done)
      (signal 'user-error (list "yeah-process-job-wait: done must be a function")))
    (unless (and (integerp timeout) (> timeout 0))
      (signal 'user-error
              (list "yeah-process-job-wait: timeout must be a positive integer")))
    (when (> timeout yeah-process--job-timeout-limit)
      (signal 'user-error
              (list (format "yeah-process-job-wait: the timeout must not be longer than %d seconds"
                            yeah-process--job-timeout-limit))))
    (let ((job (yeah-process--lookup id "job-wait")))
      ;; The wait is the road the reads named: the streak of polls
      ;; starts over, and the reads after the wait are new questions.
      (setf (yeah-process--job-read-streak job) 0)
      (if (yeah-process--job-settled job)
          (funcall done (yeah-process--job-result job))
        (let* ((waiter (cons done nil))
               (timer (run-at-time timeout nil
                                   (lambda ()
                                     (yeah-process--wait-expire job waiter)))))
          (setcdr waiter timer)
          (push waiter (yeah-process--job-waiters job)))))))

(defun yeah-process-job-cancel (id)
  "Cancel ID's live managed process and settle it as cancelled.
Only the process created by Yeah is deleted.  No descendant termination or
rollback is implied.  Cancelling an already settled job returns its result
without changing its status."
  (let ((job (yeah-process--lookup id "job-cancel")))
    (if (yeah-process--job-settled job)
        (yeah-process--job-result job)
      (yeah-process--settle job "cancelled" nil nil t))))

(defun yeah-process-cancel-run (run-id)
  "Cancel all live jobs associated with RUN-ID and return their count."
  (let ((count 0))
    (maphash
     (lambda (_id job)
       (when (and (equal run-id (yeah-process--job-run-id job))
                  (not (yeah-process--job-settled job)))
         (setq count (1+ count))
         (yeah-process--settle job "cancelled" nil nil t)))
     yeah-process--jobs)
    count))

(defun yeah-process-tools ()
  "Return Bash and job tool specifications for Yeah's tool registry."
  (list
   (list :name "bash"
         :description (format
                       "Run a command asynchronously with sh -c and bounded output. Do not read files through bash one-liners (`sed', `awk', `head', `tail', `cat', `python -c'): the `read' tool is one call and its result reaches you the same way. The command may run for at most %d seconds; the call waits for the job for at most %d seconds, and a command that is still running then answers with the id of its job. Every answer names the job and its state: read the job with `job-status' and `job-read', and wait for its end with `job-wait', instead of waiting for it with `sleep'. The tools keep the tail of the output of a command, and the job names the whole size of it. A command that stays quiet may still be working — a check that compiles prints nothing for minutes — so give a long check no idle bound: the idle bound stops a quiet command."
                       yeah-process--job-timeout-limit yeah-process--call-wait)
         :input (list (list :name "command" :type 'string)
                      (list :name "timeout" :type 'integer :duration t :optional t)
                      (list :name "directory" :type 'string :optional t)
                      (list :name "idle" :type 'integer :duration t :optional t))
         :kind "execute"
         :risk "execute"
         :resource "shell"
         :timeout yeah-process--job-timeout-limit
         :async t
         :handler #'yeah-process-bash)
   (list :name "job-status"
         :description "Return a job's status and a bounded output excerpt."
         :input (list (list :name "id" :type 'string))
         :kind "execute"
         :risk "read"
         :handler #'yeah-process-job-status)
   (list :name "job-read"
         :description "Read a character slice of a job's combined output."
         :input (list (list :name "id" :type 'string)
                      (list :name "offset" :type 'integer :optional t)
                      (list :name "limit" :type 'integer :optional t))
         :kind "execute"
         :risk "read"
        :output-limit yeah-process--output-limit
         :handler #'yeah-process-job-read)
   (list :name "job-wait"
         :description "Wait for a job to settle, up to TIMEOUT seconds, and return its final state, exit code and a bounded output excerpt. The wait is told by the job when it ends, not by a poll: no command sleeps and no output is watched. A job that is still running when the wait is over answers with the handle of the job; call job-wait again. This is how a long check that is quiet on its pipe delivers its verdict to the session that started it."
         :input (list (list :name "id" :type 'string)
                      (list :name "timeout" :type 'integer :duration t :optional t))
         :kind "execute"
         :risk "read"
         :async t
         :handler #'yeah-process-job-wait)
   (list :name "job-cancel"
         :description "Delete a job's managed process; descendants are not guaranteed to stop."
         :input (list (list :name "id" :type 'string))
         :kind "execute"
         :risk "destroy"
         :resource "process"
         :handler #'yeah-process-job-cancel)))

(provide 'yeah-process)
;;; yeah-process.el ends here
