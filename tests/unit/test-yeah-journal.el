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
          (should (string-match-p "unfinished"
                                  (format "%s" (yeah-journal--mode-line)))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-header-fits-and-the-mode-line-carries-the-pulse ()
  "The header names the session and fits the window; the mode line
names the run."
  (let* ((project "Очень-длинный-путь-проекта-который-не-помещается-в-окне")
         (view (list :session (list :title (make-string 120 ?З)
                                    :project project
                                    :placement "attached"
                                    :profile "build"
                                    :model "provider/model-with-a-long-name")
                     :status (list :state 'running)
                     :usage (list :input 1719980 :output 527244 :reported-p t)))
         (header (yeah-journal--header view 80))
         (header-text
          (mapconcat (lambda (part)
                       (if (stringp part) (substring-no-properties part) ""))
                     header ""))
         (mode-line (yeah-mode-line-journal view)))
    ;; the header fits the width it was asked to fit
    (should (<= (string-width header-text) 80))
    ;; the identity and the menu hint survive
    (should (string-match-p "Yeah" header-text))
    (should (string-match-p "chat" header-text))
    (should (string-match-p "? menu" header-text))
    (should (string-match-p "…" header-text))
    (should (string-match-p "З" header-text))
    ;; the full hints do not fit 80 columns: the short hint rides
    (should (string-match-p "? menu" header-text))
    (should-not (string-match-p "a ask" header-text))
    ;; the pulse rides in the mode line, in human units
    (should (string-match-p "running"
                            (mapconcat (lambda (part)
                                         (if (stringp part)
                                             (substring-no-properties part)
                                           ""))
                                       mode-line "")))
    (should (string-match-p "model-with-a-long-name"
                            (mapconcat (lambda (part)
                                         (if (stringp part)
                                             (substring-no-properties part)
                                           ""))
                                       mode-line "")))
    (should (string-match-p "1.7M in / 527K out"
                            (mapconcat (lambda (part)
                                         (if (stringp part)
                                             (substring-no-properties part)
                                           ""))
                                       mode-line "")))))

(ert-deftest yeah-journal-mode-line-counts-and-raises-the-waiting-questions ()
  "The state of the mode line names how many questions wait, and the
word is the road that raises the view: a person who reads
`awaiting-approval' can act on it without hunting the buffer the
question lives in.  The mode line is the one place the kernel owns on
every surface that shows the journal."
  (let* ((view (list :session (list :model "provider/model")
                     :status (list :state 'awaiting-approval
                                   :pending-approval-count 2)
                     :usage (list :input 0 :output 0 :reported-p t)))
         (mode-line (yeah-mode-line-journal view))
         (state (car (cl-remove-if-not
                      (lambda (part)
                        (and (stringp part)
                             (not (string-empty-p (substring-no-properties
                                                   part)))))
                      mode-line)))
         (text (substring-no-properties state)))
    (should (string-match-p "awaiting-approval·2" text))
    (let ((map (get-text-property 0 'keymap state)))
      (should (keymapp map))
      (should (eq (lookup-key map [mode-line mouse-1])
                  'yeah-approval-ui-raise))))
  ;; a state with no count keeps the plain word and no keymap
  (let* ((view (list :session (list :model "provider/model")
                     :status (list :state 'running)
                     :usage (list :input 0 :output 0 :reported-p t)))
         (state (car (cl-remove-if-not
                      (lambda (part)
                        (and (stringp part)
                             (not (string-empty-p (substring-no-properties
                                                   part)))))
                      (yeah-mode-line-journal view)))))
    (should (string-match-p "running" (substring-no-properties state)))
    (should-not (get-text-property 0 'keymap state))))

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
            (should-not (string-match-p "\\* Yeah[^\n]*\ndone" (buffer-string)))))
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

(ert-deftest yeah-journal-a-waiting-question-keeps-the-pulse-alive ()
  "The run is alive while it waits for the person: the indicator and
its clock keep going, and the state word waits with them."
  (let* ((waiting
          (list :session (list :title "t" :project "" :placement "attached"
                               :profile "build" :model "m")
                :status (list :state 'awaiting-approval
                              :pending-approval-count 1)
                :blocks nil :pending-approvals '(question) :pending-inputs nil
                :usage (list :input nil :output nil :reported-p nil)))
         (journal (let (noninteractive)
                    (yeah-journal-open (yeah-journal-test--driver) waiting
                                       "*Yeah waiting pulse*"))))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should (member "awaiting-approval" yeah-journal--live-states))
          (should yeah-journal--spinner-timer)
          (should (string-match-p "awaiting-approval"
                                  (format "%s" (yeah-journal--mode-line)))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-a-waiting-question-is-not-a-run-still-working ()
  "A journal whose run already ended stops the pulse: no indicator
runs on a dead session."
  (let* ((done
          (list :session (list :title "t" :project "" :placement "attached"
                               :profile "build" :model "m")
                :status (list :state 'completed :pending-approval-count 0)
                :blocks nil :pending-approvals nil :pending-inputs nil
                :usage (list :input nil :output nil :reported-p nil)))
         (journal (let (noninteractive)
                    (yeah-journal-open (yeah-journal-test--driver) done
                                       "*Yeah done pulse*"))))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should-not yeah-journal--spinner-timer))
      (yeah-journal-close journal))))

;;;; Copying the body of a section (wave i260)

(defmacro yeah-journal-test--with-copy (view &rest body)
  "Run BODY in a journal of VIEW that starts with an empty kill ring."
  (declare (indent 1))
  `(let* ((journal (yeah-journal-open (yeah-journal-test--driver)
                                      ,view "*Yeah copy*"))
          (kill-ring nil)
          (kill-ring-yank-pointer nil)
          (inhibit-message t))
     (unwind-protect
         (with-current-buffer (yeah-journal-buffer journal)
           ,@body)
       (yeah-journal-close journal))))

(defun yeah-journal-test--copy-at (spot)
  "Put point after SPOT in the current journal and copy its section.
Return what reached the kill ring."
  (goto-char (point-min))
  (search-forward spot)
  (yeah-journal-copy-at-point)
  (car kill-ring))

(ert-deftest yeah-journal-copy-at-point-copies-the-words-of-a-later-message ()
  "A message of the person that follows an earlier turn begins with
the rule that separates the turns and then with its heading: both
are chrome.  The words alone reach the kill ring."
  (yeah-journal-test--with-copy
      (yeah-ui-view (list (list :type "user-message" :id 1 :payload "first")
                          (list :type "assistant-message" :id 2
                                :payload "an answer")
                          (list :type "user-message" :id 3
                                :payload "second message")))
    (should (equal "second message"
                   (yeah-journal-test--copy-at "second message")))))

(ert-deftest yeah-journal-copy-at-point-keeps-a-bullet-shaped-like-a-heading ()
  "The person writes Markdown, and a message may begin with a bullet
whose shape is the shape of a heading.  A heading is a line the
renderer tagged; the bullet is body and stays in the copy."
  (yeah-journal-test--with-copy
      (yeah-ui-view (list (list :type "user-message" :id 1
                                :payload "* buy milk\n* walk the dog")))
    (should (equal "* buy milk\n* walk the dog"
                   (yeah-journal-test--copy-at "walk the dog")))))

(ert-deftest yeah-journal-copy-at-point-copies-prose-as-it-was-recorded ()
  "The chat view types the prose of an answer.  The copy keeps the
words as they were recorded and none of the type."
  (let ((answer "- one\n- two\n\nsee **this**."))
    (yeah-journal-test--with-copy
        (yeah-ui-view (list (list :type "user-message" :id 1 :payload "a list?")
                            (list :type "assistant-message" :id 2
                                  :payload answer)))
      (should (equal answer (yeah-journal-test--copy-at "see"))))))

(ert-deftest yeah-journal-copy-at-point-copies-the-call-under-point ()
  "Point on a call of an activity copies the arguments and the result
of that call alone; point on the activity copies everything under
it, and the approval that follows is a block of its own."
  (yeah-journal-test--with-copy (yeah-journal-test--view)
    (let ((call (yeah-journal-test--copy-at "Arguments")))
      (should (string-prefix-p "   Arguments: (\"/tmp/example\")" call))
      (should (equal "   ok" (car (last (split-string call "\n"))))))
    (let ((whole (yeah-journal-test--copy-at "Activity")))
      (should (string-match-p "Arguments:" whole))
      (should (string-match-p "read" whole))
      (should-not (string-match-p "Approval" whole)))
    (should (equal "read  Approved\n   Resource: /tmp/example"
                   (yeah-journal-test--copy-at "Resource")))))

(ert-deftest yeah-journal-copy-at-point-copies-a-quiet-line-without-its-dot ()
  "A quiet one-line event opens no heading: the line is its own body,
and the dot that marks it stays behind."
  (yeah-journal-test--with-copy
      (yeah-ui-view (list (list :type "turn-start" :id 1)))
    (should (equal "turn started"
                   (yeah-journal-test--copy-at "turn started")))))

(ert-deftest yeah-journal-copy-at-point-refuses-what-has-no-body ()
  "Outside every block, and on a section without a body, the command
says so and copies nothing."
  (yeah-journal-test--with-copy
      (yeah-ui-view (list (list :type "user-message" :id 1 :payload "")
                          (list :type "assistant-message" :id 2
                                :payload "the answer")))
    (goto-char (point-min))
    (should-error (yeah-journal-copy-at-point) :type 'user-error)
    (should-not kill-ring)
    ;; an empty message is a heading without a body
    (should-error (yeah-journal-test--copy-at "User") :type 'user-error)
    (should-not kill-ring)
    (should (equal "the answer"
                   (yeah-journal-test--copy-at "the answer")))))

(ert-deftest yeah-journal-copy-at-point-rides-on-w ()
  "The key is the key of Magit: `w' copies the value of the section at
point.  The composer spends the same letter on withdrawing a prompt;
the two surfaces never share a keymap."
  (should (commandp #'yeah-journal-copy-at-point))
  (should (eq (lookup-key yeah-journal-mode-map (kbd "w"))
              #'yeah-journal-copy-at-point)))

(ert-deftest yeah-journal-tags-the-headings-it-draws ()
  "The stars the renderer draws carry the level of their heading; a
star the person typed carries no tag."
  (let ((heading (yeah-journal--heading-line 1 'default 'user "User"))
        (call (yeah-journal--render-tool
               (list :tool "read" :state "done" :result "ok")))
        (bullet (yeah-journal--prose "* not a heading")))
    (should (equal 1 (get-text-property 0 'yeah-journal-heading heading)))
    (should (equal 2 (get-text-property 0 'yeah-journal-heading call)))
    (should-not (get-text-property 0 'yeah-journal-heading bullet))))

;;;; The addresses of a conversation (wave i261)

(defmacro yeah-journal-test--with-links (opened view &rest body)
  "Run BODY in a journal of VIEW; `browse-url' records into OPENED."
  (declare (indent 2))
  `(let* ((,opened nil)
          (journal (yeah-journal-open (yeah-journal-test--driver)
                                      ,view "*Yeah links*"))
          (inhibit-message t))
     (cl-letf (((symbol-function 'browse-url)
                (lambda (url &rest _)
                  (push url ,opened))))
       (unwind-protect
           (with-current-buffer (yeah-journal-buffer journal)
             ,@body)
         (yeah-journal-close journal)))))

(defun yeah-journal-test--press-at (address key &optional leaves)
  "Press KEY on ADDRESS in the current journal, the way a person does.
The press goes through the keymap the address wears; a drag that
LEAVES the address is pressed when LEAVES is non-nil."
  (goto-char (point-min))
  (search-forward address)
  (let* ((position (if leaves (point-min) (1- (point))))
         (map (get-text-property (1- (point)) 'keymap))
         (binding (lookup-key map key))
         (drag (and (vectorp key)
                    (string-prefix-p "drag-"
                                     (symbol-name (aref key 0))))))
    (should binding)
    (if drag
        ;; a drag arrives with the event of its release; the position is
        ;; built by hand, because a buffer no window shows has no
        ;; position on the screen
        (funcall binding (list (aref key 0) (list (selected-window) position)))
      (funcall binding))))

(ert-deftest yeah-journal-address-drops-what-closes-the-sentence ()
  "The punctuation that closes a sentence ends an address; a closing
parenthesis stays while the address opened one; a scheme without a
host is no address."
  (dolist (case '(("https://example.org/x)." . "https://example.org/x")
                 ("https://example.org/a," . "https://example.org/a")
                 ("https://example.org/p\'." . "https://example.org/p")
                 ("https://example.org/d?q=1&e=2." . "https://example.org/d?q=1&e=2")
                 ("https://en.wikipedia.org/wiki/Foo_(bar)" . "https://en.wikipedia.org/wiki/Foo_(bar)")
                 ("https://en.wikipedia.org/wiki/Foo_(bar)." . "https://en.wikipedia.org/wiki/Foo_(bar)")
                 ("https://example.org" . "https://example.org")))
    (should (equal (cdr case) (yeah-journal--address (car case)))))
  (dolist (none '("https://." "https://" "https://,)"))
    (should-not (yeah-journal--address none))))

(ert-deftest yeah-journal-an-address-of-the-conversation-opens ()
  "RET on an address of a message opens it with `browse-url'.  The
address wears the face of a button, so a thing that opens looks like
it opens."
  (let (opened)
    (yeah-journal-test--with-links opened
        (yeah-ui-view (list (list :type "user-message" :id 1
                                  :payload "read https://example.org/doc")))
      (should (equal (list "https://example.org/doc")
                     (progn (yeah-journal-test--press-at
                             "https://example.org/doc" "\r")
                            opened)))
      (goto-char (point-min))
      (search-forward "https://example.org/doc")
      (should (button-at (1- (point))))
      (should (memq 'yeah-faces-button
                    (ensure-list (get-text-property (1- (point)) 'face)))))))

(ert-deftest yeah-journal-an-address-answers-the-finger-and-the-stylus ()
  "The address wears the one road of a pressed thing: the finger of a
phone arrives as `mouse-1', the stylus as `mouse-3', and a drag
answers only when its release stayed on the address -- a swipe that
began on it and left it opens nothing."
  (let (opened)
    (yeah-journal-test--with-links opened
        (yeah-ui-view (list (list :type "assistant-message" :id 1
                                  :payload "see https://example.org/doc")))
      (yeah-journal-test--press-at "https://example.org/doc" [mouse-1])
      (yeah-journal-test--press-at "https://example.org/doc" [mouse-3])
      (yeah-journal-test--press-at "https://example.org/doc" [drag-mouse-1])
      (yeah-journal-test--press-at "https://example.org/doc" [drag-mouse-3] t)
      (should (equal (make-list 3 "https://example.org/doc") opened)))))

(ert-deftest yeah-journal-the-punctuation-after-an-address-stays-plain ()
  "An address ends where the sentence closes: the bracket and the
dot that follow it are words, not roads.  A parenthesis the address
opened is part of it."
  (let (opened)
    (yeah-journal-test--with-links opened
        (yeah-ui-view (list (list :type "user-message" :id 1 :payload "links?")
                            (list :type "assistant-message" :id 2
                                  :payload "see https://example.org/x). and https://en.wikipedia.org/wiki/Foo_(bar) now.")))
      (goto-char (point-min))
      (search-forward "https://example.org/x")
      (should-not (button-at (point)))
      (should (equal "https://example.org/x"
                     (progn (yeah-journal-test--press-at
                             "https://example.org/x" "\r")
                            (car opened))))
      (goto-char (point-min))
      (search-forward "wiki/Foo_(bar)")
      (let ((button (button-at (1- (point)))))
        (should button)
        (should (equal "https://en.wikipedia.org/wiki/Foo_(bar)"
                       (buffer-substring-no-properties
                        (button-start button) (button-end button))))))))

(ert-deftest yeah-journal-the-addresses-follow-the-answer ()
  "An answer that changes is drawn again: the address it dropped is
gone with its button, and the address it gained opens."
  (let (opened)
    (yeah-journal-test--with-links opened
        (yeah-ui-view (list (list :type "user-message" :id 1 :payload "links?")
                            (list :type "assistant-message" :id 2
                                  :payload "old https://example.org/first")))
      (yeah-journal-update
       journal
       (yeah-ui-view (list (list :type "user-message" :id 1 :payload "links?")
                           (list :type "assistant-message" :id 2
                                 :payload "new https://example.org/second"))))
      (yeah-journal--flush-pending journal)
      (should-not (string-match-p "example.org/first" (buffer-string)))
      (should (equal (list "https://example.org/second")
                     (progn (yeah-journal-test--press-at
                             "https://example.org/second" "\r")
                            opened))))))

(ert-deftest yeah-journal-the-journal-view-keeps-addresses-as-text ()
  "The journal view is the audit of what was recorded: an address
there is a word and opens nothing.  The chat view draws the button
again when the person returns to it."
  (let (opened)
    (yeah-journal-test--with-links opened
        (yeah-ui-view (list (list :type "assistant-message" :id 1
                                  :payload "see https://example.org/doc")))
      (yeah-journal-toggle-view)
      (goto-char (point-min))
      (search-forward "https://example.org/doc")
      (should-not (button-at (1- (point))))
      (should-not (button-at (point)))
      (yeah-journal-toggle-view)
      (yeah-journal-test--press-at "https://example.org/doc" "\r")
      (should (equal (list "https://example.org/doc") opened)))))

(ert-deftest yeah-journal-links-off-draws-no-button ()
  "A person who wants no road in the conversation sets
`yeah-journal-links' to nil: the words stay and nothing opens."
  (let ((yeah-journal-links nil)
        opened)
    (yeah-journal-test--with-links opened
        (yeah-ui-view (list (list :type "assistant-message" :id 1
                                  :payload "see https://example.org/doc")))
      (goto-char (point-min))
      (search-forward "https://example.org/doc")
      (should (string-match-p "https://example.org/doc" (buffer-string)))
      (should-not (button-at (1- (point))))
      (should-not opened))))

;;;; How far the reading place is from the end (wave i262)

(defun yeah-journal-test--mode-line-text ()
  "Return the text of the mode line of the current journal, one line.
The NANO composition answers one string and the plain line answers a
tree of parts; a check reads the words of either."
  (let ((parts (yeah-journal--mode-line))
        (words nil))
    (while parts
      (let ((part (pop parts)))
        (cond
         ((stringp part)
          (push (substring-no-properties part) words))
         ((consp part)
          (setq parts (append part parts))))))
    (string-join (nreverse words) "")))

(ert-deftest yeah-journal-mode-line-says-how-far-below-the-reading-place-is ()
  "Away from the end the mode line counts the lines below the reading
place; at the end it counts nothing, where the journal follows a new
output on its own.  A display that cannot be trusted with the arrow
reads the count in words."
  (let ((journal (yeah-journal-open
                  (yeah-journal-test--driver)
                  (yeah-ui-view (list (list :type "user-message" :id 1 :payload "one")
                                      (list :type "assistant-message" :id 2
                                            :payload "two\nthree")
                                      (list :type "user-message" :id 3 :payload "four")))
                  "*Yeah below*")))
    (unwind-protect
        (cl-letf (((symbol-function 'char-displayable-p)
                   (lambda (_glyph) nil)))
          (with-current-buffer (yeah-journal-buffer journal)
            (goto-char (point-min))
            (search-forward "one")
            ;; six lines begin below the line of the reading place: the
            ;; heading of the answer, its two lines, the rule, the
            ;; heading of the message and the message
            (should (equal 6 (yeah-journal--below-count)))
            (should (string-match-p "6 below"
                                    (yeah-journal-test--mode-line-text)))
            (goto-char (point-max))
            (should-not (yeah-journal--below-count))
            (should-not (string-match-p "below"
                                        (yeah-journal-test--mode-line-text)))
            ;; on the last line, short of its end, nothing stands below
            (goto-char (1- (point-max)))
            (should-not (yeah-journal--below-count))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-below-count-is-taken-once-per-change ()
  "The mode line asks on every redisplay and on every tick of the
live indicator: the count is taken once per change of the buffer and
of the place, not once per question."
  (let* ((walks 0)
         (journal (yeah-journal-open
                   (yeah-journal-test--driver)
                   (yeah-ui-view (list (list :type "user-message" :id 1 :payload "one")
                                       (list :type "assistant-message" :id 2
                                             :payload "two")))
                   "*Yeah below cache*")))
    (unwind-protect
        (cl-letf (((symbol-function 'line-number-at-pos)
                   (lambda (&rest _)
                     (setq walks (1+ walks))
                     3)))
          (with-current-buffer (yeah-journal-buffer journal)
            (goto-char (point-min))
            (search-forward "one")
            (dotimes (_ 5) (yeah-journal--below-count))
            ;; one walk numbers the place and the end of the transcript
            (should (= 2 walks))
            ;; the place moves
            (goto-char (point-min))
            (yeah-journal--below-count)
            (should (= 4 walks))
            ;; the buffer changes under the same place
            (let ((inhibit-read-only t))
              (insert-and-inherit " ")
              (delete-char -1))
            (yeah-journal--below-count)
            (should (= 6 walks))))
      (yeah-journal-close journal))))

;;;; The surfaces name their keys (wave i263)

(defun yeah-journal-test--menu-commands ()
  "Return the (KEY . COMMAND) pairs of the menu of the journal."
  (let (found)
    (cl-labels ((walk (object)
                  (cond
                   ;; transient 31: the suffix carries its plist on the
                   ;; tail -- (transient-suffix PLIST)
                   ((and (consp object) (eq (car object) 'transient-suffix))
                    (push (cons (plist-get (cdr object) :key)
                                (plist-get (cdr object) :command))
                          found))
                   ;; transient 30: the level rides before the class --
                   ;; (LEVEL transient-suffix PLIST)
                   ((and (consp object) (consp (cdr object))
                         (eq (cadr object) 'transient-suffix))
                    (let ((plist (nth 2 object)))
                      (push (cons (plist-get plist :key)
                                  (plist-get plist :command))
                            found)))
                   ((listp object) (mapc #'walk object))
                   ((vectorp object) (mapc #'walk object)))))
      (walk (get 'yeah-journal-menu 'transient--layout)))
    (nreverse found)))

(defun yeah-journal-test--header-text (view width)
  "Return the text of the header of VIEW composed for WIDTH columns."
  (mapconcat (lambda (part)
               (if (stringp part) (substring-no-properties part) ""))
             (yeah-journal--header view width) ""))

(ert-deftest yeah-journal-the-header-and-the-menu-name-the-copy-key ()
  "A key nobody names is a key nobody presses.  A window wide enough
for the full hints names `w copy'; a narrow window still folds the
hints to the menu alone and keeps the menu key.  The menu carries the
copy under the key of the journal."
  (let* ((view (yeah-ui-view (list (list :type "user-message" :id 1
                                             :payload "hi"))))
         (wide (yeah-journal-test--header-text
               view 120))
         (narrow (yeah-journal-test--header-text view 40))
         (menu (yeah-journal-test--menu-commands)))
    (should (string-match-p "w copy" wide))
    (should (string-match-p "a ask" wide))
    (should (string-match-p "? menu" narrow))
    (should-not (string-match-p "w copy" narrow))
    (should (<= (string-width narrow) 40))
    (should (equal 'yeah-journal-copy-at-point (cdr (assoc "w" menu))))
    (should (equal (lookup-key yeah-journal-mode-map (kbd "w"))
                   (cdr (assoc "w" menu))))))

(ert-deftest yeah-presentation-below-switches-the-word-off ()
  "The word of the lines below answers a presentation toggle, on by
default.  Off, the mode line is the pulse of before and the count is
not even taken."
  (let ((journal (yeah-journal-open
                  (yeah-journal-test--driver)
                  (yeah-ui-view (list (list :type "user-message" :id 1 :payload "one")
                                      (list :type "assistant-message" :id 2
                                            :payload "two")))
                  "*Yeah below off*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should (eq (default-value 'yeah-presentation-below) t))
          (should (get 'yeah-presentation-below 'custom-type))
          (goto-char (point-min))
          (search-forward "one")
          (cl-letf (((symbol-function 'char-displayable-p)
                     (lambda (_glyph) nil))
                    ;; the end of the transcript is asked first, the
                    ;; reading place second: five lines stand between
                    ((symbol-function 'line-number-at-pos)
                     (let ((asked 0))
                       (lambda (&rest _)
                         (setq asked (1+ asked))
                         (if (zerop (% asked 2)) 4 9)))))
            (let ((yeah-presentation-below nil))
              (should-not (string-match-p "below"
                                          (yeah-journal-test--mode-line-text)))
              (should-not (string-match-p "↓"
                                          (yeah-journal-test--mode-line-text))))
            (let ((yeah-presentation-below t))
              (should (string-match-p "below"
                                      (yeah-journal-test--mode-line-text))))))
      (yeah-journal-close journal))))

(provide 'test-yeah-journal)

(ert-deftest yeah-journal-display-result-elides-past-its-bound ()
  (let* ((big (make-string 200000 ?x))
         (text (yeah-journal--display-result big "  ")))
    (should (< (length text) (length big)))
    (should (string-prefix-p (substring big 0 100) text))
    (should (string-suffix-p (substring big -100) text))
    (should (string-match-p "characters elided" text))
    (should (string-match-p "journal-query" text)))
  (should (equal "small" (yeah-journal--display-result "small" "  "))))

(ert-deftest yeah-journal-render-tool-carries-the-bound ()
  (let* ((yeah-journal-tool-result-max-chars 1000)
         (text (yeah-journal--render-tool
                (list :tool "read" :state "done"
                      :result (make-string 50000 ?y)))))
    (should (< (length text) 52000))
    (should (string-match-p "characters elided" text))))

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
          (let ((header
                 (mapconcat
                  (lambda (part)
                    (if (stringp part) (substring-no-properties part) ""))
                  (yeah-journal--header
                   (yeah-journal-view (yeah-journal--current)) 120)
                  "")))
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

(ert-deftest yeah-journal-chat-hides-an-approval-nobody-was-asked ()
  "An approval the rules allowed without a question is machinery: the
chat view hides its heading, the journal view keeps it.  The phone walk
of 2026-12-29 read a wall of Approval headings for auto-allowed calls."
  (let* ((view (yeah-ui-view
                (list (list :type "header" :id 0 :session_id "s")
                      (list :type "tool-request" :id 1
                            :tool_call_id "c" :tool "probe" :args '("x"))
                      (list :type "permission-request" :id 2
                            :tool_call_id "c" :parent_event_id 1
                            :action "probe" :resource "x")
                      (list :type "permission-auto" :id 3
                            :tool_call_id "c" :parent_event_id 1
                            :action "probe" :resource "x" :effect "allow"))))
         (journal (yeah-journal-open (yeah-journal-test--driver)
                                     view "*Yeah auto approval*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should-not (string-match-p "Approval" (buffer-string)))
          (yeah-journal-toggle-view)
          (should (string-match-p "Approval" (buffer-string))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-auto-grant-sits-beside-its-call ()
  "A quiet auto grant follows the call it answers, not the whole
activity: the next call continues under the one Activity heading, and
the folded tool bodies leave the grant lines visible where they were
recorded."
  (let* ((view (yeah-ui-view
                (list
                 (list :type "header" :id 0 :session_id "s")
                 (list :type "user-message" :id 1 :payload "run both")
                 (list :type "tool-request" :id 2 :tool_call_id "call-a"
                       :tool "probe" :args '("a"))
                 (list :type "permission-auto" :id 3 :tool_call_id "call-a"
                       :action "probe" :resource "a" :effect "allow")
                 (list :type "tool-end" :id 4 :tool_call_id "call-a"
                       :tool "probe" :ok t :payload "first")
                 (list :type "tool-request" :id 5 :tool_call_id "call-b"
                       :tool "probe" :args '("b"))
                 (list :type "permission-auto" :id 6 :tool_call_id "call-b"
                       :action "probe" :resource "b" :effect "allow")
                 (list :type "tool-end" :id 7 :tool_call_id "call-b"
                       :tool "probe" :ok t :payload "second"))))
         (journal (yeah-journal-open (yeah-journal-test--driver)
                                     view "*Yeah auto grants*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (let* ((text (buffer-string))
                 (first-call (string-match "\\*\\* probe" text))
                 (first-grant (string-match
                               "probe a · allowed without a question" text))
                 (second-call (and first-grant
                                   (string-match "\\*\\* probe" text
                                                 (1+ first-grant))))
                 (second-grant (string-match
                                "probe b · allowed without a question" text)))
            ;; Today's heading carries the call count after the label, so
            ;; the one heading is matched as a line prefix, not whole.
            (should (equal 1 (how-many "^\\* Activity"
                                       (point-min) (point-max))))
            (should (equal 2 (how-many "allowed without a question"
                                       (point-min) (point-max))))
            (should (and first-call first-grant second-call second-grant
                         (< first-call first-grant second-call second-grant))))
          (goto-char (point-min))
          (search-forward "probe a · allowed without a question")
          (should-not (get-char-property (1- (point)) 'invisible)))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-chat-keeps-an-approval-a-person-answered ()
  "A question a person answered is conversation: its heading stays in
the chat view, unlike an auto grant."
  (let* ((view (yeah-ui-view
                (list (list :type "header" :id 0 :session_id "s")
                      (list :type "tool-request" :id 1
                            :tool_call_id "c" :tool "probe" :args '("x"))
                      (list :type "permission-request" :id 2
                            :tool_call_id "c" :parent_event_id 1
                            :action "probe" :resource "x")
                      (list :type "permission-decision" :id 3
                            :tool_call_id "c" :parent_event_id 2
                            :action "probe" :resource "x"
                            :effect "allow" :reply "once"))))
         (journal (yeah-journal-open (yeah-journal-test--driver)
                                     view "*Yeah person approval*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should (string-match-p "Approval" (buffer-string))))
      (yeah-journal-close journal))))

(defun yeah-journal-test--clocked-view ()
  "Return a VIEW whose user message carries a journal clock."
  (yeah-ui-view
   (list (list :type "user-message" :id 1 :payload "hello"
               :timestamp "2026-12-08T13:06:43+0000"))))

(ert-deftest yeah-journal-shows-the-clock-a-record-writes ()
  "A message heading names the clock its journal record wrote."
  (let ((journal (yeah-journal-open (yeah-journal-test--driver)
                                    (yeah-journal-test--clocked-view)
                                    "*Yeah clock*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should (string-match-p "13:06" (buffer-string))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-tool-line-carries-its-duration-and-folds-its-body ()
  "The tool heading shows the measured duration; its body folds in chat."
  (let* ((view
          (yeah-ui-view
           (list (list :type "tool-request" :id 1 :tool "probe"
                       :args '(:path "/tmp/x") :tool_call_id "call-1")
                 (list :type "tool-end" :id 2 :tool "probe" :ok t
                       :payload "probe ran" :tool_call_id "call-1"
                       :duration_ms 1500))))
         (journal (yeah-journal-open (yeah-journal-test--driver) view
                                     "*Yeah duration*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (let ((text (buffer-string)))
            (should (string-match-p "1\\.5s" text))
            (should (string-match-p "Arguments:" text))
            (should (string-match-p "probe ran" text)))
          ;; the body of the machinery is folded by default in the chat view
          (let ((body (save-excursion
                        (goto-char (point-min))
                        (search-forward "Arguments:")
                        (point))))
            (should (get-char-property body 'invisible)))
          ;; and TAB shows it again
          (goto-char (point-min))
          (search-forward "** probe")
          (beginning-of-line)
          (yeah-journal-toggle-fold)
          (let ((body (save-excursion
                        (goto-char (point-min))
                        (search-forward "Arguments:")
                        (point))))
            (should-not (get-char-property body 'invisible))))
      (yeah-journal-close journal))))

(defun yeah-journal-test--calls-view (&optional payload)
  "Return a VIEW with one contiguous group of two settled calls."
  (yeah-ui-view
   (list (list :type "tool-request" :id 1 :tool "read"
               :args '(:path "/tmp/one") :tool_call_id "call-1")
         (list :type "tool-end" :id 2 :tool "read" :ok t
               :payload (or payload "one") :tool_call_id "call-1")
         (list :type "tool-request" :id 3 :tool "edit"
               :args '(:path "/tmp/two") :tool_call_id "call-2")
         (list :type "tool-end" :id 4 :tool "edit" :ok t
               :payload "two" :tool_call_id "call-2"))))

(ert-deftest yeah-journal-activity-group-collapses-by-default ()
  "A settled contiguous group of calls reads as one heading in chat."
  (let ((journal (yeah-journal-open (yeah-journal-test--driver)
                                    (yeah-journal-test--calls-view)
                                    "*Yeah activity fold*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should (eq yeah-journal-activity-fold 'collapsed))
          (should (string-match-p "\\* Activity" (buffer-string)))
          (should (string-match-p "2 calls" (buffer-string)))
          ;; The row of the call and its body sit behind the group fold.
          (goto-char (point-min))
          (search-forward "** read")
          (beginning-of-line)
          (should (get-char-property (point) 'invisible))
          (search-forward "Arguments:")
          (goto-char (match-beginning 0))
          (should (get-char-property (point) 'invisible)))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-activity-group-opens-its-calls ()
  "TAB opens the group; a second TAB opens one call again."
  (let ((journal (yeah-journal-open (yeah-journal-test--driver)
                                    (yeah-journal-test--calls-view)
                                    "*Yeah activity unfold*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (goto-char (point-min))
          (search-forward "* Activity")
          (beginning-of-line)
          (should (yeah-journal--block-id-at-point))
          (should (get-text-property (point) 'yeah-journal-fold-group))
          (yeah-journal-toggle-fold)
          (goto-char (point-min))
          (search-forward "** read")
          (beginning-of-line)
          (should-not (get-char-property (point) 'invisible))
          (goto-char (point-min))
          (search-forward "** read")
          (beginning-of-line)
          (yeah-journal-toggle-fold)
          (should-not (get-char-property (point) 'invisible)))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-activity-fold-survives-a-live-replacement ()
  "A group the person opened stays open when its calls settle."
  (let* ((journal (yeah-journal-open (yeah-journal-test--driver)
                                     (yeah-journal-test--calls-view "old")
                                     "*Yeah activity memory*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (goto-char (point-min))
          (search-forward "* Activity")
          (beginning-of-line)
          (yeah-journal-toggle-fold)
          (yeah-journal--apply-view journal (yeah-journal-test--calls-view "new"))
          (goto-char (point-min))
          (search-forward "** read")
          (beginning-of-line)
          (should-not (get-char-property (point) 'invisible))
          (should (string-match-p "new" (buffer-string))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-a-waiting-question-keeps-its-group-open ()
  "A fold never hides the approval the person still owes."
  (let* ((view (yeah-ui-view
                (list (list :type "tool-request" :id 1 :tool "edit"
                            :args '(:path "/tmp/ask") :tool_call_id "call-1")
                      (list :type "permission-request" :id 2 :action "edit"
                            :resource "/tmp/ask" :tool_call_id "call-1"))))
         (journal (yeah-journal-open (yeah-journal-test--driver) view
                                     "*Yeah activity approval*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (goto-char (point-min))
          (search-forward "** Approval")
          (beginning-of-line)
          (should-not (get-char-property (point) 'invisible)))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-view-keeps-activity-groups-unfolded ()
  "The audit view keeps every call visible, whatever the default says."
  (let ((journal (yeah-journal-open (yeah-journal-test--driver)
                                    (yeah-journal-test--calls-view)
                                    "*Yeah activity audit*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (setq yeah-journal--view-level 'journal)
          (yeah-journal-full-render journal)
          (goto-char (point-min))
          (search-forward "* Activity")
          (beginning-of-line)
          (should-not (get-text-property (point) 'yeah-journal-fold-group))
          (search-forward "** read")
          (beginning-of-line)
          (should-not (get-char-property (point) 'invisible)))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-activity-fold-can-stay-expanded ()
  "The setting has a road back to the old rows."
  (let ((yeah-journal-activity-fold 'expanded))
    (let ((journal (yeah-journal-open (yeah-journal-test--driver)
                                      (yeah-journal-test--calls-view)
                                      "*Yeah activity expanded*")))
      (unwind-protect
          (with-current-buffer (yeah-journal-buffer journal)
            (goto-char (point-min))
            (search-forward "** read")
            (beginning-of-line)
            (should-not (get-char-property (point) 'invisible))
            (search-forward "Arguments:")
            (should (get-char-property (point) 'invisible)))
        (yeah-journal-close journal)))))

(ert-deftest yeah-journal-fontifies-assistant-answers-only-in-the-chat-view ()
  "The Markdown adapter runs on chat answers; the journal view stays raw."
  (let* ((calls nil)
         (journal
          (cl-letf (((symbol-function 'yeah-markdown-fontify-region)
                     (lambda (_start _end)
                       (push t calls)
                       t)))
            (yeah-journal-open (yeah-journal-test--driver)
                               (yeah-journal-test--view "written **bold**")
                               "*Yeah fontify*"))))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should calls)
          (setq calls nil)
          ;; the journal view is the audit: it stays raw
          (yeah-journal-toggle-view)
          (should-not calls)
          (yeah-journal-toggle-view))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-a-live-run-shows-an-indicator-and-stops-with-it ()
  "A live run is announced in the mode line and stops when it ends."
  (let* ((running
          (list :session (list :title "t" :project "" :placement "attached"
                               :profile "build" :model "m")
                :status (list :state 'running)
                :blocks nil :pending-approvals nil :pending-inputs nil
                :usage (list :input nil :output nil :reported-p nil)))
         (done (let ((copy (copy-tree running)))
                 (setf (plist-get copy :status)
                       (plist-put (plist-get copy :status) :state 'completed))
                 copy))
         (journal (let (noninteractive)
                    (yeah-journal-open (yeah-journal-test--driver) running
                                       "*Yeah spinner*"))))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should yeah-journal--spinner-timer)
          (yeah-journal--spinner-tick journal)
          (should (string-match-p "0:0"
                                  (format "%s" (yeah-journal--mode-line))))
          ;; the run ends: the indicator stops and the state completes
          (yeah-journal-update journal done)
          (yeah-journal--flush-pending journal)
          (should-not yeah-journal--spinner-timer)
          (should (string-match-p "completed"
                                  (format "%s" (yeah-journal--mode-line)))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-icons-reach-the-transcript-when-available ()
  "With an icon provider, the headings carry the glyph and keep the label."
  (let ((journal
         (cl-letf (((symbol-function 'display-multi-font-p) (lambda () t))
                   ((symbol-function 'char-displayable-p) (lambda (_) t))
                   ((symbol-function 'yeah-faces--icon-provider)
                    (lambda () (lambda (_name &rest _args) "◆"))))
           (yeah-journal-open (yeah-journal-test--driver)
                              (yeah-journal-test--view)
                              "*Yeah icons*"))))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (let ((text (buffer-string)))
            (should (string-match-p "◆" text))
            ;; the readable label survives beside the glyph
            (should (string-match-p "User" text))
            (should (string-match-p "Yeah" text))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-turns-are-separated-and-bodies-hang-indent ()
  "A rule separates one turn from the next; a wrapped line aligns
under the body, not under the heading."
  (let ((journal
         (yeah-journal-open
          (yeah-journal-test--driver)
          (yeah-ui-view
           (list (list :type "user-message" :id 1 :payload "first")
                 (list :type "assistant-message" :id 2 :payload "answer")
                 (list :type "user-message" :id 3 :payload "second")))
          "*Yeah turns*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (let ((text (buffer-string)))
            ;; a rule between the turns: after the answer, before "second"
            (should (string-match-p "answer\n─+\\(\n\\| · \\)*\\* User" text))
            ;; the first turn opens without a rule after the header
            (should (string-match-p "# Yeah session\n\n\\* User" text)))
          ;; the body of a message carries the hanging indent
          (goto-char (point-min))
          (search-forward "second")
          (should (equal (get-text-property (1- (point)) 'wrap-prefix)
                         "  ")))
      (yeah-journal-close journal))))
(defun yeah-journal-test--records (&optional assistant extra)
  "Return the records of `yeah-journal-test--view' with a longer tail.
ASSISTANT is the final answer; EXTRA appends records after it."
  (append
   (list (list :type "user-message" :id 1 :payload "hello")
         (list :type "assistant-message" :id 2
               :payload (or assistant "done")))
   extra))

(ert-deftest yeah-journal-replaced-tail-block-keeps-the-window-at-the-tail ()
  "A reader standing at the end of a streaming answer stays there.
Wave i282 made the growing block a REPLACE instead of an append, and
the restore of a replaced block restored the old point unconditionally:
the tail grew under the reader while the reading place jumped back to
the previous end of the buffer (wave i290)."
  (let* ((journal (yeah-journal-open (yeah-journal-test--driver)
                                     (yeah-ui-view (yeah-journal-test--records
                                                    "first answer"))))
         (buffer (yeah-journal-buffer journal))
         (window (selected-window)))
    (unwind-protect
        (progn
          (set-window-buffer window buffer)
          (with-current-buffer buffer (goto-char (point-max)))
          (yeah-journal--apply-view
           journal
           (yeah-ui-view (yeah-journal-test--records
                          (concat "first answer and a long second half "
                                  "that pushes the tail well past the "
                                  "place the reader stood on\n"
                                  (make-string 300 ?\n)))))
          (with-current-buffer buffer
            ;; The follow is remembered by the param and the display,
            ;; not by the buffer point: the point parks on the start
            ;; row the display keeps (2027-01-02), and the end of the
            ;; transcript stands on the window's last row.
            (should (eq (window-parameter window 'yeah-journal-following) t))
            (should (>= (window-end window t) (1- (point-max))))))
      (set-window-buffer window (current-buffer))
      (set-window-parameter window 'yeah-journal-following nil)
      (set-window-parameter window 'yeah-journal-following-start nil))))

(ert-deftest yeah-journal-unfocused-window-at-the-end-follows-new-output ()
  "A window that was not the selected one keeps following the tail.
The save recorded only the top of each window, so the reading place
of an unfocused window stayed a stale marker in the middle of the
buffer: switching to it dropped the person away from the output it
was watching (wave i290)."
  (let* ((journal (yeah-journal-open (yeah-journal-test--driver)
                                     (yeah-ui-view (yeah-journal-test--records
                                                    "one"))))
         (buffer (yeah-journal-buffer journal))
         (other (split-window-right)))
    (unwind-protect
        (progn
          (set-window-buffer other buffer)
          ;; the selected window reads the top, the other stands at the end
          (with-current-buffer buffer (goto-char (point-min)))
          (set-window-point other (with-current-buffer buffer (point-max)))
          (yeah-journal--apply-view
           journal
           (yeah-ui-view (yeah-journal-test--records
                          "one"
                          (list (list :type "assistant-message" :id 3
                                      :payload (make-string 300 ?\n))))))
          ;; The follow of the tail lives on the window's param and
          ;; its display: the point parks on the row the display
          ;; keeps (2027-01-02).
          (should (eq (window-parameter other 'yeah-journal-following) t))
          (should (>= (window-end other t)
                      (1- (with-current-buffer buffer (point-max)))))
          (should (= (point) (with-current-buffer buffer (point-min)))))
      (delete-window other))))

(ert-deftest yeah-journal-window-scrolled-up-keeps-its-place ()
  "A window reading the middle of the transcript is not dragged along.
The follow of the tail is for the windows whose display reaches the
end of the transcript (the walk of 2026-12-31 read the window, not
the point the precision scroll parks); a window scrolled into the
conversation keeps its line through a re-render (wave i290).  The
transcript here grows past the window, so the park's end stands off
the screen."
  (let* ((journal (yeah-journal-open (yeah-journal-test--driver)
                                     (yeah-ui-view (yeah-journal-test--records
                                                    "first answer"))))
         (buffer (yeah-journal-buffer journal))
         (window (selected-window))
         (fill (make-string 4000 ?y)))
    (unwind-protect
        (let ((mid (with-current-buffer buffer
                     (save-excursion (goto-char (point-min))
                                     (forward-line 1)
                                     (point)))))
          (set-window-buffer window buffer)
          (with-current-buffer buffer
            (goto-char mid)
            (set-window-start window mid t))
          ;; The law's precondition: this window does not show the end
          ;; of the transcript, so the follow must leave it alone.
          (should (not (yeah-journal--window-at-end window)))
          (yeah-journal--apply-view
           journal
           (yeah-ui-view (list (list :type "user-message" :id 1
                                     :payload (concat "hello " fill))
                               (list :type "assistant-message" :id 2
                                     :payload (concat "replacement " fill)))))
          (should (= (window-point window) mid))
          (should (= (window-start window) mid))
          (should (= (with-current-buffer buffer (point)) mid)))
      (set-window-buffer window (current-buffer)))))

(ert-deftest yeah-journal-follow-watermark-yields-to-the-finger ()
  "A drag under the pin disarms the follow; the road back arms it again.
The phone of 2027-01-02: the pin sat above the start the display
kept, and a drag of a few pixels never crossed it -- every streaming
chunk dragged the view back to the end and the finger could not
leave the end at all.  The pin is a watermark: it names the start
the display really keeps, it never walks down while the window
follows, and a drag that puts the start under it disarms the follow
until the view comes back to the end."
  (let* ((fill (make-string 4000 ?y))
         (journal (yeah-journal-open
                   (yeah-journal-test--driver)
                   (yeah-ui-view (list (list :type "assistant-message" :id 1
                                             :payload (concat "first answer " fill))))
                   "*Yeah follow watermark*"))
         (buffer (yeah-journal-buffer journal))
         (window (selected-window)))
    (unwind-protect
        (with-current-buffer buffer
          (set-window-buffer window buffer)
          (yeah-journal--scroll-window-to-end window)
          ;; The law's precondition: the pin names the start the
          ;; display keeps, and the window follows.
          (should (eq (window-parameter window 'yeah-journal-following) t))
          (should (= (window-parameter window 'yeah-journal-following-start)
                     (window-start window)))
          ;; The finger drags the start under the watermark: the
          ;; follow disarms, whatever the point does -- a drag of a
          ;; few pixels can leave the point standing on the end it
          ;; left behind.
          (let* ((pin (window-parameter window 'yeah-journal-following-start))
                 (drag-start (save-excursion
                               (goto-char pin)
                               (forward-line -2)
                               (point))))
            (set-window-start window drag-start t)
            (set-window-point window (point-max))
            (should (null (yeah-journal--window-at-end window)))
            (should (null (window-parameter window 'yeah-journal-following)))
            ;; The watermark never walks down while the window
            ;; follows: a display that clamps the pin's start later
            ;; rides the watermark up, and the next drag crosses the
            ;; start the person actually sees.
            (yeah-journal--scroll-window-to-end window)
            (let* ((re-pin (window-parameter window 'yeah-journal-following-start))
                   (later (save-excursion
                            (goto-char re-pin)
                            (forward-line 2)
                            (point))))
              (set-window-start window later t)
              (should (yeah-journal--window-at-end window))
              (should (= (window-parameter window 'yeah-journal-following-start)
                         later))
              ;; The road back through the display (a finger that
              ;; scrolls to the end again) shows itself in real
              ;; redisplay -- the check of the follow reads it on a
              ;; terminal.  The batch road here reads the keyboard
              ;; road: a jump parks the point on the end.
              (set-window-point window (point-max))
              (should (yeah-journal--window-at-end window))
              (should (eq (window-parameter window 'yeah-journal-following) t))
              ;; The person reads again: a window under the watermark
              ;; and away from the end is not following, and the
              ;; answer of a live run must not drag it.
              (let ((mid (save-excursion
                           (goto-char (point-min))
                           (forward-line 1)
                           (point))))
                (set-window-start window mid t)
                (set-window-point window mid)
                (should (null (yeah-journal--window-at-end window)))
                (yeah-journal--apply-view
                 journal
                 (yeah-ui-view (list (list :type "user-message" :id 3
                                           :payload (concat "hello " fill))
                                     (list :type "assistant-message" :id 4
                                           :payload (concat "replacement " fill)))))
                (should (= (window-start window) mid))
                (should (= (window-point window) mid))))))
      (set-window-buffer window (current-buffer))
      (set-window-parameter window 'yeah-journal-following nil)
      (set-window-parameter window 'yeah-journal-following-start nil))))

;;; test-yeah-journal.el ends here

(ert-deftest yeah-journal-chat-view-folds-reasoning-and-nudges ()
  "Reasoning and nudges show as one folded line in the chat view."
  (let* ((reasoning-tail "VISIBLE-REASONING-TAIL")
         (nudge-tail "VISIBLE-NUDGE-TAIL")
         (view
          (yeah-ui-view
           (list (list :type "reasoning" :id 1
                       :payload (concat (make-string 80 ?r) " " reasoning-tail))
                 (list :type "assistant-message" :id 2 :payload "Готово.")
                 (list :type "nudge" :id 3
                       :payload (concat (make-string 80 ?n) " " nudge-tail)))))
         (journal (yeah-journal-open (yeah-journal-test--driver) view
                                     "*Yeah folded machinery*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should (string-match-p "\\*\\* Reasoning" (buffer-string)))
          (should (string-match-p "\\*\\* Completion nudge" (buffer-string)))
          ;; the bodies are behind the fold; the preview in the heading
          ;; is truncated before the tails, so finding a tail means the
          ;; body
          (let ((body (save-excursion
                        (goto-char (point-min))
                        (search-forward reasoning-tail)
                        (match-beginning 0))))
            (should (get-char-property body 'invisible)))
          (let ((body (save-excursion
                        (goto-char (point-min))
                        (search-forward nudge-tail)
                        (match-beginning 0))))
            (should (get-char-property body 'invisible)))
          ;; the model's own message stays open
          (let ((body (save-excursion
                        (goto-char (point-min))
                        (search-forward "Готово.")
                        (point))))
            (should-not (get-char-property body 'invisible)))
          ;; TAB on the nudge heading shows its body again
          (goto-char (point-min))
          (search-forward "** Completion nudge")
          (beginning-of-line)
          (yeah-journal-toggle-fold)
          (let ((body (save-excursion
                        (goto-char (point-min))
                        (search-forward nudge-tail)
                        (match-beginning 0))))
            (should-not (get-char-property body 'invisible))))
      (yeah-journal-close journal))))

(defun yeah-journal-test--prose-view (user assistant)
  "Return a VIEW with the person's message USER and the answer ASSISTANT."
  (yeah-ui-view
   (list (list :type "user-message" :id 1 :payload user)
         (list :type "reasoning" :id 2 :payload "# raw thought")
         (list :type "assistant-message" :id 3 :payload assistant))))

(ert-deftest yeah-journal-types-the-prose-in-the-chat-view-alone ()
  "The chat view types the prose of a message: a heading of the answer
takes the face of its level, a quotation leans, a span of code shows as
code.  The journal view is the audit: it shows the words as they came,
and the reasoning -- machinery, not prose -- is never typed."
  (let* ((journal (yeah-journal-open
                   (yeah-journal-test--driver)
                   (yeah-journal-test--prose-view
                    "> said" "## Plan\n\nRun `this` first.")
                   "*Yeah prose typed*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (dolist (words (list (cons "Plan" 'yeah-faces-prose-heading-2)
                               (cons "said" 'yeah-faces-prose-quote)
                               (cons "this" 'yeah-faces-code)))
            (goto-char (point-min))
            (search-forward (car words))
            (should (memq (cdr words)
                          (ensure-list (get-text-property (1- (point)) 'face)))))
          ;; the reasoning is machinery: its hashes are not a heading
          (goto-char (point-min))
          (search-forward "raw thought")
          (should-not (get-text-property (1- (point))
                                         'yeah-presentation-typography-heading))
          ;; the audit shows the words as they came
          (yeah-journal-toggle-view)
          (should-not (cl-some
                       (lambda (position)
                         (or (get-text-property position
                                                'yeah-presentation-typography-heading)
                             (memq 'yeah-faces-code
                                   (ensure-list (get-text-property position 'face)))))
                       (number-sequence (point-min) (point-max))))
          ;; and the chat view types the prose again
          (yeah-journal-toggle-view)
          (goto-char (point-min))
          (search-forward "Plan")
          (should (get-text-property (1- (point))
                                     'yeah-presentation-typography-heading)))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-prose-reads-in-the-second-font-where-there-is-one ()
  "On a display with a second font the words of a message take it and
the lines breathe; the line of a speaker keeps the default type."
  (cl-letf (((symbol-function 'display-graphic-p)
             (lambda (&optional _frame) t))
            ((symbol-function 'display-multi-font-p)
             (lambda (&optional _frame) t))
            ((symbol-function 'yeah-faces--android-build-p) (lambda () nil)))
    (let ((journal (yeah-journal-open
                    (yeah-journal-test--driver)
                    (yeah-journal-test--prose-view "a question" "an answer")
                    "*Yeah prose pitched*")))
      (unwind-protect
          (with-current-buffer (yeah-journal-buffer journal)
            (should (local-variable-p 'line-spacing))
            (should (equal line-spacing yeah-presentation-line-spacing))
            (dolist (words '("a question" "an answer"))
              (goto-char (point-min))
              (search-forward words)
              (should (memq 'yeah-faces-prose
                            (ensure-list (get-text-property (1- (point))
                                                            'face)))))
            (goto-char (point-min))
            (search-forward "User")
            (should-not (memq 'yeah-faces-prose
                              (ensure-list (get-text-property (1- (point))
                                                              'face)))))
        (yeah-journal-close journal)))))

(ert-deftest yeah-journal-lines-breathe-only-where-the-display-has-pixels ()
  "A terminal has no pixels to spare: the journal keeps the spacing of
the frame and the words keep the default type."
  (let ((journal (yeah-journal-open
                  (yeah-journal-test--driver)
                  (yeah-journal-test--prose-view "a question" "an answer")
                  "*Yeah prose terminal*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (should-not (local-variable-p 'line-spacing))
          (goto-char (point-min))
          (search-forward "an answer")
          (should-not (memq 'yeah-faces-prose
                            (ensure-list (get-text-property (1- (point))
                                                            'face)))))
      (yeah-journal-close journal))))

(ert-deftest yeah-journal-quiet-line-rides-its-icon-on-the-dot ()
  "The quiet line keeps the dot in its text so copying keeps its words,
and the icon of the event's kind rides the `display' property of the
dot when the display can draw it (wave i277)."
  (cl-letf (((symbol-function 'yeah-faces-icon)
             (lambda (_kind face) (propertize "Z" 'face face))))
    (let ((line (yeah-journal--quiet-line
                 "permission-auto" "bash shell · allowed without a question")))
      (should (equal "· bash shell · allowed without a question"
                     (substring-no-properties line)))
      (should (equal "Z " (get-text-property 0 'display line)))))
  (cl-letf (((symbol-function 'yeah-faces-icon) (lambda (_kind _face) nil)))
    (let ((line (yeah-journal--quiet-line "turn-start" "turn started")))
      (should (equal "· turn started" (substring-no-properties line)))
      (should-not (get-text-property 0 'display line)))))

(ert-deftest yeah-journal-event-kind-names-the-act ()
  "The bookkeeping acts map to their semantic kinds, and an unnamed
event keeps the generic event kind (wave i277)."
  (should (eq 'grants (yeah-journal--event-kind "permission-auto")))
  (should (eq 'todo (yeah-journal--event-kind "todo")))
  (should (eq 'running (yeah-journal--event-kind "turn-start")))
  (should (eq 'done (yeah-journal--event-kind "turn-end")))
  (should (eq 'warning (yeah-journal--event-kind "session-orphaned")))
  (should (eq 'event (yeah-journal--event-kind "request-started")))
  (should (eq 'event (yeah-journal--event-kind nil))))

(ert-deftest yeah-journal-renders-a-quiet-line-with-its-icon ()
  "End to end: a permission allowed without a question renders as a
quiet line whose dot carries the grant icon, and the words still copy
without the dot (wave i277)."
  (cl-letf (((symbol-function 'yeah-faces-icon)
             (lambda (_kind face) (propertize "Z" 'face face))))
    (yeah-journal-test--with-copy
        (yeah-ui-view (list (list :type "permission-auto" :id 1
                                  :action "bash" :resource "shell")))
      (goto-char (point-min))
      (search-forward "allowed without a question")
      (beginning-of-line)
      (should (equal "Z " (get-text-property (point) 'display)))
      (should (equal "bash shell · allowed without a question"
                     (yeah-journal-test--copy-at
                      "allowed without a question"))))))
