;;; yeah-files.el --- bounded file discovery and reading tools -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; File tool specifications for Yeah's tool registry.  The handlers are
;; synchronous Elisp operations: they do not start subprocesses or modify the
;; files they inspect.

;;; Code:

(require 'cl-lib)
(require 'yeah-result)
(require 'yeah-version)
(require 'yeah-untrusted)

(defconst yeah-files--ignored-directories
  '(".git" ".hg" ".svn"
    "node_modules" "bower_components" "vendor" "deps"
    "dist" "build" "_build" "target" "out"
    ".venv" "venv" "__pycache__" ".tox" ".mypy_cache" ".pytest_cache")
  "Directory names excluded from recursive file discovery.")

(defconst yeah-files--grep-max-file-size (* 1024 1024)
  "Maximum file size in bytes searched by the grep tool.")

(defconst yeah-files--binary-sniff-length 4096
  "Number of initial characters checked for a NUL byte.")

(defcustom yeah-files-read-max-bytes (* 8 1024 1024)
  "Maximum bytes the read tool inserts into memory at once.
A read of a larger file is a window of its first bytes, bounded to whole
lines, and the window carries no version token: a token guards an edit
only when it speaks for the whole file.  The live report of 2026-12-10,
from Igor Bykov, before the waves of that day: an interactive session
that read work log files froze Emacs completely -- keyboard and mouse dead --
because the read inserted the whole file and counted all of its lines in
the one thread the interface has.  A value of zero bounds nothing and
returns the read to the behaviour that froze."
  :type 'integer
  :group 'yeah-files)

(defcustom yeah-files-grep-max-scan-bytes (* 64 1024 1024)
  "Total bytes the grep tool may insert while searching a directory.
The scan of a directory stops past this bound and says where it stopped,
so the model knows what was not searched.  The live report of
2026-12-10, from Igor Bykov: a directory of thousands of work logs held
the one thread the interface has for tens of minutes, because every
file was inserted and searched, and a limit of matches stops nothing
when the files hold no matches.  A value of zero bounds nothing."
  :type 'integer
  :group 'yeah-files)

(defconst yeah-files--output-limit 32768
  "Maximum number of characters one file tool may hand to the model.
The bound belongs to the tool: the model asks for a file, or for a list
of paths, and the registry says how much of it may reach the model.")

(defun yeah-files--protect (tool thunk)
  "Run THUNK for TOOL, returning structured expected failures."
  (condition-case err
      (funcall thunk)
    (user-error
     (yeah-result-error
      (format "yeah-files %s: %s" tool (error-message-string err))))
    (file-error
     (yeah-result-error
      (format "yeah-files %s: %s" tool (error-message-string err))))))

(defun yeah-files--positive-integer (value default name)
  "Return VALUE or DEFAULT, requiring a positive integer named NAME."
  (let ((actual (or value default)))
    (unless (and (integerp actual) (> actual 0))
      (user-error "%s must be a positive integer, got %S" name value))
    actual))

(defun yeah-files--validate-regexp (pattern)
  "Return PATTERN after validating its type and Emacs regexp syntax."
  (unless (stringp pattern)
    (user-error "Pattern must be a string, got %S" (type-of pattern)))
  (condition-case err
      (progn
        (string-match-p pattern "")
        pattern)
    (invalid-regexp
     (user-error "Invalid regexp %S: %s; pass literal true to search for the string as it is"
                 pattern (error-message-string err)))))

(defun yeah-files--grep-literal-pipe-p (pattern)
  "Return non-nil when PATTERN has an unescaped pipe.
In an Emacs regexp the alternation is written `\\|' and a plain `|' is a
literal character, but a model that also speaks to shells writes `a|b' and
reads the empty answer as the absence of both words."
  (and (stringp pattern)
       (let ((index 0)
             (found nil))
         (while (and (not found) (< index (length pattern)))
           (when (and (eq (aref pattern index) ?|)
                      (or (zerop index)
                          (not (eq (aref pattern (1- index)) ?\\))))
             (setq found t))
           (setq index (1+ index)))
         found)))

(defun yeah-files--grep-pipe-note (pattern)
  "Return the note PATTERN earns when its pipe is a literal character.
The sessions of 2026-12-05 grepped for `a|b' and read the empty answer as
absence: the words were there and the alternation was not.  The note
names the Emacs form at the moment the answer could lie."
  (when (yeah-files--grep-literal-pipe-p pattern)
    "  Note: a plain | is a literal character in an Emacs regexp; alternation is written \\|."))

(defun yeah-files--grep-skip-reason-text (reason size)
  "Return the sentence that names why one file was skipped for REASON.
SIZE is the size of the skipped file in bytes."
  (pcase reason
    (`size (format "the file is %d bytes, past the grep file bound of %d bytes (yeah-files--grep-max-file-size)"
                   size yeah-files--grep-max-file-size))
    (`binary (format "the file looks binary: a NUL byte within its first %d characters"
                     yeah-files--binary-sniff-length))
    (`unreadable "the file cannot be read")))

(defun yeah-files--grep-skip-note (size binary unreadable)
  "Return the note that names the files a grep did not search.
SIZE, BINARY and UNREADABLE count the files skipped past the size
bound, by the binary sniff, and unreadable.  Nil when nothing was
skipped: the note rides the answer only when the coverage was not
whole -- the honest bound, not a decoration."
  (let ((total (+ size binary unreadable)))
    (when (> total 0)
      (format " (%d file%s skipped and not searched: %d past the size bound of %d bytes (yeah-files--grep-max-file-size), %d binary, %d unreadable)"
              total (if (= total 1) "" "s")
              size yeah-files--grep-max-file-size
              binary unreadable))))

(defun yeah-files--inside-p (root path)
  "Return non-nil when PATH names a place below ROOT.

ROOT is the root of a workspace and PATH is any path, absolute or
relative; a relative path is counted from ROOT.  A path that is not
there is still inside or outside: the boundary is about the place a
path names and not about whether the file exists.  A root that is
nothing holds every path: a run without a workspace has no boundary."
  (if (not (and (stringp root) (> (length root) 0)))
      t
    (let* ((base (file-truename root))
           (target (file-truename (expand-file-name path base))))
      (file-in-directory-p target base))))

(defun yeah-files--canonical-file (path)
  "Return the canonical name of readable regular file PATH."
  (unless (and (stringp path) (> (length path) 0))
    (user-error "Path must be a nonempty string, got %S" path))
  (let ((canonical (file-truename path)))
    (unless (file-exists-p canonical)
      (user-error "File does not exist: %s" canonical))
    (unless (file-regular-p canonical)
      (user-error "Not a regular file: %s" canonical))
    (unless (file-readable-p canonical)
      (user-error "File is not readable: %s" canonical))
    canonical))

(defun yeah-files--canonical-directory (directory)
  "Return the canonical name of readable DIRECTORY or `default-directory'.

A relative DIRECTORY is joined against `default-directory', and a
symlink is resolved to its target; a refusal therefore names both
the canonical path and the path the caller passed, because the two
can be different places and the live sessions of 2026-12-15 lost
calls to refusals that named only one of them."
  (let ((actual (or directory default-directory)))
    (unless (and (stringp actual) (> (length actual) 0))
      (user-error "Directory must be a nonempty string, got %S" directory))
    (let* ((canonical (file-truename (expand-file-name actual)))
           ;; The canonical name may differ from the passed one: a
           ;; symlink target, a relative path joined against the
           ;; `default-directory' of a batch process.  When it does,
           ;; the refusal shows both, or the model sees a path it
           ;; never typed and argues with it.
           (named (if (string= canonical (directory-file-name actual))
                      canonical
                    (format "%s (the tool received %S)" canonical actual))))
      (unless (file-directory-p canonical)
        (user-error "Directory does not exist or is not a directory: %s" named))
      (unless (file-readable-p canonical)
        (user-error "Directory exists but is not readable: %s" named))
      canonical)))

(defcustom yeah-files-discover-max-files 20000
  "Maximum files the discovery of a directory walks before it stops.
The walk of a tree is synchronous work in the thread that runs it,
and a tree can hold anything: a monorepo or a home directory can walk
past a hundred thousand files, and the walk alone -- before any file
is read -- holds the thread the interface has.  The walk stops at this
many files, and the tools that asked for it say where it stopped.  A
value of zero bounds nothing."
  :type 'integer
  :group 'yeah-files)

(defun yeah-files--discover (directory)
  "Return the discovery of DIRECTORY as a plist.
The :files are the sorted regular files below DIRECTORY, pruning the
ignored directories; :stopped says the walk stopped at
`yeah-files-discover-max-files' files -- the walk of a tree is
synchronous work, and a tree can hold anything."
  (let ((files nil)
        (count 0)
        (stopped nil))
    (catch 'yeah-files--walk-done
      (cl-labels
          ((walk (dir)
             (dolist (entry (directory-files
                             dir t directory-files-no-dot-files-regexp t))
               (when (and (> yeah-files-discover-max-files 0)
                          (>= count yeah-files-discover-max-files))
                 (setq stopped t)
                 (throw 'yeah-files--walk-done nil))
               (cond
                ((file-directory-p entry)
                 (unless (member (file-name-nondirectory entry)
                                 yeah-files--ignored-directories)
                   (walk entry)))
                ((file-regular-p entry)
                 (setq count (1+ count))
                 (push entry files))))))
        (walk (file-name-as-directory directory))))
    (list :files (sort files #'string-lessp)
          :stopped (and stopped t))))

(defun yeah-files--read (path &optional offset limit)
  "Read PATH at 1-based line OFFSET, returning at most LIMIT lines.
A file larger than `yeah-files-read-max-bytes' is read as a window of
its first bytes, cut at a whole line, and the window carries no version
token -- an edit that follows it is not guarded.  A file that holds a
NUL byte in its first `yeah-files--binary-sniff-length' characters is
refused: `read' answers text, and bytes that are not text are not an
answer."
  (yeah-files--protect
   "read"
   (lambda ()
     ;; A URL is not a file on disk: the live run of 2026-12-08 read
     ;; "https://..." and the canonical path turned it into a lie about a
     ;; file that does not exist.  The refusal names the tool that owns
     ;; the road, so the model turns around in one step.
     (when (and (stringp path) (string-match-p "\\`https?://" path))
       (user-error
        "read reads files on disk; %S names a URL -- use the fetch tool" path))
     (let ((canonical (yeah-files--canonical-file path))
           (actual-offset (yeah-files--positive-integer offset 1 "offset"))
           (actual-limit (yeah-files--positive-integer limit 2000 "limit")))
       (let* ((attributes (file-attributes canonical))
              (size (and attributes
                         (or (file-attribute-size attributes) 0)))
              (windowed (and size
                             (> size 0)
                             (> size (max 1 yeah-files-read-max-bytes)))))
         (with-temp-buffer
           (yeah-untrusted--shield
            (lambda ()
              (let ((coding-system-for-read 'utf-8-unix))
                (if windowed
                    ;; The window is bounded before the insert: the freeze
                    ;; of the interactive session was the insert of the
                    ;; whole file, not the lines the model asked for.  The
                    ;; window keeps whole lines and drops the last partial
                    ;; one, so a cut character never reaches the model.
                    (insert-file-contents canonical nil 0
                                          yeah-files-read-max-bytes)
                  (insert-file-contents canonical)))))
           ;; A file that holds a NUL byte is not text, and a text tool
           ;; owes the model a refusal, not the bytes themselves: the
           ;; live session of 2026-12-10 (session-2-4ac805) read a
           ;; screenshot, the raw bytes reached the journal and the wire,
           ;; and the run died on a `json-value-p' that no answer of
           ;; `read' should ever raise.  `grep' already skips the same
           ;; files with the same sniff.
           (when (yeah-files--binary-buffer-p)
             (user-error
              (format
               "read reads text; %s holds bytes that are not text (a NUL byte within its first %d characters; the file is %d bytes)"
               canonical yeah-files--binary-sniff-length (or size 0))))
           (when (and windowed (> (buffer-size) 0))
             (goto-char (point-max))
             (unless (eq (char-before) ?\n)
               (delete-region (line-beginning-position) (point-max))))
           (let* ((total-lines (if (= (point-min) (point-max))
                                   0
                                 (count-lines (point-min) (point-max))))
                  (version (and (not windowed)
                                (yeah-version-text (buffer-string)))))
             (when (> actual-offset (max 1 total-lines))
               (user-error
                (if windowed
                    (format
                     "Offset %d exceeds the %d lines of the read window of %s (the file is %d bytes; the read shows its first %d bytes)"
                     actual-offset total-lines canonical size
                     yeah-files-read-max-bytes)
                  (format "Offset %d exceeds the file's %d lines"
                          actual-offset total-lines))))
             (goto-char (point-min))
             (forward-line (1- actual-offset))
             (let ((start (point)))
               (forward-line actual-limit)
               (let* ((end (point))
                      (truncated (< end (point-max)))
                      (content (buffer-substring-no-properties start end))
                      (tick (let ((buffer (find-buffer-visiting canonical)))
                              (and buffer
                                   (with-current-buffer buffer
                                     (buffer-chars-modified-tick)))))
                      (metadata (append
                                 (list :path canonical
                                       :offset actual-offset
                                       :limit actual-limit
                                       :total-lines total-lines
                                       :tick tick
                                       :version version
                                       :truncated truncated)
                                 (when windowed
                                   (list :windowed t
                                         :file-size size
                                         :window-bytes yeah-files-read-max-bytes
                                         :note (format
                                                "windowed read: the file is %d bytes and this read shows its first %d bytes (%d lines); no version token -- a later edit is not guarded, use grep to find text beyond the window"
                                                size yeah-files-read-max-bytes
                                                total-lines))))))
                 (yeah-result-ok content metadata truncated))))))))))

(defun yeah-files--glob (pattern &optional directory limit)
  "Find relative paths matching regexp PATTERN below DIRECTORY.
Return no more than LIMIT paths."
  (yeah-files--protect
   "glob"
   (lambda ()
     (let ((root (yeah-files--canonical-directory directory))
           (actual-limit (yeah-files--positive-integer limit 1000 "limit")))
       (yeah-files--validate-regexp pattern)
       (let* ((discovery (yeah-files--discover root))
              (files (plist-get discovery :files))
              (stopped (plist-get discovery :stopped))
              (paths nil)
              (count 0)
              (truncated nil))
         (catch 'yeah-files--glob-done
           (dolist (file files)
             (let ((relative (file-relative-name file root)))
               (when (string-match-p pattern relative)
                 (if (= count actual-limit)
                     (progn
                       (setq truncated t)
                       (throw 'yeah-files--glob-done nil))
                   (setq count (1+ count))
                   (push relative paths))))))
         (let* ((metadata (append
                           (list :count count :truncated truncated)
                           (when stopped
                             (list :stopped t
                                   :note (format
                                          "the walk stopped at %d files at the bound of the discovery; files below %s past that point were not walked -- narrow the directory or raise yeah-files-discover-max-files"
                                          (length files) root))))))
           (yeah-result-ok (mapconcat #'identity (nreverse paths) "\n")
                           metadata truncated)))))))

(defun yeah-files--binary-buffer-p ()
  "Return non-nil when the current buffer is a binary file."
  (save-excursion
    (goto-char (point-min))
    (search-forward "\0"
                    (min (point-max)
                         (+ (point-min) yeah-files--binary-sniff-length))
                    t)))

(defconst yeah-files--grep-max-context 20
  "Maximum number of context lines the grep tool adds around a match.
The bound keeps the context from becoming a read of the whole file by
another name: twenty lines around the match answers the question the
search started, and a wider window is the work of the read tool.")

(defun yeah-files--grep-context (context)
  "Return CONTEXT clamped to 0..`yeah-files--grep-max-context'.
Nil answers 0 -- today's flat answer.  An integer outside the bound is
clamped into it; anything else is refused by name."
  (cond
   ((null context) 0)
   ((not (integerp context))
    (user-error "context must be an integer, got %S" (type-of context)))
   (t (max 0 (min yeah-files--grep-max-context context)))))

(defun yeah-files--grep-window (buffer line-number context)
  "Return the CONTEXT lines around LINE-NUMBER in BUFFER as entries.
The value is the list of (:line N :kind KIND :text TEXT) in file order;
the match line itself carries KIND `match', the neighbours `context'.
The window stops at the ends of the file, so the answer of a match on
the first or the last line is not padded with lines that do not exist."
  (with-current-buffer buffer
    (save-excursion
      (widen)
      (goto-char (point-min))
      (forward-line (1- (max 1 (- line-number context))))
      (let ((line (max 1 (- line-number context)))
            (last (+ line-number context))
            (entries nil))
        (while (and (<= line last) (not (eobp)))
          (push (list :line line
                      :kind (if (= line line-number) 'match 'context)
                      :text (buffer-substring-no-properties
                             (line-beginning-position)
                             (line-end-position)))
                entries)
          (forward-line 1)
          (setq line (1+ line)))
        (nreverse entries)))))

(defun yeah-files--grep-merge-window (group entries)
  "Merge the window ENTRIES into GROUP and return the merged group.
Both are in file order and the windows are contiguous, so a walk of
ENTRIES is enough: a line ENTRIES shares with GROUP keeps the text
GROUP holds, and a match line of ENTRIES that GROUP holds as a
neighbour becomes a match line -- the line answers the search in its
own right."
  (dolist (entry entries group)
    (let ((line (plist-get entry :line))
          (found nil)
          (tail group))
      (while (and tail (not found))
        (when (= line (plist-get (car tail) :line))
          (setq found (car tail)))
        (setq tail (cdr tail)))
      (cond
       (found
        (when (eq (plist-get entry :kind) 'match)
          (plist-put found :kind 'match)))
       (t
        (setq group (append group (list entry))))))))

(defun yeah-files--grep-add-record (groups record)
  "Add RECORD to GROUPS, merging into the last group when it touches it.
RECORD is (:prefix PREFIX :line LINE :window ENTRIES), one match and
its context.  A record whose prefix names the file of the last group
and whose window overlaps the last line of that group extends it --
the matches read as one region; any other record begins a new group,
and the regions are separated by a `--' line in the answer.  GROUPS is
in reverse order: the value pushes the group of RECORD on the front."
  (let ((prefix (plist-get record :prefix))
        (entries (plist-get record :window)))
    (if (and groups
             (string= (car (car groups)) prefix)
             (<= (plist-get (car entries) :line)
                 (plist-get (car (last (cdr (car groups)))) :line)))
        (cons (cons prefix
                    (yeah-files--grep-merge-window (cdr (car groups))
                                                   entries))
              (cdr groups))
      (cons (cons prefix entries) groups))))

(defun yeah-files--grep-format-group (prefix group)
  "Format one GROUP of grep entries below PREFIX.
A match line reads PREFIX:LINE:TEXT and a neighbour PREFIX-LINE:TEXT:
the shape of `grep -C', the colon of the match, the hyphen of the
neighbours."
  (mapconcat
   (lambda (entry)
     (format "%s%s%d:%s"
             prefix
             (if (eq (plist-get entry :kind) 'match) ":" "-")
             (plist-get entry :line)
             (plist-get entry :text)))
   group
   "\n"))

(defun yeah-files--grep-group-records (records)
  "Merge the match RECORDS into groups of touching context.
RECORDS is the list of (:prefix PREFIX :line LINE :window ENTRIES) in
scan order; the value is the list of (PREFIX . ENTRIES) groups, each
one region of matches and their neighbours, in answer order."
  (let ((groups nil))
    (dolist (record records)
      (setq groups (yeah-files--grep-add-record groups record)))
    (nreverse groups)))

(defun yeah-files--grep-file (file pattern on-match)
  "Search FILE for PATTERN, calling ON-MATCH with the line and the buffer.
ON-MATCH receives the line number of the match, its text, and the
buffer it was read from -- the buffer lives only inside this scan, so
a caller that wants the neighbours of the match reads them there.
Skip large, unreadable, and likely binary files -- and say so: the
return is nil when the file was searched, otherwise the reason it was
skipped, `size' past `yeah-files--grep-max-file-size', `unreadable'
when the file cannot be read, `binary' when the sniff finds a NUL byte.
A silent skip made the grep of 2026-12-31 answer a bare «No matches»
over a 2.8 MB session journal whose header line held the pattern."
  (let ((attributes (file-attributes file)))
    (cond
     ((null attributes) 'unreadable)
     ((> (or (nth 7 attributes) 0) yeah-files--grep-max-file-size) 'size)
     ((not (file-readable-p file)) 'unreadable)
     (t
      (with-temp-buffer
        (yeah-untrusted--shield
         (lambda ()
           (let ((coding-system-for-read 'utf-8-unix))
             (insert-file-contents file))))
        (if (yeah-files--binary-buffer-p)
            'binary
          (goto-char (point-min))
          (let ((previous-position -1)
                (done nil))
            (while (and (not done) (re-search-forward pattern nil t))
              (funcall on-match
                       (line-number-at-pos (match-beginning 0))
                       (buffer-substring-no-properties
                        (line-beginning-position) (line-end-position))
                       (current-buffer))
              (if (/= (point) previous-position)
                  (setq previous-position (point))
                (if (< (point) (point-max))
                    (forward-char 1)
                  (setq done t))))
            nil)))))))

(defun yeah-files--grep-single-file (pattern file limit &optional context)
  "Search the single FILE for Emacs regexp PATTERN, at most LIMIT matches.
With CONTEXT, each match gains up to CONTEXT lines before and after --
an integer clamped to 0..`yeah-files--grep-max-context', and 0 keeps
today's flat answer -- joined with the match, and the groups of
matches whose context windows touch are separated by a `--' line.
The matches are relative to the directory of the file: the answer of a
file scope reads like the answer of a directory scope.  When the file
is skipped -- past the size bound, binary, unreadable -- the answer
names the skip instead of reading as absence: the journal of
2026-12-31 grepped a 2.8 MB session and read «No matches»."
  (yeah-files--protect
   "grep"
   (lambda ()
     (let* ((actual-limit (yeah-files--positive-integer limit 200 "limit"))
            (actual-context (yeah-files--grep-context context))
            (directory (file-name-directory (expand-file-name file)))
            (relative (file-relative-name (expand-file-name file)
                                          directory))
            (groups nil)
            (lines nil)
            (count 0)
            (truncated nil)
            (skipped nil))
       (yeah-files--validate-regexp pattern)
       (condition-case nil
           (setq skipped
                 (yeah-files--grep-file
                  (expand-file-name file) pattern
                  (lambda (line-number text buffer)
                    (setq count (1+ count))
                    (if (> count actual-limit)
                        (setq truncated t)
                      (if (= actual-context 0)
                          (push (format "%s:%d:%s" relative line-number text)
                                lines)
                        (push (list :prefix relative
                                    :line line-number
                                    :window (yeah-files--grep-window
                                             buffer line-number actual-context))
                              groups))))))
         (error nil))
       (let* ((attributes (file-attributes file))
              (size (and attributes (or (file-attribute-size attributes) 0)))
              (matches (if (= actual-context 0)
                           (nreverse lines)
                         (yeah-files--grep-group-records (nreverse groups))))
              (text (if (= actual-context 0)
                        (mapconcat #'identity matches "\n")
                      (mapconcat (lambda (group)
                                   (yeah-files--grep-format-group
                                    (car group) (cdr group)))
                                 matches
                                 "\n--\n"))))
         (yeah-result-ok
         (if matches
             (concat text
                     (when truncated
                       (format "\n(%d more matches not shown here; raise the limit or narrow the pattern)"
                               (1+ (- count actual-limit)))))
           (concat (format "No matches for %S in %s." pattern file)
                   (when skipped
                     (format " The file was not searched: %s."
                             (yeah-files--grep-skip-reason-text skipped size)))
                   (yeah-files--grep-pipe-note pattern)))
         (when skipped
           (list :skipped-files 1 :skipped-reason skipped))
         truncated))))))

(defun yeah-files--grep (pattern &optional directory limit literal context)
  "Search text files below DIRECTORY for Emacs regexp PATTERN.
DIRECTORY may name a single file: the tool searches that file.  Return
at most LIMIT path:line:text matches.  With LITERAL non-nil, PATTERN is
searched as the string it is: a model that writes `a|b' for the shell
finds the two characters instead of an empty alternation.  With
CONTEXT, each match gains up to CONTEXT lines before and after -- an
integer clamped to 0..`yeah-files--grep-max-context', and 0 keeps the
flat answer -- joined with the match, with a `--' line between the
groups of matches whose context windows touch."
  (unless (stringp pattern)
    (user-error "Pattern must be a string, got %S" (type-of pattern)))
  (let ((effective (if literal (regexp-quote pattern) pattern))
        (target (and (stringp directory)
                     (not (file-directory-p
                           (directory-file-name (expand-file-name directory))))
                     (file-exists-p (expand-file-name directory)))))
    (if target
        (yeah-files--grep-single-file effective directory limit context)
      (yeah-files--grep-directory effective directory limit context))))

(defun yeah-files--grep-directory (pattern &optional directory limit context)
  "Search the text files below the DIRECTORY for PATTERN.
Return at most LIMIT path:line:text matches.  With CONTEXT, each match
gains up to CONTEXT lines before and after -- an integer clamped to
0..`yeah-files--grep-max-context', and 0 keeps the flat answer --
joined with the match, with a `--' line between the groups of matches
whose context windows touch.  The scan of the directory
is bounded by `yeah-files-grep-max-scan-bytes': a search that stops at
the bound says so, so the model knows what was not searched."
  (yeah-files--protect
   "grep"
   (lambda ()
     (let ((root (yeah-files--canonical-directory directory))
           (actual-limit (yeah-files--positive-integer limit 200 "limit"))
           (actual-context (yeah-files--grep-context context)))
       (yeah-files--validate-regexp pattern)
       (let ((files (plist-get (yeah-files--discover root) :files))
             (groups nil)
             (lines nil)
             (count 0)
             (truncated nil)
             (scanned-bytes 0)
             (scanned-files 0)
             (stopped nil)
             (skipped nil)
             (skipped-size 0)
             (skipped-binary 0)
             (skipped-unreadable 0))
         (catch 'yeah-files--grep-done
           (dolist (file files)
             ;; The bound is paid before the file is opened: a search
             ;; that stops must stop between files, not in the middle of
             ;; one, and the interface of the person is released after
             ;; a bounded amount of work, not after the whole tree.
             (when (and (> yeah-files-grep-max-scan-bytes 0)
                        (>= scanned-bytes yeah-files-grep-max-scan-bytes))
               (setq stopped t)
               (throw 'yeah-files--grep-done nil))
             (let* ((relative (file-relative-name file root))
                    (size (let ((attributes (file-attributes file)))
                            (and attributes
                                 (or (file-attribute-size attributes) 0)))))
               (setq scanned-files (1+ scanned-files))
               (setq scanned-bytes
                     (+ scanned-bytes
                        (min (or size 0) yeah-files--grep-max-file-size)))
               (condition-case nil
                   (setq skipped
                         (yeah-files--grep-file
                          file pattern
                          (lambda (line-number text buffer)
                            (if (= count actual-limit)
                                (progn
                                  (setq truncated t)
                                  (throw 'yeah-files--grep-done nil))
                              (setq count (1+ count))
                              (if (= actual-context 0)
                                  (push (format "%s:%d:%s\n"
                                                relative line-number text)
                                        lines)
                                (push (list :prefix relative
                                            :line line-number
                                            :window (yeah-files--grep-window
                                                     buffer line-number
                                                     actual-context))
                                      groups))))))
                 (file-error (setq skipped nil))
                 (error (setq skipped nil
                              skipped-unreadable (1+ skipped-unreadable))))
               (cond
                ((eq skipped 'size)
                 (setq skipped-size (1+ skipped-size)))
                ((eq skipped 'binary)
                 (setq skipped-binary (1+ skipped-binary)))
                ((eq skipped 'unreadable)
                 (setq skipped-unreadable (1+ skipped-unreadable)))))))
         (let* ((skip-note
                 (yeah-files--grep-skip-note skipped-size skipped-binary
                                             skipped-unreadable))
                (stopped-note
                 (when stopped
                   (format "the search stopped after %d files (%d bytes) at the scan bound of %d bytes; files below %s past that point were not searched -- narrow the directory or raise yeah-files-grep-max-scan-bytes"
                           scanned-files scanned-bytes
                           yeah-files-grep-max-scan-bytes root)))
                (metadata (append
                           (list :count count :truncated truncated)
                           (when (> (+ skipped-size skipped-binary
                                       skipped-unreadable)
                                    0)
                             (list :skipped-files (+ skipped-size
                                                     skipped-binary
                                                     skipped-unreadable)
                                   :skipped-size skipped-size
                                   :skipped-binary skipped-binary
                                   :skipped-unreadable skipped-unreadable))
                           (when stopped
                             (list :stopped t
                                   :scanned-files scanned-files
                                   :scanned-bytes scanned-bytes
                                   :note stopped-note)))))
           (if (and (= count 0) (null lines) (null groups))
               (yeah-result-ok
                (concat (format "No matches for %S below %s." pattern root)
                        skip-note
                        (yeah-files--grep-pipe-note pattern))
                metadata)
             (yeah-result-from-output
              (concat (if (= actual-context 0)
                          (mapconcat #'identity (nreverse lines) "")
                        (mapconcat (lambda (group)
                                     (concat (yeah-files--grep-format-group
                                              (car group) (cdr group))
                                             "\n"))
                                   (yeah-files--grep-group-records
                                    (nreverse groups))
                                   "--\n"))
                      (or skip-note ""))
              nil
              metadata))))))))

(defun yeah-files-tools ()
  "Return read, glob, and grep tool specifications for Yeah's registry."
  (list
   (list :name "read"
         :description "Read a text file from disk by path, from a 1-based line offset, up to a line limit; a binary file is refused before its bytes are read. The result carries a short version token and, when the file is open in Emacs, its modification tick; pass them to a later edit of the file, which is refused when the file changed since -- copy them as they are."
         :input (list (list :name "path" :type 'string)
                      (list :name "offset" :type 'integer :optional t)
                      (list :name "limit" :type 'integer :optional t))
         :kind "read"
         :risk "read"
         :output-limit yeah-files--output-limit
         :handler #'yeah-files--read)
   (list :name "glob"
         :description "List the relative paths of the files that match an Emacs regexp; it returns the paths, not their contents."
         :input (list (list :name "pattern" :type 'string)
                      (list :name "directory" :type 'string :optional t)
                      (list :name "limit" :type 'integer :optional t))
         :kind "search"
         :risk "read"
         :output-limit yeah-files--output-limit
         :handler #'yeah-files--glob)
   (list :name "grep"
         :description "Search the text files below a directory -- or one named file -- for an Emacs regexp and return path:line:text matches; it returns the matches, not the whole file. To find where a symbol of the code is defined, use xref-definitions instead of grepping for defuns. Pass literal true to search for the pattern as the plain string it is (a model that writes a|b for a shell means the two characters, not an alternation). Pass context N (an integer, clamped to 0..20, default 0) to gain up to N lines before and after each match: context lines read path-line:text, match lines path:line:text, and a -- line separates the groups of matches whose context windows touch; the answer stays under the same bound as without context."
         :input (list (list :name "pattern" :type 'string)
                      (list :name "directory" :type 'string :optional t)
                      (list :name "limit" :type 'integer :optional t)
                      (list :name "literal" :type 'boolean :optional t)
                      (list :name "context" :type 'integer :optional t))
         :kind "search"
         :risk "read"
         :handler #'yeah-files--grep)))

(provide 'yeah-files)
;;; yeah-files.el ends here
