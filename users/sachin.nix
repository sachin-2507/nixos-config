# User definition for `sachin` (ASUS TUF Gaming A15 FA506QM).
# Keeps user password mutable in /etc/shadow while declaring groups, linger
# (so Monitor & Why On Earth user services start at boot without GUI login),
# and Git author identity.
{ ... }:
{
  users.users.sachin = {
    isNormalUser = true;
    description = "Sachin";
    extraGroups = [
      "wheel"
      "video"
      "input"
      "docker"
      "podman"
    ];
    linger = true;
    autoSubUidGidRange = true;
  };

  my.userGit.sachin = {
    userName = "Sachin";
    userEmail = "160025773+sachin-2507@users.noreply.github.com";
    signCommits = false;
  };
}
