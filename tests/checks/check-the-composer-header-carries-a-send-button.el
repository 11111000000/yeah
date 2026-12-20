;;; check-the-composer-header-carries-a-send-button.el --- the Send button -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it under the terms of
;; the Apache License, Version 2.0.

;;; Commentary:
;;
;; C-c C-c sends the prompt, and a phone has no C-c: the person held
;; a draft they could not send without a keyboard.  This check holds
;; the button: the header line of every composer carries a Send that
;; is bound to `yeah-compose-send' -- the same road the key walks --
;; and a send through the button's command delivers the text to the
;; target and closes the composer.  The draft of one session also
;; survives the reopening of its composer: the words the person typed
;; are the state, and the geometry is not.
;;
;; The verdict is decided by construction: the control of the claim
;; removes the button from the header, and the check then fails by
;; its own assertion, because the header carries no Send at all.
;;
;; Exit codes: 0 -- the composer carries its Send; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-compose)
(require 'yeah-layout)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--reset-frame ()
  "Delete the composer's side window and leave one plain window."
  (dolist (window (window-list))
    (when (window-parameter window 'window-side)
      (ignore-errors (delete-window window))))
  (ignore-errors (delete-other-windows)))

(defun yeah-check--send-button (buffer)
  "Return the Send button element of BUFFER's header, or nil."
  (with-current-buffer buffer
    (cl-find-if (lambda (element)
                  (and (stringp element)
                       (string-match-p "Send" element)))
                (yeah-compose--header))))

(unwind-protect
    (let ((sent nil))
      (let ((composer (yeah-compose-open (lambda (text _context)
                                            (push text sent))
                                          :ask nil "send-button-check")))
        (with-current-buffer composer
          (insert "кнопка отправляет")
          (let ((button (yeah-check--send-button composer)))
            (unless button
              (push "the composer header carries no Send button"
                    yeah-check--failures))
            (when button
              (let ((keymap (get-text-property 0 'keymap button)))
                (unless (keymapp keymap)
                  (push "the Send button carries no keymap"
                        yeah-check--failures))
                (unless (and (keymapp keymap)
                             (eq (lookup-key keymap [header-line mouse-1])
                                 'yeah-compose-send))
                  (push "the Send button is not bound to yeah-compose-send"
                        yeah-check--failures))))
            ;; the button's command is the road the key walks: the
            ;; prompt leaves through the target
            (when buffer-file-name
              (push "the composer gained a file name"
                    yeah-check--failures))
            (yeah-compose-send)
            (unless (equal sent '("кнопка отправляет"))
              (push "the send of the button's command did not deliver the text"
                    yeah-check--failures))
            (when (buffer-live-p composer)
              (push "the sent composer stayed open"
                    yeah-check--failures)))))
      ;; a draft survives the reopening of its composer
      (let ((first (yeah-compose-open (lambda (&rest _) nil)
                                      :ask "черновик" "send-button-draft")))
        (let ((second (yeah-compose-open (lambda (&rest _) nil)
                                          :ask nil "send-button-draft")))
          (unless (eq second first)
            (push "reopening the composer of a session made a second one"
                  yeah-check--failures))
          (with-current-buffer second
            (unless (string-match-p "черновик" (buffer-string))
              (push "the unsent draft did not survive the reopening"
                    yeah-check--failures))))
        (when (buffer-live-p first)
          (kill-buffer first)))
      )
  (yeah-check--reset-frame))

(dolist (failure yeah-check--failures)
  (message "composer-send: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-the-composer-header-carries-a-send-button.el ends here
