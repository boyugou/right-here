# 0036. Find and download a published update

Date: 2026-11-29. Status: replaced by [0043](0043-updates-in-the-app.md).

An installed 1.3.0 copy showed its version in the sidebar while GitHub offered 1.4.1. Its Help command opened the
translated guide. Neither the guide nor the home page displayed the available version. A visitor had to leave the site
to find out whether downloading the DMG would change anything.

The existing Help destination now puts the latest published version and the update instructions within reach of older
copies. New copies also have **View Latest Release** in the application menu, beside About. It opens the update section
in the window’s language in the person’s browser. The app sends no update request on launch, on a timer or from Finder.
The browser address contains the language and section. The sidebar provides the installed version for comparison.

The website renders the advertised version and its download and notes links together. Publication checks the uploaded
versioned DMG and its permanent download alias against GitHub’s byte digests and the published Homebrew cask. A cached
page therefore still links to the version it describes. The stable download alias stays available to existing links.

A GitHub-only menu item would bypass the localized replacement and Homebrew instructions. An automatic checker would
add network access to a local utility, and changing only the app would leave older installations without a discovery route.
