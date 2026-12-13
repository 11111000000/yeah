;;; test-yeah-acp-resume.el --- a restarted service resumes the session -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The service that was restarted holds no sessions in memory, and the
;; person still asks about the session they had: the thread of the
;; session of 2026-12-03 evening was marked errored although its run
;; had been completed for seven minutes.  The session is resumed from
;; its journal: the same id answers the next prompt, the cwd comes from
;; the header of the journal, and the run continues.  The test opens a
;; session through the real ACP handler, wipes the memory of the server,
;; prompts again, and expects the run to complete.  No network.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-session)

(defmacro yeah-acp-resume-test--with-server (&rest body)
  "Run BODY with isolated ACP state, model transport and output."
  (declare (indent 0))
  `(let* ((directory (make-temp-file "yeah-acp-resume" t))
          (yeah-data-home directory)
          (yeah-input-directory (expand-file-name "pending/" directory))
          (yeah-acp--transport nil)
          (yeah-acp--answerer nil)
          (yeah-acp--output-function nil))
     (unwind-protect
         (progn
           (yeah-acp--reset-for-test)
           ,@body)
       (yeah-acp--reset-for-test)
       (ignore-errors (delete-directory directory t t)))))

(defun yeah-acp-resume-test--new-session (&optional transport)
  "Create a session in the isolated ACP test server and return its id."
  (when transport
    (setq yeah-acp--transport transport))
  (plist-get
   (yeah-acp-session-new (list :cwd (file-truename yeah-data-home)
                               :mcpServers nil))
   :sessionId))

(defun yeah-acp-resume-test--finish-transport (summary)
  "Return a transport whose run finishes with SUMMARY.
The words of the answer travel beside the finish as the streamed text
of the ask (wave i106 made the delivery guard refuse a finish the run
ends without words)."
  (lambda (_prompt callback)
    (funcall callback
             (list 'tool-call
                   (list (list :name "finish")
                         (list summary)
                         (lambda (_value) nil)))
             (list :yeah-streamed-text
                   "Вот полный ответ человеку, длиннее порога случайных обрывков."))))

(defun yeah-acp-resume-test--prompt (session-id text)
  "Prompt SESSION-ID with TEXT and return the parsed response."
  (let ((raw (yeah-acp-handle-message
              (json-serialize
               (list :jsonrpc "2.0" :id 7 :method "session/prompt"
                     :params (list :sessionId session-id
                                   :prompt (vector (list :type "text" :text text))))))))
    (and raw (json-parse-string raw :object-type 'plist))))

(ert-deftest yeah-acp-a-restarted-service-resumes-the-session ()
  "A prompt for a session the memory lost continues from its journal."
  (yeah-acp-resume-test--with-server
    (let* ((transport
            (yeah-acp-resume-test--finish-transport "first run done"))
           (session-id (progn
                         (setq yeah-acp--transport transport)
                         (yeah-acp-resume-test--new-session)))
           (state (yeah-acp--session-state session-id))
           (journal (plist-get (plist-get state :session) :path))
           (records-before (length (yeah-session-records
                                    (plist-get state :session)))))
      ;; The first run of the session completes and writes the journal:
      ;; a session that never ran leaves no file behind.
      (let ((emitted nil))
        (setq yeah-acp--output-function (lambda (text) (push text emitted)))
        (should-not
         (yeah-acp-handle-message
          (json-serialize
           (list :jsonrpc "2.0" :id 6 :method "session/prompt"
                 :params (list :sessionId session-id
                               :prompt (vector (list :type "text" :text "start")))))))
        (let ((response (car (cl-remove-if-not
                              (lambda (text)
                                (equal 6 (plist-get
                                          (json-parse-string
                                           text :object-type 'plist)
                                          :id)))
                              emitted))))
          (should (equal (plist-get
                          (plist-get
                           (json-parse-string response :object-type 'plist)
                           :result)
                          :stopReason)
                         "end_turn"))))
      (should (file-exists-p journal))
      ;; The service "restarts": the memory of the sessions is gone.
      (clrhash yeah-acp--sessions)
      (should (null (yeah-acp--session-state session-id)))
      ;; The next prompt of the person resumes the session from its
      ;; journal: the same id answers, the run completes.
      (setq yeah-acp--transport
            (yeah-acp-resume-test--finish-transport "resumed and finished"))
      (let ((emitted nil))
        (setq yeah-acp--output-function (lambda (text) (push text emitted)))
        (should-not
         (yeah-acp-handle-message
          (json-serialize
           (list :jsonrpc "2.0" :id 7 :method "session/prompt"
                 :params (list :sessionId session-id
                               :prompt (vector (list :type "text" :text "continue")))))))
        (let* ((response (car (cl-remove-if-not
                               (lambda (text)
                                 (equal 7 (plist-get
                                           (json-parse-string
                                            text :object-type 'plist)
                                           :id)))
                               emitted)))
               (parsed (json-parse-string response :object-type 'plist))
               (stop (plist-get (plist-get parsed :result) :stopReason))
             (resumed (yeah-acp--session-state session-id))
             (session (plist-get resumed :session)))
          (should (equal stop "end_turn"))
          (should resumed)
        (should (equal (plist-get session :cwd)
                       (file-truename yeah-data-home)))
          (should (> (length (yeah-session-records session)) records-before))
          (should (cl-some
                   (lambda (record)
                     (equal (plist-get record :summary) "resumed and finished"))
                   (yeah-session-records session)))
          (should (file-exists-p journal)))))))

(provide 'test-yeah-acp-resume)
;;; test-yeah-acp-resume.el ends here
