;;; yeah-journal-query.el --- the journal answers questions by fields -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A session asks about its own journal -- how many calls it made, what
;; the provider reported, which calls were refused -- and until this
;; tool the answer was a python one-liner in bash.  The live sessions
;; of 2026-12-03 spent their analysis on ad-hoc code: the review of
;; session-14 counted five failed iterations of KeyError and
;; AttributeError before a count came out, and the count was taken by
;; words, which lied -- 18 matches of "error" and every one of them a
;; word in the read text, not an event.
;;
;; The journal has a schema (`lib/yeah-events.el') and Emacs has a JSON
;; reader.  This tool reads the journal by the fields of the schema and
;; answers: the counts of the records by type, the usage the provider
;; reported, the calls the permission system denied, the records of one
;; type.  No shell, no ad-hoc code.
;;
;; The tool does not write: the journal is append-only, and this module
;; is one of its readers.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-result)
(require 'yeah-session)

(defconst yeah-journal-query--records-limit 10
  "How many records the mode `records' returns at most.")

(defconst yeah-journal-query--payload-chars 160
  "How many characters of the payload the mode `records' shows.
The line still names the length the record really has, so the reader
knows what the cut took: the whole record answers on `:full t'.")

(defconst yeah-journal-query--timeline-limit 200
  "How many records the mode `timeline' returns at most.")

(defun yeah-journal-query--default-path ()
  "Return the path of the journal of the running session, or nil.
A call outside a run has no session: the caller names a path."
  (let ((session (yeah-session-current)))
    (when session
      (plist-get session :path))))

(defcustom yeah-journal-query-max-bytes (* 16 1024 1024)
  "Maximum bytes a journal query inserts into memory at once.
A journal past this size is read as its tail: the journal is
append-only, so the newest records live at the end, and the query
that asks for the state of the run does not need the head it already
saw.  The live sessions of 2026-12-10 read their own journals again
and again -- the journal is the tool of the self-analysis -- and a
journal of a long session grows past a hundred megabytes, which the
whole-file insert freezes the one thread the interface has.  A value
of zero bounds nothing."
  :type 'integer
  :group 'yeah-journal-query)

(defun yeah-journal-query--insert (path)
  "Insert the journal at PATH into the current buffer, windowed.
A journal past `yeah-journal-query-max-bytes' is inserted as its tail
window: the first line of a window that starts mid-file is partial and
is dropped, so no broken JSON is parsed."
  (let* ((attributes (file-attributes path))
         (size (and attributes (or (file-attribute-size attributes) 0))))
    (if (and size
             (> size 0)
             (> size (max 1 yeah-journal-query-max-bytes)))
        (progn
          (insert-file-contents
           path nil (- size yeah-journal-query-max-bytes) size)
          (goto-char (point-min))
          (forward-line 1)
          (delete-region (point-min) (point)))
      (insert-file-contents path))))

(defun yeah-journal-query--windowed-p (path)
  "Return non-nil when the journal at PATH is past the query window."
  (let* ((attributes (file-attributes path))
         (size (and attributes (or (file-attribute-size attributes) 0))))
    (and size (> size 0) (> size (max 1 yeah-journal-query-max-bytes)))))

(defun yeah-journal-query--window-note (path)
  "Return the note of a windowed read of the journal at PATH, or nil."
  (when (yeah-journal-query--windowed-p path)
    (let ((size (file-attribute-size (file-attributes path))))
      (format "windowed read: the journal is %d bytes; this query read its last %d bytes -- older records are outside the window"
              size yeah-journal-query-max-bytes))))

(defun yeah-journal-query--records (path)
  "Return the records of the JSONL journal at PATH.
A line that is not an object is skipped: the reader of a journal is
not the writer of it, and a foreign line must not end the answer."
  (let ((records nil))
    (with-temp-buffer
      (yeah-journal-query--insert path)
      (goto-char (point-min))
      (while (not (eobp))
        (let ((line (buffer-substring-no-properties
                     (line-beginning-position) (line-end-position))))
          (when (> (length line) 0)
            (condition-case nil
                (let ((parsed (json-parse-string line
                                                 :object-type 'plist
                                                 :array-type 'list
                                                 :null-object nil
                                                 :false-object :false)))
                  (when (and (listp parsed) (plist-get parsed :type))
                    (push parsed records)))
              (error nil)))
          (forward-line 1))))
    (nreverse records)))

(defun yeah-journal-query--usage-sum (records)
  "Return the usage plist the RECORDS report.
The records of type `usage' carry the tokens of one request; the sums
are the answer to what the session cost."
  (let ((input 0) (output 0) (cached 0) (requests 0))
    (dolist (record records)
      (when (equal (plist-get record :type) "usage")
        (cl-incf requests)
        (cl-incf input (or (plist-get record :input) 0))
        (cl-incf output (or (plist-get record :output) 0))
        (cl-incf cached (or (plist-get record :cached) 0))))
    (list :requests requests :input input :output output :cached cached)))

(defun yeah-journal-query--counts (records)
  "Return the alist of the counts of the RECORDS by their type."
  (let ((counts nil))
    (dolist (record records)
      (let* ((type (plist-get record :type))
             (entry (assoc type counts)))
        (if entry
            (setcdr entry (1+ (cdr entry)))
          (push (cons type 1) counts))))
    (nreverse counts)))

(defun yeah-journal-query--counts-plist (records)
  "Return the plist of the counts of the RECORDS by their type.
The keys are keywords built from the type names, so the counts travel
as a JSON object and not as an array of printed conses."
  (let ((plist nil))
    (dolist (entry (yeah-journal-query--counts records))
      (setq plist (plist-put plist
                             (intern (concat ":" (car entry)))
                             (cdr entry))))
    plist))

(defun yeah-journal-query--denied (records)
  "Return how many decisions of the RECORDS denied a call."
  (let ((denied 0))
    (dolist (record records)
      (when (and (equal (plist-get record :type) "permission-decision")
                 (equal (plist-get record :effect) "deny"))
        (cl-incf denied)))
    denied))

(defun yeah-journal-query--payload (record)
  "Return the JSON text of RECORD as the characters it was written in.
`json-serialize' answers with the bytes of UTF-8 in a unibyte string:
the live session of 2026-12-04 saw U+FFFD where its Russian words
were until the bytes were decoded, and every bound here cuts
characters."
  (decode-coding-string (json-serialize (yeah-result-json-safe record))
                        'utf-8))

(defun yeah-journal-query--flag-p (record key)
  "Non-nil when the field KEY of RECORD is a flag that was set.
A JSON `false' arrives as the symbol `:false': that is the flag off."
  (let ((value (plist-get record key)))
    (and value (not (eq value :false)))))

(defun yeah-journal-query--flags-text (record)
  "Return the flags of RECORD as the text of one timeline line.
The flags a turn carries -- progress, from_summary, from_thinking,
from_finish, assisted -- and the `!' of a tool that answered not ok."
  (let ((flags nil))
    (dolist (key '(:progress :from_summary :from_thinking :from_finish
                            :assisted))
      (when (yeah-journal-query--flag-p record key)
        (push (substring (symbol-name key) 1) flags)))
    (when (and (equal (plist-get record :type) "tool-end")
               (eq (plist-get record :ok) :false))
      (push "!" flags))
    (mapconcat #'identity (nreverse flags) ",")))

(defun yeah-journal-query--head (record len)
  "Return the head fields of RECORD with the payload length LEN.
Five fields: id, type, tool, the length, the flags.  A head field a
record does not carry answers \"?\" or stays empty -- the line keeps
its five fields, so a caller reads it without parsing JSON."
  (format "%s %s %s %d %s"
          (let ((id (plist-get record :id)))
            (if id (format "%s" id) "?"))
          (or (plist-get record :type) "?")
          (or (and (stringp (plist-get record :tool))
                   (plist-get record :tool))
              "")
          len
          (yeah-journal-query--flags-text record)))

(defun yeah-journal-query--timeline-line (record)
  "Return the one line the mode `timeline' answers for RECORD."
  (yeah-journal-query--head record
                            (length (yeah-journal-query--payload record))))

(defun yeah-journal-query--compact-line (record)
  "Return the compact line the mode `records' answers for RECORD.
The payload rides once, cut at `yeah-journal-query--payload-chars'
characters when it is longer, and the head states the length the
record really has, so the reader knows what the cut took."
  (let* ((payload (yeah-journal-query--payload record))
         (head (yeah-journal-query--head record (length payload))))
    (if (> (length payload) yeah-journal-query--payload-chars)
        (format "%s · %s..." head
                (substring payload 0 yeah-journal-query--payload-chars))
      (format "%s · %s" head payload))))

(defun yeah-journal-query--timeline-answer (records type turn limit)
  "Answer the timeline of RECORDS filtered by TYPE and TURN.
One line per record, the last LIMIT records first, cut at
`yeah-journal-query--timeline-limit': the model reads the shape of
the journal from five head fields instead of the payloads it never
needed."
  (let* ((total (length records))
         (asked (if (and (numberp limit) (> limit 0))
                    (min limit yeah-journal-query--timeline-limit)
                  yeah-journal-query--timeline-limit))
         (picked (last records (min total asked)))
         (text (mapconcat #'yeah-journal-query--timeline-line
                          picked "\n")))
    (yeah-result-ok
     (if (> total (length picked))
         (format "%d of %d records (the last ones):\n%s"
                 (length picked) total text)
       (format "%d records:\n%s" total text))
     (list :count (length picked) :total total :type type :turn turn))))

(defun yeah-journal-query--anchor-index (records anchor)
  "Return the index of the record of RECORDS whose `id' is ANCHOR.
The anchor is a record id exactly as the timeline shows it: the
comparison is the whole text of the id, never a prefix of it."
  (let ((want (format "%s" anchor))
        (index 0))
    (catch 'yeah-journal-query-anchor
      (dolist (record records nil)
        (let ((id (plist-get record :id)))
          (when (and id (equal (format "%s" id) want))
            (throw 'yeah-journal-query-anchor index)))
        (setq index (1+ index))))))

(defun yeah-journal-query--anchor-window (records anchor direction limit)
  "Return the records of RECORDS around the record ANCHOR.
DIRECTION is \"around\" (the default: the anchor inside the window),
\"before\" (the window ends at the anchor) or \"after\" (it starts
one past it).  The anchor counts in the LIMIT; an \"around\" window
stays full past the anchor at the edge of the journal and is short
only when the journal itself is short."
  (unless (member direction '("around" "before" "after"))
    (signal 'user-error
            (list (format "journal-query: the direction %s is not around, before or after"
                          direction))))
  (let* ((index (or (yeah-journal-query--anchor-index records anchor)
                    (signal 'user-error
                            (list (format "journal-query: no record carries the anchor %s: the anchor is a record id, as the timeline shows it"
                                          anchor)))))
         (n (length records))
         (start 0)
         (end 0))
    (pcase direction
      ("before"
       (setq start (max 0 (1+ (- index limit)))
             end (min n (1+ index))))
      ("after"
       (setq start (1+ index)
             end (min n (+ index 1 limit))))
      (_
       (let ((back (max 0 (/ (1- limit) 2))))
         (setq start (max 0 (min (- index back) (- n limit)))
               end (min n (+ start limit))))))
    (cl-subseq records start end)))

(defun yeah-journal-query--tools-answer (records turn path)
  "Answer the tool-call distribution of RECORDS by name.
The records of type `tool-request' count by their `tool'; TURN names
the turn the answer is about, PATH the journal it came from.  The
distribution is asked instead of a raw grep of the JSONL, whose own
grep commands used to match the turn ids they carried -- the
verification turn of 2026-12-29 counted 18 calls where 17 were real."
  (let ((dist nil)
        (total 0))
    (dolist (record records)
      (when (equal (plist-get record :type) "tool-request")
        (let* ((tool (or (plist-get record :tool) "?"))
               (cell (assoc tool dist)))
          (if cell
              (setcdr cell (1+ (cdr cell)))
            (push (cons tool 1) dist)))
        (cl-incf total)))
    (setq dist (nreverse dist))
    (let ((turn-note (if turn (format ", turn %s" turn) ""))
          (plist nil))
      (dolist (cell dist)
        (setq plist (plist-put plist
                               (intern (format ":%s" (car cell)))
                               (cdr cell))))
      (yeah-result-ok
       (if (null dist)
           (format "0 tool calls%s in %s" turn-note path)
         (format "%d tool calls%s in %s:\n%s"
                 total turn-note path
                 (mapconcat (lambda (cell)
                              (format "%s %d" (car cell) (cdr cell)))
                            dist "\n")))
       (list :count total :turn turn :tools plist)))))

(defun yeah-journal-query--summary-text (path records)
  "Return the text that answers the summary about PATH and RECORDS."
  (let* ((counts (yeah-journal-query--counts records))
         (usage (yeah-journal-query--usage-sum records))
         (denied (yeah-journal-query--denied records))
         (types (mapconcat
                 (lambda (entry)
                   (format "%s %d" (car entry) (cdr entry)))
                 counts ", ")))
    (format "Journal %s: %d records.  By type: %s.  Usage: %d requests, %d tokens in, %d out, %d cached.  Permission decisions that denied a call: %d."
            path (length records) types
            (plist-get usage :requests)
            (plist-get usage :input)
            (plist-get usage :output)
            (plist-get usage :cached)
            denied)))

(defun yeah-journal-query--scan (path type fn)
  "Stream the JSONL journal at PATH through FN, one record at a time.
A record whose `type' is not TYPE (when TYPE is non-nil) is skipped, and
a line that does not parse is skipped: the reader of a journal is not
the writer of it.  FN receives the record and returns a non-nil value
to stop the scan.  The file is read line by line and nothing
accumulates: the live session of 2026-12-09 re-parsed its own 10 MB
journal twenty-one times with python, because this reader could not
skip or stop."
  (catch 'yeah-journal-query-scan-done
    (with-temp-buffer
      (yeah-journal-query--insert path)
      (goto-char (point-min))
      (while (not (eobp))
        (let ((line (buffer-substring-no-properties
                     (line-beginning-position) (line-end-position))))
          (when (> (length line) 0)
            (let ((record (condition-case nil
                              (json-parse-string line
                                                 :object-type 'plist
                                                 :array-type 'list
                                                 :null-object nil
                                                 :false-object :false)
                            (error nil))))
              (when (and record (listp record) (plist-get record :type)
                         (or (null type)
                             (equal (plist-get record :type) type)))
                (when (funcall fn record)
                  (throw 'yeah-journal-query-scan-done t))))))
        (forward-line 1)))))

(defun yeah-journal-query--runs (path)
  "Return the run summaries of the journal at PATH.
One entry per turn_id, in the order the turns first appear: the
boundaries, the requests, the tokens, and the terminal state -- the
answer to \"how did my runs go\" that the live session of 2026-12-09
paid twenty-one python heredocs for."
  (let ((table (make-hash-table :test #'equal))
        (order nil)
        (service-ended nil))
    (yeah-journal-query--scan
     path nil
     (lambda (record)
       (let ((turn-id (plist-get record :turn_id)))
         (when (equal (plist-get record :type) "service-exit")
           ;; The exit does not name a turn: it names the end of every
           ;; turn the journal still holds open.
           (setq service-ended t))
         (when (and turn-id (not (equal (plist-get record :type) "header")))
           (let ((entry (gethash turn-id table)))
             (unless entry
               (setq entry (list :turn_id turn-id
                                 :first (plist-get record :timestamp)
                                 :last (plist-get record :timestamp)
                                 :requests 0 :input 0 :output 0
                                 :tools nil :terminal nil))
               (puthash turn-id entry table)
               (setq order (cons turn-id order)))
             (setq entry (plist-put entry :last (plist-get record :timestamp)))
             (pcase (plist-get record :type)
               ("request-started"
                (setq entry (plist-put entry
                                       :requests
                                       (1+ (plist-get entry :requests)))))
               ("tool-request"
                ;; Wave i292: the tool calls of the turn counted by
                ;; name, so a session measures its own turns through
                ;; this tool instead of grepping the raw JSONL -- the
                ;; verification turn of 2026-12-29 counted 18 calls
                ;; where 17 were real, because its own grep commands
                ;; matched the turn-id prefix they carried.  The count
                ;; accumulates as an alist during the scan and leaves
                ;; as a keyword plist.
                (let* ((tool (or (plist-get record :tool) "?"))
                       (tools (plist-get entry :tools))
                       (cell (assoc tool tools)))
                  (if cell
                      (setcdr cell (1+ (cdr cell)))
                    (setq entry
                          (plist-put entry :tools
                                     (cons (cons tool 1) tools))))))
               ("usage"
                (setq entry (plist-put entry
                                       :input
                                       (+ (plist-get entry :input)
                                          (or (plist-get record :input) 0))))
                (setq entry (plist-put entry
                                       :output
                                       (+ (plist-get entry :output)
                                          (or (plist-get record :output) 0)))))
               ("handoff"
                ;; The handoff of wave i119: the run passed its task to
                ;; the next micro-run, and the chain reads from the
                ;; fields the event froze, not from a memory of it.
                (setq entry (plist-put entry :micro-run-depth
                                       (plist-get record :depth)))
                (setq entry (plist-put entry :parent-input
                                       (plist-get record :parent_input_id))))
               ("finish" (setq entry (plist-put entry :terminal "finish")))
               ("turn-end"
                (setq entry (plist-put entry
                                       :terminal
                                       (or (plist-get record :state) "ended"))))
               ("service-exit"
                (setq entry (plist-put entry :terminal "the service ended")))
               ("turn-orphaned"
                (setq entry
                      (plist-put entry
                                 :terminal
                                 (or (plist-get record :reason)
                                     "the turn was orphaned")))))
             (when (and service-ended
                        (null (plist-get entry :terminal)))
               (setq entry (plist-put entry :terminal "the service ended")))
             (puthash turn-id entry table))))
       nil))
    (nreverse
     (mapcar
      (lambda (turn-id)
        (let ((entry (gethash turn-id table)))
          ;; The exit of the service does not name a turn: every turn
          ;; the journal holds open died with it.  A turn without a
          ;; terminal and without the exit is not a missing record:
          ;; it is still open -- the live session of 2026-12-19
          ;; (session-2-4c26fe) read its own second turn as "no
          ;; terminal record" while the turn was merely running, an
          ;; attached-editor turn the person interrupted leaves no
          ;; turn-end by design.
          (when (null (plist-get entry :terminal))
            (setq entry (plist-put entry
                                   :terminal
                                   (if service-ended
                                       "the service ended"
                                     "running (the turn is still open)")))
            (puthash turn-id entry table))
          (when (plist-get entry :tools)
            ;; The alist of the scan becomes a keyword plist, so the
            ;; distribution travels as a JSON object and not as printed
            ;; conses -- the same road `yeah-journal-query--counts-plist'
            ;; takes for the record types.
            (setq entry
                  (plist-put
                   entry :tools
                   (let ((plist nil))
                     (dolist (cell (nreverse (plist-get entry :tools))
                               plist)
                       (setq plist
                             (plist-put plist
                                        (intern (format ":%s" (car cell)))
                                        (cdr cell))))))))
          entry))
      order))))

