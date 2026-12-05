;;; test-yeah-journal.el --- ERT tests for yeah-journal -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(defun yeah-journal-test--view (&optional assistant)
  "Return a small journal VIEW with ASSISTANT as its final answer."
  (yeah-ui-view
   (list (list :type "user-message" :id 1 :payload "hello")
         (list :type "tool-request" :id 2 :tool "read"
               :args "(\"/tmp/example\")" :tool_call_id "call-1")
         (list :type "permission-request" :id 3 :action "read"
               :resource "/tmp/example" :tool_call_id "call-1")
         (list :type "permission-decision" :id 4 :action "read"
               :resource "/tmp/example" :effect "allow"
               :tool_call_id "call-1")
         (list :type "tool-end" :id 5 :tool "read" :ok t :payload "ok"
               :tool_call_id "call-1")
         (list :type "assistant-message" :id 6
               :payload (or assistant "done")))))

(defun yeah-journal-test--driver (&optional record)
  "Return a journal DRIVER sending calls to RECORD."
  (let ((record (or record (lambda (_call) nil))))
    (list :ask (lambda (text _context _callback)
                 (funcall record (list :ask text))
                 t)
          :steer (lambda (text _context _callback)
                   (funcall record (list :steer text))
                   t)
          :cancel (lambda (_callback)
                    (funcall record (list :cancel))
                    t)
          :capabilities '(:ask :steer :cancel))))

(ert-deftest yeah-journal-open-renders-a-readable-read-only-transcript ()
  (let* ((calls nil)
         (journal (yeah-journal-open (yeah-journal-test--driver calls)
                                      (yeah-journal-test--view))))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should (derived-mode-p 'yeah-journal-mode))
          (should buffer-read-only)
          (should (string-match-p "\\* User" (buffer-string)))
          (should (string-match-p "hello" (buffer-string)))
          (should (string-match-p "\\* Activity" (buffer-string)))
          (should (string-match-p "read" (buffer-string)))
          (should (string-match-p "\\* Yeah" (buffer-string)))
          (should (string-match-p "done" (buffer-string)))
          (should header-line-format))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-shows-a-run-that-never-finished ()
  "A run that ended without the effect says so in the transcript."
  (let* ((calls nil)
         (view (list :session (list :title "t" :project "" :placement "attached"
                                    :profile "build" :model "m")
                     :status (list :state 'unfinished :active-tool-count 0
                                   :error nil)
                     :blocks (list (list :kind :unfinished :id "b1"
                                         :event-id 3 :timestamp "t" :run-id "r"
                                         :turn-id "tn" :parent-event-id nil
                                         :text "the model described its next step"
                                         :reason "the nudge budget was spent"))
                     :pending-approvals nil
                     :pending-inputs nil
                     :usage (list :input nil :output nil :reported-p nil
                                 :estimated nil)
                     :capabilities nil))
         (journal (yeah-journal-open (yeah-journal-test--driver calls) view)))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should (string-match-p "Not finished" (buffer-string)))
          (should (string-match-p "the nudge budget was spent" (buffer-string)))
          (should (string-match-p "unfinished" (format "%s" header-line-format))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-header-keeps-status-before-long-metadata ()
  (let* ((project "Очень-длинный-путь-проекта-который-не-помещается-в-окне")
         (view (list :session (list :title "Очень длинное название сессии"
                                    :project project
                                    :placement "attached"
                                    :profile "build"
                                    :model "provider/model-with-a-long-name")
                     :status (list :state "running")
                     :usage (list :input nil :output nil :reported-p nil)))
         (header (yeah-journal--header view))
         (project-part
          (seq-find (lambda (part)
                      (eq (get-text-property 0 'face part) 'dired-header))
                    header))
         (state-index
          (cl-position-if (lambda (part)
                            (eq (get-text-property 0 'face part) 'mode-line))
                          header))
         (project-index
          (cl-position-if (lambda (part)
                            (eq (get-text-property 0 'face part) 'dired-header))
                          header)))
    (should project-part)
    (should (< state-index project-index))
    (should (string-suffix-p "…" (substring-no-properties project-part)))
    (should (equal project (get-text-property 0 'help-echo project-part)))
    (should (string-match-p "running"
                            (mapconcat (lambda (part)
                                         (if (stringp part)
                                             (substring-no-properties part)
                                           ""))
                                       header "")))))

(ert-deftest yeah-journal-update-preserves-a-reading-place ()
  (let* ((journal (yeah-journal-open
                   (yeah-journal-test--driver)
                   (yeah-journal-test--view)))
         (buffer (yeah-journal-buffer journal)))
    (unwind-protect
        (progn
          (with-current-buffer buffer
            (goto-char (point-min))
            (search-forward "hello")
            (goto-char (match-beginning 0)))
          (let ((point (with-current-buffer buffer (point))))
            (yeah-journal-update journal (yeah-journal-test--view "changed"))
            (yeah-journal--flush-pending journal)
            (should (= point (with-current-buffer buffer (point))))
            (should (string-match-p "changed" (with-current-buffer buffer
                                                 (buffer-string))))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-update-replaces-only-the-changed-block ()
  (let* ((journal (yeah-journal-open
                   (yeah-journal-test--driver)
                   (yeah-journal-test--view)))
         (buffer (yeah-journal-buffer journal)))
    (unwind-protect
        (progn
          (yeah-journal-update journal (yeah-journal-test--view "changed"))
          (yeah-journal--flush-pending journal)
          (with-current-buffer buffer
            (should (string-match-p "hello" (buffer-string)))
            (should (string-match-p "changed" (buffer-string)))
            (should-not (string-match-p "\\* Yeah\ndone" (buffer-string)))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-driver-actions-are-called-once ()
  (let ((calls nil))
    (let* ((record (lambda (call) (setq calls (append calls (list call)))))
           (journal (yeah-journal-open
                     (yeah-journal-test--driver record)
                     (yeah-journal-test--view))))
      (unwind-protect
          (progn
            (yeah-journal-ask journal "do it")
            (yeah-journal-steer journal "wait")
            (yeah-journal-cancel journal)
            (should (equal (length calls) 3))
            (should (equal (plist-get (nth 0 calls) :ask) "do it"))
            (should (equal (plist-get (nth 1 calls) :steer) "wait")))
        (yeah-journal-close journal)))))

(ert-deftest yeah-journal-unsupported-capability-is-explicit ()
  (let ((journal (yeah-journal-open
                  (list :capabilities '(:ask))
                  (yeah-journal-test--view))))
    (unwind-protect
        (should-error (yeah-journal-cancel journal) :type 'user-error)
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-navigation-moves-between-blocks ()
  (let* ((journal (yeah-journal-open
                   (yeah-journal-test--driver)
                   (yeah-journal-test--view)))
         (buffer (yeah-journal-buffer journal)))
    (unwind-protect
        (with-current-buffer buffer
          (goto-char (point-min))
          (yeah-journal-goto-next)
          (should (> (point) (point-min)))
          (let ((second (point)))
            (yeah-journal-goto-next)
            (should (> (point) second))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-close-cancels-a-pending-update ()
  (let ((journal (yeah-journal-open
                  (yeah-journal-test--driver)
                  (yeah-journal-test--view))))
    (yeah-journal-update journal (yeah-journal-test--view "later"))
    (should (yeah-journal-timer journal))
    (yeah-journal-close journal)
    (should-not (yeah-journal-timer journal))
    (should-not (yeah-journal-pending journal))))

(provide 'test-yeah-journal)
;;; test-yeah-journal.el ends here

(defun yeah-journal-test--machinery-view ()
  "Return a VIEW that carries the bookkeeping of a run and one exchange."
  (yeah-ui-view
   (list (list :type "header" :id 0 :session_id "s" :project "/tmp/p"
               :placement "attached" :profile "build" :model "m")
         (list :type "input-queued" :id 1)
         (list :type "input-taken" :id 2)
         (list :type "turn-start" :id 3)
         (list :type "user-message" :id 4 :payload "hello")
         (list :type "assistant-message" :id 5 :payload "done")
         (list :type "turn-end" :id 6 :state "completed")
         (list :type "usage-summary" :id 7 :input 10 :output 2 :model "m")
         (list :type "todo" :id 8 :items
               (list (list :text "a" :status "done")))
         (list :type "frobnicate" :id 9 :mystery (list :deep (list :data))))))

(ert-deftest yeah-journal-chat-view-renders-bookkeeping-as-dim-lines ()
  "No raw record reaches the buffer; the machinery reads as quiet lines."
  (let ((journal (yeah-journal-open (yeah-journal-test--driver nil)
                                     (yeah-journal-test--machinery-view)
                                     "*Yeah machinery chat*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (let ((text (buffer-string)))
            (should (string-match-p "· prompt queued" text))
            (should (string-match-p "· turn started" text))
            (should (string-match-p "· turn completed" text))
            (should (string-match-p "· 10 in / 2 out total · m" text))
            (should (string-match-p "· todo: 1 of 1 done" text))
            (should (string-match-p "· frobnicate event" text))
            ;; the raw record never reaches the person
            (should-not (string-match-p "(:type" text))
            (should-not (string-match-p "mystery" text))
            ;; the conversation is still the conversation
            (should (string-match-p "\\* User" text))
            (should (string-match-p "\\* Yeah" text)))
          ;; the header names the view and the keys of the input
          (let ((header (format "%s" header-line-format)))
            (should (string-match-p "chat" header))
            (should (string-match-p "a ask" header))
            (should (string-match-p "v view" header))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-bookkeeping-can-hide-in-chat-and-return-in-journal ()
  "`yeah-journal-bookkeeping' moves the machinery out of the chat view,
and `v' brings it back in the journal view."
  (let ((journal (yeah-journal-open (yeah-journal-test--driver nil)
                                     (yeah-journal-test--machinery-view)
                                     "*Yeah machinery hide*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (let ((yeah-journal-bookkeeping 'hide))
            (yeah-journal-full-render journal)
            (should-not (string-match-p "· prompt queued" (buffer-string)))
            (should (string-match-p "\\* User" (buffer-string))))
          ;; `v': the journal view always shows the machinery
          (yeah-journal-toggle-view)
          (should (eq yeah-journal--view-level 'journal))
          (should (string-match-p "· prompt queued" (buffer-string)))
          ;; and `v' again returns to the chat view
          (yeah-journal-toggle-view)
          (should (eq yeah-journal--view-level 'chat))
          (should (string-match-p "· prompt queued" (buffer-string))))
      (yeah-journal-close journal))))
