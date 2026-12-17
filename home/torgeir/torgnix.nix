{
  dotfiles,
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

let
  # reaper finds pipewire's libjack through pw-jack, not a global LD_LIBRARY_PATH
  reaper = pkgs.symlinkJoin {
    name = "reaper-pw-jack";
    paths = [
      (pkgs.writeShellScriptBin "reaper" ''
        exec ${pkgs.pipewire.jack}/bin/pw-jack ${pkgs.reaper}/bin/reaper "$@"
      '')
      pkgs.reaper
    ];
  };
in
{

  imports = [
    ../common/audio-production.nix
    ../common/cradle-hub.nix
    ../common/file-manager.nix
    ../common/firefox-max-volume.nix
    ../common/fonts.nix
    ../common/gaming.nix
    ../common/sway.nix
    ../common/mail.nix
    ../common/gtk.nix
    ../common/mime-types.nix
    ../common/mpd.nix
    ../common/ollama.nix
    (inputs.nix-home-manager + "/modules")
    inputs.nix-home-manager.homeManagerModules.emacs

    inputs.m3ta-nixpkgs.homeManagerModules.default
  ];

  cli.stt-ptt = {
    enable = true;
    whisperPackage = pkgs.whisper-cpp-vulkan;
    model = "ggml-large-v3-turbo";
  };

  programs.t-emacs.enable = true;
  programs.t-nvim.enable = true;
  programs.t-gpg.enable = true;
  programs.t-terminal.alacritty.enable = true;
  programs.t-terminal.ghostty.enable = true;
  programs.t-terminal.ghostty.package = pkgs.ghostty;
  programs.t-zoxide.enable = true;
  programs.t-git.enable = true;
  programs.t-shell-tooling.enable = true;
  programs.t-tmux.enable = true;
  programs.t-zellij.enable = true;
  programs.t-sway = {
    enable = true;
    statusCommand = "${pkgs.i3status-rust}/bin/i3status-rs";
    extraConfig =
      let
        mod = "Mod4";
        term = "alacritty";
        status_term_font_size = "'font.size=10'";
      in
      ''

        default_border pixel 5
        default_floating_border normal
        # magenta edge, indicator in sway's blue (matches the bar)
        client.focused #ed88a5 #ed88a5 #1e1e2e #2e9ef4 #ed88a5

        output DP-2 {
          bg ~/.config/bg.jpg fill
          position 0,0
          transform 0

          # 2023-05-01: freesync still flickers on the
          # 'Samsung Electric Company C32HG7x H4ZM800200'
          #adaptive_sync on
          adaptive_sync off

          #mode 1920x1080@120Hz
          #mode 2560x1440@99.946Hz
          mode 2560x1440@143.998Hz
        }
        output DP-1 {
          # torgeir: this is buggy with sway, sept 2022
          # torgeir: still not ok, 2023-01
          # torgeir: still not ok, 2023-08
          #position 2560,-1150
          #position 0,0
          bg ~/.config/bg.jpg fill
          transform 270
          mode 2560x1440@59.951Hz
        }
        workspace 1 output DP-2
        workspace 2 output DP-2
        workspace 3 output DP-2
        workspace 4 output DP-2
        workspace 5 output DP-2
        workspace  6 output DP-1
        workspace  7 output DP-1
        workspace  8 output DP-1
        workspace  9 output DP-1
        workspace 10 output DP-1

        # Window classes (swaymsg -t get_tree | rg class)
        # Lookup windows: https://gist.github.com/dshoreman/278091a17c08e30c46c7e7988b7c2f7d
        # What goes where

        for_window [title="Picture-in-Picture"] floating disable; sticky enable; move window to workspace number 9; resize set height 1600px; gaps horizontal 0; workspace 9; 
        #border none; resize set width 720px; move position 600px 2000px;

        # 1Password main window lives on 10; prompts (ssh approval, unlock) float
        # about 4/5 to the right, at the same height as when centred
        for_window [app_id="com.onepassword.OnePassword" title=".+ — 1Password$"] move window to workspace number 10
        for_window [app_id="com.onepassword.OnePassword" floating] move position 72 ppt 38 ppt

        for_window [app_id="emacs"] 2
        assign [app_id="org.rncbc.qpwgraph"] 4

        assign [class="REAPER"] 3

        for_window [class="REAPER" title="Mixer"] floating disable; move window to workspace number 3; layout splitv; resize set height 30 ppt
        for_window [class="REAPER"] floating disable
        for_window [class="REAPER" window_type="dialog"] floating enable
        for_window [class="REAPER" title="REAPER Query"] floating enable
        for_window [class="REAPER" title="REAPER \(loading\)"] floating enable
        for_window [class="REAPER" title="REAPER \(initializing\)"] floating enable
        for_window [class="REAPER" title="Project Load Warning"] floating enable
        for_window [class="REAPER" title="^Save.*"] floating enable
        for_window [class="REAPER" title="^Routing.*"] floating enable
        for_window [class="REAPER" title="^Build.*"] floating enable
        for_window [class="REAPER" title="^Controls.*"] floating enable
        for_window [class="REAPER" title="^Choose.*"] floating enable
        for_window [class="REAPER" title="^Import.*"] floating enable
        for_window [class="REAPER" title="FX"] floating enable
        for_window [class="REAPER" title="^LV2.*"] floating enable
        for_window [class="REAPER" title=".*JS.*"] floating enable
        for_window [class="REAPER" title="^.*VST.*"] floating enable
        for_window [class="REAPER" title="^.*VST.*Matt.*"] floating disable; move window to workspace number 9
        for_window [class="REAPER" title="^.*VST: Helix.*"] floating disable; move window to workspace number 9
        for_window [class="REAPER" title="^.*.*Qsampler.*"] floating disable; move window to workspace number 9
        for_window [class="REAPER" title="^.*VST.*Kontakt.*"] floating disable; move window to workspace number 9
        for_window [class="REAPER" title="^.*VST.*Surge XT.*"] floating disable; move window to workspace number 9
        for_window [class="REAPER" title="^.*VST.*Loki Bass.*"] floating disable; move window to workspace number 9
        for_window [class="REAPER" title="Helix Native"] floating enable

        assign [title="term-journalctl"] 6
        assign [title="^CoreCtrl"] 6
        for_window [title="term-journalctl"] resize set height 1560px
        for_window [title="CoreCtrl"] resize set height 1000px

        assign [app_id="net.nokyan.Resources"] 7
        assign [title="term-top"] 7
        for_window [title="Resources"] resize set height 1660px
        for_window [title="term-top"] resize set height 900px

        ##
        ## gaming
        ##
        assign [class="steam"] 5
        assign [class="steam_app.*"] 5
        # assign [instance="steam"] 5
        # assign [title=".*[sS]team.*"] 5
        for_window [class="^steam_app.*"] move window to workspace number 5
        for_window [class="steam_app.*"] fullscreen enable
        for_window [class="steam_app.*"] inhibit_idle focus

        assign [title="^DCS.*"] 5
        assign [title="^Digital Combat Simulator.*"] 5

        assign [title="^opentrack.*"] 6
        assign [title="^Mapping.*"] 6
        assign [title="^Options.*"] 6
        for_window [app_id="opentrack"] floating enable
        for_window [app_id="qv4l2"] floating enable
        for_window [title="^V4L2"] floating enable
        for_window [title="^opentrack.*"] fullscreen disable; floating enable; move window to workspace number 6
        for_window [title="^Mapping.*"] fullscreen disable; floating enable; move window to workspace number 6
        for_window [title="^Options.*"] fullscreen disable; floating enable; move window to workspace number 6

        # FH5: move the black window off screen
        # FH5: keep the one with the game
        assign [class="steam_app_1551360"] 2
        assign [title="Forza Horizon 5"] 1
        for_window [class="steam_app_1551360"] move window to workspace number 2
        for_window [title="Forza Horizon 5"] move window to workspace number 1

        for_window [title="EFB"] move window to workspace number 9; resize set height 405px; resize set width 320px; move position 800px 2000px
        assign [app_id="1password"] 10
        for_window [app_id="1password" floating="auto_off"] move window to workspace number 10

        gaps outer 0
        workspace 1 gaps horizontal 200
        for_window [app_id="(firefox)"] gaps horizontal 200
        workspace 2 gaps horizontal 0
        for_window [app_id="(emacs)"] gaps horizontal 0
        workspace 3 gaps outer 0
        workspace 4 gaps outer 0
        workspace 5 gaps horizontal 350
        workspace 6 gaps outer 0
        workspace 7 gaps outer 0
        workspace 8 gaps outer 0
        workspace 9 gaps outer 0
        workspace 10 gaps outer 0
        smart_gaps inverse_outer

        assign [class="Signal"] 8
        assign [app_id="Slack"] 8
        assign [title="Spotify Premium"] 8

        # https://github.com/signalapp/Signal-Desktop/issues/5719
        #for_window [app_id="signal"] floating enable
        #assign [app_id="signal*"] 6
        #exec "signal-desktop --ozone-platform=wayland"

        # make systemd and dbus know were under wayland
        exec "systemctl --user import-environment DISPLAY WAYLAND_DISPLAY SWAYSOCK"
        exec "hash dbus-update-activation-environment 2>/dev/null && dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY SWAYSOCK";

        workspace 6
        exec "${term} --title=term-journalctl --option=${status_term_font_size} -e journalctl -f"
        # qt5 corectrl gets no tray icon with the gtk3 platform theme, swaybar shows a sad face
        exec "env -u QT_QPA_PLATFORMTHEME corectrl"

        workspace 7
        exec "${term} --title=term-top --option=${status_term_font_size} -e btop"
        exec 'resources'

        workspace 8
        exec dropbox

        exec qpwgraph -stylesheet ~/.config/dotfiles/config/qpwgraph/style.qss ~/graph-setup.qpwgraph
        exec $browser

        workspace 2
        exec emacs ~/nixos-config/hosts/torgnix/configuration.nix

        workspace 8
        exec spotify

        workspace 2

        # record when held
        bindsym --no-repeat ${mod}+Backspace exec stt-ptt start
        bindsym --release ${mod}+Backspace exec stt-ptt stop, exec notify-send Recording... Done

        # workspaces with mouse
        bindsym --whole-window Shift+button4 workspace prev
        bindsym --whole-window Shift+button5 workspace next
      '';

    # what button is pressed?
    # nix-shell -p wev --run wev
  };
  programs.t-firefox = {
    enable = true;
    package = pkgs.firefox-bin;
    #package = pkgs.firefox-devedition-bin;
    legacyExtensions = false;
    configPath = "${config.xdg.configHome}/mozilla/firefox";
  };
  # torgnix only, on top of the extensions from t-firefox, built the same way
  programs.firefox.profiles.torgeir.extensions.packages = [
    (pkgs.stdenv.mkDerivation rec {
      pname = "readeck";
      version = "2.6.3";
      id = "readeck@readeck.com";
      src = pkgs.fetchurl {
        url = "https://addons.mozilla.org/firefox/downloads/file/4751337/readeck-${version}.xpi";
        hash = "sha256-1fmxolhWEzBI/wqW99K1q+C+s86JCmGuGmT4qysPrK8=";
      };
      preferLocalBuild = true;
      buildCommand = ''
        dst="$out/share/mozilla/extensions/{ec8030f7-c20a-464f-9b0e-13a3a9e97384}"
        mkdir -p "$dst"
        install -v -m644 "$src" "$dst/${id}.xpi"
      '';
    })
  ];

  # find package paths with nix-env -qaP <pkg>
  #   nix-env -qaP nodejs
  #   nix-shell -p nodejs_20 --run "node -e 'console.log(42);'"
  # the same name is used here
  home.packages =
    with pkgs;
    [

      resources

      # tools
      killall

      # images
      imagemagick
      gnuplot
      exiftool

      #https://nixos.wiki/wiki/Samba

      # formats
      flac

      # video
      mpv

      signal-desktop
      spotify
      slack
      dropbox

      # sound
      pavucontrol
      qpwgraph

      # RPI imager does not seem to work any longer from nixpkgs
      # sudo -EH rpi-imager
      #pkgs.stable.rpi-imager
      #
      # This works better
      #nix-shell -p appimage-run --run "wget https://downloads.raspberrypi.org/imager/imager_latest_amd64.AppImage; chmod +x imager_latest_amd64.AppImage; appimage-run imager_latest_amd64.AppImage; rm imager_latest_amd64.AppImage"
      #
      # Actually, this works again. Yes it uses sudo - life is too short
      # nix-shell -p rpi-imager --run "sudo -EH rpi-imager"

      claude-code
    ]
    ++ [
      # vst/audio-production
      reaper
      dxvk_2
      # see overlay.nix
      wine
      winetricks
      yabridge
      yabridgectl
    ];

  # this puts files in the needed locations, but does however not make them
  # editable allows interop with torgeir/dotfiles.git without moving all this
  # configuration to .nix files
  home.file = {
    ".local/bin/reaper-low-latency".source = pkgs.writeShellScript "launch-reaper-low-latency" ''
      # make firefox play nice, not to hinder realtime audio
      pgrep -f -w firefox | xargs renice --relative 5 {}
      pw-metadata -n settings 0 clock.force-quantum 144
      PIPEWIRE_QUANTUM=144/48000 ${reaper}/bin/reaper
    '';

    ".local/bin/sway-refresh-displays".source = pkgs.writeShellScript "sway-refresh-displays" ''
      swaymsg "output * dpms off"
      sleep 2
      swaymsg "output * dpms on"
    '';

    ".config/dotfiles".source = dotfiles;

    "bg.jpg".source = dotfiles + "/bg.jpg";

    ".local/bin/yazi".source = pkgs.writeShellScript "yazi" ''
      dir=$(mktemp -d)
      cp ${dotfiles}/config/yazi/yazi.toml "$dir/"
      cp ${dotfiles}/config/yazi/keymap.toml "$dir/"
      cp ${dotfiles}/config/yazi/theme-dark.toml "$dir/theme.toml"
      YAZI_CONFIG_HOME="$dir" ${pkgs.yazi}/bin/yazi "$@"
      rm -rf "$dir"
    '';

    ".config/corectrl/corectrl.ini".source = dotfiles + "/config/corectrl/corectrl.ini";
  };

  home.stateVersion = "23.11";

}
