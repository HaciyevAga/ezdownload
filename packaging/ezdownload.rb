# frozen_string_literal: true

cask "ezdownload" do
  version "0.1.0"
  sha256 "998804cba29adaf7baa6b77b8479cc78d70009f7ff5b0f4f6cb70d5986346fba"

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
