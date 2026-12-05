export const title = "Hope's Voice: sentence strip and speech";
export const state = (v) => {
  const n = Object.keys(v.strip).length;
  const speaking = v.tasks.length > 0;
  return `${n === 0 ? "Empty strip" : n + " word" + (n > 1 ? "s" : "") + " in the strip"}${speaking ? ", speaking" : ""}`;
};
export const group = (v) => (v.tasks.length > 0 ? "speaking" : "quiet");
export const colors = { quiet: "teal", speaking: "orange" };
export const step = (action) => {
  switch (action) {
    case "TapWord": return "tap a word";
    case "Backspace": return "delete a word";
    case "Clear": return "clear the strip";
    case "SpeakStrip": return "tap Speak";
    case "Stop": return "tap Stop";
    default: return null;
  }
};
