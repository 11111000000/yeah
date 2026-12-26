;;; test-yeah-child-launcher.el --- the launcher of the child Emacsen -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The launcher answers the program and the environment of a child
;; Emacs: the program is the one that carries this kernel, and on the
;; packaged layout -- base.apk beside the lib of the launcher -- the
;; environment names the class path of the installed package.  The
;; control of the claim removes the class path from the answer and the
;; tests go red.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-child)

(ert-deftest yeah-child-program-is-the-binary-of-this-kernel ()
  "The program is the binary that carries this kernel: the
`invocation-name' inside the `invocation-directory'."
  (should (equal (yeah-child-program)
                 (expand-file-name invocation-name invocation-directory))))

(ert-deftest yeah-child-environment-names-the-class-path-of-the-package ()
  "On the packaged layout -- base.apk beside the lib of the launcher --
the environment names the class path of the installed package, and a
child started under the launcher's answer inherits it."
  (let* ((root (make-temp-file "yeah-child-" t))
         (lib (expand-file-name "lib/arm64/" root))
         (apk (expand-file-name "base.apk" root)))
    (make-directory lib t)
    (with-temp-file apk (insert "dex"))
    (let ((invocation-directory lib)
          (invocation-name "libandroid-emacs.so"))
      (should (equal (yeah-child-environment)
                     (list (concat "EMACS_CLASS_PATH=" apk))))
      (yeah-child-with-environment
        (lambda ()
          (should (member (concat "EMACS_CLASS_PATH=" apk)
                          process-environment)))))))

(ert-deftest yeah-child-environment-is-nil-without-a-package ()
  "Without base.apk beside the lib of the launcher there is nothing to
name: the desktop child inherits the environment of this Emacs."
  (let* ((root (make-temp-file "yeah-child-" t))
         (lib (expand-file-name "lib/arm64/" root)))
    (make-directory lib t)
    (let ((invocation-directory lib)
          (invocation-name "libandroid-emacs.so"))
      (should (null (yeah-child-environment)))
      (yeah-child-with-environment
        (lambda ()
          (should (null (cl-remove-if-not
                         (lambda (entry)
                           (string-prefix-p "EMACS_CLASS_PATH=" entry))
                         process-environment))))))))

(provide 'test-yeah-child-launcher)
;;; test-yeah-child-launcher.el ends here
