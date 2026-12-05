---------------------------- MODULE navigation ----------------------------
(***************************************************************************
Home / folder path / Back for Hope's Voice.

Real code this models (ios/BestWishes/BestWishes):
  CardStore.folderPath            path (folder or imported-board ids, root to open board)
  CardStore.openFolder(id:)       OpenFolder / AfterWordOpen   (exists guard, imported home -> goHome, no adjacent repeat)
  CardStore.goBack() / goHome()   GoBack / GoHome
  ContentView.folderNav           ButtonHome / ButtonBack      (Home hidden in kid mode unless kidShowsHome; both disabled at root)
  CardStore.apply(AfterWord)      AfterWordOpen / GoBack / GoHome, which skip the buttons' guards
  CardStore.persistFolderPath     disk
  CardStore.clampedFolderPath     Clamp  (returns the stored path untouched when the grouping has no folders)
  CardStore.refresh()/applyBoard  RefreshStart / RefreshOk / RefreshFail (Home and Back each start one more refresh)
  CardStore.deleteFolderAfterConfirm  DeleteFolder
  CardStore.init / switchToProfile    Relaunch (grouping and path come off disk; the clamp runs before an imported board loads)
  ContentView.boardPage           page (reset to 0 when the path changes, clamped when the page count shrinks)

Abstracted away: pictures, words, the sentence strip, voice pre-render,
scan targets, DeferredWrites timing (disk is written at once), the order and
hide overlays, folders that move to root on the server, and the root core-word
layout. A server tree is two folders: a sits on the root board and b inside a.
In imported-board mode (docOn) every id is a board of the document and
refresh() does nothing (CardStore.refresh returns early).
***************************************************************************)
EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS Ids, MaxPath, DocHome,
  CanCorrupt,    \* the grouping file can become unreadable
  DocModes,      \* which board modes to explore: {FALSE} server board, {TRUE} imported board, or both
  WithRefresh,   \* explore refresh() and server edits (off only to keep the chart small)
  WithPages,     \* explore paging (off only to keep the chart small)
  HomeModes      \* Home button visible: {TRUE}, {FALSE} or both

Root == "root"
Idle == [on |-> FALSE, g |-> {}, p |-> Root]
Parent == [x \in Ids |-> IF x = "b" THEN "a" ELSE Root]
Boards == Ids \cup {Root}
Pages(big, b) == IF b \in big THEN 2 ELSE 1

VARIABLES
  docOn,     \* an imported board is loaded
  homeBtn,   \* the Home button is visible (caregiver, or kid mode with Home on)
  server,    \* folders the server lists
  grp,       \* in-memory grouping: folder ids
  diskGrp,   \* grouping snapshot on disk
  path,      \* CardStore.folderPath
  disk,      \* saved folder path
  snap,      \* the two refresh() calls that may be in flight: [on, g = grouping seen, p = board asked for]
  big,       \* boards that need two pages
  page,      \* ContentView.boardPage
  last       \* label of the previous action, for the Home rule

vars == <<docOn, homeBtn, server, grp, diskGrp, path, disk, snap, big, page, last>>

Cur == IF path = <<>> THEN Root ELSE path[Len(path)]
Range(s) == {s[i] : i \in 1..Len(s)}
Exists(id) == id \in grp \/ docOn
Children(p, S) == {x \in S : Parent[x] = p}

