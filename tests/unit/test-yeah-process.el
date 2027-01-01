;;; test-yeah-process.el --- ERT tests for yeah-process -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-process)

(defun yeah-process-test--handler (name)
  "Return the handler for the process tool named NAME."
  (plist-get
   (cl-find-if (lambda (spec) (equal name (plist-get spec :name)))
               (yeah-process-tools))
   :handler))

(defun yeah-process-test--wait (predicate)
  "Pump process and timer events until PREDICATE is true or a deadline passes."
  (let ((deadline (+ (float-time) 6)))
    (while (and (not (funcall predicate)) (< (float-time) deadline))
      (accept-process-output nil 0.02))
    (should (funcall predicate))))

(defmacro yeah-process-test--with-registry (&rest body)
  "Run BODY with an isolated job registry and clean up its live processes."
  (declare (indent 0))
  `(let ((yeah-process--jobs (make-hash-table :test 'equal))
         (yeah-process--next-id 0))
     (unwind-protect
         (progn ,@body)
       (maphash
        (lambda (_id job)
          (unless (yeah-process--job-settled job)
            (yeah-process--settle job "cancelled" nil nil t)))
        yeah-process--jobs))))

(ert-deftest yeah-process-tools-specs ()
  "The five process tools have registry-compatible specifications."
  (let ((specs (yeah-process-tools)))
    (should (equal '("bash" "job-status" "job-read" "job-wait" "job-cancel")
                   (mapcar (lambda (spec) (plist-get spec :name)) specs)))
    (dolist (spec specs)
      (should (stringp (plist-get spec :description)))
      (should (listp (plist-get spec :input)))
      (should (functionp (plist-get spec :handler))))
    (let ((bash (car specs)))
      (should (eq t (plist-get bash :async)))
      (should (equal '("command" "timeout" "directory" "idle")
                     (mapcar (lambda (input) (plist-get input :name))
                             (plist-get bash :input)))))
    (let ((wait (cl-find "job-wait" specs
                          :key (lambda (spec) (plist-get spec :name))
                          :test #'equal)))
      (should (eq t (plist-get wait :async)))
      (should (equal "read" (plist-get wait :risk)))
      (should (equal '("id" "timeout")
                     (mapcar (lambda (input) (plist-get input :name))
                             (plist-get wait :input)))))
    (dolist (spec (cdr specs))
      (unless (equal "job-wait" (plist-get spec :name))
        (should-not (plist-get spec :async))))))

(ert-deftest yeah-process-bash-success-combines-output ()
  "A successful command returns combined output and its working directory."
  (yeah-process-test--with-registry
    (let ((directory (file-name-as-directory
                      (make-temp-file "yeah-process-test-" t))))
      (unwind-protect
          (let ((default-directory directory)
                (command "printf 'out\\n'; printf 'err\\n' >&2; pwd")
                (calls 0)
                result)
            (let ((id (funcall (yeah-process-test--handler "bash")
                               (list command 2)
                               (lambda (value)
                                 (setq calls (1+ calls)
                                       result value)))))
              (should (stringp id))
              (yeah-process-test--wait (lambda () result))
              (should (= 1 calls))
              (should (plist-get result :ok))
              (should (string-match-p "out" (plist-get result :content)))
              (should (string-match-p "err" (plist-get result :content)))
              (should (string-match-p (regexp-quote (directory-file-name directory))
                                      (plist-get result :content)))
              (let ((metadata (plist-get result :metadata)))
                (should (equal id (plist-get metadata :id)))
                (should (equal "exited" (plist-get metadata :status)))
                (should (= 0 (plist-get metadata :exit)))
                (should-not (plist-get metadata :timeout))
                (should (equal command (plist-get metadata :command)))
                (should (equal directory (plist-get metadata :directory))))
              (let ((job (gethash id yeah-process--jobs)))
                (should (equal (list "sh" "-c"
                                     (yeah-shell-guard--wrap
                                      (yeah-process--pipefail-command command)))
                               (process-command (yeah-process--job-process job)))))
              (let ((status (yeah-process-job-status id)))
                (should (equal "exited"
                               (plist-get (plist-get status :metadata) :status)))
                (should (= 0 (plist-get (plist-get status :metadata) :exit))))))
        (delete-directory directory t)))))

(ert-deftest yeah-process-bash-nonzero-exit ()
  "A nonzero command preserves its output and exit status."
  (yeah-process-test--with-registry
    (let ((calls 0)
          result)
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("printf 'failure\\n'; exit 7" 2)
                         (lambda (value)
                           (setq calls (1+ calls)
                                 result value)))))
        (yeah-process-test--wait (lambda () result))
        (should (= 1 calls))
        (should (equal "failure\n" (plist-get result :content)))
        (should (= 7 (plist-get (plist-get result :metadata) :exit)))
        (should (equal "exited"
                       (plist-get (plist-get result :metadata) :status)))
        (yeah-process--sentinel (gethash id yeah-process--jobs)
                                (yeah-process--job-process
                                 (gethash id yeah-process--jobs)))
        (should (= 1 calls))))))

(ert-deftest yeah-process-bash-timeout-settles-once ()
  "The timeout deletes the managed process and wins over its sentinel."
  (yeah-process-test--with-registry
    (let ((calls 0)
          result)
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("printf 'before-timeout\\n'; exec sleep 5" 1)
                         (lambda (value)
                           (setq calls (1+ calls)
                                 result value)))))
        (yeah-process-test--wait (lambda () result))
        (should (= 1 calls))
        (should (string-match-p "before-timeout" (plist-get result :content)))
        (let ((metadata (plist-get result :metadata)))
          (should (equal "timeout" (plist-get metadata :status)))
          (should (eq t (plist-get metadata :timeout)))
          (should-not (plist-get metadata :exit)))
        (let ((job (gethash id yeah-process--jobs)))
          (should-not (process-live-p (yeah-process--job-process job)))
          (yeah-process--sentinel job (yeah-process--job-process job)))
        (should (= 1 calls))
        (should (equal "timeout"
                       (plist-get
                        (plist-get (yeah-process-job-status id) :metadata)
                        :status)))))))

(ert-deftest yeah-process-bash-idle-timeout-settles-once ()
  "A process that produces no output within IDLE is cut without waiting for max timeout."
  (yeah-process-test--with-registry
    (let ((calls 0)
          result)
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("printf 'start\\n'; exec sleep 5" 5 nil 1)
                         (lambda (value)
                           (setq calls (1+ calls)
                                 result value)))))
        (yeah-process-test--wait (lambda () result))
        (should (= 1 calls))
        (should (string-match-p "start" (plist-get result :content)))
        (let ((metadata (plist-get result :metadata)))
          (should (equal "idle-timeout" (plist-get metadata :status)))
          (should (eq t (plist-get metadata :timeout)))
          (should (= 1 (plist-get metadata :idle-seconds))))
        (yeah-process--sentinel (gethash id yeah-process--jobs)
                                (yeah-process--job-process
                                 (gethash id yeah-process--jobs)))
        (should (= 1 calls))))))

(ert-deftest yeah-process-job-read-slices-characters ()
  "Job reads honor character offsets, limits, and completion metadata."
  (yeah-process-test--with-registry
    (let (result)
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("printf 'abcdef'" 2)
                         (lambda (value) (setq result value)))))
        (yeah-process-test--wait (lambda () result))
        (let* ((first (yeah-process-job-read id 1 3))
               (first-metadata (plist-get first :metadata)))
          (should (equal "bcd" (plist-get first :content)))
          (should (= 4 (plist-get first-metadata :next-offset)))
          (should-not (plist-get first-metadata :complete)))
        (let* ((second (yeah-process-job-read id 4 3))
               (second-metadata (plist-get second :metadata)))
          (should (equal "ef" (plist-get second :content)))
          (should (= 6 (plist-get second-metadata :next-offset)))
          (should (eq t (plist-get second-metadata :complete)))
          (should (= 6 (plist-get second-metadata :output-length))))
        (let ((past-end (yeah-process-job-read id 20 2)))
          (should (equal "" (plist-get past-end :content)))
          (should (= 6 (plist-get (plist-get past-end :metadata) :next-offset)))
          (should (plist-get (plist-get past-end :metadata) :complete)))))))

(ert-deftest yeah-process-job-cancel-deletes-managed-process ()
  "Cancellation settles a live job once without claiming descendant rollback."
  (yeah-process-test--with-registry
    (let ((calls 0)
          result)
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("printf 'ready\\n'; exec sleep 30" 10)
                         (lambda (value)
                           (setq calls (1+ calls)
                                 result value)))))
        (yeah-process-test--wait
         (lambda ()
           (string-match-p
            "ready" (or (plist-get (yeah-process-job-status id) :content) ""))))
        (let ((live-read (yeah-process-job-read id 0 5)))
          (should (equal "ready" (plist-get live-read :content)))
          (should-not (plist-get (plist-get live-read :metadata) :complete)))
        (let* ((job (gethash id yeah-process--jobs))
               (process (yeah-process--job-process job))
               (cancelled (yeah-process-job-cancel id)))
          (should-not (process-live-p process))
          (should (eq cancelled result))
          (should (= 1 calls))
          (should (equal "cancelled"
                         (plist-get (plist-get cancelled :metadata) :status)))
          (should-not (plist-get (plist-get cancelled :metadata) :rollback))
          (yeah-process--sentinel job process)
          (should (eq cancelled (yeah-process-job-cancel id)))
          (should (= 1 calls)))))))

(ert-deftest yeah-process-job-wait-answers-the-verdict ()
  "A wait standing on a handed-over job is answered by its settlement."
  (yeah-process-test--with-registry
    (let ((yeah-process--call-wait 0)
          (bash-calls 0)
          (wait-calls 0)
          bash-result
          wait-result)
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("sleep 1; printf 'verdict green\\n'; exit 7" 10)
                         (lambda (value)
                           (setq bash-calls (1+ bash-calls)
                                 bash-result value)))))
        (should (stringp id))
        (yeah-process-test--wait (lambda () bash-result))
        (should (= 1 bash-calls))
        (should (string-match-p "still running"
                                (or (plist-get bash-result :note) "")))
        (funcall (yeah-process-test--handler "job-wait")
                 (list id 10)
                 (lambda (value)
                   (setq wait-calls (1+ wait-calls)
                         wait-result value)))
        (yeah-process-test--wait (lambda () wait-result))
        (should (= 1 wait-calls))
        (should (plist-get wait-result :ok))
        (should (string-match-p "verdict green"
                                (or (plist-get wait-result :content) "")))
        (let ((metadata (plist-get wait-result :metadata)))
          (should (equal "exited" (plist-get metadata :status)))
          (should (= 7 (plist-get metadata :exit))))
        (should (string-match-p "exited with the code 7"
                                (or (plist-get wait-result :note) """)))))))

(ert-deftest yeah-process-job-wait-answers-a-settled-job ()
  "A wait on a settled job returns its result without a timer."
  (yeah-process-test--with-registry
    (let ((bash-result nil)
          (wait-calls 0)
          wait-result)
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("printf 'done\\n'" 2)
                         (lambda (value) (setq bash-result value)))))
        (yeah-process-test--wait (lambda () bash-result))
        (funcall (yeah-process-test--handler "job-wait")
                 (list id 5)
                 (lambda (value)
                   (setq wait-calls (1+ wait-calls)
                         wait-result value)))
        (should (= 1 wait-calls))
        (should (plist-get wait-result :ok))
        (should (string-match-p "done"
                                (or (plist-get wait-result :content) "")))
        (should (string-match-p "exited with the code 0"
                                (or (plist-get wait-result :note) """)))))))

(ert-deftest yeah-process-job-wait-expires-with-the-handle ()
  "A wait that ends before the job answers with the handle of the job."
  (yeah-process-test--with-registry
    (let ((yeah-process--call-wait 0)
          (wait-calls 0)
          wait-result)
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("exec sleep 30" 60)
                         (lambda (_value)
                           (ignore)))))
        (yeah-process-test--wait
         (lambda ()
           (and (gethash id yeah-process--jobs)
                t)))
        (funcall (yeah-process-test--handler "job-wait")
                 (list id 1)
                 (lambda (value)
                   (setq wait-calls (1+ wait-calls)
                         wait-result value)))
        (yeah-process-test--wait (lambda () wait-result))
        (should (= 1 wait-calls))
        (should (string-match-p "still running; call job-wait again"
                                (or (plist-get wait-result :note) "")))
        (let ((job (gethash id yeah-process--jobs)))
          (should-not (yeah-process--job-settled job))
          (should-not (yeah-process--job-waiters job)))))))

(ert-deftest yeah-process-the-registry-forgets-old-settled-jobs ()
  "A job that settled stays readable, and the newest ones do: the
registry only grew -- every command left its record and the tail of
its output behind for the life of the Emacs, and the Emacs of a phone
lives for days.  A job that still runs is never forgotten."
  (yeah-process-test--with-registry
    (let ((yeah-process--kept-settled 2))
      (cl-labels
          ((run (text)
             (let ((id (yeah-process-bash
                        (list (format "printf %s" text)) #'ignore)))
               (yeah-process-test--wait
                (lambda ()
                  (yeah-process--job-settled (gethash id yeah-process--jobs))))
               id)))
        (let ((first (run "one"))
              (second (run "two")))
          ;; two settled jobs: both are readable
          (should (gethash first yeah-process--jobs))
          (should (gethash second yeah-process--jobs))
          (let ((third (run "three")))
            ;; the third settled: the oldest left, the two newest stay
            (should-not (gethash first yeah-process--jobs))
            (should (gethash second yeah-process--jobs))
            (should (gethash third yeah-process--jobs))
            ;; a job that left is refused by name when it is read
            (let ((err nil))
              (condition-case e
                  (yeah-process-job-status first)
                (user-error (setq err e)))
              (should (string-match-p "job-1 is gone"
                                      (error-message-string err))))))
        ;; a job that still runs is never forgotten
        (let ((long (yeah-process-bash (list "sleep 5") #'ignore)))
          (dotimes (_ 3) (run "x"))
          (should (gethash long yeah-process--jobs)))))))

(ert-deftest yeah-process-the-note-names-the-tool-that-started-the-job ()
  "The note of the answer names the tool: a job of a child Emacs is not
a job of the shell."
  (yeah-process-test--with-registry
    (let ((result nil))
      (let ((id (yeah-process--run
                 (lambda (r) (setq result r))
                 (list "sh" "-c" "printf child")
                 :tool "eval-child" :command "(prin1 1)"
                 :directory default-directory :timeout 10 :idle nil)))
        (yeah-process-test--wait
         (lambda () (yeah-process--job-settled (gethash id yeah-process--jobs)))))
      (should (string-prefix-p "eval-child job-" (plist-get result :note)))
      (should (equal "eval-child"
                     (plist-get (plist-get result :metadata) :tool)))
      (should (equal "(prin1 1)"
                     (plist-get (plist-get result :metadata) :command)))
      (should (equal "child" (plist-get result :content))))))

(ert-deftest yeah-process-bash-pipefail-failing-left-stage-answers-its-code ()
  "The failing left stage of a pipeline is the exit code of the job.
Before the pipefail road the job answered the `tail' of the pipeline,
so a failed left side read as success."
  (skip-unless (eq (yeah-process--pipefail-supported-p) t))
  (yeah-process-test--with-registry
    (let ((result nil))
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("false | true" 5)
                         (lambda (value) (setq result value)))))
        (yeah-process-test--wait (lambda () result))
        (should (equal "exited"
                       (plist-get (plist-get result :metadata) :status)))
        (should (= 1 (plist-get (plist-get result :metadata) :exit)))))))

