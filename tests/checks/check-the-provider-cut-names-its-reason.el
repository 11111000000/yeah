;;; check-the-provider-cut-names-its-reason.el --- the provider's word outranks the usage guess -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i354, the remainder of L9: the provider's own finish_reason
;; names whether a response was cut, and the refusal of wave i335
;; prefers that word over the usage inference.
;;
;; The scripted road hands the kernel a probe call beside the usage of
;; a response over the bound (20 000 output tokens of the 16 384
;; bound) in three dresses: with the provider's word "stop" (a whole
;; response -- the probe executes), with the word "length" (a cut --
;; the probe is refused and the refusal names the word), and with no
;; word at all (the i335 usage inference answers -- the probe is
;; refused).  The bound is the knob `yeah-gptel-max-response-tokens'
;; of the transport, and the tool of the fake road is registered here:
;; a check that runs without its knob or without its tool tests
;; nothing (the drift the i354 rerun found in the i335 road).
;;
;; Inverted controls (run by hand, never in CI; both must answer
;; exit 1, each by the check's own assertion):
;;
;;   sed -i 's/(equal reason "length")/(not (equal reason "length"))/' lib/yeah-turn.el
;;
;;   -- the preference is inverted, the "stop" dress is refused, the
;;      first pass fails.
;;
;;   sed -i 's/(if (stringp reason)/(if nil/' lib/yeah-turn.el
;;
;;   -- the decision reads no word, the "length" dress loses its named
;;      reason and the second pass fails.
;;
;; Exit codes: 0 -- the word spares the whole response, names the cut,
;; and the fallback stands; 1 -- any of the three does not hold.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-gptel)
(require 'yeah-session)
(require 'yeah-tools)
(require 'yeah-turn)

(defun yeah-check--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-check--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(defun yeah-check--probe-tool ()
  "Register the tool the fake road calls, on a registry of its own."
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the output of the probe"))))

(defun yeah-check--cut-refusal (session)
  "Return the refusal of the probe SESSION recorded, or nil."
  (cl-find-if
   (lambda (record)
     (and (equal "probe" (plist-get record :tool))
          (eq :false (plist-get record :ok))
          (string-match-p "the response was cut by the output bound"
                          (or (plist-get record :payload) ""))))
   (yeah-check--records session "tool-end")))

(defun yeah-check--probe-executed (session)
  "Return non-nil when the probe call of SESSION executed."
  (cl-find-if
   (lambda (record)
     (and (equal "probe" (plist-get record :tool))
          (eq (plist-get record :ok) t)))
   (yeah-check--records session "tool-end")))

(defun yeah-check--answer-delivered (session)
  "Return non-nil when SESSION delivered the person's answer."
  (cl-find-if
   (lambda (record)
     (string-match-p "полный ответ человеку"
                     (or (plist-get record :payload) "")))
   (yeah-check--records session "assistant-message")))

(let* ((failures nil)
       (root (make-temp-file "yeah-cut-reason-" t))
       (yeah-perm--rules (list (yeah-perm-rule-make "*" "*" 'allow)))
       (asks 0)
       (word nil)
       (answer "Вот полный ответ человеку, длиннее тридцати двух знаков.")
       ;; The scripted road: ask 1 carries the probe beside the usage of
       ;; a response over the bound, dressed with the provider's word
       ;; WORD (nil = the transport saw no finish reason); the probe's
       ;; continuation delivers the answer, and a re-ask after a
       ;; refusal delivers it the same way.
       (transport
        (lambda (_prompt callback)
          (setq asks (1+ asks))
          (if (= asks 1)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list)
                                   (lambda (_value)
                                     (funcall callback answer))))
                       (append (list :yeah-usage
                                     (list :input 500 :output 20000
                                           :cache 0 :cached 0))
                               (when word
                                 (list :yeah-stop-reason word))))
            (funcall callback answer)))))
  (unwind-protect
      (progn
        (yeah-check--probe-tool)
        ;; Pass 1: the word "stop" names a whole response -- the probe
        ;; executes, whatever the usage numbers carried.  This is the
        ;; assertion the inverted control bites: a decision that
        ;; refuses every response over the bound fails here.
        (setq asks 0 word "stop")
        (let* ((session (yeah-session-open "cut-reason-whole" root))
               (run (yeah-turn-run
                     session "answer the person" transport nil 60000 3)))
          (yeah-check--wait run)
          (unless (yeah-check--probe-executed session)
            (push "the probe was refused though the provider named the response whole"
                  failures))
          (when (yeah-check--cut-refusal session)
            (push "the whole response's call was refused with the cut text" failures))
          (unless (eq (yeah-turn-state run) 'completed)
            (push (format "the whole-response run ended %S, expected completed"
                          (yeah-turn-state run))
                  failures))
          (unless (yeah-check--answer-delivered session)
            (push "the person never read the answer of the whole-response run"
                  failures)))
        ;; Pass 2: the word "length" names the cut -- the probe is
        ;; refused, and the refusal names the provider's word.
        (setq asks 0 word "length")
        (let* ((session (yeah-session-open "cut-reason-length" root))
               (run (yeah-turn-run
                     session "answer the person" transport nil 60000 3)))
          (yeah-check--wait run)
          (let ((refusal (yeah-check--cut-refusal session)))
            (unless refusal
              (push "the cut response's call was not refused with the bound named"
                    failures))
            (when (and refusal
                       (not (string-match-p "finish_reason"
                                            (or (plist-get refusal :payload) ""))))
              (push "the refusal does not name the provider's word" failures)))
          (unless (cl-find-if
                   (lambda (record)
                     (and (equal "nudge" (plist-get record :type))
                          (string-match-p "16384"
                                          (or (plist-get record :payload) ""))))
                   (yeah-check--records session "nudge"))
            (push "the demand does not name the bound" failures))
          (unless (eq (yeah-turn-state run) 'completed)
            (push (format "the cut run ended %S, expected completed"
                          (yeah-turn-state run))
                  failures)))
        ;; Pass 3: no word at all -- the usage inference of wave i335
        ;; answers, the fallback the preference was built around.
        (setq asks 0 word nil)
        (let* ((session (yeah-session-open "cut-reason-fallback" root))
               (run (yeah-turn-run
                     session "answer the person" transport nil 60000 3)))
          (yeah-check--wait run)
          (unless (yeah-check--cut-refusal session)
            (push "the usage inference did not refuse the response over the bound"
                  failures))
          (unless (eq (yeah-turn-state run) 'completed)
            (push (format "the fallback run ended %S, expected completed"
                          (yeah-turn-state run))
                  failures)))
        (dolist (failure (nreverse failures))
          (message "FINDING %s" failure))
        (kill-emacs (if failures 1 0)))
    (ignore-errors (delete-directory root t))))

;;; check-the-provider-cut-names-its-reason.el ends here
