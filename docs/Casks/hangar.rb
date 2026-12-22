# Homebrew Cask template for a future tap (e.g. github.com/Future-Sketches/homebrew-tap).
# Copy this file to Casks/hangar.rb in your tap repository and update `version` and `sha256`
# using the values printed by `scripts/release.sh <VERSION>`.
#
# Install from a tap:
#   brew tap Future-Sketches/tap
#   brew install --cask --no-quarantine hangar   # until Developer ID notarization is enabled
#   brew upgrade --cask hangar

cask "hangar" do
  version "0.1.0"
  sha256 "REPLACE_WITH_RELEASE_ZIP_SHA256"

  url "https://github.com/Future-Sketches/hangar/releases/download/v#{version}/Hangar-#{version}.zip"
  name "Hangar"
  desc "Menu-bar companion for AeroSpace"
  homepage "https://github.com/Future-Sketches/hangar"

  livecheck do
    url "https://github.com/Future-Sketches/hangar/releases/latest/download/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Hangar.app"

  zap trash: [
    "~/Library/Application Support/AeroSpaceCompanion",
    "~/Library/Caches/xyz.camarneiro.aerospace-companion",
    "~/Library/HTTPStorages/xyz.camarneiro.aerospace-companion",
    "~/Library/Preferences/xyz.camarneiro.aerospace-companion.plist",
  ]

  # Remove this caveats block once releases are signed with an Apple Developer ID
  # certificate and notarized via `scripts/release.sh`.
  caveats <<~EOS
    Until Hangar releases are signed with an Apple Developer ID certificate and
    notarized, macOS Gatekeeper may block first launch of quarantined downloads.
    Install with `brew install --cask --no-quarantine hangar`, or allow the app in
    System Settings -> Privacy & Security -> Open Anyway.
  EOS
end
