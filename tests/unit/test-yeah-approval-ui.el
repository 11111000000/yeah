;;; test-yeah-approval-ui.el --- ERT tests for yeah-approval-ui -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'yeah-approval-ui)

(ert-deftest yeah-approval-ui-renders-the-question-and-the-choices ()
  "The minimal view names the question and its choices; the paperwork
waits behind the key `d'."
  (let ((render (yeah-approval--render
                 (list :action "edit" :resource "/tmp/example"
                       :arguments '(:path "/tmp/example"
                                    :content "hello\nworld")))))
    (should (string-match-p "risk:" render))
    ;; the question is one line: the action and the resource of it
    (should (string-match-p "edit" render))
    (should (string-match-p "/tmp/example" render))
    ;; the paperwork waits behind the key `d'
    (should-not (string-match-p "path: /tmp/example" render))
    (should (string-match-p "details" render))
    ;; every kernel answer with a command is offered as a button too;
    ;; the button carries the hotkey of the answer and its label
    (let ((pos nil) (cursor 0))
      (while (string-match "Allow once" render cursor)
        (setq pos (match-beginning 0)
              cursor (1+ pos)))
      (should pos)
      (let ((map (get-text-property pos 'keymap render)))
        (should (keymapp map))
        (should (eq (lookup-key map [mouse-1]) 'yeah-approval-allow-once))
        (should (eq (lookup-key map [mouse-3]) 'yeah-approval-allow-once))
      (should (eq (lookup-key map "\r") 'yeah-approval-allow-once)))
      (should (eq (get-text-property pos 'face render)
                  'yeah-approval-button))
      (should (string-match-p "o · Allow once" render))
      ;; the answers keep a line of air between neighbours: the walk of
      ;; 2026-12-25 read same-background buttons as one block
      (should (string-match-p "Allow once[ \t]*\n\n" render))
      ;; the paperwork unfolds behind `d'
      (let ((yeah-approval--details-p t))
        (let ((details (yeah-approval--render
                        (list :action "edit" :resource "/tmp/example"
                              :arguments '(:path "/tmp/example"
                                           :content "hello\nworld")))))
          (should (string-match-p "path: /tmp/example" details))
          (should (string-match-p "hello" details))
          (should (string-match-p "Preview" details)))))))

(ert-deftest yeah-approval-ui-the-queue-opens-as-a-list ()
  "The picker names every question that waits, and raising one moves
it to the head of the queue."
  (let ((first (list :request (list :action "bash" :resource "first")
                     :callback #'ignore))
        (second (list :request (list :action "edit" :resource "second")
                      :callback #'ignore))
        (buffer (get-buffer-create "*Yeah Approvals*")))
    (unwind-protect
        (progn
          (setq yeah-approval-ui--current (list first second))
          (with-temp-buffer
            (yeah-approval-ui-pick)
            (let ((list (get-buffer "*Yeah Approvals*")))
              (with-current-buffer list
                (should (string-match-p "bash  ·  first" (buffer-string)))
                (should (string-match-p "edit  ·  second" (buffer-string)))
                ;; the entry at point is the one the property carries
                (should (eq (get-text-property (point-min)
                                               'yeah-approval-entry)
                            nil)))))
          ;; raise the second: the queue moves it to the head
          (setq yeah-approval-ui--current (list first second))
          (with-current-buffer (get-buffer "*Yeah Approvals*")
            (goto-char (point-min))
            (re-search-forward "second")
            (yeah-approval-ui-raise-at-point))
          (should (eq (plist-get (car yeah-approval-ui--current) :request)
                      (plist-get second :request))))
      (setq yeah-approval-ui--current nil)
      ;; the picker is a visitor: its window goes away with the test
      (yeah-layout-hide-question)
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

(ert-deftest yeah-approval-ui-the-blink-flips-only-while-a-question-waits ()
  "The tick flips the phase; the stop clears the timer and the phase."
  (let ((yeah-approval-ui--blink nil)
        (yeah-approval-ui--blink-timer nil))
    (yeah-approval-ui--blink-start)
    (should yeah-approval-ui--blink-timer)
    (yeah-approval-ui--blink-tick)
    (should (eq yeah-approval-ui--blink t))
    (yeah-approval-ui--blink-tick)
    (should (null yeah-approval-ui--blink))
    (yeah-approval-ui--blink-stop)
    (should (null yeah-approval-ui--blink-timer))
    (should (null yeah-approval-ui--blink))))

(ert-deftest yeah-approval-ui-an-undeclared-risk-is-never-a-pass ()
  "A tool that declares no risk reads as unknown, not as safe."
  (cl-letf (((symbol-function 'yeah-risk-of) (lambda (_name) nil)))
    (let ((render (yeah-approval--render
                   (list :action "mystery-tool" :resource "/tmp/x"))))
      (should (string-match-p "unknown" render)))))

(ert-deftest yeah-approval-ui-arguments-stay-readable-without-a-plist ()
  "String and uninterpreted arguments keep a readable line."
  (should (equal (yeah-approval--argument-lines "raw arguments")
                 '("raw arguments")))
  (should (equal (yeah-approval--argument-lines nil) nil)))

(ert-deftest yeah-approval-ui-open-discards-the-input-of-the-past ()
  "A keystroke that predates the question cannot answer it."
  (let ((answered nil)
        (events (list ?s)))
    (setq unread-command-events events)
    (unwind-protect
        (progn
          (yeah-approval-open
           (list :action "bash" :resource "ls"
                 :arguments '(:command "ls"))
           (lambda (_decision) (setq answered t)))
          (should-not unread-command-events)
          (should-not answered))
      (setq unread-command-events nil)
      (setq yeah-approval-ui--current nil)
      (when (get-buffer "*Yeah Approval*")
        (kill-buffer "*Yeah Approval*")))))

(ert-deftest yeah-approval-ui-raise-returns-the-live-question ()
  "The raise road shows the approval that waits, and stops when it is answered."
  (let ((buffer nil))
    (setq buffer (yeah-approval-open
                  (list :action "bash" :resource "ls"
                        :arguments '(:command "ls"))
                  (lambda (_decision) nil)))
    (unwind-protect
        (progn
          ;; the open remembered the question that waits
          (should (buffer-live-p buffer))
          (should (= 1 (yeah-approval-ui-count)))
          (should (eq (plist-get (car yeah-approval-ui--current) :request)
                      (with-current-buffer buffer yeah-approval--request)))
          ;; the person walks away to another buffer
          (switch-to-buffer "*scratch*" t)
          (should-not (eq (window-buffer (selected-window)) buffer))
          ;; the raise road returns to the waiting view
          (yeah-approval-ui-raise)
          (should (eq (window-buffer (selected-window)) buffer))
          ;; the answer closes the road: a later raise does nothing
          (with-current-buffer buffer
            (yeah-approval--decide :once))
          (should-not yeah-approval-ui--current)
          (switch-to-buffer "*scratch*" t)
          (yeah-approval-ui-raise)
          (should-not (eq (window-buffer (selected-window)) buffer)))
      (when (buffer-live-p buffer)
        (kill-buffer buffer))
      (setq yeah-approval-ui--current nil))))

(ert-deftest yeah-approval-ui-a-second-question-waits-its-turn ()
  "Two questions that wait together are both answerable.
The second question does not take the view away from the first: the
person answers the oldest, the next question takes the view, and both
callbacks fire.  The phone walk of 2026-12-24 lost the oldest question
exactly here -- the mode line read `awaiting-approval' after the
person answered the only question they could see."
  (let ((answers nil)
        (buffer nil))
    (unwind-protect
        (progn
          (setq buffer (yeah-approval-open
                        (list :action "bash" :resource "first"
                              :arguments '(:command "ls"))
                        (lambda (reply) (push (cons "first" reply) answers))))
          (yeah-approval-open
           (list :action "edit" :resource "second"
                 :arguments '(:path "/tmp/second"))
           (lambda (reply) (push (cons "second" reply) answers)))
          ;; both questions wait, and the view still shows the first
          (should (= 2 (yeah-approval-ui-count)))
          (should (equal "first"
                         (plist-get (with-current-buffer buffer
                                      yeah-approval--request)
                                    :resource)))
          ;; the header names the question the person owes besides this one
          (should (string-match-p "2 waiting"
                                  (substring-no-properties
                                   (with-current-buffer buffer
                                     (yeah-approval--header-line)))))
          ;; answering the first does not finish the turn: the second
          ;; question takes the view
          (with-current-buffer buffer
            (yeah-approval--decide :once))
          (should (eq :once (cdr (assoc "first" answers))))
          (should (buffer-live-p buffer))
          (should (= 1 (yeah-approval-ui-count)))
          (should (equal "second"
                         (plist-get (with-current-buffer buffer
                                      yeah-approval--request)
                                    :resource)))
          ;; answering the second closes the view and the queue
          (with-current-buffer buffer
            (yeah-approval--decide :reject))
          (should (eq :reject (cdr (assoc "second" answers))))
          (should (null yeah-approval-ui--current))
          (should-not (buffer-live-p (get-buffer "*Yeah Approval*"))))
      (setq yeah-approval-ui--current nil)
      (when (get-buffer "*Yeah Approval*")
        (kill-buffer "*Yeah Approval*")))))

(ert-deftest yeah-approval-ui-a-settled-question-leaves-the-queue ()
  "A question whose deadline passed leaves the queue and the view.
The question the person was reading keeps the expiry note; a question
that waited behind it takes the view with the note above it, so no
question sits in the queue as if the person could still answer it."
  (let ((answers nil)
        (buffer nil))
    (unwind-protect
        (progn
          (setq buffer (yeah-approval-open
                        (list :action "bash" :resource "first"
                              :arguments '(:command "ls"))
                        (lambda (reply) (push (cons "first" reply) answers))))
          (yeah-approval-answer-async
           (list :action "write" :resource "/tmp/expired"
                 :arguments nil)
           (lambda (decision)
             (push (cons "second" (plist-get decision :effect)) answers))
           0.1)
          ;; the second question joined the queue behind the first
          (should (= 2 (yeah-approval-ui-count)))
          (let ((deadline (+ (float-time) 1.0)))
            (while (and (> (yeah-approval-ui-count) 1)
                        (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          ;; the expired question left; the first still waits
          (should (= 1 (yeah-approval-ui-count)))
          (should (equal "first"
                         (plist-get (plist-get (car yeah-approval-ui--current)
                                               :request)
                                    :resource)))
          ;; the view still shows the first question, undisturbed
          (should (equal "first"
                         (plist-get (with-current-buffer buffer
                                      yeah-approval--request)
                                    :resource)))
          ;; the expired question was refused on its own road
          (should (eq :deny (cdr (assoc "second" answers)))))
      (setq yeah-approval-ui--current nil)
      (when (get-buffer "*Yeah Approval*")
        (kill-buffer "*Yeah Approval*")))))

(ert-deftest yeah-approval-ui-the-question-is-a-visitor-not-a-resident ()
  "The question appears in a window of its own and the window goes
away with the answer: the layout under it -- the journal the person
was reading -- never leaves, and the screen never changes hands.
The walk of 2026-12-24 met the question replacing the whole screen."
  (let ((buffer (yeah-approval-open
                 (list :action "bash" :resource "ls"
                       :arguments '(:command "ls"))
                 (lambda (_decision) nil))))
    (unwind-protect
        (progn
          ;; the question sits in a window of its own, marked as the
          ;; visitor it is
          (should (buffer-live-p buffer))
          (let ((window (yeah-layout-question-window)))
            (should (window-live-p window))
            (should (eq (window-buffer window) buffer))
            ;; a visitor sits in a bottom side window: the main screen
            ;; -- the person's layout -- is not the road it takes
            (should (eq (window-parameter window 'window-side) 'bottom)))
          (should-not (eq (window-buffer (yeah-layout--main-window))
                          buffer))
          ;; the answer closes the visitor: the window goes away and
          ;; the buffer dies with it
          (with-current-buffer buffer
            (yeah-approval--decide :once))
          (should-not (yeah-layout-question-window))
          (should-not (buffer-live-p (get-buffer "*Yeah Approval*"))))
      (setq yeah-approval-ui--current nil)
      (when-let* ((window (yeah-layout-question-window)))
        (delete-window window))
      (when (get-buffer "*Yeah Approval*")
        (kill-buffer "*Yeah Approval*")))))

(ert-deftest yeah-approval-ui-the-answers-take-one-line-each ()
  "Every answer is a button of its own line: a row of answers on a
phone is a row of mis-taps, and the walk of 2026-12-24 read the row
as buttons glued to each other on both axes."
  (let* ((render (yeah-approval--render
                  (list :action "bash" :resource "ls"
                        :arguments '(:command "ls"))))
         (button-lines
          (seq-filter
           (lambda (line)
              (eq (get-text-property 0 'face line)
                  'yeah-approval-button))
            (split-string render "\n"))))
    ;; five answers of the kernel, five lines of buttons
    (should (= (length button-lines) 5))
    (dolist (line button-lines)
      ;; the whole line is the button: one answer, one stage, one road
      (should (eq (get-text-property 0 'face line)
                  'yeah-approval-button)))))

(ert-deftest yeah-approval-ui-the-footer-is-pressed-not-written ()
  "The paperwork and the queue are pressed things, not a line of
text: a phone has no keyboard, and the list of the questions was a
road nobody could walk there.  The list is offered only when another
question waits behind the one the view shows."
  (let* ((request (list :action "bash" :resource "shell"))
         (render (yeah-approval--render request)))
    (unwind-protect
        (progn
          ;; one question: the details are a pressed thing
          (should (string-match "d · details" render))
          (let ((pos (match-beginning 0)))
            (let ((map (get-text-property pos 'keymap render)))
              (should (keymapp map))
              (should (eq (lookup-key map [mouse-1])
                          'yeah-approval-toggle-details))
              (should (eq (lookup-key map "\r")
                          'yeah-approval-toggle-details)))
            ;; the footer is quieter than the answers: it is no answer
            (should (eq (get-text-property pos 'face render)
                        'yeah-faces-press)))
          ;; a list of one question names the question the person reads
          (should-not (string-match-p "all questions" render))
          ;; the key of the list stays on the keyboard for a queue of one
          (should (eq (lookup-key yeah-approval-mode-map "l")
                      'yeah-approval-ui-pick))
          ;; two questions wait: the list is offered as a pressed thing
          (setq yeah-approval-ui--current
                (list (list :request request :callback #'ignore)
                      (list :request request :callback #'ignore)))
          (let ((render (yeah-approval--render request)))
            (should (string-match "l · all questions (2)" render))
            (let ((map (get-text-property (match-beginning 0) 'keymap render)))
              (should (eq (lookup-key map [mouse-1]) 'yeah-approval-ui-pick))
              (should (eq (lookup-key map [mouse-3]) 'yeah-approval-ui-pick)))))
      (setq yeah-approval-ui--current nil))))

(ert-deftest yeah-approval-ui-q-gives-the-window-back-to-the-question ()
  "The list is a visitor in the window of the question: `q' closes it
without choosing, and the question that still waits is shown again in
that window.  A queue that emptied while the list was open takes the
window away, as the last answer does."
  (let ((first (list :request (list :action "bash" :resource "first")
                     :callback #'ignore))
        (second (list :request (list :action "edit" :resource "second")
                      :callback #'ignore)))
    (unwind-protect
        (progn
          (yeah-approval-open (plist-get first :request) #'ignore)
          (setq yeah-approval-ui--current (list first second))
          (yeah-approval-ui-pick)
          (let ((window (yeah-layout-question-window))
                (list (get-buffer "*Yeah Approvals*")))
            ;; the list took the window of the question
            (should (eq (window-buffer window) list))
            ;; its rows are pressed things, and each names its question
            (with-current-buffer list
              (goto-char (point-min))
              (re-search-forward "second")
              (should (eq (get-text-property (point) 'face)
                          'yeah-faces-press))
              (should (eq (plist-get
                           (get-text-property (point) 'yeah-approval-entry)
                           :request)
                          (plist-get second :request))))
            ;; q: the list goes and nothing is chosen
            (with-current-buffer list
              (yeah-approval-ui-close-list))
            (should-not (get-buffer "*Yeah Approvals*"))
            (should (= 2 (yeah-approval-ui-count)))
            (should (eq (plist-get (car yeah-approval-ui--current) :request)
                        (plist-get first :request)))
            ;; the question takes its window back, the oldest first
            (should (window-live-p window))
            (should (eq (window-buffer window) (get-buffer "*Yeah Approval*")))
            (should (equal "first"
                           (plist-get (with-current-buffer (window-buffer window)
                                        yeah-approval--request)
                                      :resource)))
            ;; the queue empties while the list is open: q takes the
            ;; window away
            (yeah-approval-ui-pick)
            (setq yeah-approval-ui--current nil)
            (with-current-buffer (get-buffer "*Yeah Approvals*")
              (yeah-approval-ui-close-list))
            (should-not (yeah-layout-question-window))
            (should-not (get-buffer "*Yeah Approvals*"))))
      (setq yeah-approval-ui--current nil)
      (yeah-layout-hide-question)
      (dolist (name '("*Yeah Approvals*" "*Yeah Approval*"))
        (when (get-buffer name)
          (kill-buffer (get-buffer name)))))))

(ert-deftest yeah-approval-ui-a-tap-past-the-word-raises-the-row ()
  "A tap that lands past the last word of a row is a tap on the row:
the row is the line, and the finger of a phone does not move point.
The first version read the question under the tap alone, and a tap
on the air of the row answered «No question at point»."
  (let ((first (list :request (list :action "bash" :resource "first")
                     :callback #'ignore))
        (second (list :request (list :action "edit" :resource "second")
                      :callback #'ignore)))
    (unwind-protect
        (progn
          (yeah-approval-open (plist-get first :request) #'ignore)
          (setq yeah-approval-ui--current (list first second))
          (yeah-approval-ui-pick)
          (with-current-buffer (get-buffer "*Yeah Approvals*")
            (goto-char (point-min))
            (re-search-forward "second")
            ;; the event of a tap names a place past the last word
            (let ((last-input-event
                   (list 'mouse-1
                         (list (selected-window) (line-end-position)))))
              (yeah-approval-ui-raise-at-point)))
          (should (eq (plist-get (car yeah-approval-ui--current) :request)
                      (plist-get second :request)))
          (should-not (get-buffer "*Yeah Approvals*")))
      (setq yeah-approval-ui--current nil)
      (yeah-layout-hide-question)
      (dolist (name '("*Yeah Approvals*" "*Yeah Approval*"))
        (when (get-buffer name)
          (kill-buffer (get-buffer name)))))))

(ert-deftest yeah-approval-ui-an-expired-last-question-closes-its-view ()
  "The last question that expires by its deadline closes the view and
stops the blink: no window keeps a question nobody can answer, and
the note of the expiry goes to the echo area."
  (let ((answers nil))
    (unwind-protect
        (progn
          (yeah-approval-answer-async
           (list :action "write" :resource "/tmp/last" :arguments nil)
           (lambda (decision)
             (push (plist-get decision :effect) answers))
           0.1)
          (let ((deadline (+ (float-time) 1.0)))
            (while (and (> (yeah-approval-ui-count) 0)
                        (< (float-time) deadline))
              (accept-process-output nil 0.05)))
          (should (= 0 (yeah-approval-ui-count)))
          (should (eq :deny (car answers)))
          ;; the window of the question is gone and the blink is quiet
          (should-not (get-buffer "*Yeah Approval*"))
          (should-not yeah-approval-ui--blink-timer))
      (setq yeah-approval-ui--current nil)
      (yeah-approval-ui--blink-stop)
      (dolist (name '("*Yeah Approvals*" "*Yeah Approval*"))
        (when (get-buffer name)
          (kill-buffer (get-buffer name)))))))

(provide 'test-yeah-approval-ui)
;;; test-yeah-approval-ui.el ends here
