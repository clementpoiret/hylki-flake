{ pkgs, hylki }:

pkgs.testers.runNixOSTest {
  name = "hylki-runtime";
  enableOCR = true;
  # Hosted runners can fall back to software emulation.
  requiredFeatures.kvm = false;

  nodes.machine =
    { lib, ... }:
    {
      virtualisation = {
        memorySize = 2048;
        cores = 2;
        restrictNetwork = true;
        useNixStoreImage = true;
        sharedDirectories = lib.mkForce { };
      };

      nix.enable = false;
      i18n.defaultLocale = "en_GB.UTF-8";
      time.timeZone = "UTC";
      users.users.hylki = {
        isNormalUser = true;
        uid = 1000;
      };

      services.displayManager = {
        autoLogin = {
          enable = true;
          user = "hylki";
        };
        defaultSession = "none+icewm";
      };
      services.xserver = {
        enable = true;
        windowManager.icewm.enable = true;
        displayManager.lightdm.enable = true;
        displayManager.sessionCommands = ''
          config="$HOME/.config/hylki"
          calendars="$HOME/.local/share/hylki/calendars"
          mkdir -p "$config" "$calendars"

          # Skip account setup in the empty test profile.
          printf 'wizard_completed = true\n' > "$config/state.toml"
          printf 'view = "agenda"\n' > "$config/calendar.toml"
          cat > "$calendars/calendars.toml" <<'EOF'
          [[calendar]]
          uid = "fixture"
          name = "Local fixture"
          color = "#3584e4"
          EOF
          today=$(date -u +%Y%m%d)
          cat > "$calendars/fixture.ics" <<EOF
          BEGIN:VCALENDAR
          VERSION:2.0
          PRODID:-//hylki-flake//Runtime check//EN
          BEGIN:VEVENT
          UID:packaging-test@example.invalid
          DTSTAMP:''${today}T000000Z
          DTSTART;TZID=Asia/Kolkata:''${today}T145500
          DTEND;TZID=Asia/Kolkata:''${today}T152500
          SUMMARY:Packaging Time Check
          END:VEVENT
          END:VCALENDAR
          EOF

          # Exercise the package's fallback instead of the NixOS session's TZDIR.
          env -u TZDIR TZ=UTC0 ${lib.getExe hylki} --calendar > "$HOME/hylki.log" 2>&1 &
        '';
      };
    };

  testScript = ''
    from datetime import timedelta

    timeout = timedelta(minutes=3)
    machine.start()
    machine.wait_for_x(timeout)

    with subtest("The ELF loader can resolve the repackaged binary"):
        binary = "${hylki}/bin/.hylki-wrapped"
        loader = machine.succeed(
            f"runuser -u hylki -- ${pkgs.patchelf}/bin/patchelf --print-interpreter {binary}"
        ).strip()
        machine.succeed(f"runuser -u hylki -- env -i {loader} --list {binary}")

    try:
        with subtest("The named calendar time zone is converted to UTC"):
            # 14:55 in Kolkata is 09:25 UTC; a missing zone would leave it at 14:55.
            machine.wait_for_text(r"\b09:25\s*[-–—]\s*09:55\s+Packaging Time Check\b", timeout)

        with subtest("The wrapped app renders an HTML message"):
            machine.succeed(
                "runuser -u hylki -- env DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/1000 "
                "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
                "${pkgs.lib.getExe hylki} ${./message.eml}"
            )
            machine.wait_for_text("Packaging Smoke Test Body", timeout)
            machine.wait_until_succeeds("pgrep -u hylki -f '/WebKitWebProcess'", timeout)
    finally:
        _, output = machine.execute("runuser -u hylki -- timeout 5 tail -n 100 /home/hylki/hylki.log")
        machine.log(output)
        machine.screenshot("hylki")
  '';
}
