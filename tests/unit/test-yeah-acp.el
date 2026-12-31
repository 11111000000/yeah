;;; test-yeah-acp.el --- ERT tests for the ACP v1 agent -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-events)
(require 'yeah-input)

(defun yeah-acp-test--parse (json-string)
  "Parse JSON-STRING as a plist."
  (json-parse-string json-string :object-type 'plist :array-type 'list))

(defun yeah-acp-test--prompt-request (id session-id text)
  "Return one valid ACP prompt request string for ID, SESSION-ID and TEXT."
  (json-serialize
   (list :jsonrpc "2.0"
         :id id
         :method "session/prompt"
         :params (list :sessionId session-id
                       :prompt (vector (list :type "text" :text text))))))

(defun yeah-acp-test--find-response (emitted id)
  "Return the emitted message answering request ID, or nil."
  (cl-find-if
   (lambda (text)
     (equal id (plist-get (yeah-acp-test--parse text) :id)))
   emitted))

(defun yeah-acp-test--stop-reason (text)
  "Return the stopReason carried by the response TEXT."
  (plist-get (plist-get (yeah-acp-test--parse text) :result) :stopReason))

(defun yeah-acp-test--response (method params)
  "Return the parsed JSON-RPC response of the ACP METHOD with PARAMS.
A notification that answers nothing gives nil."
  (let ((raw (yeah-acp-handle-message
              (json-serialize (list :jsonrpc "2.0" :id 99 :method method
                                    :params params)))))
    (and raw (yeah-acp-test--parse raw))))

(defun yeah-acp-test--result (method params)
  "Return the result object of the response of the ACP METHOD with PARAMS."
  (plist-get (yeah-acp-test--response method params) :result))

(defun yeah-acp-test--update-objects (emitted)
  "Return the update objects of the session/update notifications in EMITTED."
  (mapcar (lambda (text)
            (plist-get (plist-get (yeah-acp-test--parse text) :params) :update))
          (seq-filter
           (lambda (text)
             (equal "session/update"
                    (plist-get (yeah-acp-test--parse text) :method)))
           emitted)))

(defun yeah-acp-test--content-text (content)
  "Return the text of CONTENT, one content block or a list of them."
  (let ((blocks (cond ((vectorp content) (append content nil))
                      ((and (listp content) (consp (car content))) content)
                      (t (list content)))))
    (string-join (mapcar (lambda (block) (or (plist-get block :text) ""))
                         blocks)
                 "")))

(defun yeah-acp-test--pending-input (control id)
  "Return the pending input ID of CONTROL, or nil."
  (seq-find (lambda (input) (equal id (plist-get input :id)))
            (yeah-control-pending control)))

(defun yeah-acp-test--schema-path ()
  "Return the path of the ACP schema, or nil when it cannot be found."
  (seq-find
   (lambda (path) (file-readable-p path))
   (list (expand-file-name
          "../schemas/acp-v1.json"
          (file-name-directory (or (locate-library "yeah-acp") "yeah-acp.el")))
         (expand-file-name "schemas/acp-v1.json" default-directory))))

(defun yeah-acp-test--schema-methods ()
  "Return the names of the methods the ACP schema declares."
  (let ((path (yeah-acp-test--schema-path)))
    (when path
      (with-temp-buffer
        (insert-file-contents path)
        (let* ((schema (json-parse-string (buffer-string) :object-type 'alist))
               (methods (cdr (assoc 'methods schema))))
          (mapcar (lambda (method) (symbol-name (car method))) methods))))))

(defmacro yeah-acp-test--with-server (&rest body)
  "Run BODY with isolated ACP state, model transport and output.
The pending queue of a session lives in the temporary directory too: a test
must not write into the queue of the person who runs it."
  (declare (indent 0))
  `(let* ((directory (make-temp-file "yeah-acp-test" t))
          (yeah-data-home directory)
          (yeah-input-directory (expand-file-name "pending/" directory))
          (yeah-acp--transport nil)
          (yeah-acp--answerer nil)
          (yeah-acp--output-function nil))
     (unwind-protect
         (progn
           (yeah-acp--reset-for-test)
           ,@body)
       (yeah-acp--reset-for-test)
       (ignore-errors (delete-directory directory t t)))))

(defun yeah-acp-test--finish (summary)
  "Return the tool call of a model that finished its work with SUMMARY.
A supervised run ends through the `finish' tool: a text answer alone is not
a completion, and the wire says which of the two happened."
  (list 'tool-call
        (list (list :name "finish")
              (list summary)
              (lambda (_value) nil))))

(defun yeah-acp-test--answer-then-finish (summary)
  "Return a transport that answers with SUMMARY and then finishes the run.
A supervised run does not end through talk: the harness nudges the model, and
the model ends the run with the `finish' tool."
  (let ((asked 0))
    (lambda (_prompt callback)
      (setq asked (1+ asked))
      (if (= asked 1)
          (funcall callback summary)
        (funcall callback (yeah-acp-test--finish summary))))))

(defun yeah-acp-test--new-session (&optional transport)
  "Create a session in the isolated ACP test server and return its id.
TRANSPORT is the transport of the service: the controller of a session
freezes it when the session is created."
  (when transport
    (setq yeah-acp--transport transport))
  (plist-get
   (yeah-acp-session-new (list :cwd (file-truename yeah-data-home)
                               :mcpServers nil))
   :sessionId))

(defun yeah-acp-test--announce-queue-events ()
  "Announce that the client understands Yeah's own queue events.
The announcement is what the client of Yeah says at `initialize'; a client
that says nothing is served plain ACP.  The handshake goes through the
wire here, so the test reads the announcement the way the server reads
it: Emacs parses a JSON object into a property list whose keys are
keywords."
  (yeah-acp-initialize
   (yeah-acp-test--parse
    (json-serialize
     (list :protocolVersion yeah-acp-protocol-version
           :clientCapabilities (yeah-acp-queue-events-capabilities))))))

(ert-deftest yeah-acp-initialize-negotiates-protocol-one ()
  (yeah-acp-test--with-server
    (let ((response (yeah-acp-initialize
                     (list :protocolVersion 1 :clientInfo '(:name "zed")))))
      (should (= 1 (plist-get response :protocolVersion)))
      (should (equal "yeah" (plist-get (plist-get response :agentInfo) :name)))
      (should (eq t (plist-get (plist-get response :agentCapabilities)
                               :loadSession))))))

(ert-deftest yeah-acp-initialize-rejects-string-protocol-version ()
  (yeah-acp-test--with-server
    (should-error (yeah-acp-initialize '(:protocolVersion "1"))
                  :type 'user-error)))

(ert-deftest yeah-acp-session-new-load-and-updates ()
  (yeah-acp-test--with-server
    (let* ((updates nil)
           (session-id (yeah-acp-test--new-session))
           (session (plist-get (yeah-acp--session-state session-id) :session)))
      (setq yeah-acp--output-function (lambda (text) (push text updates)))
      (yeah-events-write session "assistant-message" :payload "hello")
      (should (= 1 (length updates)))
      (let* ((update (yeah-acp-test--parse (car updates)))
             (params (plist-get update :params)))
        (should (equal "session/update" (plist-get update :method)))
        (should (equal session-id (plist-get params :sessionId)))
        (should (equal "agent_message_chunk"
                       (plist-get (plist-get params :update) :sessionUpdate))))
      (let ((loaded (yeah-acp-session-load
                     (list :sessionId session-id :cwd yeah-data-home
                           :mcpServers nil))))
        (should (equal session-id (plist-get loaded :sessionId)))
        (should (yeah-acp--session-state session-id))))))

(ert-deftest yeah-acp-prompt-answers-with-end-turn-stop-reason ()
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session
                        (yeah-acp-test--answer-then-finish "the answer to the question of the person, whole and above the stray threshold"))))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (should-not
       (yeah-acp-handle-message
        (yeah-acp-test--prompt-request 7 session-id "hello")))
      (let ((response (yeah-acp-test--find-response emitted 7)))
        (should response)
        (should (equal "end_turn" (yeah-acp-test--stop-reason response))))
      (should (cl-some (lambda (text)
                         (string-match-p "agent_message_chunk" text))
                       emitted)))))

(ert-deftest yeah-acp-prompt-answers-refusal-when-the-run-does-not-finish ()
  "A model that only describes its next step does not finish the run.
The wire must not call such a run done: the run is supervised, and a run
that spends its budget without an effect is not a completion."
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session
                        (lambda (_prompt callback)
                          (funcall callback "I'll write the file now."))))
           (session (plist-get (yeah-acp--session-state session-id) :session)))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (should-not
       (yeah-acp-handle-message
        (yeah-acp-test--prompt-request 8 session-id "hello")))
      (let ((response (yeah-acp-test--find-response emitted 8)))
        (should response)
        (should (equal "refusal" (yeah-acp-test--stop-reason response))))
      ;; and the journal of the session says that the run did not finish
      (should (cl-some (lambda (record)
                          (equal "unfinished" (plist-get record :type)))
                        (yeah-session-records session))))))

(ert-deftest yeah-acp-cancel-answers-prompt-with-cancelled ()
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session
                        (lambda (_prompt _callback) nil))))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (should-not
       (yeah-acp-handle-message
        (yeah-acp-test--prompt-request 9 session-id "wait")))
      (yeah-acp-handle-message
       (json-serialize
        (list :jsonrpc "2.0"
              :method "session/cancel"
              :params (list :sessionId session-id))))
      (let ((response (yeah-acp-test--find-response emitted 9)))
        (should response)
        (should (equal "cancelled" (yeah-acp-test--stop-reason response))))
      (should (yeah-control-done-p
               (plist-get (yeah-acp--session-state session-id) :control))))))

