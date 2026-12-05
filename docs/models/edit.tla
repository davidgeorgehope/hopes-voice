------------------------------- MODULE edit -------------------------------
(***************************************************************************
Edit mode and use mode (kid mode) for Hope's Voice.

Real code this models (ios/BestWishes/BestWishes):
  CaregiverMode.isCaregiver / isEditing        caregiver, editing
  CaregiverMode.requestUnlock / submitPIN / cancelPIN   HoldToEdit / SubmitPIN / CancelPIN  (pinPad = a PIN pad is showing)
  CaregiverMode.enterEdit() / exitEdit()        Edit / Done
  CaregiverMode.lock() with ContentView.lockEditing()   Lock (the Lock button) and AutoLock (the 5-second timer or returning to the app)
  ContentView @State showingSettings, showingProfiles, editorDraft, showingHidden, isSelecting   ui (the caregiver-only things on screen)
  ContentView .onChange(of: mode.isEditing)     Done clears the selection
  CaregiverMode.shouldAutoLock                  idle (no touch for the auto-lock time)

Abstracted away: what the PIN is, failed-attempt counting, the kid-mode extras (keyboard, phrases, history), what each
edit does to the board, the editor's fields, sync pausing while editing, and the launch-argument hooks. The real
lockEditing() used to clear the selection, editor, hidden list and PIN pad but not the Settings or Profiles sheets
(issue #155); it now closes those too, and Lock below clears every screen.
***************************************************************************)
EXTENDS FiniteSets

VARIABLES
  caregiver,  \* CaregiverMode.isCaregiver (saved across launches)
  editing,    \* CaregiverMode.isEditing
  pinPad,     \* the unlock PIN pad is showing
  hasPIN,     \* a PIN is set
  autoOn,     \* an auto-lock time is set
  idle,       \* no touch for longer than the auto-lock time
  ui          \* caregiver-only screens and states currently open

vars == <<caregiver, editing, pinPad, hasPIN, autoOn, idle, ui>>

CaregiverUI == {"settings", "profiles", "editor", "hidden", "select"}
\* Sheets that cover the board: nothing behind them can be pressed while they are up (only the timer reaches past them).
Modal == {"settings", "profiles", "editor"}
OnBoard == ui \cap Modal = {}

Init ==
  /\ caregiver \in BOOLEAN
  /\ editing = FALSE
  /\ pinPad = FALSE
  /\ hasPIN \in BOOLEAN
  /\ autoOn \in BOOLEAN
  /\ idle = FALSE
  /\ ui = {}

Touch == idle' = FALSE

\* Hold-to-edit or the Edit button: unlock (asking for the PIN first if one is set) and go into Edit.
HoldToEdit ==
  /\ ~pinPad /\ OnBoard
  /\ IF caregiver
       THEN /\ editing' = TRUE /\ UNCHANGED <<caregiver, pinPad>>
       ELSE IF hasPIN
              THEN /\ pinPad' = TRUE /\ UNCHANGED <<caregiver, editing>>
              ELSE /\ caregiver' = TRUE /\ editing' = TRUE /\ UNCHANGED pinPad
  /\ Touch
  /\ UNCHANGED <<hasPIN, autoOn, ui>>

SubmitPIN ==
  /\ pinPad
  /\ caregiver' = TRUE /\ editing' = TRUE /\ pinPad' = FALSE
  /\ Touch
  /\ UNCHANGED <<hasPIN, autoOn, ui>>

CancelPIN ==
  /\ pinPad /\ pinPad' = FALSE
  /\ UNCHANGED <<caregiver, editing, hasPIN, autoOn, idle, ui>>

\* Done: leave Edit. The selection goes with it (the onChange on isEditing).
Done ==
  /\ editing /\ OnBoard
  /\ editing' = FALSE
  /\ ui' = ui \ {"select"}
  /\ Touch
  /\ UNCHANGED <<caregiver, pinPad, hasPIN, autoOn>>

\* lockEditing(): clears what the view holds (every caregiver screen, since #155), then mode.lock().
Lock ==
  /\ caregiver
  /\ caregiver' = FALSE /\ editing' = FALSE /\ pinPad' = FALSE
  /\ ui' = {}
  /\ idle' = FALSE
  /\ UNCHANGED <<hasPIN, autoOn>>

AutoLock ==
  /\ caregiver /\ autoOn /\ idle
  /\ Lock

LockButton == OnBoard /\ Lock

TimerExpires ==
  /\ autoOn /\ ~idle
  /\ idle' = TRUE
  /\ UNCHANGED <<caregiver, editing, pinPad, hasPIN, autoOn, ui>>

Open(s) ==
  /\ s \in CaregiverUI
  /\ caregiver /\ OnBoard
  /\ IF s \in {"editor", "select"} THEN editing ELSE TRUE
  /\ ui' = ui \cup {s}
  /\ Touch
  /\ UNCHANGED <<caregiver, editing, pinPad, hasPIN, autoOn>>

Close(s) ==
  /\ s \in ui
  /\ ui' = ui \ {s}
  /\ Touch
  /\ UNCHANGED <<caregiver, editing, pinPad, hasPIN, autoOn>>

\* Quit and reopen: caregiver stays unlocked (it is saved), editing and every screen start closed.
Relaunch ==
  /\ editing' = FALSE /\ pinPad' = FALSE /\ ui' = {} /\ idle' = FALSE
  /\ UNCHANGED <<caregiver, hasPIN, autoOn>>

Next ==
  \/ HoldToEdit \/ SubmitPIN \/ CancelPIN \/ Done \/ LockButton \/ AutoLock \/ TimerExpires \/ Relaunch
  \/ \E s \in CaregiverUI : Open(s) \/ Close(s)

Spec == Init /\ [][Next]_vars

(* ------------------------------- RULES ---------------------------------- *)

\* Edit is only ever on while caregiver tools are unlocked.
EditingImpliesCaregiver == editing => caregiver

\* Use mode never shows an edit or caregiver-only screen.
NoCaregiverUIInUseMode == ~caregiver => ui = {}

\* Selecting many buttons only happens inside Edit, so a tap in use mode always speaks.
SelectOnlyWhileEditing == "select" \in ui => editing

\* The unlock PIN pad only shows while locked.
PinPadOnlyWhileLocked == pinPad => ~caregiver

\* The editor only shows inside Edit.
EditorOnlyWhileEditing == "editor" \in ui => editing

\* For the chart only: which screens are up, not how we got there.
ChartView == <<caregiver, editing, pinPad, ui>>

=============================================================================
