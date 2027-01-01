# frozen_string_literal: true

cask "ezdownload" do
  version "0.1.0"
  sha256 "1b62f840b3286766d31232e80a4db0034dddff7ae628105c2e99586b4e832339"

  url "https://github.com/HaciyevAga/ezdownload/releases/download/v#{version}/EzDownload.zip"
  name "EzDownload"
  desc "Menu bar video downloader for YouTube, TikTok, Instagram and Twitter"
  homepage "https://github.com/HaciyevAga/ezdownload"

  depends_on arch: :arm64
  depends_on macos: ">= :sequoia"

  app "EzDownload.app"

  uninstall quit: "io.github.HaciyevAga.EzDownload"

  zap trash: [
    "~/Library/Application Support/EzDownload",
    "~/Library/Preferences/io.github.HaciyevAga.EzDownload.plist",
  ]

  caveats <<~EOS
    EzDownload needs macOS 15.4 or later.
    macOS blocks it the first time you open it. To allow it, open System Settings,
    go to Privacy & Security, scroll down, and press Open Anyway.
  EOS
end
