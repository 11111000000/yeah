;;; scenario.el --- the scripted model of the placement check -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The model of the placement check is a FAKE: a transport that asks for one
;; tool and answers with text once the tool has run.  The same file is
;; loaded by the check and by the child processes it starts, so that the
;; three placements do the same work.
;;
;; The file is loaded, not required: it defines the transport and registers
;; the tool it asks for.

;;; Code:

(require 'yeah-tools)

(defun yeah-scenario--probe (path)
  "Return the text the probe saw at PATH."
  (format "probe saw %s" path))

(defun yeah-scenario--path ()
  "Return the path that the probe of the scenario names.
The path is where the work of the run happens, and the boundary of the
workspace of the run refuses a path that is outside it: the scenario lives
inside the workspace of the run, and the check that starts the run says
where that workspace is through the environment."
  (or (getenv "YEAH_SCENARIO_PATH") "/tmp/probe-target"))

(defun yeah-scenario-register ()
  "Register the probe tool, idempotently."
  (unless (yeah-tools-get "probe")
    (yeah-tools-register
     (list :name "probe"
           :description "A tool that records that it ran."
           :input (list (list :name "path" :type 'string))
           :handler #'yeah-scenario--probe)))
  (yeah-tools-get "probe"))

(defun yeah-scenario-transport (prompt callback)
  "Ask for the probe, then end the run with what the probe saw.

PROMPT is what the turn asked; CALLBACK takes the answer in the shape
gptel uses.  A supervised run ends through the call of `finish' and not
through talk (wave 53), so the fake model calls it: the words of a model
are not the end of a run."
  (funcall callback
           (list 'tool-call
                 (list (list :name "probe")
                       (list (yeah-scenario--path))
                       (lambda (value)
                         (funcall callback
                                  (list 'tool-call
                                        (list (list :name "finish")
                                              (list (format "done: %s" value))
                                              (lambda (_answer) nil)))))))))

(yeah-scenario-register)

(provide 'yeah-scenario)
;;; scenario.el ends here
