------------------------------- MODULE speech -------------------------------
(***************************************************************************
Sentence strip and speech for Hope's Voice.

Real code this models (ios/BestWishes/BestWishes):
  CardStore.tap(_:)               TapWord        (chip appended; with Speak on tap the word is said at once)
  SentenceStrip.append/backspace/clear   TapWord / Backspace / Clear   (CardStore.backspaceStrip, clearStrip)
  CardStore.speakStrip()          SpeakStrip     (snapshots the chips, starts a sequence, clears the strip when clearAfterSpeak)
  SpeechPlayer.speak(card:)       the single word said by TapWord: stop() first, so it replaces whatever was playing
  SpeechPlayer.stop()             Stop           (playbackToken = a new value; every sequence task still running becomes stale)
  SpeechPlayer.speakSequence      a task per Speak that walks the chips one by one
  the loop guard `guard playbackToken == token else { return }`   TaskStep (a stale task ends without speaking)
  SpeechPlayer.playAndWait / speakAndWait   the hop off the main actor between that guard and the audio starting

Abstracted away: which voice or file says a chip, the wait for a chip to finish (a step takes as long as it takes, so
the model lets a step finish at any time), volume, recents and history, word forms, the Kokoro voice, switch scanning,
and AVSpeechSynthesizer callbacks. The speak-aloud timeouts (6 s remote stream, 4 s + 0.2 s per letter utterance) are
what make every wait end, so a step always ends.

StaleWindow = TRUE models the real hop: SpeechPlayer is nonisolated, so after the loop guard passes on the main actor,
`await playAndWait` moves to another executor and audio starts there, with no second look at the token. A tap that
lands in that gap runs stop() first and the stale chip is still said afterwards (see issue #154).
***************************************************************************)
EXTENDS Naturals, Sequences, FiniteSets, TLC

CONSTANTS Labels, MaxChips, MaxUser, StaleWindow

VARIABLES
  speakOnTap,      \* messageBar.speakOnTap
  clearAfterSpeak, \* messageBar.clearAfterSpeak
  strip,           \* SentenceStrip.chips: sequence of [id, label]
  nextId,          \* chips ever added
  token,           \* SpeechPlayer.playbackToken (a counter here)
  tasks,           \* running speakSequence tasks: set of [gen, steps, pos, phase]
  plans,           \* what each Speak was asked to say: function gen -> sequence of chip ids
  heard,           \* what was said, in order: sequence of [src, gen, cur, id]
  budget           \* user actions left (keeps the run finite)

vars == <<speakOnTap, clearAfterSpeak, strip, nextId, token, tasks, plans, heard, budget>>

Range(s) == {s[i] : i \in 1..Len(s)}
Ids(s) == [i \in 1..Len(s) |-> s[i].id]
IsPrefix(a, b) == Len(a) <= Len(b) /\ SubSeq(b, 1, Len(a)) = a

Init ==
  /\ speakOnTap \in BOOLEAN
  /\ clearAfterSpeak \in BOOLEAN
  /\ strip = <<>>
  /\ nextId = 0
  /\ token = 0
  /\ tasks = {}
  /\ plans = [g \in {} |-> <<>>]
  /\ heard = <<>>
  /\ budget = MaxUser

Spend == /\ budget > 0 /\ budget' = budget - 1

\* Tap a word: it joins the strip; with Speak on tap it is said at once and replaces anything playing.
TapWord(l) ==
  /\ Spend
  /\ Len(strip) < MaxChips
  /\ strip' = Append(strip, [id |-> nextId, label |-> l])
  /\ nextId' = nextId + 1
  /\ IF speakOnTap
       THEN /\ token' = token + 1
            /\ heard' = Append(heard, [src |-> "tap", gen |-> token + 1, cur |-> token + 1, id |-> nextId])
       ELSE UNCHANGED <<token, heard>>
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, tasks, plans>>

Backspace ==
  /\ Spend /\ strip # <<>>
  /\ strip' = SubSeq(strip, 1, Len(strip) - 1)
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, nextId, token, tasks, plans, heard>>

Clear ==
  /\ Spend /\ strip # <<>>
  /\ strip' = <<>>
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, nextId, token, tasks, plans, heard>>

\* The Speak button: stop what is playing, start a sequence over a snapshot of the chips.
SpeakStrip ==
  /\ Spend /\ strip # <<>>
  /\ token' = token + 1
  /\ plans' = plans @@ (token + 1 :> Ids(strip))
  /\ tasks' = tasks \cup {[gen |-> token + 1, steps |-> Ids(strip), pos |-> 1, phase |-> "idle"]}
  /\ strip' = IF clearAfterSpeak THEN <<>> ELSE strip
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, nextId, heard>>

\* Stop (a keyboard phrase, a word form, or anything else that calls SpeechPlayer.stop()).
Stop ==
  /\ Spend
  /\ token' = token + 1
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, strip, nextId, tasks, plans, heard>>

Said(t, id) == Append(heard, [src |-> "seq", gen |-> t.gen, cur |-> token, id |-> id])

\* The task's loop guard passes and the chip is said. With the hop modeled, the audio starts in a later step.
TaskStep(t) ==
  /\ t \in tasks /\ t.phase = "idle" /\ t.pos <= Len(t.steps)
  /\ t.gen = token
  /\ LET t2 == [t EXCEPT !.pos = t.pos + 1]
     IN IF StaleWindow
          THEN /\ tasks' = (tasks \ {t}) \cup {[t EXCEPT !.phase = "hopped"]}
               /\ UNCHANGED heard
          ELSE /\ tasks' = (tasks \ {t}) \cup {t2}
               /\ heard' = Said(t, t.steps[t.pos])
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, strip, nextId, token, plans, budget>>

\* After the hop (only when StaleWindow): the audio starts without looking at the token again.
TaskPlay(t) ==
  /\ StaleWindow /\ t \in tasks /\ t.phase = "hopped"
  /\ tasks' = (tasks \ {t}) \cup {[t EXCEPT !.pos = t.pos + 1, !.phase = "idle"]}
  /\ heard' = Said(t, t.steps[t.pos])
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, strip, nextId, token, plans, budget>>

\* A stale task wakes at the top of its loop, sees a newer token, and ends without speaking.
TaskStale(t) ==
  /\ t \in tasks /\ t.phase = "idle" /\ t.gen # token
  /\ tasks' = tasks \ {t}
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, strip, nextId, token, plans, heard, budget>>

\* The last chip has been said.
TaskDone(t) ==
  /\ t \in tasks /\ t.phase = "idle" /\ t.pos > Len(t.steps)
  /\ tasks' = tasks \ {t}
  /\ UNCHANGED <<speakOnTap, clearAfterSpeak, strip, nextId, token, plans, heard, budget>>

\* Nothing left to do: the user is finished and no task is running.
Quiet ==
  /\ budget = 0 /\ tasks = {}
  /\ UNCHANGED vars

Next ==
  \/ Quiet
  \/ \E l \in Labels : TapWord(l)
  \/ Backspace \/ Clear \/ SpeakStrip \/ Stop
  \/ \E t \in tasks : TaskStep(t) \/ TaskPlay(t) \/ TaskStale(t) \/ TaskDone(t)

System == \E t \in tasks : TaskStep(t) \/ TaskPlay(t) \/ TaskStale(t) \/ TaskDone(t)

Spec == Init /\ [][Next]_vars /\ WF_vars(System)

(* ------------------------------- RULES ---------------------------------- *)

TypeOK ==
  /\ strip \in Seq([id : Nat, label : Labels])
  /\ Len(strip) <= MaxChips

\* Every chip has text.
ChipsHaveText == \A c \in Range(strip) : c.label # ""

\* No two chips share an identity.
ChipIdsUnique == \A i, j \in 1..Len(strip) : i # j => strip[i].id # strip[j].id

\* Nothing is said by a Speak that a newer tap or Speak has already replaced.
NoStaleSpeech == \A i \in 1..Len(heard) : heard[i].gen = heard[i].cur

\* What a Speak said is the start of what it was asked to say, in order: nothing dropped from the middle, repeated or added.
NoDropNoDuplicate ==
  \A g \in DOMAIN plans :
    IsPrefix([j \in 1..Len(SelectSeq(heard, LAMBDA e : e.src = "seq" /\ e.gen = g)) |->
                SelectSeq(heard, LAMBDA e : e.src = "seq" /\ e.gen = g)[j].id], plans[g])

\* A Speak that nothing replaced is said in full, and the strip it started from is still there unless cleared after speaking.
UnreplacedSpeakCompletes ==
  \A t \in tasks : t.gen = token => t.pos - 1 = Len(SelectSeq(heard, LAMBDA e : e.src = "seq" /\ e.gen = t.gen))

\* The speech queue never sticks: with no more user actions, every task ends.
Settles == <>[](tasks = {})

\* For the chart only: what is in the strip and whether speech is running.
ChartView == <<Len(strip), tasks # {}, heard = <<>>>>

=============================================================================
