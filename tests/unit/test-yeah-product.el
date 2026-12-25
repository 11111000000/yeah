;;; test-yeah-product.el --- interactive product layer tests -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-product)

(defmacro yeah-product-test--with-project (&rest body)
  "Run BODY in an isolated project and data home."
  (declare (indent 0))
  `(let* ((project (make-temp-file "yeah-product-project" t))
          (yeah-data-home (make-temp-file "yeah-product-data" t))
          (yeah-product-refresh-interval 60)
          (buffer nil))
     (unwind-protect
         (progn ,@body)
       (when (buffer-live-p buffer)
         (kill-buffer buffer))
       (ignore-errors (delete-directory project t))
       (ignore-errors (delete-directory yeah-data-home t)))))

(ert-deftest yeah-product-session-root-is-project-scoped-and-private ()
  (yeah-product-test--with-project
    (let* ((first (yeah-product-session-root project))
           (second (yeah-product-session-root project)))
      (should (equal first second))
      (should (string-prefix-p (file-name-as-directory yeah-data-home) first))
      (should (= #o700 (logand #o777 (file-modes first)))))))

(ert-deftest yeah-product-latest-session-id-finds-the-newest-journal ()
  (yeah-product-test--with-project
    (let* ((sessions (expand-file-name "sessions"
                                       (yeah-product-session-root project))))
      (make-directory sessions t)
      (let ((older (expand-file-name "older.jsonl" sessions))
            (newer (expand-file-name "newer.jsonl" sessions)))
        (write-region "" nil older)
        (write-region "" nil newer)
        (set-file-times older 1796460000)
        (set-file-times newer 1796466506)
        (should (equal "newer" (yeah-product-latest-session-id project)))))))

(ert-deftest yeah-product-latest-session-id-breaks-a-time-tie-by-name ()
  (yeah-product-test--with-project
    (let* ((sessions (expand-file-name "sessions"
                                       (yeah-product-session-root project))))
      (make-directory sessions t)
      (let ((first (expand-file-name "a.jsonl" sessions))
            (second (expand-file-name "b.jsonl" sessions)))
        (write-region "" nil first)
        (write-region "" nil second)
        (set-file-times first 1796466506)
        (set-file-times second 1796466506)
        (should (equal "a" (yeah-product-latest-session-id project)))))))

(ert-deftest yeah-product-renders-ask-answer-from-events ()
  (yeah-product-test--with-project
    (setq buffer
          (yeah-product-open project
                             (lambda (_prompt callback)
                               (funcall callback "done"))
                             #'yeah-approval-policy-decision))
    (with-current-buffer buffer
      (yeah-product-ask "hello"))
    (yeah-product-render buffer)
    (let ((text (with-current-buffer buffer (buffer-string))))
      ;; a heading may carry the clock its record wrote
      (should (string-match-p "\\* User[^\n]*\nhello" text))
      (should (string-match-p "\\* Yeah[^\n]*\ndone" text))
      (should buffer-read-only))))

(ert-deftest yeah-product-open-focuses-the-live-journal-of-the-session ()
  "A session has one window: opening the session a second time --
the pick in the sidebar -- focuses the journal that already reads it.
Every tap used to grow a twin buffer with its own heartbeat, and the
phone walk of 2026-12-23 watched the pile grow `main-thread-stall'
records in the sessions it held."
  (yeah-product-test--with-project
    (let* ((transport (lambda (_prompt callback)
                        (funcall callback "done")))
           (answerer #'yeah-approval-policy-decision)
           (first (yeah-product-open project transport answerer))
           (id (with-current-buffer first
                 (plist-get (yeah-control-session yeah-product--control)
                            :id)))
           (second (yeah-product-open project transport answerer
                                      nil nil nil nil id t)))
      (setq buffer second)
      (should (eq first second))
      (should (= 1 (length (cl-remove-if-not
                            (lambda (candidate)
                              (with-current-buffer candidate
                                (derived-mode-p 'yeah-mode)))
                            (buffer-list))))))))

(ert-deftest yeah-product-doctor-does-not-print-secrets ()
  (let ((buffer (yeah-doctor)))
    (unwind-protect
        (let ((text (with-current-buffer buffer (buffer-string))))
          (should (string-match-p "Emacs:" text))
          (should (string-match-p "gptel" text))
          (should (string-match-p "No API keys" text))
          (should-not (string-match-p "Bearer" text)))
      (kill-buffer buffer))))

(ert-deftest yeah-product-async-answer-remembers-a-session-scope ()
  "The answer of the person is remembered on the interactive road.
The attached path has no run context to remember for it, so the
answerer scopes the answer itself: the session answer writes the rules
of the process, and the next question of the same kind is answered by
the standing rules instead of asking the person again.  The phone walk
of 2026-12-24 chose `always' and the answer behaved as `once'."
  (let ((answers nil))
    (unwind-protect
        (progn
          (yeah-perm-rules-reset-for-test)
          (yeah-product--person-answerer-async
           (list :action "edit" :resource "/tmp/granted"
                 :args '(:path "/tmp/granted"))
           (lambda (decision) (push decision answers)))
          ;; the question waits in the view; the person answers for the
          ;; session
          (should (= 1 (yeah-approval-ui-count)))
          (with-current-buffer "*Yeah Approval*"
            (yeah-approval--decide :session))
          (should (= 1 (length answers)))
          (should (eq :session (plist-get (car answers) :scope)))
          ;; the rule of the session lives in the rules of the process
          (should (equal '(:action "edit" :resource "/tmp/granted"
                                    :effect allow :scope :session)
                         (car (yeah-perm-rules-list))))
          ;; the next question of the same kind never opens a view
          (let ((asked nil))
            (yeah-product--person-answerer-async
             (list :action "edit" :resource "/tmp/granted"
                   :args '(:path "/tmp/granted"))
             (lambda (decision) (push decision answers)))
            (should-not asked)
            (should (= 2 (length answers)))
            (should (eq :allow (plist-get (car answers) :effect)))
            (should (string-match-p
                     "standing rules"
                     (or (plist-get (car answers) :reason) "")))
            (should (= 0 (yeah-approval-ui-count)))))
      (setq yeah-approval-ui--current nil)
      (when (get-buffer "*Yeah Approval*")
        (kill-buffer "*Yeah Approval*"))
      (yeah-perm-rules-reset-for-test))))

(ert-deftest yeah-product-remember-answer-writes-the-rule-of-a-file-carrier ()
  "The answer `global' of the person is a rule in the file of the user.
The decision keeps the scope the person chose, and the grant stands in
the carrier of that scope."
  (let ((home (make-temp-file "yeah-product-home" t))
        (yeah-perm-config-home nil))
    (unwind-protect
        (let ((yeah-perm-config-home home))
          (yeah-perm-rules-reset-for-test)
          (let ((decision (yeah-product--remember-answer
                           (list :action "eval" :resource "elisp")
                           (list :effect :allow :reply :global))))
            (should (eq :global (plist-get decision :scope)))
            (should (equal '((:action "eval" :resource "elisp" :effect allow
                              :scope :global))
                            (mapcar (lambda (grant) (plist-get grant :rule))
                                    (seq-filter
                                     (lambda (grant)
                                       (equal "global" (plist-get grant :origin)))
                                     (yeah-perm-grants)))))))
      (yeah-perm-rules-reset-for-test)
      (ignore-errors (delete-directory home t)))))

(ert-deftest yeah-product-remember-answer-a-rule-that-cannot-be-written-runs-once ()
  "A rule that cannot be written does not pretend to stand.
The file of the user is broken: the call still runs, and the decision
is the answer of this call alone, with a reason that names the answer
the person gave and the loss.  The first version returned the scoped
answer, and the journal claimed a grant that did not exist."
  (let ((home (make-temp-file "yeah-product-home" t))
        (yeah-perm-config-home nil))
    (unwind-protect
        (let* ((yeah-perm-config-home home)
               (file (expand-file-name "yeah/rules.json" home)))
          (yeah-perm-rules-reset-for-test)
          (make-directory (file-name-directory file) t)
          (with-temp-file file
            (insert "{broken"))
          (let* ((decision (yeah-product--remember-answer
                            (list :action "eval" :resource "elisp")
                            (list :effect :allow :reply :global)))
                 (reason (or (plist-get decision :reason) "")))
            (should (eq :allow (plist-get decision :effect)))
            (should (eq :once (plist-get decision :reply)))
            (should (eq :once (plist-get decision :scope)))
            (should (string-match-p "not remembered" reason))
            (should (string-match-p "global" reason))
            ;; and no rule stands anywhere
            (should (null (yeah-perm-rules-list)))))
      (yeah-perm-rules-reset-for-test)
      (ignore-errors (delete-directory home t)))))

(ert-deftest yeah-product-refresh-skips-a-session-that-stood-still ()
  (with-temp-buffer
    (let ((session (list :path "/tmp/yeah-test-session.jsonl"
                         :records (list 'a 'b))))
      (setq yeah-product--projection (cons session 2))
      (should-not (yeah-product--session-moved-p session))
      ;; one record more: the session moved
      (setq session (list :path "/tmp/yeah-test-session.jsonl"
                          :records (list 'a 'b 'c)))
      (should (yeah-product--session-moved-p session))
      ;; another session object: it moved, whatever the count says
      (setq yeah-product--projection (cons (copy-sequence session) 3))
      (should (yeah-product--session-moved-p session)))))

(ert-deftest yeah-product-beat-names-the-gap-as-a-stall ()
  (with-temp-buffer
    (let* ((clock 1000.0)
           (written nil)
           (session (list :path "/tmp/yeah-test-session.jsonl"
                          :records (list 'a))))
      (setq yeah-product--control (yeah-control--make :session session)
            yeah-product--last-beat nil)
      (cl-letf (((symbol-function 'float-time) (lambda () clock))
                ((symbol-function 'yeah-events-write)
                 (lambda (session type &rest fields)
                   (push (cons type fields) written)
                   1)))
        ;; The first beat only sets the baseline: no stall is named.
        (yeah-product--note-beat)
        (should (null written))
        ;; A normal gap between two beats writes nothing.
        (setq clock 1000.1)
        (yeah-product--note-beat)
        (should (null written))
        ;; A gap past the threshold names the stall with its duration.
        (setq clock 1003.0)
        (let ((yeah-product-stall-threshold 2.0))
          (yeah-product--note-beat))
        (should (equal 1 (length written)))
        (let ((stall (car written)))
          (should (equal "main-thread-stall" (car stall)))
          (should (equal 2900 (plist-get (cdr stall) :duration_ms))))))))

(ert-deftest yeah-product-beat-names-no-stall-across-a-hidden-frame ()
  (with-temp-buffer
    (let* ((clock 1000.0)
           (written nil)
           (session (list :path "/tmp/yeah-test-session.jsonl"
                          :records (list 'a))))
      (setq yeah-product--control (yeah-control--make :session session)
            yeah-product--last-beat nil
            yeah-product--suspended nil)
      (cl-letf (((symbol-function 'float-time) (lambda () clock))
                ((symbol-function 'frame-visible-p)
                 (lambda (_frame) (if (>= clock 1001.0) 'icon t)))
                ((symbol-function 'yeah-events-write)
                 (lambda (session type &rest fields)
                   (push (cons type fields) written)
                   1)))
        ;; The first visible beat only sets the baseline.
        (yeah-product--note-beat)
        (should (null written))
        ;; The frame went away: the beats say nothing and forget the
        ;; baseline -- the silence of the background is no evidence.
        (setq clock 1003.0)
        (yeah-product--note-beat)
        (should (null written))
        (should (null yeah-product--last-beat))
        (should yeah-product--suspended)
        ;; The return: the suspension clears, the baseline restarts,
        ;; and the background silence writes no record.
        (setq clock 4000.0)
        (cl-letf (((symbol-function 'frame-visible-p)
                   (lambda (_frame) t)))
          (yeah-product--note-beat)
          (should (null written))
          (should-not yeah-product--suspended)
          ;; A real block of the visible frame after the return is
          ;; named again, from the new baseline only.
          (setq clock 4002.5)
          (let ((yeah-product-stall-threshold 2.0))
            (yeah-product--note-beat))
          (should (equal 1 (length written)))
          (should (equal 2500 (plist-get (cdr (car written))
                                         :duration_ms))))))))

(ert-deftest yeah-product-compose-on-open-honors-the-always-switch ()
  (let ((resumed (list :id "s1"))
        (fresh (list :id "s2"))
        (yeah-product-compose-on-open t)
        (yeah-product-compose-on-open-always nil))
    (cl-letf (((symbol-function 'yeah-product--fresh-session-p)
               (lambda (session) (eq session fresh))))
      ;; The default: an interactive fresh session composes, a resumed
      ;; one reads, and a batch open stays quiet.
      (let ((noninteractive nil))
        (should (yeah-product--compose-on-open-p fresh))
        (should-not (yeah-product--compose-on-open-p resumed)))
      (should-not (yeah-product--compose-on-open-p fresh))
      ;; The phone's switch: every open ends with an input field.
      (setq yeah-product-compose-on-open-always t)
      (should (yeah-product--compose-on-open-p resumed))
      (should (yeah-product--compose-on-open-p fresh))
      ;; The explicit force of a sidebar pick wins anyway.
      (setq yeah-product-compose-on-open-always nil)
      (should (yeah-product--compose-on-open-p resumed 'force)))))

(ert-deftest yeah-mode-keymap-exposes-control-commands ()
  (should (eq (lookup-key yeah-mode-map (kbd "a")) #'yeah-product-ask))
  (should (eq (lookup-key yeah-mode-map (kbd "s")) #'yeah-product-steer))
  (should (eq (lookup-key yeah-mode-map (kbd "c")) #'yeah-product-cancel))
  (should (eq (lookup-key yeah-mode-map (kbd "r")) #'yeah-product-recover-next))
  (should (eq (lookup-key yeah-mode-map (kbd "g")) #'yeah-product-refresh)))

(provide 'test-yeah-product)
;;; test-yeah-product.el ends here
