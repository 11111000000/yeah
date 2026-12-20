;;; yeah-acp-vocabulary.el --- the vocabulary the ACP sides of Yeah share -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The ACP server of Yeah and the ACP client of Yeah speak one protocol: the
;; version of that protocol and the name of Yeah's own extension are named
;; here, so that both sides name them the same way and a change reaches both.

;;; Code:

(defconst yeah-acp-protocol-version 1
  "Version of the ACP protocol Yeah speaks.")

(defconst yeah-acp-model-option-id "model"
  "The id of the configuration option of the model.
ACP names the option by its id, and a client looks for the option whose
category is `model': the session/new answer carries it, and a
config_option_update carries the model the session runs on now.")

(defconst yeah-acp-queue-events-key "yeah.queueEvents"
  "Key in the `_meta' of the client capabilities that asks for the queue events.
The queue events are not part of ACP: a client that does not know
them refuses the whole update, so they travel only to a client that asked
for them.")

(defconst yeah-acp-queue-events-capability
  (intern (concat ":" yeah-acp-queue-events-key))
  "The key of the announcement of the queue events, as Emacs reads it.
Emacs parses a JSON object into a property list whose keys are keywords,
so the key of the announcement is this keyword and not the plain symbol of
the same name.")

(defun yeah-acp-queue-events-capabilities ()
  "Return the capabilities a client announces to understand Yeah's queue events.
The announcement travels in the `_meta' of the capabilities of the client:
the queue events are not ACP, so a client that does not ask for them never
sees them.  The editor of Yeah announces them and sees the queue of the
session; a client that announces nothing is served plain ACP."
  (list :_meta (list yeah-acp-queue-events-capability t)))

(defconst yeah-acp-outcome-key "yeah.runOutcome"
  "Key in the `_meta' of the client capabilities that asks for the outcome.
The outcome of a run: the nudge that pushed it, the run that ended without
error that stopped it.  The outcome of a run is Yeah's own vocabulary, and a
client that does not ask for it is served plain ACP.")

(defconst yeah-acp-outcome-capability
  (intern (concat ":" yeah-acp-outcome-key))
  "The key of the announcement of the outcome of a run, as Emacs reads it.
Emacs parses a JSON object into a property list whose keys are keywords,
so the key of the announcement is this keyword and not the plain symbol of
the same name.")

(defun yeah-acp-outcome-capabilities ()
  "Return the capabilities a client announces to understand the outcome.
The announcement travels in the `_meta' of the capabilities of the
client: the outcome of a run is not ACP, so a client that does not ask for it
never sees it.  The plugin of the orchestrator announces it and translates
what comes back into what the orchestrator shows."
  (list :_meta (list yeah-acp-outcome-capability t)))

(defconst yeah-acp-outcome-method "yeah/outcome"
  "The method of the notification that carries the outcome of a run.
It is not a method of ACP: the outcome of a run is Yeah's own vocabulary, and
the orchestrator learns it through the plugin that translates it.  The tokens
a run spent are not here -- they travel as `usage_update', which is a part of
ACP.")

(defconst yeah-acp-usage-key "yeah.usage"
  "Key in the `_meta' of the client capabilities that asks for the tokens.
The tokens of a turn are the vocabulary of Yeah: the provider of the
model reports them, and the kernel does not count them itself.  A client that
does not ask for them is served plain ACP.")

(defconst yeah-acp-usage-capability
  (intern (concat ":" yeah-acp-usage-key))
  "The key of the announcement of the tokens of a turn, as Emacs reads it.
Emacs parses a JSON object into a property list whose keys are keywords,
so the key of the announcement is this keyword and not the plain symbol of
the same name.")

(defun yeah-acp-usage-capabilities ()
  "Return the capabilities a client announces to understand the tokens of a turn.
The announcement travels in the `_meta' of the capabilities of the client:
the tokens of a turn are not ACP, so a client that does not ask for them
never sees them.  The plugin of the orchestrator announces them and translates
what comes back into what the orchestrator counts."
  (list :_meta (list yeah-acp-usage-capability t)))

(defconst yeah-acp-usage-method "yeah/usage"
  "The method of the notification that carries the tokens of a turn.
It is not a method of ACP: the tokens of a turn are Yeah's own vocabulary.
The context of a session travels as `usage_update', which is a part of ACP and
carries the size of the window -- not the tokens a turn spent.")

(defconst yeah-acp-thinking-key "yeah.thinking"
  "Key in the `_meta' of the client capabilities that asks for the thinking.
The thinking of a run: the state that says the model is with the provider and
not at a tool.  The thinking is Yeah's own vocabulary, and a client that does
not ask for it is served plain ACP.")

(defconst yeah-acp-thinking-capability
  (intern (concat ":" yeah-acp-thinking-key))
  "The key of the announcement of the thinking, as Emacs reads it.
Emacs parses a JSON object into a property list whose keys are keywords,
so the key of the announcement is this keyword and not the plain symbol of
the same name.")

(defun yeah-acp-thinking-capabilities ()
  "Return the capabilities a client announces to understand the thinking of a run.
The announcement travels in the `_meta' of the capabilities of the client:
the thinking is not ACP, so a client that does not ask for it never sees it.
The plugin of the orchestrator announces it and turns the state into the row
the orchestrator shows while the model thinks."
  (list :_meta (list yeah-acp-thinking-capability t)))

(defconst yeah-acp-thinking-method "yeah/thinking"
  "The method of the notification that carries the thinking of a run.
It is not a method of ACP: the thinking is Yeah's own vocabulary, and the
orchestrator learns it through the plugin that translates it into the row
of the timeline.  The reasoning itself travels as `agent_thought_chunk',
which is a part of ACP -- this notification is the state, not the words.")

(defconst yeah-acp-delivery-key "yeah.delivery"
  "Key in the `_meta' of the client capabilities that asks for the notices.
The emergency delivery of the ladder (waves i75-i188) is not a word the
model wrote as its message: the kernel delivered the composition it
found in the thinking or in the summary.  A person who reads that text
as an ordinary answer cannot tell the road it travelled, and the live
session of 2026-12-19 (session-10-65c5a) showed exactly that
blindness -- the person had to ask again.  The notice is not a part of
ACP: a client that does not know it refuses the whole update, so it
travels only to a client that asked for it.")

(defconst yeah-acp-delivery-capability
  (intern (concat ":" yeah-acp-delivery-key))
  "The key of the announcement of the delivery notices, as Emacs reads it.
Emacs parses a JSON object into a property list whose keys are keywords,
so the key of the announcement is this keyword and not the plain symbol
of the same name.")

(defconst yeah-acp-delivery-method "yeah/delivery"
  "The method of the notification that names an emergency delivery.
It is not a method of ACP: the delivery notice is Yeah's own vocabulary,
and the orchestrator learns it through the plugin that translates it
into the block the person reads beside the delivered words.  The words
themselves travel as `agent_message_chunk' -- this notification is the
road, not the text.")

(provide 'yeah-acp-vocabulary)
;;; yeah-acp-vocabulary.el ends here
