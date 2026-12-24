;;; test-yeah-approval-ui.el --- ERT tests for yeah-approval-ui -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'yeah-approval-ui)

(ert-deftest yeah-approval-ui-renders-risk-arguments-and-choices ()
  "The question names the declared risk, its arguments and its choices."
  (let ((render (yeah-approval--render
                 (list :action "edit" :resource "/tmp/example"
                       :arguments '(:path "/tmp/example"
                                    :content "hello\nworld")))))
    (should (string-match-p "risk:" render))
    (should (string-match-p "path: /tmp/example" render))
    ;; a multi-line value shows one line and keeps its full text
    (should (string-match-p "hello" render))
    ;; every kernel answer with a command is offered as a button too;
    ;; the plain offer line is named first, the button comes last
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
                  'yeah-approval-button)))))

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

(provide 'test-yeah-approval-ui)
;;; test-yeah-approval-ui.el ends here
