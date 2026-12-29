;;; test-yeah-skill.el --- ERT tests for Yeah skills -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; A skill is a folder with metadata and instructions.  These tests keep
;; the two apart: discovery reads the metadata, activation reads the
;; instructions, and the resources of a skill are files the model may read
;; but the harness never executes.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-product)
(require 'yeah-skill)

(defconst yeah-skill-test--frontmatter
  "---\nname: test-skill\ndescription: Use this skill when the test asks for the note.\nlicense: Apache-2.0\nallowed-tools: read grep\nmetadata:\n  author: yeah\n  version: \"1.0\"\n---\n"
  "The frontmatter of the test skill.")

(defconst yeah-skill-test--body
  "Read the note and answer with its text."
  "The body of the test skill.")

(defun yeah-skill-test--write (path text)
  "Write TEXT to PATH and return PATH."
  (make-directory (file-name-directory path) t)
  (with-temp-buffer
    (insert text)
    (write-region (point-min) (point-max) path nil 'silent))
  path)

(defun yeah-skill-test--root ()
  "Return a project root with one skill and one read-only resource."
  (let ((root (make-temp-file "yeah-skill-test" t)))
    (let ((skill-root (expand-file-name ".agents/skills/test-skill" root)))
      (yeah-skill-test--write
       (expand-file-name "SKILL.md" skill-root)
       (concat yeah-skill-test--frontmatter
               "\n" yeah-skill-test--body "\n"))
      (yeah-skill-test--write
       (expand-file-name "references/note.md" skill-root)
       "the note says: hello"))
    root))

(defun yeah-skill-test--with-root (body)
  "Run BODY with a project root that holds one skill."
  (let ((root (yeah-skill-test--root)))
    (unwind-protect
        (funcall body root)
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-skill-discovers-a-skill ()
  "The metadata of a skill is read, and its body is not."
  (yeah-skill-test--with-root
   (lambda (root)
     (let* ((directories (list (expand-file-name ".agents/skills" root)))
            (skills (yeah-skill-discover root directories)))
       (should (= 1 (length skills)))
       (let ((skill (car skills)))
         (should (equal (plist-get skill :name) "test-skill"))
         (should (equal (plist-get skill :description)
                        "Use this skill when the test asks for the note."))
         (should (equal (plist-get skill :license) "Apache-2.0"))
         (should (equal (plist-get skill :allowed-tools)
                        '("read" "grep")))
         (should (equal (plist-get skill :metadata)
                        '(:author "yeah" :version "1.0")))
         (should-not (plist-get skill :body)))))))

(ert-deftest yeah-skill-load-reads-the-body ()
  "The body of a skill is read only when the skill is used."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((directories (list (expand-file-name ".agents/skills" root))))
       (should (equal (plist-get (yeah-skill-load "test-skill" root directories)
                                 :body
                                 )
                      (concat yeah-skill--body-frame
                              yeah-skill-test--body)))))))

(ert-deftest yeah-skill-load-frames-the-body ()
  "The loaded body opens with the line that names it as instructions."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((directories (list (expand-file-name ".agents/skills" root))))
       (let ((body (plist-get (yeah-skill-load "test-skill" root directories)
                              :body)))
         (should (string-prefix-p yeah-skill--body-frame body))
         (should (string-match-p
                  "not facts about the session or the environment"
                  body)))))))

(ert-deftest yeah-skill-truncated-body-keeps-the-frame ()
  "A body cut at the bound carries the frame and the cut note together."
  (let ((root (make-temp-file "yeah-skill-frame" t)))
    (unwind-protect
        (progn
          (yeah-skill-test--write
           (expand-file-name ".agents/skills/big-skill/SKILL.md" root)
           (concat "---\nname: big-skill\ndescription: Big.\n---\n"
                   (make-string 3000 ?x) "\n"))
          (let ((yeah-skill-body-max-bytes 100))
            (let ((body (plist-get (yeah-skill-load "big-skill" root) :body)))
              (should (string-prefix-p yeah-skill--body-frame body))
              (should (string-match-p "was cut at 100 bytes" body)))))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-skill-activation-lists-read-only-resources ()
  "The resources of a skill are listed, not read or executed."
  (yeah-skill-test--with-root
   (lambda (root)
     (let* ((directories (list (expand-file-name ".agents/skills" root)))
            (yeah-skill-directories directories)
            (skill (yeah-skill-load "test-skill" root directories))
            (resources (yeah-skill--resources (plist-get skill :root))))
       (should (equal resources '("references/note.md")))
       (let ((result (yeah-skill--activate "test-skill")))
         (should (eq (plist-get result :ok) t))
         (should (string-match-p "Read the note and answer with its text."
                                 (plist-get result :content)))
         (should (string-match-p "references/note.md"
                                 (plist-get result :content)))
         (should (equal (plist-get (plist-get result :metadata) :resources)
                        '("references/note.md")))
         (should (eq (plist-get (plist-get result :metadata)
                                :scripts-not-executed)
                     t)))))))

(ert-deftest yeah-skill-catalog-names-the-skill ()
  "The catalog names a skill and does not carry its instructions."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((catalog (yeah-skill-catalog
                     root
                     (list (expand-file-name ".agents/skills" root)))))
       (should (string-match-p "test-skill" catalog))
       (should (string-match-p "Use this skill" catalog))
       (should-not (string-match-p "Read the note" catalog))))))

(ert-deftest yeah-skill-catalog-is-bounded ()
  "A catalog that grows past its bound says that it was cut."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((yeah-skill-catalog-limit 40)
           (directories (list (expand-file-name ".agents/skills" root))))
       (should (string-match-p
                "The skill catalog was cut"
                (yeah-skill-catalog root directories)))))))

(ert-deftest yeah-skill-catalog-names-at-most-the-configured-number-of-skills ()
  "A catalog that names fewer skills than there are says so."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((directories (list (expand-file-name ".agents/skills" root)))
           (yeah-skill-catalog-max-skills 0))
       (let ((catalog (yeah-skill-catalog root directories)))
         (should (string-match-p "0 of 1 skills" catalog))
         (should-not (string-match-p "test-skill" catalog)))))))