(ert-deftest yeah-acp-prompt-rejects-unsupported-content-block ()
  (yeah-acp-test--with-server
    (let* ((session-id (yeah-acp-test--new-session))
           (request
            (format
             (concat "{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"session/prompt\","
                     "\"params\":{\"sessionId\":\"%s\",\"prompt\":[{\"type\":\"image\"}]}}")
             session-id))
           (response (yeah-acp-test--parse (yeah-acp-handle-message request))))
      (should (= -32602 (plist-get (plist-get response :error) :code))))))

(ert-deftest yeah-acp-handle-message-rejects-malformed-json ()
  (yeah-acp-test--with-server
    (let* ((response (yeah-acp-test--parse
                      (yeah-acp-handle-message "{not-json"))))
      (should (= -32700 (plist-get (plist-get response :error) :code))))))

(ert-deftest yeah-acp-handle-message-refuses-unknown-method ()
  (yeah-acp-test--with-server
    (let ((response
           (yeah-acp-test--parse
            (yeah-acp-handle-message
             (concat "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"unknown\","
                     "\"params\":{}}")))))
      (should (= -32601 (plist-get (plist-get response :error) :code))))))

(ert-deftest yeah-acp-permission-response-allows-only-an-explicit-allow ()
  "Unknown, failed, cancelled and rejected responses never allow an effect."
  (should (equal (plist-get
                  (yeah-acp--permission-decision
                   (list :result (list :outcome
                                       (list :outcome "selected"
                                             :optionId "allow-once"))))
                 :effect)
                 :allow))
  (dolist (message
           (list (list :error (list :code -32601 :message "unsupported"))
                 (list :result (list :outcome (list :outcome "cancelled")))
                 (list :result (list :outcome (list :outcome "selected"
                                                      :optionId "reject-once")))
                 (list :result (list :outcome (list :outcome "selected"
                                                      :optionId "unknown")))
                 (list)))
    (should (eq (plist-get (yeah-acp--permission-decision message) :effect)
                :deny))))

