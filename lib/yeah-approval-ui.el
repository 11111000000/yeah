;;; yeah-approval-ui.el --- approve or refuse one Yeah tool call -*- lexical-binding: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Commentary:
;;
;; A permission request is a decision about one concrete effect.  This
;; module shows the action, resource, arguments, and a read-only diff when
;; one can be computed.
;;
;; The answer is one of the answers of the kernel: `once', `session',
;; `project', `global' or `reject'.  The view names what every answer
;; allows, so that the person reads the scope of the answer and not only
;; the word "allow".  The kernel decides what the answers mean: the scope
;; of the answer is the scope of the carrier of the path that asks, and
;; the answer `global' is the file of the user.
;;
;; The legacy name `always' is still accepted: it is the answer `session',
;; the scope of the path that asks.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-i18n)
(require 'yeah-diff)
(require 'yeah-faces)
(require 'yeah-layout)
(require 'yeah-mode-line)
(require 'yeah-risk)

(declare-function yeah-layout-show-sheet "yeah-layout"
                  (buffer &optional select))

(defgroup yeah-approval-ui nil
  "Interactive approval of Yeah tool calls."
  :group 'yeah)

(defface yeah-approval-button
  '((t :inherit yeah-faces-press :height 1.2))
  "Face of one answer button of the approval view.
The stage is the one every pressed thing wears (`yeah-faces-press');
the answer is a little larger, because it is the thing the person came
to press."
  :group 'yeah-approval-ui)

(defvar-local yeah-approval--request nil
  "The request shown in the current approval buffer.")

(defvar-local yeah-approval--details-p nil
  "Non-nil when the verbose block of the question is unfolded.
The minimal view asks the question; the key `d' carries the
arguments, the resource and the read-only preview to the person who
wants the paperwork.")

(defvar yeah-approval-ui--blink nil
  "The phase of the blink of the waiting word, or nil when quiet.
The blink timer flips the phase once a second while a question waits,
and the word the person reads alternates between bright and quiet -- a
waiting question catches the eye without stealing the screen.")

(defvar yeah-approval-ui--blink-timer nil
  "The blink timer, or nil when no question waits.")

(defun yeah-approval-ui--blink-start ()
  "Start the blink timer while a question waits."
  (unless yeah-approval-ui--blink-timer
    (setq yeah-approval-ui--blink nil
          yeah-approval-ui--blink-timer
          (run-with-timer 1.0 1.0 #'yeah-approval-ui--blink-tick))))

(defun yeah-approval-ui--blink-stop ()
  "Stop the blink timer: no question waits any more."
  (when yeah-approval-ui--blink-timer
    (cancel-timer yeah-approval-ui--blink-timer)
    (setq yeah-approval-ui--blink-timer nil
          yeah-approval-ui--blink nil)))

(defun yeah-approval-ui--blink-tick ()
  "Flip the blink phase and ask the Yeah buffers to redraw.
The mode of a buffer is read inside that buffer: the tick used to ask
the mode of whatever buffer was current when the timer fired, and the
journal redrew only when the timer happened to fire in it."
  (setq yeah-approval-ui--blink (not yeah-approval-ui--blink))
  (dolist (buffer (buffer-list))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (when (derived-mode-p 'yeah-journal-mode)
          (force-mode-line-update t))))))

(defvar-local yeah-approval--callback nil
  "Function called with the selected reply.")

(defvar yeah-approval-ui--current nil
  "The questions that wait for the person, oldest first.
Each element is a plist carrying `:request' and `:callback'.  The view
shows the oldest question; a question that is answered or withdrawn
leaves the queue and the next question takes the view, so a second
question never replaces the first.  The phone walk of 2026-12-24 met
two questions in one turn: the view kept the newest, the oldest was
lost until its deadline refused it, and the mode line read
`awaiting-approval' while the person believed the question answered.
The count of the queue is the number of answers the person still owes.")

(defun yeah-approval-ui-count ()
  "Return the number of approval questions that wait for the person."
  (length yeah-approval-ui--current))

(defun yeah-approval-ui-raise ()
  "Raise the approval view when a question waits."
  (interactive)
  (when yeah-approval-ui--current
    (when-let* ((buffer (get-buffer "*Yeah Approval*"))
                ((buffer-live-p buffer)))
      (yeah-layout-show-question buffer t))))

(defvar-local yeah-approval--decided nil
  "Non-nil after the current approval has been decided.")

(defcustom yeah-approval-answer-deadline 600
  "Seconds an approval may wait for the person before it answers itself.
A question with no answer may not become an effect: when the deadline
passes, the decision is a refusal whose reason names the silence, and
the view says so instead of sitting as if it were live.  Zero or nil
waits forever."
  :type '(choice (integer :tag "seconds") (const :tag "no deadline" nil))
  :group 'yeah-approval-ui)

(defconst yeah-approval--keys
  '((:once . "o") (:session . "s") (:project . "p")
    (:global . "a") (:reject . "r"))
  "The key every answer of the view is offered under.

The table holds the keys of the surface and not the answers: the answers
are read from the dictionary of the kernel, and the view offers every
answer of that dictionary.  The answer `global' is offered under the key
of the forever of the person.")

(defun yeah-approval--key-of (answer)
  "Return the key the view offer ANSWER under, or nil when it has none."
  (let ((entry (assq answer yeah-approval--keys)))
    (and entry (cdr entry))))

(defun yeah-approval--offers ()
  "Return the offer of the view: every answer of the kernel and its words.
The answers are read from the one dictionary of the kernel, and this
module writes none of them again."
  (mapcar (lambda (answer)
            (list :answer answer
                  :key (yeah-approval--key-of answer)
                  :label (yeah-approval-label answer)))
          (yeah-approval-reply-kinds)))

(defun yeah-approval--offer-line (offer)
  "Return the line of the view that names OFFER."
  (format "%s %s"
          (or (plist-get offer :key) " ")
          (plist-get offer :label)))

(defconst yeah-approval--answer-commands
  '((:once . yeah-approval-allow-once)
    (:session . yeah-approval-allow-session)
    (:project . yeah-approval-allow-project)
    (:global . yeah-approval-allow-always)
    (:reject . yeah-approval-reject))
  "The command each answer of the kernel runs from a button of the view.")

(defun yeah-approval--risk-line (action)
  "Return the risk the tool ACTION declares, as a semantic label.
A tool that declares no risk is a risk that changes the world, so the
unknown declaration shows as a warning and never as a pass."
  (let ((risk (yeah-risk-of action)))
    (concat
     (yeah-tr "risk: ")
     (pcase risk
       ("read" (yeah-faces-label 'metadata (yeah-tr "read")))
       ("session" (yeah-faces-label 'metadata (yeah-tr "session")))
       ("write" (yeah-faces-label 'warning (yeah-tr "write")))
       ("execute" (yeah-faces-label 'warning (yeah-tr "execute")))
       ("destroy" (yeah-faces-label 'error (yeah-tr "destroy")))
       (_ (yeah-faces-label 'warning (yeah-tr "unknown")))))))

(defun yeah-approval--one-line (value)
  "Return VALUE as one display line, its full text kept in help-echo."
  (let* ((text (if (stringp value) value (format "%S" value)))
         (flat (replace-regexp-in-string "[\n\r]+" " " text)))
    (propertize (truncate-string-to-width flat 160 nil nil "…")
                'help-echo text)))

(defun yeah-approval--argument-lines (arguments)
  "Return the ARGUMENTS of a request as readable lines.
A plist becomes one `key: value' line per pair; a string is kept as it
is; anything else prints as it reads."
  (cond
   ((not arguments) nil)
   ((stringp arguments) (list arguments))
   ((listp arguments)
    (let ((lines nil) (rest arguments))
      (while (keywordp (car rest))
        (push (format "%s: %s"
                      (string-trim-left (symbol-name (car rest)) ":")
                      (yeah-approval--one-line (cadr rest)))
              lines)
        (setq rest (cddr rest)))
      (when rest
        (push (yeah-approval--one-line rest) lines))
      (nreverse lines)))
   (t (list (yeah-approval--one-line arguments)))))

(defun yeah-approval--choice-line ()
  "Return the block of buttons the view answers with.
An answer without a command of its own stays a plain line, never a
button that does nothing.  One answer takes one line: a row of
answers on a phone is a row of mis-taps, and a line of its own
gives the finger a target the width of the question -- the walk of
2026-12-24 read the row as buttons glued to each other, on both
axes.  The buttons keep a line of air between neighbours, and the
hotkey of the answer leads its label: buttons on one background read
as one block, and the distance is the border the eye can follow (the
walk of 2026-12-25)."
  (mapconcat
   (lambda (offer)
     (let ((command
            (cdr (assq (plist-get offer :answer)
                       yeah-approval--answer-commands))))
       (if (and command (fboundp command))
           (concat (yeah-approval--button
                    (format "%s · %s"
                            (or (plist-get offer :key) " ")
                            (plist-get offer :label))
                    command)
                   "\n\n")
         (concat (yeah-approval--offer-line offer) "\n"))))
   (yeah-approval--offers)
   ""))

(defun yeah-approval--button (label command)
  "Return LABEL as one answer button running COMMAND.
The road of the press is `yeah-faces-pressable`; the answer wears the
stage of the answers, a little larger than the other pressed things,
because it is the thing the person came to press."
  (yeah-faces-pressable label command 'yeah-approval-button))

(defun yeah-approval--preview (request)
  "Return the diff preview plist for REQUEST, or nil."
  (let ((action (plist-get request :action))
        (arguments (plist-get request :arguments)))
    (when (member action '("edit" "write"))
      (yeah-diff-preview action arguments))))


(defun yeah-approval--call-words (action arguments)
  "Return the words of a call of ACTION with ARGUMENTS, or nil.
The words are the first string argument of the call: the command of
`bash', the code of `eval', the message of a commit.  A call that
names a path is about the path -- its resource is the path -- and has
no words to carry beside it.  The arguments come positional from the
kernel or by name from a client; both are read."
  (when (and (listp arguments) arguments)
    (if (keywordp (car arguments))
        (unless (plist-get arguments :path)
          ;; the first value that is a word: a keyword is a symbol,
          ;; so the find walks past the names to the first string
          (seq-find #'stringp (cdr arguments)))
      (unless (plist-get (yeah-tools-named-args action arguments) :path)
        (seq-find #'stringp arguments)))))

(defun yeah-approval--subject (request)
  "Return the subject of REQUEST: its resource and the words of its call.
The resource is what a grant is about.  A call that names a path is
about the path, and the resource says it all.  A call of a tool that
touches something else -- the shell, the repository -- carries its
words beside the resource: the resource names the thing so that one
grant covers the next call (the walk of 2026-12-24), and a person who
grants a command reads the command."
  (let ((words (yeah-approval--call-words
                (plist-get request :action)
                (or (plist-get request :arguments)
                    (plist-get request :args)))))
    (concat (propertize (or (plist-get request :resource) "")
                        'face 'yeah-faces-metadata)
            (and words
                 (concat "  ·  " (yeah-approval--one-line words))))))


(defun yeah-approval--render (request)
  "Return the rendered contents of REQUEST.
The question is one line -- the action, its resource and the words of
the call, the risk -- and the answers take one line of stage each,
with a line of air between neighbours.  The verbose block -- the
resource, the arguments, the preview -- unfolds behind `d'
\(`yeah-approval-toggle-details'): the person answers the question,
not the paperwork, and the paperwork is never lost."
  (let* ((action (or (plist-get request :action) "tool"))
         (resource (or (plist-get request :resource) ""))
         (arguments (or (plist-get request :arguments)
                        (plist-get request :args)))
         (preview (yeah-approval--preview request))
         (argument-lines (yeah-approval--argument-lines arguments))
         (text
          (concat
           (yeah-faces-label 'pending (yeah-tr "Yeah needs permission"))
           "  "
           (yeah-approval--risk-line action)
           "\n\n"
           (yeah-faces-label 'tool action)
           "  ·  "
           (yeah-approval--subject request)
           "\n\n"
           (yeah-approval--choice-line)
           (when yeah-approval--details-p
             (concat
              "\n"
              (concat (yeah-tr "Action: ") (yeah-faces-label 'tool action) "\n")
              (yeah-tr "Resource: %s\n" resource)
              (if argument-lines
                  (concat (yeah-tr "Arguments:\n")
                          (mapconcat (lambda (line)
                                       (concat "  " line "\n"))
                                     argument-lines ""))
                "")
              (if (plist-get preview :ok)
                  (concat (yeah-tr "\nPreview\n") (plist-get preview :text))
                (concat "\n"
                        (yeah-tr "No read-only preview is available: %s\n"
                                (or (plist-get preview :error)
                                    (yeah-tr "this tool has no diff preview")))))))
           "\n"
           (yeah-approval--footer)
           "\n")))
    text))

(defun yeah-approval--footer ()
  "Return the pressed things under the answers: the paperwork and the queue.
The first version wrote the two keys as a line of text: a phone has
no keyboard, so the list of the questions was a road nobody could walk
there.  The list is offered when another question waits behind the one
the view shows -- a list of one question names the question the person
is already reading -- and the key `l' stays on the keyboard for a
queue of one.  The two are quieter than the answers: they are not
answers, and a person who taps one must not believe a question left."
  (concat
   (yeah-faces-pressable (yeah-tr "d · details") #'yeah-approval-toggle-details)
   (when (> (length yeah-approval-ui--current) 1)
     (concat "\n"
             (yeah-faces-pressable
              (yeah-tr "l · all questions (%d)"
                      (length yeah-approval-ui--current))
              #'yeah-approval-ui-pick)))
   "\n"))

(defun yeah-approval--refresh ()
  "Render the current question again in the current buffer."
  (let ((inhibit-read-only t)
        (request yeah-approval--request))
    (erase-buffer)
    (insert (yeah-approval--render request))
    (goto-char (point-min))))

(defun yeah-approval-toggle-details ()
  "Unfold or fold the verbose block of the current question.
The arguments, the resource and the read-only preview are the
paperwork of the question: the minimal view asks the question, and
the key `d' carries the paperwork to the person who wants it."
  (interactive)
  (unless (derived-mode-p 'yeah-approval-mode)
    (user-error (yeah-tr "Not in a Yeah approval")))
  (setq yeah-approval--details-p (not yeah-approval--details-p))
  (yeah-approval--refresh))

(defun yeah-approval--decide (reply)
  "Decide the current approval with REPLY.
REPLY is one of the answers of the kernel; the legacy name `always' is
the answer `session' and is accepted as well."
  (unless (derived-mode-p 'yeah-approval-mode)
    (user-error (yeah-tr "Not in a Yeah approval")))
  (when yeah-approval--decided
    (user-error (yeah-tr "This request has already been answered")))
  (unless (yeah-approval-reply-p reply)
    (user-error (yeah-tr "Unknown approval reply: %S" reply)))
  (let ((callback (plist-get (pop yeah-approval-ui--current) :callback)))
    (setq yeah-approval--decided t)
    (when (functionp callback)
      (funcall callback reply))
    (let ((dead (current-buffer)))
      (if yeah-approval-ui--current
          (yeah-approval--show-question (current-buffer))
        ;; the question was a visitor: the window goes away the moment
        ;; the last answer leaves, and the layout the person had
        ;; returns.  The buffer is captured before the window dies:
        ;; deleting the selected window moves the selection, and the
        ;; selection carries the current buffer with it -- a kill of
        ;; the buffer that is current after the move kills the person's
        ;; scratch, not the question.
        (yeah-approval-ui--blink-stop)
        (yeah-layout-hide-question)
        (kill-buffer dead)))))


(defun yeah-approval-ui-pick ()
  "Open the list of the questions that wait, and raise the chosen one.
The queue holds every question the person still owes an answer: the
list names them in the order they arrived, and raising one moves it to
the head of the queue -- the view shows the question the person
chose, and the answers that wait keep their order behind it.  The list
is a visitor of the road of the question: it takes the window of the
question when one is open and a bottom window of its own otherwise,
and the layout under it -- the journal, the composer -- stays where
the person left it (the walk of 2026-12-24: a question that replaced
the window took the work away from the person).  `q' closes the list
and gives the window back to the question, without choosing one."
  (interactive)
  (unless yeah-approval-ui--current
    (user-error (yeah-tr "No question waits")))
  (let ((buffer (get-buffer-create "*Yeah Approvals*"))
        (n 1))
    (with-current-buffer buffer
      (unless (derived-mode-p 'yeah-approvals-list-mode)
        (yeah-approvals-list-mode))
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize (yeah-tr "Yeah approvals") 'face 'mode-line-emphasis)
                "  "
                (propertize (yeah-tr "the questions that wait")
                            'face 'yeah-faces-metadata)
                "\n\n")
        (dolist (entry yeah-approval-ui--current)
          (insert (yeah-approval-ui--row entry n))
          (setq n (1+ n)))
        (insert "\n")
        (insert (propertize
                 (yeah-tr "RET or tap  raise the question   ·   q  back to the question")
                 'face 'help-key-binding))
        (insert "\n")
        (goto-char (point-min))))
    (let ((window (yeah-layout-question-window)))
      (if window
          ;; the list sits in the window of the question, and the
          ;; selection follows it; a window of the sheet is
          ;; retargeted by the sheet's own road, which lifts its
          ;; dedication for the swap
          (if (window-parameter window 'yeah-layout-sheet)
              (yeah-layout-show-sheet buffer t)
            (set-window-buffer window buffer)
            (select-window window))
        (yeah-layout-show-question buffer t)))
    buffer))


(defun yeah-approval-ui--row (entry n)
  "Return the row of one waiting question, the Nth of the queue.
ENTRY is the question as the queue holds it.  The row is a pressed
thing: the finger of a phone has no RET, and a list of plain lines
was a list nobody could walk there."
  (let ((request (plist-get entry :request)))
    (concat
     (yeah-faces-pressable
      (format "%d  ·  %s  ·  %s"
              n
              (or (plist-get request :action) "tool")
              (yeah-approval--subject request))
      #'yeah-approval-ui-raise-at-point
      nil 'yeah-approval-entry entry)
     "\n")))

(defun yeah-approval-ui-raise-at-point ()
  "Raise the waiting question at point, or at the row of a tap.
The question moves to the head of the queue, the view shows it, and
the list of the questions goes away.  A tap names its place by its
event: the finger of a phone does not move point."
  (interactive)
  (let ((entry (yeah-faces-row-value
                (if (mouse-event-p last-input-event)
                    (posn-point (event-start last-input-event))
                  (point))
                'yeah-approval-entry)))
    (unless entry
      (user-error (yeah-tr "No question at point")))
    (setq yeah-approval-ui--current
          (cons entry (delq entry yeah-approval-ui--current)))
    (yeah-approval-ui--unpick)))

(defun yeah-approval-ui--unpick ()
  "Take the list of the questions away, and give its window back.
The window of the list is the window of the question: the list only
ever sits there (`yeah-approval-ui-restore')."
  (let ((window (yeah-layout-question-window))
        (list (get-buffer "*Yeah Approvals*")))
    (when (buffer-live-p list)
      (kill-buffer list))
    (yeah-approval-ui-restore window)))

(defun yeah-approval-ui-restore (window)
  "Give WINDOW back to the question that waits, or take WINDOW away.
A visitor that sat in the window of the question -- the list of the
questions, the ledger of the grants -- calls this when it leaves: the
oldest question that still waits is shown again in WINDOW, and no
question waiting -- the window goes away and the layout the person had
returns, as it does when the last answer leaves.  The window is not
deleted and raised again: a window that goes and comes back is a
flicker the person reads as a change of screen.  Return WINDOW when a
question took it, nil otherwise."
  (when (window-live-p window)
    (let ((view (get-buffer "*Yeah Approval*")))
      (cond
       ((and yeah-approval-ui--current (buffer-live-p view))
        (yeah-approval--show-question view)
        (set-window-buffer window view)
        (select-window window)
        window)
       (t (yeah-layout-hide-question) nil)))))

(defun yeah-approval-ui-close-list ()
  "Close the list of the questions without choosing one.
The list was a visitor in the window of the question: the question
that waits is shown again, and a queue that emptied while the list was
open takes the window away.  A person is never left with a blinking
mode line and no question to answer."
  (interactive)
  (unless (derived-mode-p 'yeah-approvals-list-mode)
    (user-error (yeah-tr "Not in the list of the questions")))
  (yeah-approval-ui--unpick))

(defvar yeah-approvals-list-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'yeah-approval-ui-raise-at-point)
    (define-key map [mouse-1] #'yeah-approval-ui-raise-at-point)
    (define-key map (kbd "q") #'yeah-approval-ui-close-list)
    map)
  "Keymap of the list of the questions that wait.
RET and a tap raise the question of the row, and `q' goes back to the
question without choosing.")

(define-derived-mode yeah-approvals-list-mode special-mode "Yeah-Approvals"
  "The list of the approval questions that wait.")

(defun yeah-approval-allow-once ()
  "Allow the current tool call once.
The answer is forgotten: nothing is written into the rules."
  (interactive)
  (yeah-approval--decide :once))

(defun yeah-approval-allow-session ()
  "Allow the current action for the session of the path that asks.
The rule is written into the carrier of that path: the rules of the run
of an attached run, the rules of the session of an ACP session, and the
file of the user in the plain path, which has no session of its own."
  (interactive)
  (yeah-approval--decide :session))

(defun yeah-approval-allow-project ()
  "Allow the current action for the project of the person.
The rule is written into the file of the project, and into no other
carrier."
  (interactive)
  (yeah-approval--decide :project))

(defun yeah-approval-allow-always ()
  "Allow the current action always.
The rule is written into the file of the user: the answer `global' is
the forever of the person.  The legacy name `always' is the answer
`session', the scope of the path that asks, and it is not this answer."
  (interactive)
  (yeah-approval--decide :global))

(defun yeah-approval-reject ()
  "Reject the current tool call.
The refusal is forgotten: nothing is written into the rules."
  (interactive)
  (yeah-approval--decide :reject))

(defun yeah-approval-show-diff ()
  "Show the read-only diff for the current request."
  (interactive)
  (let* ((request yeah-approval--request)
         (action (plist-get request :action))
         (arguments (plist-get request :arguments)))
    (unless (member action '("edit" "write"))
      (user-error "This request has no diff preview"))
    (yeah-diff-show action arguments)))

(defvar yeah-approval-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "o") #'yeah-approval-allow-once)
    (define-key map (kbd "s") #'yeah-approval-allow-session)
    (define-key map (kbd "p") #'yeah-approval-allow-project)
    (define-key map (kbd "a") #'yeah-approval-allow-always)
    (define-key map (kbd "r") #'yeah-approval-reject)
    (define-key map (kbd "d") #'yeah-approval-toggle-details)
    (define-key map (kbd "l") #'yeah-approval-ui-pick)
    map)
  "Keymap for `yeah-approval-mode'.")

(define-derived-mode yeah-approval-mode special-mode "Yeah-Approval"
  "Approve or refuse one Yeah tool call."
  (setq-local mode-line-format (yeah-mode-line-plain "approval"))
  (setq-local buffer-read-only t)
  (visual-line-mode 1)
  ;; Every surface of Yeah reads in the type of Yeah; the approval
  ;; missed its call when the list view rewrote the question (wave
  ;; i244 carried the corrected test that caught it; the repair also
  ;; landed from the mode-line branch as a587904).
  (yeah-faces-adopt))

;;;###autoload
(defun yeah-approval-open (request callback)
  "Open an approval for REQUEST.
CALLBACK is called with the answer of the person; the answers are the
ones `yeah-approval-reply-kinds' returns, and this module writes none
of them again.  The input the person typed before the question opened
is discarded: a keystroke that predates the question belongs to the
view it was aimed at, and a question with no answer may not become an
effect -- least of all a session-wide grant answered by a key the
person struck blind during the freeze of the machine (the report of
2026-12-11, from Igor Bykov).

The question joins the queue of the waiting questions, oldest first.
When a question already waits, the new question does not take the view
away from it: the person answers the oldest first, and the next
question takes the view the moment the answer leaves.  The input of
the past is discarded when a question takes the view, not when it
joins the queue -- a keystroke the person aimed at the question they
are reading is not answered for them by the question that just
arrived."
  (unless (listp request)
    (signal 'user-error (list "yeah-approval-open: REQUEST must be a plist")))
  (unless (functionp callback)
    (signal 'user-error (list "yeah-approval-open: CALLBACK must be a function")))
  (let ((buffer (get-buffer-create "*Yeah Approval*")))
    (with-current-buffer buffer
      (unless (derived-mode-p 'yeah-approval-mode)
        (yeah-approval-mode)))
    (setq yeah-approval-ui--current
          (append yeah-approval-ui--current
                  (list (list :request request :callback callback))))
    (unless (with-current-buffer buffer
              (and yeah-approval--request
                   (not yeah-approval--decided)))
      (yeah-approval--show-question buffer))
    (yeah-layout-show-question buffer t)
    (yeah-approval-ui--blink-start)
    buffer))

(defun yeah-approval--show-question (buffer &optional note)
  "Show the oldest waiting question of the queue in BUFFER.
NOTE, when given, names the question that just left the view -- the
expiry of the question the person was reading stays on the record
above the question that takes its place."
  (with-current-buffer buffer
    (let ((entry (car yeah-approval-ui--current)))
      ;; The discard runs before the question takes the view: no key of
      ;; the past can answer a question it never saw.  A key the person
      ;; struck during a freeze of the machine sits in this input -- the
      ;; report of 2026-12-11 could not tell afterwards whether its
      ;; blind press had landed, and the next question must not inherit
      ;; it.
      (discard-input)
      (setq yeah-approval--request (plist-get entry :request)
            yeah-approval--callback (plist-get entry :callback)
            yeah-approval--decided nil)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (when note
          (insert note "\n\n"))
        (insert (yeah-approval--render (plist-get entry :request)))
        (goto-char (point-min)))
      (setq header-line-format
            (list '(:eval (yeah-approval--header-line))))
      (force-mode-line-update))))

(defun yeah-approval--header-line ()
  "Return the header line of the approval view.
The header carries the count of the questions that wait besides the
one the view shows, so the person knows the answer they give is not
the last one the run needs."
  (concat
   (propertize "Yeah approval" 'face 'mode-line-emphasis)
   (when (> (length yeah-approval-ui--current) 1)
     (concat "  "
             (propertize (format "%d waiting"
                                 (length yeah-approval-ui--current))
                         'face 'yeah-faces-pending)))
   "  "
   (propertize (mapconcat #'yeah-approval--offer-line
                           (yeah-approval--offers)
                           " · ")
               'face 'help-key-binding)))

;;;###autoload
(defun yeah-approval-answer (request)
  "Ask the person about REQUEST in the approval view and return the decision.
This function blocks the editor until the person answers or the deadline
passes: it must never run inside a process filter or a timer of the
editor.  The service placement asks through `yeah-approval-answer-async';
this synchronous path remains for the attached placement, whose answerer
contract is a value.  The decision carries the answer of the person as
`:reply': one of the five answers of the kernel.  A request that nobody
answers is refused: a question with no answer may not become an effect."
  (let ((decision nil))
    (yeah-approval-open
     request
     (lambda (reply)
       (setq decision
             (if (eq (yeah-approval-reply-canonical reply) :reject)
                 (list :effect :deny :reply :reject
                       :reason "rejected by the person")
               (list :effect :allow :reply reply)))))
    (let ((deadline (+ (float-time) 600)))
      (while (and (null decision) (< (float-time) deadline))
        (accept-process-output nil 0.1)))
    (or decision
        (list :effect :deny :reply :reject
              :reason "the person did not answer the request"))))

(defun yeah-approval-answer-async (request continue &optional deadline)
  "Ask the person about REQUEST without blocking; CONTINUE gets the decision.
CONTINUE is called once with the decision plist `yeah-approval-answer'
returns: the answer of the person as `:reply', or a refusal whose reason
names the silence when nobody answered within DEADLINE seconds (default
`yeah-approval-answer-deadline').  The call returns at once: the view is
open, the editor's event loop keeps running, and a key the person struck
while the question travelled belongs to no answer (the report of
2026-12-11).  A question that expired does not sit as if it were live:
the view names the expiry and a late answer is refused."
  (unless (functionp continue)
    (signal 'user-error
            (list "yeah-approval-answer-async: CONTINUE must be a function")))
  (let* ((answered nil)
         (seconds (or deadline yeah-approval-answer-deadline))
         (timer nil)
         (finish
          (lambda (decision)
            (unless answered
              (setq answered t)
              (when (timerp timer) (cancel-timer timer))
              (funcall continue decision))))
         (callback
          (lambda (reply)
            (funcall finish
                     (if (eq (yeah-approval-reply-canonical reply) :reject)
                         (list :effect :deny :reply :reject
                               :reason "rejected by the person")
                       (list :effect :allow :reply reply))))))
    (setq timer
          (when (and seconds (> seconds 0))
            (run-at-time
             seconds nil
             (lambda ()
               (funcall finish
                        (list :effect :deny :reply :reject
                              :reason (format "no answer within %s seconds"
                                              seconds)))
               (yeah-approval-ui--withdraw
                request
                (format "The question expired: nobody answered within %s seconds."
                        seconds))))))
    (yeah-approval-open request callback)
    timer))


(defun yeah-approval-ui--withdraw (request note)
  "Withdraw the question REQUEST from the queue; NOTE names why it left.
The answer arrived on another road -- the deadline of the question,
not the person -- and a question that is settled must not sit in the
queue as if the person could still answer it.  When the withdrawn
question is the one the view shows, the note stays above the next
question, or alone when no question waits: the person reads why the
question they were considering is gone.  A list of the questions that
sat in the window of the question leaves with the question: a list
that names a question nobody can answer is a lie."
  (setq yeah-approval-ui--current
        (cl-remove-if (lambda (entry)
                        (eq (plist-get entry :request) request))
                      yeah-approval-ui--current))
  (let ((list (get-buffer "*Yeah Approvals*"))
        (window (yeah-layout-question-window)))
    (when (and (buffer-live-p list) window
               (eq (window-buffer window) list))
      (kill-buffer list)
      (when-let* ((view (get-buffer "*Yeah Approval*")))
        (set-window-buffer window view))))
  (when-let* ((buffer (get-buffer "*Yeah Approval*"))
              ((buffer-live-p buffer)))
    (when (with-current-buffer buffer
            (eq yeah-approval--request request))
      (if yeah-approval-ui--current
          (yeah-approval--show-question buffer note)
        ;; The last question left without an answer: the view closes the
        ;; way it closes after an answer, and the note goes to the echo
        ;; area -- the decision itself is a record of the journal.  A
        ;; window that keeps a question nobody can answer is a lie, and
        ;; its mode line kept reading "Yeah approval" after the run had
        ;; gone on (the analysis of 2026-12-26).
        (let ((dead buffer))
          (yeah-approval-ui--blink-stop)
          (yeah-layout-hide-question)
          (kill-buffer dead)
          (message "Yeah: %s" note))))))

(provide 'yeah-approval-ui)
;;; yeah-approval-ui.el ends here
