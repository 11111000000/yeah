;;; yeah-acp.el --- ACP v1 agent over newline JSON-RPC -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Agent-side ACP v1 over newline-delimited JSON-RPC 2.0.  Sessions are real
;; Yeah sessions; prompt responses are sent when the run reaches a terminal
;; state; session/cancel is a notification; journal events become
;; session/update notifications through `yeah-events-write-functions'.
;;
;; A session is driven by a controller: the same one the attached path uses.
;; The controller owns the session's turn and its persistent pending queue,
;; so the wire can ask, steer, cancel, withdraw a pending input and recover
;; one.  There is no second queue in this module: the pending inputs of a
;; session are the ones the control keeps, and the queue the editor sees is
;; a projection of the journal -- the events that move an input in or out of
;; the queue reach the client as session/update notifications.
;;
;; `session/load' opens a session again and replays its journal: the records
;; of the session become session/update notifications, so that an editor can
;; rebuild the transcript of a session it opens a second time.
;;
;; An answer to a permission that arrives after the run that asked has ended
;; is not applied: the journal shows the question as deferred and the run as
;; ended, and the late answer changes nothing.
;;
;; The protocol is spoken over two transports.  On stdio the server reads
;; standard input with a blocking read, so a notification that arrives
;; while a prompt is running is read only after the prompt settled.  On a
;; socket the connection is a process, the data arrives in a filter and the
;; event loop keeps running, so a cancellation is handled while the prompt
;; is still running.  `yeah-acp-serve-socket' is the transport of the
;; primary deployment.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-acp-vocabulary)
(require 'yeah-control)
(require 'yeah-context)
(require 'yeah-disciplines)
(require 'yeah-events)
(require 'yeah-life)
(require 'yeah-model)
(require 'yeah-perm)
(require 'yeah-product)
(require 'yeah-skill)
(require 'yeah-digest)
(require 'yeah-result)
(require 'yeah-session)
(require 'yeah-lease)
(require 'yeah-session-mcp)
(require 'yeah-text)
(require 'yeah-turn)
(require 'yeah-wire)
(require 'yeah-wire-socket)
(require 'yeah-service-log)
(require 'yeah-exit-writer)

(defgroup yeah-acp nil
  "Yeah ACP v1 agent."
  :group 'yeah)

(defconst yeah-acp--agent-name "yeah")
(defconst yeah-acp--agent-version "0.1.0")

(defvar yeah-acp--sessions (make-hash-table :test 'equal)
  "Map ACP session ids to their Yeah session state.")

(defvar yeah-acp--client-id nil
  "The id of the client this server serves, as the launch named it.
The journal of every session carries it, and the death of the service
names it: the recommendation of the transport incident of 2026-12-14.")

(defvar yeah-acp--kernel-stamp nil
  "The stamp of the kernel this process serves, or nil before the first stamp.
The stamp is a plist with the `:digest' of the kernel and the fields the
digest alone cannot say -- `:version', `:commit' and `:files'.  It is
computed once, from the files of `lib/' as the process finds them on its
load path, and every session the process opens names it: a reader of a
journal then knows which kernel served it, without reconstructing the
timeline from service-exit records and merge times.")

(defun yeah-acp--kernel-root ()
  "Return the root of the repository this process was loaded from.
The root is the parent of the directory `yeah-acp' was loaded from --
the kernel lives in `lib/', one level below the root that holds VERSION."
  (file-name-as-directory
   (expand-file-name ".." (yeah-acp--lib-directory))))

(defun yeah-acp--kernel-version (root)
  "Return the trimmed content of the VERSION file under ROOT.
A missing or unreadable VERSION returns nil: the reader of a journal
must be able to tell a missing answer from a guessed one."
  (ignore-errors
    (string-trim
     (with-temp-buffer
       (insert-file-contents (expand-file-name "VERSION" root))
       (buffer-string)))))

(defun yeah-acp--kernel-commit (root)
  "Return the short sha of the HEAD of the repository at ROOT.
The revision is asked of git, not guessed from files; outside a git
repository, or when git answers nothing, the answer is nil."
  (let ((output nil))
    (with-temp-buffer
      (when (zerop
             (call-process "git" nil t nil "-C" root
                           "rev-parse" "--short" "HEAD"))
        (setq output (string-trim (buffer-string)))))
    (and (stringp output) (string-match-p "\\`[0-9a-f]\\{7,40\\}\\'" output)
         output)))

(defun yeah-acp--kernel-files (directory)
  "Return the number of `yeah-*.el' files under DIRECTORY.
Zero is a true count: an empty or missing `lib/' is a fact about the
kernel, not a failure of the stamp."
  (length
   (and (file-directory-p directory)
        (file-expand-wildcards (expand-file-name "yeah-*.el" directory)))))

(defun yeah-acp--lib-directory ()
  "Return the directory holding the Yeah modules this process loaded."
  (file-name-directory (or (locate-library "yeah-acp") "yeah-acp.el")))

(defun yeah-acp--kernel-digest ()
  "Return the digest of the kernel this process serves.
The digest covers every `yeah-*.el' file of the directory `yeah-acp'
was loaded from, in sorted order: the kernel is the code of `lib/', and
a change of any file of it changes the stamp.  The files are the source
of the kernel and are bounded by being source; the walk is computed
once per process and cached in `yeah-acp--kernel-stamp'."
  (or (plist-get yeah-acp--kernel-stamp :digest)
      (progn (yeah-acp--kernel-stamp-ensure)
             (plist-get yeah-acp--kernel-stamp :digest))))

