# Before #152: with no folders, the saved path was kept whatever the reason.
s/^Clamp(p, g) == IF g = {} \/\\ docOn THEN p/Clamp(p, g) == IF g = {} THEN p/