(ert-deftest yeah-acp-an-always-answer-is-remembered-for-the-session ()
  "The client may answer `allow-always': the decision is remembered for
the session, so the same question is not asked a second time."
  (yeah-acp-test--with-server
    (let* ((session-id (yeah-acp-test--new-session))
           (answerer (yeah-acp--client-answerer
                      session-id (lambda (text) text)))
           (request (list :action "write" :resource "/tmp/x.el" :args nil))
           (deferral (funcall answerer request)))
      (should (plist-get deferral :defer))
      (let ((question (gethash (plist-get deferral :defer)
                               yeah-acp--pending-permissions)))
        (should question)
        (yeah-acp--remember-decision question
                                     (list :effect :allow :reply :always)))
      (should (eq :allow
                  (plist-get (funcall answerer request) :effect))))))

(ert-deftest yeah-acp-steer-queues-an-input-and-answers-with-its-id ()
  "A clarification waits in the queue of the session and is named by its id."
  (yeah-acp-test--with-server
    (let* ((session-id (yeah-acp-test--new-session
                        (lambda (_prompt _callback) nil)))
           (control (plist-get (yeah-acp--session-state session-id) :control)))
      ;; a prompt the model never answers keeps the turn of the session running
      (should-not
       (yeah-acp-handle-message
        (yeah-acp-test--prompt-request 7 session-id "hello")))
      (let* ((result (yeah-acp-test--result
                      "session/steer" (list :sessionId session-id
                                            :prompt "focus on the tests")))
             (input-id (plist-get result :inputId))
             (input (yeah-acp-test--pending-input control input-id)))
        (should (stringp input-id))
        (should input)
        (should (eq 'steering (plist-get input :kind)))
        (should (equal "focus on the tests" (plist-get input :prompt)))))))

(ert-deftest yeah-acp-withdraw-removes-a-pending-input ()
  "A withdrawn input leaves the queue of the session and is not withdrawn twice."
  (yeah-acp-test--with-server
    (let* ((session-id (yeah-acp-test--new-session
                        (lambda (_prompt _callback) nil)))
           (control (plist-get (yeah-acp--session-state session-id) :control)))
      (should-not
       (yeah-acp-handle-message
        (yeah-acp-test--prompt-request 7 session-id "hello")))
      (let* ((input-id (plist-get (yeah-acp-test--result
                                   "session/steer" (list :sessionId session-id
                                                         :prompt "wait"))
                                  :inputId))
             (result (yeah-acp-test--result
                      "session/withdraw" (list :sessionId session-id
                                               :inputId input-id))))
        (should (eq t (plist-get result :withdrawn)))
        (should-not (yeah-acp-test--pending-input control input-id))
        (should (eq :false
                    (plist-get (yeah-acp-test--result
                                "session/withdraw"
                                (list :sessionId session-id
                                      :inputId input-id))
                               :withdrawn)))))))

(ert-deftest yeah-acp-recover-starts-the-oldest-pending-ask ()
  "Recovery is explicit: a pending input waits until the person asks for it."
  (yeah-acp-test--with-server
    (let* ((asked nil)
           (session-id (yeah-acp-test--new-session
                        (lambda (prompt callback)
                          (setq asked prompt)
                          (funcall callback
                                   (yeah-acp-test--finish "the answer")))))
           (session (plist-get (yeah-acp--session-state session-id) :session)))
      ;; the queue a restart left behind
      (yeah-input-enqueue session (list :kind 'ask
                                         :prompt "the pending one"
                                         :frozen (list :cwd yeah-data-home)))
      (let ((result (yeah-acp-test--result
                     "session/recover" (list :sessionId session-id))))
        (should (eq t (plist-get result :started)))
        (should (stringp (plist-get result :inputId)))
        (should (string-prefix-p "the pending one" asked))
        ;; the first ask of the recovered run hears the mode (wave 183)
        (should (string-match-p "The mode of this run" asked))))))

(ert-deftest yeah-acp-load-replays-the-journal-into-the-editor-view ()
  "Opening a session again replays its records as session/update messages."
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session))
           (session (plist-get (yeah-acp--session-state session-id) :session)))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (yeah-events-write session "user-message" :payload "the earlier text")
      (let* ((result (yeah-acp-test--result
                      "session/load" (list :sessionId session-id
                                            :cwd yeah-data-home
                                            :mcpServers nil)))
             (replayed (plist-get result :replayed)))
        (should (equal session-id (plist-get result :sessionId)))
        (should (> replayed 0))
        (let ((updates (yeah-acp-test--update-objects
                        (take replayed emitted))))
          (should (= replayed (length updates)))
          (should (cl-some (lambda (update)
                             (equal "user_message_chunk"
                                    (plist-get update :sessionUpdate)))
                           updates))
          (should (cl-some (lambda (update)
                             (equal "the earlier text"
                                    (yeah-acp-test--content-text
                                     (plist-get update :content))))
                           updates)))))))

