;;; test-yeah-approval-async.el --- the async approval answers once, honestly -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; `yeah-approval-answer-async' is the road the service placement asks
;; the person by.  The unit tests pin its three contracts: the call
;; returns before the answer, the person's decision reaches CONTINUE
;; exactly once, and a request that nobody answers is refused by the
;; deadline with a reason that names the silence -- and a late answer
;; after the expiry changes nothing.

;;; Code:

(require 'ert)
(require 'yeah-approval-ui)

(ert-deftest yeah-approval-async-returns-before-the-answer-and-delivers-it-once ()
  "The call itself does not wait: it returns while the view is undecided,
and the person's decision reaches CONTINUE exactly once."
  (let ((returned nil)
        (decisions nil)
        timer)
    (setq timer
          (yeah-approval-answer-async
           (list :action "edit" :resource "/tmp/x.el" :arguments nil)
           (lambda (decision) (push decision decisions))))
    ;; the call returned: the timer is a value, the view is undecided
    (should (null decisions))
    (should (with-current-buffer "*Yeah Approval*"
              (null yeah-approval--decided)))
    (with-current-buffer "*Yeah Approval*"
      (yeah-approval--decide :session))
    (should (eq (plist-get (car decisions) :effect) :allow))
    (should (eq (plist-get (car decisions) :reply) :session))
    (should (= (length decisions) 1))
    ;; a second decision is refused by the view itself
    (should (null (get-buffer "*Yeah Approval*")))
    (setq returned timer)))

(ert-deftest yeah-approval-async-refuses-after-the-deadline-and-names-the-silence ()
  "A request that nobody answers is refused by the deadline; the reason
names the silence instead of blaming the person, the view says it
expired, and a late answer changes nothing."
  (let ((decisions nil)
        (deadline 0.2))
    (yeah-approval-answer-async
     (list :action "write" :resource "/tmp/x.el" :arguments nil)
     (lambda (decision) (push decision decisions))
     deadline)
    (let ((deadline-arrived
           (+ (float-time) deadline 1.0)))
      (while (and (null decisions) (< (float-time) deadline-arrived))
        (accept-process-output nil 0.05)))
    (should (= (length decisions) 1))
    (should (eq (plist-get (car decisions) :effect) :deny))
    (should (string-match-p "no answer within"
                            (plist-get (car decisions) :reason)))
    ;; the view named the expiry and refuses a late answer
    (let ((buffer (get-buffer "*Yeah Approval*")))
      (when buffer
        (with-current-buffer buffer
          (should (string-match-p "expired" (buffer-string)))
          (should-error (yeah-approval--decide :once)))))))

(ert-deftest yeah-approval-async-refusal-reason-is-not-a-refusal-of-the-person ()
  "The deadline refusal and the person's rejection carry different
reasons: a journal that reads the silence as a refusal of the person
lies about who refused."
  (let ((answers nil))
    (yeah-approval-answer-async
     (list :action "write" :resource "/tmp/x.el" :arguments nil)
     (lambda (decision) (push decision answers))
     0.2)
    (let ((deadline-arrived (+ (float-time) 1.2)))
      (while (and (null answers) (< (float-time) deadline-arrived))
        (accept-process-output nil 0.05)))
    (should (string-prefix-p "no answer"
                             (plist-get (car answers) :reason)))
    (let ((human nil))
      (yeah-approval-answer-async
       (list :action "write" :resource "/tmp/x.el" :arguments nil)
       (lambda (decision) (push decision human))
       5)
      (with-current-buffer "*Yeah Approval*"
        (yeah-approval--decide :reject))
      (should (equal (plist-get (car human) :reason)
                     "rejected by the person")))))

(ert-deftest yeah-profile-answerer-carries-a-marked-person ()
  "The profile answers what it decides at once; what the profile leaves
to the person waits for the person's answer -- the composition stays
deferred, so the editor that carries the run never blocks on the
question."
  (let* ((person-asks nil)
         (person (yeah-approval-async
                  (lambda (request done)
                    (setq person-asks (cons request person-asks))
                    (run-at-time 0.05 nil done
                                 (list :effect :allow :reply :once)))))
         (build-answerer (yeah-approval-profile-answerer "build" person))
         (plan-answerer (yeah-approval-profile-answerer "plan" person))
         (answers nil))
    ;; build grants nothing: the write waits for the person.  The entry
    ;; of a marked answerer is yeah-approval-resolve -- the same road
    ;; the turn of a run takes.
    (yeah-approval-resolve
     build-answerer
     (list :action "write" :resource "/tmp/x.el" :args nil)
     (lambda (decision) (push decision answers)))
    (should (null answers))
    (should person-asks)
    (let ((deadline (+ (float-time) 2)))
      (while (and (null answers) (< (float-time) deadline))
        (accept-process-output nil 0.05)))
    (should (eq (plist-get (car answers) :effect) :allow))
    (should (eq (plist-get (car answers) :reply) :once))
    ;; plan decides at once: the person is never asked
    (setq answers nil person-asks nil)
    (yeah-approval-resolve
     plan-answerer
     (list :action "write" :resource "/tmp/x.el" :args nil)
     (lambda (decision) (push decision answers)))
    (should (eq (plist-get (car answers) :effect) :deny))
    (should (null person-asks))))

(provide 'test-yeah-approval-async)
;;; test-yeah-approval-async.el ends here
