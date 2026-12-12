--------------------------- MODULE navigation_trace ---------------------------
(***************************************************************************
The slice of navigation.tla that the trace-conformance tests replay against the real apps
(ios BestWishesTests/ModelTraceConformanceTests.swift, android ModelTraceConformanceTest.kt).
act records which action (and argument) made each state, so every edge of the TLC state graph
can be replayed step by step. scripts/model-traces.py turns the graph into docs/models/traces/navigation.json.

Left out here (still checked by navigation.cfg): refresh and server edits, folder delete, paging, and the
unreadable grouping file, which need a server or a SwiftUI view to drive.
***************************************************************************)
EXTENDS navigation

VARIABLE act

traceVars == <<vars, act>>

\* big only matters with paging, which this slice leaves out.
TraceInit == Init /\ big = {} /\ act = <<"Init">>

TraceNext ==
  \/ \E f \in Ids : OpenFolder(f) /\ act' = <<"OpenFolder", f>>
  \/ \E f \in Ids : AfterWordOpen(f) /\ act' = <<"AfterWordOpen", f>>
  \/ ButtonBack /\ act' = <<"ButtonBack">>
  \/ ButtonHome /\ act' = <<"ButtonHome">>
  \/ GoHome /\ act' = <<"GoHome">>
  \/ GoBack /\ act' = <<"GoBack">>
  \/ Relaunch /\ act' = <<"Relaunch">>

TraceSpec == TraceInit /\ [][TraceNext]_traceVars
=============================================================================
