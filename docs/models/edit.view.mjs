export const title = "Hope's Voice: edit and use";
const caregiverScreens = (v) => v.ui.filter((s) => s !== "select");
export const state = (v) => {
  if (!v.caregiver) return v.pinPad ? "Asking for the PIN" : "Use mode";
  if (v.ui.includes("settings")) return "Settings open";
  if (v.ui.includes("profiles")) return "Profiles open";
  if (v.ui.includes("editor")) return "Editing a word";
  return v.editing ? "Edit mode" : "Unlocked, not editing";
};
export const group = (v) => (v.caregiver ? "caregiver" : "kid");
export const colors = { kid: "teal", caregiver: "orange" };
export const step = (action) => {
  switch (action) {
    case "HoldToEdit": return "hold to edit";
    case "SubmitPIN": return "enter the PIN";
    case "CancelPIN": return "cancel the PIN";
    case "Done": return "press Done";
    case "LockButton": return "press Lock";
    case "AutoLock": return "auto-lock fires";
    case "Open": return "open a caregiver screen";
    case "Close": return "close a caregiver screen";
    default: return null;
  }
};