(defun yeah-journal-query--tools-text (tools)
  "Return the text of the per-turn tool distribution TOOLS.
TOOLS is the keyword plist built by `yeah-journal-query--runs'; the
answer is \"bash 2, read 1\", and nil for a turn without calls."
  (when tools
    (mapconcat
     (lambda (cell)
       (format "%s %d" (substring (symbol-name (car cell)) 1) (cdr cell)))
     (cl-loop for (name count) on tools by #'cddr
              collect (cons name count))
     ", ")))

(defun yeah-journal-query--exits (path)
  "Return the exit records found in the journal at PATH.
The records of `service-exit', `session-orphaned' and `turn-orphaned'
carry the reasons of the deaths; the analysis of the live session of
2026-12-09 wanted exactly this list and wrote python for it."
  (let ((exits nil))
    (yeah-journal-query--scan
     path nil
     (lambda (record)
       (when (member (plist-get record :type)
                     '("service-exit" "session-orphaned" "turn-orphaned"))
         (push record exits))
       nil))
    (nreverse exits)))

(defun yeah-journal-query--runs-text (path run-list)
  "Return the answer text of the run mode: the RUN-LIST of journal PATH."
  (if (null run-list)
      (format "Journal %s holds no turns." path)
    (concat
     (format "%d turns in %s:\n" (length run-list) path)
     (mapconcat
      (lambda (entry)
        (format "%s: %s → %s, %d requests, %d in / %d out, %s%s%s"
                (plist-get entry :turn_id)
                (plist-get entry :first)
                (plist-get entry :last)
                (plist-get entry :requests)
                (plist-get entry :input)
                (plist-get entry :output)
                (or (plist-get entry :terminal) "no terminal record")
                (if (plist-get entry :micro-run-depth)
                    (format " · micro-run %s (parent %s)"
                            (plist-get entry :micro-run-depth)
                            (or (plist-get entry :parent-input) "?"))
                  "")
                (if-let* ((tools (yeah-journal-query--tools-text
                                  (plist-get entry :tools))))
                    (format " · tools: %s" tools)
                  "")))
      run-list "\n"))))

(defun yeah-journal-query--exits-text (path exits)
  "Return the text that answers the exits question about PATH and EXITS."
  (if (null exits)
      (format "Journal %s holds no exit or orphan records." path)
    (concat
     (format "%d exit and orphan records in %s:\n" (length exits) path)
     (mapconcat
      (lambda (record)
        (format "%s at %s: %s%s"
                (plist-get record :type)
                (plist-get record :timestamp)
                (or (plist-get record :reason)
                    (plist-get record :last-type)
                    "")
                (if (plist-get record :turn_id)
                    (format " (turn %s)" (plist-get record :turn_id))
                  "")))
      exits "\n"))))

(defun yeah-journal-query--optional (value)
  "Return VALUE when it is a nonempty string; an empty string is not given.
An optional string parameter that carries no text is treated as absent,
never as a filter that matches nothing: the model that sent \"\" for the
path (2026-12-03) meant \"the session I live in\", not a path that
matches no file."
  (and (stringp value) (> (length value) 0) value))

(defun yeah-journal-query-tool
    (&optional path type mode last skip limit turn anchor direction by full)
  "Answer a question about the journal at PATH by the fields of its schema.
TYPE filters the records by their `type'.  MODE is `summary' by
default, `count' for the number of the records TYPE names,
`records' for the last LAST records of TYPE (a window with SKIP
and LIMIT), `timeline' for one line per record -- id, type, tool,
the length of the payload and the flags, without the payloads
themselves -- `runs', or `exits'.  TURN, when given,
restricts the `count' and `records' modes to the records whose
`turn_id' equals it -- a full-field equality, never a prefix or a
substring, because the verification turn of 2026-12-29 grepped the raw
journal for a bare turn-id prefix its own grep commands carried and
counted 18 calls where 17 were real.  ANCHOR names a record id: the
`records' mode answers the window around that record -- DIRECTION
`around' by default, `before' for a window that ends at the anchor,
`after' for one that starts past it -- LIMIT records wide, the
anchor itself counting in the limit; the window stays full past the
anchor at the edge of the journal and is short only when the journal
itself is short.  BY `tools' answers the count mode with the
distribution of the tool calls by name; the type filter does not
apply.  FULL answers the `records' mode with the whole payloads; the
default is compact: the head fields and at most 160 characters of
the payload with the real length stated, so the model knows what the
cut took -- the session of 2026-12-31, turn 3, spent 50 of its 138
tool calls reading its own journal, 36 of them through the shell,
and the timeline and the compact default are the answer to that.
The tool reads
and never writes: the journal is append-only.  A path that is empty or
not a string is \\\"not given\\\": the model of the evening of 2026-12-03
sent \\\"\\\" in the meaning of \\\"the session I live in\\\" and was told that
no session was running, which was false."
  (let* ((given (yeah-journal-query--optional path))
         (path (or given (yeah-journal-query--default-path))))
    (unless (and (stringp path) (> (length path) 0))
      (signal 'user-error
              (list "journal-query: no path was given and no session is running")))
    (unless (file-exists-p path)
      (signal 'user-error
              (list (format "journal-query: the journal does not exist: %s" path))))
    ;; A present but empty :type is a malformed question, never a filter:
    ;; answering it with a successful «0 records of type :» sent the
    ;; session of 2026-12-31 to the shell for a round it had already paid.
    (when (and (stringp type) (= (length type) 0))
      (signal 'user-error
              (list "journal-query: the type is empty; give a record type or omit it")))
    ;; :by names the field the count mode groups by; only `tools' is
    ;; answered, and only in the count mode.
    (when (and (yeah-journal-query--optional by)
               (not (equal (yeah-journal-query--optional by) "tools")))
      (signal 'user-error
              (list (format "journal-query: the by value %s is not tools"
                            (yeah-journal-query--optional by)))))
    (when (and (yeah-journal-query--optional by)
               (not (equal (or (yeah-journal-query--optional mode) "summary")
                           "count")))
      (signal 'user-error
              (list "journal-query: the by value is answered in the count mode only")))
    (let* ((all (yeah-journal-query--records path))
           (turn-given (yeah-journal-query--optional turn))
           (records (let ((typed (if type
                                     (cl-remove-if-not
                                      (lambda (record)
                                        (equal (plist-get record :type) type))
                                      all)
                                   all)))
                      ;; The turn filter is a full-field equality: a
                      ;; turn "t1" never carries the records of "t10",
                      ;; the prefix collision that made the raw grep of
                      ;; the verification turn lie.
                      (if turn-given
                          (cl-remove-if-not
                           (lambda (record)
                             (equal (plist-get record :turn_id)
                                    turn-given))
                           typed)
                        typed)))
           (anchor-given (yeah-journal-query--optional
                          (if (numberp anchor)
                              (number-to-string anchor)
                            anchor)))
           (direction-given (or (yeah-journal-query--optional direction)
                                "around"))
           (by-given (yeah-journal-query--optional by))
           (mode (or (yeah-journal-query--optional mode) "summary")))
      (let ((answer
             (pcase mode
        ("runs"
         (let ((runs (yeah-journal-query--runs path)))
           (yeah-result-ok
            (yeah-journal-query--runs-text path runs)
            (list :turns (length runs)
                  :entries (mapcar
                            (lambda (entry)
                              (list :turn_id (plist-get entry :turn_id)
                                    :first (plist-get entry :first)
                                    :last (plist-get entry :last)
                                    :requests (plist-get entry :requests)
                                    :input (plist-get entry :input)
                                    :output (plist-get entry :output)
                                    :tools (plist-get entry :tools)
                                    :terminal (plist-get entry :terminal)))
                            runs)))))
        ("exits"
         (let ((exits (yeah-journal-query--exits path)))
           (yeah-result-ok
            (yeah-journal-query--exits-text path exits)
            (list :count (length exits)
                  :records (mapcar #'yeah-result-json-safe exits)))))
        ("timeline" (yeah-journal-query--timeline-answer records type turn-given limit))
        ("count"
         (if by-given
             ;; :by tools ignores the type filter: the distribution
             ;; answers by the names of the tools themselves.
             (yeah-journal-query--tools-answer
              (if turn-given
                  (cl-remove-if-not
                   (lambda (record)
                     (equal (plist-get record :turn_id) turn-given))
                   all)
                all)
              turn-given path)
           (yeah-result-ok
            (format "%d records of type %s%s in %s"
                    (length records) type
                    (if turn-given (format ", turn %s" turn-given) "")
                    path)
            (list :count (length records) :type type :path path
                  :turn turn-given))))
        ("records"
         (let* ((turn-note (if turn-given
                               (format ", turn %s" turn-given)
                             ""))
                (picked
                 (if anchor-given
                     ;; The anchor is a record id: the window is taken
                     ;; around it, not from the end of the stream.
                     (yeah-journal-query--anchor-window
                      records anchor-given direction-given
                      (let ((n (or limit last
                                   yeah-journal-query--records-limit)))
                        (if (and (numberp n) (> n 0))
                            n
                          yeah-journal-query--records-limit)))
                   (let* ((bounded (let ((n (or limit last
                                                yeah-journal-query--records-limit)))
                                     (if (and (numberp n) (> n 0))
                                         (min n
                                              yeah-journal-query--records-limit)
                                       yeah-journal-query--records-limit)))
                          (skipped (max 0 (or skip 0))))
                     (last records
                           (min (max (- (length records) skipped) 0)
                                bounded)))))
                (text (mapconcat
                       (if full
                           (lambda (record)
                             (format "%s · %s"
                                     (yeah-journal-query--timeline-line
                                      record)
                                     (yeah-journal-query--payload record)))
                         #'yeah-journal-query--compact-line)
                       picked "\n")))
           (yeah-result-ok
            (if anchor-given
                (format "%d records %s anchor %s%s:\n%s"
                        (length picked)
                        (pcase direction-given
                          ("before" "up to")
                          ("after" "after")
                          (_ "around"))
                        anchor-given turn-note text)
              (if (> (length records) (length picked))
                  (format "%d of %d records of type %s%s (the last ones):\n%s"
                          (length picked) (length records) type turn-note text)
                (format "%d records of type %s%s:\n%s"
                        (length picked) type turn-note text)))
            (list :count (length picked) :total (length records)
                  :turn turn-given :anchor anchor-given
                  :direction (and anchor-given direction-given)))))
        (_
         (yeah-result-ok
          (yeah-journal-query--summary-text path all)
          (list :records (length all)
                :counts (yeah-journal-query--counts-plist all)
                :usage (yeah-journal-query--usage-sum all)
                :denied (yeah-journal-query--denied all)))))))
            (if (and (yeah-journal-query--windowed-p path)
                     (listp answer)
                     (plist-get answer :ok))
                (let ((metadata (copy-sequence
                                 (or (plist-get answer :metadata) nil)))
                      (size (file-attribute-size
                             (file-attributes path))))
                  (plist-put metadata :windowed t)
                  (plist-put metadata :file-size (or size 0))
                  (plist-put metadata :window-bytes
                             yeah-journal-query-max-bytes)
                  (plist-put metadata :note
                             (yeah-journal-query--window-note path))
                  (plist-put answer :metadata metadata)
                  answer)
              answer)))))

(defun yeah-journal-query-tools ()
  "Return the tool specifications of the journal query."
  (list
   (list :name "journal-query"
         :description
         "Ask a question about a session journal (append-only JSONL) and answer by the fields of its schema, not by searching words. Modes: summary (counts by type, usage totals, denied decisions), count (the number of records of one type; :by tools answers the distribution of the tool calls by name instead -- the type filter does not apply), records (a window of records of one type: skip and limit; compact by default -- one head line per record and at most 160 characters of its payload with the real length stated; :full t answers the whole payloads), timeline (one line per record: id, type, tool, the length of the payload and the flags -- the shape of the journal without the payloads), runs (one line per turn: boundaries, requests, tokens, terminal state, and the turn's tool calls counted by name), exits (service-exit, session-orphaned and turn-orphaned records with their reasons). The optional turn restricts count and records to the records whose turn_id equals it -- full-field equality, never a prefix match. The optional anchor is a record id: with it, records answers the window around that record, direction around (default), before or after, the anchor counting in the limit. The read is streamed, not a whole-file parse. Without a path, the journal of the running session is read."
         :input (list (list :name "path" :type 'string :optional t)
                      (list :name "type" :type 'string :optional t)
                      (list :name "mode" :type 'string :optional t)
                      (list :name "last" :type 'number :optional t)
                      (list :name "skip" :type 'number :optional t)
                      (list :name "limit" :type 'number :optional t)
                      (list :name "turn" :type 'string :optional t)
                      (list :name "anchor" :type 'string :optional t)
                      (list :name "direction" :type 'string :optional t)
                      (list :name "by" :type 'string :optional t)
                      (list :name "full" :type 'boolean :optional t))
         :kind "read"
         :risk "read"
         :handler #'yeah-journal-query-tool)))

(provide 'yeah-journal-query)
;;; yeah-journal-query.el ends here
