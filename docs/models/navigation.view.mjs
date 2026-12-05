// In vars a TLA+ sequence is an object keyed from 1; a set is an array.
const depth = (v) => Object.keys(v.path).length;
const open = (v) => v.path[depth(v)];

export const title = "Hope's Voice: Home, folders and Back";

export const state = (v) => {
  if (depth(v) === 0) return "Home board";
  if (!v.docOn && !v.grp.includes(open(v))) return "In a folder that is gone";
  return depth(v) === 1 ? "In a folder" : "In a folder inside a folder";
};

export const group = (v) => (depth(v) === 0 ? "home" : "folder");
export const colors = { home: "teal", folder: "blue" };

export const step = (action) => {
  switch (action) {
    case "OpenFolder": return "you tap a folder";
    case "AfterWordOpen": return "a word jumps to a folder";
    case "ButtonBack": return "you press Back";
    case "GoBack": return "a word jumps Back";
    case "ButtonHome": return "you press Home";
    case "GoHome": return "a word jumps Home";
    case "DeleteFolder": return "the open folder is deleted";
    case "Relaunch": return "you reopen the app";
    default: return null; // corrupt file: not something you see
  }
};
