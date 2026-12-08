{ pkgs, hylki }:

pkgs.testers.runNixOSTest {
  name = "hylki-runtime";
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
      hardware.graphics.enable = true;
      i18n.defaultLocale = "en_GB.UTF-8";
      time.timeZone = "UTC";
      users.users.hylki = {
        isNormalUser = true;
        uid = 1000;
      };

      # The ARM runner did not expose a QEMU scanout. Capture the X framebuffer
      # inside the guest so the assertions do not depend on a virtual GPU.
      systemd.services."hylki-test@" = {
        serviceConfig = {
          User = "hylki";
          RuntimeDirectory = "hylki-test";
          RuntimeDirectoryMode = "0700";
        };
        environment = {
          XDG_RUNTIME_DIR = "/run/hylki-test";
          GSK_RENDERER = "cairo";
        };
        scriptArgs = "%i";
        script = ''
          exec ${lib.getExe pkgs.xvfb-run} -n 99 -f /run/hylki-test/Xauthority \
            -s '-screen 0 1280x900x24 -nolisten tcp -s 0' \
            ${pkgs.dbus}/bin/dbus-run-session --dbus-daemon=${pkgs.dbus}/bin/dbus-daemon \
            -- ${pkgs.writeShellScript "hylki-test-session" ''
              set -eu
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

              ${pkgs.icewm}/bin/icewm &
              if [ "$1" = mail ]; then
                exec ${lib.getExe hylki} ${./message.eml}
              fi
              # Exercise the package's fallback instead of the NixOS session's TZDIR.
              exec env -u TZDIR TZ=UTC0 ${lib.getExe hylki} --calendar
            ''} "$1"
        '';
      };
    };

  testScript = ''
    from datetime import timedelta
    import re

    timeout = timedelta(minutes=5)
    test_user = "runuser -u hylki --"
    x_env = "env DISPLAY=:99 XAUTHORITY=/run/hylki-test/Xauthority"

    def wait_for_text(unit, pattern, window="-root"):
        def matches(last_try):
            machine.succeed(f"systemctl is-active --quiet {unit}")
            status, text = machine.execute(
                f"{test_user} {x_env} timeout 20 bash -o pipefail -c '"
                f"${pkgs.xwd}/bin/xwd -silent {window} | "
                "${pkgs.netpbm}/bin/xwdtopnm | "
                "${pkgs.imagemagick}/bin/magick pnm:- -resize 200% -colorspace Gray -threshold 80% png:- | "
                "OMP_THREAD_LIMIT=1 ${
                  pkgs.tesseract4.override { enableLanguages = [ "eng" ]; }
                }/bin/tesseract stdin stdout --psm 11 -c debug_file=/dev/null'"
            )
            if last_try:
                machine.log(f"Last guest OCR result (exit {status}): {text!r}")
            return status == 0 and re.search(pattern, text) is not None

        with machine.nested(f"waiting for {pattern} on the guest display"):
            retry(matches, timeout)

    machine.start()
    machine.wait_for_unit("multi-user.target")

    with subtest("The ELF loader can resolve the repackaged binary"):
        binary = "${hylki}/bin/.hylki-wrapped"
        loader = machine.succeed(
            f"{test_user} ${pkgs.patchelf}/bin/patchelf --print-interpreter {binary}"
        ).strip()
        machine.succeed(f"{test_user} env -i {loader} --list {binary}")

    try:
        with subtest("The named calendar time zone is converted to UTC"):
            machine.systemctl("start hylki-test@calendar.service")
            # 14:55 in Kolkata is 09:25 UTC; a missing zone would leave it at 14:55.
            wait_for_text("hylki-test@calendar.service", r"\b09:25\s*[-–—]\s*09:55\s+Packaging Time Check\b")
            machine.systemctl("stop hylki-test@calendar.service")

        with subtest("The wrapped app renders an HTML message"):
            machine.systemctl("start hylki-test@mail.service")
            # Capture the reader window directly so desktop focus is irrelevant.
            reader = machine.wait_until_succeeds(
                f"{test_user} {x_env} ${pkgs.xdotool}/bin/xdotool "
                "search --onlyvisible --limit 1 --name 'Offline mail fixture'",
                timeout,
            ).strip()
            assert reader.isascii() and reader.isdecimal(), reader
            machine.succeed(
                f"{test_user} {x_env} ${pkgs.xdotool}/bin/xdotool "
                f"windowmove {reader} 50 50 windowsize {reader} 940 740 windowraise {reader}"
            )
            wait_for_text("hylki-test@mail.service", "Packaging Smoke Test Body", f"-id {reader}")
            machine.wait_until_succeeds("pgrep -u hylki -f '/WebKitWebProcess'", timeout)
    finally:
        _, output = machine.execute("journalctl -b -u 'hylki-test@*.service' --no-pager -n 100")
        machine.log(output)
  '';
}
