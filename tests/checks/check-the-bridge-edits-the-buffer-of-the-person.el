;;; check-the-bridge-edits-the-buffer-of-the-person.el --- the bridge writes the buffer, not the disk -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The read side of the bridge was checked against a live Emacs server:
;; the bridge sees the live state of a buffer, including the changes the
;; person made after the first read.  The write side had no check at all,
;; and the live run of the moat slice found why it matters: a file that
;; the person has open is locked by their Emacs, and the harness runs in
;; another process, which cannot write it.  The answer is not to write the
;; disk behind the person, but to change the buffer the person is editing.
;;
;; This check drives a real Emacs server and measures the state, not the
;; return of the call: a bridge call may be killed by its own two-second
;; timeout after the edit has already landed, so the verdict reads the
;; buffer of the person and the file on disk.
;;
;;   - the replacement lands in the live buffer of the person;
;;   - the file on disk is not written behind their back;
;;   - the change is one step of undo in their Emacs;
;;   - a text that occurs twice is refused and the buffer is left alone;
;;   - a text that is not there is refused.

;;; Code:

(require 'cl-lib)
(require 'yeah-bridge)

(defvar yeah-check--emacs
  (or (and (getenv "EMACS") (file-executable-p (getenv "EMACS")) (getenv "EMACS"))
      (executable-find "emacs")
      (expand-file-name "~/.nix-profile/bin/emacs"))
  "The Emacs program that runs the server.")

(defvar yeah-check--emacsclient
  (let* ((dir (file-name-directory yeah-check--emacs))
         (candidate (expand-file-name "emacsclient" dir)))
    (or (and (file-executable-p candidate) candidate)
        (executable-find "emacsclient")
        candidate))
  "The emacsclient program that reaches the server.")

(defun yeah-check--daemon-start (name form)
  "Start an Emacs daemon named NAME, evaluating FORM at startup."
  (make-process
   :name "yeah-bridge-edit-server"
   :command (list yeah-check--emacs
                  (concat "--daemon=" name)
                  "--eval" form)
   :connection-type 'pipe
   :noquery t))

(defun yeah-check--daemon-eval (name expression)
  "Evaluate EXPRESSION in the server NAME and return the printed result."
  (with-temp-buffer
    (let ((code (call-process yeah-check--emacsclient nil t nil
                              "-s" name "--eval" expression)))
      (list code (string-trim (buffer-string))))))

(defun yeah-check--daemon-await (name)
  "Wait until the server NAME answers, at most 8 seconds."
  (let ((deadline (+ (float-time) 8)))
    (while (and (not (equal (car (yeah-check--daemon-eval name "t")) 0))
                (< (float-time) deadline))
      (accept-process-output nil 0.1))
    (equal (car (yeah-check--daemon-eval name "t")) 0)))

(defun yeah-check--daemon-stop (name)
  "Ask the server NAME to stop."
  (ignore-errors (yeah-check--daemon-eval name "(kill-emacs)")))

(defun yeah-check--bridge-read (name &optional timeout)
  "Return the text of the buffer NAME of the person, or nil.
The bridge call may lose the race with its own two-second timeout on a
loaded machine, so the read is repeated until it answers."
  (let ((deadline (+ (float-time) (or timeout 15)))
        (text nil))
    (while (and (null text) (< (float-time) deadline))
      (setq text (condition-case failure
                     (let ((yeah-bridge-program yeah-check--emacsclient)
                           (yeah-bridge-server *yeah-check--server*))
                       (yeah-bridge-buffer-read name))
                   (error nil)))
      (unless text
        (accept-process-output nil 0.2)))
    text))

(defun yeah-check--bridge-edit (name old-str new-str)
  "Call the bridge edit of the person and return what it answered.
The answer may be an error: the verdict of the check is the state of
the buffer, not the answer of the call.  The call may lose the race with
the two-second timeout of the bridge on a loaded machine -- the read is
repeated for the same reason -- so the call is repeated until it answers
with something that is not the timeout, or until its own deadline is
spent.  A refusal is an answer and is kept: what the check measures is
the refusal, and the refusal is the same on every attempt."
  (let ((deadline (+ (float-time) 15))
        (answer nil))
    (while (and (< (float-time) deadline)
                (or (null answer)
                    (and (stringp answer)
                         (string-match-p "did not answer" answer))))
      (setq answer
            (condition-case failure
                (let ((yeah-bridge-program yeah-check--emacsclient)
                      (yeah-bridge-server *yeah-check--server*))
                  (yeah-bridge-buffer-edit name old-str new-str))
              (error (format "ERROR %S" failure))))
      (unless (and (stringp answer)
                   (not (string-match-p "did not answer" answer)))
        (accept-process-output nil 0.2)))
    answer))
(let* ((failures nil)
       (name (format "yeah-bridge-edit-%d" (random 1000000)))
       (directory (make-temp-file "yeah-bridge-edit" t))
       (file (expand-file-name "calc.py" directory)))
  (setq *yeah-check--server* name)
  (unwind-protect
      (progn
        (with-temp-file file
          (insert "def add(a, b):\n    return a - b\n"))
        (yeah-check--daemon-start
         name
         (format "(progn (find-file %S))" file))
        (unless (yeah-check--daemon-await name)
          (push "the Emacs server did not answer" failures))
        ;; The replacement lands in the buffer of the person.
        (let ((answer (yeah-check--bridge-edit "calc.py" "return a - b" "return a + b")))
          (unless (or (string-match-p "\\`edited \"calc\\.py\":" answer)
                      (string-match-p "\\`edited calc\\.py:" answer))
            (message "bridge edit: the answer of the bridge was: %S" answer)))
        (let ((text (yeah-check--bridge-read "calc.py")))
          (unless (and text (string-match-p "return a \\+ b" text))
            (push (format "the buffer of the person does not hold the new text: %S"
                          text)
                  failures)))
        ;; The file on disk is not written behind the back of the person.
        (with-temp-buffer
          (insert-file-contents file)
          (unless (string-match-p "return a - b" (buffer-string))
            (push "the bridge wrote the file on disk behind the back of the person"
                  failures)))
        ;; The change is one step of undo in their Emacs.
        (yeah-check--daemon-eval
         name
         "(with-current-buffer \"calc.py\" (undo))")
        (let ((text (yeah-check--bridge-read "calc.py")))
          (unless (and text (string-match-p "return a - b" text))
            (push "the change is not one step of undo in the Emacs of the person"
                  failures)))
        ;; A text that occurs twice is refused.
        (yeah-check--daemon-eval
         name
         "(with-current-buffer \"calc.py\" (goto-char (point-max)) (insert \"\\nreturn a - b\\n\"))")
        (let ((answer (yeah-check--bridge-edit "calc.py" "return a - b" "return a * b")))
          (unless (string-match-p "occurs 2 times" answer)
            (push (format "the bridge did not refuse a text that occurs twice: %S"
                          answer)
                  failures)))
        ;; A text that is not there is refused.
        (let ((answer (yeah-check--bridge-edit "calc.py" "no such text" "something")))
          (unless (string-match-p "occurs 0 times" answer)
            (push (format "the bridge did not refuse a text that is not in the buffer: %S"
                          answer)
                  failures)))
        ;; The buffer of the person is what it was: the refusals changed nothing.
        (let ((text (yeah-check--bridge-read "calc.py")))
          (unless (and text (string-match-p "return a - b" text)
                       (not (string-match-p "return a \\* b" text)))
            (push (format "a refused edit changed the buffer of the person: %S" text)
                  failures))))
    (yeah-check--daemon-stop name)
    (ignore-errors (delete-directory directory t))
    (dolist (failure failures)
      (message "bridge edit: %s" failure))
    (if failures
        (kill-emacs 1)
      (kill-emacs 0))))

;;; check-the-bridge-edits-the-buffer-of-the-person.el ends here
