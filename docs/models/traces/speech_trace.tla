----------------------------- MODULE speech_trace -----------------------------
(***************************************************************************
The slice of speech.tla that the trace-conformance tests replay against the real apps
(ios BestWishesTests/ModelTraceConformanceTests.swift, android ModelTraceConformanceTest.kt):
the message bar (tap a word, Back, Clear, Speak) under every Speak on tap / Clear after speak setting,
and what each step starts saying. act records the action (and word) that made each state.
scripts/model-traces.py turns the TLC state graph into docs/models/traces/speech.json.

Left out here (still checked by speech.cfg): the speakSequence task steps and Stop, which are timing inside
SpeechPlayer, not message-bar state.
***************************************************************************)
EXTENDS speech

VARIABLE act

traceVars == <<vars, act>>

TraceInit == Init /\ act = <<"Init">>

TraceNext ==
  \/ \E l \in Labels : TapWord(l) /\ act' = <<"TapWord", l>>
  \/ Backspace /\ act' = <<"Backspace">>
  \/ Clear /\ act' = <<"Clear">>
  \/ SpeakStrip /\ act' = <<"SpeakStrip">>

TraceSpec == TraceInit /\ [][TraceNext]_traceVars
=============================================================================
