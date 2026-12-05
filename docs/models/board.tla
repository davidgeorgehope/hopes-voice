------------------------------- MODULE board -------------------------------
(***************************************************************************
Board load and import for Hope's Voice: first launch, a missing or unreadable saved board, an import that is
interrupted, and the app backgrounded or killed while loading.

Real code this models (ios/BestWishes/BestWishes):
  AssetCache.loadCachedCards/loadBoard/loadImportedBoard (decodeOrSetAside)   the three saved copies: cards, snapshot, imp
  CardStore.init / loadImportedBoardIfPresent    Launch (an unreadable imported board becomes "no imported board")
  CardStore.bootstrap()                          Bootstrap (cards from the saved index, else the starter pack on a new install,
                                                 else, since #156, the saved board snapshot)
  CardStore.seedStarterPackIfNew                 starter words, only when nothing is saved
  CardStore.refresh()                            Refresh (online: the server board replaces the words; offline: nothing changes)
  CardStore.importBoard / applyImportedDocument  ImportStart / ImportCopy / ImportApply (the board switches only at the end)
  DeferredWrites.flush on resign / background    Background
  decodeOrSetAside                               Damage (a saved copy becomes unreadable; its bytes are kept beside it)

Abstracted away: what is in the board, pictures and voices, folders, overlays (positions, labels, hides), the number of
cells, the sentence strip, and DeferredWrites batching (a kill between the imported file and the overlays that follow it is
a window of a few milliseconds that the model does not split).

A saved copy is "ok" (readable), "missing" or "bad" (unreadable). The words on screen come from the imported board if
one loads, else the saved cards index.
***************************************************************************)
EXTENDS Naturals

CONSTANTS RestoreFromSnapshot

VARIABLES
  cardsIdx,   \* saved cards index
  snapshot,   \* saved board snapshot (the last server board)
  imp,        \* saved imported board
  fresh,      \* a brand-new install: the starter pack may seed
  phase,      \* "off", "loading", "booted", "ready"
  words,      \* words on screen: "none", "starter", "saved", "server", "imported"
  net,        \* the network works
  importing,  \* an import is copying pictures: "no", "copying"
  userData,   \* a readable saved copy existed at launch (what must not be lost from view)
  loaded      \* the imported board was readable at launch

vars == <<cardsIdx, snapshot, imp, fresh, phase, words, net, importing, userData, loaded>>

States == {"ok", "missing", "bad"}

Init ==
  /\ cardsIdx \in States /\ snapshot \in States /\ imp \in States
  /\ fresh = (cardsIdx = "missing" /\ snapshot = "missing" /\ imp = "missing")
  /\ phase = "off" /\ words = "none"
  /\ net \in BOOLEAN
  /\ importing = "no"
  /\ userData = FALSE /\ loaded = FALSE

\* Open the app: read the imported board and the saved cards index.
Launch ==
  /\ phase = "off"
  /\ phase' = "loading"
  /\ loaded' = (imp = "ok")
  /\ userData' = (imp = "ok" \/ cardsIdx = "ok" \/ snapshot = "ok")
  /\ words' = IF imp = "ok" THEN "imported" ELSE IF cardsIdx = "ok" THEN "saved" ELSE "none"
  /\ UNCHANGED <<cardsIdx, snapshot, imp, fresh, net, importing>>

\* bootstrap(): with no saved words, a new install gets the starter pack (only when no board snapshot exists); with a
\* readable board snapshot the words come back from it instead of an empty board (#156).
Bootstrap ==
  /\ phase = "loading"
  /\ phase' = "booted"
  /\ IF words # "none"
       THEN UNCHANGED <<words, snapshot>>
       ELSE IF RestoreFromSnapshot /\ snapshot = "ok"
              THEN words' = "saved" /\ UNCHANGED snapshot
              ELSE IF snapshot # "ok"
                     THEN words' = "starter" /\ snapshot' = "ok"
                     ELSE UNCHANGED <<words, snapshot>>
  /\ UNCHANGED <<cardsIdx, imp, fresh, net, importing, userData, loaded>>

\* The first refresh: online the server board replaces the words (not for an imported board); offline nothing changes.
Refresh ==
  /\ phase = "booted"
  /\ phase' = "ready"
  /\ IF net /\ ~loaded THEN words' = "server" ELSE UNCHANGED words
  /\ UNCHANGED <<cardsIdx, snapshot, imp, fresh, net, importing, userData, loaded>>

\* The app goes to the background (DeferredWrites flush) or is killed, then opened again.
KillAndReopen ==
  /\ phase # "off"
  /\ phase' = "off" /\ words' = "none"
  /\ importing' = "no"
  /\ UNCHANGED <<cardsIdx, snapshot, imp, fresh, net, userData, loaded>>

\* A saved copy becomes unreadable (cut short by a crash, or written by another version).
Damage ==
  /\ phase = "off"
  /\ \/ cardsIdx = "ok" /\ cardsIdx' = "bad" /\ UNCHANGED <<snapshot, imp>>
     \/ snapshot = "ok" /\ snapshot' = "bad" /\ UNCHANGED <<cardsIdx, imp>>
     \/ imp = "ok" /\ imp' = "bad" /\ UNCHANGED <<cardsIdx, snapshot>>
  /\ UNCHANGED <<fresh, phase, words, net, importing, userData, loaded>>

\* The network comes or goes.
Network ==
  /\ net' = ~net
  /\ UNCHANGED <<cardsIdx, snapshot, imp, fresh, phase, words, importing, userData, loaded>>

\* An import starts copying pictures. The saved imported board is untouched until ImportApply.
ImportStart ==
  /\ phase = "ready" /\ importing = "no"
  /\ importing' = "copying"
  /\ UNCHANGED <<cardsIdx, snapshot, imp, fresh, phase, words, net, userData, loaded>>

\* The board switches, all at once, after every picture is copied.
ImportApply ==
  /\ importing = "copying"
  /\ importing' = "no"
  /\ imp' = "ok" /\ cardsIdx' = "ok"
  /\ words' = "imported" /\ loaded' = TRUE
  /\ UNCHANGED <<snapshot, fresh, phase, net, userData>>

\* An import that fails (a missing picture, an invalid file) changes nothing.
ImportFail ==
  /\ importing = "copying"
  /\ importing' = "no"
  /\ UNCHANGED <<cardsIdx, snapshot, imp, fresh, phase, words, net, userData, loaded>>

Next ==
  \/ Launch \/ Bootstrap \/ Refresh \/ KillAndReopen \/ Damage \/ Network
  \/ ImportStart \/ ImportApply \/ ImportFail

Spec == Init /\ [][Next]_vars

(* ------------------------------- RULES ---------------------------------- *)

TypeOK ==
  /\ cardsIdx \in States /\ snapshot \in States /\ imp \in States
  /\ phase \in {"off", "loading", "booted", "ready"}
  /\ words \in {"none", "starter", "saved", "server", "imported"}

\* Once loading is done, a board that has any readable saved copy shows words, even offline.
SavedBoardShowsWords == phase = "ready" /\ userData => words # "none"

\* A new install shows the starter words (online or not) rather than an empty board.
FirstLaunchShowsWords == phase = "ready" /\ fresh => words # "none"

\* An import that is still copying has not touched the saved imported board.
InterruptedImportKeepsBoard == importing = "copying" => (imp = "ok" <=> loaded)

\* For the chart only: what is on screen and how far loading got.
ChartView == <<phase, words, importing, fresh>>

=============================================================================
