export const title = "Hope's Voice: opening the app and loading the board";
export const state = (v) => {
  if (v.phase === "off") return "App closed";
  if (v.phase === "ready" && v.words === "none") return "Ready, empty board";
  if (v.phase === "ready") return `Ready: ${v.words} words`;
  if (v.importing === "copying") return "Importing a board";
  return `Loading (${v.words})`;
};
export const group = (v) => v.phase;
export const colors = { off: "tan", loading: "orange", booted: "orange", ready: "teal" };
export const step = (action) => {
  switch (action) {
    case "Launch": return "open the app";
    case "Bootstrap": return "first load";
    case "Refresh": return "fetch the board";
    case "KillAndReopen": return "quit and reopen";
    case "ImportStart": return "start an import";
    case "ImportApply": return "import finishes";
    case "ImportFail": return "import stops";
    default: return null;
  }
};
