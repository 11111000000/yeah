;;; yeah-disciplines.el --- the discipline text both prompt roads tell -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; One file holds the four discipline blocks a session hears before
;; the conventions of its project: the discipline of the session
;; numbers, the discipline of the answer, the discipline of the
;; questions, and the self-knowledge of the runtime.  The ACP path
;; (lib/yeah-acp.el) and the product path (lib/yeah-product.el) both
;; build their system prompt from this file, because a discipline
;; that lives twice drifts twice -- the live session of 2026-12-10
;; answered a Russian question with an English summary through the
;; product road, which did not hear what the ACP road told.
;;
;; The sed controls of the specification bite the text of this file:
;; a claim that breaks a phrase here must name this file, not the
;; roads that require it.
;;
;; The self-knowledge block is filled from `yeah-turn-delivery-min-text-chars'
;; at build time, so the prompt never names a number the machine no
;; longer keeps.

;;; Code:

(require 'cl-lib)
(require 'yeah-turn)

(defconst yeah-discipline-journal
  "A number or a claim about the session you are answering comes from the
journal of that session: verify it with the tool `journal-query' before you
write it.  A document may say the kernel behaves a way; the journal of the
run in front of you is the evidence of what the run actually did -- the
live session of 2026-12-10 quoted a cleaned journal from a claim while its
own journal held eighty pairs of permission records."
  "The discipline of numbers the model states about its own session.
The claim of wave i48 made the discipline a rule of the waves; this text
makes it a habit of every session, told before the first word.")

(defconst yeah-discipline-answer
  "The answer of the person is the text of your message, written in the
language of their question.  Your thinking is the road to the answer, not
the answer itself: a person who reads only the message must receive the
whole answer.  The summary of the `finish' tool is a short report of the
run, not the place for the answer -- the live session of 2026-12-10
answered a Russian question with an English summary over a full answer
that lived only in its thinking.  While the work takes more than one
step, keep the person informed: one short sentence through the `say'
tool between the steps, in the language of their question -- a progress
note is part of the transcript and never counts as the answer; the
answer itself is written as the text of your message when the work is
done.

The fast path of the answer: when you know the answer, give it at
once -- write the complete answer as your message text and call
`finish' in the same turn.  If you composed the answer inside your
thinking, stop and emit that same composition as your message: the
same words, not a summary of them and not a report about them.  A
bare word is not a message: write the answer as a sentence that
carries it."
  "The discipline of the answer the model owes the person.
The wire carries two channels: the thought is the road, and the message
is the answer.  A model that answers inside its thinking leaves the
printed answer to the summary of `finish', and the person reads a
report about the work instead of the work's answer.

The fast path is the contract of the first turn: an answer the model
already holds deserves one round-trip, not several.  The live probes
of 2026-12-16 paid three nudges for a two-character answer because
the model composed in its thinking and sent a fragment; the kernel
completes a correct answer in one ask (the fast-path unit test proves
it), and the model that knows the answer owes it the same speed.")

(defconst yeah-discipline-question
  "One question, one call.  When a call of this run already answered the
question, read its result again instead of asking the provider: the answer
is in your context, and a repeat of the question is a repeat of the cost.
Calls that do not depend on each other travel in one block; a question
that needs three commands asks them once, not one command at a time.  The
live run of 2026-12-11 asked fifty-three requests for a release that five
had answered -- `git log v0.11.0..HEAD' five times, the format of the tag
four times -- and the person interrupted it before it acted."
  "The discipline of the questions the model asks the provider.
The cost of a run is not only the tokens of the calls; it is the
roundtrips between them, and the thinking the model pays between a
question it already holds and the answer it already received.  A model
that re-asks pays twice: once for the call and once for the thinking
that decided to ask again.")

(defconst yeah-discipline-self-template
  "You run inside the Yeah harness; learn its rules here instead of from refusals at a price.

The answer travels one channel: the text of your message. Your
thinking is the road; a `say' note is a progress note; the summary
of `finish' is a report of the run. When the budget nudge arrives,
write the answer as your message text first, then call `finish' -- a
finish that travels beside other tool calls is not exempt. After the budget warning: `handoff' or `finish', never another tool. A message shorter than %d characters is dropped as a stray fragment; the
kernel's last-resort delivery from thinking may carry planning
words, so never rely on it. A refusal is a command: its text names
the one reaction. When the person reports that thinking leaked into
the answer, do not answer that report from thinking first: write the
corrected answer as message text immediately, then use tools if they
are truly needed. Your body is stamped in the journal (`kernel'
records); the loaded Emacs, the installed copy and the repository
can differ -- say which one you mean. After a service death recover with `journal-query' (`runs', `exits') and continue the work; do not restart it."
  "The self-knowledge of the model the kernel owes it before the first word.
The block names the rules the live session of 2026-12-13
\\(session-2-885f36\\) paid for with lost answers and dead services; the
number of the stray threshold is filled when the prompt is built from
the defcustom of the turn, so the prompt never names a number the
machine no longer keeps.")

(defun yeah-discipline-self-text ()
  "Return the self-discipline block with the live delivery threshold."
  (format yeah-discipline-self-template
          yeah-turn-delivery-min-text-chars))

(defun yeah-disciplines-text ()
  "Return the discipline blocks one session hears before its conventions.
The product path tells the same four disciplines the ACP path tells:
one function keeps the two roads from growing a second copy of the
words -- a discipline that lives twice drifts twice."
  (concat (format "%s\n" yeah-discipline-journal)
          (format "%s\n" yeah-discipline-answer)
          (format "%s\n" (yeah-discipline-self-text))
          (format "%s\n" yeah-discipline-question)))

(provide 'yeah-disciplines)

;;; yeah-disciplines.el ends here
