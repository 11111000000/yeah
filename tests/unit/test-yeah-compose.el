;;; test-yeah-compose.el --- ERT tests for yeah-compose -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'yeah-compose)

(defmacro yeah-compose-test--with-composer (&rest body)
  "Run BODY in a fresh composer buffer, cleaning it up after."
  (declare (indent 1))
  `(let ((buffer (yeah-compose-open (lambda (_text _context) nil))))
     (unwind-protect
         (with-current-buffer buffer
           ,@body)
       (kill-buffer buffer))))

(ert-deftest yeah-compose-header-names-the-context-as-a-pill ()
  "A context pill carries the icon'd kind and keeps the full value."
  (yeah-compose-test--with-composer
    (setq yeah-compose--context
          (plist-put nil :file "/tmp/yeah-demo/project/index.html"))
    (yeah-compose--refresh-header)
    (let ((header (format "%s" header-line-format)))
      (should (string-match-p "file" header))
      ;; the pill truncates its display, not the value itself
      (should (string-match-p "index\\.ht" header)))
    ;; the pill truncates its display and keeps the full value in the tooltip
    (let* ((parts header-line-format)
           (pill (cl-find-if
                  (lambda (part)
                    (and (stringp part)
                         (string-match-p "index\\.ht" part)))
                  parts)))
      (should pill)
      (should (string-match-p "…"
                              (substring-no-properties pill)))
      ;; the tooltip of the value, not the tooltip of the kind label
      (should (equal (get-text-property (string-match-p "index" pill)
                                        'help-echo
                                        pill)
                     "/tmp/yeah-demo/project/index.html")))))

(ert-deftest yeah-compose-completion-offers-files-and-buffers-after-at ()
  "An @-mention completes to the files of the project and live buffers."
  (yeah-compose-test--with-composer
    (let ((temp (make-temp-file "yeah-compose-test" t)))
      (unwind-protect
          (progn
            (write-region "" nil (expand-file-name "alpha.txt" temp))
            (setq default-directory temp)
            (insert "@al")
            (let* ((data (yeah-compose--completion-at-point))
                   (candidates (nth 2 data)))
              (should data)
              ;; the completion replaces only what follows the `@'
              (should (equal (buffer-substring-no-properties
                              (1- (nth 0 data)) (nth 0 data))
                             "@"))
              (should (member "alpha.txt" candidates))
              (should (member "*scratch*" candidates))))
        (delete-directory temp t)))))

(ert-deftest yeah-compose-completion-is-silent-without-a-mention ()
  "No @ before point, no completion: the composer leaves TAB alone."
  (yeah-compose-test--with-composer
    (insert "plain words")
    (should-not (yeah-compose--completion-at-point))))

(provide 'test-yeah-compose)
;;; test-yeah-compose.el ends here
