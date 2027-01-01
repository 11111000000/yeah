;;; test-yeah-files.el --- ERT tests for yeah-files -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-files)
(require 'yeah-tools)

(defmacro yeah-files-test--with-directory (variable &rest body)
  "Create a temporary directory as VARIABLE and run BODY."
  (declare (indent 1))
  `(let ((,variable (make-temp-file "yeah-files-test-" t)))
     (unwind-protect
         (progn ,@body)
       (delete-directory ,variable t))))

(defun yeah-files-test--write (root relative content)
  "Write UTF-8 CONTENT below ROOT at RELATIVE and return its path."
  (let ((path (expand-file-name relative root)))
    (make-directory (file-name-directory path) t)
    (let ((coding-system-for-write 'utf-8-unix))
      (with-temp-file path
        (insert content)))
    path))

(defun yeah-files-test--call (name &rest args)
  "Call the handler for tool NAME with ARGS."
  (let ((spec (cl-find name (yeah-files-tools)
                       :key (lambda (candidate) (plist-get candidate :name))
                       :test #'string=)))
    (should spec)
    (apply (plist-get spec :handler) args)))

(defun yeah-files-test--error-p (result)
  "Return non-nil when RESULT is a structured tool error."
  (and (not (plist-get result :ok))
       (stringp (plist-get result :error))))

(ert-deftest yeah-files-tools-register-with-registry ()
  "All file tool specifications are accepted by the existing registry."
  (yeah-tools-reset-for-test)
  (unwind-protect
      (progn
        (dolist (name '("read" "glob" "grep"))
          (yeah-tools-unregister name))
        (dolist (spec (yeah-files-tools))
          (should (eq spec (yeah-tools-register spec)))
          (should (eq spec (yeah-tools-get (plist-get spec :name))))))
    (yeah-tools-reset-for-test)))

(ert-deftest yeah-files-read-honors-offset-limit-and-metadata ()
  "Read returns the requested complete lines and accurate metadata."
  (yeah-files-test--with-directory root
    (let* ((path (yeah-files-test--write
                  root "lines.txt" "zero\none\ntwo\nthree\n"))
           (result (yeah-files-test--call "read" path 2 2))
           (metadata (plist-get result :metadata)))
      (should (plist-get result :ok))
      (should (equal (plist-get result :content) "one\ntwo\n"))
      (should (equal (plist-get metadata :path) (file-truename path)))
      (should (= (plist-get metadata :offset) 2))
      (should (= (plist-get metadata :limit) 2))
      (should (= (plist-get metadata :total-lines) 4))
      (should (plist-get metadata :truncated))
      (should (plist-get result :truncated))
      (let* ((last (yeah-files-test--call "read" path 4 10))
             (last-metadata (plist-get last :metadata)))
        (should (equal (plist-get last :content) "three\n"))
        (should-not (plist-get last-metadata :truncated))))))

(ert-deftest yeah-files-read-names-the-offset-that-continues ()
  "A truncated read names the offset that continues the file."
  (yeah-files-test--with-directory root
    (let* ((content (concat (make-string 1 ?\n)
                            (mapconcat #'identity
                                       (make-list 40 "line") "\n")))
           (path (yeah-files-test--write root "many.txt" content))
           (result (yeah-files-test--call "read" path 1 10))
           (metadata (plist-get result :metadata)))
      (should (plist-get metadata :truncated))
      ;; offset 1 + limit 10: the next read starts at 11 of 41 lines.
      (should (string-match-p
               "Continue with offset 11 of 41 total lines\\."
               (yeah-result-model-text result)))
      ;; A read that reached the end of the file names no continuation.
      (let* ((last (yeah-files-test--call "read" path 30 100))
             (last-text (yeah-result-model-text last)))
        (should-not (string-match-p "Continue with offset" last-text))))))

(ert-deftest yeah-files-read-hands-out-a-version-token ()
  "A read gives the model a version token of the file, and the token of a
changed file is another one."
  (yeah-files-test--with-directory root
    (let* ((path (yeah-files-test--write root "versioned.txt" "alpha\n"))
           (first (plist-get (plist-get (yeah-files-test--call "read" path)
                                        :metadata)
                             :version))
           (again (plist-get (plist-get (yeah-files-test--call "read" path)
                                         :metadata)
                              :version)))
      (should (stringp first))
      (should (> (length first) 0))
      (should (equal first again))
      (with-temp-file path (insert "beta\n"))
      (let ((changed (plist-get (plist-get (yeah-files-test--call "read" path)
                                            :metadata)
                                  :version)))
        (should-not (equal first changed))))))

(ert-deftest yeah-files-read-shows-the-version-to-the-model ()
  "The version token of a read reaches the model in the text of the result."
  (yeah-files-test--with-directory root
    (let* ((path (yeah-files-test--write root "shown.txt" "alpha\n"))
           (result (yeah-files-test--call "read" path))
           (version (plist-get (plist-get result :metadata) :version)))
      (should (string-match-p (format "\\[version: %s\\]" version)
                              (yeah-result-model-text result))))))

(ert-deftest yeah-files-read-preserves-utf8-and-newlines ()
  "Read retains UTF-8 text, CRLF newlines, and an unterminated last line."
  (yeah-files-test--with-directory root
    (let* ((path (yeah-files-test--write
                  root "utf8.txt" "α\r\nβ\r\n終"))
           (result (yeah-files-test--call "read" path 2 2))
           (metadata (plist-get result :metadata)))
      (should (plist-get result :ok))
      (should (equal (plist-get result :content) "β\r\n終"))
      (should (= (plist-get metadata :total-lines) 3))
      (should-not (plist-get metadata :truncated)))))

(ert-deftest yeah-files-read-rejects-invalid-ranges-and-files ()
  "Read failures are structured errors rather than false successes."
  (yeah-files-test--with-directory root
    (let ((path (yeah-files-test--write root "two.txt" "one\ntwo\n")))
      (should (yeah-files-test--error-p
               (yeah-files-test--call "read" path 0 1)))
      (should (yeah-files-test--error-p
               (yeah-files-test--call "read" path 1 0)))
      (should (yeah-files-test--error-p
               (yeah-files-test--call "read" path 3 1)))
      (should (yeah-files-test--error-p
               (yeah-files-test--call
                "read" (expand-file-name "missing.txt" root))))
      (should (yeah-files-test--error-p
               (yeah-files-test--call "read" root))))))

(ert-deftest yeah-files-read-names-the-fetch-tool-for-a-url ()
  "A URL is not a file: the refusal names the tool that owns the road.
The live run of 2026-12-08 read \"https://...\" and the canonical path
turned the URL into a lie about a file that does not exist."
  (yeah-files-test--with-directory root
    (dolist (url '("https://example.com/page"
                   "http://example.com/"))
      (let ((result (yeah-files-test--call "read" url)))
        (should (yeah-files-test--error-p result))
        (should (string-match-p "fetch" (plist-get result :error)))))))

(ert-deftest yeah-files-glob-matches-relative-paths-and-skips-directories ()
  "Glob matches relative paths and prunes dependency and VCS directories."
  (yeah-files-test--with-directory root
    (yeah-files-test--write root "src/main.el" "main")
    (yeah-files-test--write root "src/lib/util.el" "util")
    (yeah-files-test--write root "README.md" "readme")
    (yeah-files-test--write root "node_modules/pkg/ignored.el" "ignored")
    (yeah-files-test--write root ".git/ignored.el" "ignored")
    (yeah-files-test--write root "build/ignored.el" "ignored")
    (let* ((result (yeah-files-test--call "glob" "\\.el\\'" root))
           (metadata (plist-get result :metadata)))
      (should (plist-get result :ok))
      (should (equal (plist-get result :content)
                     "src/lib/util.el\nsrc/main.el"))
      (should (= (plist-get metadata :count) 2))
      (should-not (plist-get metadata :truncated)))
    (let* ((limited (yeah-files-test--call "glob" "\\.el\\'" root 1))
           (metadata (plist-get limited :metadata)))
      (should (equal (plist-get limited :content) "src/lib/util.el"))
      (should (= (plist-get metadata :count) 1))
      (should (plist-get metadata :truncated)))))

(ert-deftest yeah-files-glob-rejects-invalid-regexp-and-directory ()
  "Glob reports malformed regexps and nonexistent directories."
  (yeah-files-test--with-directory root
    (should (yeah-files-test--error-p
             (yeah-files-test--call "glob" "[" root)))
    (should (yeah-files-test--error-p
             (yeah-files-test--call
              "glob" ".*" (expand-file-name "missing" root))))))

(ert-deftest yeah-files-grep-returns-bounded-utf8-results ()
  "Grep returns path:line:text output and stops after one extra match."
  (yeah-files-test--with-directory root
    (yeah-files-test--write root "a.txt" "alpha\nneedle α\nlast\n")
    (yeah-files-test--write root "b.el" "needle two\nneedle three\n")
    (yeah-files-test--write root "binary.dat" "needle\0hidden\n")
    (yeah-files-test--write root "node_modules/ignored.txt" "needle ignored\n")
    (let* ((result (yeah-files-test--call "grep" "needle" root))
           (metadata (plist-get result :metadata)))
      (should (plist-get result :ok))
      (should (equal (plist-get result :content)
                     (concat "a.txt:2:needle α\n"
                             "b.el:1:needle two\n"
                             "b.el:2:needle three\n"
                             " (1 file skipped and not searched: 0 past the size bound of 1048576 bytes (yeah-files--grep-max-file-size), 1 binary, 0 unreadable)")))
      (should (= (plist-get metadata :count) 3))
      (should (= (plist-get metadata :skipped-files) 1))
      (should (= (plist-get metadata :skipped-binary) 1))
      (should-not (plist-get metadata :truncated)))
    (let* ((limited (yeah-files-test--call "grep" "needle" root 1))
           (metadata (plist-get limited :metadata)))
      (should (equal (plist-get limited :content) "a.txt:2:needle α\n"))
      (should-not (string-match-p "skipped and not searched"
                                  (plist-get limited :content)))
      (should-not (plist-get metadata :skipped-files))
      (should (= (plist-get metadata :count) 1))
      (should (plist-get metadata :truncated)))
    (let ((empty (yeah-files-test--call "grep" "absent" root)))
      (should (plist-get empty :ok))
      (should (string-match-p "No matches"
                              (plist-get empty :content)))
      (should (string-match-p "1 binary"
                              (plist-get empty :content)))
      (should (= (plist-get (plist-get empty :metadata) :count) 0)))))

(ert-deftest yeah-files-grep-names-the-literal-pipe-of-an-empty-answer ()
  "An empty grep names a plain pipe, so shell alternation does not lie.
The sessions of 2026-12-05 grepped for `a|b' and read the empty answer as
the absence of both words: in an Emacs regexp a plain pipe is a literal
character."
  (yeah-files-test--with-directory root
    (yeah-files-test--write root "a.txt" "alpha\n")
    (yeah-files-test--write root "b.txt" "beta\n")
    (let* ((wrong (yeah-files-test--call "grep" "alpha|beta" root))
           (right (yeah-files-test--call "grep" "alpha\\|beta" root)))
      (should (plist-get wrong :ok))
      (should (string-match-p "plain | is a literal character"
                              (plist-get wrong :content)))
      (should (string-match-p "a.txt:1:alpha" (plist-get right :content)))
      (should (string-match-p "b.txt:1:beta" (plist-get right :content))))))

(ert-deftest yeah-files-grep-skips-large-files ()
  "Grep does not load files above its size bound and names the skip."
  (yeah-files-test--with-directory root
    (yeah-files-test--write root "a-small.txt" "needle\n")
    (yeah-files-test--write root "b-large.txt" "this line is too long: needle\n")
    (let ((yeah-files--grep-max-file-size 20))
      (let* ((result (yeah-files-test--call "grep" "needle" root))
             (metadata (plist-get result :metadata)))
        (should (equal (plist-get result :content)
                       (concat "a-small.txt:1:needle\n"
                               " (1 file skipped and not searched: 1 past the size bound of 20 bytes (yeah-files--grep-max-file-size), 0 binary, 0 unreadable)")))
        (should (= (plist-get metadata :count) 1))
        (should (= (plist-get metadata :skipped-files) 1))
        (should (= (plist-get metadata :skipped-size) 1))))))

(ert-deftest yeah-files-grep-names-what-it-skips ()
  "A directory grep names every file it did not search, in the note.
The delivery-health reread of 2026-12-31 found a grep of a directory
that answered a bare \"No matches\" while a whole file had been
skipped: the answer named neither the skip nor its reason, and the
session read a bounded answer as the absence of the needle."
  (yeah-files-test--with-directory root
    (yeah-files-test--write root "hit.txt" "needle here\n")
    (yeah-files-test--write root "huge.dat" "needle in a file too big\n")
    (yeah-files-test--write root "blob.bin" "needle\0inside\n")
    (let ((yeah-files--grep-max-file-size 20))
      (let* ((result (yeah-files-test--call "grep" "needle" root))
             (metadata (plist-get result :metadata)))
        (should (yeah-result-success-p result))
        (should (string-match-p "hit.txt:1:needle here"
                                (plist-get result :content)))
        (should (string-match-p "2 files skipped and not searched: 1 past the size bound of 20 bytes (yeah-files--grep-max-file-size), 1 binary, 0 unreadable"
                                (plist-get result :content)))
        (should (= (plist-get metadata :skipped-files) 2))
        (should (= (plist-get metadata :skipped-size) 1))
        (should (= (plist-get metadata :skipped-binary) 1))
        (should (= (plist-get metadata :skipped-unreadable) 0))))
    (let* ((clean (yeah-files-test--call "grep" "needle" (expand-file-name "hit.txt" root) 5))
           (text (yeah-result-model-text clean)))
      (should (yeah-result-success-p clean))
      (should-not (string-match-p "skipped and not searched" text))
      (should-not (plist-get (plist-get clean :metadata) :skipped-files)))))

(ert-deftest yeah-files-grep-rejects-invalid-regexp-directory-and-limit ()
  "Grep reports invalid input without starting a subprocess."
  (yeah-files-test--with-directory root
    (should (yeah-files-test--error-p
             (yeah-files-test--call "grep" "[" root)))
    (should (yeah-files-test--error-p
             (yeah-files-test--call
              "grep" "needle" (expand-file-name "missing" root))))
    (should (yeah-files-test--error-p
             (yeah-files-test--call "grep" "needle" root 0)))))

(ert-deftest yeah-files-grep-without-context-answers-todays-output ()
  "Context 0 -- passed or absent -- answers the flat grep of today."
  (yeah-files-test--with-directory root
    (yeah-files-test--write root "a.txt" "alpha\nneedle two\nlast\n")
    (yeah-files-test--write root "b.el" "needle\n")
    (let* ((absent (yeah-files-test--call "grep" "needle" root))
           (flat (yeah-files-test--call "grep" "needle" root nil nil 0))
           (text "a.txt:2:needle two\nb.el:1:needle\n"))
      (should (plist-get absent :ok))
      (should (equal (plist-get absent :content) text))
      (should (equal (plist-get flat :content) text))
      (should (equal (plist-get absent :metadata)
                     (plist-get flat :metadata))))))

(ert-deftest yeah-files-grep-wraps-matches-with-their-context ()
  "Context 2 gains the neighbour lines of every match, `--' between groups."
  (yeah-files-test--with-directory root
    (yeah-files-test--write
     root "a.txt" "one\ntwo\nneedle\nfour\nfive\nsix\nseven\nneedle\nnine\n")
    (let* ((result (yeah-files-test--call "grep" "needle" root nil nil 2))
           (text (plist-get result :content)))
      (should (plist-get result :ok))
      (should (equal text
                     (concat "a.txt-1:one\n"
                             "a.txt-2:two\n"
                             "a.txt:3:needle\n"
                             "a.txt-4:four\n"
                             "a.txt-5:five\n"
                             "--\n"
                             "a.txt-6:six\n"
                             "a.txt-7:seven\n"
                             "a.txt:8:needle\n"
                             "a.txt-9:nine\n")))
      (should (= (plist-get (plist-get result :metadata) :count) 2))
      ;; the matches themselves still read path:line:text
      (should (string-match-p "a.txt:3:needle\n" text))
      (should (string-match-p "a.txt:8:needle\n" text)))))

(ert-deftest yeah-files-grep-context-merges-touching-matches ()
  "Matches whose context windows touch answer as one group."
  (yeah-files-test--with-directory root
    (yeah-files-test--write root "a.txt" "top\nneedle\nneedle\nmid\n")
    (let ((result (yeah-files-test--call "grep" "needle" root nil nil 2)))
      (should (equal (plist-get result :content)
                     (concat "a.txt-1:top\n"
                             "a.txt:2:needle\n"
                             "a.txt:3:needle\n"
                             "a.txt-4:mid\n"))))))

(ert-deftest yeah-files-grep-clamps-context-to-its-bound ()
  "Context past 0..20 is clamped into the bound, non-integers are refused."
  (yeah-files-test--with-directory root
    (yeah-files-test--write
     root "a.txt" "one\ntwo\nneedle\nfour\nfive\nsix\nseven\nneedle\nnine\n")
    (let ((pasted (yeah-files-test--call "grep" "needle" root nil nil 999))
          (at-bound (yeah-files-test--call "grep" "needle" root nil nil 20)))
      (should (equal (plist-get pasted :content)
                     (plist-get at-bound :content))))
    (let ((negative (yeah-files-test--call "grep" "needle" root nil nil -5))
          (flat (yeah-files-test--call "grep" "needle" root nil nil 0)))
      (should (equal (plist-get negative :content)
                     (plist-get flat :content))))
    (let ((wrong (yeah-files-test--call "grep" "needle" root nil nil "3")))
      (should (yeah-files-test--error-p wrong))
      (should (string-match-p "context must be an integer"
                              (plist-get wrong :error))))))

(ert-deftest yeah-files-grep-context-stays-under-the-answer-bound ()
  "The answer bound still truncates an answer that carries context."
  (yeah-files-test--with-directory root
    (yeah-files-test--write
     root "big.txt"
     (mapconcat (lambda (_)
                  "side\nneedle\nmore\n")
                (make-list 200 nil) ""))
    (unwind-protect
        (progn
          (let* ((artifacts (make-temp-file "yeah-ctx-artifacts" t))
                 (result
                  (let ((yeah-result-output-limit 600)
                        (yeah-result-artifact-directory artifacts))
                    (yeah-tools-call "grep" (list "needle" root nil nil 2))))
                 (text (plist-get result :content)))
            (should (plist-get result :ok))
            (should (plist-get result :truncated))
            (should (<= (length text) 600))
            (should (string-match-p "needle" text))
            (should (plist-get result :artifacts)))
          ;; the same call without the context does not grow past the bound
          (let* ((artifacts (make-temp-file "yeah-ctx-artifacts" t))
                 (result
                  (let ((yeah-result-output-limit 600)
                        (yeah-result-artifact-directory artifacts))
                    (yeah-tools-call "grep" (list "needle" root nil nil 20)))))
            (should (<= (length (plist-get result :content)) 600))
            (should (plist-get result :truncated)))))))


(ert-deftest yeah-files-read-shows-the-tick-to-the-model ()
  "A read of a file open in a buffer gives the model the modification tick."
  (let* ((root (make-temp-file "yeah-tick" t))
         (file (expand-file-name "a.el" root))
         (buffer nil))
    (unwind-protect
        (progn
          (with-temp-file file (insert "(print 1)\n"))
          (setq buffer (find-file-noselect file))
          (let* ((result (yeah-tools-call "read" (list file 1 10)))
                 (text (yeah-result-model-text result)))
            (should (string-match-p "tick" text))))
      (when (buffer-live-p buffer) (kill-buffer buffer))
      (ignore-errors (delete-directory root t t)))))

(provide 'test-yeah-files)
;;; test-yeah-files.el ends here
