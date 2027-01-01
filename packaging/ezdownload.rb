# frozen_string_literal: true

cask "ezdownload" do
  version "0.1.0"
  sha256 "ce075fb007bc1f3b95764eccde14264e9fa3c1267996b55b9cdfbef437fd2020"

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
