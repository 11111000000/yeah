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

;;; test-yeah-service-ui.el ends here
