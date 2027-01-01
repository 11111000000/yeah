;;; check-the-kernel-settles-the-handoff-at-the-spent-budget.el --- the kernel settles the handoff at the spent budget -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Wave i338: at the spent output budget the kernel settles the handoff
;; itself from the checkpoint file -- it refreshes the file with the
;; last words of the run and hands off from it, and the calls of the
;; crossing batch are not executed.  The measured road this replaces:
;; 36 responses whose calls died budget-refused carried 171K output
;; tokens, six handoffs broke on the size limits at death, and the
;; state was written only after the refusal (the journals of
;; 2026-12-31).
;;
;; The run here rides the production geometry: the budget is 32768
;; tokens explicitly, the delivery reserve keeps its share (0.2, floor
;; 4096), so the work line is 26214 and the checkpoint rides at 21299
;; (65 percent).  The model is a FAKE: ask 1 runs a probe and spends
;; 15000 tokens, ask 2 spends 7000 more -- the settle of the second
;; batch crosses the 65 percent and the checkpoint rides -- and ask 3
;; asks for the same probe with 6000 more: the budget is spent, the
;; kernel refreshes the checkpoint and settles the handoff, and the
;; continuation answers in words and completes the chain.  Every
;; scripted response stays under the bound of one response (16384
;; tokens): a response that reaches the bound is treated as cut by the
;; provider and its calls are refused before the budget guard reads
;; them.  No network is touched.
;;
;; Six things are checked here.
;;
;; 1. The journal holds one handoff whose summary names the kernel
;;    settlement, and its next step and state name the checkpoint file.
;; 2. Two checkpoints of the output budget rode: the 65-percent one and
;;    the kernel refresh -- the same file, and the refresh carries
;;    `:at_spent'.
;; 3. The checkpoint file exists and names the spent-budget write.
;; 4. The checkpoint precedes the handoff; the crossing batch's probe
;;    is journaled as refused, and the handler ran once.
;; 5. The run ended `handed-off', the controller queued the
;;    continuation itself, and the chain ended `completed'.
;; 6. The demand road of the spent budget never landed beside the
;;    kernel road.
;;
;; CONTROL (run by hand, never in CI):
;;
;;   cp lib/yeah-turn.el /tmp/yeah-turn.el.i338-backup
;;   sed -i 's|(yeah-turn--kernel-handoff-p turn new)|nil|' lib/yeah-turn.el
;;   ./scripts/dev check tests/checks/check-the-kernel-settles-the-handoff-at-the-spent-budget.el
;;   cp /tmp/yeah-turn.el.i338-backup lib/yeah-turn.el
;;   cmp lib/yeah-turn.el /tmp/yeah-turn.el.i338-backup
;;
;; With the predicate answered nil the kernel road never fires and the
;; demand road completes the run: the check answers 1 with no handoff
;; on the record.  With it back the check answers 0 and the file is
;; byte-identical.  Never `git checkout --' a file that holds
;; uncommitted work.
;;
;; Exit codes: 0 -- the kernel settled the handoff and the chain
;; completed; 1 -- it did not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-control)
(require 'yeah-events)
(require 'yeah-input)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defconst yeah-check--budget 32768
  "The budget of the output tokens of the run of the check.
The production default's scale, named explicitly: with the delivery
reserve at its share (0.2, floor 4096) the work line is 26214 and the
checkpoint rides at 21299.")

(defvar yeah-check--probe-runs 0
  "How many times the probe tool of the check actually ran.")

(defun yeah-check--probe ()
  "Register the tools of the check and allow them."
  (yeah-tools-reset-for-test)
  (yeah-perm-rules-reset-for-test)
  (setq yeah-check--probe-runs 0)
  (yeah-tools-register
   (list :name "probe" :description "probe"
         :input (list (list :name "step" :type 'string))
         :handler (lambda (step)
                    (cl-incf yeah-check--probe-runs)
                    (format "the output of the probe %s" step))))
  (dolist (tool '("probe" "finish" "handoff"))
    (yeah-perm-rules-add (yeah-perm-rule-make tool "*" 'allow))))

(defvar yeah-check--asked 0
  "How many answers the fake model gave.")

(defun yeah-check--answer (callback)
  "Give CALLBACK the next scripted response of the check.
Ask 1 spends 22000 tokens, ask 2 spends 5000 more -- the budget dies
behind the second -- and after them the continuation answers in words.
Every tool-call answer carries the continuation that plays the next
answer in a tick: the continuation is the wire of a scripted run."
  (setq yeah-check--asked (1+ yeah-check--asked))
  (cond
   ((= yeah-check--asked 1)
    (funcall callback
             (list 'tool-call
                   (list (list :name "probe")
                         (list "step-1")
                         (lambda (_value)
                           (run-at-time 0 nil
                                        (lambda ()
                                          (yeah-check--answer callback))))))
             (list :yeah-usage
                   (list :input 100 :output 15000 :cache 0 :cached 0))))
   ((= yeah-check--asked 2)
    (funcall callback
             (list 'tool-call
                   (list (list :name "probe")
                         (list "step-2")
                         (lambda (_value)
                           (run-at-time 0 nil
                                        (lambda ()
                                          (yeah-check--answer callback))))))
             (list :yeah-usage
                   (list :input 100 :output 7000 :cache 0 :cached 0))))
   ((= yeah-check--asked 3)
    (funcall callback
             (list 'tool-call
                   (list (list :name "probe")
                         (list "step-3")
                         (lambda (_value) nil)))
             (list :yeah-usage
                   (list :input 100 :output 6000 :cache 0 :cached 0))))
   (t
    (funcall callback
             "The continuation read the checkpoint file and finished the task."))))

(defun yeah-check--transport (_prompt callback)
  "Run the scripted road of the check on CALLBACK."
  (yeah-check--answer callback))

(defun yeah-check--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(defun yeah-check--of-type (records type)
  "Return the records of TYPE in RECORDS."
  (cl-remove-if-not (lambda (record) (equal type (plist-get record :type)))
                    records))

(defun yeah-check--wait (control)
  "Wait until the controller of the check is idle, or twenty seconds pass."
  (let ((deadline (+ (float-time) 20)))
    (while (and (or (yeah-control-active-turn control)
                    (/= 0 (length (yeah-control-pending control))))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(let* ((failures nil)
       (root (make-temp-file "yeah-kernel-handoff" t))
       (yeah-input-directory root)
       (session (yeah-session-open "kernel-handoff" root))
       (yeah-turn-default-max-output yeah-check--budget)
       (control (yeah-control-new session #'yeah-check--transport nil 60000 0))
       (first-id nil))
  (unwind-protect
      (progn
        (yeah-check--probe)
        (setq first-id (yeah-control-submit control "do the large task"))
        (yeah-check--wait control)
        (when-let* ((run (yeah-control-active-turn control)))
          (unless (yeah-turn-done run)
            (ignore-errors (yeah-turn-cancel run "the check is over"))))
        (let* ((records (yeah-check--records root "kernel-handoff"))
               (handoffs (yeah-check--of-type records "handoff"))
               (handoff (car handoffs))
               (checkpoints (yeah-check--of-type records "budget-checkpoint"))
               (percent (cl-remove-if-not
                         (lambda (record) (plist-get record :percent))
                         checkpoints))
               (checkpoint (car percent))
               (refresh (cadr percent))
               (turn-ends (yeah-check--of-type records "turn-end"))
               (tool-ends (yeah-check--of-type records "tool-end"))
               (queued (yeah-check--of-type records "input-queued"))
               (path (and checkpoint (plist-get checkpoint :path)))
               (checkpoint-index
                (and checkpoint (cl-position checkpoint records :test #'equal)))
               (handoff-index
                (and handoff (cl-position handoff records :test #'equal))))
          (unless (= 1 (length handoffs))
            (push (format "the journal holds %d handoff events, expected 1"
                          (length handoffs))
                  failures))
          (when handoff
            (unless (string-match-p "kernel settled this handoff"
                                    (format "%s" (plist-get handoff :summary)))
              (push "the handoff does not name the kernel settlement" failures))
            (unless (string-match-p "named files that do not exist"
                                    (format "%s" (plist-get handoff :state)))
              ;; the settlement must not label the checkpoint file it
              ;; just wrote as missing (wave i341)
              nil)
            (when (string-match-p "named files that do not exist"
                                  (format "%s" (plist-get handoff :state)))
              (push "the settled handoff labels its own checkpoint file as missing"
                    failures))
            (unless path
              (push "the checkpoint holds no path" failures))
            (when path
              (unless (string-match-p (regexp-quote path)
                                      (format "%s" (plist-get handoff :next_step)))
                (push "the handoff's next step does not name the checkpoint file"
                      failures))
              (unless (string-match-p (regexp-quote path)
                                      (format "%s" (plist-get handoff :state)))
                (push "the handoff's state does not name the checkpoint file"
                      failures))
              (unless (= 0 (plist-get handoff :depth))
                (push "the handoff does not name depth 0" failures))
              (unless (equal first-id (plist-get handoff :parent_input_id))
                (push "the handoff does not name the parent input" failures))))
          (unless (= 2 (length percent))
            (push (format "the journal holds %d checkpoint records with a percent, expected 2"
                          (length percent))
                  failures))
          (when checkpoint
            (unless (eq 65 (plist-get checkpoint :percent))
              (push (format "the checkpoint rode at %S percent, not 65"
                            (plist-get checkpoint :percent))
                    failures))
            (when (plist-get checkpoint :at_spent)
              (push "the 65-percent checkpoint is marked as the spent-budget write"
                    failures)))
          (when refresh
            (unless (plist-get refresh :at_spent)
              (push "the refresh carries no at_spent mark" failures))
            (unless (and path (equal path (plist-get refresh :path)))
              (push "the kernel refreshed a different file than the checkpoint named"
                    failures)))
          (unless (and path (file-exists-p path))
            (push (format "the checkpoint is not a file on disk: %S" path)
                  failures))
          (when (and path (file-exists-p path))
            (with-temp-buffer
              (insert-file-contents path)
              (unless (string-match-p "Checkpoint at the spent budget: yes"
                                      (buffer-string))
                (push "the refreshed file does not name the spent-budget write"
                      failures))))
          (when (and checkpoint-index handoff-index)
            (unless (< checkpoint-index handoff-index)
              (push "the handoff precedes the checkpoint in the journal"
                    failures)))
          (unless (= 2 (cl-count-if
                        (lambda (record)
                          (and (equal "probe" (plist-get record :tool))
                               (eq t (plist-get record :ok))))
                        tool-ends))
            (push "the executed probe calls are not on the record exactly twice"
                  failures))
          (unless (= 1 (cl-count-if
                        (lambda (record)
                          (and (equal "probe" (plist-get record :tool))
                               (eq :false (plist-get record :ok))))
                        tool-ends))
            (push "the crossing batch's probe is not journaled as refused"
                  failures))
          (unless (= 2 yeah-check--probe-runs)
            (push (format "the probe handler ran %d times, expected 2"
                          yeah-check--probe-runs)
                  failures))
          (unless (cl-find-if
                   (lambda (record)
                     (equal "handed-off" (plist-get record :state)))
                   turn-ends)
            (push "no turn ended handed-off" failures))
          (unless (cl-find-if
                   (lambda (record)
                     (equal "completed" (plist-get record :state)))
                   turn-ends)
            (push "the continuation did not end completed" failures))
          (unless (cl-find-if
                   (lambda (record)
                     (and (equal "assistant-message" (plist-get record :type))
                          (string-match-p "finished the task"
                                          (or (plist-get record :payload) ""))))
                   records)
            (push "the person never read the answer of the continuation"
                  failures))
          (unless (cl-find-if
                   (lambda (record)
                     (equal 1 (plist-get (plist-get record :frozen)
                                         :micro-run-depth)))
                   queued)
            (push "the continuation does not carry the frozen chain keys"
                  failures))
          (unless (= 4 yeah-check--asked)
            (push (format "the fake model answered %d times, expected 4"
                          yeah-check--asked)
                  failures))
          (when (cl-find-if
                 (lambda (record)
                   (and (equal "nudge" (plist-get record :type))
                        (string-match-p
                         "budget of the output tokens of this run is spent"
                         (format "%s" (or (plist-get record :payload) "")))))
                 records)
            (push "the demand road of the spent budget landed beside the kernel road"
                  failures))))
    (when-let* ((run (yeah-control-active-turn control)))
      (ignore-errors (yeah-turn-cancel run "the check is over")))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "kernel handoff: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-kernel-settles-the-handoff-at-the-spent-budget.el ends here
