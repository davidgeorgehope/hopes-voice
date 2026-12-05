# Before #153: a failed refresh() put back the grouping it saw when it started.
/^RefreshFail(i) ==/,/^$/{
  s/  \/\\ UNCHANGED <<docOn, homeBtn, server, grp, diskGrp, path, disk, big, page>>/  \/\\ grp' = snap[i].g\
  \/\\ UNCHANGED <<docOn, homeBtn, server, diskGrp, path, disk, big, page>>/
}
