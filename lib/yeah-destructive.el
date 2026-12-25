;;; yeah-destructive.el --- the tree is not a scratch directory -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free for use under the Apache License, Version 2.0.

;;; Commentary:
;;
;; A run of the agent lives inside a tree, and a tool call of that run
;; may order the tree destroyed.  The session of 2026-12-18 15:33 UTC
;; (session-17-9b66bc) removed the whole working repository with
;; `rm -rf tests/checks/../..': the permission road passed the call,
;; and the auto profile has nobody to ask.  This module refuses such a
;; call before the permission road sees it -- structurally, whatever
;; the profile says.  A recursive removal whose target resolves to the
;; tree the run works in or above it, a filesystem format, a raw write
;; to a whole device, and a machine power or restart are destruction no
;; profile may pass; `yeah-destructive-allow' names the only person who
;; may open the road, and the person answers for it explicitly.

;;; Code:

(require 'cl-lib)

(declare-function gptel-tool-p "gptel" (object))

(defcustom yeah-destructive-allow nil
  "Whether a destructive command on the tree the run lives in may pass.
Nil -- the default -- refuses it structurally, whatever the permission
profile says.  T to allow: the person answers for the destruction
explicitly, and nothing in the kernel stops it."
  :type 'boolean
  :group 'yeah)

(defconst yeah-destructive-refusal
  "The command was refused: this run holds a command that may destroy the tree the run lives in -- a recursive removal of the working directory or above it, a filesystem format, a raw write to a whole device, or a machine power or restart.  The permission profile cannot answer for it: the auto profile has nobody to ask, and the person answers for destruction explicitly.  Reformulate the call without the destruction, or run it outside this tree."
  "The refusal a destructive call reads.")

(defun yeah-destructive--bash-command (call)
  "Return the command the bash CALL carries, or nil.
The call is the shape the turn carries: the tool first, the arguments
second, the continuation third.  The tool is a gptel-tool when gptel is
loaded, and a plist with a :name key otherwise."
  (let* ((tool (nth 0 call))
         (name (cond ((and (fboundp 'gptel-tool-name)
                           (gptel-tool-p tool))
                      (gptel-tool-name tool))
                     ((plist-get tool :name) (plist-get tool :name))
                     (t nil)))
         (raw (nth 1 call))
         (args (if (stringp raw)
                   (condition-case nil
                       (car (read-from-string raw))
                     (error nil))
                 raw))
         (first (and (listp args) (car args))))
    (and (equal name "bash") (stringp first) first)))

(defun yeah-destructive--rm-recursive-p (tokens)
  "Return non-nil when TOKENS (the words of an rm or rmdir) ask for recursion."
  (cl-some
   (lambda (token)
     (and (string-prefix-p "-" token)
          (not (equal token "--"))
          (string-match-p "r" token)))
   tokens))

(defun yeah-destructive--rm-target-escapes-p (token root)
  "Return non-nil when the path TOKEN reaches the tree ROOT or above it.
A path that holds `..' escapes by definition; an absolute path that is
the root or one of its ancestors does too."
  (or (string-match-p "\\.\\." token)
      (string-prefix-p
       (file-name-as-directory
        (expand-file-name token (file-name-as-directory root)))
       (file-name-as-directory root))))

(defun yeah-destructive-command-p (command &optional root)
  "Return non-nil when COMMAND may destroy the tree the run lives in.
A recursive removal whose target resolves to the working directory or
above it, a filesystem format, a raw write to a whole device, and a
machine power or restart.  A recursive removal inside the tree (the
territory of `make clean') and anything outside it stay new questions:
the guard exists for the tree, not for the sweep of a scratch
directory.  ROOT is the directory the run works in; nil means the
working directory of this Emacs."
  (when (stringp command)
    (let* ((tokens (split-string command "[ \t]+" t))
           (program (and tokens (file-name-nondirectory (car tokens))))
           (root (file-name-as-directory (or root default-directory))))
      (cond
       ((member program '("mkfs" "mkfs.ext2" "mkfs.ext3" "mkfs.ext4"
                          "mkfs.xfs" "mkfs.btrfs" "shutdown" "reboot"
                          "halt" "poweroff"))
        t)
       ((equal program "dd")
        (cl-some
         (lambda (token) (string-prefix-p "of=/dev/" token))
         (cdr tokens)))
       ((member program '("rm" "rmdir"))
        (and (yeah-destructive--rm-recursive-p (cdr tokens))
             (cl-some
              (lambda (token)
                (and (not (string-prefix-p "-" token))
                     (yeah-destructive--rm-target-escapes-p token root)
                     t))
              (cdr tokens))
             t))))))

(defun yeah-destructive-batch-p (calls &optional root)
  "Return non-nil when a batch carries a possibly destructive command.
CALLS is the batch.  ROOT is the directory the run works in, as
`yeah-destructive-command-p' reads it."
  (cl-some
   (lambda (call)
     (let ((command (yeah-destructive--bash-command call)))
       (and command
            (yeah-destructive-command-p command root))))
   calls))

(provide 'yeah-destructive)
;;; yeah-destructive.el ends here
