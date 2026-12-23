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
(require 'yeah-diff)
(require 'yeah-faces)
(require 'yeah-layout)
(require 'yeah-mode-line)
(require 'yeah-risk)

(defgroup yeah-approval-ui nil
  "Interactive approval of Yeah tool calls."
  :group 'yeah)

(defvar-local yeah-approval--request nil
  "The request shown in the current approval buffer.")

(defvar-local yeah-approval--callback nil
  "Function called with the selected reply.")

(defvar yeah-approval-ui--current nil
  "The question that waits for the person, as a plist.
`:buffer' is the live approval view, `:request' the question
itself.  A pending approval is never lost among the buffers of the
phone: the strip of the agent names it, the journal record answers
it, and the raise road shows it again from either end.")

(defun yeah-approval-ui-raise ()
  "Raise the approval that waits, when one waits."
  (interactive)
  (when-let* ((buffer (and (listp yeah-approval-ui--current)
                           (plist-get yeah-approval-ui--current :buffer)))
              ((buffer-live-p buffer)))
    (yeah-layout-show buffer t)))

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
     "risk: "
     (pcase risk
       ((or "read" "session") (yeah-faces-label 'metadata risk))
       ("write" (yeah-faces-label 'warning "write"))
       ("execute" (yeah-faces-label 'warning "execute"))
       ("destroy" (yeah-faces-label 'error "destroy"))
       (_ (yeah-faces-label 'warning "unknown"))))))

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
  "Return the line of clickable choices the view answers with.
An answer without a command of its own stays a plain line, never a
button that does nothing."
  (mapconcat
   (lambda (offer)
     (let ((command
            (cdr (assq (plist-get offer :answer)
                       yeah-approval--answer-commands))))
       (if (and command (fboundp command))
           (yeah-faces-button (plist-get offer :label) command)
         (yeah-approval--offer-line offer))))
   (yeah-approval--offers)
   "  "))

(defun yeah-approval--preview (request)
  "Return the diff preview plist for REQUEST, or nil."
  (let ((action (plist-get request :action))
        (arguments (plist-get request :arguments)))
    (when (member action '("edit" "write"))
      (yeah-diff-preview action arguments))))

(defun yeah-approval--render (request)
  "Return the rendered contents of REQUEST."
  (let* ((action (or (plist-get request :action) "tool"))
         (resource (or (plist-get request :resource) ""))
         (arguments (plist-get request :arguments))
         (preview (yeah-approval--preview request))
         (argument-lines (yeah-approval--argument-lines arguments))
         (text
          (concat
           (yeah-faces-label 'pending "Yeah needs permission")
           "  "
           (yeah-approval--risk-line action)
           "\n\n"
           (concat "Action: " (yeah-faces-label 'tool action) "\n")
           (format "Resource: %s\n" resource)
           (if argument-lines
               (concat "Arguments:\n"
                       (mapconcat (lambda (line)
                                    (concat "  " line "\n"))
                                  argument-lines ""))
             "")
           "\nWhat this allows\n"
           (mapconcat (lambda (offer)
                        (concat "  " (yeah-approval--offer-line offer) "\n"))
                      (yeah-approval--offers)
                      "")
           (if (plist-get preview :ok)
               (concat "\nPreview\n" (plist-get preview :text))
             (concat "\n"
                     (format "No read-only preview is available: %s\n"
                             (or (plist-get preview :error)
                                 "this tool has no diff preview"))))
           "\n"
           (yeah-approval--choice-line)
           "\n")))
    text))

(defun yeah-approval--decide (reply)
  "Decide the current approval with REPLY.
REPLY is one of the answers of the kernel; the legacy name `always' is
the answer `session' and is accepted as well."
  (unless (derived-mode-p 'yeah-approval-mode)
    (user-error "Not in a Yeah approval"))
  (when yeah-approval--decided
    (user-error "This request has already been answered"))
  (unless (yeah-approval-reply-p reply)
    (user-error "Unknown approval reply: %S" reply))
  (let ((callback yeah-approval--callback))
    (setf yeah-approval--decided t)
    (setq yeah-approval-ui--current nil)
    (when (functionp callback)
      (funcall callback reply)))
  (kill-buffer (current-buffer)))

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
    (define-key map (kbd "d") #'yeah-approval-show-diff)
    map)
  "Keymap for `yeah-approval-mode'.")

(define-derived-mode yeah-approval-mode special-mode "Yeah-Approval"
  "Approve or refuse one Yeah tool call."
  (setq-local mode-line-format (yeah-mode-line-plain "approval"))
  (setq-local buffer-read-only t)
  (visual-line-mode 1))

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
2026-12-11, from Igor Bykov)."
  (unless (listp request)
    (signal 'user-error (list "yeah-approval-open: REQUEST must be a plist")))
  (unless (functionp callback)
    (signal 'user-error (list "yeah-approval-open: CALLBACK must be a function")))
  ;; The discard runs before the view exists: no key of the past can
  ;; answer a question it never saw.  A key the person struck during a
  ;; freeze of the machine sits in this input -- the report of
  ;; 2026-12-11 could not tell afterwards whether its blind press had
  ;; landed, and the next question must not inherit it.
  (discard-input)
  (let ((buffer (get-buffer-create "*Yeah Approval*")))
    (with-current-buffer buffer
      (yeah-approval-mode)
      (setq yeah-approval--request request
            yeah-approval--callback callback
            yeah-approval--decided nil)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (yeah-approval--render request))
        (goto-char (point-min)))
      (setq header-line-format
            (list (propertize "Yeah approval" 'face 'mode-line-emphasis)
                  "  "
                  (propertize
                   (mapconcat #'yeah-approval--offer-line
                              (yeah-approval--offers)
                              " · ")
                   'face 'help-key-binding)))
      (force-mode-line-update))
    (setq yeah-approval-ui--current
          (list :buffer buffer :request request))
    (yeah-layout-show buffer t)
    buffer))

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
               (when-let* ((buffer (get-buffer "*Yeah Approval*")))
                 (with-current-buffer buffer
                   (unless yeah-approval--decided
                     (setq yeah-approval--decided :expired)
                     (let ((inhibit-read-only t))
                       (goto-char (point-max))
                       (insert
                        (format "\nThe question expired: nobody answered within %s seconds.\n"
                                seconds))))))))))
    (yeah-approval-open request callback)
    timer))

(provide 'yeah-approval-ui)
;;; yeah-approval-ui.el ends here
