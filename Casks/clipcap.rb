cask "clipcap" do
  version "1.0.1"
  sha256 "REPLACE_WITH_SHA256_FROM_RELEASE"

  url "https://github.com/Rahulupadhyay02/ClipCap/releases/download/v#{version}/ClipCap-#{version}.dmg"
  name "ClipCap"
  desc "Windows-style floating clipboard history, opened with Control-V"
  homepage "https://github.com/Rahulupadhyay02/ClipCap"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :ventura"

  app "ClipCap.app"

  uninstall quit: "io.github.rahulupadhyay02.ClipCap"

  caveats <<~EOS
    If macOS says ClipCap "can't be opened", either click Open Anyway in
    System Settings › Privacy & Security, or run:
      xattr -dr com.apple.quarantine "#{appdir}/ClipCap.app"

    ClipCap updates itself; you don't need to run `brew upgrade` for it.
  EOS

  zap trash: [
    "~/Library/Application Support/ClipCap",
    "~/Library/Caches/io.github.rahulupadhyay02.ClipCap",
    "~/Library/Preferences/io.github.rahulupadhyay02.ClipCap.plist",
  ]
end