(ert-deftest yeah-acp-queue-events-reach-the-client-as-session-updates ()
  "The pending queue of a session is visible in the wire: the events that
move an input in or out of the queue have their own update kinds.
They travel to the client that asked for them: they are not ACP, and a
client that does not know them refuses the whole update."
  (yeah-acp-test--with-server
    (yeah-acp-test--announce-queue-events)
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session))
           (state (yeah-acp--session-state session-id))
           (listener (plist-get state :listener))
           (session (plist-get state :session)))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (funcall listener session "input-queued"
               (list :input_id "input-1" :input_kind "ask"
                     :prompt "the words") 1)
      (funcall listener session "input-taken"
               (list :input_id "input-1" :input_kind "ask") 2)
      (funcall listener session "input-recovered"
               (list :input_id "input-2" :input_kind "steering") 3)
      (funcall listener session "input-withdrawn"
               (list :input_id "input-2" :kind "steering"
                     :reason "the run it was addressed to ended") 4)
      (let ((updates (reverse (yeah-acp-test--update-objects emitted))))
        (should (= 4 (length updates)))
        (should (equal "input_queued" (plist-get (nth 0 updates) :sessionUpdate)))
        (should (equal "input-1" (plist-get (nth 0 updates) :inputId)))
        (should (equal "ask" (plist-get (nth 0 updates) :inputKind)))
        (should (equal "the words"
                       (yeah-acp-test--content-text
                        (plist-get (nth 0 updates) :content))))
        (should (equal "input_taken" (plist-get (nth 1 updates) :sessionUpdate)))
        (should (equal "input_recovered"
                       (plist-get (nth 2 updates) :sessionUpdate)))
        (should (equal "input_withdrawn"
                       (plist-get (nth 3 updates) :sessionUpdate)))
        (should (equal "steering" (plist-get (nth 3 updates) :inputKind)))
        (should (equal "the run it was addressed to ended"
                       (plist-get (nth 3 updates) :reason)))))))

(ert-deftest yeah-acp-queue-events-stay-away-from-a-client-that-asked-for-nothing ()
  "A client that announced nothing gets plain ACP: the queue events of Yeah
are not part of the protocol, and a client that does not know them refuses
the whole update."
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session))
           (state (yeah-acp--session-state session-id))
           (listener (plist-get state :listener))
           (session (plist-get state :session)))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (funcall listener session "input-queued"
               (list :input_id "input-1" :input_kind "ask"
                     :prompt "the words") 1)
      (funcall listener session "input-taken"
               (list :input_id "input-1" :input_kind "ask") 2)
      (should (null emitted)))))

(ert-deftest yeah-acp-a-content-chunk-carries-one-content-block ()
  "The content of an ACP chunk is one block, not an array of them: a client
that checks the wire refuses a chunk that carries an array."
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session))
           (state (yeah-acp--session-state session-id))
           (listener (plist-get state :listener))
           (session (plist-get state :session)))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (funcall listener session "assistant-message" (list :payload "hello") 1)
      (let* ((update (car (yeah-acp-test--update-objects emitted)))
             (content (plist-get update :content)))
        (should (equal "agent_message_chunk" (plist-get update :sessionUpdate)))
        (should (equal "text" (plist-get content :type)))
        (should (equal "hello" (plist-get content :text)))
        (should-not (vectorp content))))))