(ert-deftest yeah-process-bash-pipefail-failing-right-stage-answers-its-code ()
  "The failing right stage of a pipeline stays the exit code of the job."
  (skip-unless (eq (yeah-process--pipefail-supported-p) t))
  (yeah-process-test--with-registry
    (let ((result nil))
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("true | false" 5)
                         (lambda (value) (setq result value)))))
        (yeah-process-test--wait (lambda () result))
        (should (= 1 (plist-get (plist-get result :metadata) :exit)))))))

(ert-deftest yeah-process-bash-pipefail-tail-hides-the-failing-code-no-more ()
  "The measured pattern cmd | tail; echo EXIT=$? names the failure.
Fourteen recent sessions read «PARENS-EXIT=0» about a command that had
failed: $? was the code of the `tail', not of the command.  Under the
pipefail road the echo prints the code of the stage that failed."
  (skip-unless (eq (yeah-process--pipefail-supported-p) t))
  (yeah-process-test--with-registry
    (let ((result nil))
      (let ((id (funcall (yeah-process-test--handler "bash")
                         (list (concat "sh -c 'exit 3' | tail -1; "
                                       "echo \"PARENS-EXIT=$?\"")
                               5)
                         (lambda (value) (setq result value)))))
        (yeah-process-test--wait (lambda () result))
        ;; the echo still succeeds: the job is green, and the text it
        ;; printed names the failing stage instead of lying
        (should (= 0 (plist-get (plist-get result :metadata) :exit)))
        (should (string-match-p "PARENS-EXIT=3"
                                (plist-get result :content)))))))

(ert-deftest yeah-process-bash-without-pipefail-keeps-today-s-road ()
  "With the support flag nil the command runs exactly as it ran before.
No prefix is added, and a failed left side of a pipeline answers the
code of the last stage -- today's lie, on the road that asked for it."
  (let ((yeah-process-pipefail-supported nil))
    (yeah-process-test--with-registry
      (let ((command "false | true")
            (result nil))
        (let ((id (funcall (yeah-process-test--handler "bash")
                           (list command 5)
                           (lambda (value) (setq result value)))))
          (yeah-process-test--wait (lambda () result))
          (should (= 0 (plist-get (plist-get result :metadata) :exit)))
          (should (equal (list "sh" "-c" (yeah-shell-guard--wrap command))
                         (process-command
                          (yeah-process--job-process
                           (gethash id yeah-process--jobs))))))))))

(ert-deftest yeah-process-bash-plain-command-exit-code-is-unaffected ()
  "A command without a pipeline keeps its own exit code and its output."
  (skip-unless (eq (yeah-process--pipefail-supported-p) t))
  (yeah-process-test--with-registry
    (let ((result nil))
      (let ((id (funcall (yeah-process-test--handler "bash")
                         '("printf 'plain\\n'; exit 7" 5)
                         (lambda (value) (setq result value)))))
        (yeah-process-test--wait (lambda () result))
        (should (equal "plain\n" (plist-get result :content)))
        (should (= 7 (plist-get (plist-get result :metadata) :exit)))))))

(ert-deftest yeah-process-bash-pipefail-support-is-probed-once-and-cached ()
  "The shell is asked about pipefail once; the answer is cached.
A binding of the cache answers from the binding and never probes."
  (let ((probes 0)
        (yeah-process-pipefail-supported 'unknown))
    (cl-letf (((symbol-function 'yeah-process--pipefail-probe)
               (lambda ()
                 (setq probes (1+ probes))
                 (eq 0 (call-process "sh" nil nil nil
                                     "-c" "set -o pipefail; :")))))
      ;; two questions, one probe: the cache holds the answer
      (should (eq (yeah-process--pipefail-supported-p)
                  (yeah-process--pipefail-supported-p)))
      (should (= 1 probes))
      (should (memq yeah-process-pipefail-supported '(t nil)))
      ;; a binding answers from the binding, whatever the cache held
      (let ((yeah-process-pipefail-supported nil))
        (should-not (yeah-process--pipefail-supported-p))))))

(provide 'test-yeah-process)
;;; test-yeah-process.el ends here
