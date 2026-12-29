;;; yeah-skill.el --- declarative agent skills -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A skill is a folder, not a program.  The folder holds a SKILL.md file
;; with a name, a description and instructions; it may also hold files the
;; instructions point at.  Discovery reads only the metadata, activation
;; reads the instructions, and the model reads the other files only when
;; the instructions name them.
;;
;; The format follows the open Agent Skills layout: a directory with a
;; SKILL.md file, frontmatter metadata, and a Markdown body.  This module
;; implements the declarative and read-only part of that format; it does
;; not execute bundled scripts.  The frontmatter reader understands the
;; scalar fields, the metadata map, and the space-separated allowed-tools
;; list; it is not a general YAML parser.

;;; Code:

(require 'cl-lib)
(require 'yeah-result)
(require 'yeah-session)
(require 'yeah-tools)

(defgroup yeah-skill nil
  "Yeah declarative agent skills."
  :group 'yeah)

(defcustom yeah-skill-directories
  '(".agents/skills" "~/.config/yeah/skills" "~/.agents/skills")
  "Directories the skills are looked for in.
A relative directory is resolved against the project root; `~' is resolved
against the home directory.  The first directory that holds a skill wins,
so a project skill shadows a user skill of the same name."
  :type '(repeat string)
  :group 'yeah-skill)

(defcustom yeah-skill-catalog-limit 4096
  "How many characters of the skill catalog the model reads.
The catalog holds the name and description of every discovered skill, and
nothing else.  A catalog that grows past this bound is cut, and the cut
says so; the model can still ask for a skill by name when it knows one."
  :type 'integer
  :group 'yeah-skill)

(defcustom yeah-skill-resource-limit 64
  "How many files of one skill the activation result lists.
The files are listed, not read: the model asks for a file only when the
instructions of the skill name it.  A skill with more files than this
bound is still usable; the list says it was cut."
  :type 'integer
  :group 'yeah-skill)

(defcustom yeah-skill-catalog-max-skills 32
  "How many skills the catalog of a session names.
The catalog is the only part of every skill the model sees before it
activates one, and a session with more skills than this bound names the
first ones in the order of their names."
  :type 'integer
  :group 'yeah-skill)

(defcustom yeah-skill-body-max-bytes 65536
  "Maximum bytes of the body of a skill that the load reads.
The instructions of a skill are the text the model reasons about, and a
body can be anything the person wrote: the load reads a window of this
many bytes after the frontmatter, keeps whole lines, and says in the
body itself when it cut one.  A value of zero bounds nothing and
returns the load to the behaviour that read the whole file."
  :type 'integer
  :group 'yeah-skill)

(defconst yeah-skill--body-frame
  "[This is the instruction text of a skill, not facts about the session or the environment.]\n\n"
  "The line every loaded skill body opens with.
The instructions of a skill say what the model should do; they say
nothing about what the session is.  A self-session of 2026-12-29 read
the prose of a loaded skill as evidence about its environment and
mixed it with an invented model catalog.  The frame travels on every
body the load returns so that the text never arrives bare.")

(defconst yeah-skill--frontmatter-keys
  '("name" "description" "license" "compatibility" "allowed-tools"
    "metadata")
  "The keys the frontmatter of a skill may carry.")

(defconst yeah-skill--name-regexp
  "\\`[a-z0-9]+\\(?:-[a-z0-9]+\\)*\\'"
  "The shape of the name of a skill.
Lowercase letters, digits and single hyphens; the name of a skill matches
the name of the folder that holds it.")

(defun yeah-skill--frontmatter-end (text)
  "Return the number of characters of TEXT that hold its frontmatter.
Zero when the text has no frontmatter."
  (when (string-prefix-p "---" text)
    (let ((end (string-match "\n---[ \t]*\n" text 3)))
      (when end (match-end 0)))))

(defun yeah-skill--parse-line (line)
  "Return the (KEY . VALUE) pair of the frontmatter line LINE, or nil."
  (when (string-match
         "\\`\\([A-Za-z_-]+\\)[ \t]*:[ \t]*\\(.*\\)\\'" line)
    (cons (downcase (match-string 1 line))
          (string-trim (match-string 2 line)))))

(defun yeah-skill--unquote (value)
  "Return VALUE without the quotes a YAML scalar may carry."
  (if (and (stringp value)
           (> (length value) 1)
           (or (and (string-prefix-p "\"" value)
                    (string-suffix-p "\"" value))
               (and (string-prefix-p "'" value)
                    (string-suffix-p "'" value))))
      (substring value 1 -1)
    value))

(defun yeah-skill--tool-list (value)
  "Return the tool names in the frontmatter VALUE.
The Agent Skills format writes them as a space-separated string; Yeah
keeps them as a list so a caller does not parse the same string twice."
  (if (and (stringp value) (not (string-empty-p value)))
      (seq-remove (lambda (tool) (string-empty-p tool))
                  (mapcar #'string-trim (split-string value "[ \t\n]+" t)))
    nil))

(defun yeah-skill--metadata-line-p (line)
  "Return non-nil when LINE is a line of a metadata block."
  (and (stringp line)
       (string-match-p "\\`[ \t]+[A-Za-z_-]+[ \t]*:" line)
       t))

(defun yeah-skill--parse-metadata-line (line)
  "Return the (KEY . VALUE) pair of the metadata line LINE, or nil."
  (when (string-match
         "\\`[ \t]+\\([A-Za-z_-]+\\)[ \t]*:[ \t]*\\(.*\\)\\'" line)
    (cons (intern (format ":%s" (downcase (match-string 1 line))))
          (yeah-skill--unquote (string-trim (match-string 2 line))))))

(defun yeah-skill--parse-frontmatter (text)
  "Return the plist of the frontmatter of TEXT."
  (let* ((end (yeah-skill--frontmatter-end text))
         (pairs nil)
         (metadata nil)
         (in-metadata nil))
    (when end
      (dolist (line (split-string (substring text 0 end) "\n" t))
        (cond
         ((and (stringp line)
               (string-match-p "\\`metadata:[ \t]*\\'" line))
          (setq in-metadata t))
         ((and in-metadata (yeah-skill--metadata-line-p line))
          (let ((pair (yeah-skill--parse-metadata-line line)))
            (when pair (push pair metadata))))
         (t
          (setq in-metadata nil)
          (let ((pair (yeah-skill--parse-line line)))
            (when (and pair (member (car pair) yeah-skill--frontmatter-keys))
              (push (cons (intern (format ":%s" (car pair)))
                          (cond
                           ((string= (car pair) "allowed-tools")
                            (yeah-skill--tool-list (cdr pair)))
                           (t (yeah-skill--unquote (cdr pair)))))
                    pairs)))))))
    (when metadata
      (push (cons :metadata
                  (apply #'append
                         (mapcar (lambda (pair)
                                   (list (car pair) (cdr pair)))
                                 (nreverse metadata))))
            pairs))
    (apply #'append
           (mapcar (lambda (pair) (list (car pair) (cdr pair)))
                   (nreverse pairs)))))

(defun yeah-skill--valid-name-p (name)
  "Return non-nil when NAME is the name of a skill."
  (and (stringp name)
       (<= (length name) 64)
       (string-match-p yeah-skill--name-regexp name)))

(defun yeah-skill--header (file)
  "Return the plist of the header of the skill FILE.
The body of the skill is not read: only the frontmatter is."
  (let ((basename (file-name-nondirectory (directory-file-name
                                           (file-name-directory file)))))
    (with-temp-buffer
      (insert-file-contents file nil 0 16384)
      (let* ((text (buffer-substring-no-properties (point-min) (point-max)))
             (end (yeah-skill--frontmatter-end text))
             (header (yeah-skill--parse-frontmatter text)))
        (setq header (plist-put (or header (list :name nil))
                                :file (expand-file-name file)))
        (setq header (plist-put header :root
                                (file-name-as-directory
                                 (file-name-directory (expand-file-name file)))))
        (setq header (plist-put header :name
                                (or (plist-get header :name) basename)))
        (setq header (plist-put header :header-end (or end 0)))
        header))))

(defun yeah-skill--skill-file (directory)
  "Return the SKILL.md file of DIRECTORY, or nil when there is none."
  (let ((file (expand-file-name "SKILL.md" directory)))
    (when (and (file-readable-p file) (file-regular-p file))
      file)))

(defun yeah-skill--resources (root)
  "Return the files of the skill at ROOT, relative to ROOT.
SKILL.md itself is not a resource: it is the instructions of the skill.
Hidden files are not resources either; a skill that wants a file to be
read names it in its instructions."
  (let ((files nil))
    (dolist (file (directory-files-recursively root "" nil))
      (let ((relative (file-relative-name file root)))
        (when (and (not (string-equal relative "SKILL.md"))
                   (not (string-prefix-p "." relative)))
          (push relative files))))
    (sort files #'string<)))

(defun yeah-skill--validate (header)
  "Signal `user-error' when HEADER is not the header of a skill."
  (let ((name (plist-get header :name))
        (description (plist-get header :description))
        (root (plist-get header :root)))
    (unless (yeah-skill--valid-name-p name)
      (signal 'user-error
              (list (format "yeah-skill: bad name %S" name))))
    (unless (and (stringp description) (> (length description) 0)
                 (<= (length description) 1024))
      (signal 'user-error
              (list (format "yeah-skill: the skill %S has no description" name))))
    (unless (equal name (file-name-nondirectory
                         (directory-file-name (file-name-as-directory root))))
      (signal 'user-error
              (list (format "yeah-skill: the name %S does not match its directory"
                            name))))))

(defun yeah-skill-discover (&optional root directories)
  "Return the skills in DIRECTORIES, or in the directories of the user.
ROOT is the project root the relative directories are resolved against.
Only the frontmatter of a skill is read: the body is read when the skill
is used."
  (let ((skills nil)
        (seen nil))
    (dolist (directory (or directories yeah-skill-directories))
      (let ((path (expand-file-name
                   directory
                   (or root (file-name-as-directory default-directory)))))
        (when (file-directory-p path)
          (dolist (entry (directory-files path t "\\`[^.]"))
            (when (file-directory-p entry)
              (let ((file (yeah-skill--skill-file entry)))
                (when file
                  (let ((header (yeah-skill--header file)))
                    (yeah-skill--validate header)
                    (let ((name (plist-get header :name)))
                      (unless (member name seen)
                        (push name seen)
                        (push header skills)))))))))))
    (sort skills (lambda (left right)
                   (string< (plist-get left :name)
                            (plist-get right :name))))))

(defun yeah-skill-find (name &optional root directories)
  "Return the header of the skill NAME, or nil when there is none.
The body of the skill is not read.  ROOT is the project root and
DIRECTORIES the directories to search."
  (cl-find name (yeah-skill-discover root directories)
           :key (lambda (skill) (plist-get skill :name))
           :test #'equal))

(defun yeah-skill-load (name &optional root directories)
  "Return the skill NAME with its instructions, or nil when there is none.
The body of the skill is read here and nowhere else, and every body
travels framed: it opens with `yeah-skill--body-frame', which names it
as instructions and not as facts.  ROOT is the project root and
DIRECTORIES the directories to search."
  (let ((header (yeah-skill-find name root directories)))
    (when header
      (let* ((file (plist-get header :file))
             (end (or (plist-get header :header-end) 0))
             (limit (max 1 yeah-skill-body-max-bytes))
             (size (or (file-attribute-size (file-attributes file)) 0))
             ;; The frontmatter end is a character position and the read
             ;; needs a byte position: the bytes of the header text.  The
             ;; header itself is bounded by the window the reader of the
             ;; header already reads.
             (start (with-temp-buffer
                      (insert-file-contents file nil 0 16384)
                      (string-bytes
                       (buffer-substring-no-properties
                        (point-min)
                        (min (point-max) (+ (point-min) end))))))
             (stop (+ start limit))
             (truncated (> size stop))
             (text (with-temp-buffer
                     (insert-file-contents
                      file nil start (if truncated stop size))
                     (when (and truncated
                                (> (buffer-size) 0)
                                (not (eq (char-before (point-max)) ?\n)))
                       ;; A cut in the middle of a line is a cut in the
                       ;; middle of a word: the window keeps whole lines.
                       (goto-char (point-max))
                       (delete-region (line-beginning-position)
                                      (point-max)))
                     (buffer-substring-no-properties
                      (point-min) (point-max)))))
        (plist-put header :body
                   (concat yeah-skill--body-frame
                           (string-trim
                            (if truncated
                                (concat
                                 text
                                 (format
                                  "\n\n[The body of the skill was cut at %d bytes.]"
                                  limit))
                              text))))
        (when truncated
          (plist-put header :body-truncated t))
        header))))

(defun yeah-skill-catalog (&optional root directories)
  "Return the catalog of the skills the model may see.
The catalog names every skill and describes it in one line; it does not
read the instructions of any of them.  ROOT is the project root and
DIRECTORIES the directories to search."
  (let* ((all-skills (yeah-skill-discover root directories))
         (skills (seq-take all-skills yeah-skill-catalog-max-skills))
         (lines (mapcar (lambda (skill)
                          (format "- %s: %s"
                                  (plist-get skill :name)
                                  (plist-get skill :description)))
                        skills))
         (text (if lines
                   (concat "The skills you may load with the `skill' tool:\n"
                           (string-join lines "\n"))
                 "")))
    (setq text
          (if (> (length text) yeah-skill-catalog-limit)
              (concat (substring text 0 yeah-skill-catalog-limit)
                      "\n[The skill catalog was cut at the limit of the harness.]")
	    text))
    (when (< (length skills) (length all-skills))
      (setq text
            (concat text
                    (format "\n[The skill catalog names %d of %d skills.]"
                            (length skills) (length all-skills)))))
    text))

(defun yeah-skill--session-root ()
  "Return the root for the skill tool.
Inside a run this is the directory of the session; outside a run it is
the directory of the process.  The tool never guesses a project: it
reads the root the session already carries."
  (let ((session (yeah-session-current)))
    (or (and session
             (stringp (plist-get session :cwd))
             (file-name-as-directory (plist-get session :cwd)))
        (file-name-as-directory default-directory))))

(defun yeah-skill--activate (name)
  "Return the instructions and resources of the skill NAME."
  (let ((skill (yeah-skill-load name (yeah-skill--session-root))))
    (unless skill
      (signal 'user-error
              (list (format "skill: no skill named %S" name))))
    (let* ((root (plist-get skill :root))
           (resources (yeah-skill--resources root))
           (listed (seq-take resources yeah-skill-resource-limit))
           (cut (< (length listed) (length resources)))
           (body (or (plist-get skill :body) ""))
           (content
            (concat
             (format "<skill name=\"%s\">\n" name)
             body
             "\n</skill>\n"
             (format "Skill directory: %s\n" root)
             (if resources
                 (concat "Resources (read-only):\n"
                         (mapconcat (lambda (resource)
                                      (concat "- " resource))
                                    listed "\n"))
               "Resources: none.\n")
             (when cut
               (format "\n[The resource list was cut at %d files.]"
                       yeah-skill-resource-limit)))))
      (yeah-result-ok content
                      (list :name name
                            :root root
                            :resources listed
                            :scripts-not-executed t)))))

(defun yeah-skill-tools ()
  "Return the specification of the skill tool."
  (list :name "skill"
        :description
        "Load the instructions of a skill. The system prompt names the skills that are available. This tool reads the skill's SKILL.md and lists its files; it does not execute scripts. The optional allowed-tools field is advisory only and never expands permissions."
        :input (list (list :name "name" :type 'string))
        :kind "read"
        :risk "read"
        :output-limit 32768
        :handler #'yeah-skill--activate))

(defun yeah-skill-register ()
  "Register the skill tool, once.
The registration is idempotent: a tool that is already registered is kept
as it is, so calling this twice does not raise an error."
  (unless (yeah-tools-get "skill")
    (yeah-tools-register (yeah-skill-tools)))
  t)

(yeah-skill-register)

(provide 'yeah-skill)
;;; yeah-skill.el ends here
