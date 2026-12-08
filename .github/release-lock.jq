def deb($version; $arch):
  [
    .assets[]
    | select(.name | startswith("hylki_\($version)-") and endswith("_\($arch).deb"))
  ]
  | if length != 1 then error("expected exactly one \($arch) DEB") else .[0] end
  | if .state != "uploaded" or (.digest // "" | test("^sha256:[0-9a-f]{64}$") | not) then
      error("missing SHA-256 for uploaded \($arch) DEB")
    else . end
  | (.name | capture("-(?<revision>[1-9][0-9]*)_\($arch)[.]deb$").revision) as $revision
  | "hylki_\($version)-\($revision)_\($arch).deb" as $name
  | if .name != $name or
       .browser_download_url != "https://github.com/hyprlab/hylki/releases/download/v\($version)/\($name)" then
      error("unexpected \($arch) DEB name or URL")
    else
      {revision: $revision, sha256: (.digest | ltrimstr("sha256:"))}
    end;

if .draft != false or .prerelease != false or
   (.tag_name | test("^v(0|[1-9][0-9]*)[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*)$") | not) then
  error("expected a stable Hylki release tag")
else
  (.tag_name | ltrimstr("v")) as $version
  | {version: $version, assets: {amd64: deb($version; "amd64"), arm64: deb($version; "arm64")}}
end
