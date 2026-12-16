;;; check-a-kernel-record-names-its-version.el --- the record names its version -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The kernel record named its code by a sha256 digest alone, and the
;; reading of 2026-12-15 (docs/SELF-KNOWLEDGE.md) could not say which
;; release a digest belonged to: the digest of a lib/ directory is a
;; fingerprint without a name, and the person reading a journal had to
;; guess the version from merge times.
;; 2026-12-16: the full reading moved to
;; docs/archive/SELF-KNOWLEDGE-2026-12-13.md; the maintained,
;; dated snapshot is docs/AGENT-SELF-KNOWLEDGE.md.
;;
;; Checked here, against a tree of the method whose VERSION carries a
;; number nothing else in the repository holds:
;;
;; 1. The kernel record of a session names the VERSION of the tree the
;;    process was loaded from -- the substituted value, not a constant.
;; 2. It names the short sha of HEAD that git itself answers.
;; 3. It counts the `yeah-*.el' files of the lib the process loaded.
;; 4. A second stamp by the same process repeats the same fields.
;;
;; The negative control bites: the VERSION of the method tree is
;; substituted before the stamp is computed, so a version that names
;; anything but the substituted number fails the check -- a constant
;; "0.14.1" could not pass it, because the tree under test answers
;; "9.9.9-control".
;;
;; Exit codes: 0 -- the record names its version; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-acp)
(require 'yeah-product)
(require 'yeah-session)

(defconst yeah-check--control-version "9.9.9-control"
  "The version the control writes into the tree under test.
No release of Yeah ever carried this number: only a stamp that read the
VERSION file of the tree under test can answer with it.")

(defun yeah-check--kernel-records (session)
  "Return the kernel records of SESSION."
  (cl-remove-if-not
   (lambda (record)
     (equal "kernel" (plist-get record :type)))
   (yeah-session-records session)))

(defun yeah-check--make-method-tree (parent)
  "Build a copy of the method under PARENT and return its lib directory.
The copy is the lib of the running process with every file's content
kept, a VERSION file of its own at the root above the lib, and a git
work tree at the same root: the check stamps a world it built, not the
world it happens to run in."
  (let* ((source (file-name-directory (locate-library "yeah-acp")))
         (lib (expand-file-name "lib" parent))
         (files (directory-files source t "yeah-.*\\.el\\'")))
    (make-directory lib t)
    (dolist (file files)
      (copy-file file (expand-file-name (file-name-nondirectory file) lib)
                 'ok-if-exists))
    ;; The VERSION of the tree under test: the control of the claim.
    (with-temp-file (expand-file-name "VERSION" parent)
      (insert yeah-check--control-version "\n"))
    ;; A git work tree of one commit, so the stamp has a HEAD to name.
    (with-temp-file (expand-file-name "README.md" parent)
      (insert "the tree under test\n"))
    (unless (zerop
             (call-process "git" nil nil nil "-C" parent "init" "-q"))
      (error "git init failed in %s" parent))
    (unless (zerop
             (call-process "git" nil nil nil "-C" parent
                           "commit" "-q" "--allow-empty"
                           "-m" "the tree under test"))
      (error "git commit failed in %s" parent))
    lib))

(defun yeah-check--git-short-head (root)
  "Return the short HEAD sha git answers for ROOT, or nil."
  (with-temp-buffer
    (and (zerop (call-process "git" nil t nil "-C" root
                              "rev-parse" "--short" "HEAD"))
         (string-trim (buffer-string)))))

(defun yeah-check--open-session (root)
  "Open an ACP session whose cwd is ROOT and return its Yeah session."
  (let* ((answer (yeah-acp-session-new (list :cwd root)))
         (session-id (plist-get answer :sessionId))
         (state (gethash session-id yeah-acp--sessions)))
    (plist-get state :session)))

(defun yeah-check--stamp-with-lib (lib)
  "Compute the kernel stamp with `locate-library' answering under LIB."
  (cl-letf (((symbol-function 'locate-library)
             (lambda (library &optional _noerror)
               (expand-file-name (concat library ".el") lib))))
    (setq yeah-acp--kernel-stamp nil)
    (yeah-acp--kernel-stamp-ensure)
    yeah-acp--kernel-stamp))