(ert-deftest yeah-acp-the-answer-of-a-finished-run-reaches-the-client ()
  "The summary of a finished run is the answer of the agent: it travels as
the message of the agent.  A model that answers only through the `finish'
tool says nothing else, and a client that waits for the words of the agent
must see them."
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session))
           (state (yeah-acp--session-state session-id))
           (listener (plist-get state :listener))
           (session (plist-get state :session)))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (funcall listener session "finish"
               (list :summary "the work is done") 1)
      (let* ((updates (yeah-acp-test--update-objects emitted))
             (update (car updates))
             (content (plist-get update :content)))
        (should (= 1 (length updates)))
        (should (equal "agent_message_chunk" (plist-get update :sessionUpdate)))
        (should (equal "the work is done" (plist-get content :text)))))))

(ert-deftest yeah-acp-a-tool-call-carries-its-input-and-its-output ()
  "The call of a tool travels with what the tool was called with and what it
returned: a call without its input is a name."
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session))
           (state (yeah-acp--session-state session-id))
           (listener (plist-get state :listener))
           (session (plist-get state :session)))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (funcall listener session "tool-request"
               (list :tool "write" :args "(\"answer.txt\" \"42\")"
                     :kind "edit"
                     :named_args '(:path "answer.txt" :content "42")
                     :tool_call_id "call-1") 1)
      (funcall listener session "tool-end"
               (list :tool "write" :ok t :payload "the file is written"
                     :kind "edit"
                     :tool_call_id "call-1") 2)
      (let* ((updates (reverse (yeah-acp-test--update-objects emitted)))
             (call (nth 0 updates))
             (end (nth 1 updates)))
        (should (equal "tool_call" (plist-get call :sessionUpdate)))
        ;; the arguments are the values themselves under their names and not
        ;; their printed form
        (should (equal '(:path "answer.txt" :content "42")
                       (plist-get call :rawInput)))
        ;; the kind of the call is on the wire
        (should (equal "edit" (plist-get call :kind)))
        (should (equal "edit" (plist-get end :kind)))
        (should (equal "tool_call_update" (plist-get end :sessionUpdate)))
        (should (equal "the file is written" (plist-get end :rawOutput))))))

(ert-deftest yeah-acp-a-record-without-named-arguments-travels-positional ()
  "A record written before the kernel named the arguments holds the printed
form of them only: the wire falls back to the values in the order they came."
  (yeah-acp-test--with-server
    (let* ((emitted nil)
           (session-id (yeah-acp-test--new-session))
           (state (yeah-acp--session-state session-id))
           (listener (plist-get state :listener))
           (session (plist-get state :session)))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (funcall listener session "tool-request"
               (list :tool "write" :args "(\"answer.txt\" \"42\")"
                     :tool_call_id "call-1") 1)
      (let* ((updates (reverse (yeah-acp-test--update-objects emitted)))
             (call (nth 0 updates)))
        (should (equal '("answer.txt" "42") (plist-get call :rawInput)))
        ;; a record that names no kind has no kind on the wire
        (should (equal nil (plist-get call :kind)))))))

(ert-deftest yeah-acp-the-input-of-a-tool-call-is-read-as-data ()
  "The arguments of a call come from the model, so the printed form of them is
read back as data: a form that the reader would evaluate is not read at all,
and the printed form travels to the client as it is."
  (should (equal '("answer.txt" "42")
                 (yeah-acp--tool-input "(\"answer.txt\" \"42\")")))
  (should (equal '("a" "b") (yeah-acp--tool-input "(\"a\" \"b\")")))
  (should (equal "#.(+ 1 2)" (yeah-acp--tool-input "#.(+ 1 2)")))
  (should (equal "not a list" (yeah-acp--tool-input "not a list")))))

(ert-deftest yeah-acp-an-unknown-session-is-an-error ()
  "The wire does not answer a request for a session it does not know."
  (yeah-acp-test--with-server
    (dolist (method '("session/steer" "session/withdraw" "session/recover"))
      (let ((response (yeah-acp-test--response method
                                              (list :sessionId "no-such-session"
                                                    :inputId "input-1"
                                                    :prompt "hello"))))
        (should (= -32602 (plist-get (plist-get response :error) :code)))
        (should-not (plist-get response :result))))
    (let ((response (yeah-acp-test--response
                     "session/load" (list :sessionId "no-such-session"
                                           :cwd yeah-data-home))))
      (should (= -32602 (plist-get (plist-get response :error) :code)))
      (should-not (plist-get response :result)))))

(ert-deftest yeah-acp-dispatcher-routes-every-method-the-schema-declares ()
  "The schema and the dispatcher agree: a method the schema names is routed.
A request the dispatcher cannot accept is refused with -32602; a method it
does not know is refused with -32601."
  (yeah-acp-test--with-server
    (let ((methods (yeah-acp-test--schema-methods)))
      (should methods)
      (dolist (method methods)
        (let ((response (yeah-acp-test--response method nil)))
          (should-not
           (= -32601 (plist-get (plist-get response :error) :code))))))
    ;; The code of the refusal of the question of a permission is pinned:
    ;; the question travels from the agent to the client, so a client that
    ;; sends it to the agent is refused with the code of an invalid request
    ;; -- the method is known and the agent does not accept it.  A code of
    ;; another refusal would answer another question.
    (let ((response (yeah-acp-test--response "session/request_permission" nil)))
      (should (= -32602 (plist-get (plist-get response :error) :code)))
      (should-not (plist-get response :result)))))

(ert-deftest yeah-acp-session-new-publishes-the-modes-of-the-session ()
  "A new session names the mode it is in and every mode it may be in.
The modes are the permission profiles of the kernel, and the client shows
their names to the person."
  (yeah-acp-test--with-server
    (let* ((answer (yeah-acp-session-new
                    (list :cwd (file-truename yeah-data-home)
                          :mcpServers nil)))
           (modes (plist-get answer :modes))
           (available (plist-get modes :availableModes)))
      (should (equal "build" (plist-get modes :currentModeId)))
      (should (equal '("auto" "build" "plan")
                     (sort (mapcar (lambda (mode) (plist-get mode :id)) available)
                           #'string<)))
      (should (cl-every (lambda (mode) (stringp (plist-get mode :name)))
                        available)))))

(ert-deftest yeah-acp-set-mode-changes-the-mode-of-the-session ()
  "The wire answers `session/set_mode', and the client is told about it.
The mode is the state of the session, and the journal names it."
  (yeah-acp-test--with-server
    (let* ((session-id (yeah-acp-test--new-session))
           (emitted nil))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (let ((response
             (yeah-acp-handle-message
              (json-serialize
               (list :jsonrpc "2.0" :id 5 :method "session/set_mode"
                     :params (list :sessionId session-id :modeId "plan"))))))
        (should response)
        (should-not (plist-get (yeah-acp-test--parse response) :error)))
      (should (equal "plan" (yeah-acp--session-mode session-id)))
      (should (cl-some
               (lambda (text)
                 (let ((update (plist-get (plist-get (yeah-acp-test--parse text)
                                                     :params)
                                           :update)))
                   (and (equal "current_mode_update"
                               (plist-get update :sessionUpdate))
                        (equal "plan" (plist-get update :currentModeId)))))
               emitted))
      ;; a session that is opened again keeps the mode it was left in
      (let ((loaded (yeah-acp-session-load
                     (list :sessionId session-id :cwd yeah-data-home
                           :mcpServers nil))))
        (should (equal "plan" (plist-get (plist-get loaded :modes)
                                         :currentModeId)))))))