(defun yeah-acp--kernel-stamp-ensure ()
  "Compute the stamp of the kernel once, if it was not computed yet.
The stamp is a plist: the `:digest' of every `yeah-*.el' file of `lib/'
in sorted order, the trimmed `:version' of the VERSION file at the root
above `lib/', the short `:commit' of HEAD that git names there, the
`:files' count of the kernel files, and the live `:emacs-version' this
process runs on.  Every field is computed once per process: a reader of
a journal then reads the code the process serves, not the code a later
moment keeps on its disk.  The Emacs version is stamped because a
self-session confabulated \"Emacs 30.0.5\" from a journal that named no
Emacs at all (wave i286): what the journal does not name, the model
invents."
  (unless yeah-acp--kernel-stamp
    (let* ((directory (yeah-acp--lib-directory))
           (files (when (file-directory-p directory)
                    (sort (file-expand-wildcards
                           (expand-file-name "yeah-*.el" directory))
                          #'string<)))
           (root (yeah-acp--kernel-root))
           (digest
            (if (null files)
                "no-kernel-files"
              (with-temp-buffer
                (dolist (file files)
                  (insert-file-contents file)
                  (goto-char (point-max)))
                (secure-hash 'sha256 (buffer-string))))))
      (setq yeah-acp--kernel-stamp
            (list :digest digest
                  :source directory
                  :version (yeah-acp--kernel-version root)
                  :commit (yeah-acp--kernel-commit root)
                  :files (yeah-acp--kernel-files directory)
                  :emacs-version (emacs-version))))
    yeah-acp--kernel-stamp))

(defun yeah-acp--write-kernel (session)
  "Write the stamp of the serving kernel into the journal of SESSION.
The stamp names the code the process serves, not the code on the disk
of a later moment: the digest is computed once per process.  A session
re-registered by the same kernel is not stamped twice -- the reader of
the journal reads the kernel of the registration that changed it."
  (yeah-acp--kernel-stamp-ensure)
  (let* ((digest (plist-get yeah-acp--kernel-stamp :digest))
         (records (yeah-session-records session))
         (last nil))
    (dolist (record records)
      (when (equal "kernel" (plist-get record :type))
        (setq last record)))
    (unless (and last (equal digest (plist-get last :digest)))
      (apply #'yeah-events-write session "kernel"
             ;; The client of the session rides the kernel record: the
             ;; id of the orchestrator's agent is the word a reader of
             ;; the journal greps first (the recommendation of the
             ;; transport incident of 2026-12-14).
             (if yeah-acp--client-id
                 (plist-put (copy-sequence yeah-acp--kernel-stamp)
                            :client yeah-acp--client-id)
               yeah-acp--kernel-stamp)))))

(defvar yeah-acp--pending-permissions (make-hash-table :test 'equal)
  "Map permission request ids to the question they ask.
The value names the session, the action and the resource, so that the
answer reaches the turn that asked and may be remembered for the
session.")

(defvar yeah-acp--connection nil
  "The connection being served, bound dynamically by the socket handler.
A session remembers which connection owns it, so the death of that
connection can cancel the work it started.")

(defvar yeah-acp--client-capabilities (make-hash-table :test 'eq)
  "Map every connection to the capabilities its client announced.
The key is the connection; the standard output connection is the key
nil.  What a client announced at `initialize' says what it
understands of the wire.")

;;;; Vocabulary: modes, options, the shape of a session

(defun yeah-acp--jsonable-args (args)
  "Return ARGS as a JSON value.
An array when every element serializes, and the printed form otherwise."
  (condition-case nil
      (let ((array (apply #'vector args)))
        (ignore (json-serialize array))
        array)
    (error (format "%S" args))))

(defun yeah-acp--session-rules (session-id)
  "Return the permission rules that decide for SESSION-ID.
The standing permissions of the service come first and the decisions the
client remembered for this session come last: the last match wins.
The standing permissions are the rules of the carriers that keep their
rules in a file and the rules of the process."
  (let ((state (yeah-acp--session-state session-id)))
    (append (yeah-perm-file-rules)
            (yeah-perm-rules-list)
            (plist-get state :rules))))

(defconst yeah-acp--default-mode "build"
  "The mode a session is in when the client has not chosen another one.
The mode asks once for work in the session's workspace and then keeps
that grant.  Work outside the workspace and work of the shell ask their
own grants.")

(defconst yeah-acp--mode-names
  '(("plan" "Plan" "the agent may look at the world, but not change it")
    ("build" "Build" "the agent may change the world, and the person decides each step")
    ("auto" "Auto" "the agent may change the world, and nobody is there to answer"))
  "The name and the description of every mode of a session.
The modes themselves are the permission profiles of the kernel
\(`yeah-perm-profiles'); this table only names them for the client, which
shows the names and the descriptions to the person.")

(defun yeah-acp--available-modes ()
  "Return the modes a session may be in.
Every mode is a permission profile of the kernel, and every profile has a
name and a description for the client.  The modes travel as a vector: a
list of objects does not serialize, and the wire of ACP carries an array."
  (apply #'vector
         (mapcar
          (lambda (id)
            (let ((entry (assoc id yeah-acp--mode-names)))
              (list :id id
                    :name (if entry (nth 1 entry) id)
                    :description (if entry (nth 2 entry)))))
          '("plan" "build" "auto"))))

(defun yeah-acp--mode-state (mode-id)
  "Return the state of the modes of a session in MODE-ID.
The state names the mode the session is in and every mode it may be in."
  (list :currentModeId mode-id
        :availableModes (yeah-acp--available-modes)))

(defun yeah-acp--mode-effect (mode request)
  "Return the effect the mode MODE gives for REQUEST.
The mode is a permission profile: `plan' denies the tools that change the
world, and every other profile leaves the question to the person.  A mode
that the kernel does not know decides nothing."
  (let ((rules (yeah-perm-profile (or mode yeah-acp--default-mode))))
    (if rules
        (yeah-perm-effect (plist-get request :action)
                          (plist-get request :resource)
                          rules)
      'ask)))

(defun yeah-acp--mode-denies-p (mode request)
  "Return non-nil when the mode MODE forbids REQUEST.
The mode of a session is the decision of the person and not a question to
the person: a mode that forbids an action refuses it without asking."
  (eq (yeah-acp--mode-effect mode request) 'deny))

(defun yeah-acp--mode-guidance (mode)
  "Return the text of the guidance for the mode MODE.
The guidance rides with the first prompt of a run: a model that hears
the rules of its mode before it acts does not spend the budget of the
refusals on the tools the mode forbids -- the live session of
2026-12-03 spent five refusals in plan mode in a hundred and ten
seconds, because the rules arrived only after every refusal."
  (let* ((name (or mode yeah-acp--default-mode))
         (rules (yeah-perm-profile name)))
    (when rules
      (format "The mode of this run is %s.  %s  The tools of looking: %s.  Plan the work with the todo tools.  Edit your own files and reports with the edit and write tools -- bash is for the commands no tool of the kernel covers.  The run ends through the finish tool: a report in words does not end it, the call of finish does."
              name
              (pcase name
                ("plan"
                 "Tools that change the world are denied in this mode: look, plan, and answer -- do not call them.")
                ("build"
                 "A step that changes the world asks the person for a decision.")
                (_
                 "The tools that change the world are allowed without a question."))
              (mapconcat #'identity (yeah-risk-analysis-tools) ", ")))))

(defun yeah-acp--session-identity (session)
  "Return the text that names SESSION to the model that lives in it.
The model is never told which session it is: the session of the evening
of 2026-12-03 tried to read its own journal, was refused, and adopted
the journal a leftover file in the root of the repository pointed at --
a whole turn of analysis went to a session the person did not ask
about.  The identity is one sentence: the id of the session and the path
of its journal, the two ends of every question about \"this session\"."
  (when-let* ((session session)
              (id (plist-get session :id))
              (path (plist-get session :path)))
    (format "This run is session %s; its journal is %s; journal-query without a path reads it."
            id path)))

(defun yeah-acp--session-mode (session-id)
  "Return the mode of SESSION-ID."
  (let ((state (yeah-acp--session-state session-id)))
    (or (plist-get state :mode) yeah-acp--default-mode)))

(defconst yeah-acp--model-option-id yeah-acp-model-option-id
  "The id of the configuration option of the model.
The id lives in the vocabulary the ACP sides of Yeah share.")

(defconst yeah-acp--workspace-option-id "workspaceTrust"
  "The id of the workspace-trust configuration option.
ACP spells the option as a boolean: on means Build asks once for work in
the session directory; off restores the old per-call questions.")

(defun yeah-acp--session-model (state)
  "Return the name of the model of STATE's session.
The model the client chose for the session comes first, and the model of
the service comes next: a session that nobody gave a model runs on the
model the transport would use."
  (or (plist-get state :model) (yeah-model-default)))

(defun yeah-acp--model-option (model)
  "Return the configuration option of the model, with MODEL in it.
The option is a choice: it names every model a session may run on, and the
one the session runs on now.  The options travel as a vector, because a list
of objects does not serialize and the wire of ACP carries an array."
  (list :id yeah-acp--model-option-id
        :name "Model"
        :category "model"
        :type "select"
        :currentValue model
        :options (apply #'vector
                        (mapcar (lambda (name) (list :value name :name name))
                                (yeah-model-names)))))

(defun yeah-acp--refuse-config-option (state reason)
  "Publish the factual options of STATE, then refuse with REASON.
The refusal alone tells the client that its word was not taken; the
update tells it what stands instead.  The report of 2026-12-26: a
client that asked for a model that no session may run on kept the
wrong name on its screen, because nothing on the wire named the model
the session really runs on -- gptel showed the actual model, and yeah
did not.  The update is the road of the truth, and the refusal stays
a refusal: no silent success, no stale name left in the client."
  (yeah-acp--send-update
   (plist-get state :id)
   (list :sessionUpdate "config_option_update"
         :configOptions (yeah-acp--config-options
                         (yeah-acp--session-model state) state))
   (yeah-acp--output-for state))
  (signal 'user-error (list reason)))

(defun yeah-acp--workspace-trust-option (state)
  "Return the workspace-trust option of session STATE."
  (list :id yeah-acp--workspace-option-id
        :name "Workspace trust"
        :category "permissions"
        :type "boolean"
        :currentValue (yeah-acp--workspace-trust-p state)))

(defun yeah-acp--workspace-trust-p (state)
  "Return non-nil when Build trusts one grant for the workspace of STATE.
The legacy sessions that were opened in the short-lived Workspace mode
keep that meaning: their journal says workspace, and Build plus trust is
the behaviour they had."
  (or (equal (plist-get state :mode) "workspace")
      (not (eq (plist-get state :workspace-trust) :false))))

(defun yeah-acp--config-options (model &optional state)
  "Return the configuration options of a session on MODEL, given STATE.
The options travel as a vector: a list of objects does not serialize, and
the wire of ACP carries an array."
  (if state
      (vector (yeah-acp--model-option model)
              (yeah-acp--workspace-trust-option state))
    (vector (yeah-acp--model-option model))))

(defun yeah-acp--option-kind (answer)
  "Return the kind of the ACP option for ANSWER.
The kind stays inside the vocabulary of ACP: `allow_once', `allow_always'
and `reject_once'.  The scope of the answer travels in the option id and
not in the kind: the kind says what the answer does, and the option id
says how long it lives."
  (pcase (yeah-approval-reply-canonical answer)
    (:once "allow_once")
    (:reject "reject_once")
    (_ "allow_always")))

(defun yeah-acp--permission-options ()
  "Return the options of the question of a permission.
The question offers the four scopes of an answer and the refusal.  The
options are derived from the dictionary of the answers: the option id is
the wire name of the answer, and the name is the words the surfaces of
the kernel use for it."
  (vconcat
   (mapcar (lambda (answer)
             (list :optionId (yeah-approval-reply-on-wire
                              (yeah-approval-effect-of answer) answer)
                   :name (yeah-approval-label answer)
                   :kind (yeah-acp--option-kind answer)))
           (yeah-approval-reply-kinds))))

;;;; Asking the client

(defcustom yeah-acp-permission-timeout-seconds 600
  "Seconds a permission question may wait for the client.
The question rides the wire and the turn holds still until the client
answers -- and a client that died mid-answer holds the turn forever:
the clientless session of 2026-12-19 asked at 07:03:21 UTC and no
answer ever came.  When the bound passes, the question is denied by
the timeout -- denied, never allowed: an unanswered question permits
nothing.  A value of zero or less arms nothing, and the ask waits the
way it waited before the timeout existed."
  :type 'integer
  :group 'yeah-acp)

(defun yeah-acp--ask-client (session-id output request)
  "Ask the client of SESSION-ID about REQUEST and return the deferral.
OUTPUT carries the question to the client over the wire.
The question carries the four scopes of an answer -- once, session,
project and global -- and the refusal.  The scope travels in the option
id: the kind of the option stays inside the vocabulary of ACP.  The
question itself is kept, so that the answer reaches the turn that asked
and may be remembered."
	  (let* ((state (yeah-acp--session-state session-id))
	         (class (and state (yeah-acp--workspace-class state request)))
	         (trusted (and state (yeah-acp--workspace-trust-p state)
	                       (member (or (plist-get state :mode) yeah-acp--default-mode)
	                               '("workspace" "build"))))
	         (workspace (and trusted (eq class :inside)))
	         (workspace-shell (and trusted (eq class :shell)
	                               (equal (plist-get request :action) "bash")))
         (request-id (yeah-acp--fresh-id "perm"))
         (params (list :sessionId session-id
                       :toolCall (list :toolCallId request-id
                                       :title (format "%s on %s"
                                                      (plist-get request :action)
                                                      (plist-get request :resource))
                                       :rawInput
                                       (yeah-acp--jsonable-args
                                        (plist-get request :args)))
                       :options (yeah-acp--permission-options))))
	    (puthash request-id
	             (list :session-id session-id
	                   :action (plist-get request :action)
		                   :resource (plist-get request :resource)
		                   :args (plist-get request :args)
		                   :workspace workspace
		                   :workspace-shell workspace-shell)
	             yeah-acp--pending-permissions)
    ;; The watchdog of the question: a client that never answers must
    ;; not hold the turn forever (the clientless session of
    ;; 2026-12-19 asked at 07:03:21 UTC and hung until its process
    ;; was killed).  The seconds are captured at arm time, so the
    ;; denial names the bound that was armed, whatever the variable
    ;; reads when the timer fires.
    (let ((bound yeah-acp-permission-timeout-seconds))
      (when (> bound 0)
        (puthash request-id
                 (plist-put (gethash request-id yeah-acp--pending-permissions)
                            :timer
                            (run-at-time
                             bound nil
                             (lambda ()
                               (yeah-acp--deny-by-timeout
                                request-id
                                (format "no client answered within %d seconds; denied by the permission timeout"
                                        bound)))))
                 yeah-acp--pending-permissions)))
    (funcall output (json-serialize
                     (list :jsonrpc "2.0" :id request-id
                           :method "session/request_permission"
                           :params params)))
    (list :defer request-id)))

(defun yeah-acp--deny-by-timeout (request-id reason)
  "Deny the pending question REQUEST-ID that nobody answered in time.
REASON names the bound for the model.  The denial travels the same
road the client's refusal travels -- it is never remembered as a
rule, because nothing was permitted -- and a client answer that
arrives after the denial finds the table without its id and is
dropped quietly."
  (when-let* ((question (gethash request-id yeah-acp--pending-permissions)))
    (remhash request-id yeah-acp--pending-permissions)
    (let ((decision (list :effect :deny
                          :reply :reject
                          :timeout t
                          :reason reason)))
      (when-let* ((timer (plist-get question :timer)))
        (cancel-timer timer))
      (when-let* ((turn (yeah-acp--turn-waiting-for
                         (plist-get question :session-id) request-id)))
        (yeah-turn-resume-permission turn request-id decision)))))

(defconst yeah-acp--carrier 'session
  "The carrier of the rules an ACP session writes: the rules of this session.
The scope of that carrier is the scope of an answer of the session.")

(defun yeah-acp--client-answerer (session-id output)
  "Return the answerer of SESSION-ID that asks the client over OUTPUT.
The rules decide first; what they do not name is asked of the client as a
`session/request_permission', and the call waits for the answer.  A safe
read needs no question: it is allowed, and it says why.  The question
offers the four scopes of an answer and the refusal, and the answer that
comes back carries the scope it named."
  (lambda (request)
    (yeah-approval-scope-decision
     (let* ((action (plist-get request :action))
            (resource (plist-get request :resource))
            (effect (yeah-perm-effect action resource
                                      (yeah-acp--session-rules session-id))))
       (pcase effect
         ('allow (list :effect :allow :reply :once))
         ('deny (list :effect :deny :reply :reject
                      :reason (format "the rules deny %s on %s"
                                      action resource)))
         (_ (or (yeah-approval-no-question-decision request)
                (yeah-acp--ask-client session-id output request)))))
     yeah-acp--carrier)))

(defvar yeah-acp--counter 0
  "Monotonic counter for generated identifiers.")

(defun yeah-acp--request-client (request)
  "Return the id of the client that sent the session/new REQUEST.
The wire may carry it in `_meta' (the orchestrator names the agent it
serves), top level or inside the provider options the adapter copies
from the session config (`_paseo.providerOptions.yeah.agentId'); nil
when the wire carries none, and the environment of the launch answers
instead."
  (let* ((meta (plist-get request :_meta))
         (paseo (plist-get meta :_paseo))
         (options (plist-get paseo :providerOptions))
         (yeah (plist-get options :yeah)))
    ;; The provider options, when the adapter copied them, are
    ;; authoritative: the per-session copy names the agent this
    ;; session serves, and its silence means no client -- the
    ;; top-level field of the wire answers only for a session whose
    ;; wire carried no options at all.
    (if (plist-get paseo :providerOptions)
        (or (plist-get yeah :agentId) (plist-get yeah :agent_id))
      (or (plist-get meta :agentId) (plist-get meta :agent_id)
          (plist-get meta :clientId) (plist-get meta :client_id)))))

(defvar yeah-acp--transport nil
  "Optional model transport used by the ACP server.")

(defvar yeah-acp-default-transport nil
  "Model transport of the service when none is passed at start.
A service init file (`yeah-service-init-file') sets this; nil falls back
to the gptel transport of the service's own configuration.")

(defvar yeah-acp--answerer nil
  "Optional permission answerer used by the ACP server.")

(defvar yeah-acp--output-function #'yeah-acp--print-line
  "Function receiving one serialized JSON message per call.")

(defvar yeah-acp--output nil
  "Output function of the connection being served, or nil for standard output.
This variable is bound dynamically while a connection is served, so the
messages of one connection do not reach another one.")

;;;; Answerers: modes and the person

(defun yeah-acp--mode-allows (state request)
  "Return the decision of the mode of STATE for REQUEST without a question.
A standing refusal of the person still wins: the mode of the session is
the decision about the session, and the refusal of the person about a
tool is the decision about that tool."
  (let ((action (plist-get request :action))
        (resource (plist-get request :resource)))
    (if (eq (yeah-perm-effect action resource (yeah-perm-effective-rules)) 'deny)
        (list :effect :deny :reply :reject
              :reason (format "the standing permissions deny %s on %s"
                              action resource))
      ;; The allow of the mode carries :auto: nobody was asked, and the
      ;; turn journals it as one permission-auto record (wave i50).  The
      ;; live ACP session of 2026-12-10 (session-2-f0236e) wrote
      ;; seventy five pairs for allows no question reached -- the claim
      ;; of wave i47 held only for the kernel path, because this branch
      ;; returned the allow without the mark.
      (list :effect :allow :reply :once :auto t
            :reason (format "the %s mode allows %s without a question"
                            (or (plist-get state :mode) yeah-acp--default-mode)
                            action)))))

(defun yeah-acp--session-answerer (state)
  "Return the answerer of STATE: the client of the session over the wire.
The mode of the session decides first: a mode that forbids an action
refuses it without a question, and a mode that allows it allows it
without a question -- a mode is the decision of the person and not a
question to the person.  The rules of the session decide next; what
they do not name is asked of the client as a
`session/request_permission', and the call waits for the answer.  The
question is asked of the connection the session belongs to."
	  (lambda (request)
	    (let ((mode (plist-get state :mode)))
	      (cond
	       ((yeah-acp--mode-denies-p mode request)
        (list :effect :deny :reply :reject
              :reason (yeah-approval-refusal-reason
                       "mode"
                       (or mode yeah-acp--default-mode)
                       (plist-get request :action))))
	       ((eq (yeah-acp--mode-effect mode request) 'allow)
	        (yeah-acp--mode-allows state request))
	       ((and (yeah-acp--workspace-trust-p state)
	             (member (or mode yeah-acp--default-mode) '("workspace" "build")))
	        (yeah-acp--workspace-answerer state request))
	       (t
        (funcall (or yeah-acp--answerer
                     (yeah-acp--client-answerer (plist-get state :id)
                                                 (yeah-acp--output-for state)))
	                  request))))))

;;;; The workspace boundary

(defun yeah-acp--workspace-root (state)
  "Return the project root of the workspace session STATE."
  (file-truename (or (plist-get state :cwd) default-directory)))

(defun yeah-acp--workspace-shell-resource (state)
  "Return the resource name of one shell grant for the root of STATE.
The resource names the place where commands start, not a command string:
one answer for Bash in this workspace must allow the next Bash command
there as well."
  (concat "workspace:" (yeah-acp--workspace-root state)))

(defun yeah-acp--workspace-inside-p (state path)
  "Return non-nil when PATH names a file below the root of STATE.
A nil or empty PATH names no place outside the workspace: the tool
falls back to the session directory, and that directory is inside."
  (or (not (stringp path))
      (string-empty-p path)
      (file-in-directory-p (expand-file-name path (yeah-acp--workspace-root state))
                           (yeah-acp--workspace-root state))))

(defun yeah-acp--workspace-class (state request)
  "Return where REQUEST acts in the workspace mode of STATE.
`:shell' is the escape hatch to the whole machine: it always has its own
grant, even after the workspace itself was granted.  `:outside' is a
path below another root.  `:inside' is work below the root of the
session.  Everything else is treated as inside work unless a rule or a
person says otherwise."
  (let* ((action (plist-get request :action))
         (args (plist-get request :args))
         (named (yeah-tools-named-args action args))
         (directory (plist-get named :directory))
         (path (or (plist-get named :path) directory)))
    (cond
     ((member action '("bash" "job-cancel"))
      (if (and (stringp directory)
               (not (string-empty-p directory))
               (not (yeah-acp--workspace-inside-p state directory)))
          :outside
        :shell))
     ((equal action "delegate") :outside)
     ((and (stringp path) (not (string-empty-p path)))
      (if (yeah-acp--workspace-inside-p state path) :inside :outside))
     (t :inside))))

(defun yeah-acp--workspace-granted-p
    (session-id request &optional wildcard-only exact-only)
  "Return non-nil when the session rules allow REQUEST of SESSION-ID.
WILDCARD-ONLY asks only for the workspace-wide grant; otherwise an
exact rule of this request is enough as well."
  (let* ((rules (yeah-acp--session-rules session-id))
         (wildcard (eq (yeah-perm-effect "*" "*" rules) 'allow))
         (exact (seq-some
                 (lambda (rule)
                   (and (eq (plist-get rule :effect) 'allow)
                        (equal (plist-get rule :action)
                               (plist-get request :action))
                        (equal (plist-get rule :resource)
                               (plist-get request :resource))))
                 rules)))
    (cond
     (exact-only exact)
     (wildcard-only wildcard)
     (t (or wildcard exact)))))

(defun yeah-acp--workspace-shell-granted-p (state)
  "Return non-nil when session rules grant Bash in the root of STATE.
The grant is the workspace shell resource, not one exact command: one
answer for Bash there has to cover the next command there too."
  (let ((resource (yeah-acp--workspace-shell-resource state)))
    (seq-some
     (lambda (rule)
       (and (eq (plist-get rule :effect) 'allow)
            (equal (plist-get rule :action) "bash")
            (equal (plist-get rule :resource) resource)))
     (yeah-acp--session-rules (plist-get state :id)))))

(defun yeah-acp--workspace-answerer (state request)
  "Answer REQUEST in the workspace mode of STATE.
Inside work is allowed by one workspace-wide grant for the session,
project or user.  Work below another root and shell work are never
covered by that grant: the first asks separately, and the person may
answer once for this call, for the session, for the project or for the
user.  A safe read inside the workspace needs no question."
  (let* ((session-id (plist-get state :id))
         (class (yeah-acp--workspace-class state request))
         (ask (yeah-acp--client-answerer session-id (yeah-acp--output-for state))))
    (cond
	     ((eq class :shell)
	      (if (yeah-acp--workspace-shell-granted-p state)
	          ;; The grants answer without a question, so they carry :auto
	          ;; (wave i50): one permission-auto record answers for the pair.
	          (list :effect :allow :reply :once :auto t
	                :reason "the shell grant allows this command")
        (funcall ask request)))
     ((eq class :outside)
      (if (yeah-acp--workspace-granted-p session-id request nil t)
          (list :effect :allow :reply :once :auto t
                :reason "the outside grant allows this path")
        (funcall ask request)))
     ((yeah-acp--workspace-granted-p session-id request t)
      (list :effect :allow :reply :once :auto t
            :reason "the workspace grant allows this action"))
     (t
      (or (yeah-approval-no-question-decision request)
          (funcall ask request))))))

;;;; Session facts and wire plumbing

(defcustom yeah-acp-stream-reasoning t
  "Whether the thinking of the model reaches the client as it is written.
The road to the answer streams as `agent_thought_chunk' pieces, the way
the answers stream as message chunks: a person who watches the run sees
the thought while it is written, not one block after the request
settles.  The journal keeps the road once -- the settled records of
`reasoning' travel only as the suffix the stream did not carry, the
same discipline the answers keep (wave i83)."
  :type 'boolean
  :group 'yeah-acp)

(defcustom yeah-acp-stream-answers t
  "Whether the answers of the model reach the client as they are written.
A streamed answer arrives in chunks, and the client sees the words of the
model while it writes them; the run still hears one answer, when the
stream ends, and its journal keeps one record.  Set this to nil when a
provider answers its streams in shapes the adapter of gptel does not
promise: the answer then arrives as it always did, whole."
  :type 'boolean
  :group 'yeah-acp)

(defun yeah-acp--session-transport (state)
  "Return the transport of the session of STATE.
The transport of the service is the transport of every session, and the
model of the session is bound around the call of that transport: the model
in force is a property of the call, and two sessions that work at the same
time do not see each other's model.  The transport keeps its shape -- it
takes a prompt and a callback."
  (let ((base (or yeah-acp--transport yeah-acp-default-transport
                    (and (fboundp 'yeah-gptel-request) #'yeah-gptel-request))))
	  (if base
	        (lambda (prompt callback)
	          (let ((yeah-model--current
	                 ;; A run that fell back binds its own model: the owner
	                 ;; decided that a run the provider silenced is a failure
	                 ;; of the agent, and the fallback is the road that
	                 ;; serves the decision -- it holds for the rest of the
	                 ;; run, and the model of the session answers again only
	                 ;; for the runs that come after it.
	                 (or yeah-model--override
	                     (yeah-acp--session-model state)))
	                (streamed nil)
	                (flushed nil))
	        (let* ((user-callback callback)
	               (callback
	                (lambda (response &rest info)
	                  ;; The thinking streams as it is written (wave
	                  ;; i191): the deltas of the road reach the client
	                  ;; as thought chunks while the model writes them,
	                  ;; and the settled records the fold flushes later
	                  ;; travel only as the suffix the stream did not
	                  ;; carry -- the journal keeps the road once, and
	                  ;; so does the wire.
	                  (when (and yeah-acp-stream-reasoning
	                             (consp response)
	                             (eq (car response) 'reasoning)
	                             (stringp (cdr response)))
	                    (yeah-acp--send-reasoning-delta
	                     state (cdr response)))
	                  ;; The transport may answer with a response and
	                  ;; its info plist; the wrapper of the stream
	                  ;; forwards every argument it was given, or a
	                  ;; two-argument answer dies here (the resume
	                  ;; test of a restarted service, 2026-12-20).
	                  (apply user-callback response info))))
	            (if (eq base #'yeah-gptel-request)
	                (funcall base prompt callback
	                         :system (yeah-acp--session-system-prompt state)
	                         :stream (and yeah-acp-stream-answers t)
	                         :on-chunk
	                         (when yeah-acp-stream-answers
	                           (lambda (text)
	                             ;; The client sees the answer as the model
	                             ;; writes it.  The whole answer is also the
	                             ;; record the journal keeps, and the observer
	                             ;; does not repeat what the stream carried.
	                             ;; Wave i83 holds the head back: a provider
	                             ;; whose shape is degenerate writes one stray
	                             ;; token on the content channel (the live
	                             ;; session of 2026-12-11 carried `Ж' and `С'
	                             ;; that way), and a chunk that reaches the
	                             ;; client below the substance threshold is a
	                             ;; letter the person reads as an answer.  The
	                             ;; buffer flushes whole when the threshold is
	                             ;; crossed; the chunks after it pass as they
	                             ;; come.
	                             (setq streamed (concat streamed text))
	                             (plist-put state :streamed-answer streamed)
	                             (cond
	                              (flushed
	                               (yeah-acp--send-update
	                                (plist-get state :id)
	                                (yeah-acp--content-chunk
	                                 "agent_message_chunk" text)
	                                (yeah-acp--output-for state)))
	                              ((>= (length streamed)
	                                   yeah-turn-delivery-min-text-chars)
	                               (setq flushed t)
	                               (yeah-acp--send-update
	                                (plist-get state :id)
	                                (yeah-acp--content-chunk
	                                 "agent_message_chunk" streamed)
	                                (yeah-acp--output-for state)))))))
	              (funcall base prompt callback)))))
	  base)))

;; The conventions of a project are read by `yeah-disciplines' now: one
;; reader serves both prompt roads, and the old names stay loadable for
;; the code and the tests that name them.
(defvaralias 'yeah-acp-conventions-limit
  'yeah-disciplines-conventions-limit
  "The limit of the conventions of a project the model reads.")

(defalias 'yeah-acp--project-conventions 'yeah-disciplines-conventions
  "The conventions of the project at ROOT, as `yeah-disciplines' reads
them: one reader, two roads.")

(defconst yeah-acp--journal-discipline
  "A number or a claim about the session you are answering comes from the
journal of that session: verify it with the tool `journal-query' before you
write it.  A document may say the kernel behaves a way; the journal of the
run in front of you is the evidence of what the run actually did -- the
live session of 2026-12-10 quoted a cleaned journal from a claim while its
own journal held eighty pairs of permission records."
  "The discipline of numbers the model states about its own session.
The claim of wave i48 made the discipline a rule of the waves; this text
makes it a habit of every session, told before the first word.")

;; The old name stays loadable for the code and the tests that name it,
;; but the text lives once, in `yeah-disciplines': a discipline that
;; lives twice drifts twice, and the language clause of the answer
;; follows the setting of the person from that one source (wave i299).
(defalias 'yeah-acp--answer-discipline 'yeah-discipline-answer)

(defconst yeah-acp--question-discipline
  "One question, one call.  When a call of this run already answered the
question, read its result again instead of asking the provider: the answer
is in your context, and a repeat of the question is a repeat of the cost.
Calls that do not depend on each other travel in one block; a question
that needs three commands asks them once, not one command at a time.  The
live run of 2026-12-11 asked fifty-three requests for a release that five
had answered -- `git log v0.11.0..HEAD' five times, the format of the tag
four times -- and the person interrupted it before it acted."
  "The discipline of the questions the model asks the provider.
The cost of a run is not only the tokens of the calls; it is the
roundtrips between them, and the thinking the model pays between a
question it already holds and the answer it already received.  A model
that re-asks pays twice: once for the call and once for the thinking
that decided to ask again.")

(defconst yeah-acp--self-discipline-template
  "You run inside the Yeah harness; learn its rules here instead of from refusals at a price.

The answer travels one channel: the text of your message. Your
thinking is the road; a `say' note is a progress note; the summary
of `finish' is a report of the run. When the budget nudge arrives,
write the answer as your message text first, then call `finish' -- a
finish that travels beside other tool calls is not exempt. After the budget warning: `handoff' or `finish', never another tool. A message shorter than %d characters is dropped as a stray fragment; the
kernel's last-resort delivery from thinking may carry planning
words, so never rely on it. A refusal is a command: its text names
the one reaction. When the person reports that thinking leaked into
the answer, do not answer that report from thinking first: write the
corrected answer as message text immediately, then use tools if they
are truly needed. Your body is stamped in the journal (`kernel'
records); the loaded Emacs, the installed copy and the repository
can differ -- say which one you mean. After a service death recover with `journal-query' (`runs', `exits') and continue the work; do not restart it."
  "The self-knowledge of the model the kernel owes it before the first word.
The block names the rules the live session of 2026-12-13
\\(session-2-885f36\\) paid for with lost answers and dead services; the
number of the stray threshold is filled when the prompt is built from
the defcustom of the turn, so the prompt never names a number the
machine no longer keeps.")

(defalias 'yeah-acp--self-discipline-text 'yeah-discipline-self-text
  "The self-discipline block now lives in `yeah-disciplines'; this
alias keeps the old name loadable for code and controls that name it.")

(defalias 'yeah-acp--disciplines-text 'yeah-disciplines-text
  "The discipline blocks now live in `yeah-disciplines'; this alias
keeps the old name loadable for code and controls that name it.")

(defun yeah-acp--session-system-prompt (state)
  "Return the model system prompt for the session STATE.
The model is told where the session lives, because a model that does not
know its directory guesses -- and a guess may walk through every project
under the parent directory.  The model is told the mode of its session
too: a mode that the client changed mid-session is a fact the model
cannot learn from refusals alone, and a model that guesses its mode
loses a turn to the guess."
  (concat yeah-discipline-delivery-opening
          yeah-gptel-prelude
          (format "\nYou are working in the directory %s.\nStay inside this directory unless the person explicitly asks for another place.\n"
                  (yeah-acp--workspace-root state))
	  (let ((mode (or (plist-get state :mode) yeah-acp--default-mode)))
	    (format "\nThe session is in %s mode. %s\n"
		    mode
                    (pcase mode
                      ("plan"
                       "The plan mode refuses every tool that changes the world: look and reason, then finish with a plan. Do not probe mutating tools and do not look for a way to switch the mode -- the client of the session owns the mode.")
                      ("build"
                       "The build mode allows edits and commands inside the session directory: make the change and verify it.")
		      (_
		       "The auto mode allows every tool without a question: work and verify."))))
	  (let ((model-line (yeah-disciplines-model-line
			     (yeah-acp--session-model state))))
	    (if model-line (format "\n%s\n" model-line) ""))
	  (format "\n%s\n" (yeah-acp--disciplines-text))
          (let ((catalog (yeah-skill-catalog (yeah-acp--workspace-root state))))
            (if (and (stringp catalog) (> (length catalog) 0))
                (format "\n%s\n" catalog)
              ""))
          ;; The conventions of the project are the rules of the person who
          ;; owns it: a model that has them follows them from its first word,
          ;; and a model that does not have them breaks them and learns them
          ;; from refusals.  The agents of the market read the conventions
          ;; file of the project, and this is the file of this one.
          (let ((conventions (yeah-disciplines-conventions
                              (yeah-acp--workspace-root state))))
            (if (stringp conventions)
                (format "\nThe conventions of the project (AGENTS.md):\n%s\n"
                        conventions)
              ""))
          ;; The tree of the project is the map of the project: a model that
          ;; has it does not walk the project to find out what is in it.
          (let ((tree (yeah-digest-tree-text (yeah-acp--workspace-root state))))
            (if (stringp tree)
                (format "\nThe files of the project you are working in:\n%s\nThe tree is a map, not a task: read the files it names.\n"
                        tree)
              ""))))

(defun yeah-acp--make-control (state)
  "Return the controller of STATE.
The controller owns the turn of the session and its persistent pending
queue: the wire and the attached path share one queue, one set of journal
events and one set of semantics.  The transport and the answerer are the
service's, and the working directory travels with every input.

The tools of the session travel with it too: the tools of the MCP servers
the client named belong to the runs of this session and to no other run.
The frozen configuration names the servers, and only their names: the
command of a server and its environment may hold secrets, and a secret is
never written into the log."
  (yeah-control-new (plist-get state :session)
                    (yeah-acp--session-transport state)
                    (yeah-acp--session-answerer state)
                    nil nil
                    (list :cwd (plist-get state :cwd)
                          :mcp-servers (plist-get state :mcp-servers))
                    (plist-get state :mcp-tools)
                    (lambda ()
                      (concat
                       (yeah-acp--mode-guidance
                        (plist-get state :mode))
                       (yeah-acp--session-identity
                        (plist-get state :session))))))

(defun yeah-acp-version ()
  "Return the ACP protocol version spoken by Yeah."
  yeah-acp-protocol-version)

(defun yeah-acp--print-line (text)
  "Write TEXT and a newline to standard output.
The bytes of a serialized message are UTF-8, and they are written as
they are: `yeah-wire-print-line' knows how."
  (yeah-wire-print-line text))

(defun yeah-acp--emit (object)
  "Serialize OBJECT and pass it to the output function of this connection."
  (funcall (or yeah-acp--output yeah-acp--output-function
               #'yeah-acp--print-line)
           (json-serialize object)))

(defun yeah-acp--response (id result)
  "Return a JSON-RPC response string for ID and RESULT."
  (json-serialize (list :jsonrpc "2.0" :id id :result result)))

(defun yeah-acp--error (id code message)
  "Return a JSON-RPC error response string for ID, CODE and MESSAGE."
  (json-serialize
   (list :jsonrpc "2.0" :id id
         :error (list :code code :message message))))

(defun yeah-acp--fresh-id (prefix)
  "Return a fresh id beginning with PREFIX."
  (setq yeah-acp--counter (1+ yeah-acp--counter))
  (format "%s-%d-%x" prefix yeah-acp--counter (random #x1000000)))

(defun yeah-acp--session-state (session-id &optional required)
  "Return the ACP state for SESSION-ID; REQUIRED asks for an error when missing."
  (let ((state (gethash session-id yeah-acp--sessions)))
    (when (and required (null state))
      (signal 'user-error
              (list (format "unknown ACP session: %s" session-id))))
    state))

(defun yeah-acp--find-session-journal (session-id)
  "Return the path of the journal of SESSION-ID, or nil.
A service that was restarted holds no sessions in memory, and the person
still asks about the session they had: the journal of the project catalog
is where the session lives on.  The id of a session is unique across the
catalogs of the data home, so the first journal that carries it is the
session."
  (let* ((pattern (expand-file-name
                   (format "projects/*/sessions/%s.jsonl" session-id)
                   yeah-data-home))
         (journals (ignore-errors (file-expand-wildcards pattern))))
    (car journals)))

(defun yeah-acp--rehydrate-session (session-id)
  "Return the state of SESSION-ID, rehydrated from its journal, or nil.
A service that was restarted holds no sessions in memory: the journals of
the project remain, and the session the person still asks about continues
from its journal instead of dying with the process that served it -- the
thread of the session of 2026-12-03 evening was marked errored because
the service that served it had been stopped, although its run had been
completed for seven minutes.  The cwd of the session travels in its
header, so the tools of the resumed session run where the session ran.
The MCP servers of the client are not reconnected here: a resumed session
starts without them until the client opens the session again."
  (when-let* ((journal (yeah-acp--find-session-journal session-id))
              (sessions-dir (file-name-directory journal))
              (root (file-name-as-directory
                     (expand-file-name ".." (directory-file-name sessions-dir))))
              (session (yeah-session-open session-id root))
              (cwd (plist-get session :cwd))
              (state (yeah-acp--register-session session cwd)))
    (plist-put state :mode
               (or (yeah-acp--journal-mode session) yeah-acp--default-mode))
    (plist-put state :model (yeah-acp--journal-model session))
    state))

;;;; Initialize and capabilities

(defun yeah-acp-initialize (handshake)
  "Negotiate an ACP HANDSHAKE and return agent capabilities."
  (unless (and (listp handshake)
               (integerp (plist-get handshake :protocolVersion)))
    (signal 'user-error
            (list "initialize: protocolVersion must be an integer")))
  (yeah-acp--remember-capabilities handshake)
  (list :protocolVersion yeah-acp-protocol-version
        :agentInfo (list :name yeah-acp--agent-name
                         :version yeah-acp--agent-version)
        :agentCapabilities
        (list :loadSession t
              :promptCapabilities (list :image :false
                                        :audio :false
                                        :embeddedContext :false)
              :mcpCapabilities (list :http t :sse :false)
              ;; `session/close' is a part of ACP: the client asks the agent
              ;; to close the session, and the agent says it did.
              :sessionCapabilities (list :close (list)))))

(defun yeah-acp--remember-capabilities (handshake)
  "Remember the client capabilities of HANDSHAKE for the current connection.
What the client announced is what it understands of the wire: Yeah's own
events travel to the clients that asked for them and to nobody else."
  (puthash yeah-acp--connection
           (plist-get handshake :clientCapabilities)
           yeah-acp--client-capabilities))

(defun yeah-acp--meta-capability-p (state capability)
  "Return non-nil when the client of STATE announced CAPABILITY in its `_meta'.
What the client announced is what it understands of the wire: Yeah's own
events travel to the clients that asked for them and to nobody else."
  (let* ((capabilities (gethash (plist-get state :connection)
                                yeah-acp--client-capabilities))
         (meta (and (listp capabilities) (plist-get capabilities :_meta))))
    (and (listp meta)
         (eq t (plist-get meta capability)))))

(defun yeah-acp--queue-events-p (state)
  "Return non-nil when the client of STATE asked for Yeah's queue events.
The queue events are Yeah's own vocabulary, not the vocabulary of ACP: a
client that does not know them refuses the whole update.  A client asks
for them in the `_meta' of the capabilities it announced."
  (yeah-acp--meta-capability-p state yeah-acp-queue-events-capability))

(defun yeah-acp--outcome-events-p (state)
  "Return non-nil when the client of STATE asked for the outcome of a run.
The outcome of a run is Yeah's own vocabulary, not the vocabulary of ACP: a
client that does not know it refuses the whole update.  A client asks for it
in the `_meta' of the capabilities it announced."
  (yeah-acp--meta-capability-p state yeah-acp-outcome-capability))

(defun yeah-acp--validate-session-request (request &optional load)
  "Validate a session/new or session/load REQUEST.  LOAD names its shape."
  (unless (listp request)
    (signal 'user-error (list "session request must be an object")))
  (when load
    (unless (stringp (plist-get request :sessionId))
      (signal 'user-error (list "session/load needs sessionId"))))
  (unless (and (stringp (plist-get request :cwd))
               (file-name-absolute-p (plist-get request :cwd)))
    (signal 'user-error (list "session request needs an absolute cwd")))
  (unless (or (null (plist-get request :mcpServers))
              (eq (plist-get request :mcpServers) :null)
              (listp (plist-get request :mcpServers)))
    (signal 'user-error (list "mcpServers must be an array or null"))))

;;;; Updates on the wire

(defun yeah-acp--send-update (session-id update &optional output)
  "Send a session/update notification for SESSION-ID and UPDATE.
OUTPUT receives the serialized message and defaults to standard output.
The update is made text before it is made JSON: a tool can hand back
bytes that are not text, the journal sanitizes what it writes and falls
back to a stand-in for what it cannot, and the wire must not die on
what the journal already survived.  Every string of the update that
holds a raw byte becomes valid UTF-8 here, so a result that carries
bytes reaches the client as text and the run goes on -- the live
session of 2026-12-10 (session-2-4ac805) ended a whole run on a
`json-value-p' this layer would have answered with a line."
  (funcall (or output yeah-acp--output-function #'yeah-acp--print-line)
           (json-serialize
            (list :jsonrpc "2.0"
                  :method "session/update"
                  :params (list :sessionId session-id
                                ;; The wire carries the wall clock of every
                                ;; update: the owner decided on 2026-12-17
                                ;; that the client may show when a chunk
                                ;; arrived without asking the journal.  A
                                ;; client that ignores the unknown field is
                                ;; unaffected -- the extension is additive.
                                :timestamp
                                (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t)
                                :update (yeah-text-value-valid update))))))

(defun yeah-acp--content-chunk (kind text)
  "Return an ACP content chunk of KIND containing TEXT.
The content of an ACP chunk is one content block, not an array of them:
the protocol says so, and a client that checks the wire refuses a chunk
that carries an array."
  (list :sessionUpdate kind
        :content (list :type "text" :text (or text ""))))

(defun yeah-acp--tool-input (args)
  "Return ARGS as a JSON value for the wire.
The journal holds the arguments of a call in their printed form, because the
journal is a log of what happened and not a place for structured data.  A
client that shows the call wants the values themselves, so the printed form
is read back into them.

The arguments come from the model, so the printed form is read as data and
not as code: a form that the reader would evaluate is not read at all, and
the printed form travels to the client as it is."
  (if (stringp args)
      (condition-case nil
          (if (string-match-p "#\\." args)
              args
            (let ((value (car (read-from-string args))))
              (cond
               ((and (listp value) (proper-list-p value))
                (apply #'vector (mapcar #'yeah-result-json-safe value)))
               ((vectorp value) value)
               (t (format "%S" value)))))
        (error args))
    args))

(defun yeah-acp--tool-arguments (fields)
  "Return the arguments of the call in FIELDS as a value for the wire.
FIELDS are the fields of the record of the request of a tool.  The record
carries the arguments under the names the tool declared, and the wire
carries them under those names: a client that looks for `path' or
`old_str' finds them.

A record written before the kernel named the arguments holds the printed
form of them only, and the wire falls back to the values in the order they
came."
  (let ((named (plist-get fields :named_args)))
    (if named
        named
      (yeah-acp--tool-input (plist-get fields :args)))))

(defconst yeah-acp--title-limit 80
  "The width of the human title of a tool call on the wire.
A client renders the title as the caption of the call, and a caption
of a command that never ends is a caption nobody reads.")

(defun yeah-acp--tool-arg (arguments key index)
  "Return the value of KEY in named ARGUMENTS, or of the INDEXth positional.
The arguments of a call travel named when the tool declared the names,
and positional when it did not; both shapes answer the same question,
and a title reads whichever of them the call carries."
  (or (and (listp arguments) (plist-get arguments key))
      (and (vectorp arguments) (< index (length arguments))
           (aref arguments index))))

(defun yeah-acp--title-shorten (text)
  "Return TEXT on one line within `yeah-acp--title-limit' columns."
  (when (stringp text)
    (let ((one (replace-regexp-in-string "[\n\t\r]+" " " text)))
      (if (> (length one) yeah-acp--title-limit)
          (concat (substring one 0 (1- yeah-acp--title-limit)) "…")
        one))))

(defun yeah-acp--tool-title (name arguments)
  "Return the human title of the call of NAME with ARGUMENTS.
The title is the caption the client shows for the call: the command,
the path or the pattern of the call, and not only the name of the
tool, for the person to see what the run is doing while it does it."
  (let ((arg (lambda (key index) (yeah-acp--tool-arg arguments key index)))
        (short (lambda (text) (yeah-acp--title-shorten text))))
    (or (funcall short
                 (pcase name
          ("bash"
           (let ((command (funcall arg :command 0)))
             (and command (format "bash: %s" command))))
          ("read"
           (let ((path (funcall arg :path 0))
                 (offset (funcall arg :offset 1))
                 (limit (funcall arg :limit 2)))
             (when path
               (concat "read: " path
                       (if offset
                           (format " (from %s%s)" offset
                                   (if limit (format ", %s lines" limit) ""))
                         "")))))
          ("grep"
           (let ((pattern (funcall arg :pattern 0))
                 (directory (funcall arg :directory 1)))
             (when pattern
               (format "grep: %s%s"
                       pattern
                       (if directory (format " in %s" directory) "")))))
          ("glob"
           (let ((pattern (funcall arg :pattern 0))
                 (directory (funcall arg :directory 1)))
             (when pattern
               (format "glob: %s%s"
                       pattern (if directory (format " in %s" directory) "")))))
          ((or "edit" "write")
           (let ((path (funcall arg :path 0)))
             (and path (concat name ": " path))))
          ("journal-query"
           (let ((kind (funcall arg :type 1))
                 (last (funcall arg :last 3)))
             (format "journal-query: %s%s"
                     (if (and kind (not (equal kind ""))) kind "records")
                     (if last (format ", last %s" last) ""))))
          ("job-read"
           (let ((job (funcall arg :job 0))
                 (start (funcall arg :start 1)))
             (when job
               (format "job-read: %s%s" job
                       (if start (format " (from %s)" start) "")))))
          ((or "todo_add" "todo_update")
           (let ((text (funcall arg :text 0))
                 (id (funcall arg :id 0))
                 (status (funcall arg :status 1)))
             (cond (text (concat "todo: " (funcall short text)))
                   (id (format "todo: %s%s" id
                               (if status (format " → %s" status) ""))))))
          ("skill"
           (let ((text (funcall arg :text 0)))
             (and text (concat "skill: " text))))))
        name)))

(defun yeah-acp--tool-call (tool-call-id name kind status &optional input result)
  "Return the ACP update of the kind STATUS names for TOOL-CALL-ID.
NAME is the name of the tool and KIND is its kind: a client renders the
call of a tool by its kind, and the kind of a call is a fact of the tool
and not a guess of its name.  INPUT is what the tool was called with and
RESULT is what it returned.  The protocol has a field for each of them, and
a client that shows the call of a tool shows them: a call without its input
is a name."
  (if (eq status 'started)
      (let ((update (list :sessionUpdate "tool_call"
                           :toolCallId tool-call-id
                           :title (or (yeah-acp--tool-title name input) name)
                           :status "pending")))
        (when (stringp kind)
          (plist-put update :kind kind))
        (when input
          (plist-put update :rawInput input))
        update)
    (let ((update (list :sessionUpdate "tool_call_update"
                         :toolCallId tool-call-id
                         :status (if (eq status 'failed) "failed" "completed")
                         :content (vector (list :type "text"
                                                :text (or result ""))))))
      (when (stringp kind)
        (plist-put update :kind kind))
      (when result
        (plist-put update :rawOutput result))
      update)))

(defun yeah-acp--input-update (kind fields)
  "Return an ACP update of KIND for a queue event with FIELDS.
The update names the input, its kind, the words the person wrote and, for a
withdrawal, the reason the input left the queue.  A field the event does not
carry is left out of the update."
  (let ((update (list :sessionUpdate kind)))
    (when-let* ((input-id (plist-get fields :input_id)))
      (plist-put update :inputId input-id))
    (when-let* ((input-kind (or (plist-get fields :input_kind)
                                (plist-get fields :kind))))
      (plist-put update :inputKind input-kind))
    (when-let* ((prompt (plist-get fields :prompt)))
      (plist-put update :content (vector (list :type "text" :text prompt))))
    (when-let* ((reason (plist-get fields :reason)))
      (plist-put update :reason reason))
    update))

(defun yeah-acp--delivered-words-p (records)
  "Return non-nil when RECORDS hold words the person already received.
RECORDS are the records of the session in append order.  An
`assistant-message' of at least `yeah-turn-delivery-min-text-chars'
characters beside the finish of the same run is the answer the person
read; a note of the progress (wave i86) is part of the road and never
the answer.  The finish whose summary would ride behind it carries the
report of the run, not a second answer.  A journal that holds no such
record -- the model that answers only through the finish tool -- leaves
the summary as the answer, the channel of the last hope."
  (cl-some
   (lambda (record)
     (and (equal "assistant-message" (plist-get record :type))
          (not (plist-get record :progress))
          (stringp (plist-get record :payload))
          (>= (length (plist-get record :payload))
              yeah-turn-delivery-min-text-chars)))
   records))

(defun yeah-acp--assistant-message-update (payload streamed)
  "Return the message update for a settled PAYLOAD the stream may have carried.
STREAMED is the text the chunks already delivered (nil when the stream
delivered nothing).  An answer the stream carried whole does not repeat
unless it is too small to have travelled (wave i83); an answer the
stream carried partly travels as its remaining suffix -- a transcript
that reads the settled record on top of its own chunks three times (the
walk of 2026-12-18: donedone -- ...done -- ...) lies about how many
times the model spoke."
  (if (not (stringp streamed))
      (yeah-acp--content-chunk "agent_message_chunk" payload)
    (if (string-prefix-p streamed payload)
        (let ((rest (substring payload (length streamed))))
          (if (equal streamed payload)
              (unless (yeah-turn--substance-p payload)
                (yeah-acp--content-chunk "agent_message_chunk" payload))
            (yeah-acp--content-chunk "agent_message_chunk" rest)))
      (yeah-acp--content-chunk "agent_message_chunk" payload))))

(defun yeah-acp--update-for (type fields id &optional records queue-events)
  "Return the ACP update for the journal event TYPE with FIELDS, or nil.
ID names the record.  RECORDS names the projection of the session the
event belongs to, when the caller holds one: the finish of a run that
already delivered its words checks the road beside it against RECORDS.
QUEUE-EVENTS says that the client understands
Yeah's own queue events; a client that does not know them refuses the
whole update, so they travel only where they were asked for.  The
pending queue of a session is visible in the log: the events that move
an input in or out of the queue have their own kinds, so that the
editor learns the queue from the journal and keeps no state of its own."
  (pcase type
    ("user-message"
     (yeah-acp--content-chunk "user_message_chunk"
                              (plist-get fields :payload)))
    ("assistant-message"
     (yeah-acp--content-chunk "agent_message_chunk"
                              (plist-get fields :payload)))
    ("reasoning"
     ;; The road to the answer is visible too: ACP has a thought chunk, and
     ;; Paseo renders it as Thinking. The journal keeps the same bounded text.
     (yeah-acp--content-chunk "agent_thought_chunk"
                             (plist-get fields :payload)))
    ("request-started"
     ;; The wait of the provider is part of the visible run: a client that
     ;; sees no event between the prompt and the answer cannot tell a
     ;; model that thinks from a provider that never answers.  The live
     ;; turns of 2026-12-05 were silent for six minutes, and the person
     ;; cancelled them because silence was the only thing the wire said.
     (yeah-acp--content-chunk "agent_thought_chunk"
                              "waiting for the provider"))
    ("permission-auto"
     ;; The rules allowed and nobody was asked: the person still reads
     ;; what ran without them -- a transcript that cannot tell a check
     ;; from a guess cannot be trusted (the walk of 2026-12-18).  The
     ;; update travels only to a client that understands the extended
     ;; vocabulary, as the queue events do.
     (and queue-events
          (list :sessionUpdate "permission_auto"
                :action (plist-get fields :action)
                :resource (plist-get fields :resource)
                :effect (plist-get fields :effect))))
    ("usage-summary"
     ;; The cost of the run is part of the visible run: the status line
     ;; of the editor read "usage unknown" through a whole live session
     ;; (the walk of 2026-12-18) while the journal held every number.
     (and queue-events
          (list :sessionUpdate "usage"
                :input (plist-get fields :input)
                :output (plist-get fields :output)
                :model (plist-get fields :model))))
    ("finish"
     ;; The summary of a finish is the report the model writes about the
     ;; run, and the answer of the run travels its own road since waves
     ;; i75 and i110: as the assistant-message the model wrote, as the
     ;; words the kernel delivered from the final block of thinking, or
     ;; as the promoted summary the kernel journaled as the message of
     ;; the run (marked `from-summary').  The wire that carried the
     ;; answer owes no second copy of it: a summary the run ends beside
     ;; delivered words is the road of the run, not its answer, so it
     ;; stays off the message channel -- the person holds the answer,
     ;; and the report lives in the journal the replay reads.  The live
     ;; session session-2-e70a20 (2026-12-15) read the answer and the
     ;; report of the finish as two answers.  A run whose only words
     ;; live in the summary -- the model that answers through the finish
     ;; tool and wrote no message the journal holds -- keeps the old road:
     ;; the summary is the message, the channel of the last hope.
     (unless (or (plist-get fields :from-summary)
                 (and records (yeah-acp--delivered-words-p records)))
       (yeah-acp--content-chunk "agent_message_chunk"
                                (plist-get fields :summary))))
    ("tool-request"
     (yeah-acp--tool-call
      (or (plist-get fields :tool_call_id) id)
      (plist-get fields :tool)
      (plist-get fields :kind)
      'started
      (yeah-acp--tool-arguments fields)))
    ("tool-end"
     (yeah-acp--tool-call
      (or (plist-get fields :tool_call_id) id)
      (plist-get fields :tool)
      (plist-get fields :kind)
      (if (yeah-events-boolean-p (plist-get fields :ok))
          'completed
        'failed)
      nil
      (plist-get fields :payload)))
    ((and (guard queue-events) "input-queued")
     (yeah-acp--input-update "input_queued" fields))
    ((and (guard queue-events) "input-taken")
     (yeah-acp--input-update "input_taken" fields))
    ((and (guard queue-events) "input-recovered")
     (yeah-acp--input-update "input_recovered" fields))
    ((and (guard queue-events) "input-withdrawn")
     (yeah-acp--input-update "input_withdrawn" fields))
    ("session-mode"
     ;; The mode of a session is its state, and the journal is where the
     ;; state of a session lives: a client that opens a session again learns
     ;; the mode from the replay of the journal.
     (list :sessionUpdate "current_mode_update"
           :currentModeId (plist-get fields :mode)))
    ("session-model"
     ;; The model of a session is its state in the same way: the journal
     ;; names it, and the client learns it from the replay of the journal.
     (list :sessionUpdate "config_option_update"
	   :configOptions (yeah-acp--config-options
	                           (plist-get fields :model))))
    ("retry"
     ;; The silence of the provider is part of the visible run: the
     ;; journal records the retry, and a client that hears nothing
     ;; cannot tell a run that retries from a run that hung.  The live
     ;; turn of 2026-12-08 10:33 waited 240 seconds of silence, retried,
     ;; and the person watched a spinner the whole time with no word of
     ;; what was happening to the run.
     (yeah-acp--content-chunk
      "agent_message_chunk"
      (format "the provider was silent (%s); the run tries again"
              (or (plist-get fields :payload) "no answer"))))
    (_ nil)))

(defconst yeah-acp--outcome-types '("nudge" "unfinished" "error")
  "The events of the journal that tell how a run ended.
The tokens a run spent are not here: they travel as `usage_update', which is
a part of ACP, and the client of the orchestrator counts them itself.")

;;;; Outcome and usage

(defun yeah-acp--send-outcome (state type fields)
  "Send the outcome event TYPE with FIELDS to the client of STATE.
The outcome of a run is Yeah's own vocabulary: it travels to the clients that
asked for it and to nobody else.  The method of the notification is not a
method of ACP, and the orchestrator learns the outcome through the plugin
that translates it."
  (when (and (member type yeah-acp--outcome-types)
             (yeah-acp--outcome-events-p state))
    (funcall (yeah-acp--output-for state)
             (json-serialize
              (list :jsonrpc "2.0"
                    :method yeah-acp-outcome-method
                    :params (append (list :sessionId (plist-get state :id)
                                          :outcome type)
                                    fields))))))

(defun yeah-acp--send-usage (state session)
  "Send the context usage of SESSION to the client of STATE.
`usage_update' is a part of ACP, and the client of the orchestrator draws
the bar of the context from it.  The update carries the load of the window
the model reads: `used' is the measure of the context -- the bounded window
of the transcript, floored by the report of the last request of the
provider -- and never the sum of the tokens the run has spent, which grows
with the run and says nothing about the window.  `size' is the budget the
kernel enforces and not the window of the model: the kernel does not know
the window of the provider, does not guess it, and names its own budget
instead of pretending.

The update travels only to the clients that asked for the outcome of a run:
the kind of the update is marked as unstable in ACP, and a client built on an
older schema refuses the whole update it does not know."
  (when (yeah-acp--outcome-events-p state)
    (let ((used (yeah-context-size (yeah-context-project session))))
      (yeah-acp--send-update
       (plist-get state :id)
       (list :sessionUpdate "usage_update"
             :used used
             :size yeah-context-default-budget)
       (yeah-acp--output-for state)))))

(defun yeah-acp--usage-events-p (state)
  "Return non-nil when the client of STATE asked for the tokens of a turn.
The tokens of a turn are Yeah's own vocabulary, not the vocabulary of ACP: a
client that does not know them refuses the whole update.  A client asks for
them in the `_meta' of the capabilities it announced."
  (yeah-acp--meta-capability-p state yeah-acp-usage-capability))

(defun yeah-acp--thinking-events-p (state)
  "Return non-nil when the client of STATE asked for the thinking of a run.
The thinking is Yeah's own vocabulary, not the vocabulary of ACP: a client
that does not know it refuses the whole update.  A client asks for it in
the `_meta' of the capabilities it announced."
  (yeah-acp--meta-capability-p state yeah-acp-thinking-capability))

(defun yeah-acp--send-thinking (state thinking)
  "Send the thinking THINKING of the run to the client of STATE.
THINKING says whether the run is with the provider or at a tool: a client
that renders the run by its last tool call shows a read that ended long
ago while the model thinks, because the wire says nothing in between.  The
notification is the state and not the words: the reasoning itself travels
as `agent_thought_chunk', and this method only turns the state into the
row of the timeline of the orchestrator.

The notification travels only to the clients that asked for the thinking:
the method is not a method of ACP, and a client that does not know it
refuses the whole message."
  (when (yeah-acp--thinking-events-p state)
    (funcall (yeah-acp--output-for state)
             (json-serialize
              (list :jsonrpc "2.0"
                    :method yeah-acp-thinking-method
                    :params (list :sessionId (plist-get state :id)
                                  :state (if thinking "thinking" "ended")))))))

(defun yeah-acp--delivery-events-p (state)
  "Return non-nil when the client of STATE asked for the delivery notices.
The notice of an emergency delivery is Yeah's own vocabulary, not the
vocabulary of ACP: a client that does not know it refuses the whole
update.  A client asks for it in the `_meta' of the capabilities it
announced."
  (yeah-acp--meta-capability-p state yeah-acp-delivery-capability))

(defun yeah-acp--send-delivery (state road chars)
  "Send the notice of an emergency delivery to the client of STATE.
ROAD names the road the words travelled -- `from-thinking' or
`from-summary' -- and CHARS their length.  The delivered words travel
as `agent_message_chunk' beside this notice; the notice is the road,
not the text, and the person who reads it knows the answer was
recovered, not written.  The notification travels only to the clients
that asked for the delivery notices: the method is not a method of
ACP, and a client that does not know it refuses the whole message."
  (when (yeah-acp--delivery-events-p state)
    (funcall (yeah-acp--output-for state)
             (json-serialize
              (list :jsonrpc "2.0"
                    :method yeah-acp-delivery-method
                    :params (list :sessionId (plist-get state :id)
                                  :road road
                                  :chars chars))))))

(defun yeah-acp--send-reasoning-delta (state piece)
  "Send the reasoning PIECE of STATE's road as a live thought chunk.
The road the client already carried travels no second time: the unseen
part of PIECE rides the wire, and the seen part is remembered on STATE
so the settled records the fold flushes later can be held against it.
The first delta also cancels the wait marker: the wire spoke, and a
marker that names a wait nobody waits any more is a lie dressed as a
thought (wave i51)."
  (let* ((seen (or (plist-get state :streamed-reasoning) ""))
         (unseen (yeah-turn--reasoning-unseen seen piece)))
    (when (> (length unseen) 0)
      (plist-put state :streamed-reasoning (concat seen unseen))
      (when-let* ((timer (plist-get state :wait-marker-timer)))
        (cancel-timer timer)
        (plist-put state :wait-marker-timer nil))
      (yeah-acp--send-update
       (plist-get state :id)
       (yeah-acp--content-chunk "agent_thought_chunk" unseen)
       (yeah-acp--output-for state)))))

(defun yeah-acp--send-usage-of-turn (state fields)
  "Send the tokens of the turn to the client of STATE.
FIELDS are the fields of the journal record of the usage: the provider of the
model reported the tokens it spent, and the kernel does not count them itself.

The notification travels only to the clients that asked for the tokens of a
turn: the method of the notification is not a method of ACP, and a client that
does not know it refuses the whole message.  The client of the orchestrator
translates it into the number of tokens the orchestrator shows."
  (when (yeah-acp--usage-events-p state)
    (let ((input (plist-get fields :input))
          (output (plist-get fields :output)))
      (when (or (numberp input) (numberp output))
        (funcall (yeah-acp--output-for state)
                 (json-serialize
                  (list :jsonrpc "2.0"
                        :method yeah-acp-usage-method
                        :params (list :sessionId (plist-get state :id)
                                      :inputTokens (if (numberp input) input 0)
                                      :outputTokens (if (numberp output) output 0)))))))))

(defcustom yeah-acp-wait-marker-delay 3
  "How many seconds a request stays silent before the wire names the wait.
The live turns of 2026-12-05 were silent for six minutes, and the person
cancelled them because silence was the only thing the wire said: the
marker of the wait keeps that cure.  The live sessions of 2026-12-10
showed the other side of it -- the marker rode at the top of every
Thinking block, an English line of the kernel in front of the model's
own words, because the wire carries no way to replace a thought.  Since
wave i51 the marker yields to the first thought: a request that answers
within the delay never says the provider was waited for, and a request
that stays silent past the delay says it then.  A value of zero sends
the marker at once, the way the wire behaved before."
  :type 'integer
  :group 'yeah)

(defun yeah-acp--observe-event (state session type fields id)
  "Send the ACP update of TYPE for journal events of STATE's SESSION.
The records of SESSION name the road the run already travelled: the
finish that arrives behind delivered words reads them before it decides
whether its summary is a report or the answer."
  (when (eq session (plist-get state :session))
    (let ((records (and (fboundp 'yeah-session-project)
                        (ignore-errors (yeah-session-project session)))))
    ;; The thinking of the run is a state, not a transcript: the request
    ;; that began says the model is with the provider, and the tool that
    ;; was called, the answer that arrived and the end of the run say it
    ;; is not.  A retry ends the thinking of the request that died, and
    ;; the request that follows begins its own.
    (cond
     ((equal type "request-started")
      (yeah-acp--send-thinking state t))
     ((member type '("tool-request" "assistant-message" "finish"
                     "turn-end" "error" "retry"))
      (yeah-acp--send-thinking state nil)))    ;; The wait marker yields to the first thought: any journal event of
    ;; the request -- a reasoning delta, an answer, a tool call -- says
    ;; the wire spoke, and a marker that names a wait nobody waits any
    ;; more is a lie dressed as a thought.  The marker is bound by
    ;; `yeah-acp-wait-marker-delay': a provider that answers within the
    ;; delay is never named as waited for.
    (when-let* ((timer (plist-get state :wait-marker-timer)))
      (cancel-timer timer)
      (plist-put state :wait-marker-timer nil))
    (let ((update (yeah-acp--update-for type fields id records
                                         (yeah-acp--queue-events-p state))))
      ;; The stream already carried this answer to the client, chunk by
      ;; chunk: the record of the whole answer does not repeat it, and a
      ;; client that replays the journal still sees it once, whole.  A
      ;; short answer the stream held back (wave i83) was carried by no
      ;; chunk: the dedup lets it travel, and the record of it delivers
      ;; it when the request settles.
      (when (equal type "assistant-message")
        (let ((streamed (plist-get state :streamed-answer))
              (payload (plist-get fields :payload)))
          ;; The emergency delivery is named on the wire before its
          ;; words travel: the person reads the block beside the text
          ;; and knows the answer was recovered from a draft, not
          ;; written (wave i190).  The notice rides only to the
          ;; clients that asked for it.
          (when-let* ((road (cond
                             ((plist-get fields :from-thinking)
                              "from-thinking")
                             ((plist-get fields :from-summary)
                              "from-summary"))))
            (yeah-acp--send-delivery state road
                                     (length (or payload ""))))
          (when (and (stringp streamed)
                     (string-prefix-p streamed payload))
            (plist-put state :streamed-answer nil)
            (setq update
                  (yeah-acp--assistant-message-update payload streamed)))))
      (when (equal type "reasoning")
        ;; The thought the client watched being written travels no
        ;; second time: the settled record the fold flushed holds the
        ;; road the stream already carried, and only the unseen suffix
        ;; rides (wave i191).  A road the stream never touched -- a
        ;; provider that does not stream, a client of the old wire --
        ;; travels whole, exactly as it did before.
        (let* ((seen (or (plist-get state :streamed-reasoning) ""))
               (unseen (and (> (length seen) 0)
                            (stringp (plist-get fields :payload))
                            (yeah-turn--reasoning-unseen
                             seen (plist-get fields :payload)))))
          (when unseen
            (plist-put state :streamed-reasoning
                       (concat seen unseen))
            (setq update
                  (if (> (length unseen) 0)
                      (yeah-acp--content-chunk
                       "agent_thought_chunk" unseen)
                    nil)))))
      (if (and (equal type "request-started")
               (> (or yeah-acp-wait-marker-delay 0) 0))
          ;; The request began and nothing else was said: the marker of
          ;; the wait travels only if the wire stays silent past the
          ;; delay, so a model that thinks shows its own thought first
          ;; and never the English line of the kernel (wave i51).
          (plist-put state :wait-marker-timer
                     (run-at-time
                      yeah-acp-wait-marker-delay nil
                      (lambda ()
                        (plist-put state :wait-marker-timer nil)
                        (ignore-errors
                          (yeah-acp--send-update
                           (plist-get state :id)
                           (yeah-acp--content-chunk
                            "agent_thought_chunk"
                            "waiting for the provider")
                           (yeah-acp--output-for state))))))
        (when update
          (yeah-acp--send-update (plist-get state :id) update
                                 (yeah-acp--output-for state)))))
    ;; The outcome of the run: the orchestrator must see how the run ended
    ;; and not only that it ended.
    (when (equal "usage" type)
      (yeah-acp--send-usage state session)
      ;; The tokens of the turn: the orchestrator counts them, and the update
      ;; of the context above carries the size of the window and not them.
      (yeah-acp--send-usage-of-turn state fields))
    (yeah-acp--send-outcome state type fields))))

;;;; Replay and the life of a session

(defun yeah-acp--replay (state session)
  "Send the journal of STATE's SESSION as session/update notifications.
Return the number of records that were replayed.  The editor rebuilds its
transcript from them: the messages, the tool calls and the queue events of
the session, in the order the journal holds them."
  (let ((output (yeah-acp--output-for state))
        (queue-events (yeah-acp--queue-events-p state))
        (count 0))
    (dolist (record (yeah-session-records session))
      ;; A status event is not a transcript: the replay rebuilds what was
      ;; said, and the request that was being waited for is not part of it.
      (unless (equal "request-started" (plist-get record :type))
        (let ((update (yeah-acp--update-for
                       (plist-get record :type)
                       (yeah-session-record-fields record)
                       (plist-get record :id)
                       (yeah-session-project session)
                       queue-events)))
          (when update
            (yeah-acp--send-update (plist-get state :id) update output)
            (setq count (1+ count))))))
    count))

(defcustom yeah-acp-default-deadline-seconds 1800
  "The whole-run timeout of a prompt that arrives over ACP, in seconds.
A client that drives Yeah through ACP has nobody beside it: a run that
hangs -- a provider that never answers, a tool that waits for ever -- holds
the client and the service with it.  The deadline ends such a run, and the
journal says that the deadline was the reason.  A value of zero gives no
run a deadline.  The live run of 2026-12-01 ran for thirty-three minutes
and made four hundred and eighty-one calls of the tools; the deadline is
the backstop of a run that never ends, and the budget of the calls is the
measure of a run that works too long."
  :type 'integer
  :group 'yeah-acp)

(defcustom yeah-acp-orphan-sweep-min-idle-seconds 3600
  "Seconds of quiet after which a start sweeps an open turn.
A service that starts sweeps the journals of its project: a turn whose
journal carries no `turn-end' and whose file has not been written for
this long is the turn of a service that died -- a live service writes
every turn tick, so hours of quiet over an attached placement mean the
owner is gone.  The start appends a `turn-orphaned' record to such a
journal, so the reader does not read a dead turn as a running one.  A
value of zero or less disables the sweep."
  :type 'number
  :group 'yeah-acp)

(defun yeah-acp--session-never-used-p (lines)
  "Return non-nil when the journal of LINES never received input.
A session that was initialized and never prompted holds its header,
its kernel and its model -- and no record of a prompt: no
`input-queued', no `user-message' and no `turn-start'.  Its journal
is the shell of a client that left before it spoke, and no reader
should count it as a session that lives."
  (not (cl-some
        (lambda (line)
          (let ((record (yeah-session--parse-line line)))
            (and record
                 (member (plist-get record :type)
                         '("input-queued" "user-message" "turn-start")))))
        lines)))

(defun yeah-acp--sweep-orphaned-turns (&optional root)
  "Mark each open turn and each unused session of the journals of ROOT.
ROOT defaults to the sessions of `default-directory'.  For every
journal whose file has been quiet for more than
`yeah-acp-orphan-sweep-min-idle-seconds' and whose last turn carries
no `turn-end', the sweep appends a `turn-orphaned' record: a live
service writes every turn tick, so hours of quiet mean the owner is
gone, and the reader must not read the dead turn as a running one.
A journal whose last record is already terminal needs no word, and
a journal whose last turn is closed needs no word either: the last
record of a completed run is `usage-summary', which is not terminal,
and a sweep that marked it would write an orphan no turn owns.  The
sweep writes only when a turn is open, or when the journal never
received input at all: a session that was initialized and never used
is closed with a `session-orphaned' record, so the zombie of a client
that left before it spoke does not read as a session that lives.  The
sweep is idempotent: a journal it has marked ends with a terminal
record, and no second start writes again.  Returns the list of the
journals it marked."
  (when (and (numberp yeah-acp-orphan-sweep-min-idle-seconds)
             (> yeah-acp-orphan-sweep-min-idle-seconds 0))
    (let* ((base (expand-file-name (or root default-directory)))
           (dir (ignore-errors
                  (expand-file-name
                   "sessions"
                   (yeah-product-session-root base))))
           (marked nil))
      (when (and dir (file-directory-p dir))
        (dolist (file (directory-files dir t "\\.jsonl\\'"))
          (condition-case nil
              (let ((quiet-for (- (float-time)
                                  (float-time
                                   (file-attribute-modification-time
                                    (file-attributes file))))))
                (when (> quiet-for yeah-acp-orphan-sweep-min-idle-seconds)
                  (let* ((coding-system-for-read 'utf-8)
                         (text (with-temp-buffer
                                 (insert-file-contents file)
                                 (buffer-string)))
                         (lines (split-string text "\n" t))
                         (last (and lines (car (last lines))))
                         (record (and last (yeah-session--parse-line last)))
                         (type (and record (plist-get record :type))))
                   (when (and type
                              (not (member type
                                           yeah-session--terminal-types)))
                     (let ((orphan-turn
                            (yeah-session--last-unclosed-turn lines)))
                       (if orphan-turn
                           (progn
                             (yeah-session--write-line
                              file
                              (yeah-session--serialize
                               (list :type "turn-orphaned"
                                     :id (1+ (or (plist-get record :id) 0))
                                     :session_id (file-name-base file)
                                     :schema_version 1
                                     :timestamp
                                     (format-time-string "%Y-%m-%dT%H:%M:%S%z")
                                     :turn_id orphan-turn
                                     :last-type type
                                     :last-ts (plist-get record :timestamp)
                                     :reason
                                     "orphaned: the service that owned this \
turn died; recorded by the sweep of the next service on start")))
                             (push file marked))
                         (when (yeah-acp--session-never-used-p lines)
                           (yeah-session--write-line
                            file
                            (yeah-session--serialize
                             (list :type "session-orphaned"
                                   :id (1+ (or (plist-get record :id) 0))
                                   :session_id (file-name-base file)
                                   :schema_version 1
                                   :timestamp
                                   (format-time-string "%Y-%m-%dT%H:%M:%S%z")
                                   :last-type type
                                   :last-ts (plist-get record :timestamp)
                                   :reason
                                   "the session was initialized and never \
used; recorded by the sweep of the next service on start")))
                           (push file marked))))))))
            (error nil))))
      (nreverse marked))))

(defun yeah-acp--frozen ()
  "Return the frozen configuration of a prompt that arrives over ACP."
  (when (and (numberp yeah-acp-default-deadline-seconds)
             (> yeah-acp-default-deadline-seconds 0))
    (list :deadline-seconds yeah-acp-default-deadline-seconds)))

(defun yeah-acp--output-for (state)
  "Return the output function of STATE: its connection's, or the global one."
  (or (plist-get state :output) yeah-acp--output-function
      #'yeah-acp--print-line))

(defun yeah-acp--register-session (session cwd &optional tools servers)
  "Register SESSION for ACP with CWD and return its state plist.
TOOLS are the tools the session offers to the client.
SERVERS are the MCP servers of the session.
The state carries the output function of the connection the session was
created on, so its notifications reach that connection; when the session
was created without a connection the current output function is used.
The state also carries the rules the client remembered for this session:
a decision of the client is remembered here and in no other session.
The state carries the model the client chose for this session, the tools
of the MCP servers the client named, and the controller of the session:
its turn and its queue."
  (yeah-acp--write-kernel session)
  (let* ((id (plist-get session :id))
         (previous (gethash id yeah-acp--sessions))
         (state (list :id id :session session :cwd cwd :listener nil
                      :output yeah-acp--output
                      :connection yeah-acp--connection
                     :model nil
                      :workspace-trust t
                      :rules nil
                      :mcp-tools tools
                      :mcp-servers servers))
         (listener (lambda (observed-session type fields event-id)
                     (yeah-acp--observe-event state observed-session type fields event-id))))
    (when previous
      (when-let* ((old (plist-get previous :listener)))
        (setq yeah-events-write-functions
              (delete old yeah-events-write-functions))))
    (plist-put state :listener listener)
    (plist-put state :control (yeah-acp--make-control state))
    (add-to-list 'yeah-events-write-functions listener)
    (puthash id state yeah-acp--sessions)
    state))

(defun yeah-acp-session-new (request)
  "Create a real Yeah session for ACP REQUEST and return its answer.
The answer names the session, the modes it may be in and the
configuration options of the session: the modes are the permission
profiles of the kernel, the session is in the mode `build' until the
client chooses another one, and the options are the models the session may
run on.

The MCP servers the client names are connected before the session is
opened: their tools are the tools of the session, and a session whose
servers did not answer is not opened at all."
  (yeah-acp--validate-session-request request)
  (let* ((cwd (file-truename (plist-get request :cwd)))
         (root (yeah-product-session-root cwd))
         (clients (yeah-session-mcp-connect (plist-get request :mcpServers)))
         (session (yeah-session-open (yeah-acp--fresh-id "session") root cwd))
         (state (yeah-acp--register-session
                 session cwd
                 (yeah-session-mcp-tools clients)
                 (yeah-session-mcp-names (plist-get request :mcpServers)))))
    (let ((client (or (yeah-acp--request-client request)
                      yeah-acp--client-id)))
      (when client
        ;; The recommendation of the transport incident of 2026-12-14:
        ;; the journal names the client that opened the session, so the
        ;; id of the orchestrator's agent greps straight to the kernel
        ;; journal of the session it served.
        (yeah-events-write session "session-client" :client client)))
    (plist-put state :mcp-clients clients)
    (list :sessionId (plist-get session :id)
          :modes (yeah-acp--mode-state yeah-acp--default-mode)
          :configOptions (yeah-acp--config-options
                          (yeah-acp--session-model state) state))))

(defun yeah-acp--journal-mode (session)
  "Return the mode the journal of SESSION names, or nil.
The mode of a session is part of its state, and the journal is where the
state of a session lives: a session that is opened again keeps the mode
it was left in."
  (let ((mode nil))
    (dolist (record (yeah-session-records session))
      (when (equal "session-mode" (plist-get record :type))
        (setq mode (plist-get record :mode))))
    mode))

(defun yeah-acp--journal-model (session)
  "Return the model the journal of SESSION names, or nil.
The model of a session is part of its state, and the journal is where the
state of a session lives: a session that is opened again keeps the model
it was left in."
  (let ((model nil))
    (dolist (record (yeah-session-records session))
      (when (equal "session-model" (plist-get record :type))
        (setq model (plist-get record :model))))
    model))

(defun yeah-acp-session-load (request)
  "Load the session REQUEST names and replay its journal into the editor's view.
The records of the session become session/update notifications, so that the
editor can rebuild the transcript of a session it opens again.  The answer
names the session, the number of records that were replayed, the modes of
the session and its configuration options: the mode the journal names is
the mode it is in, and the model it names is the model it runs on."
  (yeah-acp--validate-session-request request t)
  (let* ((cwd (file-truename (plist-get request :cwd)))
         (root (yeah-product-session-root cwd))
         (session-id (plist-get request :sessionId)))
    ;; A session whose journal has no file yet is a session of this process:
    ;; the journal of a session appears with its first record (wave 67), so a
    ;; session that was created and never wrote has no file and is still
    ;; known here.  Only a session that the process knows nothing about is
    ;; refused.
    (unless (or (file-exists-p (yeah-session--path-for session-id root))
                (gethash session-id yeah-acp--sessions))
      (signal 'user-error
              (list (format "unknown ACP session: %s" session-id))))
    (let* ((clients (yeah-session-mcp-connect (plist-get request :mcpServers)))
           (session (yeah-session-open session-id root cwd))
           (state (yeah-acp--register-session
                   session cwd
                   (yeah-session-mcp-tools clients)
                   (yeah-session-mcp-names (plist-get request :mcpServers))))
           (mode (or (yeah-acp--journal-mode session) yeah-acp--default-mode)))
      (plist-put state :mcp-clients clients)
      (plist-put state :mode mode)
      (plist-put state :model (yeah-acp--journal-model session))
      (list :sessionId (plist-get session :id)
            :replayed (yeah-acp--replay state session)
            :modes (yeah-acp--mode-state mode)
            :configOptions (yeah-acp--config-options
                            (yeah-acp--session-model state) state)))))

;;;; Prompt, stop reasons and the usage of a turn

(defun yeah-acp--prompt-text (blocks)
  "Return prompt text from ACP content BLOCKS.
Text and resource_link blocks are supported; every other block is refused."
  (unless (listp blocks)
    (signal 'user-error (list "session/prompt needs a prompt array")))
  (mapconcat
   (lambda (block)
     (pcase (plist-get block :type)
       ("text" (or (plist-get block :text) ""))
       ("resource_link"
        (format "[%s](%s)"
                (or (plist-get block :name) "resource")
                (or (plist-get block :uri) "")))
       (_ (signal 'user-error
                  (list (format "unsupported prompt block: %S"
                                (plist-get block :type)))))))
   blocks "\n"))

(defun yeah-acp--stop-reason (turn)
  "Return the ACP stopReason for terminal TURN."
  (pcase (yeah-turn-state turn)
    ('completed "end_turn")
    ('interrupted "cancelled")
    (_ "refusal")))

(defun yeah-acp--completion-stop-reason (completion)
  "Return the ACP stopReason of the control COMPLETION.
A withdrawn input has no turn: it was cancelled before it ever ran."
  (let ((turn (plist-get completion :turn)))
    (if turn
        (yeah-acp--stop-reason turn)
      (pcase (plist-get completion :state)
        ('completed "end_turn")
        ('interrupted "cancelled")
        ('cancelled "cancelled")
        (_ "refusal")))))

(defun yeah-acp--usage-of-turn (session turn)
  "Return the ACP usage of the run of TURN in SESSION, or nil.
The tokens of a run are what the provider reported and nothing else: the
kernel does not guess the tokens of a provider that said nothing.  A run that
reported no usage has no usage in its answer either.

The run of a prompt is one run of the session, and its `usage' records share
the run id of that run, so the sum of them is the cost of this prompt and not
the cost of the whole session."
  (when turn
    (let ((run-id (yeah-turn-id turn))
          (input 0)
          (output 0)
          (reported nil))
      (dolist (record (yeah-session-records session))
        (when (and (equal (plist-get record :type) "usage")
                   (equal (plist-get record :run_id) run-id))
          (setq reported t)
          (setq input (+ input (or (plist-get record :input) 0)))
          (setq output (+ output (or (plist-get record :output) 0)))))
      (when reported
        (list :totalTokens (+ input output)
              :inputTokens input
              :outputTokens output)))))

(defun yeah-acp-session-prompt (request id)
  "Queue a prompt for REQUEST and send its response later under request ID.
The prompt is an ordinary ask of the session's controller: it runs when the
session is idle and waits in the queue of the session when a run is active.
The response leaves when the run reaches a terminal state, and it carries the
same stop reasons as before.

The response carries the tokens of the run in the `usage' field of ACP: a
client that counts the tokens of a turn reads them there, and a client that
does not know the field ignores it."
  (unless (listp request)
    (signal 'user-error (list "session/prompt params must be an object")))
  (let* ((session-id (plist-get request :sessionId))
         (state (or (yeah-acp--session-state session-id)
                    (yeah-acp--rehydrate-session session-id)
                    (yeah-acp--session-state session-id t)))
         (output (yeah-acp--output-for state))
         (control (plist-get state :control))
         (prompt (yeah-acp--prompt-text (plist-get request :prompt)))
         (lease-key (yeah-lease-key (or (plist-get state :cwd)
                                        default-directory)
                                    prompt))
         (lease nil))
    (condition-case err
        (progn
          ;; One writer per task: the lease names the owner of this
          ;; prompt in this worktree.  A second launch of the same task
          ;; is refused with the owner named instead of writing the same
          ;; tree twice (the duplicate session of 2026-12-30).
          (setq lease (yeah-lease-acquire
                       lease-key
                       (list :pid (emacs-pid) :session session-id)))
          (yeah-control-submit
           control prompt (yeah-acp--frozen)
           (lambda (completion)
             (unwind-protect
                 (funcall
                  output
                  (json-serialize
                   (list :jsonrpc "2.0" :id id
                         :result
                         (append
                          (list :stopReason
                                (yeah-acp--completion-stop-reason completion))
                          (let ((usage (yeah-acp--usage-of-turn
                                        (plist-get state :session)
                                        (plist-get completion :turn))))
                            (when usage (list :usage usage)))))))
               (yeah-lease-release lease)))))
      (user-error
       (funcall output
                (json-serialize
                 (list :jsonrpc "2.0" :id id
                       :error (list :code -32000
                                    :message (error-message-string err))))))))
  nil)

(defvar yeah-acp--last-session-closed nil
  "Non-nil when the client closed the last session of this server.
A server that serves one client over a pipe ends with that session: the
process must not outlive the agent.  A service on a socket outlives its
sessions by design and does not read this flag.")

;;;; Session methods of the wire

(defun yeah-acp-session-set-mode (request)
  "Set the mode of the session named by REQUEST and answer that it is set.
REQUEST carries the `sessionId' and the `modeId'.  A mode is the permission
profile of the session: in the `plan' mode the tools that change the world
are refused without a question, and in the `build' mode the person decides
each one of them.  The answer is empty, as ACP says, and the client learns
the new mode from the journal of the session, which names it."
  (let* ((session-id (plist-get request :sessionId))
         (mode-id (plist-get request :modeId)))
	    (unless (stringp session-id)
	      (signal 'user-error (list "session/set_mode needs sessionId")))
	  (unless (and (stringp mode-id)
	               (member mode-id '("plan" "build" "auto")))
	      (signal 'user-error
              (list (format "session/set_mode: unknown mode %S" mode-id))))
    (let* ((state (yeah-acp--session-state session-id t))
           (session (plist-get state :session)))
      (plist-put state :mode mode-id)
      (yeah-events-write session "session-mode" :mode mode-id)
      (list))))

(defun yeah-acp-session-set-config-option (request)
  "Set the configuration option named by REQUEST and answer with the options.
REQUEST carries the `sessionId', the `configId' and the `value'.  The
model option names the model the session runs on; the model of the
session is bound around the call of the transport, so the next run of the
session goes to that model.  The workspace-trust option is the separate
Build toggle: on means one answer covers later work in this directory;
off means Build asks per call.  A model that no session may run on is
refused: the catalog of the kernel names the models that can really run,
and the refusal rides the update that names the model the session really
runs on -- a client that showed the word of the person would keep the
wrong name on the screen otherwise.

The answer carries every option of the session with its new value, as ACP
says, and the journal of the session names the model it was left in."
  (let* ((session-id (plist-get request :sessionId))
         (config-id (plist-get request :configId))
         (value (plist-get request :value)))
    (unless (stringp session-id)
      (signal 'user-error (list "session/set_config_option needs sessionId")))
    (let* ((state (yeah-acp--session-state session-id t))
           (session (plist-get state :session)))
      (unless (member config-id
                      (list yeah-acp--model-option-id
                            yeah-acp--workspace-option-id))
        (yeah-acp--refuse-config-option
         state
         (format "session/set_config_option: unknown option %S" config-id)))
      (if (equal config-id yeah-acp--workspace-option-id)
          (progn
            (unless (memq value '(:true :false))
              (yeah-acp--refuse-config-option
               state
               (format "session/set_config_option: %S is not a boolean"
                       value)))
            (plist-put state :workspace-trust (eq value :true))
            (yeah-events-write session "session-workspace-trust"
                               :enabled (eq value :true)))
        (unless (yeah-model-known-p value)
          (yeah-acp--refuse-config-option
           state
           (format "session/set_config_option: unknown model %S" value)))
        (plist-put state :model value)
        (yeah-events-write session "session-model" :model value))
      (list :configOptions (yeah-acp--config-options
                            (yeah-acp--session-model state) state)))))

(defun yeah-acp-session-close (request)
  "Close the session named by REQUEST and answer that it is closed.
The turn that runs in the session is cancelled, the session leaves the
registry of the server, and the server that serves one client over a pipe
ends with it -- the process must not outlive the agent, and the client
that keeps the pipe open does not decide when the process goes.

ACP says `session/close' is a request, so the answer leaves before the
server stops."
  (yeah-acp--require-session-id request "session/close")
  (let* ((session-id (plist-get request :sessionId))
         (state (yeah-acp--session-state session-id t)))
    (when state
      (let ((control (plist-get state :control)))
        (when control
          (yeah-control-cancel control "closed by the ACP client")))
      (when-let* ((listener (plist-get state :listener)))
        (setq yeah-events-write-functions
              (delete listener yeah-events-write-functions)))
      (when-let* ((clients (plist-get state :mcp-clients)))
        (yeah-session-mcp-close clients))
      (remhash session-id yeah-acp--sessions)
      (when (= 0 (hash-table-count yeah-acp--sessions))
        (setq yeah-acp--last-session-closed t))))
  (list :closed t))

(defun yeah-acp-session-cancel (request)
  "Handle the session/cancel notification REQUEST.
The cancel reaches the run of the session's controller: it stops the turn
that runs now and leaves the pending inputs of the session for a later run."
  (unless (and (listp request) (stringp (plist-get request :sessionId)))
    (signal 'user-error (list "session/cancel needs sessionId")))
  (let ((state (yeah-acp--session-state (plist-get request :sessionId))))
    (if state
        (yeah-control-cancel (plist-get state :control) "cancelled by ACP client")
      ;; a cancel for a session nobody holds is a lost cancel: it would
      ;; otherwise vanish without a trace, and the person would watch a
      ;; run that keeps working past the cancel they sent (the walk of
      ;; 2026-12-18)
      (message "yeah-acp: session/cancel names unknown session %S"
               (plist-get request :sessionId))))
  nil)

;;;; Queued inputs: steer, withdraw, recover

(defun yeah-acp--require-session-id (request method)
  "Signal `user-error' unless REQUEST names a session for METHOD."
  (unless (and (listp request) (stringp (plist-get request :sessionId)))
    (signal 'user-error (list (format "%s needs sessionId" method)))))

(defun yeah-acp--input-ids (control)
  "Return the ids of the pending inputs of CONTROL."
  (mapcar (lambda (input) (plist-get input :id))
          (yeah-control-pending control)))

(defun yeah-acp--queued-id (session)
  "Return the id of the last input that entered the queue of SESSION.
The journal names every input that enters the queue, so the id of a queued
input is known even when the run it started has already ended."
  (let ((record (seq-find
                 (lambda (candidate)
                   (equal "input-queued" (plist-get candidate :type)))
                 (reverse (yeah-session-records session)))))
    (and record (plist-get record :input_id))))

(defun yeah-acp--steer-input-id (control session prompt)
  "Queue PROMPT as steering in the SESSION of CONTROL; return the new input id.
A steering that waits in the queue is named by the queue itself; a steering
that the control turned into an ask (the session was idle) is named by the
run it started."
  (let* ((before (yeah-acp--input-ids control))
         (turn (yeah-control-steer control prompt))
         (fresh (seq-difference (yeah-acp--input-ids control) before #'equal)))
    (or (car fresh)
        (and turn (yeah-turn-id turn))
        (yeah-acp--queued-id session))))

(defun yeah-acp-session-steer (request)
  "Queue a clarification for the running turn of REQUEST.
The answer names the input the clarification waits as.  A clarification that
the session cannot deliver to a running turn becomes an ordinary ask."
  (yeah-acp--require-session-id request "session/steer")
  (unless (stringp (plist-get request :prompt))
    (signal 'user-error (list "session/steer needs a prompt")))
  (let* ((state (yeah-acp--session-state (plist-get request :sessionId) t))
         (control (plist-get state :control))
         (session (plist-get state :session))
         (input-id (yeah-acp--steer-input-id
                    control session (plist-get request :prompt))))
    (unless input-id
      (signal 'user-error (list "session/steer: the clarification was not queued")))
    (list :inputId input-id)))

(defun yeah-acp-session-withdraw (request)
  "Withdraw the pending input named by REQUEST and answer with the outcome.
The answer names the input and says whether it was pending: an input that
is not in the queue is not withdrawn twice."
  (yeah-acp--require-session-id request "session/withdraw")
  (unless (stringp (plist-get request :inputId))
    (signal 'user-error (list "session/withdraw needs an inputId")))
  (let* ((state (yeah-acp--session-state (plist-get request :sessionId) t))
         (control (plist-get state :control))
         (input-id (plist-get request :inputId))
         (input (yeah-control-withdraw control input-id)))
    (list :inputId input-id
          :withdrawn (if input t :false))))

(defun yeah-acp-session-recover (request)
  "Start the oldest pending input of REQUEST and answer with the outcome.
Recovery is explicit: a pending input waits until the person asks for it,
and the journal says that it was recovered.

A run that is already active is not an error of the protocol: nothing is
recovered then, and the answer says so.  The answer names the INPUT that
was recovered, not the turn that carries it."
  (yeah-acp--require-session-id request "session/recover")
  (let* ((state (yeah-acp--session-state (plist-get request :sessionId) t))
         (control (plist-get state :control))
         (active (yeah-control-active-turn control))
         (input (seq-find (lambda (candidate)
                            (eq 'ask (plist-get candidate :kind)))
                          (yeah-control-pending control))))
    (if (and active (not (yeah-turn-done active)))
        (list :started :false)
      (let ((turn (yeah-control-recover-next control)))
        (if turn
            (list :started t :inputId (and input (plist-get input :id)))
          (list :started :false))))))

(defun yeah-acp--permission-decision (message)
  "Return the permission decision carried by client RESPONSE MESSAGE.
Only an explicit `allow-once' permits the effect.  A rejection, a
cancelled request, a protocol error, or an unknown option refuses it.
The decision is what the client answered; the scope of the session is
named by the route that remembers it."
  (let* ((error (plist-get message :error))
         (result (plist-get message :result))
         (outcome (plist-get result :outcome))
         (state (plist-get outcome :outcome))
         (option (plist-get outcome :optionId))
         (kind (yeah-approval-reply-from-wire option)))
    (cond
     (error
      (list :effect :deny
            :reason "the client could not answer the permission request"))
     ((equal state "cancelled")
      (list :effect :deny :reason "cancelled"))
     ((eq kind :reject)
      (list :effect :deny :reason "the person refused"))
     (kind
      (list :effect :allow :reply kind))
     (t
      (list :effect :deny
            :reason "the client returned an unknown permission response")))))

(defun yeah-acp--turn-waiting-for (session-id request-id)
  "Return the turn of SESSION-ID that waits for the answer of REQUEST-ID.
The turn of a session is the one its controller runs: the answer of a
permission question reaches the turn that asked it."
  (let* ((state (yeah-acp--session-state session-id))
         (control (and state (plist-get state :control)))
         (turn (and control (yeah-control-active-turn control))))
    (when (and turn
               (not (yeah-turn-done turn))
               (gethash request-id (yeah-turn-pending-permissions turn)))
      turn)))

(defun yeah-acp--remember-decision (question decision)
  "Remember a DECISION that is to be remembered for QUESTION.
The decision is remembered for this session only: the standing permissions
of the service are not touched.  The rule carries the scope of the answer,
and it is written into the carrier of its scope: the session itself for
the scope of the session, the file of the project for the scope of the
project, the file of the user for the scope of the user.  An answer that
names another scope is refused by name instead of being written into the
rules of the session."
  (let* ((scoped (yeah-approval-scope-decision decision yeah-acp--carrier))
         (session-id (plist-get question :session-id))
         (state (yeah-acp--session-state session-id))
         (request (cond
                   ((plist-get question :workspace-shell)
                    (list :action "bash"
                          :resource (yeah-acp--workspace-shell-resource state)))
                   ((plist-get question :workspace)
                    (list :action "*" :resource "*"))
                   (t
                    (list :action (plist-get question :action)
                          :resource (plist-get question :resource))))))
    (when-let* ((rule (yeah-approval-remember-rule
                      request
                      scoped)))
      (let ((state (yeah-acp--session-state session-id)))
        (yeah-perm-rule-store
         rule yeah-acp--carrier
         (lambda (stored)
           (plist-put state :rules
                      (yeah-perm-rules-append (plist-get state :rules) stored))
           stored))))
    scoped))

;;;; Routing and dispatch

(defun yeah-acp--route-response (message)
  "Route the client MESSAGE -- a response that carries an id and no method.
The permission it answers is found and the decision is remembered; return
non-nil when it was a response."
  (let ((id (plist-get message :id)))
    (when (and id (null (plist-get message :method)))
      (when-let* ((question (gethash id yeah-acp--pending-permissions)))
        (remhash id yeah-acp--pending-permissions)
        (when-let* ((timer (plist-get question :timer)))
          (cancel-timer timer))
        (let* ((decision (yeah-acp--permission-decision message))
               (scoped (yeah-approval-scope-decision
                        decision yeah-acp--carrier)))
          (when (yeah-approval-remembers-p scoped)
            (yeah-acp--remember-decision question scoped))
	  ;; A grant that answers one question covers the questions that
	  ;; wait: the person answers once, and the calls that wait for an
	  ;; answer of their own run on the grant that has arrived.
	  (yeah-acp--settle-covered (plist-get question :session-id))
          (when-let* ((turn (yeah-acp--turn-waiting-for
                            (plist-get question :session-id) id)))
            (yeah-turn-resume-permission turn id scoped)))
        t))))

(defun yeah-acp--covered-p (state question)
  "Return non-nil when the rules of STATE now allow the question QUESTION.
The question is covered the way the answerer of the workspace covers it:
the grant of the workspace covers the work inside it, the grant of the
shell covers the commands of the shell in it, and the work below another
root is covered by a grant of its own."
  (let* ((session-id (plist-get state :id))
         (request (list :action (plist-get question :action)
                        :resource (plist-get question :resource)
                        :args (plist-get question :args)))
         (class (yeah-acp--workspace-class state request)))
    (pcase class
      (:shell (yeah-acp--workspace-shell-granted-p state))
      (:outside (yeah-acp--workspace-granted-p session-id request nil t))
      (_ (yeah-acp--workspace-granted-p session-id request t)))))

(defun yeah-acp--settle-covered (session-id)
  "Settle the pending questions of SESSION-ID that the rules now allow.
A grant that answers one question covers the questions that wait: the
person answers once, and the calls that wait for an answer of their own run
on the grant that has arrived.

Return the ids of the questions that were settled."
  (let ((state (yeah-acp--session-state session-id))
        (settled nil))
    (when state
      (maphash
       (lambda (id question)
         (when (and (equal (plist-get question :session-id) session-id)
                    (yeah-acp--covered-p state question))
           (when-let* ((turn (yeah-acp--turn-waiting-for session-id id)))
             (yeah-turn-resume-permission
              turn id
              (list :effect :allow :reply :once
                    :reason "the grant that answered the other question allows this action"))
             (push id settled))))
       yeah-acp--pending-permissions))
    settled))

(defun yeah-acp--connection-closed (connection)
  "Cancel the work CONNECTION started and forget its pending questions.
A permission request whose asker is gone must never hang the run: the
turn is cancelled with the reason in the journal, and the request ids
of the dead connection are dropped."
  (let ((sessions nil))
    (maphash
     (lambda (id state)
       (when (eq connection (plist-get state :connection))
         (push id sessions)))
     yeah-acp--sessions)
    (let ((stale nil))
      (maphash (lambda (id question)
                 (when (memq (plist-get question :session-id) sessions)
                   (push id stale)))
               yeah-acp--pending-permissions)
      (dolist (id stale)
        (remhash id yeah-acp--pending-permissions)))
    (dolist (session-id sessions)
      (let* ((state (yeah-acp--session-state session-id))
             (control (and state (plist-get state :control))))
        (when control
          (yeah-control-cancel control "the client disconnected"))))))

(defun yeah-acp--dispatch (method params id)
  "Dispatch ACP METHOD with PARAMS and request ID.
Return a response string for immediate requests, or nil for notifications
and asynchronously answered prompts."
  (pcase method
    ("initialize"
     (yeah-acp--response id (yeah-acp-initialize params)))
    ("session/new"
     (yeah-acp--response id (yeah-acp-session-new params)))
    ("session/load"
     (yeah-acp--response id (yeah-acp-session-load params)))
    ("session/set_mode"
     (yeah-acp--response id (yeah-acp-session-set-mode params)))
    ("session/set_config_option"
     (yeah-acp--response id (yeah-acp-session-set-config-option params)))
    ("session/prompt"
     (yeah-acp-session-prompt params id))
    ("session/cancel"
     (yeah-acp-session-cancel params))
    ("session/close"
     (yeah-acp--response id (yeah-acp-session-close params)))
    ("session/steer"
     (yeah-acp--response id (yeah-acp-session-steer params)))
    ("session/withdraw"
     (yeah-acp--response id (yeah-acp-session-withdraw params)))
    ("session/recover"
     (yeah-acp--response id (yeah-acp-session-recover params)))
    ("session/request_permission"
     ;; The question of a permission travels from the agent to the
     ;; client: the agent asks, the client answers.  A client that sends
     ;; the question to the agent is refused by name: the method is
     ;; known -- the agent sends it -- and the agent does not accept it
     ;; as a request.
     (yeah-acp--error id -32602
                      "the agent asks the client for permission: the question of a permission travels from the agent to the client"))
    (_
     (yeah-acp--error id -32601 (format "Method not found: %s" method)))))

(defun yeah-acp-handle-message (json-string)
  "Handle the JSON-STRING of one JSON-RPC message; return a response or nil.
Only a line that does not parse is a parse error (-32700), and by the
wire's contract it carries no id.  An error inside the dispatch of a
parsed request belongs to that request: the answer carries the
request's id (-32602 for a domain refusal, -32603 for the rest) and
names the failure, so a client can attach the answer and a reader can
see what broke.  The masked parse error of 2026-12-31 turned a
read-only data home into an unattachable \"Parse error\", the client
could not attach it, and the provider hung (wave i316)."
  (condition-case nil
      (let* ((parsed (json-parse-string json-string :object-type 'plist
                                        :array-type 'list))
             (method (plist-get parsed :method))
             (id (plist-get parsed :id))
             (params (or (plist-get parsed :params) '())))
        (if (null method)
            (when (yeah-acp--route-response parsed)
              nil)
          (condition-case dispatch-error
              (yeah-acp--dispatch method params id)
            (user-error
             (yeah-acp--error id -32602 (error-message-string dispatch-error)))
            (error
             (message "yeah-acp: the dispatch of %s failed: %S"
                      method dispatch-error)
             (yeah-acp--error id -32603
                              (error-message-string dispatch-error))))))
    (error
     (yeah-acp--error :null -32700 "Parse error"))))

;;;; Serving

(defun yeah-acp--read-line ()
  "Read one line from standard input, or nil at end of file."
  (yeah-wire-read-line))

(defun yeah-acp--live-turns ()
  "Return one running turn per session, at most.
The turn of a session is the one its controller runs: the wire drives the
sessions through their controllers, so the controllers know what runs."
  (let (turns)
    (maphash
     (lambda (_id state)
       (let ((control (plist-get state :control)))
         (when-let* ((turn (and control (yeah-control-active-turn control))))
           (unless (yeah-turn-done turn)
             (push turn turns)))))
     yeah-acp--sessions)
    turns))

(defconst yeah-acp--killed-reason
  "killed: a signal stopped the service while a client was connected"
  "The word of a service that died mid-flight.
The serve loops announce their own clean end before the process
exits, so a `kill-emacs-hook' that still has the word to say is the
hook of a process a signal stopped -- a redeploy or a stop, the
death the merge procedure of 2026-12-09 17:08 dealt a live turn.
A crash of the C level leaves no hook and no word at all: the sweep
of the next start covers that case with `session-orphaned'.")

(defconst yeah-acp--clean-reason
  "clean: the service ended by itself"
  "The word of a service that walked off the job on its own.
The transport closed, the last session closed, or the owner of the
life socket is gone and the last client has left: nobody killed the
process.")

(defun yeah-acp--connected-clients ()
  "Return the number of the clients connected to this service.
The count belongs to the served socket: a connection is a process the
server accepted, and its name carries the name of the server with a
space (wave i112).  The stop of the service reads the same count the
publisher publishes: a service whose owner is gone but whose clients
are still connected is a service somebody still uses, and the death of
the owner of one connection is not the death of the work of the
others."
  (cl-count-if
   (lambda (process)
     (and (process-live-p process)
          (string-prefix-p "yeah-wire-socket " (process-name process))))
   (process-list)))

(defun yeah-acp--start-clients-publisher ()
  "Publish the count of the connected socket clients once a second.
Return the publisher timer; the caller owns it and stops it with
`yeah-acp--stop-clients-publisher' when the server ends."
  (let ((publish (lambda ()
                   (let ((clients-file (and (boundp 'yeah-data-home)
                                            yeah-data-home
                                            (expand-file-name "clients"
                                                              yeah-data-home))))
                     (when clients-file
                       (ignore-errors
                        (write-region
                         (number-to-string (yeah-acp--connected-clients))
                         nil clients-file nil 0)))))))
    (funcall publish)
    (run-with-timer 1 1 publish)))

(defun yeah-acp--stop-clients-publisher (publisher)
  "Stop the PUBLISHER timer of a served socket."
  (when publisher
    (cancel-timer publisher)))

(defun yeah-acp--abort-live-turns (reason)
  "Close every live turn of the service with a `turn-end' of state aborted.
REASON names why.  A service that a signal stops mid-turn leaves its
turn open, and the reader of the journal cannot tell the dead turn
from a live one: the session of 2026-12-09 17:08 died that way, and
its journal held four turn-starts against three turn-ends.  The
aborted turn-end goes in before the service-exit, because the
chronology of the wire is the chronology of the journal."
  (dolist (turn (yeah-acp--live-turns))
    (ignore-errors
      (yeah-turn--write
       turn "turn-end" (yeah-turn--context turn)
       :turn_id (format "%s-turn-%d" (yeah-turn-id turn)
                        (max 1 (yeah-turn-turns turn)))
       :state "aborted"
       :reason (yeah-turn--reason-text reason)))))

(defun yeah-acp--announce-killed-exit ()
  "The word of a service that a signal stopped.
The live turns close first, and the exit names the death: a reader of
the journal sees a killed redeploy, not an ending without a cause."
  (yeah-acp--abort-live-turns "the process of the service was stopped")
  (yeah-acp--announce-exit yeah-acp--killed-reason))

;;;###autoload
(defun yeah-acp-serve (&optional transport answerer output-function)
  "Serve ACP over standard input/output until EOF.
TRANSPORT and ANSWERER configure the agent for this service process.
OUTPUT-FUNCTION receives serialized JSON messages and defaults to stdout.
After each request the server lets the work it started settle, so an
asynchronous prompt answer leaves before the next request is read.
A cancellation that arrives while a prompt runs is therefore read only
after that prompt settled; `yeah-acp-serve-socket' does not have this
limit.

The server ends with its last session: a client that closes the session
with `session/close' and keeps the pipe of the server open does not keep
the process alive."
  (setq yeah-acp--transport transport
        yeah-acp--answerer answerer
        yeah-acp--output-function (or output-function #'yeah-acp--print-line))
  (let ((yeah-acp--output yeah-acp--output-function))
    (catch 'eof
      (while t
        ;; The client closed the last session: the server ends with it, even
        ;; when the client keeps the pipe of the server open.
        (when yeah-acp--last-session-closed
          (throw 'eof nil))
        (let ((line (yeah-acp--read-line)))
          (unless line
            (throw 'eof nil))
          (unless (string-blank-p line)
            (let ((response (yeah-acp-handle-message line)))
              (when response
                (funcall yeah-acp--output-function response)))
            (yeah-wire-pump-until
             (lambda () (null (yeah-acp--live-turns))))))))
      ;; The client closed the pipe: the end is the service's own, and
      ;; the hook of death must not misread it as a kill.  The word
      ;; goes out here, so the hook has nothing left to say.
      (yeah-acp--announce-exit yeah-acp--clean-reason))
  nil)

;;;###autoload
(defun yeah-acp-serve-socket (service &optional transport answerer family life)
  "Serve ACP on the local socket SERVICE until the server stops.
TRANSPORT and ANSWERER configure the agent for this service process.
FAMILY is `local' for a Unix socket and `ipv4' for a loopback TCP port.
The connection is a process, so the event loop keeps running while the
server waits: a `session/cancel' that arrives during a running prompt is
handled while that prompt is still running, and two connections are
served at the same time.

LIFE is the path of the life socket of the owner of this server.  The
server watches it and ends when it ends AND its last client has left:
a server whose owner is gone but whose clients are still connected is
a server somebody still uses -- the clients are the plugin processes
of the other agents, and the death of the owner of one connection is
not the death of the work of the others.  A server whose owner is gone
and whose clients have left has nobody to serve, and a server left
behind by a finished session is gone with it.  Without LIFE the server
takes the socket that its owner named in YEAH_LIFE_SOCKET, and without
that it ends the way it always ended -- when its last session is
closed."
  (setq yeah-acp--transport transport
        yeah-acp--answerer answerer
        ;; The id of the client this server serves: the launch of the
        ;; owner passes it in the environment (the plugin of the
        ;; orchestrator names the agent it serves), and the journal
        ;; carries it -- the recommendation of the transport incident
        ;; of 2026-12-14: a Paseo agent id that never reached the
        ;; kernel journal was the id nobody could correlate.
        yeah-acp--client-id (getenv "YEAH_ACP_CLIENT_ID"))
  (yeah-session-sweep-orphaned)
  (yeah-acp--sweep-orphaned-turns)
  (let* ((life (or life (yeah-life-inherited-path)))
         (watch (and life (yeah-life-socket-connect life))))
    (when (and life (null watch))
      ;; The owner is gone before the server even started: there is
      ;; nothing to serve, and a server that serves nobody is a leftover.
      (yeah-life-socket-close life)
      (error "Yeah-acp-serve-socket: the owner of the server is gone"))
    ;; The clients of the service are counted and published next to the
    ;; data home once a second (wave i112): the stop of the service
    ;; (scripts/service-stop) reads the count and refuses to kill a
    ;; service that clients are attached to -- the deaths of 2026-12-13
    ;; killed attached sessions under parallel merges.
    (let ((publisher (yeah-acp--start-clients-publisher)))
      (unwind-protect
        (yeah-wire-socket-serve
         service
         (lambda (line respond &optional connection)
           (let ((yeah-acp--output respond)
                 (yeah-acp--connection connection))
             (let ((response (yeah-acp-handle-message line)))
               (when response
                 (funcall respond response)))))
        family
        #'yeah-acp--connection-closed
        (and watch
             (lambda ()
               (and (not (yeah-life-alive-p watch))
                    (zerop (yeah-acp--connected-clients))))))
        ;; The publisher belongs to the server: it does not tick after
        ;; the serve loop has returned.
        (yeah-acp--stop-clients-publisher publisher)
        (yeah-acp--announce-exit yeah-acp--clean-reason)
        (when (and life (not (yeah-life-alive-p watch)))
          ;; The owner is gone: the file of its life is a leftover.
          (yeah-life-socket-close life))))))

(defvar yeah-acp--exit-announced nil
  "Non-nil when the exit of the service is already in the journals.
The exit is written once: the unwind of the serve loop and the
`kill-emacs-hook' can both fire for one end of the service, and two
records of one death are a lie of the second kind.")

(defun yeah-acp--announce-exit (reason)
  "Append a `service-exit' record to every open session of the service.
REASON names why the service ends.  A service that dies mid-turn
leaves its journals with pending calls and no terminal record: the
run of 2026-12-08 10:59 died that way, and the journal of its last
turn ends with three tool-requests and no word.  The exit of the
service is the word those journals were missing.  Errors of one
journal do not stop the others, and the write happens once.  The
death is also said in the service log of the data home (default,
owner may change), so a service that dies with no open session
leaves its word too, with the count of the sessions it held."
  (unless yeah-acp--exit-announced
    (setq yeah-acp--exit-announced t)
    (let ((sessions nil))
      (maphash (lambda (_id state)
                 (when-let* ((session (plist-get state :session)))
                   (push session sessions)))
               yeah-acp--sessions)
      (ignore-errors
        (yeah-service-log-exit reason (list :sessions-open (length sessions)
                                            :client yeah-acp--client-id)))
      (dolist (session sessions)
        (ignore-errors (yeah-exit-writer-close-runs session))
        (ignore-errors
          (yeah-events-write session "service-exit"
                             :reason reason
                             :client yeah-acp--client-id))))))

(add-hook 'kill-emacs-hook
          #'yeah-acp--announce-killed-exit)

(defun yeah-acp--reset-for-test ()
  "Clear every ACP session, listener and pending question of a test."
  (maphash
   (lambda (_id state)
     (when-let* ((listener (plist-get state :listener)))
       (setq yeah-events-write-functions
             (delete listener yeah-events-write-functions))))
   yeah-acp--sessions)
  (clrhash yeah-acp--sessions)
  (clrhash yeah-acp--pending-permissions)
  (clrhash yeah-acp--client-capabilities)
  (setq yeah-acp--counter 0
        yeah-acp--last-session-closed nil
        yeah-acp--exit-announced nil))

(provide 'yeah-acp)
;;; yeah-acp.el ends here
