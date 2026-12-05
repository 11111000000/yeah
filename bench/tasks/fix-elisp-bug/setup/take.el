;;; take.el --- take for the benchmark -*- lexical-binding: t; -*-

(defun take (n list)
  "Return the first N elements of LIST."
  (if (or (<= n 0) (null list))
      nil
    (cons (car list) (take n (cdr list)))))

(provide 'take)
;;; take.el ends here