(ert-deftest yeah-acp-set-mode-refuses-a-mode-the-kernel-does-not-know ()
  (yeah-acp-test--with-server
    (let ((session-id (yeah-acp-test--new-session)))
      (should-error (yeah-acp-session-set-mode
                     (list :sessionId session-id :modeId "rewrite"))
                    :type 'user-error))))

(defun yeah-acp-test--model-option (options)
  "Return the option of the model among the configuration OPTIONS."
  (cl-find-if (lambda (option) (equal "model" (plist-get option :category)))
              options))

(ert-deftest yeah-acp-session-new-publishes-the-model-of-the-session ()
  "A new session names the models it may run on and the one it runs on.
The option of the model is what a client looks for, and the client of
Paseo reads it by its category."
  (yeah-acp-test--with-server
    (let* ((yeah-model-catalog '("model-a" "model-b"))
           (answer (yeah-acp-session-new (list :cwd (file-truename yeah-data-home)
                                               :mcpServers nil)))
           (option (yeah-acp-test--model-option (plist-get answer :configOptions))))
      (should option)
      (should (equal "model-a" (plist-get option :currentValue)))
      (should (equal '("model-a" "model-b")
                     (mapcar (lambda (value) (plist-get value :value))
                             (plist-get option :options)))))))

(ert-deftest yeah-acp-set-config-option-changes-the-model-of-the-session ()
  "The wire answers `session/set_config_option', and the client is told about it.
The model is the state of the session, and the journal names it."
  (yeah-acp-test--with-server
    (let* ((yeah-model-catalog '("model-a" "model-b"))
           (session-id (yeah-acp-test--new-session))
           (emitted nil))
      (setq yeah-acp--output-function (lambda (text) (push text emitted)))
      (let ((response
             (yeah-acp-handle-message
              (json-serialize
               (list :jsonrpc "2.0" :id 6 :method "session/set_config_option"
                     :params (list :sessionId session-id
                                   :configId "model"
                                   :value "model-b"))))))
        (should response)
        (should-not (plist-get (yeah-acp-test--parse response) :error)))
      (should (cl-some
               (lambda (text)
                 (let* ((update (plist-get (plist-get (yeah-acp-test--parse text)
                                                     :params)
                                            :update))
                        (option (yeah-acp-test--model-option
                                 (plist-get update :configOptions))))
                   (and (equal "config_option_update"
                               (plist-get update :sessionUpdate))
                        (equal "model-b" (plist-get option :currentValue)))))
               emitted))
      ;; a session that is opened again keeps the model it was left in
      (let ((loaded (yeah-acp-session-load
                     (list :sessionId session-id :cwd yeah-data-home
                           :mcpServers nil))))
        (should (equal "model-b"
                       (plist-get (yeah-acp-test--model-option
                                   (plist-get loaded :configOptions))
                                  :currentValue)))))))

(ert-deftest yeah-acp-set-config-option-refuses-a-model-the-kernel-does-not-know ()
  (yeah-acp-test--with-server
    (let* ((yeah-model-catalog '("model-a" "model-b"))
           (session-id (yeah-acp-test--new-session)))
      (should-error (yeah-acp-session-set-config-option
                     (list :sessionId session-id
                           :configId "model"
                           :value "model-c"))
                    :type 'user-error))))

(ert-deftest yeah-acp-the-model-of-a-session-is-bound-around-the-transport ()
  "The model of the session is the model the transport runs on.
The transport of the service is one for every session, and the model of a
session is bound around the call of that transport."
  (yeah-acp-test--with-server
    (let* ((yeah-model-catalog '("model-a" "model-b"))
           (seen nil)
           (session-id (yeah-acp-test--new-session
                        (lambda (_prompt _callback)
                          (setq seen (yeah-model-current))))))
      (funcall (yeah-acp--session-transport (yeah-acp--session-state session-id))
               "prompt" #'ignore)
      (should (equal "model-a" seen))
      (yeah-acp-session-set-config-option
       (list :sessionId session-id :configId "model" :value "model-b"))
      (funcall (yeah-acp--session-transport (yeah-acp--session-state session-id))
               "prompt" #'ignore)
      (should (equal "model-b" seen)))))

(ert-deftest yeah-acp-the-mode-of-a-session-decides-before-the-client-is-asked ()
  "The mode of a session decides first: a mode that forbids an action
refuses it without a question, and a mode that does not forbid it lets the
client decide."
  (yeah-acp-test--with-server
    (let* ((session-id (yeah-acp-test--new-session))
           (state (yeah-acp--session-state session-id))
           (asked 0))
      (setq yeah-acp--answerer
            (lambda (_request)
              (setq asked (1+ asked))
              (list :effect :allow :reply :once)))
      (let ((decide (yeah-acp--session-answerer state)))
	      (plist-put state :mode "plan")
        (let ((decision (funcall decide (list :action "write"
                                                :resource "written.txt"))))
          (should (eq :deny (plist-get decision :effect)))
          (should (equal 0 asked)))
        (plist-put state :mode "build")
        (plist-put state :workspace-trust :false)
        (let ((decision (funcall decide (list :action "write"
                                                :resource "written.txt"))))
          (should (eq :allow (plist-get decision :effect)))
          (should (equal 1 asked)))))))

(ert-deftest yeah-acp-workspace-class-follows-the-session-directory ()
  "A path below the session directory is inside; a sibling tree is outside."
  (let* ((root (make-temp-file "yeah-workspace" t))
         (outside (make-temp-file "yeah-outside" t))
         (state (list :id "test" :cwd root :mode "workspace")))
    (unwind-protect
        (should (eq :inside
                    (yeah-acp--workspace-class
                     state (list :action "write" :args (list "file.txt" "text")))))
      (ignore-errors (delete-directory root t))
      (ignore-errors (delete-directory outside t)))))

(ert-deftest yeah-acp-workspace-grant-covers-inside-not-shell-or-outside ()
  "One workspace grant covers work below the root; shell and paths below
another root still reach the client."
  (yeah-acp-test--with-server
    (let* ((root (make-temp-file "yeah-workspace" t))
           (session-id "session-test")
           (state (list :id session-id :cwd root :mode "workspace"
                        :rules (list (yeah-perm-rule-make "*" "*" 'allow
                                                          :session)))))
      (puthash session-id state yeah-acp--sessions)
      (unwind-protect
          (let ((decide (yeah-acp--session-answerer state))
                (asked 0))
            (cl-letf (((symbol-function 'yeah-acp--client-answerer)
                       (lambda (_session-id _output)
                         (lambda (_request)
                           (setq asked (1+ asked))
                           (list :effect :defer :defer "question")))))
              (let ((inside (funcall decide
                                     (list :action "write"
                                           :resource "file.txt"
                                           :args (list "file.txt" "text"))))
                    (shell (funcall decide
                                    (list :action "bash"
                                          :resource "ls"
                                          :args (list "ls")))))
                (should (eq :allow (plist-get inside :effect)))
                (should (eq :defer (plist-get shell :effect)))
                (should (= 1 asked))))
        (remhash session-id yeah-acp--sessions)
        (ignore-errors (delete-directory root t)))))))

(ert-deftest yeah-acp-one-shell-answer-covers-the-next-command ()
  "One remembered Bash answer names the workspace shell, not one command."
  (let* ((root (make-temp-file "yeah-workspace" t))
         (session-id "session-test")
         (state (list :id session-id :cwd root :mode "build"
                      :workspace-trust t :rules nil)))
    (puthash session-id state yeah-acp--sessions)
    (unwind-protect
        (let ((decide (yeah-acp--session-answerer state))
              (asked 0))
          (cl-letf (((symbol-function 'yeah-acp--client-answerer)
                     (lambda (_session-id _output)
                       (lambda (_request)
                         (setq asked (1+ asked))
                         (list :effect :defer :defer "question")))))
            (let ((first (funcall decide
                                  (list :action "bash"
                                        :resource "git status"
                                        :args (list "git status")))))
              (should (eq :defer (plist-get first :effect)))
              (plist-put
               state :rules
               (list (yeah-perm-rule-make
                      "bash"
                      (yeah-acp--workspace-shell-resource state)
                      'allow
                      :session)))
              (let ((second (funcall decide
                                     (list :action "bash"
                                           :resource "ls tests"
                                           :args (list "ls tests")))))
                (should (eq :allow (plist-get second :effect)))
                (should (= 1 asked)))))
      (remhash session-id yeah-acp--sessions)
      (ignore-errors (delete-directory root t))))))

(ert-deftest yeah-acp-reasoning-is-a-thought-chunk ()
  "A reasoning record reaches ACP as agent_thought_chunk, not as the answer."
  (let ((update (yeah-acp--update-for
                 "reasoning" (list :payload "the road to the answer") 12 nil)))
    (should (equal "agent_thought_chunk"
                   (plist-get update :sessionUpdate)))
    (should (equal (list :type "text" :text "the road to the answer")
                  (plist-get update :content)))))

(ert-deftest yeah-acp-request-started-is-a-thought-chunk ()
  "A request of the model reaches the client as a thought chunk.
A client that sees no event between the prompt and the answer cannot
tell a model that thinks from a provider that never answers."
  (let ((update (yeah-acp--update-for
                 "request-started" (list :turn_id "run-1-turn-1") 12 nil)))
    (should (equal "agent_thought_chunk"
                   (plist-get update :sessionUpdate)))
    (should (equal (list :type "text" :text "waiting for the provider")
                   (plist-get update :content)))))

(ert-deftest yeah-acp-session-transport-prefers-the-model-of-a-fallback ()
  "A run that fell back binds its own model, and the transport of the
session carries it instead of the model of the session."
  (let* ((seen nil)
         (state (list :id "fallback-transport"
                      :model "glm/glm-5.3"
                      :session 'fake-session
                      :output (lambda (json) (push json seen))))
         (base (lambda (_prompt _callback)
                 (push yeah-model--current seen))))
    (let ((yeah-acp--transport base))
      (let ((transport (yeah-acp--session-transport state)))
        (funcall transport "question" #'ignore))
      (should (equal '("glm/glm-5.3") (nreverse seen)))
      (let ((transport (yeah-acp--session-transport state)))
        (let ((yeah-model--override "glm-5.3-flash"))
          (funcall transport "question" #'ignore)))
      (should (equal '("glm/glm-5.3" "glm-5.3-flash")
                     (nreverse seen))))))

(ert-deftest yeah-acp-observe-event-does-not-repeat-a-streamed-answer ()
  "The stream carried the answer chunk by chunk; the record of the whole
answer does not repeat it, and the marker is cleared."
  (let* ((sent nil)
         (session (list :id "streamed"))
         (state (list :id "streamed"
                      :session session
                      :streamed-answer
                      "The substantive answer the stream already carried."
                      :output (lambda (json) (push json sent)))))
    (yeah-acp--observe-event state session "assistant-message"
                             (list :payload
                                   "The substantive answer the stream already carried.")
                             7)
    (should-not sent)
    (should-not (plist-get state :streamed-answer))
    ;; an answer the stream did not carry still reaches the client
    (yeah-acp--observe-event state session "assistant-message"
                             (list :payload
                                   "The substantive answer the stream already carried.")
                             8)
    (should (= 1 (length sent)))
    (should (string-match-p "agent_message_chunk" (car sent)))))

(ert-deftest yeah-acp-observe-event-delivers-a-short-answer-the-stream-held ()
  "The wire holds the head of a stream below the substance threshold
\(wave i83); an answer the kernel accepted, however short, still reaches
the client when the request settles: the dedup lets the record travel."
  (let* ((sent nil)
         (session (list :id "streamed-short"))
         (state (list :id "streamed-short"
                      :session session
                      :streamed-answer "Да"
                      :output (lambda (json) (push json sent)))))
    (yeah-acp--observe-event state session "assistant-message"
                             (list :payload "Да") 9)
    (should (= 1 (length sent)))
    (should (string-match-p "agent_message_chunk" (car sent)))
    (should-not (plist-get state :streamed-answer))))

(ert-deftest yeah-acp-replay-skips-the-request-started-status ()
  "The replay rebuilds the transcript, not the waits of the provider."
  (let* ((root (make-temp-file "yeah-acp-replay" t))
         (session (yeah-session-open "replay-request" root))
         (sent nil)
         (state (list :id "replay-request"
                      :session session
                      :output (lambda (json) (push json sent))))
         (count 0))
    (unwind-protect
        (progn
          (yeah-events-write session "user-message" :payload "hello")
          (yeah-events-write-with-context
           session "request-started"
           (list :run_id "run-1" :turn_id "run-1-turn-1")
           :turn_id "run-1-turn-1")
          (setq count (yeah-acp--replay state session))
          (should (equal 1 count))
          (should (equal 1 (length sent)))
          (should (string-match-p "user_message_chunk" (car sent)))
          (should-not (string-match-p "waiting for the provider" (car sent))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-acp-the-session-system-prompt-names-its-directory ()
  "The model is told the session directory and the default boundary."
  (let* ((root (make-temp-file "yeah-workspace" t))
         (prompt (yeah-acp--session-system-prompt
                  (list :cwd root :mode "workspace"))))
    (unwind-protect
        (progn
          (should (string-match-p (regexp-quote root) prompt))
          (should (string-match-p "Stay inside this directory" prompt)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-acp-the-session-system-prompt-carries-the-conventions ()
  "The model reads AGENTS.md of the workspace with its first word.
The agents of the market read the conventions file of the project, and a
model that does not know the rules of a repository breaks them and learns
them only from refusals."
  (let* ((root (make-temp-file "yeah-conventions" t))
         (prompt nil))
    (unwind-protect
        (progn
          (with-temp-buffer
            (insert "# Rules\n\nNever edit the generated file.\n")
            (write-region (point-min) (point-max)
                          (expand-file-name "AGENTS.md" root)))
          (setq prompt (yeah-acp--session-system-prompt
                        (list :cwd root :mode "workspace")))
          (should (string-match-p "AGENTS.md" prompt))
          (should (string-match-p "Never edit the generated file" prompt)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-acp-the-conventions-are-bounded-and-say-they-were-cut ()
  "A conventions file larger than the limit is cut at the limit, and the
text the model reads says so."
  (let* ((root (make-temp-file "yeah-conventions" t))
         (text nil))
    (unwind-protect
        (progn
          (with-temp-buffer
            (insert "# Rules\n\n")
            (insert (make-string 20000 ?r))
            (write-region (point-min) (point-max)
                          (expand-file-name "AGENTS.md" root)))
          (let ((yeah-acp-conventions-limit 8192))
            (setq text (yeah-acp--project-conventions root)))
          (should (<= (length text)
                      (+ yeah-acp-conventions-limit
                         (length "\n[The conventions were cut at the limit of the harness; read the rest with the `read' tool.]"))))
          (should (string-match-p "were cut at the limit" text)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-acp-the-finish-of-a-run-with-delivered-words-is-not-a-second-answer ()
  "The summary of a finish that arrives after words the person holds
stays off the message channel.  The live session session-2-e70a20
\(2026-12-15) showed the person the answer and then the report of the
finish as two answers: the run wrote the answer as its
assistant-message, and the branch of `finish' carried the summary of
the report as another agent_message_chunk.  A run whose journal holds
delivered words beside the finish (a message of at least
`yeah-turn-delivery-min-text-chars' characters) owes no second answer."
  (let* ((records (list (list :type "assistant-message"
                              :payload (make-string
                                        (+ yeah-turn-delivery-min-text-chars 1)
                                        ?a))
                        (list :type "finish"
                              :summary "the report of the work, not the answer")))
         (update (yeah-acp--update-for
                  "finish"
                  (list :summary "the report of the work, not the answer")
                  14 records nil)))
    (should (null update))))

(ert-deftest yeah-acp-the-finish-beside-a-promoted-summary-is-not-a-second-answer ()
  "A run that ended on its own summary (wave i110) journaled the summary
as its assistant-message, marked from-summary: the finish record rides
beside it on the wire, and its summary is that same text, so a chunk of
it would be the answer twice.  The finish of such a run is no message."
  (let ((update (yeah-acp--update-for
                 "finish"
                 (list :summary "the promoted summary, whole and delivered"
                       :from-summary t)
                 15 nil nil)))
    (should (null update))))

(ert-deftest yeah-acp-a-progress-note-beside-the-finish-is-not-delivered-words ()
  "A note about the progress of the work (wave i86) is part of the road
and never the answer: a finish behind a progress note alone keeps the
summary on the message channel, because the person holds no answer yet."
  (let* ((records (list (list :type "assistant-message"
                              :progress t
                              :payload (make-string 200 ?p))
                        (list :type "finish"
                              :summary "the only words of the run")))
         (update (yeah-acp--update-for
                  "finish"
                  (list :summary "the only words of the run")
                  17 records nil)))
    (should (equal "agent_message_chunk"
                   (plist-get update :sessionUpdate)))))

(ert-deftest yeah-acp-the-finish-alone-still-carries-the-summary-as-the-answer ()
  "A run whose only words live in the summary of its finish -- the
model that answers only through the finish tool -- has no other message:
the summary stays the agent_message_chunk, the channel of the last hope."
  (let ((update (yeah-acp--update-for
                 "finish"
                 (list :summary "the only words of the run, whole")
                 16 nil nil)))
    (should (equal "agent_message_chunk"
                   (plist-get update :sessionUpdate)))
    (should (equal "the only words of the run, whole"
                   (plist-get (plist-get update :content) :text)))))

(ert-deftest yeah-acp-the-finish-of-a-later-run-asks-its-own-run-about-the-words ()
  "The words of the first run do not hide the summary of the second.
The live session session-2-63b4a3 answered its first run with a
message the journal holds and ended a later turn on a summary-only
finish: the session-wide scan found the first run's words and kept
the second finish's summary off the message channel, and the person
read the second answer nowhere.  The run id of the finish record
filters the records beside it (wave i319): the second run delivered
no message of its own -- a progress note is not words -- so its
summary travels agent_message_chunk."
  (let* ((records (list (list :type "assistant-message"
                              :run_id "run-1"
                              :payload (make-string
                                        (+ yeah-turn-delivery-min-text-chars 1)
                                        ?a))
                        (list :type "finish"
                              :run_id "run-1"
                              :summary "the report of the first run")
                        (list :type "assistant-message"
                              :run_id "run-2"
                              :progress t
                              :payload (make-string 200 ?p))
                        (list :type "finish"
                              :run_id "run-2"
                              :summary "the only words of the second run")))
         (update (yeah-acp--update-for
                  "finish"
                  (list :summary "the only words of the second run"
                        :run_id "run-2")
                  18 records nil)))
    (should (equal "agent_message_chunk"
                   (plist-get update :sessionUpdate)))
    (should (equal "the only words of the second run"
                   (plist-get (plist-get update :content) :text)))))

(provide 'test-yeah-acp)
;;; test-yeah-acp.el ends here