(ert-deftest yeah-skill-resource-list-is-bounded ()
  "A resource list that grows past its bound says that it was cut."
  (yeah-skill-test--with-root
   (lambda (root)
     (let* ((directories (list (expand-file-name ".agents/skills" root)))
            (yeah-skill-directories directories)
            (yeah-skill-resource-limit 0)
            (result (yeah-skill--activate "test-skill")))
       (should (string-match-p
                "The resource list was cut at 0 files."
                (plist-get result :content)))
       (should (equal (plist-get (plist-get result :metadata) :resources)
                      nil))))))

(ert-deftest yeah-skill-session-root-follows-the-session ()
  "The skill tool looks in the directory of the session."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((yeah-session--current (list :cwd root)))
       (should (equal (yeah-skill--session-root)
                      (file-name-as-directory root)))))))

(ert-deftest yeah-skill-refuses-an-unknown-skill ()
  "A skill that does not exist is not a skill."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((directories (list (expand-file-name ".agents/skills" root))))
       (should-not (yeah-skill-find "nobody" root directories))
       (should-not (yeah-skill-load "nobody" root directories))))))

(ert-deftest yeah-skill-tool-is-read-only ()
  "The skill tool is a read, and it does not execute a program."
  (let ((spec (yeah-skill-tools)))
    (should (equal (plist-get spec :name) "skill"))
    (should (equal (plist-get spec :kind) "read"))
    (should (equal (plist-get spec :risk) "read"))
    (should (string-match-p "does not execute scripts"
                            (plist-get spec :description)))
    (should (string-match-p "never expands permissions"
                            (plist-get spec :description)))))

(ert-deftest yeah-skill-project-shadows-user ()
  "A project skill wins over a user skill of the same name."
  (let ((project (make-temp-file "yeah-skill-project" t))
        (user (make-temp-file "yeah-skill-user" t)))
    (unwind-protect
        (progn
          (yeah-skill-test--write
           (expand-file-name "project/shadow/SKILL.md" project)
           (concat "---\nname: shadow\n"
                   "description: The project one.\n---\n"
                   "Project body.\n"))
          (yeah-skill-test--write
           (expand-file-name "shadow/SKILL.md" user)
           (concat "---\nname: shadow\n"
                   "description: The user one.\n---\n"
                   "User body.\n"))
          (let* ((project-skills (list (expand-file-name "project" project)))
                 (user-skills (list (expand-file-name "shadow" user)))
                 (yeah-skill-directories (append project-skills user-skills))
                 (skill (yeah-skill-load "shadow"
                                         project
                                         (append project-skills user-skills))))
            (should (equal (plist-get skill :body)
                           (concat yeah-skill--body-frame "Project body.")))))
      (ignore-errors (delete-directory project t))
      (ignore-errors (delete-directory user t)))))

(ert-deftest yeah-skill-catalog-rides-in-the-product-system-prompt ()
  "The product system prompt carries the catalog of the skills."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((directories (list (expand-file-name ".agents/skills" root))))
       (let ((yeah-skill-directories directories))
         (should (string-match-p
                  "test-skill"
                  (yeah-product--system-prompt root))))))))

(ert-deftest yeah-skill-catalog-rides-in-the-acp-system-prompt ()
  "The ACP system prompt carries the catalog of the skills."
  (yeah-skill-test--with-root
   (lambda (root)
     (let ((directories (list (expand-file-name ".agents/skills" root))))
       (let ((yeah-skill-directories directories))
         (should (string-match-p
                  "test-skill"
                  (yeah-acp--session-system-prompt
                   (list :workspace-root root)))))))))

(provide 'test-yeah-skill)
;;; test-yeah-skill.el ends here
