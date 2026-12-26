;;; yeah-eval-child.el --- the evaluation in a child Emacs -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The evaluation of Elisp in a child Emacs is the standing road: the
;; person asked for it to be always possible, and the child is why it
;; can be.  The child Emacs (`-Q --batch', the binary that carries this
;; kernel, no user configuration) takes the code, answers on its stdout
;; and dies -- a crash of the code is a crash of the child, a hang of
;; the code is bounded by the timeout, and the parent keeps living.
;;
;; The child is a job like the job of the shell (`yeah-process--run'):
;; the one start of a managed process, the tail of its output, the
;; timers of its life, the handle of a job that outlives the call.  The
;; first version waited for the child by spinning the event loop for up
;; to two minutes -- the editor froze under its own question.
;;
;; Two roads the first version took were wrong, and both answered
;; `exit: 0'.  `--eval' evaluates ONE form of its argument: the forms
;; after the first were never evaluated (Emacs 30.2, measured on
;; 2026-12-24: three forms, the last printed nothing, exit 0), and the
;; value of the code was never printed at all.  Now the code is a string
;; literal inside a reader, the reader reads the forms to the end of the
;; string and evaluates them in order, and the value of the last one is
;; printed.
;;
;; The boundary stays honest: the child runs with the account of the
;; person, so it is isolation from the crash and from the hang, not
;; isolation from the account -- this module is not a sandbox.  A
;; platform whose Emacs is no executable of its own may be unable to
;; start the child at all; that failure is a failed tool, named, and
;; never a false success.
;;
;; The permission road is the ordinary road of the kernel: the first
;; call asks, a standing grant covers the next, and the journal
;; records both.  The resource is its own (`elisp-child'), so a grant
;; of the living evaluation does not open the child, and a grant of
;; the child does not open the living Emacs.

;;; Code:

(require 'cl-lib)
(require 'yeah-process)
(require 'yeah-child)

(defconst yeah-eval-child--argument-limit 120000
  "The longest argument, in bytes, the child is started with.
The code rides the command line of the child inside its reader, and
Linux bounds one argument at 131072 bytes (`MAX_ARG_STRLEN').  A longer
code is refused by name before anything starts; the model writes the
code to a file and loads the file in the child.")

(defcustom yeah-eval-child-timeout 120
  "Seconds a child evaluation may run before it is stopped.
The job settles as a timeout and its answer names it: unknown is never
pass.  The ceiling of every job (`yeah-process--job-timeout-limit')
bounds it."
  :type 'integer
  :group 'yeah)

(defcustom yeah-eval-child-emacs nil
  "The Emacs that evaluates as the child, or nil for this one.
nil names the binary that carries this kernel: the same version and
the same libraries, with no user configuration.  A platform whose
Emacs is no executable of its own -- the port of Android loads its
Emacs inside the process of the application -- names the executable
of a child here.  Nothing named and nothing to start is a failed tool
that says so."
  :type '(choice (const :tag "the Emacs that carries this kernel" nil)
                 (file :tag "an executable of Emacs"))
  :group 'yeah)

(defconst yeah-eval-child--reader
  '(condition-case err
       (with-temp-buffer
         (insert yeah-eval-child--code)
         (goto-char (point-min))
         (let ((value 'yeah-eval-child--no-forms))
           (while (progn (skip-chars-forward " \t\r\n\f") (not (eobp)))
             (setq value (eval (read (current-buffer)) t)))
           (unless (eq value 'yeah-eval-child--no-forms)
             (let ((print-circle t)) (prin1 value))
             (terpri))))
     (end-of-file
      (message "yeah-eval-child: the code does not read: a form is not closed")
      (kill-emacs 1))
     (error
      (message "yeah-eval-child: %s" (error-message-string err))
      (kill-emacs 1)))
  "The forms the child evaluates around its code.
The reader is data here and one form on the command line: the forms of
the code are read from the string to its end and evaluated in order,
the value of the last one is printed, and an error -- of the code or
of its reading -- is the exit of the child with the code 1 and the
name of the error on its output.  `print-circle' keeps a circular
structure from printing forever.")

(defun yeah-eval-child--argument (code)
  "Return the one argument the child is given: the reader around CODE.
The argument is printed in ASCII: the command line is decoded by the
locale of the child, and a child started without a locale reads its
argument as Latin-1 -- the code arrives as the code whatever the
locale is."
  (let ((print-escape-nonascii t)
        (print-escape-multibyte t))
    (prin1-to-string
     `(let ((yeah-eval-child--code ,code))
        ,yeah-eval-child--reader))))

(defun yeah-eval-child--binary ()
  "Return the Emacs binary to run as the child.
The program is the launcher's answer; an explicit
`yeah-eval-child-emacs' still wins."
  (or yeah-eval-child-emacs
      (yeah-child-program)))

(defun yeah-eval-child (args done)
  "Evaluate CODE in a child Emacs; DONE receives the result of its job.
ARGS is CODE and an optional TIMEOUT in seconds.  The forms of CODE
are read in order and evaluated in order, and the output of the child
is the printed value of the last one.  The job is the job of every
managed process: it settles once -- by the exit of the child, by its
timeout or by a cancellation -- and DONE is called with its result,
which names the job, its state and its exit code.  A child that is
still running when the call has waited for it is handed over with its
handle, like a command of the shell.  Return the job ID at once."
  (unless (and (listp args) (= (length args) 1) (stringp (nth 0 args)))
    (signal 'user-error
            (list (format "yeah-eval-child: CODE must be a string, got %S"
                          (type-of (car args))))))
  (let* ((code (nth 0 args))
         (argument (yeah-eval-child--argument code)))
    (when (> (string-bytes argument) yeah-eval-child--argument-limit)
      (signal 'user-error
              (list (format
                     "yeah-eval-child: the code is too long for the command line of the child (%d bytes, at most %d): write it to a file and load the file in the child"
                     (string-bytes argument)
                     yeah-eval-child--argument-limit))))
    (yeah-child-with-environment
     (lambda ()
       (yeah-process--run
        done
        (list (yeah-eval-child--binary) "-Q" "--batch" "--eval" argument)
        :tool "eval-child"
        :command code
        :directory default-directory
        :timeout yeah-eval-child-timeout)))))

(defun yeah-eval-child-tools ()
  "Return the specification of the evaluation in a child Emacs."
  (list
   (list :name "eval-child"
         :description "Evaluate Elisp code in a child Emacs (this binary, -Q --batch, no init) and answer with the printed value of the last form. The forms are evaluated in order. The child protects this Emacs: a crash of the code is a crash of the child, a hang is bounded by the timeout, and the agent keeps living. The child runs with the account of the person -- it is not a security sandbox. An error of the code is the exit of the child with code 1 and the name of the error. The answer is the answer of a job: it names the job, its state and its exit code; a child that outlives the call answers with its handle, read with job-status and job-read. The ordinary permission road covers it: the first call asks, a standing grant covers the next, the journal records both. Use it for experiments that may crash or hang, and for Elisp that needs a bare Emacs."
         :input (list (list :name "code" :type 'string))
         :kind "execute"
         :risk "execute"
         :resource "elisp-child"
         :timeout yeah-process--job-timeout-limit
         :async t
         :handler #'yeah-eval-child)))

(provide 'yeah-eval-child)
;;; yeah-eval-child.el ends here
