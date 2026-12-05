# Remove the loop guard `guard playbackToken == token`: a replaced Speak keeps talking.
/^TaskStep(t) ==/,/^$/{
  /^  \/\\ t.gen = token$/d
}
