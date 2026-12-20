{
  config,
  lib,
  pkgs,
  ...
}:

let
  # thunar hands the action the folder itself when you right click a
  # folder or the empty space, and a file when you right click a file,
  # so the new folder goes into that folder, or next to that file
  createFolderHere = pkgs.writeShellScript "create-folder-here" ''
    set -eu
    if [ -d "$1" ]; then
      dir="$1"
    else
      dir="$(dirname -- "$1")"
    fi
    name="New Folder"
    n=2
    while [ -e "$dir/$name" ]; do
      name="New Folder $n"
      n=$((n + 1))
    done
    mkdir -- "$dir/$name"
  '';
in
{

  xdg.configFile = {

    # thunar
    "Thunar/accels.scm".text = ''
      (gtk_accel_path "<Actions>/ThunarWindow/open-parent" "Backspace")
      (gtk_accel_path "<Actions>/ThunarWindow/open-parent" "<Alt>Up")
      (gtk_accel_path "<Actions>/ThunarActionManager/open" "<Alt>Down")
    '';

    "Thunar/uca.xml".text = ''
      <?xml version="1.0" encoding="UTF-8"?>
      <actions>
      <action>
        <icon>utilities-terminal</icon>
        <name>Emacs here</name>
        <submenu></submenu>
        <unique-id>1698005278620488-1</unique-id>
        <command>sh -c 'emacsclient -n "$1" &amp;&amp; swaymsg "[app_id=emacs] focus"' sh %f</command>
        <description>Emacs here</description>
        <range></range>
        <patterns>*</patterns>
        <startup-notify/>
        <directories/>
        <audio-files/>
        <image-files/>
        <other-files/>
        <text-files/>
        <video-files/>
      </action>
      <action>
        <icon>utilities-terminal</icon>
        <name>Terminal here</name>
        <submenu></submenu>
        <unique-id>1698005278620489-1</unique-id>
        <command>alacritty --working-directory %f</command>
        <description>Terminal here</description>
        <range></range>
        <patterns>*</patterns>
        <startup-notify/>
        <directories/>
      </action>
      <action>
        <icon>folder</icon>
        <name>Create folder here</name>
        <submenu></submenu>
        <unique-id>1758474871726653-1</unique-id>
        <command>${createFolderHere} %f</command>
        <description></description>
        <range>*</range>
        <patterns>*</patterns>
        <directories/>
        <audio-files/>
        <image-files/>
        <other-files/>
        <text-files/>
        <video-files/>
      </action>
      <action>
        <icon>edit-copy</icon>
        <name>Copy path</name>
        <submenu></submenu>
        <unique-id>1797760000000000-1</unique-id>
        <command>${pkgs.wl-clipboard}/bin/wl-copy -n %f</command>
        <description>Copy the full path to the clipboard</description>
        <range>*</range>
        <patterns>*</patterns>
        <directories/>
        <audio-files/>
        <image-files/>
        <other-files/>
        <text-files/>
        <video-files/>
      </action>
      </actions>
    '';

  };
}
