;;; measure-the-context.el --- measure what one request of Yeah carries -*- lexical-binding: t -*-

;;; Commentary:

;; Measure the payload of one request of Yeah against the payload of a
;; harness that keeps a conversation.
;;
;; The measure answers four questions:
;;
;;   1. How much of a request is static -- the system prompt, the tree of the
;;      project, the schemas of the tools -- and how much of it is the work of
;;      the run, the transcript?
;;   2. How large is the transcript of a live run at every request of it?
;;   3. How many tokens the provider counted as new, and how many it served
;;      from its cache.  The report of the provider is the prompt minus the
;;      part it served from its cache, so the two numbers are not the same
;;      number and the difference is the point.
;;   4. How many tokens the run put on the wire in total, against the number
;;      a harness that keeps one conversation would have put there.
;;
;; The measure replays the journals of `sessions/' through the code of the
;; kernel: the transcript of a request is rebuilt with
;; `yeah-turn--transcript-text' and `yeah-turn--transcript--within', so the
;; number that is printed is the number the model would have read.
;;
;; Usage:
;;
;;   emacs -Q --batch -l bench/measure-the-context.el
;;
;; The measure reads the journals of `sessions/' and writes nothing.

;;; Code:

(require 'cl-lib)
(require 'json)

(defvar mtc-root
  (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name)))
  "The root of the repository that is measured.")

(add-to-list 'load-path (expand-file-name "lib" mtc-root))
(add-to-list 'load-path "/home/az/.emacs.d/elpa/gptel-20261104.2111")

(require 'yeah-context)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)
(require 'yeah-gptel)
(require 'yeah-digest)

(defun mtc-est (text)
  "Return the estimated token count of TEXT."
  (yeah-context-estimate-tokens text))

(defun mtc-section (name)
  "Print the header of the section NAME."
  (princ (format "\n== %s ==\n" name)))

(defun mtc-session (records)
  "Return a session-like object that holds RECORDS."
  (list :path "replay" :records records))

;;; The static part of every request.

(mtc-section "the static part of every request")

(defvar mtc-prelude yeah-gptel-prelude
  "The prelude that every request carries as its system prompt.")

(defvar mtc-dir-note
  (format "\nYou are working in the directory %s.\nStay inside this directory unless the person explicitly asks for another place.\n"
          mtc-root)
  "The note that tells the model where the session lives.")

(defvar mtc-tree (yeah-digest-tree-text mtc-root)
  "The tree of the project that every request carries.")

(defvar mtc-system
  (concat mtc-prelude mtc-dir-note
          (format "\nThe files of the project you are working in:\n%s\nThe tree is a map, not a task: read the files it names.\n"
                  mtc-tree))
  "The whole system prompt of a request of the ACP route.")

(princ (format "prelude    chars=%-7d tokens=%d\n"
               (length mtc-prelude) (mtc-est mtc-prelude)))
(princ (format "directory  chars=%-7d tokens=%d\n"
               (length mtc-dir-note) (mtc-est mtc-dir-note)))
(princ (format "tree       chars=%-7d tokens=%d lines=%d\n"
               (length mtc-tree) (mtc-est mtc-tree)
               (length (split-string mtc-tree "\n"))))
(princ (format "system     chars=%-7d tokens=%d\n"
               (length mtc-system) (mtc-est mtc-system)))

(mtc-section "the tools on the wire of every request")

(yeah-tools--ensure-built-ins)

(defvar mtc-tools (mapcar #'yeah-gptel-tool-for (yeah-tools-names))
  "The tools of the registry as gptel sends them.")

(defvar mtc-tool-json (gptel--parse-tools nil mtc-tools)
  "The tools as they travel in the request of the OpenAI-compatible route.")

(defvar mtc-tool-text (gptel--json-encode mtc-tool-json)
  "The tools as the wire carries them.")

(princ (format "tools=%d json_chars=%d tokens=%d\n"
               (length mtc-tools) (length mtc-tool-text) (mtc-est mtc-tool-text)))
(let ((index 0))
  (while (< index (length mtc-tool-json))
    (let ((tool (aref mtc-tool-json index)))
      (princ (format "  %-24s %6d chars\n"
                     (plist-get (plist-get tool :function) :name)
                     (length (gptel--json-encode tool)))))
    (setq index (1+ index))))

(defvar mtc-static-tokens
  (+ (mtc-est mtc-system) (mtc-est mtc-tool-text))
  "The tokens of the static part of a request.")

(princ (format "static part of a request: tokens=%d\n" mtc-static-tokens))

;;; The replay of a live run.

(defun mtc-task-heading (task calls)
  "Return the heading that pins the question TASK with CALLS spent."
  (concat "The task you are answering:\n\n"
          (yeah-context-cut task yeah-turn--task-heading-limit)
          "\n\nAnswer THIS task; do not fall back to a task of an older run.\n\n"
          (when (> yeah-turn-default-max-calls 0)
            (format "Budget of the calls of this run: %d; spent: %d.\n\n"
                    yeah-turn-default-max-calls calls))))

(defun mtc-transcript (records task calls)
  "Return the transcript the model is given before its request.

RECORDS are the records the run held when it made the request, TASK is the
question of the run and CALLS is the number of tool calls it had spent.
The transcript is rebuilt with the code of the kernel, so the number that is
measured is the number the model would have read."
  (let* ((session (mtc-session records))
         (projected (yeah-session-project session))
         (by-id (make-hash-table :test #'equal))
         (entries nil))
    (dolist (record projected)
      (let ((id (plist-get record :id)))
        (when (integerp id)
          (puthash id record by-id))))
    (dolist (record projected)
      (let ((text (yeah-turn--transcript-text record by-id)))
        (when text
          (push text entries))))
    (setq entries (nreverse entries))
    (setq entries (yeah-turn--transcript--within entries projected))
    (when entries
      (concat "This is what has been done in this run so far:\n\n"
              (string-join entries "\n\n")
              "\n\nDo not start the work over: continue from here.\n\n"
              (mtc-task-heading task calls)))))

(defun mtc-record-delta (record task calls sofar)
  "Return what RECORD adds to the measure of the run.

TASK is the question of the run, CALLS the number of tool calls it spent and
SOFAR the records that came before RECORD."
  (let ((type (plist-get record :type)))
    (cond
     ((equal "user-message" type)
      (let* ((transcript (mtc-transcript sofar task calls))
             (prompt (or (plist-get record :payload) ""))
             (text (mtc-est (concat (or transcript "") prompt)))
             (transcript-text (mtc-est (or transcript ""))))
        (list :request (list :text text
                              :transcript transcript-text
                              :prompt (mtc-est prompt))
              :conversation (mtc-est prompt))))
     ((equal "tool-end" type)
      (list :calls 1))
     ((equal "usage" type)
      (list :usage (list :input (or (plist-get record :input) 0)
                          :output (or (plist-get record :output) 0)
                          :cached (or (plist-get record :cached) 0))))
     ((equal "compaction" type)
      (list :conversation (mtc-est (or (plist-get record :summary) ""))))
     ((equal "tool-request" type)
      (list :conversation (mtc-est (format "%S" (plist-get record :args)))))
     ((equal "assistant-message" type)
      (list :conversation (mtc-est (or (plist-get record :payload) ""))))
     (t nil))))

(defun mtc-first-task (records)
  "Return the question of the run that RECORDS hold."
  (let ((task nil))
    (dolist (record records)
      (unless task
        (when (equal "user-message" (plist-get record :type))
          (setq task (or (plist-get record :payload) "")))))
    (or task "")))

(defun mtc-session-report (file)
  "Print the measure of the session FILE and return it as a plist.

The measure replays the journal of the session: the transcript of every
request is rebuilt the way the kernel builds it, and the report of the
provider is read from the records of the usage."
  (let* ((id (file-name-base file))
         (session (yeah-session-open id mtc-root))
         (records (yeah-session-records session))
         (task (mtc-first-task records))
         (sofar nil)
         (calls 0)
         (requests nil)
         (conversation 0)
         (usage-rows nil))
    (dolist (record records)
      (let ((delta (mtc-record-delta record task calls sofar)))
        (when delta
          (let ((request (plist-get delta :request)))
            (when request
              (push request requests)))
          (let ((n (plist-get delta :calls)))
            (when n
              (setq calls (+ calls n))))
          (let ((row (plist-get delta :usage)))
            (when row
              (push row usage-rows)))
          (let ((n (plist-get delta :conversation)))
            (when n
              (setq conversation (+ conversation n))))))
      (push record sofar))
    (setq requests (nreverse requests))
    (setq usage-rows (nreverse usage-rows))
    (let* ((n (length requests))
           (sent (apply #'+ (mapcar (lambda (r) (plist-get r :text)) requests)))
           (transcript-total
            (apply #'+ (mapcar (lambda (r) (plist-get r :transcript)) requests)))
           (prompt-total (apply #'+ (mapcar (lambda (r) (plist-get r :prompt)) requests)))
           (reported-in (apply #'+ (mapcar (lambda (r) (plist-get r :input)) usage-rows)))
           (reported-out (apply #'+ (mapcar (lambda (r) (plist-get r :output)) usage-rows)))
           (reported-cached
            (apply #'+ (mapcar (lambda (r) (plist-get r :cached)) usage-rows)))
           (wire (+ sent (* n mtc-static-tokens)))
           (conversation-total (+ mtc-static-tokens conversation))
           (size (yeah-context-size records))
           (usage (yeah-context-usage records)))
      (princ (format "%-10s requests=%-4d calls=%-4d | sent=%-9d (static %d x %d) | transcript=%-8d prompt=%-7d | reported in=%-8d out=%-7d cached=%-8d | wire=%-9d conversation=%-9d ratio=%.1f | kernel ctx=%d (est=%d latest=%d)\n"
                     id n calls sent mtc-static-tokens n
                     transcript-total prompt-total
                     reported-in reported-out reported-cached
                     wire conversation-total
                     (if (> conversation-total 0) (/ (float wire) conversation-total) 0.0)
                     size
                     (plist-get usage :estimated)
                     (plist-get usage :latest)))
      (list :id id :requests n :calls calls
            :sent sent :transcript transcript-total :prompt prompt-total
            :reported-in reported-in :reported-out reported-out
            :reported-cached reported-cached
            :wire wire :conversation conversation-total
            :ctx size))))

(mtc-section "the live runs")

(defvar mtc-reports nil
  "The measure of every session that was read.")

(dolist (file (sort (directory-files (expand-file-name "sessions" mtc-root) t "\\.jsonl\\'")
                     #'string<))
  (let ((report (mtc-session-report file)))
    (when report
      (push report mtc-reports))))

(defun mtc-crossing (file)
  "Return the point of the session FILE where the measure of the kernel crossed its budget.

The measure of the kernel is the window the model reads, floored by the
report of the provider: the journal may grow without the window growing,
and the point where the measure crosses the budget is the point where the
run compacts its context."
  (let* ((id (file-name-base file))
         (session (yeah-session-open id mtc-root))
         (records (yeah-session-records session))
         (calls 0)
         (crossed nil)
         (index 0))
    (catch 'done
      (while (< index (length records))
        (let ((record (nth index records)))
          (when (equal "tool-end" (plist-get record :type))
            (setq calls (1+ calls)))
          (when (and (not crossed)
                     (zerop (mod index 25))
                     (> (yeah-context-size (cl-subseq records 0 (1+ index)))
                        yeah-context-default-budget))
            (setq crossed (list :records index :calls calls)))
          (setq index (1+ index)))))
    (when crossed
      (princ (format "%-10s the measure of the kernel crossed %d at record %d, after %d calls of the tools (of %d in all)\n"
                     id yeah-context-default-budget
                     (plist-get crossed :records) (plist-get crossed :calls) calls)))
    crossed))

(mtc-section "where the measure of the kernel crosses its budget")

(dolist (file (sort (directory-files (expand-file-name "sessions" mtc-root) t "\\.jsonl\\'")
                     #'string<))
  (mtc-crossing file))

(mtc-section "the summary")

(setq mtc-reports (nreverse mtc-reports))

(let* ((requests (apply #'+ (mapcar (lambda (r) (plist-get r :requests)) mtc-reports)))
       (calls (apply #'+ (mapcar (lambda (r) (plist-get r :calls)) mtc-reports)))
       (sent (apply #'+ (mapcar (lambda (r) (plist-get r :sent)) mtc-reports)))
       (transcript (apply #'+ (mapcar (lambda (r) (plist-get r :transcript)) mtc-reports)))
       (reported-in (apply #'+ (mapcar (lambda (r) (plist-get r :reported-in)) mtc-reports)))
       (reported-out (apply #'+ (mapcar (lambda (r) (plist-get r :reported-out)) mtc-reports)))
       (wire (apply #'+ (mapcar (lambda (r) (plist-get r :wire)) mtc-reports)))
       (conversation (apply #'+ (mapcar (lambda (r) (plist-get r :conversation)) mtc-reports))))
  (princ (format "requests=%d calls=%d\n" requests calls))
  (princ (format "tokens of the prompts of the requests: %d (transcript %d, prompt %d)\n"
                 sent transcript (- sent transcript)))
  (princ (format "tokens of the static part: %d per request, %d in all\n"
                 mtc-static-tokens (* requests mtc-static-tokens)))
  (princ (format "tokens the provider counted as new: input=%d output=%d\n"
                 reported-in reported-out))
  (princ (format "tokens Yeah put on the wire: %d\n" wire))
  (princ (format "tokens one conversation would have carried: %d\n" conversation))
  (princ (format "the wire carries %.1f times the conversation\n"
                 (if (> conversation 0) (/ (float wire) conversation) 0.0)))
  (princ (format "the provider counted %.1f%% of the prompt as new, the rest came from its cache\n"
                 (if (> sent 0) (* 100 (/ (float reported-in) sent)) 0.0))))

(provide 'measure-the-context)
;;; measure-the-context.el ends here
