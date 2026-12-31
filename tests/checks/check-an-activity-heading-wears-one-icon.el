;;; check-an-activity-heading-wears-one-icon.el --- one heading, one mark -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The walk of 2026-12-31 saw the Activity heading wear its mark
;; twice on the phone: the outline drew the kind's glyph and the
;; label drew it again.  A heading whose outline draws its own glyph
;; leaves the label its words alone -- one heading, one mark.  The
;; check stubs the presentation marker and the label's icon glyph,
;; and holds every heading the journal types to the rule: the star
;; carries the marker, and the words after it carry no glyph of
;; their own.  The kernel runs on any display; the batch needs the
;; stubs because it draws nothing of itself.
;;
;; Exit codes: 0 -- every heading carries one mark; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(defvar yeah-check-hicon--failures nil)

(defun yeah-check-hicon--note (ok what)
  (unless ok
    (setq yeah-check-hicon--failures (cons what yeah-check-hicon--failures))
    (message "FAIL %s" what)))

(defun yeah-check-hicon--view ()
  "Return a view of a turn with an activity of two calls."
  (yeah-ui-view
   (list (list :type "user-message" :id 1 :payload "analyze the causes")
         (list :type "tool-request" :id 2 :tool "journal-query"
               :args "(\"records, last\")" :tool_call_id "call-1")
         (list :type "tool-end" :id 3 :tool "journal-query" :ok t
               :payload "ok" :tool_call_id "call-1")
         (list :type "assistant-message" :id 4 :payload "the causes follow"))))

(defun yeah-check-hicon--heading-bounds (buffer label)
  "Return the bounds of the heading line of BUFFER naming LABEL."
  (with-current-buffer buffer
    (goto-char (point-min))
    (let ((found nil))
      (while (and (not found) (re-search-forward label nil t))
        (when (get-text-property (line-beginning-position)
                                 'yeah-journal-heading)
          (setq found (cons (line-beginning-position)
                            (line-end-position)))))
      found)))

(defvar yeah-check-hicon--buffer nil)

(defun yeah-check-hicon--run ()
  "Render the view under the stubs and hold the headings to the rule."
  (cl-letf (((symbol-function 'yeah-presentation-marker)
             (lambda (&rest _) (propertize "\u25b8" 'face 'shadow)))
            ((symbol-function 'yeah-faces--icon)
             (lambda (kind override face &rest _)
               ;; The stub honors the label's own suppression: `never'
               ;; draws nothing, whatever glyph the stub could paint.
               (and (not (eq override 'never))
                    (propertize (string #xeab4) 'face face)))))
    (setq yeah-check-hicon--buffer
          (get-buffer-create "*Yeah check heading icon*"))
    (with-current-buffer yeah-check-hicon--buffer
      (let ((journal (yeah-journal--make :buffer yeah-check-hicon--buffer
                                         :driver nil)))
        (yeah-journal-mode)
        (let ((inhibit-read-only t))
          (erase-buffer))
        (setq yeah-journal--current journal)
        (yeah-journal-full-render journal (yeah-check-hicon--view))))))

(defun yeah-check-hicon--assert-headings ()
  "Hold every heading the render typed to one mark."
  (dolist (label '("Activity" "User" "Yeah"))
    (let ((bounds (yeah-check-hicon--heading-bounds
                   yeah-check-hicon--buffer label)))
      (yeah-check-hicon--note
       bounds (format "the heading of %s is missing" label))
      (when bounds
        (with-current-buffer yeah-check-hicon--buffer
          (let* ((beg (car bounds))
                 (marker-disp (get-text-property beg 'display)))
            (yeah-check-hicon--note
             (and (stringp marker-disp)
                  (string-prefix-p "\u25b8" marker-disp))
             (format "the outline of %s carries no marker glyph" label))
            (goto-char beg)
            (let ((words (buffer-substring-no-properties
                          (+ beg 2) (line-end-position)))
                  (glyphs 0))
              (dolist (c (string-to-list words))
                (when (and (>= c #xe000) (<= c #xf8ff))
                  (setq glyphs (1+ glyphs))))
              (yeah-check-hicon--note
               (= glyphs 0)
               (format "the words of %s carry %d glyph(s) beside the marker"
                       label glyphs)))))))))

(defun yeah-check-hicon--run-and-report ()
  "Run the render, the assertions, and answer the verdict."
  (yeah-check-hicon--run)
  (yeah-check-hicon--assert-headings)
  (when (buffer-live-p yeah-check-hicon--buffer)
    (kill-buffer yeah-check-hicon--buffer))
  (if yeah-check-hicon--failures
      (progn
        (dolist (failure (nreverse yeah-check-hicon--failures))
          (message "heading icon FAIL: %s" failure))
        (kill-emacs 1))
    (message "heading icon: every heading carries one mark")
    (kill-emacs 0)))

(yeah-check-hicon--run-and-report)

;;; check-an-activity-heading-wears-one-icon.el ends here
