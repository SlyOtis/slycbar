cask "slycbar" do
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/SlyOtis/slycbar/releases/download/v#{version}/slycbar-#{version}-arm64.zip"
  name "slycbar"
  desc "Status line, menu bar tray, widget and resource guard for Claude Code"
  homepage "https://github.com/SlyOtis/slycbar"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"
  depends_on formula: "postgresql@18"

  app "slycbar.app"
  binary "#{appdir}/slycbar.app/Contents/Helpers/slycbar"

  postflight do
    system_command "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "#{appdir}/slycbar.app"]
    system_command "#{appdir}/slycbar.app/Contents/Helpers/slycbar", args: ["install"]
  end

  uninstall_preflight do
    system_command "#{appdir}/slycbar.app/Contents/Helpers/slycbar", args: ["uninstall"]
  end

  zap trash: "~/.cache/slycbar"
end
