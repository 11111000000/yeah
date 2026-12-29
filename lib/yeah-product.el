;;; yeah-product.el --- interactive Yeah journal -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Commentary:
;;
;; The product layer owns the attached placement.  It turns a session and
;; its run controller into the shared read-only journal, provides the
;; attached driver, and keeps the historical public commands working.

;;; Code:

(require 'cl-lib)
(require 'yeah-i18n)
(require 'yeah-approval)
(require 'yeah-approval-ui)
(require 'yeah-control)
(require 'yeah-delegate)
(require 'yeah-digest)
(require 'yeah-disciplines)
(require 'yeah-model)
(require 'yeah-doctor-ui)
(require 'yeah-events)
(require 'yeah-input)
(require 'yeah-journal)
(require 'yeah-layout)
(require 'yeah-type-scale)
(require 'yeah-skill)
(require 'yeah-org)
(require 'yeah-result)
(require 'yeah-session-list)
(require 'yeah-tools)
(require 'yeah-ui)
(require 'yeah-gptel)

(declare-function project-current "project" (&optional maybe-prompt))
(declare-function project-root "project" (project))
(declare-function diff-buffer-with-file "diff" (&optional buffer))
(declare-function gptel-backend-name "gptel" (backend))
(defvar gptel-backend)
(defvar gptel-model)
(defvar gptel-version)

(defgroup yeah-product nil
  "Interactive Yeah product layer."
  :group 'yeah)

(defcustom yeah-data-home
  (expand-file-name "yeah/"
                    (or (getenv "XDG_DATA_HOME")
                        (expand-file-name ".local/share/" (getenv "HOME"))))
  "Directory containing durable Yeah data."
  :type 'directory
  :group 'yeah-product)

(defcustom yeah-product-refresh-interval 0.5
  "Seconds between journal refreshes in interactive session buffers."
  :type 'number
  :group 'yeah-product)

(defcustom yeah-product-stall-threshold 2.0
  "Seconds of silence that name a stall of the main thread.
The measure is the gap between two fires of the refresh timer: it
fires every half second, a gap four times that long means the thread
was frozen, and the fire that follows the thaw writes the duration
into the journal."
  :type 'number
  :group 'yeah-product)

(defcustom yeah-product-compose-on-open t
  "Open the prompt composer when a fresh session opens.
A session with no person message yet has nothing to read: the composer
is the first thing the person needs, not something to guess at.  A
resumed session opens the transcript instead."
  :type 'boolean
  :group 'yeah-product)

(defcustom yeah-product-sidebar-on-open nil
  "Show the session sidebar when a session opens.
The transcript then carries its navigation with it: the person sees
where the sessions live without guessing at a command.  The phone sets
this -- a tap on «Открыть агента» opened one pane and left the rest
to be found by hand (the walk of 2026-12-21)."
  :type 'boolean
  :group 'yeah-product)

(defcustom yeah-product-compose-on-open-always nil
  "Open the prompt composer on every session open, fresh or resumed.
The composer rides under the transcript and the cursor waits in it:
the person who opens the agent came to speak, and a resumed session
is no reason to make them ask for the input by hand.  The phone sets
this (the walk of 2026-12-21)."
  :type 'boolean
  :group 'yeah-product)

(defvar-local yeah-product--control nil
  "Controller for the current Yeah session buffer.")

(defvar-local yeah-product--refresh-timer nil
  "Timer refreshing this Yeah session buffer.")

(defvar-local yeah-product--projection nil
  "The (SESSION . RECORD-COUNT) the last projection rendered.
The projection of a long session is real work -- one pass over 26 425
records measured 0.7 s on 2026-12-11 -- and the refresh timer fires
whether the session moved or not: a session that holds the records it
held before renders the same view again for nothing.")

(defvar-local yeah-product--last-beat nil
  "The time of the last fire of this buffer's refresh timer.
The timer is the heartbeat of the interactive placement: it cannot
fire while the main thread is frozen, and the gap between two fires
is the stall the kernel survived.")

(defvar-local yeah-product--suspended nil
  "Non-nil while the frame of this session was last seen iconified.
The OS hides the frame before it freezes the process: the silence the
thaw then measures crosses a hidden frame and is suspension, not a
frozen thread the person was looking at.  Without this the phone
named hours of stall on every return to the app (2026-12-21).")

(defvar-local yeah-product--profile nil
  "Permission profile of the current Yeah session.")

(defvar-local yeah-product--root nil
  "Project root of the current Yeah session.")

(defun yeah-product-project-root ()
  "Return the current project root, or `default-directory' outside projects."
  (let ((project (and (fboundp 'project-current)
                      (project-current nil))))
    (if project
        (file-truename (project-root project))
      (file-truename default-directory))))

(defun yeah-product-session-root (&optional project-root)
  "Return the durable session directory for PROJECT-ROOT.

The data home IS the directory of Yeah: it holds `projects/', `Trash/'
and `exports/'.  The sessions of a project live in `projects/<hash>/' of
it -- once, not twice: the path of a session is what a report names, and
a doubled segment in it misleads the reader."
  (let* ((root (file-truename (or project-root (yeah-product-project-root))))
         (hash (secure-hash 'sha256 (encode-coding-string root 'utf-8)))
         (directory (expand-file-name
                     (format "projects/%s/" hash) yeah-data-home)))
    (make-directory directory t)
    (set-file-modes directory #o700)
    directory))

(defun yeah-product-latest-session-id (root)
  "Return the id of the most recent session of ROOT, or nil.
A session is resumed by its file, so a person can quit and come back."
  (let ((directory (expand-file-name "sessions" (yeah-product-session-root root))))
    (when (file-directory-p directory)
      (let ((files (directory-files directory t "\\.jsonl\\'")))
        (when files
          (file-name-base
           (car (sort files
                       (lambda (left right)
                         (let ((left-time
                                (file-attribute-modification-time
                                 (file-attributes left)))
                               (right-time
                                (file-attribute-modification-time
                                 (file-attributes right))))
                           (if (time-equal-p left-time right-time)
                               (string< left right)
                             (time-less-p right-time left-time))))))))))))

(defun yeah-product--session-id (root)
  "Return a readable unique session id for project ROOT."
  (format "%s-%s"
          (file-name-nondirectory (directory-file-name root))
          (format-time-string "%Y%m%d-%H%M%S")))

(defun yeah-product--human-answerer (request)
  "Answer REQUEST in the shared approval view.
The view names the action, its target and the change it would make, and
the person answers there: once, for the session, for the project, always for
this resource, or reject.  A question that needs no question -- a safe
read, a note into the journal of the run, a grant the standing rules
already carry -- answers itself; the person answers what remains."
  (or (yeah-approval-no-question-decision request)
      (yeah-approval-standing-decision request)
      (yeah-approval-answer
       (list :action (plist-get request :action)
             :resource (or (plist-get request :resource) "")
             :arguments (plist-get request :args)))))

(defun yeah-product--person-answerer-async (request done)
  "Answer REQUEST as the person of the attached placement without blocking.
DONE carries the decision whenever it exists.  A question that needs
no question answers at once; everything else opens the approval view,
and DONE runs from the person's answer -- the editor's event loop
never waits (the synchronous predecessor of this function froze the
person's own Emacs for the whole deadline; the walk of 2026-12-18).
A question nobody answers is refused by the deadline of the view, and
the refusal names the silence.

The answer is remembered: the interactive attached path has no run
context to remember for it, so the answerer scopes the answer itself.
The session answer writes the rules of the process -- this Emacs --
the project answer the file of the project, and the always answer the
file of the user.  The phone walk of 2026-12-24 chose `always' and the
answer behaved as `once': the next question asked again, because
nothing on this road remembered what the person had granted."
  (let ((question (list :action (plist-get request :action)
                        :resource (or (plist-get request :resource) "")
                        :arguments (plist-get request :args))))
    (or (let ((decision (or (yeah-approval-no-question-decision request)
                            (yeah-approval-standing-decision request))))
          (when decision
            (funcall done decision)
            t))
        (yeah-approval-answer-async
         question
         (lambda (decision)
           (funcall done (yeah-product--remember-answer question decision)))))))

(defun yeah-product--remember-answer (request decision)
  "Return DECISION about REQUEST with the rule it names remembered.
The scope of the answer is the scope of the carrier of this path: the
session answer names the rules of the process, the project answer the
file of the project, and the always answer the file of the user.  A
refusal and a one-time answer remember nothing.

A rule that cannot be written does not eat the answer, and does not
pretend to stand either.  The call runs, and the decision comes back as
the answer of this call alone -- `once' -- with a reason that names the
answer the person gave and the rule that was lost.  The journal then
says what happened.  The first version returned the scoped answer with
a message on the screen: the record claimed a standing grant that did
not exist, the message was gone in seconds, and the next call asked
again for a permission the person believed he had given."
  (if (not (eq (plist-get decision :effect) :allow))
      decision
    (let ((scoped (yeah-approval-scope-decision decision 'session)))
      (when (yeah-approval-remembers-p scoped)
        (when-let* ((rule (yeah-approval-remember-rule request scoped))
                    (failure
                     (condition-case err
                         (progn
                           (yeah-perm-rule-store rule 'session
                                                 #'yeah-perm-rules-add)
                           nil)
                       (error (error-message-string err)))))
          (message (yeah-tr "Yeah: the answer was not remembered: %s" failure))
          (setq scoped
                (list :effect :allow
                      :reply :once
                      :scope :once
                      :reason
                      (format "the answer %s was not remembered: %s; the call runs once and the next call asks again"
                              (string-trim (symbol-name
                                            (or (plist-get scoped :reply)
                                                :once))
                                           ":")
                              failure)))))
      scoped)))

(defun yeah-product-human-answerer (request)
  "Answer REQUEST through a one-key approval of the person.
This is the answerer of the attached placement: the run lives in the
Emacs of the person, so the person may answer."
  (yeah-product--human-answerer request))

(defun yeah-product--view (control &optional profile root cache)
  "Return the journal view of CONTROL.
PROFILE and ROOT enrich the session metadata without changing the journal.
CACHE, when given, is the journal's incremental projection cache: the view
is continued from the last call instead of rebuilt from every record."
  (let* ((session (yeah-control-session control))
         (records (yeah-session-records session))
         (view (if cache
                   (yeah-ui-view-cached records cache)
                 (yeah-ui-view records)))
         (metadata (plist-put (copy-sequence (plist-get view :session))
                              :placement "attached")))
    (plist-put metadata :project (or root
                                   (plist-get session :project-root)))
    (plist-put metadata :profile (or profile "build"))
    (when (and (boundp 'gptel-model) gptel-model)
      (plist-put metadata :model gptel-model))
    (plist-put view :session metadata)
    view))

(defun yeah-product--prompt-with-context (text context)
  "Return TEXT with the explicit composer CONTEXT appended."
  (let ((file (plist-get context :file))
        (buffer (plist-get context :buffer)))
    (concat text
            (when file (format "\n\nExplicit file context: %s" file))
            (when buffer (format "\n\nExplicit buffer context: %s" buffer)))))

(defun yeah-product--driver (control)
  "Return the attached driver for CONTROL."
  (list
   :ask (lambda (text context callback)
          (yeah-control-ask
           control (yeah-product--prompt-with-context text context))
          (when (functionp callback) (funcall callback t)))
   :steer (lambda (text context callback)
            (yeah-control-steer
             control (yeah-product--prompt-with-context text context))
            (when (functionp callback) (funcall callback t)))
   :cancel (lambda (callback)
             (yeah-control-cancel control "cancelled by user")
             (when (functionp callback) (funcall callback t)))
   :export (lambda (callback)
             (yeah-product-export)
             (when (functionp callback) (funcall callback t)))
   :close (lambda ()
            ;; The journal is the window of the run; when the person
            ;; closes it while the run is live, the run ends honestly:
            ;; the cancel record lands in the journal, and the session
            ;; never reads `running' again (wave i104).
            (when (yeah-control-active-turn control)
              (yeah-control-cancel control "the journal closed")))
   :capabilities '(:ask :steer :cancel :export)))

(defun yeah-product-render (&optional buffer)
  "Render BUFFER's session journal from scratch."
  (let ((buffer (or buffer (current-buffer))))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (let ((journal yeah-journal--current))
          (setq yeah-product--projection
                (when-let* ((session (and yeah-product--control
                                          (yeah-control-session
                                           yeah-product--control))))
                  (cons session
                        (length (yeah-session-records session)))))
          (yeah-journal-full-render
           journal (yeah-product--view yeah-product--control
                                         yeah-product--profile
                                         yeah-product--root
                                         (yeah-journal-ui-cache journal))))))))

(defun yeah-product--session-moved-p (session)
  "Return non-nil when SESSION changed its records since the last view.
The cache of the projection lives in `yeah-product--projection': the
pair of the session object and the count of the records its view
rendered last.  A new session object moves; a session whose record
count changed moved; a session that holds its records stands still."
  (let ((count (length (yeah-session-records session))))
    (not (and (eq session (car yeah-product--projection))
              (eql count (cdr yeah-product--projection))))))

(defun yeah-product--live-session-buffer (session-id)
  "Return the live journal buffer of SESSION-ID, or nil.
A session is a durable thing with one window: a second open of the
same session must focus the journal that already reads it, not grow a
pile of twin buffers whose heartbeats each outlive the tap (the phone
walk of 2026-12-23: every pick in the sidebar opened a new buffer, and
the pile kept growing `main-thread-stall' records in the sessions it
held).  The match is the session id -- ids are unique by construction
-- and a buffer without a live control answers nothing."
  (when (and session-id (stringp session-id) (not (string-empty-p session-id)))
    (cl-loop for buffer in (buffer-list)
             when (buffer-live-p buffer)
             when (with-current-buffer buffer
                    (and (derived-mode-p 'yeah-mode)
                         yeah-product--control
                         (equal session-id
                                (plist-get
                                 (yeah-control-session yeah-product--control)
                                 :id))))
             return buffer)))

(defun yeah-product--refresh ()
  "Refresh the current session buffer when its journal changed."
  (let ((control yeah-product--control)
        (journal yeah-journal--current))
    (when (and control journal)
      (when-let* ((session (yeah-control-session control)))
        (when (yeah-product--session-moved-p session)
          (setq yeah-product--projection
                (cons session
                      (length (yeah-session-records session))))
            (yeah-journal-update
             journal (yeah-product--view control
                                         yeah-product--profile
                                         yeah-product--root
                                         (yeah-journal-ui-cache journal))))))))

(defun yeah-product--push-refresh (session _type _fields _id)
  "Refresh the journal of SESSION as soon as a record lands.
The half-second poll still runs; this push makes a sent request and
a streaming answer appear without waiting for the next tick (the
responsiveness request of 2026-12-30).  `yeah-journal-update'
coalesces the flush and the view is continued from the cache, so a
burst of records costs one cheap incremental update, not a rebuild
per record.  The listener is observational: it only reads the buffer
list and refreshes the buffers that show SESSION."
  (dolist (buffer (buffer-list))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (when (and (derived-mode-p 'yeah-mode)
                   yeah-product--control
                   (eq (yeah-control-session yeah-product--control)
                       session))
          (yeah-product--refresh))))))

(add-hook 'yeah-events-write-functions #'yeah-product--push-refresh)

(defun yeah-product--note-beat ()
  "Note one fire of this buffer's refresh timer.
A gap between two fires names a stall of the main thread: the timer
cannot fire while the thread is frozen, and the fire that follows the
thaw writes `main-thread-stall' with the duration of the silence into
the journal of the session -- the number the next freeze report owes.
A gap the frame spent iconified names nothing: the OS hid the frame
before it suspended the process, so the silence is background time,
not a frozen thread -- the phone wrote hours of stall on every return
to the app (2026-12-21)."
  (let ((now (float-time))
        (iconified (eq (frame-visible-p (selected-frame)) 'icon)))
    (cond
     ;; The frame is away: the beats say nothing, the silence is
     ;; suspension and starts no stall record.
     (iconified
      (setq yeah-product--last-beat nil
            yeah-product--suspended t))
     ;; The first beat after the return: the silence crossed a hidden
     ;; frame, so it starts the baseline again instead of a record.
     (yeah-product--suspended
      (setq yeah-product--suspended nil
            yeah-product--last-beat now))
     ;; A visible frame held its silence past the threshold: the
     ;; stall the kernel survived, with the number the report owes.
     ((and yeah-product--last-beat
           (> (- now yeah-product--last-beat)
              yeah-product-stall-threshold))
      (when-let* ((session (and yeah-product--control
                                (yeah-control-session
                                 yeah-product--control))))
        (yeah-events-write
         session "main-thread-stall"
         :duration_ms (round (* 1000 (- now yeah-product--last-beat))))
        (message
         (yeah-tr "Yeah: the interface was silent for %.1f s — M-x yeah-debrief names it"
                  (- now yeah-product--last-beat))))
      (setq yeah-product--last-beat now))
     ;; A beat inside the patience: only the baseline moves.
     (t
      (setq yeah-product--last-beat now)))))

(defun yeah-product-refresh ()
  "Refresh the current Yeah session buffer."
  (interactive)
  (yeah-product--refresh))

(defvar yeah-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map yeah-journal-mode-map)
    (define-key map (kbd "a") #'yeah-product-ask)
    (define-key map (kbd "s") #'yeah-product-steer)
    (define-key map (kbd "c") #'yeah-product-cancel)
    (define-key map (kbd "r") #'yeah-product-recover-next)
    (define-key map (kbd "w") #'yeah-product-withdraw)
    (define-key map (kbd "d") #'yeah-product-diff)
    (define-key map (kbd "g") #'yeah-product-refresh)
    map)
  "Keymap for `yeah-mode'.")

(define-derived-mode yeah-mode yeah-journal-mode "Yeah"
  "Interactive Yeah session journal."
  (set-keymap-parent yeah-mode-map yeah-journal-mode-map)
  (define-key yeah-mode-map (kbd "a") #'yeah-product-ask)
  (define-key yeah-mode-map (kbd "s") #'yeah-product-steer)
  (define-key yeah-mode-map (kbd "c") #'yeah-product-cancel)
  (define-key yeah-mode-map (kbd "r") #'yeah-product-recover-next)
  (define-key yeah-mode-map (kbd "w") #'yeah-product-withdraw)
  (define-key yeah-mode-map (kbd "d") #'yeah-product-diff)
  (add-hook 'kill-buffer-hook #'yeah-product--kill-buffer nil t))

(defun yeah-product--kill-buffer ()
  "Stop the refresh timer of a dying session buffer."
  (when-let* ((timer yeah-product--refresh-timer))
    (cancel-timer timer)
    (setq yeah-product--refresh-timer nil)))

(defvar yeah-product-profile-asker nil
  "When non-nil, the function that asks for the profile of a session.
It returns the id `plan', `build' or `auto'.  The touch layer of the
phone binds a question of buttons here, because typing in a minibuffer
is the one thing a phone does worst.")

(defun yeah-product--choose-profile ()
  "Ask the person for the permission profile of the session.
The answer is `plan', `build' or `auto'; `build' is the default, and it
is the behaviour of the harness without a profile: the person is asked
for every tool that changes the world.  `auto' is for a session that
runs with nobody at the keyboard: nothing is asked, because nobody
would answer.  The variants carry their labels in the language of the
person and the answer is the id: the question of the phone binds
`yeah-product-profile-asker' to a tappable question, and a keyboard
answers through the completion.
The default rides in the DEF position and carries its capital letter --
the prefilled lowercase \\='build\\=' matched no candidate and stranded a new
person in the minibuffer once (the walk of 2026-12-18)."
  (let ((choices
         ;; The labels are literal keys of the catalog, translated at
         ;; the question, never at load; the ids are the kernel's.
         (list (cons (yeah-tr "Build — ask before changes") "build")
               (cons (yeah-tr "Plan — read only") "plan")
               (cons (yeah-tr "Auto — nobody answers, ask nothing") "auto"))))
    (if yeah-product-profile-asker
        (funcall yeah-product-profile-asker)
      (let ((answer
             (completing-read
              (yeah-tr "Yeah profile: ")
              choices
              nil t nil nil
              (caar choices))))
        (or (cdr (assoc answer choices))
            "build")))))

(defun yeah-product--system-prompt (root)
  "Return the system prompt of a session in the project ROOT.
The model is told where it works, because a model that does not know
the directory acts in a directory it guesses, and it is given the tree of
the project, because a model that does not know the tree walks it: the live
run of 2026-12-01 read the project with the shell, and two hundred and
eighty-two of its four hundred and eighty-one calls were reads and searches
that the tree answers."
  (concat yeah-discipline-delivery-opening
          yeah-gptel-prelude
          (let ((model-line (yeah-disciplines-model-line
                             (yeah-model-default))))
            (if model-line (format "%s\n" model-line) ""))
	  ;; The disciplines stand before the conventions of the
          ;; project: the rules of the road the session travels come
          ;; before the map of the ground -- the check of wave i129
          ;; holds the order, and a discipline that follows the
          ;; conventions reads as a footnote.
          (format "
%s
" (yeah-disciplines-text))
          (format "
You are working in the directory %s.
" root)
          (let ((catalog (yeah-skill-catalog root)))
            (if (and (stringp catalog) (> (length catalog) 0))
                (format "%s\n" catalog)
              ""))
          ;; The conventions of the project are the rules of the person who
          ;; owns it: the same block the road of the wire carries, from the
          ;; same reader -- a session of the product hears what a session of
          ;; the wire hears.
          (let ((conventions (yeah-disciplines-conventions root)))
            (if (stringp conventions)
                (format "\nThe conventions of the project (AGENTS.md):\n%s\n"
                        conventions)
              ""))
          (let ((tree (yeah-digest-tree-text root)))
            (if (stringp tree)
                (format "
The files of the project you are working in:
%s
The tree is a map, not a task: read the files it names.
" tree)
              ""))))

(defun yeah-product-open (&optional project-root transport answerer budget nudges frozen profile session-id compose)
  "Open or create an interactive Yeah session for PROJECT-ROOT with BUDGET.
TRANSPORT and ANSWERER are optional kernel inputs used by tests and callers;
interactive use defaults to gptel and one-key human approvals.
PROFILE is the permission profile of the session: `plan' refuses the tools
that change the world, `build' asks for them.  SESSION-ID, when given,
resumes an existing session of the project instead of starting a new one;
when that session already has a live journal buffer, the open focuses the
journal it reads -- one session, one window, no twin buffers.
COMPOSE, when non-nil, opens the composer of the session whatever its age:
the gesture that picked the session -- the pick in the sidebar -- asked for
input, and the input is what opens."
  (let* ((root (or project-root (yeah-product-project-root)))
         (existing (yeah-product--live-session-buffer session-id)))
    (if (buffer-live-p existing)
        ;; The session is already open: its journal is the session's
        ;; one window.  The pick focuses the journal that reads the
        ;; session -- the view renders from the records the session
        ;; holds, the sidebar marker follows, and no twin buffer, no
        ;; second heartbeat and no second journal grow under the tap.
        (with-current-buffer existing
          (let ((open-session (yeah-control-session yeah-product--control)))
            (yeah-product-render existing)
            (yeah-sidebar-note-current (plist-get open-session :project)
                                       (plist-get open-session :id))
            (when (yeah-product--compose-on-open-p open-session compose)
              (yeah-journal-ask-command)))
          (yeah-layout-show existing t)
          existing)
      (let* ((nudges (or nudges yeah-turn-default-max-nudges))
             (session-root (yeah-product-session-root root))
             (session (yeah-session-open (or session-id
                                             (yeah-product--session-id root))
                                         session-root
                                         root))
             (profile (or profile "build"))
             (person (or answerer #'yeah-product--human-answerer))
             (control
              (yeah-control-new
               session
               (or transport
                   (lambda (prompt callback)
                     (yeah-gptel-request
                      prompt callback
                      :system (yeah-product--system-prompt root))))
               ;; The person of the attached placement answers in the approval
               ;; view without blocking: the ask is deferred
               ;; (yeah-turn--ask-later) and the decision arrives from the
               ;; view's callback -- the synchronous ask froze the person's
               ;; own Emacs for the whole deadline (the walk of 2026-12-18;
               ;; paid the debt wave i163 named).  An answerer a caller named
               ;; keeps its own contract.
               (yeah-approval-profile-answerer
                profile
                (if answerer
                    person
                  (yeah-approval-async #'yeah-product--person-answerer-async)))
               budget nudges frozen))
             (buffer-name (format "*Yeah: %s*"
                                  (file-name-nondirectory
                                   (directory-file-name root))))
             (journal (yeah-journal-open
                       (yeah-product--driver control)
                       (yeah-product--view control profile root)
                       buffer-name)))
        (plist-put session :project-root root)
        (with-current-buffer (yeah-journal-buffer journal)
          (yeah-mode)
          (setq yeah-journal--current journal
                yeah-product--control control
                yeah-product--profile profile
                yeah-product--root root
                yeah-product--refresh-timer
                (run-at-time yeah-product-refresh-interval
                             yeah-product-refresh-interval
                           (lambda ()
                             (when (buffer-live-p (yeah-journal-buffer journal))
                               (with-current-buffer
                                   (yeah-journal-buffer journal)
                                 (yeah-product--note-beat)
                                 (yeah-product--refresh)))))))
        ;; A fresh session has nothing to read yet: the composer is the
        ;; first screen.  A resumed session opens the transcript the
        ;; person left -- and an explicit COMPOSE opens the input over
        ;; any transcript.
        (yeah-layout-show (yeah-journal-buffer journal) t)
        ;; The Yeah UI owns its scroll: pixel-precision on a graphic
        ;; display, the way the touch layer of the phone sets it up.
        (yeah-presentation-setup-scroll)
        (when yeah-product-sidebar-on-open
          (yeah-sidebar-show root))
        (when (yeah-product--compose-on-open-p session compose)
          (with-current-buffer (yeah-journal-buffer journal)
            (yeah-journal-ask-command)))
        (yeah-journal-buffer journal)))))

(defun yeah-product--fresh-session-p (session)
  "Return non-nil when SESSION has no person message yet."
  (not (cl-find "user-message" (yeah-session-records session)
                :key (lambda (record) (plist-get record :type))
                :test #'equal)))

(defun yeah-product--compose-on-open-p (session &optional force)
  "Return non-nil when opening SESSION should start in the composer.
FORCE non-nil answers yes whatever the switches of the placement say."
  (or force
      ;; The always switch is an explicit decision of the placement:
      ;; it is honored wherever the open runs, batch included.
      yeah-product-compose-on-open-always
      (and yeah-product-compose-on-open
           (not noninteractive)
           (yeah-product--fresh-session-p session))))

(defun yeah-product--current-control ()
  "Return the controller of the current `yeah-mode' buffer."
  (unless (and (derived-mode-p 'yeah-mode) yeah-product--control)
    (user-error (yeah-tr "Yeah: current buffer is not a Yeah session")))
  yeah-product--control)

(defun yeah-product-ask (&optional prompt)
  "Queue PROMPT in the current session, starting it when idle.
Interactively, open the full prompt composer."
  (interactive)
  (let ((control (yeah-product--current-control)))
    (if prompt
        (progn
          (yeah-control-ask control prompt)
          (yeah-product-refresh))
      (yeah-journal-ask-command))))

(defun yeah-product-steer (&optional prompt)
  "Queue steering clarification PROMPT for the active run.
Interactively, open the full steering composer."
  (interactive)
  (let ((control (yeah-product--current-control)))
    (if prompt
        (progn
          (yeah-control-steer control prompt)
          (yeah-product-refresh))
      (yeah-journal-steer-command))))

(defun yeah-product-cancel ()
  "Cancel the current active run."
  (interactive)
  (yeah-control-cancel (yeah-product--current-control) "cancelled by user")
  (yeah-product-refresh))

(defun yeah-product-recover-next ()
  "Explicitly start the oldest pending input."
  (interactive)
  (yeah-control-recover-next (yeah-product--current-control))
  (yeah-product-refresh))

(defun yeah-product-withdraw (id)
  "Withdraw pending input ID from the current session."
  (interactive
   (let* ((control (yeah-product--current-control))
          (pending (yeah-control-pending control))
          (choices (mapcar (lambda (input)
                             (cons (format "%s: %s"
                                           (plist-get input :id)
                                           (truncate-string-to-width
                                            (plist-get input :prompt) 60))
                                   (plist-get input :id)))
                           pending)))
     (unless choices
       (user-error (yeah-tr "Yeah: no pending input")))
     (list (cdr (assoc (completing-read "Withdraw input: " choices nil t)
                       choices)))))
  (yeah-control-withdraw (yeah-product--current-control) id)
  (yeah-product-refresh))

(defun yeah-product-export-directory ()
  "Return the directory the Org exports are written to."
  (expand-file-name "exports/" yeah-data-home))

(defun yeah-product-export ()
  "Export the current Yeah session as an Org file and open it.
The journal is written for the machine; this is the same truth for the
person, in the format the person already reads."
  (interactive)
  (let* ((control (yeah-product--current-control))
         (session (yeah-control-session control))
         (file (yeah-org-export-file session
                                     (yeah-product-export-directory))))
    (find-file file)))

(defun yeah-product-diff (path)
  "Show the difference between visiting PATH's buffer and its saved file."
  (interactive "fDiff buffer with file: ")
  (let ((buffer (find-buffer-visiting (expand-file-name path))))
    (unless (buffer-live-p buffer)
      (user-error (yeah-tr "Yeah: no visiting buffer for %s" path)))
    (diff-buffer-with-file buffer)))

(defun yeah-doctor ()
  "Display local Yeah runtime diagnostics without exposing credentials."
  (interactive)
  (yeah-doctor-ui-open))

(provide 'yeah-product)
;;; yeah-product.el ends here
