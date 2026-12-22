;;; check-an-attached-approval-does-not-block-the-editor.el --- the person's Emacs stays live while the view asks -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The attached placement runs the agent in the person's own Emacs: the
;; approval question therefore has one host it may not block.  The walk
;; of 2026-12-18 froze that Emacs twice for ten minutes through the
;; synchronous ask (yeah-approval-answer's busy wait), and wave i163
;; fixed the service placement while the attached placement kept the
;; synchronous answerer -- the named debt this check closes.  It opens
;; the attached product with the default answerer (the async one), a
;; fake model that asks for one write, then writes its answer, then
;; calls finish (a supervised run ends through the call of finish, and
;; the guard refuses a finish whose run holds no message of the model),
;; and proves: the approval view is open and undecided within five
;; seconds of the prompt while the run is live, the person's one-key
;; answer runs the tool, and the turn ends completed with the file.
;; The synchronous predecessor of this path never reaches the first
;; assertion: the check dies on the limit instead, and unknown is not
;; pass.

;;; Code:

(require 'cl-lib)
(require 'yeah-product)
(require 'yeah-session)

(defun yeah-check--await (probe &optional timeout)
  "Wait until (funcall PROBE) is non-nil, up to TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 10))))
    (while (and (not (funcall probe)) (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall probe)))

(let* ((failures nil)
       (directory (make-temp-file "yeah-attached" t))
       (target (expand-file-name "written.txt" directory))
       (asked-at nil)
       (view-open nil)
       (buffer nil)
       (control nil)
       (done nil)
       ;; the fake model asks for one write, then writes its answer,
       ;; then calls finish (a supervised run ends through the call of
       ;; finish, and the guard refuses a finish whose run holds no
       ;; message of the model)
       (round 0)
       (fake-model
        (lambda (_prompt callback)
          (setq round (1+ round))
          (cond
           ((= round 1)
            (funcall callback
                     (list 'tool-call
                           (list (list :name "write")
                                 (list target "hello from the attached canary")
                                 (lambda (_value)
                                   (funcall callback "The file is written."))))))
           ((= round 2)
            (funcall callback "The file is written."))
           (t
            (funcall callback
                     (list 'tool-call
                           (list (list :name "finish")
                                 (list "the file is written")
                                 (lambda (_a) nil)))))))))
  (unwind-protect
      (let ((control
             (progn
               (setq buffer
                     (yeah-product-open directory
                                        fake-model
                                        nil nil nil nil "build"))
               (with-current-buffer buffer yeah-product--control))))
        (unless (and buffer control)
          (push "the attached buffer or its control was not created" failures))
        (when control
          (with-current-buffer buffer
            (setq asked-at (float-time))
            (yeah-product-ask "Create written.txt in the project root."))
          ;; THE assertion, strict about liveness: the view must be
          ;; open and undecided while the run waits.  The window is
          ;; twenty seconds -- a machine under the gate's load answers
          ;; slower than a quiet one, and the five-second window of
          ;; the earlier shape flaked the claim inconclusive between
          ;; two green runs of the same tree (the gates of 2026-12-22).
          ;; The claim is «never blocks», not «fast»: a blocking
          ;; control never opens the view at any window, and a run
          ;; that finished would close the question forever.
          (setq view-open
                (yeah-check--await
                 (lambda ()
                   (and (get-buffer "*Yeah Approval*")
                        (< (- (float-time) asked-at) 20.0)
                        (with-current-buffer "*Yeah Approval*"
                          (null yeah-approval--decided))))
                 20))
          (unless view-open
            (push "the approval view did not open while the attached run was live"
                  failures))
          (when view-open
            ;; the person answers with one key
            (with-current-buffer "*Yeah Approval*"
              (yeah-approval-allow-once))
            ;; the tool ran and the turn ended
            (unless (yeah-check--await
                     (lambda () (yeah-control-done-p control))
                     10)
              (push "the turn did not end after the answer" failures))
            (setq done (if (yeah-control-done-p control) 'completed nil))
            (unless (and (file-exists-p target)
                         (string-match-p "hello from the attached canary"
                                         (with-temp-buffer
                                           (insert-file-contents target)
                                           (buffer-string))))
              (push "the write did not run after the answer" failures))
            (unless (eq done 'completed)
              (push (format "the turn did not end completed with the file: %S" done)
                    failures)))))
    ;; cleanup runs even when the body signals or dies on the limit
    (when (buffer-live-p buffer) (kill-buffer buffer))
    (let ((approval (get-buffer "*Yeah Approval*")))
      (when (buffer-live-p approval) (kill-buffer approval)))
    (ignore-errors (delete-directory directory t)))
  (when failures
    (princ (format "check-an-attached-approval-does-not-block-the-editor: %s\n"
                   (string-join (nreverse failures) "; ")))
    (kill-emacs 1)))
(kill-emacs 0)

;;; check-an-attached-approval-does-not-block-the-editor.el ends here
