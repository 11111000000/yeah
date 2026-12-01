;;; check-the-wire-pump-waits-with-a-sleep.el --- waiting is not working -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The pump of the wire waits for a predicate with a timeout, and the wait
;; must sleep between the turns of its loop.  A wait that polls the event
;; loop without a sleep burns a whole core while the model of the run
;; thinks: the spin of PLAN 17.1 was read out of this loop, and the server
;; that served the live run of 2026-12-01 carried it into the measurement.
;;
;; The check pumps for three seconds with a predicate that never holds and
;; measures its own CPU out of the stat file of its own process, the way
;; the spin itself was measured.  A pump that sleeps costs a fraction of a
;; second; a pump that spins costs the whole three.
;;
;; Exit codes: 0 -- the pump waits with a sleep; 1 -- it spins.

;;; Code:

(require 'yeah-proc)
(require 'yeah-wire)

(defvar yeah-check--bound 0.15
  "Seconds of CPU the pump of the check may cost over its three seconds:
the bound is five per cent of a core.  The pump that sleeps costs about
a hundredth of a second on this host; the pump that spins costs the
whole window, and the control of the claim proves it with a loop that
burns three seconds of CPU no matter how the host is loaded.")

(defvar yeah-check--clock
  (let ((answer (and (executable-find "getconf")
                     (with-temp-buffer
                       (condition-case nil
                           (progn (call-process "getconf" nil t nil "CLK_TCK")
                                  (string-trim (buffer-string)))
                         (error nil))))))
    (if (and answer (string-match-p "^[0-9]+$" answer))
        (string-to-number answer)
      100))
  "The clock ticks of the kernel in one second.")

(let* ((pid (emacs-pid))
       (before (yeah-proc-ticks pid)))
  (if (null before)
      (progn
        (message "pump: the check cannot read the ticks of its own process")
        (kill-emacs 1))
    (yeah-wire-pump-until (lambda () nil) 3)
    (let* ((after (yeah-proc-ticks pid))
           (cost (and after (/ (- after before) (float yeah-check--clock)))))
      (cond
       ((null cost)
        (message "pump: the check cannot read the ticks of its own process after the pump")
        (kill-emacs 1))
       ((> cost yeah-check--bound)
        (message "pump: the pump spun: it cost %.3f seconds of CPU over three seconds, the bound is %.3f"
                 cost yeah-check--bound)
        (kill-emacs 1))
       (t
        (message "pump: the pump waited with a sleep: %.3f seconds of CPU over three seconds"
                 cost)
        (kill-emacs 0))))))

;;; check-the-wire-pump-waits-with-a-sleep.el ends here
