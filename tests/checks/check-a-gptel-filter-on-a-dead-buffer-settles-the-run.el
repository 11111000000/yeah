;;; check-a-gptel-filter-on-a-dead-buffer-settles-the-run.el --- the guard settles a request whose buffer died -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The audit of 2026-12-11 named the filter and the sentinel of gptel
;; as the suspect this repository cannot fix there; the live report of
;; 2026-12-22 04:41 answered the name: after a prompt the echo area
;; carried «error in process filter: Selecting deleted buffer» while
;; the run went on showing «running».  The guard this wave installs on
;; gptel's stream filter and sentinels keeps the crash out of the
;; filter: a request whose output buffer died is taken out of the
;; registry, its process is stopped, and the run hears one structured
;; error -- the turn ends honestly in its records instead of crashing
;; a process filter.

;; The check stands in for gptel the way the turn checks stand in for
;; the transport: a fake filter and sentinel that behave like the real
;; ones -- the real ones answer «Selecting deleted buffer» on a dead
;; buffer -- and the seams of the registry (`gptel--request-alist',
;; `gptel-fsm-info', `gptel--fsm-transition') faked beside them.  The
;; calls below go through the INSTALLED advice, the way a live request
;; meets it; no network is touched and no gptel binary is needed.

;; Control: the removal of the advice itself
;;   sed -i "s|(advice-add target :around #'yeah-gptel--guard-dead-buffer)|nil|" lib/yeah-gptel.el
;; turns this check red by its own signal: the call below reaches the
;; fake filter bare, and the fake answers «Selecting deleted buffer»
;; -- the signal the report carried.
;; The tool-use guard answers a second control: point the install of
;; its advice at nothing --
;;   sed -i "s|#'yeah-gptel--guard-dead-request-buffer|nil|" lib/yeah-gptel.el
;; -- and case 7 answers the same signal through its own assertions:
;; the fake tool use runs into the dead request buffer and the run
;; hears no structured error.

;;; Code:

(require 'cl-lib)
(require 'yeah-gptel)

(defvar gptel--request-alist nil
  "The registry of gptel, faked in this check: the kernel reads it
through `boundp' and `assq', and the check owns the variable.")

(defun gptel-curl--stream-filter (process _output)
  "The filter of gptel, as this check plays it."
  (if (buffer-live-p (process-buffer process))
      'filter-ran-on-live-buffer
    (signal 'error (list "Selecting deleted buffer"))))

(defun gptel-curl--stream-cleanup (process _status)
  "The sentinel of gptel, as this check plays it."
  (if (buffer-live-p (process-buffer process))
      'sentinel-ran-on-live-buffer
    (signal 'error (list "Selecting deleted buffer"))))

(defun gptel-curl--sentinel (process _status)
  "The non-stream sentinel of gptel, as this check plays it."
  (if (buffer-live-p (process-buffer process))
      'sentinel-ran-on-live-buffer
    (signal 'error (list "Selecting deleted buffer"))))

(let* ((buffer (generate-new-buffer " *yeah-gptel-dead-check*"))
       (process (make-process :name "yeah-gptel-dead-check"
                              :buffer buffer
                              :command '("sh" "-c" "cat")
                              :connection-type 'pipe
                              :noquery t))
       (failures nil)
       (answers nil)
       (transitions 0)
       (fsm (list :fake 'fsm)))
  ;; The seams of gptel, faked: the info of the machine is the machine,
  ;; the transition counts, and the process holds the entry.
  (cl-letf (((symbol-function 'gptel-fsm-info) (lambda (_fsm) fsm))
            ((symbol-function 'gptel--fsm-transition)
             (lambda (&rest _) (cl-incf transitions))))
    (setq gptel--request-alist nil)
    (setq yeah-gptel--dead-buffer-advice-installed nil)
    (yeah-gptel--install-dead-buffer-advice)
    (setf (alist-get process gptel--request-alist)
          (cons fsm (lambda () nil)))
    (plist-put fsm :callback
               (lambda (response info)
                 (push (list response info) answers)))
    ;; The buffer dies under the live process.
    (kill-buffer buffer)
    ;; 1. The installed filter answers no signal.
    (condition-case err
        (gptel-curl--stream-filter process "")
      (error
       (push (format "the guard answered a signal: %S" (cdr err))
             failures)))
    ;; 2. The same road for the sentinel.
    (condition-case err
        (gptel-curl--stream-cleanup process "killed")
      (error
       (push (format "the sentinel guard answered a signal: %S" (cdr err))
             failures)))
    ;; 3. The registry of gptel lost the entry.
    (when (assq process gptel--request-alist)
      (push "the dead request stayed in the registry" failures))
    ;; 4. The run heard one structured error.
    (let ((answer (cl-find-if
                   (lambda (candidate)
                     (and (consp (car candidate))
                          (eq (caar candidate) 'error)))
                   answers)))
      (unless answer
        (push "the run heard no structured error" failures))
      (when (and answer (not (stringp (cdr (car answer)))))
        (push "the structured error carried no message" failures)))
    ;; 5. The machine of the request moved to its abort state.
    (unless (> transitions 0)
      (push "the machine of the request never moved" failures))
    ;; 6. A live buffer still reaches the original: the guard takes
    ;;    nothing from an honest request.
    (let* ((live-buffer (generate-new-buffer " *yeah-gptel-live-check*"))
           (live-process (make-process :name "yeah-gptel-live-check"
                                       :buffer live-buffer
                                       :command '("sh" "-c" "cat")
                                       :connection-type 'pipe
                                       :noquery t)))
      (unwind-protect
          (unless (eq (gptel-curl--stream-filter live-process "")
                      'filter-ran-on-live-buffer)
            (push "the guard stopped an honest request" failures))
        (ignore-errors (delete-process live-process))
        (ignore-errors (kill-buffer live-buffer)))))
    ;; 7. The tool-use handler runs in the buffer the request was issued
    ;;    from; when that one died, the guard settles the run instead.
    (let* ((req-buffer (generate-new-buffer " *yeah-gptel-req-check*"))
           (req-answers nil)
           (ran nil)
           (req-fsm (list :buffer req-buffer
                          :callback (lambda (response _info)
                                      (push response req-answers)))))
      (cl-letf (((symbol-function 'gptel-fsm-info) (lambda (f) f))
                ((symbol-function 'gptel--handle-tool-use)
                 (lambda (f)
                   (with-current-buffer (plist-get f :buffer)
                     (setq ran t)))))
        (setq yeah-gptel--dead-buffer-advice-installed nil)
        (advice-remove 'gptel--handle-tool-use
                       #'yeah-gptel--guard-dead-request-buffer)
        (yeah-gptel--install-dead-buffer-advice)
        (gptel--handle-tool-use req-fsm)
        (unless ran
          (push "the guard stopped a tool use in a live buffer" failures))
        (setq ran nil)
        (kill-buffer req-buffer)
        (condition-case err
            (gptel--handle-tool-use req-fsm)
          (error
           (push (format "the tool-use guard answered a signal: %S" (cdr err))
                 failures)))
        (when ran
          (push "the tool use ran in a dead buffer" failures))
        (unless (cl-find-if (lambda (r) (eq (car-safe r) 'error)) req-answers)
          (push "the run heard no error of the dead request buffer" failures))
        (advice-remove 'gptel--handle-tool-use
                       #'yeah-gptel--guard-dead-request-buffer)))
  (ignore-errors (delete-process process))
  (dolist (failure failures)
    (message "gptel-dead-buffer: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-gptel-filter-on-a-dead-buffer-settles-the-run.el ends here
