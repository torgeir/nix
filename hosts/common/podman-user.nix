{ ... }:
{
  # unprivileged user for rootless podman containers, see
  # virtualisation.oci-containers.containers.<name>.podman.user
  #
  # not named podman, the podman group owns the root podman socket
  users.groups.podman-rootless.gid = 1010;

  users.users.podman-rootless = {
    isNormalUser = true;
    uid = 1010;
    group = "podman-rootless";
    home = "/var/lib/podman-rootless";
    createHome = true;
    # start the user's systemd instance at boot, without a login
    linger = true;

    # pinned subordinate ids, so files containers write to disk keep their
    # owners across reinstalls. auto ranges depend on user order, and are
    # allocated from 100000 up to ~1.9e9, so stay above that.
    #
    # container uid 0 -> host uid 1010 (podman-rootless)
    # container uid N -> host uid 2000000000 + N - 1
    autoSubUidGidRange = false;
    subUidRanges = [
      {
        startUid = 2000000000;
        count = 65536;
      }
    ];
    subGidRanges = [
      {
        startGid = 2000000000;
        count = 65536;
      }
    ];
  };
}
