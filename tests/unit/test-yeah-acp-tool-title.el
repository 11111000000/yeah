;;; test-yeah-acp-tool-title.el --- the caption names the work -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The session of 2026-12-08 (session-2-1c88d) showed a client that
;; renders the title of a tool call and nothing else: the person saw
;; «bash» for every call of the shell and could not tell a run of the
;; gate from a run of sed.  The title of a call carries the command,
;; the path or the pattern; these tests hold that caption to its word.

;;; Code:

(require 'ert)
(require 'yeah-acp)

(ert-deftest yeah-acp-tool-title-bash-positional ()
  (should (equal (yeah-acp--tool-title "bash" ["./scripts/dev gate-fast; echo GATE-EXIT=$?" 900 "/tmp"])
                 "bash: ./scripts/dev gate-fast; echo GATE-EXIT=$?")))

(ert-deftest yeah-acp-tool-title-bash-named ()
  (should (equal (yeah-acp--tool-title "bash" '(:command "echo hi" :timeout 30))
                 "bash: echo hi")))

(ert-deftest yeah-acp-tool-title-read-with-window ()
  (should (equal (yeah-acp--tool-title "read" '(:path "/repo/lib/yeah.el" :offset 60 :limit 70))
                 "read: /repo/lib/yeah.el (from 60, 70 lines)")))

(ert-deftest yeah-acp-tool-title-read-plain ()
  (should (equal (yeah-acp--tool-title "read" '(:path "/repo/lib/yeah.el"))
                 "read: /repo/lib/yeah.el")))

(ert-deftest yeah-acp-tool-title-grep-with-directory ()
  (should (equal (yeah-acp--tool-title "grep" '(:pattern "^## " :directory "/repo/docs" :limit 30))
                 "grep: ^##  in /repo/docs")))

(ert-deftest yeah-acp-tool-title-collapses-lines-and-truncates ()
  (let ((long (concat "sed -n '207,213p' lib/yeah-journal.el && "
                      (make-string 100 ?x))))
    (should (equal (yeah-acp--tool-title "bash" (vector long))
                   (concat (substring
                            (concat "bash: "
                                    (replace-regexp-in-string "[\n\t\r]+" " " long))
                            0 79)
                           "…")))))

(ert-deftest yeah-acp-tool-title-falls-back-to-the-name ()
  (should (equal (yeah-acp--tool-title "introspect" nil) "introspect"))
  (should (equal (yeah-acp--tool-title "bash" nil) "bash")))

(ert-deftest yeah-acp-tool-call-wire-carries-the-title ()
  (let ((update (yeah-acp--tool-call "call-1" "bash" "execute" 'started
                                     ["echo hi"])))
    (should (equal (plist-get update :sessionUpdate) "tool_call"))
    (should (equal (plist-get update :title) "bash: echo hi"))))

(ert-deftest yeah-acp-retry-update-reaches-the-wire ()
  ;; The run of 2026-12-08 10:37:52 retried after 240 seconds of
  ;; silence and the client saw nothing: the retry is a message now.
  (let ((update (yeah-acp--update-for "retry"
                                      (list :payload "the provider did not answer within 240 seconds")
                                      42)))
    (should (equal (plist-get update :sessionUpdate) "agent_message_chunk"))
    (let ((content (plist-get update :content)))
      (should (string-match-p "240 seconds"
                              (plist-get content :text)))
      (should (string-match-p "tries again"
                              (plist-get content :text))))))

(ert-deftest yeah-acp-retry-update-without-payload-still-speaks ()
  (let ((update (yeah-acp--update-for "retry" (list) 43)))
    (should (string-match-p "the provider was silent"
                            (plist-get (plist-get update :content) :text)))))

(provide 'test-yeah-acp-tool-title)
;;; test-yeah-acp-tool-title.el ends here
