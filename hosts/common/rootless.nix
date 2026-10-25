# Run one oci-container rootless, as a user of its own, so containers
# can't touch each other's files or processes.
#
#   imports = [ (import ../../../common/rootless.nix "hello" 0) ];
#
# n is unique per container and never reused, all the ids come from it -
# a clash fails the build, as nixos requires unique uids:
#
# - user and group rootless-<name>, uid and gid 1100 + n
# - container uid 0 -> host uid 1100 + n
# - container uid N -> host uid 2000000000 + n * 65536 + N - 1
#
# the subordinate ids are pinned, so files the container writes to disk
# keep their owners across reinstalls. nixos allocates its automatic
# ranges from 100000 up to ~1.9e9, so stay above that.
name: n:
{ ... }:
let
  user = "rootless-${name}";
  id = 1100 + n;
  subId = 2000000000 + n * 65536;
in
{
  users.groups.${user}.gid = id;

  users.users.${user} = {
    isSystemUser = true;
    uid = id;
    group = user;
    home = "/var/lib/${user}";
    createHome = true;
    # start the user's systemd instance at boot, without a login
    linger = true;
    subUidRanges = [
      {
        startUid = subId;
        count = 65536;
      }
    ];
    subGidRanges = [
      {
        startGid = subId;
        count = 65536;
      }
    ];
  };

  virtualisation.oci-containers.containers.${name}.podman.user = user;
}
