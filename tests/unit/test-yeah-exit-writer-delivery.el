;;; test-yeah-exit-writer-delivery.el --- a death delivers the words -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session-9-5d3786 lost its final words to the service death
;; of 2026-12-17 05:14:31: the model composed the answer in its
;; thinking, the service died mid-turn, and the person received nothing.
;; The exit writer delivers the composed answer of the dead run's
;; thinking before the service records -- a death must not eat the
;; answer the model already wrote.
;;
;; Control: removing the delivery call from the exit writer reds the
;; assistant-message should.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-exit-writer)

(ert-deftest yeah-exit-writer-delivers-the-composed-answer ()
  "A run the service death left unterminated still delivers the words
its thinking composed: the assistant-message lands before the service
records, marked as coming from thinking."
  (let* ((tmpdir (make-temp-file "yeah-exit-delivery" t))
         (session (yeah-session-open "exit-delivery" tmpdir))
         (composition (concat "The answer of the task, composed by the model "
                              "in its thinking on the way out: рекурсия — это "
                              "функция, которая вызывает сама себя, и её база "
                              "останавливает вызовы. ")))
    (unwind-protect
        (progn
          ;; A run the service death left unterminated: the reasoning
          ;; holds the composition, a tool-end resets nothing after it.
          (yeah-events-write session "turn-start" :turn_id "run-x-turn-1"
                             :prompt "the question")
          (yeah-events-write session "request-started" :turn_id "run-x-turn-1")
          (dotimes (_ 6)
            (yeah-events-write-with-context session "reasoning"
                                          (list :run_id "run-x-turn-1")
                                          :payload composition))
          (yeah-events-write-with-context session "usage"
                                          (list :run_id "run-x-turn-1")
                                          :input 100 :output 40)
          (yeah-exit-writer-close-runs session)
          (let* ((records (yeah-session-records session))
                 (messages (cl-remove-if-not
                            (lambda (r)
                              (and (equal "assistant-message"
                                          (plist-get r :type))
                                   (plist-get r :from-thinking)))
                            records)))
            (should (= 1 (length messages)))
            (should (string-match-p "рекурсия"
                                    (plist-get (car messages) :payload)))
            ;; The message lands before the service records: the
            ;; chronology of the journal is the chronology of the death.
            (let ((ids (mapcar (lambda (r) (plist-get r :id)) records))
                  (msg-id (plist-get (car messages) :id))
                  (unf-id (plist-get (car (cl-remove-if-not
                                            (lambda (r)
                                              (equal "unfinished"
                                                     (plist-get r :type)))
                                            records))
                                     :id)))
              (should (and msg-id unf-id (< msg-id unf-id))))))
      (ignore-errors (delete-directory tmpdir t)))))

(ert-deftest yeah-exit-writer-short-thinking-delivers-nothing ()
  "A final block under the delivery threshold delivers nothing: the
guard of the kernel keeps its work in the exit road too."
  (let* ((tmpdir (make-temp-file "yeah-exit-short" t))
         (session (yeah-session-open "exit-short" tmpdir)))
    (unwind-protect
        (progn
          (yeah-events-write session "turn-start" :turn_id "run-y-turn-1"
                             :prompt "the question")
          (yeah-events-write-with-context session "reasoning"
                                          (list :run_id "run-y-turn-1")
                                          :payload "too short")
          (yeah-exit-writer-close-runs session)
          (should-not (cl-find-if
                       (lambda (r)
                         (equal "assistant-message" (plist-get r :type)))
                       (yeah-session-records session))))
      (ignore-errors (delete-directory tmpdir t)))))

(provide 'test-yeah-exit-writer-delivery)
;;; test-yeah-exit-writer-delivery.el ends here
