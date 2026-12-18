;;; test-yeah-service-ui.el --- the projection of a service's ACP updates -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The model of a session travels the wire as a config_option_update,
;; and it arrives in the answer of session/new.  The buffer of a service
;; shows the model it names: a person reads the model of a session in
;; the header of the journal, not by asking the wire.

;;; Code:

(require 'ert)
(require 'yeah-service-ui)

(defun yeah-service-ui-test--config-options (model)
  "Return the configOptions of a session on MODEL, as the wire carries them."
  (vector (list :id "workspaceTrust" :name "Workspace trust"
                :category "permissions" :type "boolean"
                :currentValue :true)
          (list :id "model" :name "Model" :category "model" :type "select"
                :currentValue model
                :options (vector (list :value model :name model)))))

(ert-deftest yeah-service-ui-option-value-reads-the-current-value ()
  (should (equal "glm/glm-5.3-flash"
                 (yeah-service-ui--option-value
                  (yeah-service-ui-test--config-options "glm/glm-5.3-flash")
                  "model")))
  (should (null (yeah-service-ui--option-value nil "model")))
  (should (null (yeah-service-ui--option-value
                 (yeah-service-ui-test--config-options "m") "absent"))))

(ert-deftest yeah-service-ui-config-option-update-names-the-model ()
  (with-temp-buffer
    (setq yeah-service-ui--event-id 0
          yeah-service-ui--records nil)
    (yeah-service-ui--render-update
     (current-buffer)
     (list :params
           (list :update
                 (list :sessionUpdate "config_option_update"
                       :configOptions
                       (yeah-service-ui-test--config-options
                        "glm/glm-5.3-flash")))))
    (should (equal "glm/glm-5.3-flash"
                   (plist-get (plist-get (yeah-service-ui--view) :session)
                              :model)))))

(ert-deftest yeah-service-ui-a-modelless-update-leaves-the-model-out ()
  "An update that carries no model names no model: a surface that shows
nothing is honest, a surface that shows a stale name is not."
  (with-temp-buffer
    (setq yeah-service-ui--event-id 0
          yeah-service-ui--records nil)
    (yeah-service-ui--render-update
     (current-buffer)
     (list :params
           (list :update
                 (list :sessionUpdate "config_option_update"
                       :configOptions
                       (vector (list :id "workspaceTrust"
                                     :currentValue :true))))))
    (should (null (plist-get (plist-get (yeah-service-ui--view) :session)
                             :model)))))

(ert-deftest yeah-service-ui-renders-permission-and-usage-updates ()
  "The wire updates of the second half of the transcript pack land in
the records the projection reads: a permission_auto becomes a quiet
permission-auto line, a usage update feeds the numbers the status line
shows, and neither is refused."
  (with-temp-buffer
    (yeah-service-ui-mode)
    (setq yeah-service-ui--records nil
          yeah-service-ui--event-id 0)
    (yeah-service-ui--render-update
     (current-buffer)
     (list :params
           (list :update
                 (list :sessionUpdate "permission_auto"
                       :action "read" :resource "notes.txt"
                       :effect "allow"))))
    (yeah-service-ui--render-update
     (current-buffer)
     (list :params
           (list :update
                 (list :sessionUpdate "usage"
                       :input 1696 :output 500
                       :model "glm-5.3-flash"))))
    (let* ((types (mapcar (lambda (r) (plist-get r :type))
                          yeah-service-ui--records))
           (auto (seq-find (lambda (r)
                             (equal (plist-get r :type) "permission-auto"))
                           yeah-service-ui--records))
           (usage (seq-find (lambda (r)
                              (equal (plist-get r :type) "usage-summary"))
                            yeah-service-ui--records)))
      (should (member "permission-auto" types))
      (should (member "usage-summary" types))
      (should (equal (plist-get auto :action) "read"))
      (should (equal (plist-get auto :resource) "notes.txt"))
      (should (= (plist-get usage :input) 1696))
      (should (= (plist-get usage :output) 500))
      (should (equal (plist-get usage :model) "glm-5.3-flash")))))

(ert-deftest yeah-service-ui-chunk-that-extends-replaces-what-is-shown ()
  "A chunk that carries everything shown so far and more replaces the
accumulated text -- the person reads the model once, never the settled
record repeating what the stream already carried (the walk of
2026-12-18 read the answer three times).  A plain delta appends."
  (with-temp-buffer
    (yeah-service-ui-mode)
    (setq yeah-service-ui--records nil
          yeah-service-ui--event-id 0)
    (let ((buffer (current-buffer)))
      (dolist (text (list "done"
                          "done -- stopped as asked."
                          " More."))
        (yeah-service-ui--render-update
         buffer
         (list :params
               (list :update
                     (list :sessionUpdate "agent_message_chunk"
                           :content (list :type "text" :text text)))))))
    (should (= (length yeah-service-ui--records) 1))
    (should (equal (plist-get (car (last yeah-service-ui--records))
                              :payload)
                   "done -- stopped as asked. More."))))

(provide 'test-yeah-service-ui)
;;; test-yeah-service-ui.el ends here
