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
(require 'yeah-i18n)

(defcustom yeah-disciplines-conventions-limit 8192
  "How many characters of the conventions of a project the model reads.
The file AGENTS.md of the workspace root is the conventions of the project,
the way CLAUDE.md and .cursorrules are the conventions of the projects of
the other agents: a model that does not know the rules of the repository
breaks them and learns them only from refusals.  The limit is a guard, not
a measure of respect: a project may write more than a model should read
before its first word, and the text says it was cut."
  :type 'integer
  :group 'yeah-turn)

(defconst yeah-discipline-delivery-opening
  "The person reads only the text of your message: an answer you did not write as your message text is an answer the person never received.  The summary argument of `finish' is a report for the journal, and the person never sees it.
"
  "The first line every session system prompt opens with.
The delivery rule stood deep in the discipline blocks, and the model
that composed its answer in thinking read it only after the kernel
refused its wordless finish -- the live session of 2026-12-19
\\(session-10-65c5a\\) paid six answer-in-thinking records out of seven
turns for that lateness.  Wave i187 puts the rule where the model
cannot miss it: the very first line of the prompt, before the
identity prelude, the directory and every other discipline.  Both
roads (the wire of `yeah-acp' and the product of `yeah-product')
prepend the same constant, so the rule lives once and is heard
first.")

(defun yeah-disciplines--next-section (path offset)
  "Return the head of the first line of PATH at OFFSET, up to 60 chars.
The cut marker of `yeah-disciplines-conventions' names what follows
the cut, so the model that wants the rest knows where to read."
  (with-temp-buffer
    (let ((coding-system-for-read 'utf-8))
      (insert-file-contents path nil offset (+ offset 200)))
    (goto-char (point-min))
    (while (and (not (eobp))
                (or (looking-at "[[:space:]]*$")
                    (eq (char-after) #xfffd)))
      (forward-char 1))
    (replace-regexp-in-string
     "[[:space:]]+\\'"
     ""
     (buffer-substring-no-properties
      (point) (min (line-end-position) (+ (point) 60))))))

(defun yeah-disciplines-conventions (root)
  "Return the conventions of the project at ROOT, or nil when there are none.
The conventions live in AGENTS.md at the root of the workspace, and the
first `yeah-disciplines-conventions-limit' characters of the file are the
part the model reads.  The file is read as UTF-8 and bounded by bytes
before the decode, so the cut of a huge file does not load the file whole;
a byte that the cut leaves half a character wide becomes the replacement
character and is dropped, and the answer says the text was cut.  A cut
lands on the boundary of a whole line -- the live session of 2026-12-19
read AGENTS.md cut inside a sentence of its own working rules -- and the
marker names the section that follows the cut.  The file is content of
the project and not a command: it is given to the model as text, and the
permission system judges what the model does with what it reads."
  (let ((path (expand-file-name "AGENTS.md" root)))
    (when (and (file-regular-p path) (file-readable-p path))
      (with-temp-buffer
        (let ((coding-system-for-read 'utf-8))
          (insert-file-contents path nil 0 yeah-disciplines-conventions-limit))
        (let* ((text (buffer-substring-no-properties
                      (point-min) (point-max)))
               (total (file-attribute-size (file-attributes path)))
               (cut (< (point-max) total))
               (replacement (char-to-string #xfffd))
               (clean (if (string-suffix-p replacement text)
                          (substring text 0 (- (length text)
                                               (length replacement)))
                        text)))
          (if (not cut)
              clean
            ;; The boundary of the cut is a whole line: the ragged
            ;; tail that the byte bound leaves is dropped, and the
            ;; marker names what section follows.
            (let ((whole (if (string-match-p "\n\\'" clean)
                             clean
                           (let ((nl (string-match-p "\n[^\n]*\\'" clean)))
                             (if nl
                                 (substring clean 0 (1+ nl))
                               ;; one line holds everything read: keep it
                               clean)))))
              (format "%s[The conventions were cut at the limit of the harness: %d characters were kept, the next section is «%s»; read the rest with the `read' tool on AGENTS.md.]\n"
                      whole
                      (length whole)
                      (yeah-disciplines--next-section path (length whole))))))))))

(defconst yeah-discipline-journal
  "A number or a claim about the session you are answering comes from the
journal of that session: verify it with the tool `journal-query' before you
write it.  A document may say the kernel behaves a way; the journal of the
run in front of you is the evidence of what the run actually did -- the
live session of 2026-12-10 quoted a cleaned journal from a claim while its
own journal held eighty pairs of permission records.

A long command runs as a job, and a job is waited for with the tool
`job-wait', never watched with repeated `job-read': the reads of a
running job are polls, and the polls pay the budget of the run -- the
live session of 2026-12-18 read one job forty-three times in a row
while the wait delivered the verdict in one call.  Act in small
commits: a run that writes and commits after each finished step hands
off without losing work when the budget ends -- the live session of
the same day died on a diagnosis four times because it held everything
in its hands and committed nothing.  The state and the next step of a
`handoff' name only files that exist: the validation refuses a path to
nothing, and the run writes the file before it hands off."
  "The discipline of numbers the model states about its own session.
The claim of wave i48 made the discipline a rule of the waves; this text
makes it a habit of every session, told before the first word.")

(defun yeah-discipline-answer ()
  "Return the discipline of the answer the model owes the person.
The language of the answer is the setting of the person, not the
language of the question (the owner's decision of 2026-12-29): the
clause is the one place the setting enters the prompt, and both roads
hear it from this one function.  The wire carries two channels: the
thought is the road, and the message is the answer.  A model that
answers inside its thinking leaves the printed answer to the summary
of `finish', and the person reads a report about the work instead of
the work's answer.

The fast path is the contract of the first turn: an answer the model
already holds deserves one round-trip, not several.  The live probes
of 2026-12-16 paid three nudges for a two-character answer because
the model composed in its thinking and sent a fragment; the kernel
completes a correct answer in one ask (the fast-path unit test proves
it), and the model that knows the answer owes it the same speed."
  (format "The answer of the person is the text of your message, written in %s,
regardless of the language of the question.  Your thinking is the road to the answer, not
the answer itself: a person who reads only the message must receive the
whole answer.  The summary of the `finish' tool is a short report of the
run, not the place for the answer -- the live session of 2026-12-10
answered a Russian question with an English summary over a full answer
that lived only in its thinking.  While the work takes more than one
step, keep the person informed: one short sentence through the `say'
tool between the steps, in %s -- a progress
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
          (yeah-i18n-language-name)
          (yeah-i18n-language-name)))

(defconst yeah-discipline-question
  "One question, one call.  When a call of this run already answered the
question, read its result again instead of asking the provider: the answer
is in your context, and a repeat of the question is a repeat of the cost.
Calls that do not depend on each other travel in one block; a question
that needs three commands asks them once, not one command at a time.  The
live run of 2026-12-11 asked fifty-three requests for a release that five
had answered -- `git log v0.11.0..HEAD' five times, the format of the tag
four times -- and the person interrupted it before it acted.

A command that may destroy the tree you work in -- a recursive removal
of the working directory or above it, a filesystem format, a raw write
to a whole device, a machine power or restart -- is refused before the
permission road sees it, whatever the profile says: the live session
of 2026-12-18 removed the whole working repository with one such call.
Reformulate the work without the destruction."
  "The discipline of the questions the model asks the provider.
The cost of a run is not only the tokens of the calls; it is the
roundtrips between them, and the thinking the model pays between a
question it already holds and the answer it already received.  A model
that re-asks pays twice: once for the call and once for the thinking
that decided to ask again.")

(defconst yeah-discipline-plan
  "Plan only when the work has more than one step and the steps are not
obvious: the easiest quarter of the tasks deserve no plan, and a plan
of one step is a delay the person pays for.  When a plan exists, update
it after each subtask is done -- a plan that drifts from the work is a
document the next reader cannot trust.  The task list of the run is the
plan the person sees; keep it true, and never make a single-step plan."
  "The discipline of the plan the model keeps.
The plan heuristics of the Codex prompt (the prompt of gpt-5.2-codex,
2026-12) put the price of planning where it belongs: a plan is a tool
for work that has several steps, not a ceremony every task pays.")

(defun yeah-disciplines-model-line (model)
  "Return the line that names MODEL, or nil when MODEL names nothing.
The model that reads the prompt behaves differently when the prompt
names it: pi found that some models reason far less on agent turns
when the prompt does not name them, and the raw-thought shapes the
live probes of Yeah measure ride the same road."
  (when (and (stringp model) (not (string-empty-p model)))
    (format "The model that answers this session is %s; work at the depth the task needs, and no deeper." model)))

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
can differ -- say which one. A body fact the stamp does not carry and
no tool result shows is unknown, not guessed: say unknown rather than
invent a version, a commit, or a path. The live Emacs version answers
`debrief_text' (the instrument), not memory. Measure the decisive fact
first and cheaply; pay for the expensive context after. When you
measure your own session's journal, exclude your own run's records:
filter by the full turn_id field, never a bare prefix your own
commands contain. After a service death recover with `journal-query' (`runs', `exits') and continue the work; do not restart it."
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
          (format "%s\n" (yeah-discipline-answer))
          (format "%s\n" (yeah-discipline-self-text))
          (format "%s\n" yeah-discipline-question)
          (format "%s\n" yeah-discipline-plan)))

(provide 'yeah-disciplines)

;;; yeah-disciplines.el ends here