\* clampedFolderPath: keep the longest valid prefix. With no folders it keeps the path only when an imported
\* board exists (its path is clamped before it loads); otherwise there is no folder to be inside (#152).
PrefixLen(p, g) == CHOOSE k \in 0..Len(p) :
    (\A i \in 1..k : p[i] \in g) /\ (k = Len(p) \/ p[k + 1] \notin g)
Clamp(p, g) == IF g = {} /\ docOn THEN p ELSE SubSeq(p, 1, PrefixLen(p, g))

Init ==
  /\ docOn \in DocModes
  /\ homeBtn \in HomeModes
  /\ server \in SUBSET Ids
  /\ grp = server
  /\ diskGrp = server
  /\ path = <<>>
  /\ disk = <<>>
  /\ snap = [i \in 1..2 |-> Idle]
  /\ big \in SUBSET Boards
  /\ page = 0
  /\ last = "start"

\* Every action that can change the path goes through here: save it, and reset the page when it changed.
SetPath(p, lab) ==
  /\ path' = p
  /\ disk' = p
  /\ page' = IF p # path THEN 0 ELSE page
  /\ last' = lab

\* openFolder(id:): the id exists; the imported home board is Home; a repeat of the open board does nothing.
OpenEffect(f, lab) ==
  /\ Exists(f)
  /\ IF docOn /\ f = DocHome
       THEN SetPath(<<>>, "home")
       ELSE IF path # <<>> /\ Cur = f
              THEN /\ UNCHANGED <<path, disk, page>> /\ last' = lab
              ELSE /\ Len(path) < MaxPath
                   /\ SetPath(Append(path, f), lab)

\* Tapping a folder cell: a server board shows only its own children; an imported board links anywhere.
OpenFolder(f) ==
  /\ f \in Ids
  /\ docOn \/ Parent[f] = Cur
  /\ OpenEffect(f, "open")
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, snap, big>>

\* An after-word or search-guide jump to any folder, from any board.
AfterWordOpen(f) ==
  /\ f \in Ids
  /\ OpenEffect(f, "open")
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, snap, big>>

BackEffect == /\ path # <<>> /\ SetPath(SubSeq(path, 1, Len(path) - 1), "back")
HomeEffect == SetPath(<<>>, "home")

ButtonBack ==
  /\ path # <<>>
  /\ BackEffect
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, snap, big>>

ButtonHome ==
  /\ homeBtn /\ path # <<>>
  /\ HomeEffect
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, snap, big>>

\* After-word Home and Back, with no button guard: Home at Home is allowed and does nothing.
GoHome ==
  /\ HomeEffect
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, snap, big>>

GoBack ==
  /\ BackEffect
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, snap, big>>

\* refresh(): remember grouping and the open board, then ask the server.
RefreshStart(i) ==
  /\ WithRefresh /\ ~docOn
  /\ ~snap[i].on
  /\ snap' = [snap EXCEPT ![i] = [on |-> TRUE, g |-> grp, p |-> Cur]]
  /\ last' = "refresh"
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, path, disk, big, page>>

\* The server sent a changed board for the board that was open when refresh() started.
RefreshOk(i) ==
  /\ snap[i].on
  /\ snap[i].p = Root \/ snap[i].p \in server
  /\ LET p == snap[i].p
         g2 == (grp \ Children(p, Ids)) \cup Children(p, server)
         np == Clamp(path, g2)
     IN /\ grp' = g2
        /\ diskGrp' = g2
        /\ snap' = [snap EXCEPT ![i] = Idle]
        /\ path' = np
        /\ disk' = np
        /\ page' = IF np # path THEN 0 ELSE page
        /\ last' = "refresh"
  /\ UNCHANGED <<docOn, homeBtn, server, big>>

RefreshUnchanged(i) ==
  /\ snap[i].on
  /\ snap' = [snap EXCEPT ![i] = Idle]
  /\ last' = "refresh"
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, path, disk, big, page>>

\* The fetch fails: nothing changes. (Before #153 refresh() put back the grouping it saw when it started,
\* which undid what a later refresh had applied.)
RefreshFail(i) ==
  /\ snap[i].on
  /\ snap' = [snap EXCEPT ![i] = Idle]
  /\ last' = "refresh"
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, path, disk, big, page>>

\* Someone else edits the server board (another device, the caregiver site).
ServerEdit(x) ==
  /\ WithRefresh /\ ~docOn
  /\ server' = IF x \in server THEN server \ {x} ELSE server \cup {x}
  /\ last' = "other"
  /\ UNCHANGED <<docOn, homeBtn, grp, diskGrp, path, disk, snap, big, page>>

\* deleteFolderAfterConfirm: the server delete worked, so drop it here and leave if inside it.
DeleteFolder(f) ==
  /\ ~docOn /\ f \in grp
  /\ server' = server \ {f}
  /\ grp' = grp \ {f}
  /\ diskGrp' = grp \ {f}
  /\ IF f \in Range(path) THEN SetPath(<<>>, "other") ELSE (UNCHANGED <<path, disk, page>> /\ last' = "other")
  /\ UNCHANGED <<docOn, homeBtn, snap, big>>

\* A page count changes (a button is hidden or added); the page control clamps the page.
ToggleBig(b) ==
  /\ WithPages /\ b \in Boards
  /\ big' = IF b \in big THEN big \ {b} ELSE big \cup {b}
  /\ page' = IF b = Cur /\ b \in big THEN 0 ELSE page
  /\ last' = "other"
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, path, disk, snap>>

NextPage ==
  /\ WithPages /\ page + 1 < Pages(big, Cur)
  /\ page' = page + 1
  /\ last' = "other"
  /\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, path, disk, snap, big>>

\* The grouping file is unreadable (set aside); the next launch starts with no folders.
CorruptGrouping ==
  /\ CanCorrupt
  /\ diskGrp # {}
  /\ diskGrp' = {}
  /\ last' = "other"
  /\ UNCHANGED <<docOn, homeBtn, server, grp, path, disk, snap, big, page>>

\* Quit and reopen: grouping and path come off disk, the path clamped against that grouping.
Relaunch ==
  /\ grp' = diskGrp
  /\ path' = Clamp(disk, diskGrp)
  /\ snap' = [i \in 1..2 |-> Idle]
  /\ page' = 0
  /\ last' = "relaunch"
  /\ UNCHANGED <<docOn, homeBtn, server, diskGrp, disk, big>>

Next ==
  \/ \E f \in Ids : OpenFolder(f)
  \/ \E f \in Ids : AfterWordOpen(f)
  \/ ButtonBack \/ ButtonHome \/ GoHome \/ GoBack
  \/ \E i \in 1..2 : RefreshStart(i)
  \/ \E i \in 1..2 : RefreshOk(i)
  \/ \E i \in 1..2 : RefreshUnchanged(i)
  \/ \E i \in 1..2 : RefreshFail(i)
  \/ \E x \in Ids : ServerEdit(x)
  \/ \E f \in Ids : DeleteFolder(f)
  \/ \E b \in Boards : ToggleBig(b)
  \/ NextPage
  \/ CorruptGrouping
  \/ Relaunch

Spec == Init /\ [][Next]_vars

\* For the small chart run only: what the chart can tell apart.
ChartView == <<path, disk, grp, diskGrp>>

(* ------------------------------- RULES ---------------------------------- *)

TypeOK ==
  /\ path \in Seq(Ids) /\ disk \in Seq(Ids)
  /\ Len(path) <= MaxPath
  /\ page \in 0..1

\* The open folder is on the loaded board (else the screen shows the root items while saying "folder").
CurrentFolderExists == path # <<>> => Exists(Cur)

\* Every stop on the way back exists.
PathAllExist == \A i \in 1..Len(path) : Exists(path[i])

\* Home gives the root board with an empty path.
HomeGivesRoot == last = "home" => path = <<>>

\* The imported home board is the root, never a stop in the path.
HomeBoardNeverInPath == docOn => DocHome \notin Range(path)

\* Opening the open board again never adds a stop.
NoAdjacentRepeat == \A i \in 2..Len(path) : path[i] # path[i - 1]

\* Not on the root board means Back is on and works.
BackAlwaysAvailable == path # <<>> => ENABLED ButtonBack

\* The page shown is a page the open board has.
PageInRange == page < Pages(big, Cur)

=============================================================================
