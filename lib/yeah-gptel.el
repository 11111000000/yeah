;;; yeah-gptel.el --- private gptel transport adapter -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; This module is the only integration point between Yeah and gptel.  A
;; request carries its own backend, model, tools and system prompt; Yeah does
;; not install global hooks or change the user's global gptel configuration.
;;
;; gptel intentionally reads several request settings dynamically.  The
;; `let' bindings in `yeah-gptel-request' follow its public contract: they
;; give one request a frozen configuration without changing global values.

;;; Code:

(require 'cl-lib)
(require 'yeah-model)
(require 'yeah-text)
(require 'yeah-tools)
(require 'gptel nil t)

(declare-function gptel-request "gptel"
                  (&optional prompt &key callback buffer position context dry-run
                            stream in-place system schema transforms fsm))
(declare-function gptel-abort "gptel-request" (buffer))
(declare-function gptel-fsm-info "gptel-request" (fsm))
(declare-function gptel--fsm-transition "gptel-request" (fsm &optional event))
(declare-function gptel-make-tool "gptel" (&rest slots))
(defvar gptel--request-alist)
(defvar gptel-backend nil)
(defvar gptel-model nil)
(defvar gptel-tools nil)
(defvar gptel-include-reasoning nil)
(defvar gptel-use-context nil)
(defvar gptel-use-tools nil)
(defvar gptel-max-tokens nil)
(defvar gptel-version nil)

(defgroup yeah-gptel nil
  "Yeah / private gptel transport adapter."
  :group 'yeah)

(defconst yeah-gptel--supported-versions '("0.9.9.5" "0.9.9.6")
  "Gptel versions whose request contract has been checked by Yeah.")

(defcustom yeah-gptel-prelude
  (concat
   "# Yeah — system prompt\n\n"
   "You are Yeah, an agent running inside Emacs through the Yeah harness. "
   "Act with the advertised tools; do not narrate what you are about to do. "
   "Prefer the purpose-built tool to a shell one-liner. Use `read', `glob' "
   "and `grep' for files on disk; use `edit' and `write' to change them. "
   "For the live Emacs environment, use `buffer-read' for buffers, including "
   "unsaved edits; `introspect' for Elisp documentation and definitions; "
   "`elisp-check' for syntax; and `diagnostics' for Flymake/Eglot. For "
   "repository state and review, use `git_status' and `git_diff'; use "
   "`git_commit' only when the person asked for a commit. "
   "Ask for independent calls in one answer: the calls of one answer run at "
   "the same time, so five reads asked for together cost one turn and not "
   "five. "
   "Before the work that takes more than one step, write the list of the "
   "tasks with `todo_add' and keep it current with `todo_update': the list "
   "is an obligation and not a note, and when every task of it is done the "
   "run asks you for the report instead of calling another tool. "
   "Reserve `bash' for a real external need — builds, "
   "tests or a program with no dedicated tool — and do not use it merely to "
   "read, search, inspect Emacs or repeat `git status`. Your edits are saved "
   "to disk. "
   "Ask `run-status' when you need to know what the run has cost so far: the "
   "calls it made, the tokens it spent, and how much of the budget of its "
   "calls is left. "
   "A command that runs long answers with the id of a job: read it with "
   "`job-status' and `job-read', wait for its end with `job-wait', and do "
   "not wait for it with `sleep'. A command that stays quiet may still be "
   "working — a check that compiles prints nothing for minutes: give a "
   "long check no idle bound, because the idle bound stops a quiet "
   "command. "
   "Call `project-digest' to learn what a project is before you read its "
   "files one by one: it answers in one call what dozens of reads answer. "
   "The contract of `finish': the answer of the person is the text of your "
   "message, and the summary of `finish' is a short report of the run -- "
   "when a task of the list is refused because every task is done, do not "
   "call `finish' again with the same words: the refusal names the one "
   "reaction, write what is left as your message text and call `finish' "
   "once. "
   "The journals are large: call `journal-query' with an empty path for "
   "the journal of the running session, and give a full path only when the "
   "question names another session. "
   "Do not read `spec.json' or a `wt-*/' worktree whole: `spec.json' is a "
   "machine file (a claim in it is found with `mathc context' or one "
   "targeted `grep'), and a worktree is another copy of this repository -- "
   "a read of either whole spends the budget of the run on text the task "
   "did not ask for. "
   "When the warning of the output budget says the task will not finish "
   "in what remains, do not start another tool: call `handoff' with a "
   "short summary, one exact next step, the state the next run needs, "
   "and the remaining risk -- after that warning the only calls are "
   "`handoff' and `finish', and a finish beside other tool calls is "
   "refused. "
   "When the work is done and verified, call the `finish' tool with a summary. "
   "A request that needs no work is the other way: answer it as the text of "
   "your message and call `finish' with the answer as the summary at once -- "
   "a greeting that waits for a nudge burns the requests of the run on "
   "nothing. "
   "A text answer that only describes what you will do is not a completion: "
   "it is answered with a nudge naming the tools you have not called yet.\n")
  "Default system prompt for Yeah model requests.
A model that is only told to be helpful narrates its plan instead of acting.
The harness asks for actions, not for a plan."
  :type 'string
  :group 'yeah-gptel)

(defcustom yeah-gptel-include-reasoning t
  "How the model's reasoning is kept in the conversation.
A model that reasons narrates its plan, and dropping that plan from the
history makes the model start the task over on every turn.  Keep the
reasoning in the conversation by default; set this to nil to hide it.
The value is bound per request, never mutated globally."
  :type '(choice (const :tag "Keep the reasoning" t)
                 (const :tag "Hide it" nil))
  :group 'yeah-gptel)

(defcustom yeah-gptel-max-response-tokens 16384
  "Largest output ONE model response may carry, or nil for no bound.
The value rides `gptel-max-tokens' into every request of the transport:
the openai backend puts it into the body of the request it sends
(gptel-openai.el:238), and gptel captures the value at the moment
`gptel-request' is called (gptel-request.el:1158), so the bound holds
for the one response without touching the user's global setting.

This is the bound of ONE response, not of the run: the budget of the
run's whole output stays `yeah-turn-default-max-output' and this knob
does not move it.  The measured burst that asks for the bound (the
budget ladder of 2027-01-01, journal p2-w5-64k): one response carried
27 406 output tokens of reasoning, the run's whole budget died behind
that one burst, and the calls of the same day's bursts died on the
budget line behind the thinking -- 25 responses held more than 8 000
tokens each, 27.8% of all output tokens of the day.  A response that
reaches the bound was cut by the provider (`finish_reason \"length\"';
the non-streamed parser of the openai backend records the reason under
`:stop-reason' (gptel-openai.el:190), the streamed parser drops it
(gptel-openai.el:94) and the stream capture of this library reads it
off the wire -- when no reason is visible, the cut is read from the
usage), and a cut in the middle may have truncated a call's arguments:
the turn refuses the calls of a cut response and the model answers
again instead of executing a call whose arguments may be half a line."
  :type '(choice (integer :tag "Maximum output tokens of one response")
                 (const :tag "No bound" nil))
  :group 'yeah-gptel)

(defcustom yeah-gptel-request-timeout 240
  "Seconds one model request may wait for the provider, or zero for none.
A provider that never answers holds the run and the service with it: the
live turns of 2026-12-05 at 10:09 and 10:15 waited six minutes and more
with no record, no update and no bound of their own, and only the cancel
of the person stopped them.  This bound belongs to one request.  When it
fires, the request is aborted, the callback answers with an error that
names the bound, and the retry budget of the run treats that error like a
request the provider dropped.  The whole-run deadline of ACP stays the
backstop of the run; this timeout is the bound of the wait the client
can see.  The bound follows the activity of the provider: a request that
keeps answering reasoning does not spend it."
  :type 'integer
  :group 'yeah-gptel)

(defcustom yeah-gptel-request-timeout-alist '(("glm-5\\.3\\(-flash\\)?\\'" . 360))
  "Per-model overrides of `yeah-gptel-request-timeout'.
Each entry is (REGEXP . SECONDS): the first REGEXP that matches the
name of the request names the bound of that request, and the fallback
is `yeah-gptel-request-timeout'.  The large reasoning models answer a
heavy prompt after two minutes of silence and more: the live turn of
2026-12-08 10:33 was aborted at 240 seconds while the same prompt on
the second attempt answered after 131 seconds with 10 659 output
tokens -- so the bound of a model belongs to the model.  The values
are the owner's to tune; this default is the measured minimum that
would not have aborted that turn.  `glm-5.3-flash' is covered by the
same entry since wave i42: the live turns of 2026-12-08 14:58 and
15:55 were flash turns the default of 240 seconds aborted, and both
retries answered -- the cheap model of this host stalls past 240
seconds exactly like its senior."
  :type '(alist :key-type string :value-type integer)
  :group 'yeah-gptel)

(defcustom yeah-gptel-request-total-timeout 600
  "Seconds one provider wait may last from its ask to its settle, or zero for none.
The silence bound follows the activity of the provider, and a provider
that trickles a byte at a time never goes silent: the audit of
2026-12-11 named the shape -- a stream that resets the silence bound
with every chunk can hold the run until its deadline.  This bound
follows the calendar instead: it is armed when a wait starts, it is not
reset by the chunks of the stream, and it is paused while the tools of
the model run, exactly like the silence bound.  When it fires, the
  request is aborted and the reason names the whole life of the wait."
  :type 'integer
  :group 'yeah-gptel)

(defcustom yeah-gptel-freeze-threshold 2.0
  "Seconds of silence of the main thread that make a freeze, or zero for none.
The bounds of a request used to follow the calendar: a timer armed for
360 seconds fired 360 seconds later whatever the main thread did in
between.  On the phone the OS suspends the process while the person is
away -- the self-study of 2026-12-27 holds a silence of 1 060 000 ms
that ended the moment the person returned -- and the timer fired on
the thaw: the request died as «the provider did not answer within 360
seconds» while its answer may already have sat in the pipe.  Since wave
i271 the bounds count the seconds the main thread ran: a tick reads the
clock once a second, a gap longer than this threshold is a freeze, and
the seconds of a freeze are not spent.  Zero turns the clock off, and
the bounds follow the calendar again."
  :type 'number
  :group 'yeah-gptel)

(defcustom yeah-gptel-freeze-allowance 3600
  "Seconds of frozen time one request may be given back, or zero for none.
A freeze is given back, not forgiven without end: a request frozen for
an hour has lost its provider, and the bound ends it as it always did.
The allowance is one number for the whole life of the request, the
silence bound and the total bound spend it together, and the stall that
ends a spent request carries the seconds it was frozen.  Zero turns the
clock off, like a zero threshold."
  :type 'integer
  :group 'yeah-gptel)

(defun yeah-gptel--timeout-bound (model-name)
  "Return the bound of one request for MODEL-NAME, or nil for none.
The bound is the seconds of the first entry of
`yeah-gptel-request-timeout-alist' whose regexp matches MODEL-NAME,
and `yeah-gptel-request-timeout' when no entry matches.  A zero
answers for no bound at all."
  (let ((seconds (or (cdr (cl-assoc-if
                           (lambda (regexp)
                             (and (stringp regexp)
                                  (stringp model-name)
                                  (string-match-p regexp model-name)))
                           yeah-gptel-request-timeout-alist))
                     yeah-gptel-request-timeout)))
    (and (numberp seconds) (> seconds 0) seconds)))

(defun yeah-gptel--total-bound (_model-name)
  "Return the total-life bound of one provider wait of MODEL-NAME.
The bound is one number for every model today; the argument keeps the
shape of `yeah-gptel--timeout-bound' so a per-model table can join it
without touching its callers."
  (and (numberp yeah-gptel-request-total-timeout)
       (> yeah-gptel-request-total-timeout 0)
       yeah-gptel-request-total-timeout))

(defun yeah-gptel--now ()
  "Return the time the awake clock reads, in seconds.
One place, so that a check can hand the clock a time of its own."
  (float-time))

(defun yeah-gptel--freeze-on-p ()
  "Return non-nil when the bounds count the time the main thread ran."
  (and (numberp yeah-gptel-freeze-threshold)
       (> yeah-gptel-freeze-threshold 0)
       (numberp yeah-gptel-freeze-allowance)
       (> yeah-gptel-freeze-allowance 0)))

(cl-defstruct (yeah-gptel--awake
               (:constructor yeah-gptel--awake-start)
               (:copier nil))
  "The awake clock of one request.
LAST is the time of the previous tick, AWAKE the seconds counted since
the clock started, FROZEN the seconds the main thread was silent."
  (last 0.0)
  (awake 0.0)
  (frozen 0.0))

(defun yeah-gptel--awake-clock ()
  "Return the awake clock of a request, or nil when the clock is off."
  (when (yeah-gptel--freeze-on-p)
    (let ((clock (yeah-gptel--awake-start)))
      (setf (yeah-gptel--awake-last clock) (yeah-gptel--now))
      clock)))

(defun yeah-gptel--awake-tick (clock)
  "Note that the main thread runs now; return CLOCK.
The time since the previous tick is awake time when the thread ran
through it, and a freeze when it was silent longer than
`yeah-gptel-freeze-threshold': the gap joins FROZEN and spends nothing
of the bounds."
  (let* ((now (yeah-gptel--now))
         (gap (- now (yeah-gptel--awake-last clock))))
    (setf (yeah-gptel--awake-last clock) now)
    (if (<= gap yeah-gptel-freeze-threshold)
        (when (> gap 0)
          (cl-incf (yeah-gptel--awake-awake clock) gap))
      (cl-incf (yeah-gptel--awake-frozen clock) gap))
    clock))

(defun yeah-gptel--bound-remaining (clock base bound)
  "Return the awake seconds left of BOUND, or nil when the bound is spent.
BASE is the awake time when the bound was armed and CLOCK carries the
awake clock; nil for either answers nil -- a bound without a clock is
spent when its timer fires, as it always was.  A base the clock has not
reached is no remainder, and a remainder no longer than the threshold
is the granularity of the tick: both are spent too."
  (when (and clock (numberp base) (numberp bound))
    (let ((spent (- (yeah-gptel--awake-awake clock) base)))
      (and (>= spent 0)
           (let ((left (- bound spent)))
             (and (> left yeah-gptel-freeze-threshold) left))))))

(defun yeah-gptel--thaw-p (clock left thawed)
  "Return non-nil when a bound timer that found LEFT awake seconds is a thaw.
The timer fired with awake time unspent, which only a freeze arranges,
and the freeze is inside the allowance of the request.  THAWED is the
awake time of the previous re-arm of this timer, or nil: a timer that
fires again without a tick between the two fires saw no thaw -- the
clock itself stood still -- and the bound ends the request there, so no
stalled clock can re-arm a request forever."
  (and clock (numberp left)
       (<= (yeah-gptel--awake-frozen clock) yeah-gptel-freeze-allowance)
       (or (null thawed)
           (> (- (yeah-gptel--awake-awake clock) thawed) 0))))

(defun yeah-gptel--stall-with-freeze (clock info)
  "Return INFO with the frozen seconds of CLOCK, when the request froze."
  (if (and clock (> (yeah-gptel--awake-frozen clock) 0))
      (plist-put (copy-sequence info) :yeah-frozen-seconds
                 (round (yeah-gptel--awake-frozen clock)))
    info))

(defun yeah-gptel--require-gptel (what)
  "Signal `user-error' unless gptel is available, naming WHAT wanted it."
  (unless (fboundp 'gptel-request)
    (signal 'user-error
            (list (format "yeah-gptel: %s needs gptel, which is not loaded" what))))
  t)

(defvar yeah-gptel--reasoning-advice-installed nil
  "Non-nil when the live reasoning dispatch is on the gptel parser.")

(defcustom yeah-gptel-stream-reasoning t
  "Dispatch the reasoning of a streamed request as it is written.
The backend of gptel accumulates the reasoning of a streamed response
in the request info and hands it to the run only when the response
ends; the person then watches a wait that the model spent thinking.
With this non-nil, yeah-gptel advises the stream parser of gptel to
hand every new piece of reasoning to the run as it arrives, and the
run that receives the whole road at the end hears only what it has
not seen yet.  Every streamed request of the process is a request of
Yeah, so the dispatch answers the callback of the request itself."
  :type 'boolean
  :group 'yeah-gptel)

(defun yeah-gptel--reasoning-delta-advice (_backend info)
  "Dispatch the reasoning that arrived since the last dispatch of INFO.
Runs after every round of the stream parser of BACKEND, inside the
process filter of gptel: the reasoning accumulates in INFO under
`:reasoning', and the piece that INFO has not sent yet travels to the
callback of the request as a `(reasoning . PIECE)'.  The dispatch is
carved for the requests of Yeah: INFO must carry the marker this
library puts on its own streamed requests, so a foreign gptel user is
never answered twice."
  (when (and yeah-gptel-stream-reasoning
             (stringp (plist-get info :reasoning)))
    (let* ((reasoning (plist-get info :reasoning))
           (len (length reasoning))
           (sent (or (plist-get info :yeah-reasoning-sent) 0))
           ;; The accumulator can shrink between two rounds of the parser:
           ;; gptel resets `:reasoning' after its own dispatch of the road,
           ;; and a done reasoning item replaces the text with a shorter
           ;; one.  An offset into a text that no longer exists points at
           ;; nothing -- the crash of the live run of 2026-12-08 17:21
           ;; ("Args out of range", three runs in a row) -- so the advice
           ;; starts over from zero: the run folds the overlap into what
           ;; it already read.
           (sent (if (> sent len) 0 sent))
           (rest (substring reasoning sent))
           (done (eq (plist-get info :reasoning-block) t)))
      ;; A short piece waits for the next round of the parser, so the
      ;; wire carries the road in sentences and not in syllables; the
      ;; end of the reasoning block flushes whatever its size.
      (when (and (> (length rest) 0)
                 (or done (>= (length rest) 32)))
        (plist-put info :yeah-reasoning-sent (length reasoning))
        (when-let* ((callback (plist-get info :callback)))
          (funcall callback (cons 'reasoning rest) info))))))

(defun yeah-gptel--install-reasoning-advice ()
  "Put the live reasoning dispatch on the stream parser of gptel, once."
  (when (and yeah-gptel-stream-reasoning
             (not yeah-gptel--reasoning-advice-installed)
             (fboundp 'gptel-curl--parse-stream))
    (setq yeah-gptel--reasoning-advice-installed t)
    (advice-add 'gptel-curl--parse-stream :after
                #'yeah-gptel--reasoning-delta-advice)))

(defcustom yeah-gptel-stream-stop-reason t
  "Capture the finish reason of a streamed response off the wire.
The non-streamed parser of the openai backend records the finish
reason of the response in the request info as `:stop-reason'
(gptel-openai.el:190); the streamed parser reads only the content, the
tool calls and the usage of the chunks and drops the reason
(gptel-openai.el:94), so a streamed answer -- the road every request
of Yeah runs on -- would never name whether the provider cut it.  With
this non-nil, yeah-gptel advises the stream parser of gptel to read
the last finish_reason the data lines of the output buffer carried
into the info as `:yeah-stop-reason'.  The advice only annotates the
info: gptel never reads the key, a foreign gptel user whose stream
carries the same JSON key only gains a harmless plist entry, and no
global value of gptel changes."
  :type 'boolean
  :group 'yeah-gptel)

(defun yeah-gptel--stop-reason (info)
  "Return the finish reason the provider named in INFO, or nil.
The captured word of the stream outranks the parser's own key, because
a streamed answer carries only the captured one.  A JSON null, an
empty string and an absent key answer nil."
  (let ((reason (or (plist-get info :yeah-stop-reason)
                    (plist-get info :stop-reason))))
    (and (stringp reason) (not (string-empty-p reason)) reason)))

(defun yeah-gptel--note-stop-reason (_backend info)
  "Record the finish reason the stream in the current buffer carried.
Runs after every round of the stream parser of BACKEND, inside the
process filter of gptel, with the output buffer of the request
current: the filter of gptel appends to that buffer and trims nothing,
so the whole stream the request received is there at every round and
the last finish_reason of its data lines is the reason of the
response.  The reason travels in INFO as `:yeah-stop-reason'.  A value
of JSON null -- every chunk before the last carries one -- is not a
reason, and a stream that never named one leaves the info without the
key, so the turn falls back to the usage inference of wave i335."
  (when (and yeah-gptel-stream-stop-reason (listp info))
    (save-excursion
      (save-restriction
        (widen)
        (goto-char (point-min))
        (let ((reason nil))
          (while (re-search-forward
                  "\"finish_reason\"[ \t]*:[ \t]*\"\\([^\"]+\\)\"" nil t)
            (setq reason (match-string 1)))
          (when (and reason (not (string-empty-p reason)))
            (plist-put info :yeah-stop-reason reason)))))))

(defvar yeah-gptel--stop-reason-advice-installed nil
  "Non-nil when the stop-reason capture sits on the stream parser of gptel.")

(defun yeah-gptel--install-stop-reason-advice ()
  "Put the stop-reason capture on the stream parser of gptel, once."
  (when (and yeah-gptel-stream-stop-reason
             (not yeah-gptel--stop-reason-advice-installed)
             (fboundp 'gptel-curl--parse-stream))
    (setq yeah-gptel--stop-reason-advice-installed t)
    (advice-add 'gptel-curl--parse-stream :after
                #'yeah-gptel--note-stop-reason)))

(defun yeah-gptel--settle-dead-buffer (process)
  "Settle the request of PROCESS whose output buffer was deleted.
The stream filter and the sentinel of gptel answer «Selecting deleted
buffer» when they touch the buffer of a request that was killed under
a live process -- the crash class the audit of 2026-12-11 named a
suspect this repository cannot fix in gptel, and the live report of
2026-12-22 04:41 answered it after a prompt.  The guard takes the
request out of the registry of gptel, stops the process and hands the
run one structured error, so the turn ends honestly in its records
instead of crashing a process filter."
  (let* ((entry (and (boundp 'gptel--request-alist)
                     (assq process gptel--request-alist)))
         (fsm (and entry (consp entry) (cadr entry))))
    (when entry
      (setf (alist-get process gptel--request-alist nil 'remove) nil))
    (ignore-errors (delete-process process))
    (when (and fsm (fboundp 'gptel-fsm-info))
      (let ((info (gptel-fsm-info fsm)))
        (when-let* (((listp info))
                    (callback (plist-get info :callback))
                    ((functionp callback)))
          (with-demoted-errors "yeah-gptel dead-buffer guard: %S"
            (funcall callback
                     (cons 'error
                           "the buffer of the model request was deleted while it ran")
                     info))))
      (when (fboundp 'gptel--fsm-transition)
        (ignore-errors (gptel--fsm-transition fsm 'ABRT))))))

(defun yeah-gptel--guard-dead-buffer (orig process &rest args)
  "Run ORIG for PROCESS with ARGS only when its output buffer is alive.
A dead buffer never reaches the filter or the sentinel of gptel; the
request is settled by `yeah-gptel--settle-dead-buffer' instead."
  (if (and (processp process)
           (buffer-live-p (process-buffer process)))
      (apply orig process args)
    (yeah-gptel--settle-dead-buffer process)))

(defun yeah-gptel--guard-dead-request-buffer (orig fsm &rest args)
  "Run ORIG for FSM with ARGS when the buffer of the request lives.
`gptel--handle-tool-use' runs its tool calls inside the `:buffer' that
gptel recorded when the request was made, and that buffer can die while
the response is in flight (a cancel, a temporary buffer): the sentinel
then answered «error in process sentinel: Selecting deleted buffer».
The output buffer of the process is not that buffer, so
`yeah-gptel--guard-dead-buffer' does not see this case.  The request is
settled the same way: out of the registry, process stopped, one
structured error to the run."
  (let* ((info (and (fboundp 'gptel-fsm-info) (gptel-fsm-info fsm)))
         (buffer (and (listp info) (plist-get info :buffer))))
    (if (or (null buffer) (buffer-live-p buffer))
        (apply orig fsm args)
      (let ((entry (and (boundp 'gptel--request-alist)
                        (cl-find-if (lambda (candidate)
                                      (eq (cadr candidate) fsm))
                                    gptel--request-alist))))
        (if entry
            (yeah-gptel--settle-dead-buffer (car entry))
          (when-let* ((callback (plist-get info :callback))
                      ((functionp callback)))
            (with-demoted-errors "yeah-gptel dead-buffer guard: %S"
              (funcall callback
                       (cons 'error
                             "the buffer of the model request was deleted while it ran")
                       info)))
          (when (fboundp 'gptel--fsm-transition)
            (ignore-errors (gptel--fsm-transition fsm 'ABRT))))))))

(defvar yeah-gptel--dead-buffer-advice-installed nil
  "Non-nil when the dead-buffer guard sits on the filters of gptel.")

(defun yeah-gptel--install-dead-buffer-advice ()
  "Put the dead-buffer guard on the filter and sentinels of gptel, once."
  (when (and (not yeah-gptel--dead-buffer-advice-installed)
             (fboundp 'gptel-curl--stream-filter))
    (setq yeah-gptel--dead-buffer-advice-installed t)
    (dolist (target '(gptel-curl--stream-filter
                      gptel-curl--stream-cleanup
                      gptel-curl--sentinel))
      (when (fboundp target)
        (advice-add target :around #'yeah-gptel--guard-dead-buffer)))
    (when (fboundp 'gptel--handle-tool-use)
      (advice-add 'gptel--handle-tool-use :around
                  #'yeah-gptel--guard-dead-request-buffer))))

(defun yeah-gptel-check-contract ()
  "Validate the gptel contract used by Yeah.
Return t when the loaded gptel is supported.  Signal `user-error' for an
unknown version or missing request/tool bindings instead of silently
continuing with an incompatible transport."
  (yeah-gptel--require-gptel "yeah-gptel-check-contract")
  (unless (and (boundp 'gptel-version)
               (stringp gptel-version))
    (signal 'user-error
            (list "yeah-gptel: loaded gptel does not expose `gptel-version'")))
  (unless (member gptel-version yeah-gptel--supported-versions)
    (signal 'user-error
            (list (format "yeah-gptel: unsupported gptel version %S; supported: %s"
                          gptel-version
                          (string-join yeah-gptel--supported-versions ", ")))))
  (dolist (variable '(gptel-backend gptel-model gptel-tools
                      gptel-use-tools gptel-use-context))
    (unless (boundp variable)
      (signal 'user-error
              (list (format "yeah-gptel: gptel %s does not bind %S"
                            gptel-version variable)))))
  (unless (fboundp 'gptel-make-tool)
    (signal 'user-error
            (list (format "yeah-gptel: gptel %s does not define `gptel-make-tool'"
                          gptel-version))))
  t)

(defun yeah-gptel--argument-type (type)
  "Return the JSON Schema type name for registry TYPE."
  (pcase type
    ('string  "string")
    ('integer "integer")
    ('boolean "boolean")
    ('symbol  "string")
    (_        "string")))

(defun yeah-gptel-tool-for (name)
  "Return a gptel tool description for registry tool NAME.
The confirmation function always returns true, so gptel returns tool calls
to Yeah's callback instead of executing them outside Yeah's permission and
logging path."
  (yeah-gptel--require-gptel "yeah-gptel-tool-for")
  (unless (fboundp 'gptel-make-tool)
    (signal 'user-error (list "yeah-gptel-tool-for: gptel-make-tool is unavailable")))
  (let ((spec (yeah-tools-get name)))
    (unless spec
      (signal 'user-error
              (list (format "yeah-gptel-tool-for: no such tool: %S" name))))
    (gptel-make-tool
     :name name
     :function (lambda (&rest args)
                 (yeah-tools-call name (yeah-tools-normalize-args name args)))
     :description (plist-get spec :description)
     :args (mapcar (lambda (param)
                     (list :name (plist-get param :name)
                           :description (format "the %s argument"
                                                 (plist-get param :name))
                           :type (yeah-gptel--argument-type
                                  (plist-get param :type))))
                   (plist-get spec :input))
     :confirm (lambda (&rest _args) t))))

(defun yeah-gptel--request-tools (tools)
  "Resolve the request TOOLS option.
`registry' builds tools from Yeah's registry, nil disables tools, and a list
is used as an explicit list of gptel tool objects."
  (pcase tools
    ('registry (mapcar #'yeah-gptel-tool-for (yeah-tools-names)))
    ('nil nil)
    ((pred listp) tools)
    (_ (signal 'user-error
               (list (format "yeah-gptel-request: invalid tools option: %S" tools))))))

(defun yeah-gptel--usage (info)
  "Return normalized token usage from request INFO, or nil when unavailable."
  (when-let* ((tokens (plist-get info :tokens)))
    (list :input (and (numberp (plist-get tokens :input))
                      (plist-get tokens :input))
          :output (and (numberp (plist-get tokens :output))
                       (plist-get tokens :output))
          :cache (and (numberp (plist-get tokens :cache))
                      (plist-get tokens :cache))
          :cached (and (numberp (plist-get tokens :cached))
                       (plist-get tokens :cached)))))

(defun yeah-gptel--failure-reason (info)
  "Return a printable provider failure reason from request INFO."
  (let ((reason (or (plist-get info :error)
                    (plist-get info :status)
                    "no response")))
    (if (stringp reason) reason (format "%S" reason))))

(defun yeah-gptel--http-status (info)
  "Return the HTTP status of INFO as an integer, or nil.
The transport can report the status as a number or as a string such as
`HTTP 429'."
  (let ((status (or (plist-get info :http-status)
                    (plist-get info :status))))
    (cond
     ((integerp status) status)
     ((and (stringp status)
           (string-match "\\([0-9]\\{3\\}\\)" status))
      (string-to-number (match-string 1 status)))
     (t nil))))

(defun yeah-gptel--failure-fields (response info)
  "Return the structured fields carried by RESPONSE and INFO.
The provider can put a JSON error object in `:error' of INFO, in the
error response itself, or only in the text of a failure.  The adapter
keeps its own knowledge of provider spellings; the run consumes the
classification this function produces, not those spellings."
  (let* ((error (plist-get info :error))
         (reason (and (consp response) (eq (car response) 'error)
                      (cdr response)))
         (body (cond
                ((and (listp error) error) error)
                ((and (listp reason) reason) reason)
                (t nil)))
         (code (or (plist-get body :code) (plist-get body :type)))
         (message (or (plist-get body :message)
                      (and (stringp (plist-get body :error))
                           (plist-get body :error))
                      (and (stringp error) error)
                      (and (stringp reason) reason)
                      (plist-get info :status))))
    (list :code (and code (format "%s" code))
          :message (and message (format "%s" message)))))

(defun yeah-gptel--classify-failure (response info)
  "Classify a provider failure into the vocabulary of `yeah-turn'.
The result is one of `:quota-exhausted', `:rate-limited',
`:auth-failed', `:transport-failed' or `:provider-refused'.  The
classification is the adapter's structured output: a provider that
says `insufficient quota' in some arbitrary field is classified here,
not by a string search in the turn loop."
  (let* ((status (yeah-gptel--http-status info))
         (fields (yeah-gptel--failure-fields response info))
         (code (or (plist-get fields :code) ""))
         (message (or (plist-get fields :message) ""))
         (text (downcase (concat code " " message))))
    (cond
     ((string-match-p
       "\\(?:insufficient[_ -]?\\(?:quota\\|balance\\)\\|quota[_ -]?\\(?:exceeded\\|exhausted\\)\\|limit[_ -]?exhausted\\|billing[_ -]?hard[_ -]?limit\\|free[_ -]?models?[_ -]?per[_ -]?day\\)"
       text)
      :quota-exhausted)
     ((or (equal status 429)
          (string-match-p
           "\\(?:rate[_ -]?limit\\(?:ed\\|_exceeded\\)?\\|too many requests\\)"
           text))
      :rate-limited)
     ((or (equal status 401)
          (and (equal status 403)
               (string-match-p
                "\\(?:api[_ -]?key\\|auth\\|token\\|forbidden\\)" text))
          (string-match-p
           "\\(?:invalid[_ -]?api[_ -]?key\\|authentication\\|unauthorized\\)"
           text))
      :auth-failed)
     ((or (null status)
          (memq status '(500 502 503 504 529))
          (string-match-p
           "\\(?:timeout\\|timed out\\|connection\\|network\\|reset\\|temporary failure\\)"
           text))
      :transport-failed)
     (t :provider-refused))))

(defun yeah-gptel--normalize-response (response info)
  "Normalize gptel RESPONSE and INFO for Yeah's run loop.
Text, reasoning, tool calls/results and the streaming sentinel t retain
gptel's public shapes.  Failures and unknown shapes become `(error . REASON)'."
  (cond
   ((or (stringp response) (eq response t)) response)
   ((and (consp response)
         (memq (car response) '(reasoning tool-call tool-result)))
    response)
   ((and (consp response) (eq (car response) 'error) (stringp (cdr response)))
    response)
   ((eq response 'abort) (cons 'error "the model request was aborted"))
   ((null response) (cons 'error (yeah-gptel--failure-reason info)))
   (t (cons 'error (format "unsupported gptel response shape: %S" response)))))

(defun yeah-gptel--callback (callback response info &optional model)
  "Deliver normalized RESPONSE and INFO to CALLBACK.
MODEL, when non-nil, is the name of the model the request ran on; it
travels with the info so a run can name the model of its request without
reading the global state of the service."
  (let* ((normalized (yeah-gptel--normalize-response response info))
         (normalized-info (and (listp info) (copy-sequence info)))
         (failure (and (consp normalized)
                       (eq (car normalized) 'error)
                       (yeah-gptel--classify-failure response info))))
    (when failure
      (setq normalized-info
            (plist-put normalized-info :yeah-failure failure)))
    (when-let* ((usage (yeah-gptel--usage info)))
      (setq normalized-info (plist-put normalized-info :yeah-usage usage)))
    (when (and (stringp model) (not (string-empty-p model)))
      (setq normalized-info (plist-put normalized-info :yeah-model model)))
    ;; The finish reason the provider named (L9 remainder): a string or
    ;; nil, and nil always -- the word of the previous response must not
    ;; outlive its own answer.
    (setq normalized-info
          (plist-put normalized-info :yeah-stop-reason
                     (yeah-gptel--stop-reason info)))
    (funcall callback
             normalized
             normalized-info)))

(defun yeah-gptel--request-model-name (name model)
  "Return the model name of a request.
NAME is the name the caller gave, or nil; MODEL is the model the request
is bound to.  The name the caller gave is the name a reader of the
journal already knows, and the bound model answers for a request that
was given a symbol."
  (or (and (stringp name) (not (string-empty-p name)) name)
      (and (symbolp model) (symbol-name model))
      (and (stringp model) model)))

(defun yeah-gptel--abort-request (fsm &optional buffer)
  "Abort the gptel request whose state machine is FSM.
`gptel-abort' matches a request by its buffer: two requests issued from
one buffer answer one abort with the death of the first of them -- the
cancel of one session stopped the request of another session in the
live service of 2026-12-16 16:06:47 UTC (session-2-61c28a answered
«cancelled by ACP client» and session-6-f3babf lost its request to
«the model request was aborted» in the same second, both served from
one buffer).  The abort here is scoped to the state machine: the same
steps `gptel-abort' runs, for the entry FSM names.  A request the
internals of the installed gptel cannot see falls back to the abort of
BUFFER, the road the kernel owned before."
  (let ((entry (and (boundp 'gptel--request-alist)
                    (fboundp 'gptel-fsm-info)
                    (cl-find-if
                     (lambda (candidate)
                       (eq (cadr candidate) fsm))
                     gptel--request-alist))))
    (if entry
        (let ((proc (car entry))
              (info (gptel-fsm-info fsm))
              (abort-fn (cddr entry)))
          (with-demoted-errors "yeah-gptel abort: %S"
            (when-let* ((cb (plist-get info :callback))
                        ((functionp cb)))
              (funcall cb 'abort info)))
          (funcall abort-fn)
          (setf (alist-get proc gptel--request-alist nil 'remove) nil)
          (when (fboundp 'gptel--fsm-transition)
            (gptel--fsm-transition fsm 'ABRT)))
      (when (and (buffer-live-p buffer) (fboundp 'gptel-abort))
        (gptel-abort buffer)))))

(defun yeah-gptel--stall-info (reason chunks)
  "Return the info of a request the silence bound stopped.
REASON is the text of the bound, and CHUNKS are the answer chunks the
provider delivered before it went silent, the newest first.  The info
carries what was delivered: the character and the byte counts always,
and the text itself, whole, because the run that continues the answer
bounds its own journal and the transport does not decide for it.  A
stall that delivered nothing carries zero counts, and a reader that
wants the old shape reads only :error."
  (let ((text (and chunks (apply #'concat (nreverse (copy-sequence chunks))))))
    (list :error reason
          :delivered-chars (if text (length text) 0)
          :delivered-bytes (if text (string-bytes text) 0)
          :delivered-text text)))

(defun yeah-gptel--stalled-request-info (reason chunks model)
  "Return the info of a stalled request with the model that stalled.
MODEL names the account the request ran on: an answer that never
settled never reached the callback that names the model, so the stall
names it here, and a journal that cannot name the model of its stalls
cannot count them per account.  The delivery report of REASON and
CHUNKS travels whole."
  (let ((info (yeah-gptel--stall-info reason chunks)))
    (if (and (stringp model) (not (string-empty-p model)))
        (plist-put info :yeah-model model)
      info)))

;;;###autoload
(cl-defun yeah-gptel-request
    (prompt callback &key backend model (tools 'registry)
                    (system yeah-gptel-prelude) stream context dry-run
                    on-chunk)
  "Ask the model PROMPT and call CALLBACK with its response and request info.

This is the only place in Yeah that calls `gptel-request'.  BACKEND and MODEL
default to the user's current gptel choices, and MODEL defaults to the model
of the run in force: the model of a session is bound around the call of the
transport, and a run that nobody gave a model runs on the model of the
service.  TOOLS is `registry' for Yeah's registered tools, nil for no tools,
or an explicit list of gptel tools.
SYSTEM defaults to `yeah-gptel-prelude' and may be nil.  STREAM, CONTEXT and
DRY-RUN have the meanings documented by `gptel-request'.

Responses retain gptel's text/reasoning/tool shapes; failures become
`(error . REASON)'.  When usage is available, CALLBACK's info contains
`:yeah-usage' with normalized input/output/cache/cached counts, and the
info of every answer carries `:yeah-model' with the name of the model the
request ran on, so a run that names its cost names the model that cost it.
A tool-call answer of a streamed request carries the words the stream
wrote before the call in the info as `:yeah-streamed-text', so the run
journals the words and a replay after a restart shows what the live
stream showed.

A model name that a route of `yeah-model-backends' holds runs on the
backend of its account: the request binds the backend and the model name
the account knows.  A name that no route holds runs on the one backend of
the service, as before, and a model that was passed as a symbol bypasses
the routes, as it always did.

The configuration is captured for this request only.  Global gptel settings
are not modified and ambient gptel editor context is disabled.  The largest
output of the one response this request may carry is
`yeah-gptel-max-response-tokens': a number rides `gptel-max-tokens' into
the request body (the provider cuts the response there -- see
`gptel-max-tokens'), and nil leaves the response unbounded.  The return
value is gptel's request state machine, which can be inspected or aborted.
A request that sees no answer of the provider within
`yeah-gptel-request-timeout' seconds is aborted here and answered with an
error that names the bound and carries what the provider had delivered --
the text of it and its counts -- so a run that continues the answer knows
where the provider stopped; the reasoning of the model re-arms the bound,
because a provider that is still answering is not silent.  Both bounds
count the seconds the main thread ran (wave i271): a freeze of the thread
-- the OS of a phone suspends the process while the person is away -- is
given back when the timer fires on the thaw, up to
`yeah-gptel-freeze-allowance` seconds per request, so a wait that was
frozen resumes instead of dying by the calendar.

When STREAM is non-nil, the chunks of the streamed answer are not the
answer: the adapter keeps them, calls ON-CHUNK with every chunk as it
arrives (a chunk is a string, and a caller that shows the answer as it
writes itself passes its own function here), and answers CALLBACK once,
with the whole answer, when the stream ends.  The reasoning of a streamed
answer travels as it arrives: it is the road, not the answer."
  (unless (functionp callback)
    (signal 'user-error
            (list (format "yeah-gptel-request: callback is not a function: %S"
                          callback))))
  (yeah-gptel-check-contract)
  (let* ((request-tools (yeah-gptel--request-tools tools))
         ;; The name of the model in force: the model of the call first,
         ;; and the model of the run next.  A name is a string; a model
         ;; that was passed in another shape travels as it was given.
         (asked (and (stringp model) (not (string-empty-p model)) model))
         (name (or asked
                   (and (not model)
                        (let ((current (yeah-model-current)))
                          (and (stringp current)
                               (not (string-empty-p current))
                               current)))))
         (route (and name (yeah-model-route name)))
         (gptel-backend (or backend
                            (and route (plist-get route :backend))
                            gptel-backend))
         (gptel-model (cond ((and route (plist-get route :model)))
                            (model (or (and (stringp model)
                                            (yeah-model-symbol model))
                                       model))
                            (name (yeah-model-symbol name))
                            (t gptel-model)))
         (gptel-tools request-tools)
         (gptel-use-tools (and request-tools t))
         (gptel-use-context nil)
         (gptel-include-reasoning yeah-gptel-include-reasoning)
         ;; The bound of one response (L9, first half): a number rides
         ;; `gptel-max-tokens' into the request gptel captures at call
         ;; time; nil means the kernel imposes no bound, and the
         ;; ambient value of `gptel-max-tokens' stands -- the knob nil
         ;; must not shadow the user's own setting with nil.
         (gptel-max-tokens (or yeah-gptel-max-response-tokens
                               (default-value 'gptel-max-tokens)))
         (model-name (yeah-gptel--request-model-name name gptel-model)))
    ;; The bound of one request.  The deadline of the whole run bounds the
    ;; run; this timer bounds the wait of one request, and a provider that
    ;; never answers is a dropped request and not a run that hangs.  The
    ;; first terminal answer wins: a late callback of an aborted request is
    ;; ignored, and an answer that arrived is never answered again by the
    ;; timer.
    (let* ((buffer (current-buffer))
          (settled nil)
          (timer nil)
          (fsm nil)
          (total-timer nil)
          (settle-timer nil)
          (pending-answer nil)
          (chunks nil)
          (bound (yeah-gptel--timeout-bound model-name))
          (total-bound (yeah-gptel--total-bound model-name))
          (reason (and bound
                       (format "the provider did not answer within %s seconds"
                               bound)))
          ;; The awake clock of the request (wave i271): the bounds
          ;; count the seconds the main thread ran, and a freeze gives
          ;; the request its bound back.  A request without a bound has
          ;; no clock to keep.
          (clock (and (or bound total-bound) (yeah-gptel--awake-clock)))
          (tick nil)
          (silence-base 0.0)
          (total-base 0.0)
          (silence-thawed nil)
          (total-thawed nil)
          (born (float-time)))
      (let* ((end-with
              (lambda (why)
                ;; The request ends by its bound: the first terminal
                ;; answer wins, the timers stop, and the transport is
                ;; aborted behind the answer.
                (setq settled t)
                (when timer (cancel-timer timer))
                (when total-timer (cancel-timer total-timer))
                (funcall callback
                         (cons 'error why)
                         (yeah-gptel--stall-with-freeze
                          clock
                          (yeah-gptel--stalled-request-info
                           why chunks model-name)))
                (ignore-errors
                  (yeah-gptel--abort-request fsm buffer))
                ;; The abort above is the polite road: it asks gptel to
                ;; stop the request through its own state machine.  The
                ;; live service of 2026-12-30 had a curl that ran for
                ;; eight hours because the abort failed silently and
                ;; the curl subprocess kept the pipe open.  The belt:
                ;; every process of this buffer is killed, whatever the
                ;; polite road answered.
                (dolist (proc (process-list))
                  (when (and (eq (process-type proc) 'real)
                             (memq (process-status proc) '(run stop))
                             (eq (process-buffer proc) buffer))
                    (ignore-errors (delete-process proc))))))
             (arm
              (lambda (&optional new-leg)
                ;; A bound is armed against the awake time of now.
                (when clock
                  (setq silence-base (yeah-gptel--awake-awake clock)))
                (setq silence-thawed nil)
                (when bound
                  (when timer (cancel-timer timer))
                  (let ((retry nil))
                    (setq retry
                          (lambda ()
                            (unless settled
                              (let ((left (yeah-gptel--bound-remaining
                                           clock silence-base bound)))
                                (if (not (yeah-gptel--thaw-p
                                          clock left silence-thawed))
                                    (funcall end-with reason)
                                  ;; The timer fired on a thaw with the
                                  ;; bound unspent: the freeze is given
                                  ;; back, and the wait goes on.
                                  (setq silence-thawed
                                        (yeah-gptel--awake-awake clock)
                                        timer (run-at-time left nil retry)))))))
                    (setq timer (run-at-time bound nil retry))))
                (when (and total-bound new-leg)
                  (when total-timer (cancel-timer total-timer))
                  (setq total-thawed nil)
                  (when clock
                    (setq total-base (yeah-gptel--awake-awake clock)))
                  (let ((retry nil))
                    (setq retry
                          (lambda ()
                            (unless settled
                              (let ((left (yeah-gptel--bound-remaining
                                           clock total-base total-bound)))
                                (if (not (yeah-gptel--thaw-p
                                          clock left total-thawed))
                                    (funcall
                                     end-with
                                     (format
                                      "the provider did not finish within %s seconds"
                                      total-bound))
                                  (setq total-thawed
                                        (yeah-gptel--awake-awake clock)
                                        total-timer
                                        (run-at-time left nil retry)))))))
                    (setq total-timer
                          (run-at-time total-bound nil retry))))))
            (deliver
            (lambda (response info)
               (unless settled
                 (cond
                  ((and stream (stringp response))
                   ;; A chunk of a streamed answer is not the answer: it is
                   ;; the answer on its way.  The chunk is kept here, the
                   ;; caller that wants to show the answer as it writes
                   ;; itself hears it through ON-CHUNK, and the bound of
                   ;; the request follows the activity of the provider.
                   (push response chunks)
                   (when on-chunk
                     (funcall on-chunk response))
                   (when timer (cancel-timer timer))
                   (funcall arm))
                  ((and (consp response)
                        (eq (car response) 'tool-call))
                   ;; The model asked for tools: the conversation is not
                   ;; settled, and the results of the tools go back over
                   ;; the wire.  The bound does not run while the tools
                   ;; run -- a tool that takes its time is not a provider
                   ;; that went silent -- and it re-arms when the kernel
                   ;; delivers a result, so the leg that carries it is
                   ;; bounded like the first ask.  The live runs of
                   ;; 2026-12-05 stalled on that leg eight times: the
                   ;; tool-call answer settled the request, the timer was
                   ;; cancelled, and nothing bounded, retried or recorded
                   ;; the continuation.
                   ;;
                   ;; The end of a stream and the tool calls of the
                   ;; request come in this order: gptel hands the end of
                   ;; the stream to the callback and moves its machine to
                   ;; the tool state afterwards, so the tool calls arrive
                   ;; one tick later.  The end of the stream waits that
                   ;; tick (the settle timer below): a request that ends
                   ;; with a tool call must not settle as an empty answer
                   ;; and leave the call of the model in the air -- the
                   ;; live run of 2026-12-09 answered "read
                   ;; https://example.com" with an empty answer four times
                   ;; over and never ran the fetch the model had asked for.
                  (when settle-timer
                    (cancel-timer settle-timer)
                    (setq settle-timer nil))
                  (when timer (cancel-timer timer))
                  ;; The tools of the model hold the floor now: both
                  ;; bounds pause, and the continuation that carries the
                  ;; result arms them again.
                  (when total-timer (cancel-timer total-timer))
                  (let* ((text (or pending-answer
                                     (and stream chunks
                                          (apply #'concat
                                                 (nreverse
                                                  (copy-sequence chunks))))))
                          (continued
                          (mapcar
                           (lambda (call)
                             (if (functionp (nth 2 call))
                                 (list (nth 0 call) (nth 1 call)
                                       (lambda (&rest args)
                                         (funcall arm t)
                                         (apply (nth 2 call) args)))
                               call))
                           (cdr response))))
                     ;; The words the model wrote before it asked for
                     ;; the tools are part of its answer: the info
                     ;; carries them, and the run journals them, so the
                     ;; replay after a restart shows what the live
                     ;; stream showed.  The chunks are spent with this
                     ;; leg: the next leg of the conversation streams
                     ;; its own.
                     (when (and text (not (string-empty-p text)))
                       (setq info
                             (plist-put
                              (if (listp info) (copy-sequence info) nil)
                              :yeah-streamed-text text))
                       (setq chunks nil
                             pending-answer nil))
                     (yeah-gptel--callback
                      callback (cons 'tool-call continued)
                      info model-name)))
                  ((and (consp response)
                        (memq (car response) '(reasoning tool-result)))
                   (when timer (cancel-timer timer))
                   ;; The result of a tool begins a new provider wait:
                   ;; the total bound starts over with it.  A reasoning
                   ;; chunk is the same wait still writing: the total
                   ;; bound keeps running: the reset of the silence bound
                   ;; by the chunks of a stream is exactly what a
                   ;; trickling provider plays, and the total bound is the
                   ;; bound that does not follow it.
                   (funcall arm (eq (car response) 'tool-result))
                   (yeah-gptel--callback callback response info model-name))
                  (t
                   (when timer (cancel-timer timer))
                   (let ((answer (if (and stream (eq response t))
                                     ;; The stream ended: the answer is the
                                     ;; chunks it carried, and the callback
                                     ;; hears it once, as one answer, so the
                                     ;; machine of the run needs no new
                                     ;; shape for a stream.
                                     (apply #'concat (nreverse chunks))
                                   response)))
                     (if (plist-get info :tool-use)
                         (progn
                           ;; The call of the model follows this answer:
                           ;; gptel hands the end of a stream to the
                           ;; callback and moves the machine of the request
                           ;; to the tool state afterwards, so the call
                           ;; arrives one tick later.  The answer waits
                           ;; that tick, and the call cancels the wait -- a
                           ;; request that settles before the call drops the
                           ;; call of the model, and the live run of
                           ;; 2026-12-09 answered "read
                           ;; https://example.com" with an empty answer
                           ;; four times over and never ran the fetch the
                           ;; model had asked for.  The words the model
                           ;; wrote before the call travel with the call,
                           ;; so the wait loses nothing.
                           (when settle-timer
                             (cancel-timer settle-timer))
                           (setq pending-answer answer)
                           (setq settle-timer
                                 (run-at-time
                                  0 nil
                                  (lambda ()
                                    (setq settle-timer nil)
                                    (unless settled
                                      (setq settled t)
                                      (when total-timer
                                        (cancel-timer total-timer))
                                      (yeah-gptel--callback
                                       callback answer info model-name))))))
                       ;; No call of the model follows this answer: the
                       ;; answer is the answer.
                       (progn
                         (setq settled t)
                         (when total-timer (cancel-timer total-timer))
                         (yeah-gptel--callback callback answer info model-name))))))))))
        ;; The awake clock ticks once a second while the request lives
        ;; and stops itself with the request.  A day is the net under a
        ;; request that settles by none of its roads.
        (when clock
          (setq tick
                (run-at-time
                 1 1
                 (lambda ()
                   (if (or settled (> (- (float-time) born) 86400))
                       (when (timerp tick) (cancel-timer tick))
                     (yeah-gptel--awake-tick clock))))))
        (funcall arm t)
        (yeah-gptel--install-reasoning-advice)
        (yeah-gptel--install-stop-reason-advice)
        (yeah-gptel--install-dead-buffer-advice)
        ;; The request road answers the wall the wire already owns: a
        ;; transcript that carries a raw byte (a stream chunk can split
        ;; one multi-byte character, and the split half rides the next
        ;; prompt) reached `json-serialize' of gptel and the turn died
        ;; on `json-value-p' -- the live user day of 2026-12-22.  The
        ;; journal and the wire sanitize with `yeah-text-valid'; the
        ;; request now walks the same road before gptel sees the text.
        (condition-case err
            (setq fsm (gptel-request (yeah-text-valid prompt)
                                     :callback (lambda (response info)
                                                 (funcall deliver response
                                                          info))
                                     :system (if (stringp system)
                                                 (yeah-text-valid system)
                                               system)
                                     :stream stream
                                     :buffer (yeah-gptel--request-buffer)
                                     :context context
                                     :dry-run dry-run))
          (error
           (setq settled t)
           (when timer (cancel-timer timer))
           (when total-timer (cancel-timer total-timer))
           (signal (car err) (cdr err))))))))

(defun yeah-gptel--request-buffer ()
  "Return the long-lived buffer the requests of Yeah are issued from.
gptel runs the tool calls of a request inside the buffer that was
current when the request was made.  The continuation of a run is often
called from a temporary buffer that dies before the response returns,
and the sentinel then answered «Selecting deleted buffer» and the turn
failed.  A buffer that only Yeah owns does not die under a request.
The buffer is one for every request on purpose: a buffer that dies
under a request is the defect this exists to stop.  The price is that
concurrent requests share it -- the last caller rewrites
`default-directory', and `gptel-abort' matches by buffer -- the
abort of the kernel is scoped to the state machine
\(`yeah-gptel--abort-request'), so the price is a directory set by the
most recent request, not a lost request."
  (let ((directory default-directory)
        (buffer (get-buffer-create " *yeah-gptel*")))
    (with-current-buffer buffer
      (setq-local buffer-undo-list t)
      (setq default-directory directory))
    buffer))

(defun yeah-gptel-bind-tools (&optional buffer)
  "Advertise Yeah's registry as buffer-local gptel tools in BUFFER.
This helper is for interactive gptel buffers only.  `yeah-gptel-request'
passes its own tools directly and does not depend on this buffer state."
  (yeah-gptel--require-gptel "yeah-gptel-bind-tools")
  (with-current-buffer (or buffer (current-buffer))
    (setq-local gptel-tools
                (mapcar #'yeah-gptel-tool-for (yeah-tools-names)))))

(provide 'yeah-gptel)
;;; yeah-gptel.el ends here