(let ((failures nil))
  (let* ((parent (make-temp-file "yeah-kernel-version-" t))
         (lib (yeah-check--make-method-tree parent))
         (expected-commit (yeah-check--git-short-head parent)))
    (unwind-protect
        (let* ((stamp (yeah-check--stamp-with-lib lib))
               (root (yeah-acp--kernel-root))
               (session nil))
          ;; The stamp of the tree under test names its VERSION, its
          ;; HEAD and its file count.
          (unless (equal (plist-get stamp :version) yeah-check--control-version)
            (push (format "the stamp names version %S, the substituted VERSION is %s"
                          (plist-get stamp :version) yeah-check--control-version)
                  failures))
          (unless (equal (plist-get stamp :commit) expected-commit)
            (push (format "the stamp names commit %S, git answers %S"
                          (plist-get stamp :commit) expected-commit)
                  failures))
          (let ((files (and (file-directory-p lib)
                            (directory-files lib nil "yeah-.*\\.el\\'"))))
            (unless (equal (plist-get stamp :files) (length files))
              (push (format "the stamp counts %S files, the lib under test holds %d"
                            (plist-get stamp :files) (length files))
                    failures)))
          (unless (integerp (plist-get stamp :files))
            (push "the stamp counts no integer of files" failures))
          (unless (and (stringp (plist-get stamp :digest))
                       (>= (length (plist-get stamp :digest)) 64))
            (push "the stamp holds no digest of the lib it came from" failures))
          ;; The record a session writes repeats the stamp of the process.
          (let ((yeah-data-home parent))
            (setq session (yeah-check--open-session parent))
            (let ((records (yeah-check--kernel-records session)))
              (unless (= 1 (length records))
                (push (format "the journal holds %d kernel records, not one"
                              (length records))
                      failures))
              (let ((record (car records)))
                (unless (equal (plist-get record :version)
                               yeah-check--control-version)
                  (push (format "the record names version %S, the substituted VERSION is %s"
                                (plist-get record :version)
                                yeah-check--control-version)
                        failures))
                (unless (equal (plist-get record :commit) expected-commit)
                  (push (format "the record names commit %S, git answers %S"
                                (plist-get record :commit) expected-commit)
                        failures))
                (unless (equal (plist-get record :files) (plist-get stamp :files))
                  (push (format "the record counts %S files, the stamp counted %S"
                                (plist-get record :files) (plist-get stamp :files))
                        failures))))
              ;; The fields survive the JSON of the journal on disk:
              ;; one JSON record per line, read line by line.
              (let* ((path (plist-get session :path))
                     (on-disk (and path (file-readable-p path)
                                   (with-temp-buffer
                                     (insert-file-contents path)
                                     (split-string
                                      (buffer-substring-no-properties
                                       (point-min) (point-max))
                                      "\n" t)))))
                (unless on-disk
                  (push "the journal of the session is unreadable" failures))
                (when on-disk
                  (let ((line (cl-find-if
                               (lambda (line)
                                 (and (consp line) (listp line)
                                      (equal "kernel"
                                             (cdr (assq 'type line)))))
                               (delq nil
                                     (mapcar (lambda (l)
                                               (ignore-errors
                                                 (json-read-from-string l)))
                                             on-disk)))))
                    (unless line
                      (push "the journal on disk holds no kernel record" failures))
                    (when line
                      (let ((payload line))
                        (unless (equal (cdr (assq 'version payload))
                                       yeah-check--control-version)
                          (push (format "the journal on disk names version %S, the substituted VERSION is %s"
                                        (cdr (assq 'version payload))
                                        yeah-check--control-version)
                                failures)))))))  ; unless, let payload, when, let line, when on-disk
             ;; The stamp was computed with the lib of the tree under
             ;; test; the next process must not inherit it.
             (setq yeah-acp--kernel-stamp nil))
             (message "kernel-version: done")
             (if failures
                 (progn (dolist (failure failures)
                          (message "kernel-version: %s" failure))
                        (kill-emacs 1))
               (kill-emacs 0))
             failures))))))

;;; check-a-kernel-record-names-its-version.el ends here
